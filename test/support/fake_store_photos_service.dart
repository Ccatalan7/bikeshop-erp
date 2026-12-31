import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/inventory/models/store_photos.dart';
import 'package:vinabike_erp/modules/inventory/services/store_photos_service.dart';

/// Responde como `store_photos_v1` y sus comandos (20261231610000) sin una base.
/// Todo inventado.
class FakeStorePhotosService implements StorePhotosService {
  FakeStorePhotosService({
    List<StorePhotoItem>? items,
    this.daily = 3,
    this.offersShop = false,
  }) : missingPhoto = [...items ?? defaultItems];

  static const defaultItems = [
    StorePhotoItem(
        id: 'camara',
        name: 'Cámara 26x1.9/2.125 válvula de auto 48 mm',
        sku: '25247',
        stock: 3,
        price: 5500),
    StorePhotoItem(
        id: 'volante',
        name: 'Volante 42x34x24 170 mm con cubrecadena',
        sku: '23304',
        stock: 1,
        price: 36000),
    StorePhotoItem(
        id: 'maza',
        name: 'Maza trasera para disco, 36 hoyos, sellada',
        sku: '1203',
        stock: 1,
        price: 28000),
    StorePhotoItem(
        id: 'motor', name: 'Motor sellado 73 x 118 mm', stock: 1, price: 20000),
    StorePhotoItem(
        id: 'tija', name: 'Tija 25,4 x 400 mm negra', stock: 1, price: 18000),
  ];

  /// Las que faltan, en su orden.
  final List<StorePhotoItem> missingPhoto;
  final List<StorePhotoItem> taken = [];
  final int daily;
  final bool offersShop;
  Map<ShopPhoto, String> shop = {};

  final commands = <String>[];
  Object? loadError, saveError, markError, shopError;

  /// Mientras se sube.
  Completer<void>? uploading;

  /// Otra persona se la puso antes.
  bool hadPhoto = false;
  bool onSale = true;
  VoidCallback? changed;
  int following = 0;

  @override
  Future<StorePhotoList> load({bool more = false}) async {
    commands.add(more ? 'load more' : 'load');
    if (loadError case final error?) throw error;
    final left = more ? daily : (daily - taken.length).clamp(0, daily);
    return StorePhotoList(
      items: missingPhoto.take(left).toList(),
      taken: [...taken],
      waiting: missingPhoto.length,
      offersShop: offersShop,
    );
  }

  @override
  Future<StorePhotoOutcome> save(
      StorePhotoItem item, StorePhotoParcel parcel) async {
    commands.add('save ${item.id}'
        '${parcel.replaces == null ? '' : ' en vez de ${parcel.replaces}'}');
    await uploading?.future;
    if (saveError case final error?) throw error;
    final outcome = StorePhotoOutcome.photo(
        'https://ejemplo.invalid/${item.id}-${commands.length}.jpg',
        onSale: onSale,
        hadPhoto: hadPhoto);
    _settle(item, outcome);
    return outcome;
  }

  void _settle(StorePhotoItem item, StorePhotoOutcome? outcome) {
    missingPhoto.removeWhere((row) => row.id == item.id);
    taken.removeWhere((row) => row.id == item.id);
    outcome == null
        ? missingPhoto.insert(0, item.withOutcome(null))
        : taken.add(item.withOutcome(outcome));
  }

  @override
  Future<void> markMissing(StorePhotoItem item, {bool missing = true}) async {
    commands.add('${missing ? 'missing' : 'found'} ${item.id}');
    if (markError case final error?) throw error;
    _settle(item, missing ? const StorePhotoOutcome.missing() : null);
  }

  @override
  Future<Map<ShopPhoto, String>> shopPhotos() async => shop;

  @override
  Future<String> saveShopPhoto(ShopPhoto photo, Uint8List bytes) async {
    commands.add('shop ${photo.fileStem} ${bytes.length}');
    await uploading?.future;
    if (shopError case final error?) throw error;
    return shop[photo] = 'https://ejemplo.invalid/${photo.fileStem}.webp';
  }

  @override
  Future<AsyncCallback> follow(VoidCallback changed) async {
    following++;
    this.changed = changed;
    return () async {
      following--;
      this.changed = null;
    };
  }
}
