import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/day_close.dart';

class DayCloseService {
  DayCloseService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  Future<DayClose?> load(String? day) async {
    final requested = day == null ? null : closeDate(day);
    final response = await (_client ?? Supabase.instance.client).rpc<Object?>(
      'day_close_v1',
      params: {if (day != null) 'p_day': day},
    );
    if (response == null) return null;
    final result = DayClose.fromMap(response as Map);
    if (requested != null && result.day != requested) {
      throw const FormatException('El cierre corresponde a otro día');
    }
    return result;
  }
}
