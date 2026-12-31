import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/constants/storage_constants.dart';
import 'package:vinabike_erp/shared/services/image_service.dart';

/// La base deja cambiar sólo las fotos propias y las reconoce por el número del
/// taller que lleva la ruta (20261231720000). Los productos, las categorías, los
/// clientes y el logo subían sin él (R-377).
void main() {
  const shop = '00000000-0000-4000-8000-000000000001';

  String folder(String path, {String? of = shop, String? bucket}) =>
      ImageService.folderOfShop(
          bucket ?? StorageConfig.defaultBucket, path, of);

  test('una carpeta que no dice de qué taller es lo lleva al final', () {
    for (final path in const [
      StorageFolders.productMain,
      StorageFolders.productOptimized,
      StorageFolders.productGallery,
      StorageFolders.categories,
      StorageFolders.customers,
      'company_logos',
    ]) {
      expect(folder(path), '$path/$shop');
    }
  });

  test('la que ya lo dice queda igual', () {
    expect(folder('suppliers/$shop/abc'), 'suppliers/$shop/abc');
    expect(folder('website/$shop'), 'website/$shop');
  });

  test('sin taller, o en otro espacio, no se toca', () {
    expect(
        folder('inventory/products/main', of: null), 'inventory/products/main');
    expect(
        folder('inventory/products/main', of: ''), 'inventory/products/main');
    expect(folder('lo-que-sea', bucket: 'otro'), 'lo-que-sea');
  });
}
