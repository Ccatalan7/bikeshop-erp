import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cash_count.dart';

/// Un flete que se anotó de un toque.
@immutable
class CashFreight {
  const CashFreight({
    required this.expenseId,
    required this.amount,
    this.already = false,
  });

  final String expenseId;
  final int amount;

  /// Otra persona lo había anotado antes.
  final bool already;
}

/// Lee y guarda los conteos de la caja (20261218008000).
class CashCountService {
  CashCountService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sube con cada conteo o flete: la página de la caja y «Hoy» se leen de
  /// nuevo.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<CashCountContext> context() async {
    final context = CashCountContext.fromMap(
        await _supabase.rpc<Object?>('cash_count_context_v1'));
    if (context == null) {
      throw const FormatException('cash_count_context_v1 sin caja');
    }
    return context;
  }

  Future<CashHistory> history({int limit = 60}) async {
    final history = CashHistory.fromMap(await _supabase.rpc<Object?>(
      'list_cash_counts_v1',
      params: {'p_limit': limit},
    ));
    if (history == null) {
      throw const FormatException('list_cash_counts_v1 sin caja');
    }
    return history;
  }

  /// Guarda lo contado y lo que se explicó, de una vez. Con la misma
  /// [operationKey], un segundo envío devuelve el mismo conteo.
  Future<CashCount> record({
    required String operationKey,
    required int counted,
    Map<int, int> pieces = const {},
    List<CashItem> items = const [],
    String? note,
    String? replaces,
  }) async {
    final count = CashCount.fromMap(await _supabase.rpc<Object?>(
      'record_cash_count_v1',
      params: {
        'p_operation_key': operationKey,
        'p_counted': counted,
        'p_denominations': pieces.isEmpty
            ? null
            : {
                for (final MapEntry(:key, :value) in pieces.entries)
                  '$key': value,
              },
        'p_items': [for (final item in items) item.toCommand()],
        'p_note': note,
        'p_replaces': replaces,
      },
    ));
    if (count == null) {
      throw const FormatException('record_cash_count_v1 sin conteo');
    }
    changes.value++;
    return count;
  }

  /// El flete que el taller pagó al recibir: a su cuenta, con su factura y
  /// enlazado a su compra.
  Future<CashFreight> recordFreight(String freightOrder) async {
    final raw = await _supabase.rpc<Object?>(
      'record_freight_expense_v1',
      params: {'p_freight_order': freightOrder},
    );
    final id = raw is Map ? raw['expense_id']?.toString() : null;
    if (raw is! Map || id == null) {
      throw const FormatException('record_freight_expense_v1 sin gasto');
    }
    changes.value++;
    return CashFreight(
      expenseId: id,
      amount: (raw['amount'] as num?)?.round() ?? 0,
      already: raw['replayed'] == true,
    );
  }

  /// El envío anterior con esta misma identidad sí llegó, y era otra cosa.
  static bool isReused(Object error) =>
      error is PostgrestException &&
      error.message.contains('cash_count_key_reused');
}
