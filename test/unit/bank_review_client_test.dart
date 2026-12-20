import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_review_client.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';

class _Database implements DatabaseService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  _Database(this.supabase);
  @override
  final SupabaseClient supabase;

  @override
  Future<String?> getTenantId() async => 'taller';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Textos de banco sin completar la última palabra ni alterar documentos',
      () {
    expect(bankDisplayTitle('  PROVEEDOR  MECÁNICO CENTR '),
        'Proveedor Mecánico Centr');
    expect(bankDisplayTitle('Sueldo de TÉCNICA DEL TALLER'),
        'Sueldo de Técnica del Taller');
    expect(
        bankDisplayTitle('Abono de IVA · FV-00124'), 'Abono de IVA · FV-00124');
    expect(bankDisplayTitle('COMISIÓN DE TARJETAS'), 'Comisión de Tarjetas');
    expect(bankDisplayTitle('Taller SpA'), 'Taller SpA');
    expect(bankMoney(81500, direction: 'debit'), r'−$81.500');
    expect(bankMoney(1000200, direction: 'credit'), r'+$1.000.200');
    expect(bankMoney(-120), r'−$120');
    expect(bankPeriod('2026-12-01', '2026-12-16'), '1 al 16 dic');
    expect(bankPeriod('2026-11-30', '2026-12-16'), '30 nov al 16 dic');
    expect(bankPeriod('2025-12-31', '2026-01-01'), '31 dic 2025 al 1 ene 2026');
    expect(bankPeriod(null, '2026-12-16'), isEmpty);
    expect(bankPeriod('2026-12-16', '2026-12-16'), '16 dic');
  });

  test('La llave sobrevive al cierre de la pantalla hasta recibir respuesta',
      () async {
    final keys = <String>[];
    final pending = Completer<BankReviewJson>();
    Future<BankReviewJson> call(String name, BankReviewJson args) async {
      expect(name, 'answer_bank_question_v1');
      expect(args['p_option'], 1);
      expect(args['p_row_id'], 'movimiento');
      expect(args['p_version'], 'v1');
      expect(args, hasLength(4));
      keys.add(args['p_operation_key'] as String);
      if (keys.length == 1) return pending.future;
      return {'stale': true, 'question': null};
    }

    BankReviewClient client(String scope) =>
        BankReviewClient(rpc: call, operationScope: scope);
    final first = client('taller-a');
    final a = first.answer('movimiento', 1, 'v1');
    expect(identical(first.answer('movimiento', 1, 'v1'), a), isTrue);
    final check = expectLater(a, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    pending.completeError(StateError('Corte'));
    await check;
    final store = await SharedPreferences.getInstance();
    expect(store.getKeys(), hasLength(1));
    expect(store.getKeys().single, isNot(contains('movimiento')));
    expect(store.getString(store.getKeys().single), keys.first);
    await client('taller-b').answer('movimiento', 1, 'v1');
    expect(keys.last, isNot(keys.first));
    await client('taller-a').answer('movimiento', 1, 'v1');
    expect(keys.last, keys.first);
    expect(store.getKeys(), isEmpty);
    await first.answer('movimiento', 1, 'v1');
    expect(keys.last, isNot(keys.first));
  });

  test('Deshacer conserva su llave tras un corte y la renueva al confirmar',
      () async {
    final keys = <String>[];
    final client = BankReviewClient(rpc: (name, args) async {
      expect(name, 'undo_bank_reconciliation_v1');
      expect(args['p_row_id'], 'fila');
      expect(args['p_reason'], isNotEmpty);
      keys.add(args['p_operation_key'] as String);
      if (keys.length == 1) throw StateError('Corte');
      return {'row_id': 'fila', 'replayed': keys.length == 2};
    });
    await expectLater(client.undo('fila'), throwsStateError);
    await client.undo('fila');
    await client.undo('fila');
    expect(keys[0], keys[1]);
    expect(keys[1], isNot(keys[2]));
  });

  test(
      'Lee la pregunta y el historial disponibles sin atribuir un autor supuesto',
      () async {
    final client = BankReviewClient(rpc: (name, args) async {
      expect(name, 'get_bank_autopilot_v1');
      expect(args, {
        'p_import_ids': ['archivo']
      });
      return {
        'mode': 'on',
        'rows': [
          {
            'row_id': 'uno',
            'import_id': 'archivo',
            'automatic': true,
            'can_undo': true,
            'evidence': 'Un único pago',
            'close_kind': 'operation'
          },
          {
            'row_id': 'dos',
            'import_id': 'archivo',
            'held_by_person': true,
            'undone': true,
            'question': {
              'row_id': 'dos',
              'version': 'v1',
              'title': 'OTRO CARGO',
              'options': []
            }
          },
          {'row_id': 'fuera', 'import_id': 'otro'},
        ]
      };
    });
    final rows = await client.status(['archivo']);
    expect(rows.keys, unorderedEquals(['uno', 'dos']));
    expect(rows['uno']!.automatic && rows['uno']!.canUndo, isTrue);
    expect(rows['dos']!.undone, isTrue);
    expect(rows['dos']!.undoneBy, isNull);
    expect(rows['dos']!.undoneAt, isNull);
    expect(rows['dos']!.question?['version'], 'v1');
  });

  test('Sin filas legibles no se supone que el banco todavía no miró',
      () async {
    final client = BankReviewClient(rpc: (name, args) async => {'mode': 'on'});
    await expectLater(client.status(['archivo']), throwsFormatException);
  });

  test(
      'La ruta resuelve cuenta y sesión en el taller, y la recarga compara revisiones',
      () async {
    final requests = <Uri>[];
    final db = _Database(SupabaseClient('https://erp.example.invalid', 'local',
        httpClient: MockClient((req) async {
      final q = req.url.queryParameters;
      requests.add(req.url);
      expect(q['tenant_id'], 'eq.taller');
      final data = switch (req.url.pathSegments.last) {
        'bank_statement_rows' => [
            {'import_id': 'archivo'}
          ],
        'bank_statement_imports' when q['select'] == 'id,revision' => [
            {'id': 'archivo', 'revision': 5}
          ],
        'bank_statement_imports'
            when q['select'] == 'id,session_id,automatic' =>
          [
            {'id': 'archivo', 'session_id': 'sesión', 'automatic': true},
            {'id': 'segundo', 'session_id': 'sesión', 'automatic': true},
          ],
        'bank_statement_imports' => [
            {'session_id': 'sesión', 'erp_account_id': 'banco'}
          ],
        'bank_reconciliation_rules' => [
            {
              'id': 'regla',
              'account_id': 'cuenta',
              'pattern': 'servicio nube',
              'created_at': '2026-12-12T12:00:00Z'
            }
          ],
        'accounts' => [
            {'id': 'cuenta', 'name': 'Servicios digitales'}
          ],
        _ => throw StateError('Otra lectura'),
      };
      return http.Response.bytes(utf8.encode(jsonEncode(data)), 200,
          request: req,
          headers: {'content-type': 'application/json; charset=utf-8'});
    })));
    var removed = false;
    final client = BankReviewClient(
        database: db,
        rpc: (name, args) async {
          if (name == 'delete_bank_reconciliation_rule_v1') {
            expect(args, {'p_rule_id': 'regla'});
            removed = true;
            return null;
          }
          expect(name, 'get_bank_autopilot_v1');
          return {
            'mode': 'on',
            'automatic_imports': ['archivo'],
            'rows': [
              {
                'row_id': 'archivo',
                'import_id': 'archivo',
                'automatic': false,
                'undone': true,
                'undone_by_name': 'Contabilidad',
                'undone_at': '2026-12-17T12:12:00+00:00',
              },
              {'row_id': 'segundo', 'import_id': 'segundo', 'automatic': true},
              {'row_id': 'persona', 'import_id': 'segundo', 'automatic': false},
            ]
          };
        });
    final destination = await client.resolve(rowId: 'fila');
    expect(destination?.sessionId, 'sesión');
    expect(destination?.accountId, 'banco');
    expect(requests.first.queryParameters['id'], 'eq.fila');
    expect(requests[1].queryParameters['id'], 'eq.archivo');
    expect(await client.resolve(sessionId: 'distinta', importId: 'archivo'),
        isNull);
    expect((await client.resolve(sessionId: 'sesión'))?.accountId, 'banco');
    expect(await client.changed({'archivo': 5}), isFalse);
    expect(await client.changed({'archivo': 4}), isTrue);
    final rows = await client.status(['archivo', 'segundo']);
    expect(rows['archivo']!.automaticStatement, isTrue);
    expect(rows['segundo']!.automaticStatement, isFalse);
    expect(rows['archivo']!.undoneBy, 'Contabilidad');
    expect(rows['archivo']!.undoneAt, DateTime.utc(2026, 12, 17, 12, 12));
    expect(rows['segundo']!.undoneBy, isNull);
    final rule = (await client.rules()).single;
    expect(rule.account, 'Servicios digitales');
    expect(rule.pattern, 'servicio nube');
    expect(rule.createdAt.day, 12);
    await client.deleteRule(rule.id);
    expect(removed, isTrue);
  });
}
