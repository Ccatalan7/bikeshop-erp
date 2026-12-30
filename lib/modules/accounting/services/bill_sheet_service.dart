import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/bill_sheet.dart';

/// Lee lo que ayuda a decidir un pago. Anotarlo es de `CashAheadService`.
class BillSheetService {
  BillSheetService({SupabaseClient? client}) : _client = client;

  /// Una prueba pone el suyo.
  static BillSheetService shared = BillSheetService();

  final SupabaseClient? _client;

  /// Nulo si no se pudo leer: el pago se anota igual, con lo que ya dice la fila.
  Future<BillSheet?> load(String key) async {
    try {
      return BillSheet.fromMap(await (_client ?? Supabase.instance.client)
          .rpc<Object?>('bill_sheet_v1', params: {'p_key': key}));
    } catch (error) {
      debugPrint('[Bill] sheet not read: $error');
      return null;
    }
  }
}
