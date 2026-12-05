import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A click in «Catálogo de la tienda» reloaded every product of the ERP
/// (`InventoryService.refresh`: all columns, pages of 80) on top of the
/// catalog's own reload: 34 clicks of «vender en la web» were 25 reloads and
/// about 1.700 requests in eight minutes (2026-12-05). The product list
/// follows the database's notices by itself (`TenantTableChanges` on
/// `products`): a changed row is read again, a write over many reloads it.
void main() {
  test('a catalog write does not reload the whole inventory', () {
    final workspace = File(
      'lib/modules/website/catalog/website_catalog_workspace.dart',
    ).readAsStringSync();
    expect(
        workspace, isNot(contains('shared/services/inventory_service.dart')));
    expect(workspace, isNot(contains('.refresh()')));
  });

  test('the inventory still follows the product notices', () {
    final inventory = File(
      'lib/shared/services/inventory_service.dart',
    ).readAsStringSync();
    expect(inventory, contains("table: 'products'"));
    expect(inventory, contains('_upsertLocalProduct(updatedProduct)'));
    expect(inventory, contains('onReload:'));
  });
}
