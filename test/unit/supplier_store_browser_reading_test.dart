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

    test('un número se compara entero: el código no hace la medida', () {
      // 2026-12-14: con códigos de cinco cifras, buscar el 29 dentro de
      // cualquier número daba por cámara 29 una aro 26 de código 22934.
      final offers = <SupplierStoreBrowserOffer>[
        const SupplierStoreBrowserOffer(
          name: 'Cámara 26x1.95/2.125 válvula auto',
          sku: '22934',
        ),
        const SupplierStoreBrowserOffer(
          name: 'Cámara 29x1.95/2.35 válvula auto',
          sku: '22940',
        ),
        const SupplierStoreBrowserOffer(name: 'Cámara 129 mm', sku: '1'),
      ];
      expect(
        rankSupplierStoreOffers(offers, 'camara 29').map((offer) => offer.sku),
        <String>['22940'],
      );
      // El código entero sí identifica.
      expect(
        rankSupplierStoreOffers(offers, '22934').single.name,
        contains('26x1.95'),
      );
    });

    test('la misma medida escrita de otra forma es la misma', () {
      List<String> found(String query, List<String> names) =>
          rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[for (final name in names) _offer(name)],
            query,
          ).map((offer) => offer.name).toList();

      // 27 no es 27.5, ni 2.1 es 2.125.
      expect(
        found('camara 27.5', <String>[
          'Cámara 27x1.95',
          'Cámara 27,5 x 2,25',
          'Cámara 27.5x1.95/2.125',
        ]),
        <String>['Cámara 27,5 x 2,25', 'Cámara 27.5x1.95/2.125'],
      );
      expect(found('camara 27', <String>['Cámara 27.5x2.1']), isEmpty);
      expect(
        found('neumatico 29x2.1', <String>[
          'Neumático 29 x 2.10 negro',
          'Neumático 29X2.125',
          'Neumático 29×2.1',
        ]),
        <String>['Neumático 29 x 2.10 negro', 'Neumático 29×2.1'],
      );
      // La rueda 700c, en un nombre, es «700x25c».
      expect(
        found('camara 700c', <String>['Cámara 700x25/32C', 'Cámara 27x1 1/4']),
        <String>['Cámara 700x25/32C'],
      );
      // Una fracción se escribe de tres formas.
      expect(
        found('direccion 1 1/8', <String>[
          'Dirección 1.1/8 ahead',
          'Dirección 1-1/8" semi integrada',
          'Dirección 1"',
        ]),
        <String>['Dirección 1.1/8 ahead', 'Dirección 1-1/8" semi integrada'],
      );
    });

    test('una cadena para varias velocidades sirve a cada una', () {
      List<String> found(String query) => rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[
              _offer('Cadena 1 Velocidad Black. 1/2x3/32x112L'),
              _offer('Cadena 5/6/7 Velocidades Black. 1/2X3/32X116L'),
              _offer('Cadena 6-8 vel 116 L'),
              _offer('Cadena 9 Velocidades Silver. 1/2X5/64X116 L'),
              _offer('Cadena 11S HG-X'),
            ],
            query,
          ).map((offer) => offer.name.split(' ')[1]).toList();

      expect(found('cadena 1v'), <String>['1']);
      expect(found('cadena 6v'), <String>['5/6/7', '6-8']);
      expect(found('cadena 7v'), <String>['5/6/7', '6-8']);
      expect(found('cadena 9v'), <String>['9']);
      expect(found('cadena 11v'), <String>['11S']);
      expect(found('cadena 12v'), isEmpty);
    });

    test('un repuesto de moto queda al final, como parecido', () {
      // Nombres de un mayorista que vende los dos, 2026-12-14.
      final ranked = rankSupplierStoreOffers(
        <SupplierStoreBrowserOffer>[
          _offer('PASTILLA FRENO TRASERA YAMAHA R15'),
          _offer('PASTILLAS DE FRENO KTM SX-200/250'),
          _offer('PASTILLA DE FRENO ALLEN P/YBR-125 (313-008-08)'),
          _offer('PASTILLAS DE FRENO EUROMOT HJ125-7'),
          _offer('PASTILLA FRENO ALLIGATOR ORGANICA HK-VX039'),
        ],
        'pastilla freno',
      );
      expect(ranked.first.name, 'PASTILLA FRENO ALLIGATOR ORGANICA HK-VX039');
      expect(ranked.first.partial, isFalse);
      expect(ranked.skip(1), hasLength(4));
      expect(ranked.skip(1).every((offer) => offer.partial), isTrue);
      // A quien lo pide, se le entrega.
      expect(
        rankSupplierStoreOffers(
          <SupplierStoreBrowserOffer>[
            _offer('PASTILLA FRENO TRASERA YAMAHA R15'),
          ],
          'pastilla freno yamaha',
        ).single.partial,
        isFalse,
      );
    });

    test('un código de bicicleta que parece de moto no lo es', () {
      for (final (name, query) in const <(String, String)>[
        ('Candado OnGuard Llave Espiral NS 120cmX8mm', 'candado'),
        ('Neumatico Vuelta USA 26 X 2.10 CB-961', 'neumatico 26'),
        ('HERRADURA FRENO V-BRAKE ALUMINIO HJ-612AD7', 'herradura freno'),
        ('Bicicleta Radical Predator SX-12S 29', 'bicicleta 29'),
        ('LIQUIDO DE FRENO MINERAL 100cc TEKTRO', 'liquido freno'),
        ('Horquilla KTM Life 29', 'horquilla 29'),
      ]) {
        expect(
          rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[_offer(name)],
            query,
          ).single.partial,
          isFalse,
          reason: name,
        );
      }
    });

    test('lo que es para la pieza no es la pieza: queda como lo cercano', () {
      List<String> ranked(String query, List<String> names) =>
          rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[for (final name in names) _offer(name)],
            query,
          ).map((offer) => '${offer.partial ? '~' : ''}${offer.name}').toList();

      // Los nombres son de dos mayoristas, leídos el 2026-12-14.
      expect(
        ranked('cadena', <String>[
          'Escobilla Jirafa para limpiar cadenas, piñones y rold',
          'Limpiador de Cadena, 60ml',
          'CORTA CADENA MODELO TB-3305',
          'Cortacadena profesional',
          'Cadena 6 Velocidades 116x1/2x3/32',
          'SUPER B CADENA 8V',
        ]),
        <String>[
          'Cadena 6 Velocidades 116x1/2x3/32',
          'SUPER B CADENA 8V',
          '~Escobilla Jirafa para limpiar cadenas, piñones y rold',
          '~Limpiador de Cadena, 60ml',
          '~CORTA CADENA MODELO TB-3305',
          '~Cortacadena profesional',
        ],
      );
      expect(
        ranked('cadena 9v', <String>[
          'TRANSMISION SET 2X9V (11-40T) PIÑON/CAMBIO/MANILLAS/CADENA/VOLANTE',
          'CADENA 9 VELOCIDADES 116L',
        ]),
        <String>[
          'CADENA 9 VELOCIDADES 116L',
          '~TRANSMISION SET 2X9V (11-40T) PIÑON/CAMBIO/MANILLAS/CADENA/VOLANTE',
        ],
      );
      expect(
        ranked('cámara 26', <String>[
          'SET 25PCS CUBRE CAMARA PARA ARO 26 GOMA',
          'CÁMARA 26 X 175/2.125 V/FRANCESA C/LÍQUIDO',
        ]),
        <String>[
          'CÁMARA 26 X 175/2.125 V/FRANCESA C/LÍQUIDO',
          '~SET 25PCS CUBRE CAMARA PARA ARO 26 GOMA',
        ],
      );
    });

    test('un envase o la marca delante no la cambian', () {
      for (final (query, name) in <(String, String)>[
        ('direccion 1 1/8', 'JUEGO DE DIRECCION NO SELLADO 1-1/8" 44X44MM'),
        ('puños', 'PAR DE PUÑOS GEL NEGRO'),
        ('llanta 29', 'Trust Wheels Llanta M2637TL-ED 29" 32h'),
        ('pastilla freno', 'SET DE PASTILLAS DE FRENO A10YS'),
        ('piñon 8v', 'PIÑON/CASSETTE 8 VEL 11-32'),
        ('cadena shimano 11v', 'Shimano Cadena HG601 11V'),
        // Pedir la herramienta también es pedir una pieza.
        ('limpiador cadena', 'Limpiador de Cadena, 60ml'),
      ]) {
        expect(
          rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[_offer(name)],
            query,
          ).single.partial,
          isFalse,
          reason: '«$query» → $name',
        );
      }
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

  group('qué más pedirle a una página que no trajo nada', () {
    (List<String>, List<String>, String?) variants(String query) {
      final found = supplierStorePageVariants(query);
      return (found.word, found.narrower, found.other);
    }

    test('la palabra que nombra la pieza, y después lo más angosto', () {
      // Medido el 2026-12-14 en una tienda que busca la frase tal cual:
      // «camara 29» y «camara aro 29» no traen nada, «camara» trae 88.
      final (word, narrower, other) = variants('camara 29');
      expect(word, <String>['camara']);
      expect(narrower, <String>['camara aro 29']);
      expect(other, isNull);

      final (part, phrases, brand) = variants('cadena shimano 11v');
      expect(part, <String>['cadena']);
      expect(phrases, <String>['cadena shimano']);
      expect(brand, 'shimano');
    });

    test('en singular, y también con su eñe y con su tilde', () {
      expect(variants('Pastillas de freno').$1, <String>['pastilla']);
      expect(variants('cámaras 29').$1, <String>['camara', 'cámara']);
      expect(variants('Piñón 8v').$1, <String>['piñon', 'pinon', 'piñón']);
    });

    test('«juego» no nombra la pieza, salvo que no haya otra cosa', () {
      expect(variants('juego de dirección 1 1/8').$1, <String>[
        'direccion',
        'dirección',
      ]);
      expect(variants('par puños gel').$1, <String>['puño', 'puno']);
      expect(variants('kit 3 en 1').$1, <String>['kit']);
    });

    test('lo que ya era lo más ancho no tiene otra forma', () {
      for (final query in <String>['camara', '25153', ' ', 'de la']) {
        final (word, narrower, other) = variants(query);
        expect(word, isEmpty, reason: query);
        expect(narrower, isEmpty, reason: query);
        expect(other, isNull, reason: query);
      }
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
        <String>[
          'Neumático aro 27.5 x 2.25',
          'Neumático aro 27.5',
          'Neumático 27.5',
          'Neumático',
        ],
      );
    });

    test('la rueda sola, cuando viene pegada a su ancho', () {
      // «700x25» no calza con «700 X 25/38C» ni con «700X18 25»: las cinco
      // cámaras 700 de una tienda salen con «camara 700».
      expect(
        supplierStoreQueryVariants('camara 700x25'),
        <String>['camara 700', 'camara'],
      );
      expect(
        supplierStoreQueryVariants('neumatico 29x2.25'),
        <String>['neumatico aro 29', 'neumatico 29', 'neumatico'],
      );
      // Un rango de dientes no es una rueda con su ancho.
      expect(supplierStoreQueryVariants('piñon 11-42'), <String>['piñon']);
    });

    test('la pieza con sus medidas, sin las palabras que pueden sobrar', () {
      // Esas tiendas piden todas las palabras: «schrader» deja en cero una
      // búsqueda donde el nombre dice «A/V».
      expect(
        supplierStoreQueryVariants('camaras 29 schrader'),
        <String>[
          'camaras aro 29 schrader',
          'camara 29 schrader',
          'camara aro 29',
          'camara 29',
          'camaras schrader',
          'camara',
        ],
      );
      expect(
        supplierStoreQueryVariants('pastillas freno shimano'),
        <String>['pastilla freno shimano', 'pastilla'],
      );
    });

    test('si ya dice «aro», o no hay medida de aro, no se inventa', () {
      expect(
        supplierStoreQueryVariants('camara aro 29'),
        <String>['camara 29', 'camara aro', 'camara'],
      );
      expect(supplierStoreQueryVariants('cadena 11v'), <String>['cadena']);
      expect(supplierStoreQueryVariants('cadena'), isEmpty);
    });
  });

  group(
      'una cámara sirve para un rango, y su válvula se escribe de muchas formas',
      () {
    List<String> full(String query, List<String> names) => <String>[
          for (final offer in rankSupplierStoreOffers(
            <SupplierStoreBrowserOffer>[
              for (final name in names)
                SupplierStoreBrowserOffer(name: name, price: 1990),
            ],
            query,
          ))
            if (!offer.partial) offer.name,
        ];

    // Nombres medidos en cuatro mayoristas el 2026-12-14.
    const road = <String>[
      'CAMARA 700X18 25 BUTYL VAL. FRANCESA 60MM. RITECH',
      'CAMARA 700X18/23C 48MM V/FRANCESA BUTYL F/V 48',
      'CAMARA 700X28 38C BUTYL VAL. AUTO 48MM. RITECH',
      'CAMARA 700X28C BUTYL VAL. FRANCESA 60MM. RITECH',
      'CAMARA 700 X 25/38C V/DUNLOP 35MM AUTOMATICA',
      'CAMARA ARO 700X35/38C F/V 60MM',
    ];

    test('el ancho pedido cabe entre los dos que dice el nombre', () {
      expect(full('camara 700x25', road), <String>[road[0], road[4]]);
      expect(full('camara 700x32', road), <String>[road[2], road[4]]);
      expect(full('camara 700x28', road), <String>[road[2], road[3], road[4]]);
      expect(full('camara 700x45', road), isEmpty);
      expect(
        full('cámara 29 x 2.10', <String>[
          'CÁMARA VITTORIA STANDARD 29X1.95/2.50 AV SCHRADER 48MM',
          'Cámara Veloce Butyl 29x1.95-2.125 F/V Presta 48mm',
          'CAMARA ARO 29X2.30/2.50 A/V 48MM',
          'CAMARA ARO 26X1.95/2.125 A/V 48MM',
        ]),
        <String>[
          'CÁMARA VITTORIA STANDARD 29X1.95/2.50 AV SCHRADER 48MM',
          'Cámara Veloce Butyl 29x1.95-2.125 F/V Presta 48mm',
        ],
      );
    });

    test('el largo de la válvula no es un ancho', () {
      // «29X1.95 48MM» no va de 1.95 a 48.
      expect(
          full('camara 29x2.10', <String>['CAMARA 29X1.95 48MM A/V']), isEmpty);
    });

    test('un neumático sí es de un solo ancho', () {
      expect(
        full('neumatico 29x2.25', <String>[
          'NEUMATICO 29 X 2.25 H5162 30tpi',
          'NEUMATICO 29X2.10/2.30 DOBLE USO',
        ]),
        <String>['NEUMATICO 29 X 2.25 H5162 30tpi'],
      );
    });

    test('la válvula, en cualquiera de sus formas', () {
      const tubes = <String>[
        'CAMARA 29 X 1.75/2.20 V/AUTO 48mm EN CAJA',
        'CAMARA ARO 29X1.95 A/V 48MM',
        'CÁMARA BEST BUTILO 29X2,0/2,60 VALV AUTO 48 MM',
        'CAMARA ARO 29X2.20C/2.25C F/V 60MM',
        'CAMARA 29 X 1.75/2.35 V/FRANCESA 48mm EN CAJA',
      ];
      for (final query in const <String>[
        'camara 29 schrader',
        'camara 29 valvula auto',
        'camara 29 americana',
      ]) {
        expect(full(query, tubes), tubes.sublist(0, 3), reason: query);
      }
      for (final query in const <String>[
        'camara 29 presta',
        'camara 29 válvula francesa',
      ]) {
        expect(full(query, tubes), tubes.sublist(3), reason: query);
      }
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
        SupplierStoreBrowserStatus.siteDown,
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
          'site_down',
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
