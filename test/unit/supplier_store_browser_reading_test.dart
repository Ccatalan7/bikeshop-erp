import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// Qué cuenta como oferta de lo que el navegador del ERP leyó en la tienda de
/// un proveedor (R-81, 2026-12-13).

SupplierStoreBrowserOffer _offer(String name, {String? brand, double? price}) =>
    SupplierStoreBrowserOffer(name: name, brand: brand, price: price);

void main() {
  test('la frase sin tildes ni eñes, como la teclea quien no las pone', () {
    expect(supplierStorePlainQuery('Cámara 29'), 'Camara 29');
    expect(supplierStorePlainQuery('PIÑÓN 8v'), 'PINON 8v');
    expect(supplierStorePlainQuery('pastílla de freno '), 'pastilla de freno');
    expect(supplierStorePlainQuery('camara 29'), isNull);
  });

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

  group('otras formas de pedirle lo mismo a una tienda', () {
    test('primero como lo escriben los catálogos chilenos, después sin medidas',
        () {
      // «camara 29» no trae nada en un WooCommerce mayorista; «camara aro 29»
      // trae sus ocho cámaras 29 (medido el 2026-12-13).
      expect(
        supplierStoreQueryVariants('camara 29'),
        <String>['camara aro 29', 'camara'],
      );
      expect(
        supplierStoreQueryVariants('Neumático 27.5 x 2.25'),
        <String>['Neumático aro 27.5 x 2.25', 'Neumático x'],
      );
    });

    test('si ya dice «aro», o no hay medida de aro, no se inventa', () {
      expect(
          supplierStoreQueryVariants('camara aro 29'), <String>['camara aro']);
      expect(supplierStoreQueryVariants('cadena 11v'), <String>['cadena']);
      expect(supplierStoreQueryVariants('cadena'), isEmpty);
    });
  });

  group('la base medida del precio con la cuenta', () {
    test('llena sólo lo que la página no dijo, y sólo donde hay precio', () {
      final reading = SupplierStoreBrowserReading.read(
        method: 'page_cards',
        offers: <SupplierStoreBrowserOffer>[
          SupplierStoreBrowserOffer.fromReader(
              <String, Object?>{'name': 'Cámara 29', 'price': 2390})!,
          SupplierStoreBrowserOffer.fromReader(<String, Object?>{
            'name': 'Cámara 29 TPU',
            'price': 6828,
            'priceNote': '+ IVA',
          })!,
          SupplierStoreBrowserOffer.fromReader(
              <String, Object?>{'name': 'Cámara 29 sin precio'})!,
        ],
      ).withDefaultPriceNote('neto');
      expect(
        reading.offers.map((offer) => offer.priceNote),
        <String?>['neto', '+ IVA', null],
      );
    });
  });

  group('las velocidades, como las escriba el catálogo', () {
    SupplierStoreBrowserOffer named(String name) =>
        SupplierStoreBrowserOffer.fromReader(<String, Object?>{'name': name})!;

    test('«11v» es «11 VEL», «11S» y «11 speed»', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          named('CADENA 1/2 X 11/128 116 E 11 VEL X11 KMC'),
          named('CADENA 11S HG601'),
          named('CADENA 11-SPEED CN-HG701'),
          named('CADENA 11V CN-M8100'),
          named('CADENA 1/2 X 11/128 116 E 10 VEL X10'),
          named('CADENA 1/2 X 3/32 116 E 7 VEL.Z7'),
          named('CADENA 111 VEL'),
        ],
        'cadena 11v',
      );
      expect(ranked.map((offer) => offer.name), <String>[
        'CADENA 1/2 X 11/128 116 E 11 VEL X11 KMC',
        'CADENA 11S HG601',
        'CADENA 11-SPEED CN-HG701',
        'CADENA 11V CN-M8100',
      ]);
    });

    test('y «8v» no es un 18 ni un 28', () {
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          named('PINON 8 VEL. 11 AL 32 SAIGUAN'),
          named('PINON 6 VEL. 14 AL 28 VELOCIDAD'),
          named('PINON 18 VEL'),
        ],
        'piñón 8v',
      );
      expect(ranked.map((offer) => offer.name),
          <String>['PINON 8 VEL. 11 AL 32 SAIGUAN']);
    });
  });

  group('un buscador que sólo encuentra el comienzo del nombre', () {
    // Medido en RBX el 2026-12-13: «camara» y «pastilla freno» traen filas;
    // «pastillas», «cámara», «shimano» y «sellado» no traen nada.
    test('va el comienzo de la frase, de más largo a más corto', () {
      expect(
        supplierPortalPrefixTerms('camara 29 presta', termLimit: 48),
        <String>['camara 29 presta', 'camara 29', 'camara', 'presta'],
      );
    });

    test('en singular primero, sin tildes ni eñes y sin artículos', () {
      expect(
        supplierPortalPrefixTerms('Pastillas de freno Shimano', termLimit: 48),
        <String>[
          'pastilla freno shimano',
          'pastillas freno shimano',
          'pastilla freno',
          'pastillas freno',
          'pastilla',
          'pastillas',
          'shimano',
          'freno',
        ],
      );
      expect(
        supplierPortalPrefixTerms('Piñón 8v', termLimit: 48),
        <String>['pinon 8v', 'pinon'],
      );
      expect(
        supplierPortalPrefixTerms('cámaras', termLimit: 48),
        <String>['camara', 'camaras'],
      );
    });

    test('con la eñe primero donde el portal la entiende, y después sin ella',
        () {
      // El mismo catálogo tiene «PIÑON 8 VEL.» y «PINON 6 VEL.».
      expect(
        supplierPortalPrefixTerms('Piñón 8v', termLimit: 48, enyeFirst: true),
        <String>['piñon 8v', 'pinon 8v', 'piñon', 'pinon'],
      );
      expect(
        supplierPortalPrefixTerms('piñones', termLimit: 48, enyeFirst: true),
        <String>['piñon', 'piñones', 'pinon', 'pinones'],
      );
      // Sin eñe en la pregunta no cambia nada.
      expect(
        supplierPortalPrefixTerms('cámara 29', termLimit: 48, enyeFirst: true),
        <String>['camara 29', 'camara'],
      );
    });

    test('si la frase partía con la marca, prueba las otras palabras', () {
      expect(
        supplierPortalPrefixTerms('shimano cadena 11v', termLimit: 48),
        <String>['shimano cadena 11v', 'shimano cadena', 'shimano', 'cadena'],
      );
    });

    test('lo que no cabe en la dirección no se busca, y hay un tope', () {
      expect(
        supplierPortalPrefixTerms('motor sellado 118', termLimit: 15),
        <String>['motor sellado', 'motor', 'sellado'],
      );
      expect(
        supplierPortalPrefixTerms(
          'pastillas de freno de disco hidraulico shimano deore xt',
          termLimit: 48,
        ),
        hasLength(8),
      );
      expect(supplierPortalPrefixTerms('de la', termLimit: 48), isEmpty);
    });
  });

  group('cómo nombra el portal lo que la pregunta nombra de otra forma', () {
    const families = <({List<String> identityTerms, List<String> searchTerms})>[
      (
        identityTerms: <String>[
          'motor',
          'movimiento central',
          'caja pedalera',
          'eje sellado',
        ],
        searchTerms: <String>['eje sellado'],
      ),
    ];

    test('un «motor» se busca como el portal lo llama', () {
      expect(
        supplierPortalConfiguredNames('Motor sellado 118', families),
        <({String term, String rankQuery})>[
          (term: 'eje sellado', rankQuery: 'eje sellado sellado 118'),
        ],
      );
      expect(
        supplierPortalConfiguredNames('movimiento central 68x118', families),
        <({String term, String rankQuery})>[
          (term: 'eje sellado', rankQuery: 'eje sellado 68x118'),
        ],
      );
    });

    test('y lo que vuelve cuenta como lo pedido, no como «lo más cercano»', () {
      final named =
          supplierPortalConfiguredNames('motor sellado 118', families).single;
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          SupplierStoreBrowserOffer.fromReader(<String, Object?>{
            'name': 'EJE SELLADO 68MM, EJE CUADRADO 118MM S08',
            'sku': '9951',
            'price': 6737,
          })!,
          SupplierStoreBrowserOffer.fromReader(<String, Object?>{
            'name': 'EJE SELLADO 68MM, EJE CUADRADO 122.5MM',
            'sku': '9952',
            'price': 6737,
          })!,
        ],
        named.rankQuery,
      );
      expect(ranked.map((offer) => offer.sku), <String>['9951']);
      expect(ranked.single.partial, isFalse);
    });

    test('sólo la palabra entera: «motorizado» no es un motor', () {
      expect(
        supplierPortalConfiguredNames('cambio motorizado', families),
        isEmpty,
      );
      expect(supplierPortalConfiguredNames('cadena 9v', families), isEmpty);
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
