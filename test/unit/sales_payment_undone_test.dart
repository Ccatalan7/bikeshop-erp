import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/sales/widgets/undo_sales_payment.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// Deshacer el pago de una venta: cuál es lo dice la base
/// (`sales_payment_to_undo_v1`), se borra una fila y la venta se lee como quedó.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'test-key');
  });

  late _Database database;
  late TenantService tenant;
  late AccountingService accounting;
  late SalesService sales;
  setUp(() {
    database = _Database();
    tenant = TenantService.testing(
      currentUserId: () => null,
      profileLookup: (_) async => const [],
    );
    accounting = AccountingService(database);
    sales = SalesService(database, accounting, tenant);
  });
  tearDown(() {
    sales.dispose();
    accounting.dispose();
    database.dispose();
    tenant.dispose();
  });

  test('qué se va a deshacer se pregunta por una venta, no se busca en todas',
      () async {
    database.last = {
      'id': 'pago-2',
      'amount': 28000,
      'date': '2026-12-29T20:16:00Z',
      'method': 'Transferencia',
      'bank': true,
      'together': 2,
    };
    final last = await sales.paymentToUndo('venta-a');
    final (asked, params) = database.asked.single;
    expect(asked, 'sales_payment_to_undo_v1');
    expect(params, {'p_invoice_id': 'venta-a'});
    expect((last!.id, last.amount, last.method, last.inBank, last.together),
        ('pago-2', 28000, 'Transferencia', true, 2));
    expect(database.reads, isEmpty);
    database.last = null;
    expect(await sales.paymentToUndo('venta-a'), isNull,
        reason: 'sin pagos vigentes');
  });

  test('se borra ese pago, y la venta se lee como quedó', () async {
    var notices = 0;
    sales.addListener(() => notices++);
    final left = await sales.undoPayment('venta-a', 'pago-2');
    expect(database.writes, ['borra sales_payments pago-2']);
    expect((left?.id, left?.status, left?.paidAmount),
        ('venta-a', InvoiceStatus.confirmed, 0));
    expect(notices, greaterThan(0));
  });

  test('si la base no deja, llega su motivo tal cual', () async {
    const why =
        'Este pago es del pedido web WEB-00-00001: se corrige en el pedido.';
    database.refuses = const PostgrestException(
        message: why, code: '23514', hint: 'sales_payment_of_online_order');
    await expectLater(
        sales.undoPayment('venta-a', 'pago-2'),
        throwsA(isA<PostgrestException>().having(
            (error) => error.hint, 'hint', 'sales_payment_of_online_order')));
    expect(database.reads, isEmpty, reason: 'no cambió nada que releer');
    expect(salesPaymentRefusal(database.refuses!), why);
  });

  test('por qué no se pudo, en palabras', () {
    String said(String message, [String? code]) =>
        salesPaymentRefusal(PostgrestException(message: message, code: code));
    expect(
        said('The active employee is not authorized to register payments',
            '42501'),
        'este usuario no tiene permiso para registrar pagos');
    expect(
        said('Payment invariants failed for operation x (ledger 1)', '23514'),
        'los montos de la venta no cuadran: se revisa en Contabilidad');
    expect(said('canceling statement due to statement timeout', '57014'),
        'la base está ocupada; hay que reintentar');
  });
}

class _Database extends DatabaseService {
  final asked = <(String, Map<String, dynamic>?)>[];
  final writes = <String>[];
  final reads = <String>[];
  Map<String, dynamic>? last;
  PostgrestException? refuses;

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    asked.add((functionName, params));
    return last;
  }

  @override
  Future<void> delete(String table, String id) async {
    if (refuses case final refusal?) throw refusal;
    writes.add('borra $table $id');
  }

  @override
  Future<List<Map<String, dynamic>>> select(
    String table, {
    String? selectColumns,
    String? where,
    List<String>? whereIn,
    String? orderBy,
    bool descending = false,
    int? limit,
    int? offset,
    bool fetchAll = false,
  }) async =>
      const [];

  @override
  Future<Map<String, dynamic>?> selectById(String table, String id,
      {String? selectColumns}) async {
    reads.add('$table $id');
    return {
      'id': id,
      'tenant_id': 'taller-a',
      'invoice_number': 'FV-A',
      'date': '2026-12-20',
      'status': 'confirmed',
      'total': 28000,
      'paid_amount': 0,
      'balance': 28000,
    };
  }
}
