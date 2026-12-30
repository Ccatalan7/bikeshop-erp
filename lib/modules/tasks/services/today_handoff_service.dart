import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/today_handoff.dart';

/// De dónde salió un traspaso. Con esto se mide cuál de los lugares se usa.
enum TodayHandoffSource {
  /// La línea que aparece antes de terminar el turno.
  strip('strip'),

  /// Al marcar la salida en el reloj control.
  clock('clock'),

  /// «Repartir», a cualquier hora.
  sheet('sheet'),

  /// Una sola cosa, desde su ficha.
  row('row'),

  /// Dicho en una frase, y Claude la ordenó.
  said('assistant');

  const TodayHandoffSource(this.code);
  final String code;
}

/// Reparte lo de «Hoy» (`agent_today_assign_v1`, 20261231080000).
class TodayHandoffService {
  TodayHandoffService({SupabaseClient? client}) : _client = client;

  static TodayHandoffService shared = TodayHandoffService();

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Le deja [items] a [employeeId] para el turno de [day]. [handoffId] lo pone
  /// quien llama: reintentar no reparte dos veces. [fromId] es la persona que
  /// las deja, que en el computador del taller no siempre es la cuenta.
  Future<TodayHandoffResult> assign({
    required String handoffId,
    required String employeeId,
    required DateTime day,
    required List<TodayHandoffItem> items,
    required TodayHandoffSource source,
    String? fromId,
    DateTime? openedAt,
  }) async {
    final answer = await _supabase.rpc('agent_today_assign_v1', params: {
      'p_handoff': handoffId,
      'p_employee': employeeId,
      'p_day': _date(day),
      'p_items': [for (final item in items) item.toMap()],
      'p_from': fromId,
      'p_source': source.code,
      'p_opened_at': openedAt?.toUtc().toIso8601String(),
    });
    return TodayHandoffResult.fromMap(answer as Map);
  }

  /// Se arrepiente del traspaso entero: lo que tenía otra persona vuelve a ella.
  Future<void> undo(String handoffId) => _supabase
      .rpc('agent_today_unassign_v1', params: {'p_handoff': handoffId});

  /// Devuelve esas cosas a la lista de todos.
  Future<void> release(List<String> ids) =>
      _supabase.rpc('agent_today_unassign_v1', params: {'p_ids': ids});

  static String _date(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

/// La llave de un traspaso mientras no se sabe si llegó. Mandar lo mismo después de
/// un corte es el mismo, y «Deshacer» lo encuentra.
class TodayHandoffTries {
  final _unanswered = <String, String>{};

  Future<TodayHandoffResult> assign({
    required String employeeId,
    required DateTime day,
    required List<TodayHandoffItem> items,
    required TodayHandoffSource source,
    String? fromId,
    DateTime? openedAt,
  }) async {
    final what = jsonEncode([
      employeeId,
      day.toIso8601String(),
      for (final item in items) item.toMap(),
    ]);
    final TodayHandoffResult result;
    try {
      result = await TodayHandoffService.shared.assign(
        handoffId: _unanswered[what] ??= const Uuid().v4(),
        employeeId: employeeId,
        day: day,
        items: items,
        source: source,
        fromId: fromId,
        openedAt: openedAt,
      );
    } on PostgrestException {
      // La base contestó que no: lo que se mande después es otro.
      _unanswered.remove(what);
      rethrow;
    }
    _unanswered.remove(what);
    return result;
  }
}
