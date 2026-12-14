import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_client_tool.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_supplier_store_browser_tool.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reader.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// La herramienta de la app «leer la tienda de un proveedor en el navegador
/// del ERP» (R-81, 2026-12-13): qué pedidos corre, a dónde navega y qué deja
/// anotado para el servidor.

const _request = '55555555-5555-4555-8555-555555555550';
const _portal = '33333333-3333-4333-8333-333333333331';
const _store = '33333333-3333-4333-8333-333333333332';

Map<String, Object?> _storeInput(
  String supplierId, {
  String name = 'Proveedor',
  String origin = 'https://portal.proveedor.cl',
  String? method,
  bool? hasAccount,
  bool? signIn,
}) =>
    <String, Object?>{
      'supplierId': supplierId,
      'supplierName': name,
      'origin': origin,
      'browserMethod': method,
      if (hasAccount != null) 'hasAccount': hasAccount,
      if (signIn != null) 'signIn': signIn,
    };

AIAssistantClientToolRequest _clientRequest(Map<String, Object?> input) =>
    AIAssistantClientToolRequest(
      id: _request,
      tool: SupplierStoreBrowserClientTool.toolName,
      input: input,
    );

class _Recorded {
  _Recorded(this.requestId, this.target, this.query, this.reading);
  final String requestId;
  final SupplierStoreBrowserTarget target;
  final String query;
  final SupplierStoreBrowserReading reading;
}

void main() {
  group('el pedido del servidor', () {
    test('se entiende entero o no se corre', () {
      final parsed = SupplierStoreBrowserRequest.parse(<String, Object?>{
        'query': '  motor sellado 118 ',
        'budgetMs': 37500,
        'stores': <Object?>[
          _storeInput(_portal, method: 'portal_table'),
          _storeInput(_store, origin: 'https://tienda.cl', method: 'inventado'),
        ],
      })!;
      expect(parsed.query, 'motor sellado 118');
      expect(parsed.stores, hasLength(2));
      expect(parsed.stores.first.knownMethod, 'portal_table');
      // Un método que esta app no conoce no se usa: se descubre de nuevo.
      expect(parsed.stores.last.knownMethod, isNull);
      // Un servidor anterior no manda otros nombres de la pieza.
      expect(parsed.otherNames, isEmpty);
    });

    test('los otros nombres de la pieza no botan el pedido si vienen mal', () {
      List<String> names(Object? raw) =>
          SupplierStoreBrowserRequest.parse(<String, Object?>{
            'query': 'cassette 11v',
            'stores': <Object?>[_storeInput(_portal)],
            'otherNames': raw,
          })!
              .otherNames;
      expect(names(<Object?>[' piñón 11v ', 'freewheel 11v', 'corona 11v']),
          <String>['piñón 11v', 'freewheel 11v']);
      expect(names(<Object?>[7, 'x', 'p' * 121, 'piñón 11v']),
          <String>['piñón 11v']);
      expect(names('piñón 11v'), isEmpty);
      expect(names(null), isEmpty);
    });

    test('rechaza lo que no es un origen HTTPS limpio', () {
      for (final origin in <String>[
        'http://portal.proveedor.cl',
        'https://portal.proveedor.cl/login',
        'https://usuario:clave@portal.proveedor.cl',
        'https://PORTAL.proveedor.cl',
        'portal.proveedor.cl',
        'https://localhost',
        'javascript:alert(1)',
      ]) {
        expect(
          SupplierStoreBrowserRequest.parse(<String, Object?>{
            'query': 'cadena',
            'stores': <Object?>[_storeInput(_portal, origin: origin)],
          }),
          isNull,
          reason: origin,
        );
      }
    });

    test('rechaza un pedido con otra forma', () {
      Map<String, Object?> input({
        Object? query = 'cadena',
        Object? stores,
      }) =>
          <String, Object?>{
            'query': query,
            'stores': stores ?? <Object?>[_storeInput(_portal)],
          };
      expect(SupplierStoreBrowserRequest.parse(input(query: 'x')), isNull);
      expect(SupplierStoreBrowserRequest.parse(input(query: 7)), isNull);
      expect(
        SupplierStoreBrowserRequest.parse(input(query: 'c' * 121)),
        isNull,
      );
      expect(
        SupplierStoreBrowserRequest.parse(input(stores: <Object?>[])),
        isNull,
      );
      expect(
        SupplierStoreBrowserRequest.parse(input(stores: 'todas')),
        isNull,
      );
      // Seis proveedores a la vez: el servidor nunca pide más de cinco.
      expect(
        SupplierStoreBrowserRequest.parse(input(stores: <Object?>[
          for (var index = 0; index < 6; index += 1)
            _storeInput('33333333-3333-4333-8333-33333333334$index'),
        ])),
        isNull,
      );
      // El mismo proveedor dos veces, o un id que no es un id.
      expect(
        SupplierStoreBrowserRequest.parse(input(stores: <Object?>[
          _storeInput(_portal),
          _storeInput(_portal),
        ])),
        isNull,
      );
      expect(
        SupplierStoreBrowserRequest.parse(input(stores: <Object?>[
          _storeInput('no-es-un-id'),
        ])),
        isNull,
      );
    });

    test('el origen de un sitio se nombra igual que en el servidor', () {
      expect(
        supplierStoreOrigin('https://www.comercialciclo.cl/'),
        'https://www.comercialciclo.cl',
      );
      expect(supplierStoreOrigin('droppbike.cl'), 'https://droppbike.cl');
      expect(
        supplierStoreOrigin('http://www.rburgos.cl/sitio/ap'),
        'https://www.rburgos.cl',
      );
      expect(supplierStoreOrigin('https://10.0.0.1/'), isNull);
      expect(supplierStoreOrigin('https://tienda.cl:8443/'), isNull);
      expect(supplierStoreOrigin(''), isNull);
      expect(supplierStoreOrigin(null), isNull);
    });
  });

  group('correr el pedido', () {
    late List<_Recorded> recorded;
    late List<String> reads;
    late List<SupplierStoreBrowserTarget> readTargets;
    late List<String> accountLookups;
    late List<String> probed;
    late List<String> notes;

    SupplierStoreBrowserClientTool tool({
      Map<String, String?> registered = const <String, String?>{
        _portal: 'https://portal.proveedor.cl',
        _store: 'https://tienda.cl',
      },
      SupplierStoreBrowserReading Function(SupplierStoreBrowserTarget target)?
          read,
      bool recordFails = false,
      Map<String, String?>? accountPortals,
      bool accountLookupFails = false,
      Set<String> outOfReach = const <String>{},
      bool noteFails = false,
    }) =>
        SupplierStoreBrowserClientTool(
          opensFromHere: (origin) async {
            probed.add(origin);
            return !outOfReach.contains(origin);
          },
          notePage: ({required supplierId, required page}) async {
            if (noteFails) throw StateError('sin red');
            notes.add('$supplierId|${page['path']}');
          },
          accountOrigin: accountPortals == null && !accountLookupFails
              ? null
              : (supplierId) async {
                  accountLookups.add(supplierId);
                  if (accountLookupFails) throw StateError('sin permiso');
                  return accountPortals![supplierId];
                },
          read: (target, query, {otherNames = const <String>[]}) async {
            reads.add(<String>[
              '${target.supplierId}|$query',
              ...otherNames,
            ].join(' / '));
            readTargets.add(target);
            return (read ??
                (_) => SupplierStoreBrowserReading.read(
                      method: SupplierStoreBrowserMethod.portalTable,
                      offers: const <SupplierStoreBrowserOffer>[
                        SupplierStoreBrowserOffer(
                          name: 'MOTOR SELLADO 68X118',
                          price: 5890,
                        ),
                      ],
                    ))(target);
          },
          registeredOrigin: (supplierId) async => registered[supplierId],
          record: ({
            required requestId,
            required target,
            required query,
            required reading,
          }) async {
            if (recordFails) throw StateError('sin red');
            recorded.add(_Recorded(requestId, target, query, reading));
          },
        );

    setUp(() {
      recorded = <_Recorded>[];
      reads = <String>[];
      readTargets = <SupplierStoreBrowserTarget>[];
      accountLookups = <String>[];
      probed = <String>[];
      notes = <String>[];
    });

    test('lee cada proveedor y deja lo leído con el id del pedido', () async {
      await tool().run(_clientRequest(<String, Object?>{
        'query': 'motor sellado 118',
        'stores': <Object?>[
          _storeInput(_portal),
          _storeInput(_store, origin: 'https://tienda.cl'),
        ],
      }));
      expect(
          reads,
          unorderedEquals(<String>[
            '$_portal|motor sellado 118',
            '$_store|motor sellado 118',
          ]));
      expect(recorded, hasLength(2));
      for (final entry in recorded) {
        expect(entry.requestId, _request);
        // Con el nombre que se preguntó: así la encuentra la pregunta igual.
        expect(entry.query, 'motor sellado 118');
        expect(entry.reading.status, SupplierStoreBrowserStatus.ok);
      }
    });

    test('cada proveedor se lee también con los otros nombres', () async {
      await tool().run(_clientRequest(<String, Object?>{
        'query': 'cassette 11v',
        'otherNames': <Object?>['piñón 11v'],
        'stores': <Object?>[_storeInput(_portal)],
      }));
      expect(reads, <String>['$_portal|cassette 11v / piñón 11v']);
      expect(recorded.single.query, 'cassette 11v');
    });

    test('sólo navega al sitio guardado en la ficha del proveedor', () async {
      await tool(
        registered: const <String, String?>{
          _portal: 'https://otro-sitio.cl',
          _store: null,
        },
      ).run(_clientRequest(<String, Object?>{
        'query': 'cadena',
        'stores': <Object?>[
          _storeInput(_portal),
          _storeInput(_store, origin: 'https://tienda.cl'),
        ],
      }));
      expect(reads, isEmpty, reason: 'ningún navegador se abrió');
      expect(recorded, hasLength(2));
      for (final entry in recorded) {
        // Se anota igual: el servidor no se queda esperando.
        expect(entry.reading.status, SupplierStoreBrowserStatus.unreadable);
      }
    });

    test('una lectura que falla se anota como ilegible, nunca se pierde',
        () async {
      await tool(read: (_) => throw StateError('navegador roto'))
          .run(_clientRequest(<String, Object?>{
        'query': 'cadena',
        'stores': <Object?>[_storeInput(_portal)],
      }));
      expect(recorded.single.reading.status,
          SupplierStoreBrowserStatus.unreadable);
    });

    test('si no se puede anotar, no rompe nada', () async {
      await tool(recordFails: true).run(_clientRequest(<String, Object?>{
        'query': 'cadena',
        'stores': <Object?>[_storeInput(_portal)],
      }));
      expect(reads, hasLength(1));
      expect(recorded, isEmpty);
    });

    test('un pedido de otra cosa, o mal formado, no hace nada', () async {
      await tool().run(const AIAssistantClientToolRequest(
        id: _request,
        tool: 'borrar_todo',
        input: <String, Object?>{},
      ));
      await tool().run(_clientRequest(<String, Object?>{'query': 'cadena'}));
      expect(reads, isEmpty);
      expect(recorded, isEmpty);
    });

    test('declara la herramienta y que sabe leer con la cuenta del taller', () {
      expect(tool().tools, <String>{
        'supplier_store_browser',
        'supplier_account_session',
      });
    });

    test('donde el taller compra con cuenta, el lector lo sabe', () async {
      await tool().run(_clientRequest(<String, Object?>{
        'query': 'cadena 9v',
        'stores': <Object?>[
          _storeInput(_portal, hasAccount: true, signIn: true),
          _storeInput(
            _store,
            origin: 'https://tienda.cl',
            hasAccount: true,
            signIn: false,
          ),
        ],
      }));
      final portal =
          readTargets.singleWhere((target) => target.supplierId == _portal);
      final store =
          readTargets.singleWhere((target) => target.supplierId == _store);
      expect(portal.hasAccount, isTrue);
      expect(portal.signInMayBeTried, isTrue);
      expect(store.hasAccount, isTrue);
      // El ingreso falló hace poco: se lee, pero no se prueba la clave.
      expect(store.signInMayBeTried, isFalse);
    });

    test('un servidor anterior no habla de cuentas: se lee como antes',
        () async {
      await tool(accountPortals: const <String, String?>{}).run(
        _clientRequest(<String, Object?>{
          'query': 'cadena 9v',
          'stores': <Object?>[_storeInput(_portal)],
        }),
      );
      expect(readTargets.single.hasAccount, isFalse);
      expect(readTargets.single.signInMayBeTried, isFalse);
      expect(accountLookups, isEmpty, reason: 'sin cuenta no hay qué buscar');
    });

    test('el ingreso no se intenta sin cuenta, lo diga quien lo diga',
        () async {
      await tool().run(_clientRequest(<String, Object?>{
        'query': 'cadena 9v',
        'stores': <Object?>[_storeInput(_portal, signIn: true)],
      }));
      expect(readTargets.single.signInMayBeTried, isFalse);
    });

    test('se lee el portal de la cuenta cuando es otro sitio del proveedor',
        () async {
      // La ficha tiene la tienda al público; el taller compra en el sitio
      // mayorista del mismo proveedor.
      await tool(
        accountPortals: const <String, String?>{
          _store: 'https://mayoristas.tienda.cl',
        },
        read: (target) => SupplierStoreBrowserReading.read(
          method: SupplierStoreBrowserMethod.pageCards,
          offers: const <SupplierStoreBrowserOffer>[
            SupplierStoreBrowserOffer(name: 'Cadena 9v', price: 6990),
          ],
        ).withAccountSession(SupplierAccountSession.signedIn),
      ).run(_clientRequest(<String, Object?>{
        'query': 'cadena 9v',
        'stores': <Object?>[
          _storeInput(
            _store,
            origin: 'https://tienda.cl',
            method: 'woocommerce_store_api',
            hasAccount: true,
            signIn: true,
          ),
        ],
      }));
      expect(accountLookups, <String>[_store]);
      expect(readTargets.single.origin, 'https://mayoristas.tienda.cl');
      expect(readTargets.single.hasAccount, isTrue);
      expect(readTargets.single.signInMayBeTried, isTrue);
      // Lo que se sabía era de la tienda al público, no de este sitio.
      expect(readTargets.single.knownMethod, isNull);
      // Se anota el sitio que de verdad se leyó, y con qué sesión.
      expect(recorded.single.target.origin, 'https://mayoristas.tienda.cl');
      expect(
        recorded.single.reading.accountSession,
        SupplierAccountSession.signedIn,
      );
    });

    test('el mismo sitio, o ninguno que se pueda ver, deja el de la ficha',
        () async {
      for (final portals in <Map<String, String?>>[
        const <String, String?>{_store: 'https://tienda.cl'},
        const <String, String?>{_store: null},
        const <String, String?>{_store: 'http://mayoristas.tienda.cl'},
        const <String, String?>{_store: 'https://10.0.0.7'},
      ]) {
        readTargets.clear();
        await tool(accountPortals: portals).run(
          _clientRequest(<String, Object?>{
            'query': 'cadena 9v',
            'stores': <Object?>[
              _storeInput(
                _store,
                origin: 'https://tienda.cl',
                hasAccount: true,
                signIn: true,
              ),
            ],
          }),
        );
        expect(readTargets.single.origin, 'https://tienda.cl',
            reason: '$portals');
      }
    });

    test('quien no puede ver la cuenta lee el sitio de la ficha', () async {
      await tool(accountLookupFails: true).run(
        _clientRequest(<String, Object?>{
          'query': 'cadena 9v',
          'stores': <Object?>[
            _storeInput(
              _store,
              origin: 'https://tienda.cl',
              hasAccount: true,
              signIn: true,
            ),
          ],
        }),
      );
      expect(readTargets.single.origin, 'https://tienda.cl');
      expect(recorded.single.reading.status, SupplierStoreBrowserStatus.ok);
    });

    test('un sitio que no abre desde aquí se dice sin abrir el navegador',
        () async {
      // 2026-12-14: Comercial Ciclo sólo contesta desde Chile. El navegador
      // tardaba 25 s en darse por vencido y no quedaba tiempo para pedírselo
      // a otro equipo.
      await tool(outOfReach: const <String>{'https://portal.proveedor.cl'})
          .run(_clientRequest(<String, Object?>{
        'query': 'camara 29',
        'stores': <Object?>[
          _storeInput(_portal),
          _storeInput(_store, origin: 'https://tienda.cl'),
        ],
      }));
      expect(reads, <String>['$_store|camara 29']);
      final byStore = <String, SupplierStoreBrowserStatus>{
        for (final entry in recorded)
          entry.target.supplierId: entry.reading.status,
      };
      expect(byStore, <String, SupplierStoreBrowserStatus>{
        _portal: SupplierStoreBrowserStatus.unreachable,
        _store: SupplierStoreBrowserStatus.ok,
      });
    });

    test('se comprueba el sitio que se va a leer: el de la cuenta', () async {
      await tool(
        accountPortals: const <String, String?>{
          _store: 'https://mayoristas.tienda.cl',
        },
        outOfReach: const <String>{'https://mayoristas.tienda.cl'},
      ).run(_clientRequest(<String, Object?>{
        'query': 'cadena 9v',
        'stores': <Object?>[
          _storeInput(_store,
              origin: 'https://tienda.cl', hasAccount: true, signIn: true),
        ],
      }));
      expect(probed, <String>['https://mayoristas.tienda.cl']);
      expect(recorded.single.reading.status,
          SupplierStoreBrowserStatus.unreachable);
    });

    test('la página que no se entendió deja su muestra', () async {
      SupplierStoreBrowserReading unread(SupplierStoreBrowserTarget _) =>
          const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
            pageSample: <String, Object?>{'path': '/Buscar'},
          );
      final request = _clientRequest(<String, Object?>{
        'query': 'cadena',
        'stores': <Object?>[_storeInput(_portal)],
      });
      await tool(read: unread).run(request);
      expect(notes, <String>['$_portal|/Buscar']);
      // Sin la muestra, la lectura queda anotada igual.
      await tool(read: unread, noteFails: true).run(request);
      expect(recorded, hasLength(2));
      // Y sin la lectura no hay muestra: explica una falla que se anotó.
      notes.clear();
      await tool(read: unread, recordFails: true).run(request);
      expect(notes, isEmpty);
    });

    group('para otro equipo de la tienda', () {
      const target = SupplierStoreBrowserTarget(
        supplierId: _store,
        supplierName: 'Sólo Chile',
        origin: 'https://tienda.cl',
        hasAccount: true,
        signInMayBeTried: true,
      );
      late int claims;
      setUp(() => claims = 0);

      Future<void> serve(
        SupplierStoreBrowserClientTool tool, {
        bool mine = true,
      }) =>
          tool.readForAnotherDevice(
            requestId: _request,
            query: 'camara 29',
            target: target,
            claim: () async {
              claims += 1;
              return mine;
            },
          );

      test('lo toma, lo lee y lo anota con el id del pedido', () async {
        await serve(tool());
        expect(claims, 1);
        expect(reads, <String>['$_store|camara 29']);
        expect(recorded.single.requestId, _request);
        expect(recorded.single.reading.status, SupplierStoreBrowserStatus.ok);
      });

      test('si tampoco lo alcanza, no se lo queda', () async {
        await serve(tool(outOfReach: const <String>{'https://tienda.cl'}));
        expect(claims, 0);
        expect(reads, isEmpty);
        expect(recorded, isEmpty);
      });

      test('si otro equipo lo tomó antes, no lo lee dos veces', () async {
        await serve(tool(), mine: false);
        expect(claims, 1);
        expect(reads, isEmpty);
        expect(recorded, isEmpty);
      });

      test('sólo el sitio guardado en la ficha del proveedor', () async {
        await serve(tool(
          registered: const <String, String?>{_store: 'https://otro.cl'},
        ));
        expect(probed, isEmpty);
        expect(claims, 0);
      });
    });
  });

  group('lo que llega por la respuesta abierta', () {
    test('un pedido bien formado se entiende', () {
      final request = AIAssistantClientToolRequest.fromJson(<String, Object?>{
        'id': _request,
        'tool': 'supplier_store_browser',
        'input': <String, Object?>{'query': 'cadena'},
      })!;
      expect(request.id, _request);
      expect(request.input['query'], 'cadena');
    });

    test('con otra forma se ignora entero', () {
      for (final raw in <Object?>[
        null,
        'texto',
        <String, Object?>{
          'id': 'x',
          'tool': 'a_b',
          'input': <String, Object?>{}
        },
        <String, Object?>{'id': _request, 'tool': 'Con Espacios', 'input': {}},
        <String, Object?>{'id': _request, 'tool': 'supplier_store_browser'},
      ]) {
        expect(AIAssistantClientToolRequest.fromJson(raw), isNull);
      }
    });
  });
}
