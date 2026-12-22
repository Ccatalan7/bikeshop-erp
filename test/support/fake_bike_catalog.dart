import 'package:vinabike_erp/shared/models/bike_catalog_models.dart';
import 'package:vinabike_erp/shared/services/bike_catalog_service.dart';

/// El catálogo de modelos, de mentira: contesta por marca y anota qué le pidieron.
class FakeBikeCatalog extends BikeCatalogService {
  FakeBikeCatalog(this.models);
  final List<BikeCatalogEntry> models;
  final asked = <String>[];

  @override
  Future<List<BikeCatalogEntry>> versionsOf(String brand,
      [String model = '']) async {
    asked.add('$brand $model');
    return [
      for (final entry in models)
        if (entry.brand.toLowerCase() == brand.trim().toLowerCase()) entry
    ];
  }

  @override
  Future<BikeCatalogEntry?> getBikeById(String id) async =>
      models.where((entry) => entry.id == id).firstOrNull;
}

/// Una ficha de fábrica como la guarda la base al leer una foto.
BikeCatalogEntry factorySheet(
  String id,
  String name,
  String years,
  Map<String, String> facts, {
  String brand = 'Trek',
  Map<String, Object> disputed = const {},
}) =>
    BikeCatalogEntry(
      id: id,
      brand: brand,
      modelName: name,
      modelYear: int.parse(years.substring(0, 4)),
      dataSource: 'web',
      fullSpecsJson: {
        'facts': {
          for (final fact in {
            'brand': brand,
            'model': name.split(' Gen').first,
            'years': years,
            ...facts
          }.entries)
            fact.key: {'value': fact.value, 'evidence': 'en la ficha'}
        },
        'disputed': disputed,
      },
    );
