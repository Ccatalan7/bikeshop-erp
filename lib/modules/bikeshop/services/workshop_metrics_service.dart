import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/workshop_operation_metrics.dart';

/// Las métricas de operación del taller (20261210081853): la sección
/// «Métricas del taller» y el detalle de «Etapa» de un trabajo. El tramo de
/// los trabajos abiertos lo hidrata [BikeshopService] con la tabla. Todo sale
/// de lecturas de la base para un empleado con sesión; la app no calcula
/// ninguna hora.
class WorkshopMetricsService {
  WorkshopMetricsService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Los agregados de la sección, contando lo que termina entre [from] y
  /// [to] (fechas del taller). Sin [from], desde que el taller registra cada
  /// cambio de estado.
  Future<WorkshopOperationMetrics> loadMetrics({
    DateTime? from,
    DateTime? to,
  }) async {
    final data = await _supabase.rpc(
      'workshop_operation_metrics_v1',
      params: {
        'p_from': from == null ? null : _dateParam(from),
        'p_to': to == null ? null : _dateParam(to),
      },
    );
    if (data is! Map) {
      throw const FormatException('Las métricas del taller no respondieron.');
    }
    return WorkshopOperationMetrics.fromJson(Map<String, dynamic>.from(data));
  }

  /// El detalle de «Etapa» de un trabajo: sus hitos y sus tramos.
  Future<JobStageDetail?> loadStageDetail(String jobId) async {
    final data = await _supabase.rpc(
      'workshop_job_stage_detail_v1',
      params: {'p_job_id': jobId},
    );
    if (data is! Map) return null;
    return JobStageDetail.fromJson(Map<String, dynamic>.from(data));
  }

  /// Lo que se le dice a la persona cuando una lectura falla.
  static String describeError(Object error) {
    final text = error.toString();
    if (error is PostgrestException && error.code == '42501') {
      return 'La sesión no es de un empleado activo del taller.';
    }
    if (text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('Failed host lookup') ||
        text.contains('TimeoutException')) {
      return 'Sin conexión con la base.';
    }
    return 'La base no respondió.';
  }

  static String _dateParam(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
