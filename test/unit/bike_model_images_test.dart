import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_model_images.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_model_image_editor.dart';

Map<String, dynamic> row(String key,
        {bool unique = true, String tenant = 'tenant'}) =>
    {
      'tenant_id': tenant,
      'brand_id': 'brand',
      'model_id': 'model',
      'brand': 'Trek',
      'model': 'Marlin 5',
      'unique_name': unique,
      'color_key': key,
      'object_path': '$tenant/models/model/$key/a.jpg',
    };

Bike bike(
        {String tenant = 'tenant',
        String? brandId,
        String? modelId,
        String brand = 'Trek',
        String name = 'Marlin 5',
        String? color = 'Negra'}) =>
    Bike(
        tenantId: tenant,
        customerId: 'client',
        brandId: brandId,
        modelId: modelId,
        brand: brand,
        model: name,
        color: color);

void main() {
  test('color conserva orden, terminación y tonos, sin aproximar', () {
    expect(bikeColorKey('  Negra / Verde '), 'negro-verde');
    expect(bikeColorKey('Negro verde'), bikeColorKey('NEGRA/Verde'));
    expect(bikeColorKey('Plmomo con Naranjo'), 'gris-naranjo');
    expect(bikeColorKey('Rojo y negro'), bikeColorKey('Roja/Negra'));
    expect(bikeColorKey('Negro con letras verdes'), 'negro-letras-verdes');
    expect(bikeColorKey('Azul cromado'), 'azul-cromado');
    expect(bikeColorKey('AZUL eléctrico'), 'azul-electrico');
    expect(bikeColorKey('marfil'), isNot(bikeColorKey('marfil / rojo')));
    expect(bikeColorKey('roja / gris'), isNot(bikeColorKey('gris roja')));
    expect(bikeColorKey('naranja'), 'naranjo');
    expect(bikeColorKey(null), 'sin-color');
    expect(bikeColorKey('  '), 'sin-color');
    expect(bikeColorKey('---'), '');
  });
  test('reutiliza la misma referencia por ID y nombre único en el taller', () {
    final index = BikeModelImages.fromRows(
        'tenant', [row('negro'), row('azul'), row('sin-color')]);
    final ref = index.resolve(bike(modelId: 'model', brandId: 'brand'));
    expect(ref, 'tenant/models/model/negro/a.jpg');
    expect(
        index.resolve(bike(brand: ' TREK ', name: 'marlin 5', color: 'NEGRO')),
        ref);
    expect(
        index.resolve(bike(color: 'azul')), 'tenant/models/model/azul/a.jpg');
    expect(index.resolve(bike(color: null)),
        'tenant/models/model/sin-color/a.jpg');
    expect(index.resolve(bike(color: 'azul marino')), isNull);
    expect(index.resolve(bike(color: 'azul negro')), isNull);
    expect(index.resolve(bike(modelId: 'otra')), isNull);
    expect(index.resolve(bike(brandId: 'otra')), isNull);
    expect(index.resolve(bike(brand: 'Otra')), isNull);
    expect(index.resolve(bike(name: 'Marlin')), isNull);
    expect(index.resolve(bike(tenant: 'otro')), isNull);
  });
  test('una carpeta con el nombre de antes sirve, y cede ante la de hoy', () {
    final index = BikeModelImages.fromRows(
        'tenant', [row('gris-con-naranjo'), row('negro-rosa')]);
    expect(index.resolve(bike(color: 'Gris y naranjo')),
        'tenant/models/model/gris-con-naranjo/a.jpg');
    expect(index.resolve(bike(color: 'Negra/Rosada')),
        'tenant/models/model/negro-rosa/a.jpg');
    for (final rows in [
      [row('gris-con-naranjo'), row('gris-naranjo')],
      [row('gris-naranjo'), row('gris-con-naranjo')],
    ]) {
      final both = BikeModelImages.fromRows('tenant', rows);
      expect(both.variants('model'),
          {'gris-naranjo': 'tenant/models/model/gris-naranjo/a.jpg'});
    }
  });
  test('un homónimo, una ruta ajena y una fila ajena nunca son alternativas',
      () {
    final index = BikeModelImages.fromRows('tenant', [
      row('negro', unique: false),
      row('azul', tenant: 'otro'),
      {...row('blanco'), 'object_path': 'tenant/models/otro/blanco/a.jpg'}
    ]);
    expect(index.resolve(bike()), isNull);
    expect(index.resolve(bike(modelId: 'model')), isNotNull);
    expect(index.variants('model').keys, ['negro']);
  });
  test(
      'una imagen elegida se centra sin recortar y no se publica el archivo original',
      () {
    final input = img.Image(width: 200, height: 40);
    img.fill(input, color: img.ColorRgb8(255, 0, 0));
    final result = img.decodeJpg(frameBikeReference(img.encodePng(input)))!;
    expect((result.width, result.height), (1200, 800));
    expect(result.getPixel(0, 400).g, lessThan(10));
    expect(result.getPixel(1199, 400).g, lessThan(10));
    expect(result.getPixel(600, 260).g, greaterThan(245));
    expect(result.getPixel(600, 540).g, greaterThan(245));
    expect(result.exif.isEmpty, isTrue);
  });
}
