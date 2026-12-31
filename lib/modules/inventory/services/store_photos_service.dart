import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/constants/storage_constants.dart';
import '../../../shared/services/device_identity.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../website/services/website_media_service.dart';
import '../models/store_photos.dart';
import 'store_photo_studio.dart';

/// Una foto que va a la tienda, con el nombre que tendrá en el servidor: mandarla
/// de nuevo después de un corte no deja dos.
class StorePhotoParcel {
  StorePhotoParcel(this.jpeg, {this.replaces}) : name = const Uuid().v4();

  final Uint8List jpeg;

  /// La que se está repitiendo: otra que alguien haya puesto entretanto no se pisa.
  final String? replaces;
  final String name;
  FinishedPhoto? _finished;
  final _arrived = <String>{};
}

/// Lee, sube y anota las fotos de la tienda (20261231610000).
class StorePhotosService {
  StorePhotosService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  @visibleForTesting
  static Future<Uint8List?> Function()? debugPick;

  /// La cámara del teléfono, o un archivo en el computador. [saved] deja elegir una
  /// que ya se sacó.
  static Future<Uint8List?> pick({bool saved = false}) async {
    if (debugPick case final pick?) return pick();
    if (!DeviceIdentity.isPhone) return (await ImageService.pickImage())?.bytes;
    final shot = await ImagePicker()
        .pickImage(source: saved ? ImageSource.gallery : ImageSource.camera);
    return shot?.readAsBytes();
  }

  Future<StorePhotoList> load({bool more = false}) async =>
      StorePhotoList.fromMap(await _supabase
          .rpc<Object?>('store_photos_v1', params: {'p_more': more}));

  /// La sube y queda puesta en el producto. Devuelve cómo quedó.
  Future<StorePhotoOutcome> save(
      StorePhotoItem item, StorePhotoParcel parcel) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) throw StateError('store photos without a shop');
    final photo =
        parcel._finished ??= await StorePhotoStudio.finish(parcel.jpeg);
    final (main, light) = await (
      _upload(parcel, '${StorageFolders.productMain}/$tenant', photo.main),
      _upload(
          parcel, '${StorageFolders.productOptimized}/$tenant', photo.light),
    ).wait;
    final raw = await _supabase.rpc<Object?>('store_photo_save_v1', params: {
      'p_product_id': item.id,
      'p_image_url': main,
      'p_image_url_optimized': light,
      'p_fingerprint': photo.fingerprint,
      'p_replaces': parcel.replaces,
    });
    if (raw is! Map) throw const FormatException('store_photo_save_v1');
    return StorePhotoOutcome.photo(
      raw['image'] as String?,
      onSale: raw['state'] == 'venta',
      hadPhoto: raw['saved'] != true,
    );
  }

  Future<String> _upload(
      StorePhotoParcel parcel, String folder, Uint8List jpeg) async {
    final path = '$folder/store-photo-${parcel.name}.jpg';
    if (!parcel._arrived.contains(path)) {
      try {
        await _supabase.storage.from(StorageConfig.defaultBucket).uploadBinary(
              path,
              jpeg,
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                cacheControl: '31536000',
              ),
            );
      } on StorageException catch (error) {
        // Llegó y se perdió la respuesta: el nombre es sólo de esta foto.
        if (error.statusCode != '409' && error.error != 'Duplicate') rethrow;
      }
      parcel._arrived.add(path);
    }
    return ImageService.publicUrlFor(StorageConfig.defaultBucket, path);
  }

  /// «No está», o al final sí.
  Future<void> markMissing(StorePhotoItem item, {bool missing = true}) =>
      _supabase.rpc<Object?>('store_photo_missing_v1',
          params: {'p_product_id': item.id, 'p_missing': missing});

  /// Llama a [changed] cuando alguien cambia un producto. Devuelve cómo dejar de
  /// escuchar.
  Future<AsyncCallback> follow(VoidCallback changed) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) return () async {};
    final changes = await TenantTableChanges.instance.listen(
      client: _supabase,
      tenantId: tenant,
      table: 'products',
      readRows: false,
      onChange: (_) => changed(),
      onReload: changed,
    );
    return () async => changes.unsubscribe();
  }

  /// La última de cada una, en los medios del sitio.
  Future<Map<ShopPhoto, String>> shopPhotos() async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) return const {};
    final media = WebsiteMediaService(client: _supabase);
    final found = <ShopPhoto, String>{};
    for (final (photo, assets) in await Future.wait([
      for (final photo in ShopPhoto.values)
        media
            .listWebVariants(photo.fileStem, tenant)
            .then((assets) => (photo, assets)),
    ])) {
      if (assets.isEmpty) continue;
      assets.sort((a, b) =>
          (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      found[photo] = assets.first.publicUrl;
    }
    return found;
  }

  /// Queda en los medios del sitio, como cualquier imagen que se sube en el editor.
  Future<String> saveShopPhoto(ShopPhoto photo, Uint8List bytes) async =>
      (await WebsiteMediaService(client: _supabase).uploadImage(
        bytes: await StorePhotoStudio.whole(bytes),
        fileName: '${photo.fileStem}.jpg',
        operation: 'shop_photo',
      ))
          .publicUrl;
}
