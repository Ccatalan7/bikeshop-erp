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
}) =>
    <String, Object?>{
      'supplierId': supplierId,
      'supplierName': name,
      'origin': origin,
      'browserMethod': method,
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

    SupplierStoreBrowserClientTool tool({
      Map<String, String?> registered = const <String, String?>{
        _portal: 'https://portal.proveedor.cl',
        _store: 'https://tienda.cl',
      },
      SupplierStoreBrowserReading Function(SupplierStoreBrowserTarget target)?
          read,
      bool recordFails = false,
    }) =>
        SupplierStoreBrowserClientTool(
          read: (target, query) async {
            reads.add('${target.supplierId}|$query');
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
        expect(entry.query, 'motor sellado 118');
        expect(entry.reading.status, SupplierStoreBrowserStatus.ok);
      }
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

    test('declara un solo nombre', () {
      expect(tool().tools, <String>{'supplier_store_browser'});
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
