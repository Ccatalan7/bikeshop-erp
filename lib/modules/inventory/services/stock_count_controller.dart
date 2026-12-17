import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/services/form_drafts/form_draft_store.dart';
import '../../../shared/services/network/operation_identity.dart';
import '../models/stock_count.dart';
import 'stock_count_service.dart';

/// Contar un grupo de la bodega: lo que se va escribiendo y su guardado.
///
/// Se guarda sólo lo escrito: medio grupo también sirve. Lo escrito queda como
/// borrador en el equipo, con lo que decía la ficha: si esa pieza se vendió
/// entretanto, ese número ya no dice nada y se vuelve a contar.
class StockCountController extends ChangeNotifier {
  StockCountController({
    StockCountService? service,
    DateTime Function()? clock,
  })  : _service = service ?? StockCountService(),
        _clock = clock ?? DateTime.now;

  static const Duration _draftPause = Duration(milliseconds: 400);

  /// Un turno: después, en el estante ya hay otra cosa.
  static const Duration _draftLife = Duration(hours: 8);

  static String draftKeyOf(String group) => 'bodega:conteo:$group';

  final StockCountService _service;
  final DateTime Function() _clock;

  StockCountSheet? _sheet;
  Object? _error;
  Object? _saveError;
  bool _loading = false;
  bool _saving = false;
  bool _disposed = false;
  bool _idleOpen = false;
  String? _asking;
  int _opening = 0;
  StockCountSaved? _saved;

  /// Lo que se movió mientras contaban, con su ficha de ahora.
  List<StockCountItem>? _again;
  final Map<String, int> _counts = {};

  /// Los números que ya se mostraron junto a lo que hay que confirmar.
  final Map<String, int> _asked = {};

  /// Los que no son de un trabajo, según quien cuenta.
  final Set<String> _loose = {};
  Timer? _drafting;

  StockCountSheet? get sheet => _sheet;
  StockCountGroup? get group => _sheet?.group;

  /// Por qué no hay nada que mostrar.
  Object? get error => _sheet == null ? _error : null;
  bool get isLoading => _loading;
  bool get isSaving => _saving;

  /// Por qué no se guardó. Se borra al reintentar o al cambiar un número.
  Object? get saveError => _saveError;

  /// Lo que hay que contar ahora.
  List<StockCountItem> get items => _again ?? _sheet?.items ?? const [];

  /// Lo que el ERP da por agotado, cuando alguien lo abre.
  List<StockCountItem> get idle =>
      _again == null ? _sheet?.idle ?? const [] : const [];
  bool get isIdleOpen => _idleOpen;

  /// Lo guardado en este grupo.
  StockCountSaved? get saved => _saved;
  bool get isRecounting => _again != null;
  bool get isDone => _saved != null && _again == null;

  List<StockCountGroup> get next =>
      _saved?.next ?? _sheet?.next ?? const <StockCountGroup>[];

  int? countOf(StockCountItem item) => _counts[item.id];

  /// Cuántos de los que hay que contar ya tienen número.
  int get written => items.where((item) => _counts.containsKey(item.id)).length;

  bool get canSave => !_saving && _counts.isNotEmpty;

  /// Espera un segundo toque: está muy lejos de la ficha, o la diferencia
  /// parece ser de un trabajo abierto.
  bool isAsking(StockCountItem item) =>
      _counts[item.id] != null && _asked[item.id] == _counts[item.id];
  bool get isAskingAny => _all.any(isAsking);

  /// Sigue lejos aun con lo que es de un trabajo.
  bool isFar(StockCountItem item) => switch (_counts[item.id]) {
        final count? => item.isFar(count + apartOf(item)),
        null => false,
      };
  bool get isFarAny => _all.any((item) => isAsking(item) && isFar(item));

  /// De la diferencia, cuánto es de un trabajo abierto.
  int apartOf(StockCountItem item) => switch (_counts[item.id]) {
        final count? when !_loose.contains(item.id) => item.apartOf(count),
        _ => 0,
      };

  /// Quien cuenta sabe si esa pieza está en la bici o se perdió.
  void setApart(StockCountItem item, bool value) {
    if (_saving || (value ? !_loose.remove(item.id) : !_loose.add(item.id))) {
      return;
    }
    _notify();
  }

  List<StockCountItem> get _all => [...items, ...idle];

  /// El producto de un id, de lo que hay en pantalla.
  StockCountItem? itemOf(String id) {
    final sheet = _sheet;
    if (sheet == null) return null;
    for (final item in [...sheet.items, ...sheet.idle]) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Abre [group]; sin él, o si ya no existe, el que toca. Lo escrito en el que
  /// estaba abierto queda en su borrador.
  Future<void> open({String? group}) async {
    if (_saving) return;
    final opening = ++_opening;
    unawaited(_writeDraft());
    _asking = group;
    _sheet = null;
    _saved = null;
    _again = null;
    _asked.clear();
    _loose.clear();
    _counts.clear();
    _loading = true;
    _error = null;
    _saveError = null;
    _notify();
    try {
      var sheet = await _service.sheet(group: group);
      if (sheet.group == null && group != null) sheet = await _service.sheet();
      if (_disposed || opening != _opening) return;
      final counts = await _restore(sheet);
      if (_disposed || opening != _opening) return;
      _sheet = sheet;
      _counts.addAll(counts);
      _idleOpen = sheet.idle.any((item) => counts.containsKey(item.id));
    } catch (error) {
      debugPrint('[StockCount] load failed: $error');
      if (_disposed || opening != _opening) return;
      _error = error;
    }
    _loading = false;
    _notify();
  }

  Future<void> retry() => open(group: _asking);

  void toggleIdle() {
    _idleOpen = !_idleOpen;
    _notify();
  }

  void setCount(StockCountItem item, int? count) {
    if (_saving || count == _counts[item.id]) return;
    if (count == null) {
      _counts.remove(item.id);
    } else {
      _counts[item.id] = count;
    }
    _saveError = null;
    _loose.remove(item.id);
    _drafting?.cancel();
    _drafting = Timer(_draftPause, () => unawaited(_writeDraft()));
    _notify();
  }

  /// Guarda lo escrito. Con un número muy lejos de la ficha, o que parece ser de
  /// un trabajo abierto, el primer toque lo muestra y no manda nada: devuelve
  /// falso. Tampoco si no se guardó: queda
  /// [saveError], y lo escrito sigue en la pantalla y en el borrador.
  Future<bool> save() async {
    final group = this.group;
    if (group == null || !canSave) return false;
    final counts = [
      for (final item in _all)
        if (_counts[item.id] case final count?)
          (item: item, shelf: count, apart: apartOf(item)),
    ];
    if (counts.isEmpty) return false;
    final ask = {
      for (final (:item, :shelf, :apart) in counts)
        if (_asked[item.id] != shelf && (apart != 0 || isFar(item)))
          item.id: shelf,
    };
    if (ask.isNotEmpty) {
      _asked.addAll(ask);
      _notify();
      return false;
    }
    _saving = true;
    _saveError = null;
    _notify();
    try {
      final key = draftKeyOf(group.key);
      final saved = await _service.save(
        operationKey: await RecordIdentities.of(key),
        group: group.key,
        counts: counts,
      );
      await _forgetDraft(key);
      if (_disposed) return true;
      _arrived(counts, saved);
    } catch (error) {
      debugPrint('[StockCount] save failed: $error');
      _saveError = error;
      return false;
    } finally {
      _saving = false;
      _notify();
    }
    // Todo lo escrito era de fichas que ya no existen: la hoja está vieja.
    if (_saved?.saved == 0 && !isRecounting) await open(group: group.key);
    return true;
  }

  void _arrived(List<StockCount> counts, StockCountSaved saved) {
    _saved = _saved?.plus(saved) ?? saved;
    _again = [
      for (final (:item, shelf: _, apart: _) in counts)
        if (saved.moved[item.id] case final seen?) item.seenAgain(seen),
    ];
    if (_again!.isEmpty) _again = null;
    _counts.clear();
    _asked.clear();
    _loose.clear();
    _idleOpen = false;
  }

  // El borrador ---------------------------------------------------------------

  Future<void> _writeDraft() async {
    if (_drafting == null) return;
    _drafting?.cancel();
    _drafting = null;
    final user = FormDrafts.currentUserId();
    final group = this.group;
    if (user == null || group == null) return;
    final key = draftKeyOf(group.key);
    if (_counts.isEmpty) return FormDrafts.store.remove(user, key);
    await FormDrafts.store.write(FormDraft(
      key: key,
      userId: user,
      savedAt: _clock(),
      changes: {
        for (final item in _all)
          if (_counts[item.id] case final count?)
            item.id: FormDraftChange(before: '${item.seen}', after: '$count'),
      },
    ));
  }

  Future<Map<String, int>> _restore(StockCountSheet sheet) async {
    final user = FormDrafts.currentUserId();
    final group = sheet.group;
    if (user == null || group == null) return const {};
    final key = draftKeyOf(group.key);
    final draft = await FormDrafts.store.read(user, key);
    if (draft == null || _clock().difference(draft.savedAt) > _draftLife) {
      // Un conteo nuevo es otro envío, aunque el anterior haya quedado sin
      // respuesta.
      await _forgetDraft(key);
      return const {};
    }
    return {
      for (final item in [...sheet.items, ...sheet.idle])
        if (draft.changes[item.id] case final change?)
          if (change.before == '${item.seen}')
            if (int.tryParse(change.after) case final count?) item.id: count,
    };
  }

  Future<void> _forgetDraft(String key) async {
    _drafting?.cancel();
    _drafting = null;
    await RecordIdentities.release(key);
    final user = FormDrafts.currentUserId();
    if (user != null) await FormDrafts.store.remove(user, key);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Lo último que se escribió también queda.
    unawaited(_writeDraft());
    super.dispose();
  }
}
