import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// Qué cuenta como oferta de lo que el navegador del ERP leyó en la tienda de
/// un proveedor (R-81, 2026-12-13).

SupplierStoreBrowserOffer _offer(String name, {String? brand, double? price}) =>
    SupplierStoreBrowserOffer(name: name, brand: brand, price: price);

void main() {
  group('las palabras de la búsqueda', () {
    test('son las mismas que usa la base', () {
      expect(
        supplierStockQueryTokens('Motor  SELLADO de 118 mm'),
        <String>['motor', 'sellado', '118'],
      );
      expect(
        supplierStockQueryTokens('neumático 27,5'),
        <String>['neumatico', '27.5'],
      );
      expect(supplierStockQueryTokens(' de la y '), isEmpty);
    });
  });

  group('lo leído de una página', () {
    test('trae primero lo que tiene todas las palabras', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          _offer('EJE CENTRO SELLADO 68X118', brand: 'NECO'),
          _offer('MOTOR SELLADO 68X118 CUADRADO', brand: 'VP'),
          _offer('MOTOR SELLADO 68X113'),
          _offer('PEDAL PLATAFORMA'),
        ],
        'motor sellado 118',
      );
      expect(
        ranked.map((offer) => '${offer.name}|${offer.partial}'),
        <String>[
          'MOTOR SELLADO 68X118 CUADRADO|false',
          // Le falta «motor»: el proveedor lo llama de otra forma. Es la más
          // cercana, y viaja marcada.
          'EJE CENTRO SELLADO 68X118|true',
        ],
      );
    });

    test('una medida que no calza no es el producto, tenga lo que tenga', () {
      // 68/113 no es 118: la identidad manda sobre el stock.
      expect(
        rankSupplierStoreOffers(
          <SupplierStoreBrowserOffer>[_offer('MOTOR SELLADO 68X113')],
          'motor sellado 118',
        ),
        isEmpty,
      );
    });

    test('lo que el buscador trajo de más se descarta', () {
      // Medido el 2026-12-13: una tienda contestó «cámara 29» con llantas 29.
      expect(
        rankSupplierStoreOffers(
          <SupplierStoreBrowserOffer>[
            _offer('Alexrims Llanta EMC30 SSE 29 " 32h', price: 53910),
          ],
          'camara 29',
        ),
        isEmpty,
      );
    });

    test('plural y singular son la misma palabra, con o sin tilde', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          _offer('CÁMARA 29X2.10 VÁLVULA PRESTA'),
          _offer('Motor sellado 68/118'),
        ],
        'cámaras 29',
      );
      expect(ranked.single.name, 'CÁMARA 29X2.10 VÁLVULA PRESTA');
      expect(
        rankSupplierStoreOffers(
          <SupplierStoreBrowserOffer>[_offer('Motor sellado 68/118')],
          'motores sellados 118',
        ).single.partial,
        isFalse,
      );
    });

    test('la marca y el código también identifican', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          const SupplierStoreBrowserOffer(
            name: 'PASTILLA FRENO DISCO A10YS',
            brand: 'TEKTRO',
            sku: '17977',
          ),
        ],
        'pastilla tektro',
      );
      expect(ranked.single.partial, isFalse);
    });

    test('no repite la misma fila ni pasa del tope', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          for (var index = 0; index < 12; index += 1)
            _offer('CADENA 11V MODELO $index', price: 1000.0 + index),
          _offer('CADENA 11V MODELO 0', price: 1000),
        ],
        'cadena 11v',
      );
      expect(ranked, hasLength(SupplierStoreBrowserReading.maxOffers));
    });
  });

  group('el buscador corto de un portal', () {
    test('la frase que no cabe se busca por su comienzo y sus palabras', () {
      // El buscador de RBX acepta 15 letras y busca la frase tal cual.
      expect(
        supplierPortalSearchTerms('motor sellado 118', termLimit: 15),
        <String>['motor sellado', 'sellado', 'motor'],
      );
    });

    test('la frase que cabe va primero y entera', () {
      expect(
        supplierPortalSearchTerms('camara 700', termLimit: 15),
        <String>['camara 700', 'camara'],
      );
    });

    test('una medida sola sólo cuando no hay palabras', () {
      expect(
        supplierPortalSearchTerms('700x25', termLimit: 15),
        <String>['700x25'],
      );
      expect(
        supplierPortalSearchTerms('de la', termLimit: 15),
        <String>['de la'],
      );
    });

    test('nunca más de tres búsquedas', () {
      expect(
        supplierPortalSearchTerms(
          'pastilla freno disco hidraulico shimano deore',
          termLimit: 15,
        ),
        hasLength(3),
      );
    });
  });

  group('una oferta leída', () {
    test('lo que no se leyó va nulo, nunca cero', () {
      final offer = SupplierStoreBrowserOffer.fromReader(<String, Object?>{
        'name': '  CAMARA   29X2.10 ',
        'sku': 'IM07383',
        'price': 2877,
        'currency': 'CLP',
        'inStock': null,
        'quantity': null,
        'url': 'https://tienda.cl/p/camara',
        'priceNote': 'neto',
      })!;
      expect(offer.name, 'CAMARA 29X2.10');
      expect(offer.price, 2877);
      expect(offer.inStock, isNull);
      expect(offer.quantity, isNull);
      expect(offer.toJson(), <String, Object?>{
        'name': 'CAMARA 29X2.10',
        'sku': 'IM07383',
        'price': 2877.0,
        'currency': 'CLP',
        'inStock': null,
        'quantity': null,
        'url': 'https://tienda.cl/p/camara',
        'priceNote': 'neto',
      });
    });

    test('sin nombre no es un producto, y un enlace inseguro no viaja', () {
      expect(
        SupplierStoreBrowserOffer.fromReader(<String, Object?>{'price': 1}),
        isNull,
      );
      expect(SupplierStoreBrowserOffer.fromReader('texto'), isNull);
      final offer = SupplierStoreBrowserOffer.fromReader(<String, Object?>{
        'name': 'Cadena',
        'url': 'http://portal.cl/p/1',
        'price': double.infinity,
        'quantity': 2.5,
      })!;
      expect(offer.url, isNull);
      expect(offer.price, isNull);
      expect(offer.quantity, isNull);
    });
  });

  group('una lectura', () {
    test('sin ofertas es «no tiene», y dice quién lo dijo', () {
      final reading = SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.portalTable,
        offers: const <SupplierStoreBrowserOffer>[],
      );
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.status.isGood, isTrue);
      expect(reading.method, 'portal_table');
    });

    test('lo que no se pudo leer nunca es «no tiene»', () {
      for (final status in <SupplierStoreBrowserStatus>[
        SupplierStoreBrowserStatus.loginRequired,
        SupplierStoreBrowserStatus.blocked,
        SupplierStoreBrowserStatus.unreachable,
        SupplierStoreBrowserStatus.unreadable,
      ]) {
        final reading = SupplierStoreBrowserReading.failed(status);
        expect(reading.status.isGood, isFalse);
        expect(reading.method, isNull);
        expect(reading.offers, isEmpty);
      }
      expect(
        SupplierStoreBrowserStatus.values.map((status) => status.wireName),
        <String>[
          'ok',
          'no_matches',
          'login_required',
          'blocked',
          'unreachable',
          'unreadable',
        ],
      );
    });

    test('sin las palabras con números se prueba una vez más', () {
      expect(supplierStoreRelaxedQuery('motor sellado 118'), 'motor sellado');
      expect(supplierStoreRelaxedQuery('motor sellado'), isNull);
      expect(supplierStoreRelaxedQuery('700x25'), isNull);
    });
  });
}
