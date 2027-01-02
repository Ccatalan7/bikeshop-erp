import 'package:flutter/foundation.dart';

/// Por qué una variante que ya se compró no se puede volver a comprar hoy.
enum AliOfferState {
  ok('ok', ''),

  /// Se leyó la publicación y no su precio o su envío.
  unread('unread', 'Sin precio de hoy'),
  outOfStock('out_of_stock', 'Sin stock'),
  notShipped('not_shipped', 'No llega a Chile'),
  skuGone('sku_gone', 'Ya no está esa opción'),
  itemGone('item_gone', 'Ya no se vende'),

  /// Alguien dijo que no se compra ahí (20270102120000).
  refused('refused', 'Se pidió no comprarla'),

  /// La compra entera la dejó fuera, con su motivo (20270102140000).
  skipped('skipped', 'No conviene traerla hoy');

  const AliOfferState(this.code, this.label);

  final String code;
  final String label;

  static AliOfferState? fromCode(Object? code) =>
      values.where((value) => value.code == code).firstOrNull;
}

/// La publicación con su opción ya elegida, igual que la enlaza la búsqueda de
/// AliExpress: sin eso abre la primera, que suele ser otra medida o cantidad.
Uri aliListingUrl(String itemId, String skuId) =>
    Uri.https('www.aliexpress.com', '/item/$itemId.html', {
      'skuId': skuId,
      'pdp_ext_f': '{"sku_id":"$skuId"}',
    });

/// La publicación que se compraba siempre, cuando hoy conviene otra que también
/// calza.
typedef AliUsual = ({String? brand, double? unitCost});

/// Lo que AliExpress cobra hoy por la misma variante que el taller ya compró
/// (`buy.ali`, 20261228100000), o por la de otra marca que calza y conviene
/// (20270102120000). La elige la base.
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
    this.stock,
    this.variant,
    this.photoUrl,
    this.store,
    this.rating,
    this.boughtOn,
    this.readAt,
    this.arrivesFrom,
    this.arrivesTo,
    this.brand,
    this.why,
    this.usual,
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

  /// Paquetes que quedan allá.
  final int? stock;
  final String? variant, photoUrl, store;
  final double? rating;
  final DateTime? boughtOn, readAt, arrivesFrom, arrivesTo;

  /// De la que se compra en vez de la de siempre: su marca y qué se gana.
  final String? brand, why;
  final AliUsual? usual;

  bool get buyable =>
      state == AliOfferState.ok && packCost != null && shippingCost != null;

  /// Si se puede comprar esa cantidad: con cuatro paquetes no se compran cinco.
  bool sells(int quantity) =>
      buyable && (stock ?? packsFor(quantity)) >= packsFor(quantity);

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

  Uri get url => aliListingUrl(itemId, skuId);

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
      stock: number('stock')?.toInt(),
      variant: raw['variant']?.toString(),
      photoUrl: raw['photo_url']?.toString(),
      store: raw['store']?.toString(),
      rating: number('rating'),
      boughtOn: day('bought_on'),
      readAt: day('read_at'),
      arrivesFrom: day('arrives_from'),
      arrivesTo: day('arrives_to'),
      brand: raw['brand']?.toString(),
      why: raw['why']?.toString(),
      usual: switch (raw['usual']) {
        final Map usual => (
            brand: usual['brand']?.toString(),
            unitCost: (usual['unit_cost'] as num?)?.toDouble()
          ),
        _ => null,
      },
    );
  }
}

/// La misma cosa en una publicación que el taller todavía no compra
/// (`ali.other`, 20261229100000). La busca la base, y la manda sólo si por lo
/// que falta se paga menos o si la de siempre no se puede comprar. Una que no se
/// sabe si es la misma va aparte (`ali.maybe`, 20261231238000).
@immutable
class AliOtherListing {
  const AliOtherListing({
    required this.itemId,
    required this.skuId,
    required this.units,
    required this.packCost,
    required this.shippingCost,
    this.listCost,
    this.freeOver,
    this.stock,
    this.variant,
    this.photoUrl,
    this.store,
    this.rating,
    this.reviews,
    this.sold,
    this.arrivesFrom,
    this.arrivesTo,
    this.counts = false,
    this.fits = false,
    this.brand,
    this.why,
    this.doubt,
  });

  final String itemId, skuId;

  /// Unidades del taller que trae el paquete.
  final int units;

  /// Con todo incluido y el descuento habitual, como en [AliOffer].
  final double packCost, shippingCost;
  final double? listCost, freeOver;

  /// Paquetes que quedan.
  final int? stock;
  final String? variant, photoUrl, store;
  final double? rating;
  final int? reviews, sold;
  final DateTime? arrivesFrom, arrivesTo;

  /// Nunca se supo en qué publicación se compró y ésta es la misma: es lo que
  /// se pagaría hoy, aunque nadie la haya confirmado.
  final bool counts;

  /// Se eligió entre todas las que calzan, no por parecerse a la de siempre: nadie
  /// tiene que confirmarla (20270102140000). Con su marca y por qué ésa.
  final bool fits;
  final String? brand, why;

  /// Lo que falta saber para decir que es la misma. Nulo si no hay duda.
  final String? doubt;

  int packsFor(int quantity) => (quantity / units).ceil();

  bool enoughFor(int quantity) =>
      (stock ?? packsFor(quantity)) >= packsFor(quantity);

  /// Lo que sale cada una si se lleva esa cantidad.
  double? unitCostFor(int quantity) =>
      quantity <= 0 ? null : totalFor(quantity) / (packsFor(quantity) * units);

  double totalFor(int quantity) =>
      quantity <= 0 ? 0 : packsFor(quantity) * packCost + shippingCost;

  /// Lo mismo sin el descuento habitual: su precio en la página.
  double listTotalFor(int quantity) => quantity <= 0
      ? 0
      : packsFor(quantity) * (listCost ?? packCost) + shippingCost;

  /// Cuánto menos se paga por esas unidades. Nulo si la de siempre no tiene
  /// precio hoy.
  double? savesFor(AliOffer? usual, int quantity) {
    final now = usual?.totalFor(quantity);
    return now == null ? null : now - totalFor(quantity);
  }

  /// Si sirve para la cantidad que hay en el carro, que alguien pudo cambiar: la
  /// misma vara de la base (`aliexpress_offers_internal`), $1.500 y 5 % menos,
  /// también sin el descuento.
  bool worthFor(AliOffer? usual, int quantity) {
    if (quantity <= 0 || !enoughFor(quantity)) return false;
    final saves = savesFor(usual, quantity);
    if (saves == null) return usual?.state != AliOfferState.unread;
    return saves >= 1500 &&
        saves >= usual!.totalFor(quantity)! * 0.05 &&
        listTotalFor(quantity) < usual.listTotalFor(quantity)!;
  }

  Uri get url => aliListingUrl(itemId, skuId);

  static AliOtherListing? fromMap(Object? raw) {
    if (raw is! Map) return null;
    double? number(String key) => (raw[key] as num?)?.toDouble();
    DateTime? day(String key) => DateTime.tryParse(raw[key]?.toString() ?? '');
    final item = raw['item_id']?.toString(), sku = raw['sku_id']?.toString();
    final units = number('units')?.toInt() ?? 0;
    final pack = number('pack_cost'), shipping = number('shipping_cost');
    if (item == null ||
        sku == null ||
        units < 1 ||
        pack == null ||
        shipping == null) {
      return null;
    }
    return AliOtherListing(
      itemId: item,
      skuId: sku,
      units: units,
      packCost: pack,
      shippingCost: shipping,
      listCost: number('list_cost'),
      freeOver: number('free_over'),
      stock: number('stock')?.toInt(),
      variant: raw['variant']?.toString(),
      photoUrl: raw['photo_url']?.toString(),
      store: raw['store']?.toString(),
      rating: number('rating'),
      reviews: number('reviews')?.toInt(),
      sold: number('sold')?.toInt(),
      arrivesFrom: day('arrives_from'),
      arrivesTo: day('arrives_to'),
      counts: raw['counts'] == true,
      fits: raw['fits'] == true,
      brand: raw['brand']?.toString(),
      why: raw['why']?.toString(),
      doubt: raw['doubt']?.toString(),
    );
  }
}
