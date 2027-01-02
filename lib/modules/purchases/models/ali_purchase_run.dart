import 'package:flutter/foundation.dart';

import 'ali_sale.dart';

/// Una cosa del pedido con la opción exacta que se compra y cuántas veces va.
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
    this.productId,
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
  final String? skuId, productId, variant, store, photoUrl;

  /// Lo que cuenta en el total del carro. Nulo si no tiene precio.
  final double? paid;

  /// La encontró la búsqueda y nadie ha dicho todavía que es la misma.
  final bool toConfirm;

  /// Se sabe exactamente qué opción es: puede ir a la confirmación.
  bool get exact =>
      _number.hasMatch(itemId) && _number.hasMatch(skuId ?? '') && packs > 0;
  static final RegExp _number = RegExp(r'^\d{5,24}$');

  bool same(AliPurchaseStep other) =>
      key == other.key &&
      itemId == other.itemId &&
      skuId == other.skuId &&
      packs == other.packs;
}

/// La confirmación de AliExpress con todo adentro, sin pasar por su carro: la
/// página recibe cada opción y cuántas veces va (visto el 2027-01-01). No
/// descifra la dirección: con «%3A» en vez de «:» la abre vacía.
Uri? aliCheckoutUrl(Iterable<AliPurchaseStep> steps) {
  final packs = <String, int>{};
  for (final step in steps) {
    if (!step.exact) continue;
    final option = '${step.itemId}:${step.skuId}';
    packs[option] = (packs[option] ?? 0) + step.packs;
  }
  if (packs.isEmpty) return null;
  final things = [
    for (final MapEntry(:key, :value) in packs.entries) '$key:$value'
  ].join(',');
  return Uri.parse('https://www.aliexpress.com/p/trade/confirm.html'
      '?multiProducts=$things&orderFrom=BUY_NOW');
}

/// Si es la página donde se confirma una compra, en un computador o en un
/// teléfono.
bool isAliCheckout(Uri? uri) =>
    uri != null &&
    (uri.host == 'aliexpress.com' || uri.host.endsWith('.aliexpress.com')) &&
    const ['/p/trade/confirm', '/s/placeorder/', '/p/trade/placeorder']
        .any(uri.path.startsWith);

/// En qué va la compra que se abrió en AliExpress.
enum AliRunState {
  /// En la confirmación: falta el cupón y pagar.
  confirming,

  /// La confirmación no abrió.
  failed,

  /// Ya hay un pedido y el ERP lo está leyendo.
  reading,
  unpaid,
  done,

  /// Ya hay un pedido y AliExpress no lo entregó: sigue solo.
  unread,
}

/// La compra de un pedido en la confirmación de AliExpress. El ERP la abre con
/// todo adentro; el cupón y el pago los pone la persona allá, y lo pagado vuelve
/// solo.
class AliPurchaseRun extends ChangeNotifier {
  AliPurchaseRun(
    this.steps, {
    this.sale,
    this.missing = 0,
    DateTime? now,
  })  : assert(steps.any((step) => step.exact)),
        _touched = now ?? DateTime.now();

  /// Con los precios de la última vez que se abrió.
  List<AliPurchaseStep> steps;

  /// La campaña con que cuenta el carro: si está abierta, va su cupón.
  AliSale? sale;

  /// Lo del pedido que no tiene publicación donde comprarlo.
  int missing;

  final DateTime _touched;
  AliRunState _state = AliRunState.confirming;
  AliRunState get state => _state;

  /// La compra que quedó en el ERP.
  String? _orderId, _ref;
  int? _total;
  String? get orderId => _orderId;
  String? get ref => _ref;

  bool _ended = false;

  /// La compra siguió en otra pestaña.
  bool get ended => _ended;
  void end() {
    _ended = true;
    notifyListeners();
  }

  /// Cuántas compras quedaron en el ERP desde que se abrió. Lo que muestra un
  /// pedido se lee de nuevo cuando cambia: lo comprado ya no falta.
  static final ValueNotifier<int> registered = ValueNotifier(0);

  late final Uri url = aliCheckoutUrl(steps)!;
  Iterable<AliPurchaseStep> get taken => steps.where((step) => step.exact);

  /// Lo que queda afuera: lo que no tiene dónde, o de lo que no se sabe qué
  /// opción es.
  int get left => steps.length - taken.length + missing;

  /// La misma compra, pagada o a medias, sigue en su pestaña: abrirla de nuevo
  /// sería pagarla dos veces. La de otro día parte de cero.
  bool isFresh(DateTime now) =>
      _state != AliRunState.failed &&
      now.difference(_touched) < const Duration(hours: 3);

  /// Se abrió de nuevo desde el carro, quizá con otros precios.
  void refresh(AliPurchaseRun now) {
    steps = now.steps;
    sale = now.sale;
    missing = now.missing;
    notifyListeners();
  }

  bool sameSteps(List<AliPurchaseStep> other) =>
      other.length == steps.length &&
      steps.indexed.every((entry) => entry.$2.same(other[entry.$1]));

  /// La página no abrió la confirmación, o volvió a abrirla.
  void opened(bool right) {
    final next = right ? AliRunState.confirming : AliRunState.failed;
    if (_state == next ||
        (_state != AliRunState.confirming && _state != AliRunState.failed)) {
      return;
    }
    _state = next;
    notifyListeners();
  }

  /// Hay un pedido: en qué va, y dónde quedó cuando ya se leyó.
  void bought(AliRunState state, {String? orderId, String? ref, int? total}) {
    if (_state == AliRunState.done) return;
    _state = state;
    _orderId = orderId ?? _orderId;
    _ref = ref ?? _ref;
    _total = total ?? _total;
    notifyListeners();
    if (state == AliRunState.done) registered.value++;
  }

  /// Lo que va en la confirmación, a su precio. Nulo si algo no tiene.
  double? get _listed {
    double sum = 0;
    for (final step in taken) {
      final paid = step.paid;
      if (paid == null) return null;
      sum += paid;
    }
    return sum;
  }

  /// El total ya es el del pedido, y no el que se calculó aquí.
  bool get charged => _total != null;

  /// Lo que se pagó o, mientras no, lo que debería decir la página con el cupón
  /// puesto. Antes de una campaña no hay cupón que restar.
  double? get total =>
      _total?.toDouble() ??
      switch ((_listed, sale)) {
        (final listed?, final sale?) when sale.couponApart =>
          sale.charged(listed),
        (final listed?, final sale?) when !sale.open => sale.without(listed),
        (final listed, _) => listed,
      };

  AliCoupon? get coupon {
    final sale = this.sale, listed = _listed;
    return sale == null || !sale.couponApart || listed == null
        ? null
        : sale.couponOn(listed);
  }
}
