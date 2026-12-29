import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cash_ahead.dart';
import '../models/purchase_month.dart';
import 'cash_count_service.dart';

/// Un pago que se anotó como ya hecho.
@immutable
class BillSettlement {
  const BillSettlement({
    required this.key,
    this.expenseId,
    this.already = false,
  });

  final String key;

  /// El gasto que dejó, si salió de la caja: deshacerlo es borrarlo.
  final String? expenseId;

  /// Otra persona lo había anotado antes.
  final bool already;
}

/// Lee cuánto hay y qué viene, y anota los pagos (20261218010000).
class CashAheadService {
  CashAheadService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<CashAhead> load() async {
    final ahead =
        CashAhead.fromMap(await _supabase.rpc<Object?>('cash_ahead_v1'));
    if (ahead == null) throw const FormatException('cash_ahead_v1 sin cuenta');
    return ahead;
  }

  /// El presupuesto de compra del mes, para quien compra. Quien no lleva la
  /// contabilidad recibe lo que queda y no de dónde sale ([PurchaseMonth.isOpen]).
  /// Nulo si el taller todavía no tiene compras en tres meses.
  Future<PurchaseMonth?> loadForBuying() async {
    final raw = await _supabase.rpc<Object?>('purchase_budget_v1');
    if (raw is! Map) throw const FormatException('purchase_budget_v1 sin mes');
    return PurchaseMonth.fromMap(raw['month']);
  }

  /// Agrega un pago o lo cambia. El [PlannedBill.id] lo pone la app: un envío
  /// repetido no lo agrega dos veces.
  Future<void> save(PlannedBill bill, {bool active = true}) async {
    await _supabase.rpc<Object?>(
      'save_planned_bill_v1',
      params: {
        'p_bill_id': bill.id,
        'p_label': bill.label,
        'p_amount': bill.amount,
        'p_first_on': _date(bill.firstOn),
        'p_every_months': bill.everyMonths,
        'p_active': active,
      },
    );
    _changed();
  }

  /// «Ya se pagó»: deja el gasto o el asiento, según de dónde salió.
  Future<BillSettlement> settle(
    String key, {
    required int amount,
    required DateTime paidOn,
    required BillSource source,
  }) async {
    final raw = await _supabase.rpc<Object?>(
      'settle_bill_v1',
      params: {
        'p_key': key,
        'p_amount': amount,
        'p_paid_on': _date(paidOn),
        'p_source': source.code,
      },
    );
    if (raw is! Map) throw const FormatException('settle_bill_v1 sin pago');
    _changed();
    return BillSettlement(
      key: key,
      expenseId: raw['expense_id']?.toString(),
      already: raw['replayed'] == true,
    );
  }

  /// El gasto de la caja se borra antes, por su camino de siempre.
  Future<void> undo(String key) async {
    await _supabase
        .rpc<Object?>('undo_bill_settlement_v1', params: {'p_key': key});
    _changed();
  }

  /// La caja, «Hoy» y esta cuenta se leen de nuevo juntas.
  static void _changed() => CashCountService.changes.value++;

  /// Quien no lleva la contabilidad no ve la cuenta.
  static bool isForbidden(Object error) =>
      error is PostgrestException &&
      (error.message.contains('cash_ahead_forbidden') ||
          error.message.contains('purchase_budget_forbidden'));

  static String _date(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
