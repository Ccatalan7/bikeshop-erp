import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/coalesced_read.dart';
import '../models/job_quote_version.dart';

/// Las versiones del presupuesto de cada trabajo, leídas de la base
/// (`mechanic_job_quote_versions_v1`, 20261215040000). Una para toda la app:
/// la ficha y el chat muestran la misma historia, y un envío que sale en una
/// pantalla se ve en la otra al releer ese trabajo.
///
/// Una base sin la función responde como si ningún presupuesto se hubiera
/// enviado: no se muestra nada.
class JobQuoteVersionsService extends ChangeNotifier {
  JobQuoteVersionsService._();

  static final JobQuoteVersionsService shared = JobQuoteVersionsService._();

  final Map<String, JobQuoteHistory> _histories = {};

  JobQuoteHistory? historyFor(String? jobId) =>
      jobId == null ? null : _histories[jobId];

  late final KeyedCoalescedReads<String> _noticeReads =
      KeyedCoalescedReads<String>((jobId) => loadJobs([jobId]));

  /// Un trabajo que espera el sí cambió en otra parte: su presupuesto pudo
  /// salir o cambiar de monto ahí. Sin una pantalla que lo muestre, no se lee.
  void rereadOnNotice(String jobId) {
    if (!hasListeners) return;
    unawaited(_noticeReads.request(jobId));
  }

  Future<void> loadJobs(Iterable<String?> jobIds) async {
    final ids = {
      for (final id in jobIds)
        if (id != null && id.trim().isNotEmpty) id.trim(),
    }.toList();
    if (ids.isEmpty) return;
    try {
      final response = await Supabase.instance.client.rpc(
        'mechanic_job_quote_versions_v1',
        params: {'p_job_ids': ids},
      );
      final rows = response is List ? response : const [];
      var changed = false;
      final seen = <String>{};
      for (final row in rows) {
        final history = JobQuoteHistory.fromMap(row);
        if (history == null) continue;
        seen.add(history.jobId);
        _histories[history.jobId] = history;
        changed = true;
      }
      for (final id in ids) {
        if (!seen.contains(id) && _histories.remove(id) != null) {
          changed = true;
        }
      }
      if (changed) notifyListeners();
    } on PostgrestException catch (error) {
      // Una base sin la función todavía: nada que mostrar.
      if (error.code == 'PGRST202') return;
      debugPrint('quote versions read failed: ${error.message}');
    } catch (error) {
      debugPrint('quote versions read failed: $error');
    }
  }

  void clear() {
    if (_histories.isEmpty) return;
    _histories.clear();
    notifyListeners();
  }
}
