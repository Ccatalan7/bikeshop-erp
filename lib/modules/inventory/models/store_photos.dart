import 'package:flutter/foundation.dart';

// Las fotos que le faltan a la tienda (`store_photos_v1`, 20261231610000).

/// Un producto que la tienda no muestra porque le falta la foto, o que hoy ya se
/// resolvió.
@immutable
class StorePhotoItem {
  const StorePhotoItem({
    required this.id,
    required this.name,
    this.sku,
    this.stock,
    this.price = 0,
    this.outcome,
  });

  final String id;
  final String name;
  final String? sku;

  /// Lo que dice la ficha: con eso se busca.
  final int? stock;
  final num price;

  /// Qué pasó hoy con ella. Nulo: falta.
  final StorePhotoOutcome? outcome;

  StorePhotoItem withOutcome(StorePhotoOutcome? outcome) => StorePhotoItem(
        id: id,
        name: name,
        sku: sku,
        stock: stock,
        price: price,
        outcome: outcome,
      );

  static StorePhotoItem? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) return null;
    return StorePhotoItem(
      id: id,
      name: name,
      sku: _text(raw['sku']),
      stock: (raw['stock'] as num?)?.toInt(),
      price: raw['price'] as num? ?? 0,
      outcome: StorePhotoOutcome.fromMap(raw),
    );
  }

  static List<StorePhotoItem> listFrom(Object? raw) => [
        if (raw is List)
          for (final item in raw)
            if (fromMap(item) case final item?) item,
      ];
}

/// Quedó con foto, o no estaba en el estante.
@immutable
class StorePhotoOutcome {
  const StorePhotoOutcome.photo(this.imageUrl,
      {this.onSale = true, this.hadPhoto = false, this.taken})
      : missing = false;
  const StorePhotoOutcome.missing()
      : missing = true,
        imageUrl = null,
        taken = null,
        onSale = false,
        hadPhoto = false;

  final bool missing;
  final String? imageUrl;

  /// La que se acaba de sacar en este equipo: no hay para qué bajarla.
  final Uint8List? taken;

  /// La tienda ya la muestra. Si no, le falta algo más que la foto.
  final bool onSale;

  /// Alguien se la puso antes: la que se acaba de sacar no la cambió.
  final bool hadPhoto;

  StorePhotoOutcome takenHere(Uint8List jpeg) => StorePhotoOutcome.photo(
        imageUrl,
        onSale: onSale,
        taken: jpeg,
      );

  static StorePhotoOutcome? fromMap(Map<Object?, Object?> raw) =>
      switch (raw['outcome']) {
        'missing' => const StorePhotoOutcome.missing(),
        'photo' => StorePhotoOutcome.photo(
            _text(raw['image']),
            onSale: raw['state'] == 'venta',
          ),
        _ => null,
      };
}

/// Las que tocan, las de hoy y cuántas quedan.
@immutable
class StorePhotoList {
  const StorePhotoList({
    this.items = const [],
    this.taken = const [],
    this.waiting = 0,
    this.offersShop = false,
  });

  final List<StorePhotoItem> items, taken;

  /// Todas las que faltan, no sólo las de hoy.
  final int waiting;

  /// Quien manda saca además las del local.
  final bool offersShop;

  static StorePhotoList fromMap(Object? raw) {
    if (raw is! Map) throw const FormatException('store_photos_v1');
    return StorePhotoList(
      items: StorePhotoItem.listFrom(raw['items']),
      taken: StorePhotoItem.listFrom(raw['taken']),
      waiting: (raw['waiting'] as num?)?.toInt() ?? 0,
      offersShop: raw['shop'] == true,
    );
  }
}

/// Las fotos del local que sirven para la tienda y para Google.
enum ShopPhoto {
  front('El frente, con el letrero', 'el-local-frente'),
  inside('Por dentro', 'el-local-por-dentro');

  const ShopPhoto(this.label, this.fileStem);

  final String label;

  /// Con este nombre queda en los medios del sitio.
  final String fileStem;
}

String? _text(Object? value) {
  final text = value is String ? value.trim() : '';
  return text.isEmpty ? null : text;
}
