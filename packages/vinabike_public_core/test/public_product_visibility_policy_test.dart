import 'package:test/test.dart';
import 'package:vinabike_public_core/shared/models/product.dart';
import 'package:vinabike_public_core/shared/models/public_product_visibility_policy.dart';

Product _product({required int stock, bool trackStock = true}) => Product(
  id: 'p-$stock-$trackStock',
  name: 'Bicicleta',
  sku: 'B-$stock',
  price: 149990,
  cost: 90000,
  stockQuantity: stock,
  trackStock: trackStock,
  category: ProductCategory.bicycles,
  imageUrl: 'https://example.invalid/b.jpg',
  createdAt: DateTime.utc(2026, 11, 30),
  updatedAt: DateTime.utc(2026, 11, 30),
);

/// «Available only» is what the visitor can buy today: in stock, without
/// stock control, or sold out but sold by the cart with a dispatch time
/// (2026-11-30: the home's «Bicicletas» tab was lost, every kids' bike being
/// sold that way while the catalog listed them).
void main() {
  const available = PublicProductVisibilityPolicy(
    stockPolicy: PublicCatalogStockPolicy.availableOnly,
    requireImage: false,
    requireVisibleCategory: false,
    includeUncategorized: true,
  );

  test('available only keeps what is in stock or has no stock control', () {
    expect(available.allowsProduct(_product(stock: 2)), isTrue);
    expect(
      available.allowsProduct(_product(stock: 0, trackStock: false)),
      isTrue,
    );
  });

  test('available only leaves out what is sold out, unless the cart sells '
      'it on order', () {
    expect(available.allowsProduct(_product(stock: 0)), isFalse);
    expect(
      available.allowsProduct(_product(stock: 0), soldOnOrder: true),
      isTrue,
    );
  });

  test('«out of stock only» and «all» do not change with it', () {
    final soldOut = available.copyWith(
      stockPolicy: PublicCatalogStockPolicy.outOfStockOnly,
    );
    expect(soldOut.allowsProduct(_product(stock: 0)), isTrue);
    expect(
      soldOut.allowsProduct(_product(stock: 2), soldOnOrder: true),
      isFalse,
    );
    final all = available.copyWith(stockPolicy: PublicCatalogStockPolicy.all);
    expect(all.allowsProduct(_product(stock: 0)), isTrue);
  });
}
