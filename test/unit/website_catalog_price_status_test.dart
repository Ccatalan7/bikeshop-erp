import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_catalog_price_status.dart';

/// What the panel says under «Precio del catálogo»: the operator learns from
/// it, without opening the site, whether the words are being shown.
void main() {
  const onSale = <String, double>{'frenos': 4000, 'luz': 10000};

  test('nothing to say without products and without the placeholder', () {
    final status = websiteCatalogPriceStatus(
      productIds: const [],
      mode: 'sum',
      asked: false,
      onSale: const {},
    );
    expect(status.message, isEmpty);
    expect(status.warns, isFalse);
  });

  test('words that ask for a price without a product are not shown', () {
    final status = websiteCatalogPriceStatus(
      productIds: const [],
      mode: 'sum',
      asked: true,
      onSale: const {},
    );
    expect(status.message, contains('no hay producto elegido'));
    expect(status.warns, isTrue);
  });

  test('a product without the placeholder in the words is said', () {
    final status = websiteCatalogPriceStatus(
      productIds: const ['frenos'],
      mode: 'sum',
      asked: false,
      onSale: onSale,
    );
    expect(status.message,
        'Falta escribir {precio} en el texto: ahí va el precio.');
    expect(status.warns, isTrue);
  });

  test('says the price the site reads today', () {
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['frenos'],
        mode: 'sum',
        asked: true,
        onSale: onSale,
      ),
      (message: r'Hoy se lee $4.000.', warns: false),
    );
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['frenos', 'luz'],
        mode: 'sum',
        asked: true,
        onSale: onSale,
      ).message,
      r'Hoy se lee $14.000.',
    );
  });

  test(
      'a «desde» goes on with the products on sale and says which do not '
      'count', () {
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['luz', 'agotada'],
        mode: 'lowest',
        asked: true,
        onSale: onSale,
      ),
      (
        message:
            r'Hoy se lee $10.000 (1 que hoy no se puede comprar no cuenta).',
        warns: false,
      ),
    );
  });

  test('a pack missing a product warns that the site does not show it', () {
    final pack = websiteCatalogPriceStatus(
      productIds: const ['luz', 'agotada'],
      mode: 'sum',
      asked: true,
      onSale: onSale,
    );
    expect(pack.message, contains('1 de 2 no se puede comprar'));
    expect(pack.warns, isTrue);
    final single = websiteCatalogPriceStatus(
      productIds: const ['agotada'],
      mode: 'sum',
      asked: true,
      onSale: onSale,
    );
    expect(single.message, contains('el producto no se puede comprar'));
    expect(single.warns, isTrue);
  });

  test('counts the quantities of each product', () {
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['frenos', 'luz'],
        quantities: const {'frenos': 2},
        mode: 'sum',
        asked: true,
        onSale: onSale,
      ).message,
      r'Hoy se lee $18.000.',
    );
  });

  test('while reading and when the read fails', () {
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['luz'],
        mode: 'sum',
        asked: true,
        onSale: null,
      ),
      (message: 'Leyendo el precio…', warns: false),
    );
    expect(
      websiteCatalogPriceStatus(
        productIds: const ['luz'],
        mode: 'sum',
        asked: true,
        onSale: null,
        failed: true,
      ),
      (message: 'No se pudo leer el precio ahora.', warns: true),
    );
  });
}
