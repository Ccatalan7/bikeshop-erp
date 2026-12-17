import 'package:vinabike_erp/modules/accounting/models/cash_count.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_service.dart';

/// La caja de una prueba: lo que devuelve la base, y lo que se le mandó.
class FakeCashCountService extends CashCountService {
  FakeCashCountService({
    Map<String, Object?>? context,
    Map<String, Object?>? history,
  })  : contextRaw = context ?? cashContextRaw(),
        historyRaw = history ?? const {'expected': 0, 'counts': <Object?>[]};

  Map<String, Object?> contextRaw;
  Map<String, Object?> historyRaw;

  final List<Map<String, Object?>> sent = [];

  /// Los errores de los próximos envíos, en orden. Nulo es que llegó.
  final List<Object?> failures = [];

  /// Lo que contesta el próximo envío, en vez de lo que se mandó.
  Map<String, Object?>? answer;
  int contextReads = 0;

  @override
  Future<CashCountContext> context() async {
    contextReads++;
    return CashCountContext.fromMap(contextRaw)!;
  }

  @override
  Future<CashHistory> history({int limit = 60}) async =>
      CashHistory.fromMap(historyRaw)!;

  /// Los fletes que se anotaron, y lo que cambia en la base al hacerlo.
  final List<String> freights = [];
  void Function()? onFreight;

  @override
  Future<CashFreight> recordFreight(String freightOrder) async {
    freights.add(freightOrder);
    final failure = failures.isEmpty ? null : failures.removeAt(0);
    if (failure != null) throw failure;
    onFreight?.call();
    return const CashFreight(expenseId: 'gasto-flete', amount: 11900);
  }

  @override
  Future<CashCount> record({
    required String operationKey,
    required int counted,
    Map<int, int> pieces = const {},
    List<CashItem> items = const [],
    String? note,
    String? replaces,
  }) async {
    sent.add({
      'key': operationKey,
      'counted': counted,
      'pieces': pieces,
      'items': [for (final item in items) item.toCommand()],
      'note': note,
      'replaces': replaces,
    });
    final failure = failures.isEmpty ? null : failures.removeAt(0);
    if (failure != null) throw failure;
    final expected = (contextRaw['expected']! as int) +
        items.fold<int>(0, (sum, item) => sum + item.amount);
    final given = answer;
    answer = null;
    return CashCount.fromMap(given ??
        {
          'id': 'conteo-${sent.length}',
          'at': '2026-12-17T21:50:00Z',
          'counted': counted,
          'expected': expected,
          'difference': counted - expected,
          'by': 'Bruno Sintético',
          'source': 'count',
          'key': operationKey,
          'items': [
            for (final item in items)
              {
                'kind': item.kind.code,
                'title': item.title,
                'amount': item.amount,
                'ok': true,
              },
          ],
        })!;
  }
}

/// Deberían haber $90.000, falta un flete de $11.900 y llegó por transferencia
/// una venta de $18.000 que quedó en efectivo. Todo inventado.
Map<String, Object?> cashContextRaw({
  int expected = 90000,
  List<Object?>? hints,
  Map<String, Object?>? last,
  String? replaces,
}) =>
    {
      'expected': expected,
      'since': '2026-12-15T21:40:00Z',
      'can_wage': true,
      'last': last ??
          {
            'id': 'anterior',
            'at': '2026-12-15T21:40:00Z',
            'counted': 52000,
            'expected': 52000,
            'difference': 0,
            'by': 'Bruno Sintético',
            'source': 'count',
            'key': 'llave-anterior',
          },
      if (replaces != null) 'replaces': replaces,
      'hints': hints ??
          [
            {
              'kind': 'freight',
              'key': 'freight:990001',
              'amount': -11900,
              'freight_order': '990001',
              'carrier': 'Courier Prueba',
              'supplier': 'Mayorista Prueba',
              'received_by': 'BRUNO SINTETICO',
              'at': '2026-12-17T19:21:00Z',
            },
            {
              'kind': 'sale_transferred',
              'key': 'payment:cobro-1',
              'amount': -18000,
              'payment_id': 'cobro-1',
              'invoice_id': 'venta-1',
              'number': 'FV-1',
              'customer': 'Camila Prueba',
              'at': '2026-12-17T15:00:00Z',
            },
            {
              'kind': 'owes',
              'key': 'invoice:venta-9',
              'amount': 15000,
              'invoice_id': 'venta-9',
              'number': 'FV-9',
              'customer': 'Elena Muestra',
              'at': '2026-12-17T18:00:00Z',
            },
          ],
      'movements': [
        {
          'entry_id': 'm1',
          'date': '2026-12-17',
          'amount': 18000,
          'kind': 'sale',
          'title': 'Camila Prueba',
          'detail': 'FV-1',
          'payment_id': 'cobro-1',
          'invoice_id': 'venta-1',
        },
        {
          'entry_id': 'm2',
          'date': '2026-12-16',
          'amount': 20000,
          'kind': 'sale',
          'title': 'Cliente Mostrador',
          'detail': 'FV-2',
          'payment_id': 'cobro-2',
          'invoice_id': 'venta-2',
        },
        {
          'entry_id': 'm3',
          'date': '2026-12-16',
          'amount': -3000,
          'kind': 'expense',
          'title': 'Ferretería Prueba',
          'detail': 'GTO-1',
          'expense_id': 'gasto-1',
        },
      ],
      'other_payments': [
        {
          'payment_id': 'cobro-3',
          'invoice_id': 'venta-3',
          'amount': 9000,
          'title': 'Diego Ejemplo',
          'detail': 'FV-3',
          'method': 'Tarjeta de débito',
          'at': '2026-12-17T16:00:00Z',
        },
      ],
      'methods': [
        {'id': 'medio-transfer', 'code': 'transfer', 'name': 'Transferencia'},
        {
          'id': 'medio-debito',
          'code': 'card_debit',
          'name': 'Tarjeta de débito'
        },
      ],
      'workers': [
        {'id': 'persona-1', 'name': 'Bruno Sintético'},
        {'id': 'persona-2', 'name': 'Ana Muestra'},
      ],
    };
