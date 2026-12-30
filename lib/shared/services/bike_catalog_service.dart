import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/bike_catalog_models.dart';

/// El catálogo de modelos de fábrica (`bike_catalog`). Es de todos los talleres: lo
/// llena el servidor con lo que dice la página de cada modelo al leer la foto de una
/// bici, y aquí sólo se lee.
class BikeCatalogService {
  late final SupabaseClient _supabase = Supabase.instance.client;

  /// Las versiones conocidas de un modelo, la más nueva primero: «Marlin 5» trae
  /// «Marlin 5 Gen 3» de 2026 y «Marlin 5 Gen 2» de 2022. Sin [model], todas las de
  /// la marca.
  Future<List<BikeCatalogEntry>> versionsOf(String brand,
      [String model = '']) async {
    // En el filtro, un signo calza con cualquier letra.
    String like(String text) =>
        text.trim().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '%');
    final rows = await _supabase
        .from('bike_catalog')
        .select()
        .ilike('brand', like(brand))
        .ilike('model_name', '${like(model)}%')
        .order('model_year', ascending: false)
        .order('model_name', ascending: true)
        .limit(200);
    return [for (final row in rows) BikeCatalogEntry.fromJson(row)];
  }

  Future<BikeCatalogEntry?> getBikeById(String id) async {
    final row = await _supabase
        .from('bike_catalog')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : BikeCatalogEntry.fromJson(row);
  }
}
