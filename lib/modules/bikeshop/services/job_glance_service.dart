import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../messaging/utils/conversation_preview.dart';
import '../models/job_glance.dart';
import '../models/job_quote_works.dart';
import 'bike_pending_work.dart';
import 'job_line_stock.dart';

/// Lo último que escribió el cliente en su chat.
@immutable
class JobLastWord {
  const JobLastWord({required this.text, required this.at});

  final String text;
  final DateTime at;
}

/// A qué grupo va cada línea de un presupuesto, y lo que quedó sin hacer.
typedef JobQuoteRead = ({JobQuoteWorks works, List<BikePendingWork> pending});

/// Lo que hay que saber de un trabajo para resolverlo desde una lista: su bici,
/// su encargo y sus líneas.
///
/// Se pide al abrirlo, no con la lista. La primera vez trae también los demás
/// del recorrido, en la misma consulta (10 trabajos en 3 ms, medido el
/// 2026-12-29): pasar al siguiente no espera. Lo que ya se leyó se muestra al
/// tiro y se pone al día atrás.
class JobGlanceService extends ChangeNotifier {
  JobGlanceService({JobGlanceGateway? gateway})
      : _gateway = gateway ?? const JobGlanceGateway();

  static JobGlanceService shared = JobGlanceService();

  final JobGlanceGateway _gateway;

  final Map<String, JobGlance> _jobs = {};
  final Map<String, Map<String, JobLineStock>> _stock = {};
  final Map<String, JobLastWord> _lastWords = {};
  final Map<String, JobQuoteRead> _quotes = {};
  final Set<String> _failed = {};

  /// Otra cuenta: lo que venía en camino ya no es suyo.
  int _generation = 0;

  JobGlance? of(String? jobId) => _jobs[jobId];

  /// No se pudo leer, y no hay nada anterior que mostrar.
  bool hasFailed(String jobId) =>
      _failed.contains(jobId) && !_jobs.containsKey(jobId);

  /// Cuánto hay de los repuestos de un trabajo, por línea.
  Map<String, JobLineStock> stockOf(String jobId) => _stock[jobId] ?? const {};

  JobLastWord? lastWordOf(String? conversationId) => _lastWords[conversationId];

  /// Cómo se leyó el presupuesto la última vez: al volver a abrir el trabajo, sus
  /// líneas salen en sus grupos sin esperar.
  JobQuoteRead? quoteOf(String jobId) => _quotes[jobId];

  void keepQuote(String jobId, JobQuoteRead quote) => _quotes[jobId] = quote;

  /// Lee [jobId], y con él los de [also] que todavía no se han leído.
  Future<void> load(String jobId, {Iterable<String> also = const []}) => _read([
        jobId,
        for (final id in also)
          if (id != jobId && !_jobs.containsKey(id)) id,
      ]);

  Future<void> _read(List<String> ids) async {
    final generation = _generation;
    try {
      final read = await _gateway.read(ids);
      if (generation != _generation) return;
      for (final job in read) {
        _jobs[job.jobId] = job;
      }
      // Uno que no vino no es de este taller, o se eliminó.
      for (final id in ids) {
        read.any((job) => job.jobId == id)
            ? _failed.remove(id)
            : _failed.add(id);
      }
    } catch (error) {
      if (generation != _generation) return;
      debugPrint('[JobGlance] read failed: $error');
      _failed.addAll(ids);
    }
    notifyListeners();
  }

  /// Sin esto la ficha sirve igual: no avisa del stock.
  Future<void> loadStock(String jobId) async {
    final generation = _generation;
    try {
      final stock = await _gateway.stock(jobId);
      if (generation != _generation) return;
      _stock[jobId] = stock;
      notifyListeners();
    } catch (error) {
      debugPrint('[JobGlance] stock failed: $error');
    }
  }

  /// Sin esto la ficha sirve igual: ofrece el chat sin su último mensaje.
  Future<void> loadLastWord(String conversationId) async {
    final generation = _generation;
    try {
      final word = await _gateway.lastWord(conversationId);
      if (generation != _generation) return;
      if (word == null) {
        _lastWords.remove(conversationId);
      } else {
        _lastWords[conversationId] = word;
      }
      notifyListeners();
    } catch (error) {
      debugPrint('[JobGlance] last word failed: $error');
    }
  }

  void clear() {
    _generation++;
    _jobs.clear();
    _stock.clear();
    _lastWords.clear();
    _quotes.clear();
    _failed.clear();
  }
}

/// Las tres lecturas de la ficha. Aparte para que una prueba conteste por la
/// base.
class JobGlanceGateway {
  const JobGlanceGateway();

  SupabaseClient get _client => Supabase.instance.client;

  String get _tenantId =>
      TenantService().currentTenantId ?? (throw StateError('Sin taller'));

  /// La hoja de diagnóstico no viene: pesa más que todo lo demás junto.
  static const _columns = 'id, job_number, arrival_date, status_updated_at, '
      'client_request, notes, discount_amount, '
      // Con lo demás: su nombre no llega después ni corre lo que hay al lado.
      'job_status:job_statuses!mechanic_jobs_status_id_fkey('
      'id, name, color), '
      'customer:customers!mechanic_jobs_customer_id_fkey(id, name, phone), '
      'bikes:mechanic_job_bikes!mechanic_job_bikes_job_id_fkey('
      'id, order_index, work_requested, technician_notes, image_urls, '
      'diagnosis_sheet_updated_at, bike:bikes(*)), '
      'items:mechanic_job_items!mechanic_job_items_job_id_fkey('
      'id, job_id, job_bike_id, item_type, product_id, service_product_id, '
      'product_name, product_sku, quantity, unit_price, total_price, notes, '
      'service_configuration_data, location_key, system_key, '
      'component_slot_key, intervention_type, creates_lifecycle, created_at, '
      // La versión de cada línea: con ella se cambia sin pisar a otra persona.
      'updated_at)';

  Future<List<JobGlance>> read(List<String> jobIds) async {
    final rows = await _client
        .from('mechanic_jobs')
        .select(_columns)
        .eq('tenant_id', _tenantId)
        .inFilter('id', jobIds);
    return [
      for (final row in rows)
        if (JobGlance.fromMap(row) case final job?) job,
    ];
  }

  Future<Map<String, JobLineStock>> stock(String jobId) =>
      JobLineStockService(client: _client).forJob(jobId);

  Future<JobLastWord?> lastWord(String conversationId) async {
    final row = await _client
        .from('messages')
        .select('type, content, metadata, created_at')
        .eq('tenant_id', _tenantId)
        .eq('conversation_id', conversationId)
        .eq('message_direction', 'inbound')
        .order('message_sequence', ascending: false)
        .limit(1)
        .maybeSingle();
    if (row == null) return null;
    final at = DateTime.tryParse(row['created_at']?.toString() ?? '');
    final metadata = row['metadata'];
    final text = messagePreviewText(
      type: row['type']?.toString(),
      content: row['content']?.toString(),
      metadata: metadata is Map ? Map.from(metadata) : const {},
    );
    return at == null || text.isEmpty ? null : JobLastWord(text: text, at: at);
  }
}
