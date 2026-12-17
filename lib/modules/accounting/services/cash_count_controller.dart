import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../shared/services/form_drafts/form_draft_store.dart';
import '../../../shared/services/network/operation_identity.dart';
import '../models/cash_count.dart';
import 'cash_count_service.dart';

/// Contar la caja: lo que se va contando, lo que explica la diferencia y el
/// guardado.
///
/// Nada se anota hasta guardar, y ahí va todo junto. Lo contado queda como
/// borrador en el equipo: si entra un cliente a la mitad, al volver sigue ahí.
class CashCountController extends ChangeNotifier {
  CashCountController({
    CashCountService? service,
    DateTime Function()? clock,
  })  : _service = service ?? CashCountService(),
        _clock = clock ?? DateTime.now;

  /// La caja es una: su borrador también, por persona.
  static const String draftKey = 'caja:conteo';

  static const Duration _draftPause = Duration(milliseconds: 400);

  /// Después, en la caja ya hay otra cosa. Es el mismo rato en que contar de
  /// nuevo corrige el conteo anterior (`cash_count_context_v1`).
  static const Duration _draftLife = Duration(hours: 2);

  final CashCountService _service;
  final DateTime Function() _clock;

  CashCountContext? _data;
  Object? _error;
  bool _loading = false;
  bool _saving = false;
  bool _disposed = false;
  bool _explaining = false;
  bool _totalOnly = false;
  int? _typed;
  String _note = '';
  final Map<int, int> _pieces = {};
  final List<CashItem> _items = [];
  Timer? _drafting;

  CashCountContext? get data => _data;

  /// Por qué no hay nada que mostrar.
  Object? get error => _data == null ? _error : null;
  bool get isLoading => _loading;
  bool get isSaving => _saving;

  /// Ya se apretó «Listo»: se ve la diferencia.
  bool get isExplaining => _explaining && _data != null;

  /// Se escribe el total en vez de contar billete por billete.
  bool get isTotalOnly => _totalOnly;
  int? get typedTotal => _typed;
  String get note => _note;
  List<CashItem> get items => List.unmodifiable(_items);

  int piecesOf(int piece) => _pieces[piece] ?? 0;

  int get counted => _totalOnly
      ? _typed ?? 0
      : _pieces.entries.fold(0, (sum, entry) => sum + entry.key * entry.value);

  /// Hay algo contado: una caja en cero se dice escribiendo el total.
  bool get canFinish => _totalOnly ? _typed != null : counted > 0;

  /// Lo que debería haber, con lo que se va a anotar.
  int get expected =>
      (_data?.expected ?? 0) + _items.fold(0, (sum, item) => sum + item.amount);

  int get difference => counted - expected;
  CashState get state => CashState.of(difference);

  /// La diferencia sin nada explicado: dice hacia qué lado buscar.
  CashState get rawState => CashState.of(counted - (_data?.expected ?? 0));

  /// Lo que parece faltar y va para el mismo lado que la diferencia, la que
  /// salió al contar o la que queda. Si la caja cuadra, anotarlo la
  /// descuadraría: no se ofrece.
  List<CashHint> get hints {
    final sides = {rawState, state};
    return [
      for (final hint in _data?.hints ?? const <CashHint>[])
        if (sides.contains(hint.amount < 0 ? CashState.short : CashState.over))
          hint,
    ];
  }

  bool hasItem(String key) => _items.any((item) => item.key == key);

  /// Lo que se anotó aparte de las pistas a la vista.
  List<CashItem> get otherItems {
    final shown = {for (final hint in hints) hint.key};
    return [
      for (final item in _items)
        if (!shown.contains(item.key)) item,
    ];
  }

  /// Los cobros que se pueden corregir hacia el lado que queda sin explicar,
  /// sin los que ya se corrigieron aquí. El que lo explica justo va primero.
  List<CashPayment> get correctable {
    final taken = {
      for (final item in _items)
        if (item.kind == CashItemKind.saleMethod) item.paymentId,
    };
    final data = _data;
    if (data == null) return const [];
    final open = [
      for (final payment
          in state == CashState.over ? data.otherPayments : data.cashPayments)
        if (!taken.contains(payment.id)) payment,
    ];
    final missing = difference.abs();
    bool fits(CashPayment payment) =>
        (payment.amount - missing).abs() <= cashRounding;
    return [
      ...open.where(fits),
      ...open.where((payment) => !fits(payment)),
    ];
  }

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    _notify();
    final first = _data == null;
    try {
      final data = await _service.context();
      if (_disposed) return;
      if (first) await _restore(data);
      if (_disposed) return;
      _data = data;
      _forgetRecorded(data);
    } catch (error) {
      debugPrint('[CashCount] load failed: $error');
      _error = error;
    }
    _loading = false;
    _notify();
  }

  /// Lo que otra persona anotó mientras tanto ya no se anota aquí.
  void _forgetRecorded(CashCountContext data) {
    final waiting = {for (final hint in data.hints) hint.key};
    final before = _items.length;
    _items.removeWhere((item) =>
        item.kind == CashItemKind.freight && !waiting.contains(item.key));
    if (_items.length != before) _keepDraft();
  }

  void setPieces(int piece, int count) {
    final clean = count.clamp(0, 99999);
    if (clean == piecesOf(piece)) return;
    if (clean == 0) {
      _pieces.remove(piece);
    } else {
      _pieces[piece] = clean;
    }
    _changed();
  }

  void setTotal(int? total) {
    if (total == _typed) return;
    _typed = total;
    _changed();
  }

  set isTotalOnly(bool value) {
    if (value == _totalOnly) return;
    _totalOnly = value;
    _changed();
  }

  set note(String value) {
    if (value == _note) return;
    _note = value;
    _keepDraft();
  }

  void finish() {
    if (!canFinish || _data == null) return;
    _explaining = true;
    _changed();
  }

  /// Volver a contar, sin perder lo anotado.
  void recount() {
    _explaining = false;
    _changed();
  }

  /// Hay algo que borrar.
  bool get canClear =>
      !_saving && (counted > 0 || _items.isNotEmpty || _note.isNotEmpty);

  /// Partir de cero.
  void clear() {
    if (_saving) return;
    _pieces.clear();
    _items.clear();
    _typed = null;
    _note = '';
    _explaining = false;
    unawaited(_forgetDraft());
    _notify();
  }

  void add(CashItem item) {
    _items
      ..removeWhere((other) => other.key == item.key)
      ..add(item);
    _changed();
  }

  void remove(String key) {
    _items.removeWhere((item) => item.key == key);
    _changed();
  }

  /// «Anotar» o «Corregir» en una pista; otro toque la saca.
  void toggleHint(CashHint hint) {
    if (hasItem(hint.key)) return remove(hint.key);
    final item = itemOf(hint);
    if (item != null) add(item);
  }

  /// Lo que se anota con una pista. Nulo en la que se resuelve en otra parte.
  CashItem? itemOf(CashHint hint) => switch (hint.kind) {
        CashHintKind.freight when hint.freightOrder != null => CashItem(
            key: hint.key,
            kind: CashItemKind.freight,
            amount: hint.amount,
            title: 'Flete de ${hint.supplier ?? 'un pedido'}',
            freightOrder: hint.freightOrder,
          ),
        CashHintKind.saleTransferred
            when hint.paymentId != null && _transfer != null =>
          CashItem(
            key: hint.key,
            kind: CashItemKind.saleMethod,
            amount: hint.amount,
            title: hint.customer ?? 'una venta',
            detail: _transfer!.name,
            paymentId: hint.paymentId,
            methodId: _transfer!.id,
          ),
        _ => null,
      };

  CashMethod? get _transfer =>
      _data?.methods.where((method) => method.code == 'transfer').firstOrNull;

  /// Guarda el conteo con lo anotado. Devuelve lo guardado, o lanza el error:
  /// lo contado sigue en la pantalla y en el borrador.
  Future<CashCount> save() async {
    final data = _data;
    if (data == null || _saving) throw StateError('La caja no está lista');
    _saving = true;
    _notify();
    try {
      final count = await _send(data);
      await _forgetDraft();
      return count;
    } finally {
      _saving = false;
      _notify();
    }
  }

  Future<CashCount> _send(CashCountContext data) async {
    final CashCount saved;
    try {
      saved = await _record(data.replaces);
    } catch (error) {
      if (!CashCountService.isReused(error)) rethrow;
      return _correctArrived();
    }
    // Contestó un envío anterior, y después de él se agregó algo.
    final missing =
        saved.replayed && !_items.every((item) => _has(saved, item));
    return missing ? await _correctArrived() : saved;
  }

  Future<CashCount> _record(String? replaces) async => _service.record(
        operationKey: await RecordIdentities.of(draftKey),
        counted: counted,
        pieces: _totalOnly ? const {} : Map.of(_pieces),
        items: List.of(_items),
        note: _note.trim().isEmpty ? null : _note.trim(),
        replaces: replaces,
      );

  /// El envío anterior sí había llegado, y era otra cosa: éste lo corrige sin
  /// anotar dos veces lo que ya venía en él.
  Future<CashCount> _correctArrived() async {
    await RecordIdentities.release(draftKey);
    final fresh = await _service.context();
    if (fresh.last case final arrived?) {
      _items.removeWhere((item) => _has(arrived, item));
    }
    return _record(fresh.replaces);
  }

  static bool _has(CashCount count, CashItem item) => count.items.any(
      (done) => done.ok && done.kind == item.kind && done.title == item.title);

  void _changed() {
    _keepDraft();
    _notify();
  }

  // El borrador ---------------------------------------------------------------

  void _keepDraft() {
    _drafting?.cancel();
    _drafting = Timer(_draftPause, () => unawaited(_writeDraft()));
  }

  Future<void> _writeDraft() async {
    _drafting?.cancel();
    _drafting = null;
    final user = FormDrafts.currentUserId();
    if (user == null) return;
    final changes = {
      for (final MapEntry(:key, :value) in _pieces.entries) '$key': '$value',
      if (_totalOnly) 'total': '${_typed ?? ''}',
      if (_explaining) 'step': 'explain',
      if (_note.trim().isNotEmpty) 'note': _note,
      if (_items.isNotEmpty)
        'items': jsonEncode([for (final item in _items) item.toJson()]),
    };
    if (counted == 0 && _items.isEmpty && _note.trim().isEmpty) {
      return FormDrafts.store.remove(user, draftKey);
    }
    await FormDrafts.store.write(FormDraft(
      key: draftKey,
      userId: user,
      savedAt: _clock(),
      changes: {
        for (final MapEntry(:key, :value) in changes.entries)
          key: FormDraftChange(before: '', after: value),
      },
    ));
  }

  Future<void> _restore(CashCountContext data) async {
    final user = FormDrafts.currentUserId();
    if (user == null) return;
    final draft = await FormDrafts.store.read(user, draftKey);
    if (draft == null || _disposed) return;
    await RecordIdentities.load();
    final sent = RecordIdentities.peek(draftKey);
    final arrived = sent != null && data.last?.key == sent;
    // Lo que ya llegó no se manda otra vez, y lo viejo ya no es lo que hay.
    if (arrived || _clock().difference(draft.savedAt) > _draftLife) {
      await _forgetDraft();
      return;
    }
    final fields = {
      for (final MapEntry(:key, :value) in draft.changes.entries)
        key: value.after,
    };
    for (final piece in cashPieces) {
      final count = int.tryParse(fields['$piece'] ?? '');
      if (count != null && count > 0) _pieces[piece] = count;
    }
    if (fields['total'] case final total?) {
      _totalOnly = true;
      _typed = int.tryParse(total);
    }
    _note = fields['note'] ?? '';
    _explaining = fields['step'] == 'explain' && canFinish;
    try {
      final items = jsonDecode(fields['items'] ?? '[]');
      if (items is List) {
        _items.addAll([
          for (final entry in items)
            if (CashItem.fromJson(entry) case final item?) item,
        ]);
      }
    } on FormatException {
      // Sin lo anotado, lo contado sirve igual.
    }
  }

  Future<void> _forgetDraft() async {
    _drafting?.cancel();
    _drafting = null;
    await RecordIdentities.release(draftKey);
    final user = FormDrafts.currentUserId();
    if (user != null) await FormDrafts.store.remove(user, draftKey);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Lo último que se tocó también queda.
    if (_drafting != null) unawaited(_writeDraft());
    super.dispose();
  }
}
