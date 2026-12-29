import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/record_change.dart';

/// En qué terminó un «Deshacer».
enum ChangeUndo {
  done,

  /// Alguien lo cambió después: ese cambio ya no está.
  changedLater,

  /// Ya se había deshecho.
  already,
}

/// Lee quién hizo cada cambio (20261231180000). La firma la pone la base en la
/// misma transacción del cambio; aquí sólo se lee.
class ChangeHistoryService {
  ChangeHistoryService({SupabaseClient? client}) : _client = client;

  /// La de toda la app. Una prueba pone la suya.
  static ChangeHistoryService shared = ChangeHistoryService();

  /// Lo que acepta la base de una vez.
  static const int marksLimit = 400;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Lo último de cada dato, por cosa. Lo que nunca cambió no viene. [slots]:
  /// sólo esos datos, para una lista que muestra uno.
  Future<Map<String, RecordMarks>> marks(
    ChangeKind kind,
    Iterable<String> ids, {
    List<String>? slots,
  }) async {
    final asked = ids.where((id) => id.isNotEmpty).toSet().toList();
    final marks = <String, RecordMarks>{};
    for (var from = 0; from < asked.length; from += marksLimit) {
      final raw = await _supabase.rpc('change_marks_v1', params: {
        'p_kind': kind.code,
        'p_ids': asked.skip(from).take(marksLimit).toList(),
        if (slots != null) 'p_slots': slots,
      });
      if (raw is! Map) continue;
      for (final entry in raw.entries) {
        marks['${entry.key}'] = RecordMarks.fromMap(entry.value);
      }
    }
    return marks;
  }

  Future<RecordHistory> history(
    ChangeKind kind,
    String id, {
    DateTime? before,
  }) async =>
      RecordHistory.fromMap(await _supabase.rpc('change_history_v1', params: {
        'p_kind': kind.code,
        'p_id': id,
        if (before != null) 'p_before': before.toUtc().toIso8601String(),
      }));

  Future<ChangeUndo> undo(String undoId) async {
    final raw =
        await _supabase.rpc('undo_change_v1', params: {'p_undo_id': undoId});
    if (raw is Map && raw['undone'] == true) return ChangeUndo.done;
    return raw is Map && raw['why'] == 'already'
        ? ChangeUndo.already
        : ChangeUndo.changedLater;
  }
}
