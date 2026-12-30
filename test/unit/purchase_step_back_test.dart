import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_receipt.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/purchases/widgets/purchase_goods_first.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// Sacar la mercadería y los pagos y volver atrás es una sola orden a la base
/// (`purchase_step_back_v1`), con lo que la persona vio.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'test-key');
  });

  late _Database database;
  late TenantService tenant;
  late PurchaseService service;
  setUp(() {
    database = _Database();
    tenant = TenantService.testing(
      currentUserId: () => null,
      profileLookup: (_) async => const [],
    );
    service = PurchaseService(database, tenant);
  });
  tearDown(() {
    service.dispose();
    database.dispose();
    tenant.dispose();
  });

  test('una orden, y la compra se lee como quedó', () async {
    var notices = 0;
    service.addListener(() => notices++);
    final purchase = await service.stepBackTakingGoodsOut(
        'compra-a', PurchaseInvoiceStatus.draft,
        receiptIds: ['rec-2', 'rec-1']);
    expect(database.orders.keys, ['purchase_step_back_v1']);
    expect(database.orders['purchase_step_back_v1'], {
      'p_purchase_invoice_id': 'compra-a',
      'p_to': 'draft',
      'p_receipt_ids': ['rec-2', 'rec-1'],
    });
    expect(database.writes, isEmpty,
        reason: 'el estado lo cambia la misma orden');
    expect(purchase?.status, PurchaseInvoiceStatus.draft);
    expect(notices, greaterThan(0));
  });

  test('con pagos, dice cuáles', () async {
    await service.stepBackTakingGoodsOut(
        'compra-a', PurchaseInvoiceStatus.draft,
        receiptIds: const [], paymentIds: ['pago-1']);
    expect(database.orders['purchase_step_back_v1'], {
      'p_purchase_invoice_id': 'compra-a',
      'p_to': 'draft',
      'p_receipt_ids': <String>[],
      'p_payment_ids': ['pago-1'],
    });
  });

  test('deshacer un pago lo borra, y la compra se lee como quedó', () async {
    final purchase = await service.undoPayment('compra-a', 'pago-1');
    expect(database.writes, ['borra purchase_payments pago-1']);
    expect(purchase?.id, 'compra-a');
  });

  test('hecho en la base, una relectura que falla no dice que no se pudo',
      () async {
    database.unreadable = true;
    expect(await service.undoPayment('compra-a', 'pago-1'), isNull,
        reason: 'repetirlo ofrecería el pago siguiente');
    expect(database.writes, ['borra purchase_payments pago-1']);
    expect(
        await service.stepBackTakingGoodsOut(
            'compra-a', PurchaseInvoiceStatus.draft,
            receiptIds: const []),
        isNull);
    final sent = await service.updateInvoiceStatus(
        'compra-a', PurchaseInvoiceStatus.sent);
    expect(sent?.status, PurchaseInvoiceStatus.sent,
        reason: 'lo que devolvió el cambio mismo');
  });

  test('si la base no deja, llega su motivo tal cual', () async {
    database.refuses = const PostgrestException(
        message: 'Cambió lo que entró de esta compra.',
        code: 'P0001',
        hint: 'purchase_goods_changed');
    await expectLater(
        service.stepBackTakingGoodsOut('compra-a', PurchaseInvoiceStatus.sent,
            receiptIds: const []),
        throwsA(isA<PostgrestException>()
            .having((error) => error.hint, 'hint', 'purchase_goods_changed')));
  });

  test('lo que hay adentro se lee sin suponer nada', () {
    final inside = PurchaseGoodsInside.fromJson({
      'first': true,
      'below_zero': 2,
      'receipts': [
        {
          'id': 'rec-2',
          'number': 'REC-02',
          'received_at': '2026-11-09T19:00:00Z',
          'units': 4
        },
        {
          'id': 'rec-1',
          'number': 'REC-01',
          'received_at': '2026-11-06T19:00:00Z',
          'units': 8
        },
      ],
    });
    expect(inside.units, 12);
    expect(inside.receipts.first.number, 'REC-02');
    expect(inside.payments, isEmpty);
    expect(PurchaseGoodsInside.fromJson(const {}).isEmpty, isTrue);
    expect(
        PurchaseGoodsInside.fromJson({
          'first': false,
          'receipts': [
            {'id': 'rec-1', 'received_at': '2026-11-06T19:00:00Z', 'units': 8},
          ],
        }).isEmpty,
        isTrue,
        reason: 'el taller no exige sacarla antes');
    final paid = PurchaseGoodsInside.fromJson({
      'payments': [
        {
          'id': 'pago-1',
          'amount': 30000,
          'date': '2026-11-06T15:00:00Z',
          'method': 'Transferencia',
          'bank': true,
          'advance': false
        },
      ],
    });
    expect(paid.isEmpty, isFalse);
    expect(paid.payments.single.amount, 30000);
    expect((paid.payments.single.inBank, paid.payments.single.inFavor),
        (true, false));
  });

  test('por qué no se pudo, en palabras', () {
    String why(String message) =>
        purchaseRefusal(PostgrestException(message: message));
    expect(
        why('Void posted supplier returns before voiding this purchase '
            'receipt'),
        'tiene una devolución al proveedor, que se anula primero');
    expect(
        why('Void active receipt discrepancy resolutions before voiding this '
            'purchase receipt'),
        'tiene una diferencia ya resuelta, que se anula primero');
    expect(
        why('Stock update would consume 2 units reserved for online orders; '
            'available floor is 2'),
        'un pedido web tiene apartada una parte');
    expect(why('Esta compra está pagada: primero se deshace su pago.'),
        'Esta compra está pagada: primero se deshace su pago.');
    expect(
        why('Legacy purchase payment journals are ambiguous (journals 2); '
            'correction stopped for accounting review'),
        'el asiento de su pago no está claro: se revisa en Contabilidad');
    for (final (code, said) in const [
      ('40P01', 'deadlock detected'),
      ('55P03', 'canceling statement due to lock timeout'),
      ('57014', 'canceling statement due to statement timeout'),
    ]) {
      expect(purchaseRefusal(PostgrestException(message: said, code: code)),
          'la base está ocupada, inténtalo de nuevo',
          reason: 'nadie en el taller lee inglés de base de datos');
    }
    expect(goodsOutText(1, 0), '1 unidad fuera del stock');
    expect(
        goodsOutText(12, 3),
        '12 unidades fuera del stock, 3 productos bajo cero hasta recibirla de '
        'nuevo');
  });
}

class _Database extends DatabaseService {
  final orders = <String, Map<String, dynamic>?>{};
  final writes = <String>[];
  PostgrestException? refuses;
  bool unreadable = false;
  String _status = 'confirmed';

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    if (refuses case final refusal?) throw refusal;
    orders[functionName] = params;
    _status = '${params?['p_to']}';
    return {'status': _status, 'receipts': 2, 'units': 12, 'below_zero': 0};
  }

  @override
  Future<Map<String, dynamic>> update(
      String table, String id, Map<String, dynamic> data,
      {bool applyTimestamps = true, String? selectColumns}) async {
    writes.add('$table $data');
    return _row(id, '${data['status']}');
  }

  @override
  Future<void> delete(String table, String id) async =>
      writes.add('borra $table $id');

  @override
  Future<Map<String, dynamic>?> selectById(String table, String id,
      {String? selectColumns}) async {
    if (unreadable) throw Exception('sin conexión');
    return _row(id, _status);
  }

  Map<String, dynamic> _row(String id, String status) => {
        'id': id,
        'tenant_id': 'taller-a',
        'invoice_number': 'DOC-A',
        'supplier_id': 'proveedor-a',
        'date': '2026-11-05',
        'status': status,
        'total': 1000,
      };
}
