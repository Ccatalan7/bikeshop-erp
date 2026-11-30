import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';

/// A row of the public catalog read, with its offer without stock merged in
/// as the page reads merge it (`on_order`, `sold_out_offer`).
Map<String, dynamic> _row(
  String id,
  num price, {
  num? websitePrice,
  int stock = 3,
  bool service = false,
  Map<String, dynamic>? onOrder,
  String? soldOutOffer,
}) => {
  'id': id,
  'name': 'Producto $id',
  'sku': id.toUpperCase(),
  'price': price,
  'website_price': ?websitePrice,
  'stock_quantity': stock,
  'inventory_qty': stock,
  'track_stock': !service,
  'product_type': service ? 'service' : 'product',
  'on_order': ?onOrder,
  'sold_out_offer': ?soldOutOffer,
};

void main() {
  const catalog = <String, double>{
    'frenos': 4000,
    'luz': 10000,
    'trasera': 6000,
    'oferta': 15990,
    'consultar': 0,
  };
  double? read(String id) => catalog[id];

  group('the price a text takes from the catalog', () {
    test('goes where the words say, written like a designed price', () {
      expect(
        WebsiteCatalogPrice.words('Frenos al día antes del 7: {precio}', {
          'priceProductIds': ['frenos'],
        }, read),
        r'Frenos al día antes del 7: $4.000',
      );
      expect(WebsiteCatalogPrice.format(1084990), r'$1.084.990');
      expect(WebsiteCatalogPrice.format(990), r'$990');
      expect(WebsiteCatalogPrice.format(139990.4), r'$139.990');
    });

    test('of several products is their sum unless the cheapest is asked', () {
      final pack = {
        'priceProductIds': ['frenos', 'luz', 'trasera'],
      };
      expect(WebsiteCatalogPrice.amount(pack, read), 20000);
      expect(
        WebsiteCatalogPrice.amount({...pack, 'priceMode': 'lowest'}, read),
        4000,
      );
      expect(WebsiteCatalogPrice.mode({...pack, 'priceMode': 'x'}), 'sum');
    });

    test('a pack missing one of its products has no price; a «desde» goes '
        'on with the ones on sale', () {
      final pack = {
        'priceProductIds': ['luz', 'agotado'],
      };
      expect(WebsiteCatalogPrice.amount(pack, read), isNull);
      expect(
        WebsiteCatalogPrice.amount({...pack, 'priceMode': 'lowest'}, read),
        10000,
      );
      expect(
        WebsiteCatalogPrice.amount({
          'priceProductIds': ['agotado'],
          'priceMode': 'lowest',
        }, read),
        isNull,
      );
    });

    test('a product without a price gives none', () {
      expect(
        WebsiteCatalogPrice.amount({
          'priceProductIds': ['consultar'],
        }, read),
        isNull,
      );
      expect(
        WebsiteCatalogPrice.amount({
          'priceProductIds': ['luz', 'consultar'],
        }, read),
        isNull,
      );
    });

    test('words that ask for no price come back as written', () {
      expect(
        WebsiteCatalogPrice.words('Ver la ruta y qué llevar', {
          'priceProductIds': ['frenos'],
        }, read),
        'Ver la ruta y qué llevar',
      );
      expect(
        WebsiteCatalogPrice.words('Sin productos', const {}, read),
        'Sin productos',
      );
    });

    test('words that ask for a price nobody can say are not shown', () {
      expect(
        WebsiteCatalogPrice.words('Desde {precio}.', const {}, read),
        isNull,
      );
      expect(
        WebsiteCatalogPrice.words('Desde {precio}.', {
          'priceProductIds': ['agotado'],
        }, read),
        isNull,
      );
    });

    test('counts a product as many times as the layer says', () {
      // Two brakes and two derailleurs, each charged on its own.
      final pack = {
        'priceProductIds': ['frenos', 'luz'],
        'priceQuantities': {'frenos': 2},
      };
      expect(WebsiteCatalogPrice.amount(pack, read), 18000);
      expect(
        WebsiteCatalogPrice.amount({
          ...pack,
          'priceMode': 'lowest',
          'priceQuantities': {'frenos': 3},
        }, read),
        10000,
      );
      expect(
        WebsiteCatalogPrice.words('Por separado {precio}', pack, read),
        r'Por separado $18.000',
      );
    });

    test('quantities are whole numbers from 2 to 99; the rest count once', () {
      expect(
        WebsiteCatalogPrice.decodeQuantities({
          ' frenos ': 2,
          'luz': 2.4,
          'trasera': '3',
          'uno': 1,
          'cero': 0,
          'mucho': 500,
          'raro': 'dos',
          '': 4,
        }),
        {'frenos': 2, 'luz': 2, 'trasera': 3, 'mucho': 99},
      );
      expect(WebsiteCatalogPrice.decodeQuantities({'uno': 1}), isNull);
      expect(WebsiteCatalogPrice.decodeQuantities(['frenos']), isNull);
      expect(WebsiteCatalogPrice.quantities(const {}), isEmpty);
    });

    test('every place of the words gets the price', () {
      expect(
        WebsiteCatalogPrice.words('{precio} hoy, {precio} mañana', {
          'priceProductIds': ['luz'],
        }, read),
        r'$10.000 hoy, $10.000 mañana',
      );
    });

    test('the products are read in order, without blanks or repeats', () {
      expect(
        WebsiteCatalogPrice.productIds({
          'priceProductIds': [' luz ', '', null, 'frenos', 'luz', 7],
        }),
        ['luz', 'frenos', '7'],
      );
      expect(
        WebsiteCatalogPrice.productIds({'priceProductIds': 'luz'}),
        isEmpty,
      );
      expect(WebsiteCatalogPrice.productIds(const {}), isEmpty);
    });
  });

  group('what a visitor pays today for a product', () {
    test('is the price for the site when it has one, the catalog\'s '
        'otherwise', () {
      expect(WebsiteCatalogPrice.priceOfRow(_row('a', 20000)), 20000);
      expect(
        WebsiteCatalogPrice.priceOfRow(_row('a', 20000, websitePrice: 15990)),
        15990,
      );
    });

    test('a service has no stock to run out of', () {
      expect(
        WebsiteCatalogPrice.priceOfRow(
          _row('frenos', 4000, stock: 0, service: true),
        ),
        4000,
      );
    });

    test('sold out counts only when it is sold with a dispatch time the '
        'cart takes', () {
      expect(
        WebsiteCatalogPrice.priceOfRow(_row('a', 511990, stock: 0)),
        isNull,
      );
      expect(
        WebsiteCatalogPrice.priceOfRow(
          _row(
            'a',
            511990,
            stock: 0,
            soldOutOffer: 'on_order',
            onOrder: {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 2},
          ),
        ),
        511990,
      );
      // Offered on order, but the database allows none now.
      expect(
        WebsiteCatalogPrice.priceOfRow(
          _row(
            'a',
            511990,
            stock: 0,
            soldOutOffer: 'on_order',
            onOrder: {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 0},
          ),
        ),
        isNull,
      );
      // Quoted without stock: a price to ask for, not one to pay.
      expect(
        WebsiteCatalogPrice.priceOfRow(
          _row('a', 511990, stock: 0, soldOutOffer: 'quote'),
        ),
        isNull,
      );
    });

    test('the offer without stock can come apart from the row', () {
      final soldOut = _row('a', 149990, stock: 0);
      expect(
        WebsiteCatalogPrice.priceOfRow(
          soldOut,
          offer: {
            'mode': 'on_order',
            'leadDaysMin': 3,
            'leadDaysMax': 5,
            'maxQuantity': 2,
          },
        ),
        149990,
      );
      expect(
        WebsiteCatalogPrice.priceOfRow(soldOut, offer: {'mode': 'quote'}),
        isNull,
      );
      expect(WebsiteCatalogPrice.priceOfRow(soldOut, offer: null), isNull);
      // In stock, the offer changes nothing.
      expect(
        WebsiteCatalogPrice.priceOfRow(
          _row('a', 149990),
          offer: {'mode': 'quote'},
        ),
        149990,
      );
    });

    test('a product without a price has none («Consultar»)', () {
      expect(WebsiteCatalogPrice.priceOfRow(_row('a', 0)), isNull);
    });
  });

  group('a canvas layer', () {
    test('carries a price in a text or in a button, never in another kind', () {
      const ids = ['luz'];
      expect(
        WebsiteCatalogPrice.layerProductIds({
          'type': 'text',
          'priceProductIds': ids,
        }),
        ids,
      );
      expect(
        WebsiteCatalogPrice.layerProductIds({
          'type': 'button',
          'priceProductIds': ids,
        }),
        ids,
      );
      for (final type in ['image', 'shape', 'product', 'productsGallery', '']) {
        expect(
          WebsiteCatalogPrice.layerProductIds({
            'type': type,
            'priceProductIds': ids,
          }),
          isEmpty,
          reason: type,
        );
      }
      expect(WebsiteCatalogPrice.layerWordsKey({'type': 'text'}), 'text');
      expect(WebsiteCatalogPrice.layerWordsKey({'type': 'button'}), 'label');
      expect(WebsiteCatalogPrice.layerWordsKey({'type': 'image'}), isNull);
    });
  });
}
