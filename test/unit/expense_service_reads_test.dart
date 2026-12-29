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
            'expense_id': _expense,
            'amount': 8000,
            'payment_date': '2026-12-20T15:00:00Z',
          },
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
}
