import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/business_cut.dart';

/// Vuelve a leer un corte del negocio: lo que hay detrás de una barra, o lo
/// mismo mirado de otra forma (20261217090000). La base revisa el permiso de
/// quien lo toca; aquí no se gasta crédito del asistente.
class BusinessCutService {
  const BusinessCutService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  /// [ask] es lo que arman [BusinessCut.ask] y [BusinessCut.askInside].
  Future<BusinessCut> read(Map<String, Object?> ask) async {
    final client = _client ?? Supabase.instance.client;
    final cut = BusinessCut.tryParse(
      await client.rpc('business_cut_v1', params: {'p_cut': ask}),
    );
    if (cut == null) {
      throw const FormatException('business_cut_v1 sin un corte');
    }
    return cut;
  }
}
