import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/inventory/models/inventory_models.dart';

/// «Stock bajo» es una sola regla en todo el ERP: queda algo y no pasa del
/// mínimo. La lista de Inventario y el asistente la calculan en la base
/// (`inventory_catalog_page_v1`); la ficha no puede decir otra cosa.
void main() {
  Product product({required int stock, int minimum = 2}) => Product(
        id: 'p',
        tenantId: 'tenant',
        name: 'Cámara',
        sku: 'CAM',
        price: 100,
        cost: 50,
        inventoryQty: stock,
        minStockLevel: minimum,
      );

  test('lo agotado no es stock bajo', () {
    expect(product(stock: 0).isOutOfStock, isTrue);
    expect(product(stock: 0).isLowStock, isFalse);
    expect(product(stock: -1).isOutOfStock, isTrue);
    expect(product(stock: -1).isLowStock, isFalse);
  });

  test('bajo es tener algo sin pasar del mínimo', () {
    expect(product(stock: 1).isLowStock, isTrue);
    expect(product(stock: 2).isLowStock, isTrue);
    expect(product(stock: 3).isLowStock, isFalse);
    expect(product(stock: 1).isOutOfStock, isFalse);
  });

  test('con mínimo cero nada con stock está bajo', () {
    expect(product(stock: 1, minimum: 0).isLowStock, isFalse);
    expect(product(stock: 0, minimum: 0).isLowStock, isFalse);
  });
}
