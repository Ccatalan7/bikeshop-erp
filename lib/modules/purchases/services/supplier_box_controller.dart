import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../shared/services/form_drafts/form_draft_store.dart';
import '../../../shared/utils/shop_time.dart';
import '../models/supplier_box.dart';
import 'supplier_box_service.dart';

/// Qué falta para ingresarla, en el orden en que se resuelve.
enum SupplierBoxPending { unmarked, product, paper }

/// Revisar la caja de un pedido contra lo que viene, y su ingreso.
///
/// Se marca lo que sale de la caja. Lo que falta por decir se muestra recién al
/// tocar «Ingresar», con su salida al lado: nada queda trabado. Lo revisado
/// queda en el equipo, porque una caja se puede seguir al otro día.
class SupplierBoxController extends ChangeNotifier {
  SupplierBoxController({
    SupplierBoxService? service,
    DateTime Function()? clock,
  })  : _service = service ?? SupplierBoxService(),
        _clock = clock ?? DateTime.now;

  static const Duration _draftPause = Duration(milliseconds: 400);
  static const String _paperKey = 'papel';

  static String draftKeyOf(String orderId) => 'compras:caja:$orderId';

  final SupplierBoxService _service;
  final DateTime Function() _clock;

  SupplierBox? _box;
  Object? _error;
  Object? _saveError;
  SupplierBoxEntered? _entered;
  List<SupplierBoxJob> _jobs = const [];
  bool _loading = false;
  bool _saving = false;
  bool _packing = false;
  bool _disposed = false;
  bool _asked = false;
  String? _asking;
  int _opening = 0;

  final Map<String, int> _arrived = {};
  final Map<String, bool> _charged = {};
  final Map<String, SupplierBoxProduct> _products = {};

  /// Las que entran sin ficha, como insumo.
  final Set<String> _loose = {};
  String _number = '';
  DateTime? _on;
  int? _total;

  /// El papel con que ya se mostró la duda: el segundo toque la da por buena.
  (String, int)? _seenPaper;
  Timer? _drafting;

  SupplierBox? get box => _box;

  /// Por qué no hay nada que mostrar.
  Object? get error => _box == null ? _error : null;
  bool get isLoading => _loading;
  bool get isSaving => _saving;

  /// Se está guardando qué trae un paquete.
  bool get isPacking => _packing;
  Object? get saveError => _saveError;
  SupplierBoxEntered? get entered => _entered;

  /// Los que esperaban algo de esta caja: ya se pueden seguir.
  List<SupplierBoxJob> get jobs => _jobs;
  DateTime get now => _clock();

  List<SupplierBoxLine> get lines => _box?.lines ?? const [];

  // Lo que viene --------------------------------------------------------------

  /// Cuántas venían. Nulo si todavía no se marca.
  int? arrivedOf(SupplierBoxLine line) => _arrived[line.id];
  bool isMarked(SupplierBoxLine line) => _arrived.containsKey(line.id);
  int get marked => lines.where(isMarked).length;

  List<SupplierBoxLine> get unmarked => [
        for (final line in lines)
          if (!isMarked(line)) line,
      ];

  /// Vinieron menos que las pedidas.
  bool isShort(SupplierBoxLine line) =>
      (_arrived[line.id] ?? line.quantity) < line.quantity;

  /// Las que no venían, ¿están en la factura? Las cobraron si el papel suma el
  /// pedido entero o, mientras nadie escriba otro total, si eso fue lo pagado.
  bool chargedMissing(SupplierBoxLine line) =>
      _charged[line.id] ?? _asOrdered(_total ?? _box?.paid?.amount);

  bool _asOrdered(int? amount) => switch ((amount, _box?.total)) {
        (final amount?, final total?) => (amount - total).abs() <= 1,
        _ => false,
      };

  int chargedOf(SupplierBoxLine line) {
    final arrived = _arrived[line.id] ?? line.quantity;
    return arrived < line.quantity && chargedMissing(line)
        ? line.quantity
        : arrived;
  }

  void toggle(SupplierBoxLine line) =>
      setArrived(line, isMarked(line) ? null : line.quantity);

  void setArrived(SupplierBoxLine line, int? arrived) {
    if (_locked || arrived == _arrived[line.id]) return;
    if (arrived == null) {
      _arrived.remove(line.id);
    } else {
      _arrived[line.id] = arrived;
    }
    if (arrived == null || arrived >= line.quantity) _charged.remove(line.id);
    _touched();
  }

  void setChargedMissing(SupplierBoxLine line, bool value) {
    if (_locked || chargedMissing(line) == value) return;
    _charged[line.id] = value;
    _touched();
  }

  /// Las que quedan sin marcar: todas venían, o ninguna.
  void markRest({required bool came}) {
    if (_locked) return;
    for (final line in unmarked) {
      _arrived[line.id] = came ? line.quantity : 0;
    }
    _touched();
  }

  // Qué producto es -----------------------------------------------------------

  Future<List<SupplierBoxProduct>> search(String text) =>
      _service.products(text);

  SupplierBoxProduct? productOf(SupplierBoxLine line) =>
      _products[line.id] ?? (_loose.contains(line.id) ? null : line.product);

  /// Entra sin ficha, como insumo del taller.
  bool isLoose(SupplierBoxLine line) => _loose.contains(line.id);

  bool needsProduct(SupplierBoxLine line) =>
      productOf(line) == null && !isLoose(line) && chargedOf(line) > 0;

  void setProduct(SupplierBoxLine line, SupplierBoxProduct product) {
    if (_locked) return;
    _loose.remove(line.id);
    _products[line.id] = product;
    _touched();
  }

  void setLoose(SupplierBoxLine line) {
    if (_locked) return;
    _products.remove(line.id);
    _loose.add(line.id);
    _touched();
  }

  /// Dice qué trae cada paquete de una línea. Queda guardado de inmediato: las
  /// líneas vuelven escritas de nuevo, y lo que ya se marcó sigue marcado.
  Future<bool> setPack(
    SupplierBoxLine line,
    List<SupplierPackPart> parts,
  ) async {
    final box = _box;
    if (box == null || _locked || _packing || parts.isEmpty) return false;
    final opening = _opening;
    final old = box.packOf(line);
    final marked = old.every(isMarked);
    _packing = true;
    _notify();
    try {
      await _service.pack(line.id, parts);
      final fresh = await _service.box(box.id);
      if (_disposed || opening != _opening) return false;
      for (final gone in old) {
        _arrived.remove(gone.id);
        _charged.remove(gone.id);
        _products.remove(gone.id);
        _loose.remove(gone.id);
      }
      _box = fresh;
      if (marked) {
        for (final next in fresh.lines) {
          if (next.pack == line.pack) _arrived[next.id] = next.quantity;
        }
      }
      _packing = false;
      _touched();
      return true;
    } catch (error) {
      debugPrint('[SupplierBox] pack failed: $error');
      return false;
    } finally {
      if (_packing) {
        _packing = false;
        _notify();
      }
    }
  }

  // El papel ------------------------------------------------------------------

  String get number => _number;

  /// La fecha de la factura: la que llegó por correo, o hoy.
  DateTime get on => _on ?? _box?.documentOn ?? today;

  DateTime get today {
    final day = shopTime(_clock());
    return DateTime.utc(day.year, day.month, day.day);
  }

  int get total => _total ?? expectedTotal;

  /// Lo que suma lo que cobraron, con el descuento del proveedor.
  int get expectedTotal {
    final box = _box;
    if (box == null) return 0;
    var gross = 0.0;
    var asOrdered = true;
    for (final line in box.lines) {
      final charged = chargedOf(line);
      gross += charged * line.unit;
      asOrdered = asOrdered && charged == line.quantity;
    }
    final ordered = box.total ?? 0;
    if (asOrdered && ordered > 0) return ordered;
    final net = (gross * box.factor).round();
    return box.noTax ? net : (net * 1.19).round();
  }

  bool get isTotalWritten => _total != null && _total != expectedTotal;

  /// El total escrito queda tan lejos de lo que suma que puede ser un dedo de
  /// más, o de menos.
  bool get isTotalFar =>
      (total - expectedTotal).abs() > math.max(1000, expectedTotal * 0.1);

  /// Lo que falta pagar, o lo pagado de más. Nulo si no se ve el pago.
  int? get unpaid =>
      switch (_box?.paid) { final paid? => total - paid.amount, null => null };

  void setNumber(String number) {
    if (_locked || number.trim() == _number) return;
    _number = number.trim();
    _touched();
  }

  void setOn(DateTime day) {
    if (_locked || day == on) return;
    _on = DateTime.utc(day.year, day.month, day.day);
    _touched();
  }

  void setTotal(int? total) {
    if (_locked || total == _total) return;
    _total = total;
    _touched();
  }

  // Abrirla -------------------------------------------------------------------

  Future<void> open(String orderId) async {
    if (_saving) return;
    final opening = ++_opening;
    unawaited(_writeDraft());
    _asking = orderId;
    _box = null;
    _entered = null;
    _jobs = const [];
    _clear();
    _loading = true;
    _error = null;
    _notify();
    try {
      final box = await _service.box(orderId);
      if (_disposed || opening != _opening) return;
      _number = box.documentNumber ?? '';
      await _restore(box);
      if (_disposed || opening != _opening) return;
      _box = box;
    } catch (error) {
      debugPrint('[SupplierBox] load failed: $error');
      if (_disposed || opening != _opening) return;
      _error = error;
    }
    _loading = false;
    _notify();
  }

  Future<void> retry() async {
    if (_asking case final orderId?) await open(orderId);
  }

  void _clear() {
    _arrived.clear();
    _charged.clear();
    _products.clear();
    _loose.clear();
    _number = '';
    _on = null;
    _total = null;
    _seenPaper = null;
    _asked = false;
    _saveError = null;
  }

  // Ingresarla ----------------------------------------------------------------

  bool get _locked => _saving || _entered != null || _box == null;
  bool get canSave => !_locked && !_packing && _box!.isReady;

  (String, int) get _paper => (_number, total);
  bool get isPaperDoubtful => _number.isEmpty || isTotalFar;

  SupplierBoxPending? get _next {
    if (unmarked.isNotEmpty) return SupplierBoxPending.unmarked;
    if (lines.any(needsProduct)) return SupplierBoxPending.product;
    if (isPaperDoubtful) return SupplierBoxPending.paper;
    return null;
  }

  /// Lo que falta, desde que se quiso ingresar.
  SupplierBoxPending? get pending => switch (_next) {
        _ when !_asked => null,
        SupplierBoxPending.paper when _seenPaper != _paper => null,
        final next => next,
      };

  /// La primera línea que hay que mirar.
  SupplierBoxLine? get pendingLine => switch (pending) {
        SupplierBoxPending.unmarked => unmarked.firstOrNull,
        SupplierBoxPending.product => lines.where(needsProduct).firstOrNull,
        _ => null,
      };

  /// Lo que cobraron y no venía, para reclamarlo.
  List<({SupplierBoxLine line, int missing})> get claimed => [
        for (final line in lines)
          if (chargedOf(line) - (_arrived[line.id] ?? line.quantity)
              case final missing when missing > 0)
            (line: line, missing: missing),
      ];

  /// Falso si falta algo por decir, o si no se guardó: lo revisado sigue en la
  /// pantalla y en el equipo.
  Future<bool> save() async {
    final box = _box;
    if (box == null || !canSave) return false;
    final next = _next;
    if (next != null &&
        !(next == SupplierBoxPending.paper && _seenPaper == _paper)) {
      _asked = true;
      if (next == SupplierBoxPending.paper) _seenPaper = _paper;
      _notify();
      return false;
    }
    _saving = true;
    _saveError = null;
    _notify();
    try {
      final entered = await _service.receive(
        orderId: box.id,
        lines: [
          for (final line in box.lines)
            SupplierBoxCheck(
              line: line,
              charged: chargedOf(line),
              arrived: _arrived[line.id] ?? line.quantity,
              productId: productOf(line)?.id,
            ),
        ],
        paper: (
          number: _number.isEmpty ? null : _number,
          on: on,
          total: total,
        ),
      );
      await _forgetDraft(box.id);
      _entered = entered;
      unawaited(_whoWaited(entered.purchaseId));
      return true;
    } catch (error) {
      debugPrint('[SupplierBox] save failed: $error');
      _saveError = error;
      return false;
    } finally {
      _saving = false;
      _notify();
    }
  }

  Future<void> _whoWaited(String purchaseId) async {
    final opening = _opening;
    try {
      final jobs = await _service.jobs(purchaseId);
      if (_disposed || opening != _opening) return;
      _jobs = jobs;
      _notify();
    } catch (error) {
      // La caja ya entró: esto sólo la acompaña.
      debugPrint('[SupplierBox] jobs: $error');
    }
  }

  // Lo revisado queda en el equipo --------------------------------------------

  void _touched() {
    _saveError = null;
    _drafting?.cancel();
    _drafting = Timer(_draftPause, () => unawaited(_writeDraft()));
    _notify();
  }

  Future<void> _writeDraft() async {
    if (_drafting == null) return;
    _drafting?.cancel();
    _drafting = null;
    final user = FormDrafts.currentUserId();
    final box = _box;
    if (user == null || box == null || _entered != null) return;
    final changes = <String, FormDraftChange>{
      for (final line in box.lines)
        if (_draftOf(line) case final draft?)
          line.id: FormDraftChange(before: '${line.quantity}', after: draft),
      if (_number != (box.documentNumber ?? '') ||
          _on != null ||
          _total != null)
        _paperKey: FormDraftChange(
          before: '',
          after: jsonEncode({
            'number': _number,
            if (_on case final on?) 'on': on.toIso8601String(),
            if (_total case final total?) 'total': total,
          }),
        ),
    };
    final key = draftKeyOf(box.id);
    if (changes.isEmpty) return FormDrafts.store.remove(user, key);
    await FormDrafts.store.write(
      FormDraft(key: key, userId: user, savedAt: _clock(), changes: changes),
    );
  }

  String? _draftOf(SupplierBoxLine line) {
    final product = _products[line.id];
    final draft = <String, Object?>{
      if (_arrived[line.id] case final arrived?) 'arrived': arrived,
      if (_charged[line.id] case final charged?) 'charged': charged,
      if (_loose.contains(line.id)) 'loose': true,
      if (product != null)
        'product': {
          'id': product.id,
          'name': product.name,
          'sku': product.sku,
          'image': product.imageUrl,
          'stock': product.stock,
          'cost': product.cost,
          'supply': product.isSupply,
        },
    };
    return draft.isEmpty ? null : jsonEncode(draft);
  }

  Future<void> _restore(SupplierBox box) async {
    final user = FormDrafts.currentUserId();
    if (user == null || !box.isReady || box.purchaseId != null) return;
    final draft = await FormDrafts.store.read(user, draftKeyOf(box.id));
    if (draft == null) return;
    for (final line in box.lines) {
      final change = draft.changes[line.id];
      if (change == null || change.before != '${line.quantity}') continue;
      final saved = _decode(change.after);
      if (saved['arrived'] case final int arrived) _arrived[line.id] = arrived;
      if (saved['charged'] case final bool charged) {
        _charged[line.id] = charged;
      }
      if (saved['loose'] == true) _loose.add(line.id);
      if (SupplierBoxProduct.fromMap(saved['product']) case final product?) {
        _products[line.id] = product;
      }
    }
    if (draft.changes[_paperKey] case final paper?) {
      final saved = _decode(paper.after);
      _number = '${saved['number'] ?? _number}';
      _total = saved['total'] is int ? saved['total'] as int : null;
      _on = DateTime.tryParse('${saved['on'] ?? ''}');
    }
  }

  static Map<String, Object?> _decode(String text) {
    try {
      final value = jsonDecode(text);
      return value is Map<String, Object?> ? value : const {};
    } on FormatException {
      return const {};
    }
  }

  Future<void> _forgetDraft(String orderId) async {
    _drafting?.cancel();
    _drafting = null;
    final user = FormDrafts.currentUserId();
    if (user != null) {
      await FormDrafts.store.remove(user, draftKeyOf(orderId));
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Lo último que se marcó también queda.
    unawaited(_writeDraft());
    super.dispose();
  }
}
