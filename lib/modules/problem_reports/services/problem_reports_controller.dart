import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_table_changes.dart';
import '../models/problem_report.dart';

/// Los reportes que ve quien tiene la sesión abierta, al día: los lee con su
/// RLS (los suyos; todos si administra el taller) y los vuelve a leer cuando
/// la base avisa que uno cambió (`table-changes`, 20261205003000).
class ProblemReportsController extends ChangeNotifier {
  ProblemReportsController({
    required SupabaseClient client,
    required this.tenantId,
    required this.userId,
    this.canRequeue = false,
  }) : _client = client;

  final SupabaseClient _client;
  final String tenantId;
  final String userId;

  /// Quien administra el taller puede mandar de vuelta a Claude un reporte
  /// cerrado (`problem_report_requeue_v1`, 20261205013000).
  final bool canRequeue;

  static const int _maxReports = 100;

  List<ProblemReport> _reports = const <ProblemReport>[];
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;
  final Set<String> _feedbackInFlight = <String>{};
  TenantTableChangeSubscription? _subscription;
  bool _disposed = false;

  List<ProblemReport> get reports => _reports;
  bool get loading => _loading;
  bool get loadedOnce => _loadedOnce;
  String? get error => _error;
  bool feedbackInFlight(String reportId) =>
      _feedbackInFlight.contains(reportId);

  ProblemReport? byId(String? id) {
    if (id == null) return null;
    for (final report in _reports) {
      if (report.id == id) return report;
    }
    return null;
  }

  Future<void> start() async {
    await load();
    if (_disposed) return;
    final subscription = await TenantTableChanges.instance.listen(
      client: _client,
      tenantId: tenantId,
      table: 'problem_reports',
      onChange: _handleChange,
      onReload: () => unawaited(load()),
    );
    if (_disposed) {
      await subscription.unsubscribe();
      return;
    }
    _subscription = subscription;
  }

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _notify();
    try {
      final rows = await _client
          .from('problem_reports')
          .select()
          .eq('tenant_id', tenantId)
          .order('created_at', ascending: false)
          .limit(_maxReports);
      _reports = List<ProblemReport>.unmodifiable(
        rows
            .map(
                (row) => ProblemReport.fromJson(Map<String, dynamic>.from(row)))
            .whereType<ProblemReport>(),
      );
      _error = null;
    } catch (error) {
      debugPrint('⚠️ [ProblemReports] no se pudieron leer: $error');
      _error =
          'No pude leer los reportes. Revisa la conexión e intenta de nuevo.';
    } finally {
      _loading = false;
      _loadedOnce = true;
      _notify();
    }
  }

  void _handleChange(PostgresChangePayload payload) {
    final row = payload.newRecord;
    final id = row['id'] ?? payload.oldRecord['id'];
    if (payload.eventType == PostgresChangeEvent.delete || row.isEmpty) {
      if (id is String) {
        _reports = List<ProblemReport>.unmodifiable(
          _reports.where((report) => report.id != id),
        );
        _notify();
      }
      return;
    }
    if (row['tenant_id'] != null && row['tenant_id'] != tenantId) return;
    final report = ProblemReport.fromJson(Map<String, dynamic>.from(row));
    if (report == null) {
      unawaited(load());
      return;
    }
    final next = <ProblemReport>[
      report,
      ..._reports.where((existing) => existing.id != report.id),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _reports = List<ProblemReport>.unmodifiable(next);
    _notify();
  }

  /// «Sí, quedó bien» (`ok`) o «Todavía falla» (`still_failing`, con lo que
  /// todavía falla). Devuelve null si se guardó, o el motivo en palabras.
  Future<String?> sendFeedback(
    ProblemReport report,
    String verdict, {
    String? note,
  }) async {
    if (report.reportedBy != userId || !report.waitsForFeedback) {
      return 'Este reporte ya no espera tu respuesta.';
    }
    if (!_feedbackInFlight.add(report.id)) return null;
    _notify();
    try {
      await _client.rpc('problem_report_feedback_v1', params: <String, Object?>{
        'p_report_id': report.id,
        'p_verdict': verdict,
        'p_note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      });
      await load();
      return null;
    } catch (error) {
      debugPrint('⚠️ [ProblemReports] no se guardó la respuesta: $error');
      return 'No se pudo guardar. Intenta de nuevo.';
    } finally {
      _feedbackInFlight.remove(report.id);
      _notify();
    }
  }

  /// «Enviar a Claude»: vuelve a esperar a Claude con tres intentos nuevos.
  Future<String?> requeue(ProblemReport report) async {
    if (!canRequeue || report.status.isOpen) {
      return 'Este reporte ya está con Claude.';
    }
    if (!_feedbackInFlight.add(report.id)) return null;
    _notify();
    try {
      await _client.rpc('problem_report_requeue_v1', params: <String, Object?>{
        'p_report_id': report.id,
        'p_note': null,
      });
      await load();
      return null;
    } catch (error) {
      debugPrint('⚠️ [ProblemReports] no se pudo mandar a Claude: $error');
      return 'No se pudo mandar a Claude. Intenta de nuevo.';
    } finally {
      _feedbackInFlight.remove(report.id);
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.unsubscribe());
    super.dispose();
  }
}
