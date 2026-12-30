import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/financial_report.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_reports_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    );
  });

  Future<Map<String, dynamic>> asked(DateRange range,
      {required bool cash}) async {
    final database = _Database();
    await FinancialReportsService(database).generateIncomeStatement(
      startDate: range.start,
      endDate: range.end,
      isCashFlow: cash,
    );
    return database.params.single;
  }

  final today = DateTime(2026, 12, 19);
  final tomorrow = DateTime(2026, 12, 20);

  test('en caja el último día cuenta entero aunque llegue como fecha',
      () async {
    final params =
        await asked(DateRange(DateTime(2026, 1, 1), today), cash: true);
    final end = DateTime.parse(params['p_end_date'] as String);
    expect(end.isUtc, isTrue);
    expect(end.isBefore(tomorrow), isTrue);
    // Un cobro de las 18:40 de ese día, y hasta el último instante.
    expect(end.isBefore(DateTime(2026, 12, 19, 18, 40)), isFalse);
    expect(tomorrow.difference(end), const Duration(microseconds: 1));
    expect(DateTime.parse(params['p_start_date'] as String),
        DateTime(2026, 1, 1).toUtc());
  });

  test('un período que ya terminaba al final del día queda igual', () async {
    final params = await asked(
        DateRange(DateTime(2026, 12, 1), DateTime(2026, 12, 31, 23, 59, 59)),
        cash: true);
    expect(
        DateTime(2027)
            .difference(DateTime.parse(params['p_end_date'] as String)),
        const Duration(microseconds: 1));
  });

  test('devengado sigue comparando fechas, sin zona', () async {
    final params =
        await asked(DateRange(DateTime(2026, 1, 1), today), cash: false);
    expect(params['p_start_date'], '2026-01-01T00:00:00.000');
    expect(params['p_end_date'], '2026-12-19T00:00:00.000');
  });

  // El sueldo pagado por nómina y el anotado como gasto venían en dos filas.
  test('una cuenta que llega dos veces es una sola línea', () async {
    Map<String, dynamic> row(num amount) => {
          'category': 'operatingExpense',
          'account_code': '6101-04',
          'account_name': 'Salario de prueba',
          'amount': amount,
        };
    final database = _Database()..rows = [row(100000), row(15000)];
    final statement =
        await FinancialReportsService(database).generateIncomeStatement(
      startDate: DateTime(2026, 12),
      endDate: today,
    );
    expect(statement.operatingExpenses.single.amount, 115000);
    expect(statement.totalOperatingExpenses, 115000);
  });
}

class _Database extends DatabaseService {
  final List<Map<String, dynamic>> params = [];
  List<Map<String, dynamic>> rows = const [];

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    expect(functionName, 'get_income_statement_data');
    this.params.add(params!);
    return rows;
  }
}
