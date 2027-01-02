import 'package:flutter/foundation.dart';

import 'ali_offer.dart' show aliListingUrl;

/// Lo que una persona decide de una opción. Queda como lección de esa cosa.
enum PurchaseSay {
  use('listing_yes'),
  doesNotFit('listing_no'),
  notThisBrand('brand_no'),
  notThisStore('store_no');

  const PurchaseSay(this.code);
  final String code;
}

/// Una publicación que calza, de cualquier marca, con lo que se paga hoy.
@immutable
class PurchaseOption {
  const PurchaseOption({
    required this.itemId,
    required this.skuId,
    required this.units,
    required this.packs,
    required this.total,
    this.shipping = 0,
    this.brand,
    this.material,
    this.variant,
    this.photoUrl,
    this.store,
    this.rating,
    this.reviews = 0,
    this.sold = 0,
    this.grade,
    this.gradeWhy,
    this.arrived = 0,
    this.doubt,
    this.isTrusted = false,
    this.isRefused = false,
  });

  final String itemId, skuId;

  /// Las que trae un paquete, y cuántos hacen falta.
  final int units, packs;

  /// Lo que se paga por esos paquetes, con IVA y sin el cupón, y cuánto de eso es
  /// traerlos.
  final double total, shipping;
  final String? brand, material, variant, photoUrl, store;
  final double? rating;
  final int reviews, sold;

  /// Calidad de 1 a 5, y por qué.
  final double? grade;
  final String? gradeWhy;

  /// Pedidos a esa tienda que llegaron.
  final int arrived;

  /// Lo que falta saber para decir que calza.
  final String? doubt;

  /// Puede ir sola al carro. Una marca que el taller no vende espera que alguien
  /// la acepte.
  final bool isTrusted, isRefused;

  int get brings => units * packs;
  double get each => total / brings;
  Uri get url => aliListingUrl(itemId, skuId);

  static PurchaseOption? fromMap(Object? raw) {
    if (raw is! Map) return null;
    double? number(String key) => (raw[key] as num?)?.toDouble();
    final item = raw['item_id']?.toString(), sku = raw['sku_id']?.toString();
    final units = number('units')?.toInt() ?? 0;
    final packs = number('packs')?.toInt() ?? 0;
    final pack = number('list_cost') ?? number('pack_cost');
    if (item == null ||
        sku == null ||
        units < 1 ||
        packs < 1 ||
        pack == null ||
        pack <= 0) {
      return null;
    }
    return PurchaseOption(
      itemId: item,
      skuId: sku,
      units: units,
      packs: packs,
      total: pack * packs + (number('shipping_cost') ?? 0),
      shipping: number('shipping_cost') ?? 0,
      brand: raw['brand']?.toString(),
      material: raw['material']?.toString(),
      variant: raw['variant']?.toString(),
      photoUrl: raw['photo_url']?.toString(),
      store: raw['store']?.toString(),
      rating: number('rating'),
      reviews: number('reviews')?.toInt() ?? 0,
      sold: number('sold')?.toInt() ?? 0,
      grade: number('grade'),
      gradeWhy: raw['grade_why']?.toString(),
      arrived: number('arrived')?.toInt() ?? 0,
      doubt: raw['doubt']?.toString(),
      isTrusted: raw['trusted'] == true,
      isRefused: raw['refused'] == true,
    );
  }
}

/// Algo aprendido de una cosa: lo dijo alguien, o lo anotó Claude. Con [against], lo
/// que pasó en una compra dice otra cosa y falta que alguien decida.
typedef PurchaseLesson = ({
  String id,
  String says,
  String? by,
  bool isClaude,
  String? against
});

/// Cómo se elige una cosa (`purchase_card_v1`, 20270102100000): qué tiene que
/// cumplir, qué se evita, lo que se puede comprar hoy y lo aprendido.
@immutable
class PurchaseCard {
  const PurchaseCard({
    required this.key,
    this.must = const [],
    this.avoid = const [],
    this.options = const [],
    this.lessons = const [],
    this.sold = const [],
    this.paid = const [],
  });

  final String key;
  final List<String> must, avoid;
  final List<PurchaseOption> options;
  final List<PurchaseLesson> lessons;

  /// Las marcas que más se vendieron en el año.
  final List<({String brand, int units})> sold;

  /// Cuánto bajó de verdad el precio al pagar, según cuántas iguales se llevaron.
  final List<({int packs, int lines, double off})> paid;

  bool get isEmpty => must.isEmpty && options.isEmpty;

  /// La mejor opción de cada publicación, sin [except] ni lo rechazado.
  List<PurchaseOption> others({String? except}) {
    final seen = <String>{if (except != null) except};
    return [
      for (final option in options)
        if (!option.isRefused && seen.add(option.itemId)) option,
    ];
  }

  static PurchaseCard? fromMap(Object? raw) {
    if (raw is! Map || raw['key'] == null) return null;
    List<T> list<T>(Object? value, T? Function(Object? entry) read) => [
          if (value is List)
            for (final entry in value)
              if (read(entry) case final item?) item,
        ];
    String? text(Object? value) => switch (value?.toString().trim()) {
          null || '' => null,
          final said => said,
        };
    // Con el comprador apagado o en prueba, la ficha no compara nada.
    if ((raw['mode'] ?? 'on') != 'on') {
      return PurchaseCard(key: '${raw['key']}');
    }
    final against = {
      for (final entry in list(raw['alerts'], (entry) => entry))
        if (entry is Map) '${entry['id']}': text(entry['reason']),
    };
    return PurchaseCard(
      key: '${raw['key']}',
      must: list(raw['must'], text),
      avoid: list(raw['avoid'], text),
      options: list(raw['options'], PurchaseOption.fromMap),
      lessons: list(
          raw['lessons'],
          (entry) => entry is! Map || text(entry['says']) == null
              ? null
              : (
                  id: '${entry['id']}',
                  says: text(entry['says'])!,
                  by: text(entry['by']),
                  isClaude: entry['source'] == 'claude',
                  against: against['${entry['id']}']
                )),
      sold: list(
          raw['sold'],
          (entry) => entry is! Map
              ? null
              : (
                  brand: '${entry['brand']}',
                  units: (entry['units'] as num?)?.round() ?? 0
                )),
      paid: list(
          raw['paid'],
          (entry) => entry is! Map
              ? null
              : (
                  packs: (entry['packs'] as num).toInt(),
                  lines: (entry['lines'] as num).toInt(),
                  off: (entry['off'] as num).toDouble()
                )),
    );
  }
}
