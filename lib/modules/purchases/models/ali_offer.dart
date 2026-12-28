import 'package:flutter/foundation.dart';

/// Por qué una variante que ya se compró no se puede volver a comprar hoy.
enum AliOfferState {
  ok('ok', ''),

  /// Se leyó la publicación y no su precio o su envío.
  unread('unread', 'Sin precio de hoy'),
  outOfStock('out_of_stock', 'Sin stock'),
  notShipped('not_shipped', 'No llega a Chile'),
  skuGone('sku_gone', 'Ya no está esa opción'),
  itemGone('item_gone', 'Ya no se vende');

  const AliOfferState(this.code, this.label);

  final String code;
  final String label;

  static AliOfferState? fromCode(Object? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// Lo que AliExpress cobra hoy por la misma variante que el taller ya compró
/// (`buy.ali`, 20261228100000). La elige la base: de las conocidas, la que sale
/// más barata puesta acá.
@immutable
class AliOffer {
  const AliOffer({
    required this.state,
    required this.itemId,
    required this.skuId,
    this.units = 1,
    this.packInDoubt = false,
    this.share = 1,
    this.packCost,
    this.listCost,
    this.shippingCost,
    this.freeOver,
    this.unitCost,
    this.paid,
    this.variant,
    this.photoUrl,
    this.store,
    this.rating,
    this.boughtOn,
    this.readAt,
    this.arrivesFrom,
    this.arrivesTo,
  });

  final AliOfferState state;
  final String itemId, skuId;

  /// Unidades del taller que trae el paquete.
  final int units;

  /// La publicación dice que trae más de lo que entró la vez anterior.
  final bool packInDoubt;

  /// Qué parte del paquete es de esta necesidad: la mitad, en un juego
  /// delantero y trasero. Se paga entero igual.
  final double share;

  /// Lo que se paga por un paquete y por traerlo, con todo incluido. El precio
  /// oficial no trae lo que AliExpress descuenta al pagar: aquí ya va restado lo
  /// que esa cuenta suele obtener (20261228210000).
  final double? packCost, shippingCost;

  /// El mismo paquete sin ese descuento. Nulo si no se restó nada.
  final double? listCost;

  /// Desde cuánto el envío es gratis, por la compra completa.
  final double? freeOver;

  /// Por unidad del taller: hoy, con los paquetes que se leyeron, y en la
  /// última compra.
  final double? unitCost, paid;
  final String? variant, photoUrl, store;
  final double? rating;
  final DateTime? boughtOn, readAt, arrivesFrom, arrivesTo;

  bool get buyable =>
      state == AliOfferState.ok && packCost != null && shippingCost != null;

  /// De un paquete no se compra una parte.
  int packsFor(int quantity) => (quantity / units).ceil();

  /// De a cuántas se suma o se quita.
  int get step => buyable ? units : 1;

  /// Nulo si hoy no se puede comprar o no se sabe cuánto sale.
  double? totalFor(int quantity) => !buyable
      ? null
      : quantity <= 0
          ? 0
          : packsFor(quantity) * packCost! + shippingCost!;

  /// Lo mismo si esta vez no hay descuento.
  double? listTotalFor(int quantity) {
    final total = totalFor(quantity), list = listCost;
    if (total == null || list == null || quantity <= 0) return total;
    return total + packsFor(quantity) * (list - packCost!);
  }

  /// Lo que sale cada unidad si se lleva esa cantidad: el envío se reparte
  /// entre todas las que llegan.
  double? unitCostFor(int quantity) {
    final total = totalFor(quantity);
    if (total == null || quantity <= 0) return buyable ? unitCost : null;
    return total * share / (packsFor(quantity) * units);
  }

  /// Lo que saldría cada una sin el descuento habitual. Nulo si no se restó.
  double? listUnitCostFor(int quantity) {
    final total = listCost == null ? null : listTotalFor(quantity);
    if (total == null || quantity <= 0) return null;
    return total * share / (packsFor(quantity) * units);
  }

  /// Cuánto subió cada unidad desde la última compra: `0.14` es 14 % más.
  double? changeFor(int quantity) {
    final now = unitCostFor(quantity), before = paid;
    if (now == null || before == null || before <= 0) return null;
    return now / before - 1;
  }

  Uri get url => Uri.https('www.aliexpress.com', '/item/$itemId.html');

  static AliOffer? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final state = AliOfferState.fromCode(raw['state']);
    final item = raw['item_id']?.toString(), sku = raw['sku_id']?.toString();
    final units = (raw['units'] as num?)?.toInt() ?? 0;
    if (state == null || item == null || sku == null || units < 1) return null;
    double? number(String key) => (raw[key] as num?)?.toDouble();
    DateTime? day(String key) => DateTime.tryParse(raw[key]?.toString() ?? '');
    return AliOffer(
      state: state,
      itemId: item,
      skuId: sku,
      units: units,
      packInDoubt: raw['pack_in_doubt'] == true,
      share: number('share') ?? 1,
      packCost: number('pack_cost'),
      listCost: number('list_cost'),
      freeOver: number('free_over'),
      shippingCost: number('shipping_cost'),
      unitCost: number('unit_cost'),
      paid: number('paid'),
      variant: raw['variant']?.toString(),
      photoUrl: raw['photo_url']?.toString(),
      store: raw['store']?.toString(),
      rating: number('rating'),
      boughtOn: day('bought_on'),
      readAt: day('read_at'),
      arrivesFrom: day('arrives_from'),
      arrivesTo: day('arrives_to'),
    );
  }
}
