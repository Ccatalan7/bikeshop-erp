import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/expense.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_line.dart';
import 'package:vinabike_erp/modules/accounting/services/expense_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

const _shop = '00000000-0000-4000-8000-000000000001';
const _expense = '00000000-0000-4000-8000-0000000000e1';

/// Abrir un gasto bajaba los 349 para encontrarlo y sus líneas, pagos y archivos
/// venían uno tras otro; cada guardado volvía a bajarlos todos antes de responder
/// (R-267).
void main() {
  late List<http.Request> asked;
  late ExpenseService service;

  /// Lo que contesta cada comando. Sin él, la base todavía no lo tiene.
  late Map<String, Object> commands;
  Map<String, String>? refusal;

  Map<String, dynamic> row(String table) => switch (table) {
        'expenses' => {
            'id': _expense,
            'tenant_id': _shop,
            'expense_number': 'GTO-7',
            'issue_date': '2026-12-20T15:00:00Z',
            'updated_at': '2026-12-20T15:00:00Z',
            'posting_status': 'posted',
            'payment_status': 'paid',
            'total_amount': 8000,
          },
        'expense_lines' => {
            'id': 'l-1',
            'tenant_id': _shop,
            'expense_id': _expense,
            'line_index': 0,
            'account_id': 'c-1',
            'account_code': '7001',
            'account_name': 'Insumos de Taller',
            'description': 'Huincha',
            'quantity': 1,
            'unit_price': 8000,
            'subtotal': 8000,
            'total': 8000,
          },
        'expense_payments' => {
            'id': 'pago-1',
            'expense_id': _expense,
            'amount': 8000,
            'payment_date': '2026-12-20T15:00:00Z',
          },
        'bank_reconciliation_allocations' => {'row_id': 'movimiento-9'},
        _ => const {},
      };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'local',
      httpClient: MockClient((request) async {
        asked.add(request);
        final path = request.url.pathSegments.last;
        if (refusal case final refused? when request.url.path.contains('rpc')) {
          return http.Response(jsonEncode(refused), 400,
              request: request,
              headers: const {'content-type': 'application/json'});
        }
        if (request.url.path.contains('/rpc/') &&
            path != 'save_expense_aggregate') {
          final answer = commands[path];
          return http.Response(
              answer == null
                  ? jsonEncode({
                      'code': 'PGRST202',
                      'message': 'Could not find the function public.$path',
                    })
                  : jsonEncode(answer),
              answer == null ? 404 : 200,
              request: request,
              headers: const {'content-type': 'application/json'});
        }
        final one = row(path);
        final Object body = path == 'save_expense_aggregate'
            ? {'expense': row('expenses')}
            : (request.headers['Accept'] ?? '').contains('vnd.pgrst.object')
                ? one
                : [if (one.isNotEmpty) one];
        return http.Response(jsonEncode(body), 200,
            request: request,
            headers: const {'content-type': 'application/json'});
      }),
    );
  });

  setUp(() {
    asked = [];
    commands = {};
    refusal = null;
    service = ExpenseService(DatabaseService(
        tenantService: TenantService.testing(
            currentUserId: () => 'user',
            profileLookup: (_) async => [
                  {'tenant_id': _shop}
                ])));
    addTearDown(service.dispose);
  });

  /// Las veces que se bajaron los gastos sin decir cuál.
  Iterable<http.Request> all() => asked.where((request) =>
      request.method == 'GET' &&
      request.url.path.endsWith('/expenses') &&
      !request.url.queryParameters.containsKey('id'));

  test('leer un gasto lee ese gasto', () async {
    final expense = await service.getExpense(_expense);
    expect(expense?.expenseNumber, 'GTO-7');
    expect(expense?.lines.single.accountName, 'Insumos de Taller');
    expect(expense?.payments.single.amount, 8000);
    expect(expense?.attachments, isEmpty);
    expect(all(), isEmpty);
    expect(asked, hasLength(4));
  });

  test('guardar no vuelve a bajar los gastos, y quien los pida los lee frescos',
      () async {
    await service.fetchExpenses();
    await service.fetchExpenses();
    expect(all(), hasLength(1), reason: 'la segunda sale de la memoria');
    final saved = await service.saveExpense(Expense(
      id: _expense,
      tenantId: _shop,
      expenseNumber: 'GTO-7',
      issueDate: DateTime.utc(2026, 12, 20, 15),
      updatedAt: DateTime.utc(2026, 12, 20, 15),
      totalAmount: 8000,
      lines: [
        ExpenseLine(
          tenantId: _shop,
          lineIndex: 0,
          accountId: 'c-1',
          accountCode: '7001',
          accountName: 'Insumos de Taller',
          quantity: 1,
          unitPrice: 8000,
          subtotal: 8000,
          taxRate: 0,
          taxAmount: 0,
          total: 8000,
        ),
      ],
    ));
    expect(saved.id, _expense);
    expect(all(), hasLength(1));
    await service.fetchExpenses();
    expect(all(), hasLength(2));
  });

  group('uno que pagó un movimiento del banco (R-269)', () {
    test('se pregunta por el gasto, sin leerlo antes', () async {
      commands['expense_bank_v1'] = {
        'row_id': 'movimiento-9',
        'origin': 'born',
        'text': 'PAGO ELECTRICIDAD VALLE',
        'amount': 41650,
        'others': [
          {'what': 'Agua', 'amount': 18200},
        ],
        'can_correct': true,
        'can_remove': true,
      };
      final bank = await service.bankRowOf(_expense);
      expect(bank?.id, 'movimiento-9');
      expect(bank?.name, 'Pago Electricidad Valle');
      expect(bank?.isBorn, isTrue);
      expect(bank?.others.single, (what: 'Agua', amount: 18200.0));
      expect(bank?.canCorrect, isTrue);
      expect(asked, hasLength(1));
      expect(jsonDecode(asked.single.body), {'p_expense_id': _expense});
    });

    test('eliminar es una sola escritura, con su llave', () async {
      commands['remove_expense_v1'] = {'outcome': 'void', 'replayed': false};
      await service.deleteExpense(_expense);
      await service.deleteExpense(_expense);
      expect(asked, hasLength(2));
      final keys = {
        for (final request in asked)
          (jsonDecode(request.body) as Map)['p_operation_key']
      };
      expect(keys, hasLength(2), reason: 'cada vez es otra');
    });

    test('si la base lo rechaza, se lee sólo la razón', () async {
      refusal = {
        'code': '23514',
        'message': 'Un sueldo se corrige en su nómina',
        'hint': 'expense_of_payroll',
      };
      await expectLater(
          service.deleteExpense(_expense),
          throwsA(isA<ExpenseRefused>().having((error) => '$error', 'dice',
              'Un sueldo se corrige en su nómina')));
      final stored = await service.getExpense(_expense);
      refusal = {
        'code': '23514',
        'message': 'El monto, el medio y la fecha son del movimiento del banco',
        'hint': 'expense_money_from_bank',
      };
      await expectLater(
          service.saveExpense(stored!),
          throwsA(isA<ExpenseRefused>().having((error) => '$error', 'dice',
              'El monto, el medio y la fecha son del movimiento del banco')));
    });

    test('con una base anterior sólo lleva al movimiento', () async {
      final bank = await service.bankRowOf(_expense);
      expect(bank?.id, 'movimiento-9');
      expect(bank?.canCorrect, isFalse);
      expect(bank?.canRemove, isFalse);
      expect(bank?.name, 'Movimiento');
    });

    test('y elimina como antes', () async {
      await service.deleteExpense(_expense);
      expect(
          asked
              .where((request) => request.method == 'DELETE')
              .map((request) => request.url.pathSegments.last),
          ['expense_links', 'expense_payments', 'expenses']);
    });
  });
}
