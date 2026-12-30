import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/image_service.dart';
import '../../../shared/utils/row_search.dart';
import '../config/bike_colors.dart';
import '../models/bikeshop_models.dart';
import 'bike_identity_draft.dart';

/// La variante de pintura de una imagen: el orden, el acabado y las letras cuentan, y
/// cómo se unen los colores no («Rojo/negro» y «Rojo y negro» son la misma). Sin color
/// tiene la suya.
String bikeColorKey(String? value) {
  if (value == null || value.trim().isEmpty) return 'sin-color';
  final read = BikeColors.read(value);
  return foldSearchText(
          read.whole ? read.all.map((color) => color.name).join(' ') : value)
      .split(RegExp('[^a-z0-9]+'))
      .where((word) => word.isNotEmpty && word != 'y' && word != 'con')
      .map((word) => switch (word) {
            'negra' => 'negro',
            'blanca' => 'blanco',
            'roja' => 'rojo',
            'morada' => 'morado',
            'naranja' => 'naranjo',
            'plmomo' || 'plomo' => 'gris',
            _ => word,
          })
      .join('-');
}

String _name(String? value) => value?.trim().toLowerCase() ?? '';

/// No customer ID, bike ID, technical data or job photos live in this index.
/// The view resolves uniqueness *before* joining images, including names
/// belonging to a second model with no image yet.
class BikeModelImages {
  BikeModelImages.fromRows(this.tenantId, Iterable<Map<String, dynamic>> rows) {
    for (final row in rows) {
      if (row['tenant_id'] != tenantId) continue;
      final id = row['model_id'] as String;
      final folder = row['color_key'] as String;
      final path = row['object_path'] as String;
      if (!path.startsWith('$tenantId/models/$id/$folder/')) continue;
      // Una carpeta de antes («gris-con-naranjo») cede ante la que lleva el nombre de hoy.
      final key = bikeColorKey(folder), paths = _paths[id] ??= {};
      if (folder == key || !paths.containsKey(key)) paths[key] = path;
      _brands[id] = row['brand_id'] as String;
      if (row['unique_name'] == true) {
        _byName[(_name(row['brand']), _name(row['model']))] = id;
      }
    }
  }

  final String tenantId;
  final _paths = <String, Map<String, String>>{};
  final _byName = <(String, String), String>{};
  final _brands = <String, String>{};

  Map<String, String> variants(String modelId) =>
      Map.unmodifiable(_paths[modelId] ?? const <String, String>{});

  String? resolve(Bike bike) {
    if (bike.tenantId != tenantId) return null;
    var id = bike.modelId;
    if (id == null || id.isEmpty) {
      final name = (_name(bike.brand), _name(bike.model));
      if (name.$1.isEmpty || name.$2.isEmpty) return null;
      id = _byName[name];
    }
    if (id == null || (bike.brandId != null && bike.brandId != _brands[id])) {
      return null;
    }
    return _paths[id]?[bikeColorKey(bike.color)];
  }

  static Future<BikeModelImages> load(String tenantId,
      {String? modelId}) async {
    if (tenantId.isEmpty) throw StateError('Sin taller');
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) throw StateError('Sin sesión');
    final rows = <Map<String, dynamic>>[];
    const page = 500;
    while (true) {
      var query = client
          .from('bike_model_reference_images')
          .select()
          .eq('tenant_id', tenantId);
      if (modelId != null) query = query.eq('model_id', modelId);
      final batch = await query
          .order('model_id', ascending: true)
          .order('color_key', ascending: true)
          .range(rows.length, rows.length + page - 1);
      if (userId != client.auth.currentUser?.id) {
        throw StateError('Sesión distinta');
      }
      rows.addAll(batch);
      if (batch.length < page) break;
    }
    return BikeModelImages.fromRows(tenantId, rows);
  }

  static String url(String path) =>
      ImageService.publicUrlFor(kBikeImagesBucket, path);

  // An explicit replacement is visible in every mounted directory or panel.
  static final changes = ValueNotifier<int>(0);

  static Future<void> replace(
      BikeModel model, String color, Uint8List jpeg) async {
    final key = bikeColorKey(color);
    final id = model.id;
    if (id == null ||
        id.isEmpty ||
        model.tenantId.isEmpty ||
        key.isEmpty ||
        key.length > 128) {
      throw ArgumentError('Modelo o color inválido');
    }
    await ImageService.uploadBytesToPath(
      bucket: kBikeImagesBucket,
      objectPath: '${model.tenantId}/models/$id/$key/${const Uuid().v4()}.jpg',
      bytes: jpeg,
      contentType: 'image/jpeg',
    );
    changes.value++;
  }
}
