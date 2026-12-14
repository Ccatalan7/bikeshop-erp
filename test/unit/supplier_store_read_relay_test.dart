import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/ai_assistant/services/ai_supplier_store_browser_tool.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/supplier_store_read_relay.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// Un equipo de la tienda lee para otro el sitio que desde allá no abre
/// (R-81, 2026-12-14): Comercial Ciclo sólo contesta desde Chile, el dueño
/// pregunta desde fuera y el ERP del taller está abierto allá.

const _tenant = '11111111-1111-4111-8111-111111111111';
const _supplier = '33333333-3333-4333-8333-333333333331';
const _first = '55555555-5555-4555-8555-555555555551';

Map<String, Object?> _answer(
  String? requestId, {
  String tenant = _tenant,
  String? website = 'https://www.solochile.cl/',
  Object? otherNames,
}) =>
    <String, Object?>{
      'authorityTenantId': tenant,
      'request': requestId == null
          ? null
          : <String, Object?>{
              'requestId': requestId,
              'supplierId': _supplier,
              'supplierName': 'Sólo Chile',
              'website': website,
              'browserMethod': null,
              'query': ' camara 29 ',
              'otherNames': otherNames,
              'hasAccount': true,
              'accountSignInMayBeTried': true,
            },
    };

void main() {
  group('el pedido', () {
    test('trae el proveedor y qué buscar; el sitio, por su ficha', () {
      final parsed = SupplierReadForAnotherDevice.parse(
        _answer(_first),
        tenantId: _tenant,
      )!;
      expect(parsed.requestId, _first);
      expect(parsed.query, 'camara 29');
      expect(parsed.otherNames, isEmpty);
      expect(parsed.target.supplierId, _supplier);
      expect(parsed.target.origin, 'https://www.solochile.cl');
      expect(parsed.target.hasAccount, isTrue);
      expect(parsed.target.signInMayBeTried, isTrue);
    });

    test('de otra tienda, vacío o sin sitio no es un pedido', () {
      for (final answer in <Object?>[
        null,
        'x',
        _answer(null),
        _answer(_first, tenant: '22222222-2222-4222-8222-222222222222'),
        _answer(_first, website: null),
        _answer('no-es-un-id'),
      ]) {
        expect(
          SupplierReadForAnotherDevice.parse(answer, tenantId: _tenant),
          isNull,
        );
      }
    });
  });

  group('el relevo', () {
    late List<String> asks;
    late List<String> reads;
    late List<String> recorded;
    late Completer<void>? hold;

    SupplierStoreReadRelay relay({
      bool opens = true,
      bool mine = true,
      FutureOr<Object?> Function(String? requestId, bool claim)? door,
    }) =>
        SupplierStoreReadRelay(
          tenantId: _tenant,
          tool: SupplierStoreBrowserClientTool(
            opensFromHere: (_) async => opens,
            registeredOrigin: (_) async => 'https://www.solochile.cl',
            read: (target, query, {otherNames = const <String>[]}) async {
              reads.add(<String>[query, ...otherNames].join(' / '));
              await hold?.future;
              return SupplierStoreBrowserReading.read(
                method: SupplierStoreBrowserMethod.pageCards,
                offers: const <SupplierStoreBrowserOffer>[
                  SupplierStoreBrowserOffer(
                      name: 'CAMARA 29X2.10', price: 2345),
                ],
              );
            },
            record: ({
              required requestId,
              required target,
              required query,
              required reading,
            }) async {
              recorded.add('$requestId|${reading.status.wireName}');
            },
          ),
          door: ({requestId, required claim}) async {
            asks.add('${claim ? 'toma' : 'mira'} ${requestId ?? 'abierto'}');
            if (door != null) return door(requestId, claim);
            return _answer(claim && !mine ? null : requestId ?? _first);
          },
        );

    setUp(() {
      asks = <String>[];
      reads = <String>[];
      recorded = <String>[];
      hold = null;
    });

    test('mira, toma y lee; la lectura queda con el id del pedido', () async {
      await relay().announced(_first);
      expect(asks, <String>['mira $_first', 'toma $_first']);
      expect(reads, <String>['camara 29']);
      expect(recorded, <String>['$_first|ok']);
    });

    test('lee también con los otros nombres de la pieza', () async {
      await relay(
        door: (requestId, claim) =>
            _answer(_first, otherNames: <Object?>['cámara aro 29', 7]),
      ).announced(_first);
      expect(reads, <String>['camara 29 / cámara aro 29']);
    });

    test('un equipo que tampoco alcanza el sitio no lo toma', () async {
      await relay(opens: false).announced(_first);
      expect(asks, <String>['mira $_first']);
      expect(reads, isEmpty);
    });

    test('si otro lo tomó antes, no lo lee', () async {
      await relay(mine: false).announced(_first);
      expect(reads, isEmpty);
      expect(recorded, isEmpty);
    });

    test('al volver de un corte pregunta cuál quedó abierto', () async {
      await relay().announced(null);
      expect(asks, <String>['mira abierto', 'toma $_first']);
      expect(recorded, <String>['$_first|ok']);
    });

    test('lee dos a la vez y los demás esperan su turno', () async {
      hold = Completer<void>();
      final service = relay();
      String id(int n) => '55555555-5555-4555-8555-55555555556$n';
      final served = <Future<void>>[
        for (var n = 0; n < 3; n += 1) service.announced(id(n)),
      ];
      await pumpEventQueue();
      expect(reads, hasLength(SupplierStoreReadRelay.maxAtOnce));
      hold!.complete();
      hold = null;
      await Future.wait(served);
      await pumpEventQueue();
      expect(recorded, hasLength(3));
    });

    test('quien no ve las compras deja de escuchar', () async {
      final service = relay(
        door: (_, __) => throw const PostgrestException(
          message: 'forbidden',
          code: '42501',
        ),
      );
      await service.announced(_first);
      await service.announced(_first);
      expect(asks, hasLength(1));
    });

    test('una falla de red no lo apaga', () async {
      var failed = false;
      final service = relay(
        door: (requestId, claim) {
          if (!failed) {
            failed = true;
            throw TimeoutException('sin red');
          }
          return _answer(requestId);
        },
      );
      await service.announced(_first);
      expect(reads, isEmpty);
      await service.announced(_first);
      expect(reads, hasLength(1));
    });

    test('cerrado (otra sesión) no lee nada más', () async {
      final service = relay()..close();
      await service.announced(_first);
      expect(asks, isEmpty);
    });
  });
}
