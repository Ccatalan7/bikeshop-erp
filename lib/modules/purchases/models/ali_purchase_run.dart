import 'package:flutter/foundation.dart';

import 'ali_sale.dart';

/// Una cosa del carro en su publicación, con lo que hay que elegir ahí.
@immutable
class AliPurchaseStep {
  const AliPurchaseStep({
    required this.key,
    required this.title,
    required this.itemId,
    required this.url,
    required this.packs,
    required this.units,
    this.skuId,
    this.variant,
    this.store,
    this.photoUrl,
    this.paid,
    this.toConfirm = false,
  });

  /// La línea del carro.
  final String key;
  final String title, itemId;
  final Uri url;

  /// Cuántas veces va esa opción, y cuántas unidades del taller son.
  final int packs, units;
  final String? skuId, variant, store, photoUrl;

  /// Lo que cuenta en el total del carro. Nulo si no tiene precio.
  final double? paid;

  /// La encontró la búsqueda y nadie ha dicho todavía que es la misma.
  final bool toConfirm;

  bool same(AliPurchaseStep other) =>
      key == other.key &&
      itemId == other.itemId &&
      skuId == other.skuId &&
      packs == other.packs;
}

enum AliStepMark { pending, taken, skipped }

/// La compra de un carro en la página de AliExpress, una publicación por vez.
/// Agregar y pagar los hace la persona allá: esto lleva por dónde va.
class AliPurchaseRun extends ChangeNotifier {
  AliPurchaseRun(
    this.steps, {
    this.sale,
    this.missing = 0,
    AliPurchaseRun? after,
    DateTime? now,
  })  : assert(steps.isNotEmpty),
        _touched = now ?? DateTime.now() {
    // Volver al ERP a cambiar algo no obliga a agregar todo de nuevo.
    if (after != null && after.isFresh(_touched)) {
      for (final (index, step) in steps.indexed) {
        if (after.taken.any(step.same)) _marks[index] = AliStepMark.taken;
      }
      _at = _firstPending(from: 0);
    }
  }

  final List<AliPurchaseStep> steps;

  /// La campaña con que cuenta el carro: si está abierta, al final va su cupón.
  final AliSale? sale;

  /// Lo del carro que no tiene publicación donde comprarlo.
  final int missing;

  /// El carro de la página, donde se escribe el cupón.
  static final Uri cart =
      Uri.https('www.aliexpress.com', '/p/shoppingcart/index.html');

  final Map<int, AliStepMark> _marks = {};
  DateTime _touched;
  int _at = 0;
  bool _ended = false;

  /// La compra siguió en otra pestaña.
  bool get ended => _ended;
  void end() {
    _ended = true;
    notifyListeners();
  }

  /// La publicación que toca. Nula cuando ya se pasó por todas.
  AliPurchaseStep? get step => _at < steps.length ? steps[_at] : null;
  int get index => _at;
  Uri get url => step?.url ?? cart;

  AliStepMark markOf(int index) => _marks[index] ?? AliStepMark.pending;

  /// Vale mientras se está comprando. La compra de otro día parte de cero.
  bool isFresh(DateTime now) =>
      now.difference(_touched) < const Duration(hours: 3);

  bool sameSteps(List<AliPurchaseStep> other) =>
      other.length == steps.length &&
      steps.indexed.every((entry) => entry.$2.same(other[entry.$1]));

  int _firstPending({required int from}) {
    for (var i = 0; i < steps.length; i++) {
      final index = (from + i) % steps.length;
      if (_marks[index] == null) return index;
    }
    return steps.length;
  }

  /// Deja la que está a la vista y pasa a la que sigue. Devuelve su página, o el
  /// carro de AliExpress si era la última.
  Uri next({bool taken = true, DateTime? now}) {
    if (step != null) {
      _marks[_at] = taken ? AliStepMark.taken : AliStepMark.skipped;
      _at = _firstPending(from: _at + 1);
    }
    _touched = now ?? DateTime.now();
    notifyListeners();
    return url;
  }

  /// Si la persona vuelve a una publicación de la compra, ésa es la que toca.
  void follow(String? itemId) {
    if (itemId == null || step?.itemId == itemId) return;
    bool here(int i) => steps[i].itemId == itemId;
    final all = [
      for (var i = 0; i < steps.length; i++)
        if (here(i)) i
    ];
    if (all.isEmpty) return;
    _at = all.firstWhere((i) => _marks[i] == null, orElse: () => all.first);
    notifyListeners();
  }

  Iterable<AliPurchaseStep> get taken sync* {
    for (final (index, step) in steps.indexed) {
      if (_marks[index] == AliStepMark.taken) yield step;
    }
  }

  /// Lo que quedó sin agregar: lo que se saltó y lo que no tiene publicación.
  int get left => steps.length - taken.length + missing;

  /// Lo que se agregó, como lo cuenta el carro del ERP. Nulo si algo no tiene
  /// precio o no se agregó nada.
  double? get _paid {
    double sum = 0;
    for (final step in taken) {
      final paid = step.paid;
      if (paid == null) return null;
      sum += paid;
    }
    return sum > 0 ? sum : null;
  }

  /// Lo que debería dar el carro de la página. Con la campaña abierta, ya con su
  /// cupón; antes de que empiece no hay cupón que restar.
  double? get total => switch ((_paid, sale)) {
        (null, _) => null,
        (final paid?, final sale?) when !sale.open => sale.without(paid),
        (final paid?, _) => paid,
      };

  AliCoupon? get coupon {
    final sale = this.sale, paid = _paid;
    return sale == null || !sale.open || paid == null
        ? null
        : sale.couponFor(paid);
  }
}
