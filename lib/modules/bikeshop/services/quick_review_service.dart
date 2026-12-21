import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/tenant_service.dart';
import '../models/quick_review_sheet.dart';
import 'bikeshop_service.dart';
import 'job_intake_service.dart';
import 'job_line_save.dart';

class QuickReviewTask {
  const QuickReviewTask({
    required this.jobId,
    required this.jobBikeId,
    required this.bikeName,
    required this.missing,
    required this.total,
    required this.arrivedAt,
    this.reviewerName,
  });

  final String jobId, jobBikeId, bikeName;
  final int missing, total;
  final DateTime arrivedAt;
  final String? reviewerName;

  factory QuickReviewTask.fromJson(Map<String, dynamic> row) {
    final progress = row['progress'] as Map;
    return QuickReviewTask(
      jobId: row['job_id'],
      jobBikeId: row['job_bike_id'],
      bikeName: _bikeName(row),
      reviewerName: row['reviewer_name'],
      missing: progress['missing'],
      total: progress['total'],
      arrivedAt: DateTime.parse(row['arrived_at']),
    );
  }
}

String _bikeName(Map row) {
  final name = (row['bike_name'] as String?)?.trim() ?? '';
  return name.isEmpty ? 'Bicicleta' : name;
}

/// Hoy y Recibir consultan la misma cola. Ninguna pantalla interpreta el pedido.
class QuickReviewService {
  QuickReviewService._();
  static final shared = QuickReviewService._();
  static final changes = ValueNotifier<int>(0);

  Future<List<QuickReviewTask>> today() async {
    final intake = JobIntakeService.shared;
    await intake.load();
    if (!intake.quickReviewEnabled) return const [];
    final owner = _owner();
    final rows = await Supabase.instance.client
        .rpc<List<dynamic>>('quick_review_today_v1');
    if (owner != _owner()) throw const AuthorityScopeChangedException();
    return [for (final row in rows) QuickReviewTask.fromJson(row)];
  }

  Future<List<QuickReviewTask>> pendingForJob(String jobId) async {
    final tasks = (await today())
        .where((task) => task.jobId == jobId && task.missing > 0)
        .toList();
    if (tasks.isNotEmpty) changes.value++;
    return tasks;
  }
}

ErpAuthorityScopeKey _owner() =>
    ErpAuthorityScopeKey.from(
      tenantId: TenantService().currentTenantId,
      userId: Supabase.instance.client.auth.currentUser?.id,
    ) ??
    (throw const AuthorityScopeChangedException());

class ReviewProposalItem {
  ReviewProposalItem(Map<String, dynamic> item)
      : slot = item['slot'],
        name = (item['service_name'] ??
            item['required_part']?['name'] ??
            switch (item['key']) {
              'brake:brakes' => 'Freno',
              'wheel:truing' => 'Rueda',
              'bearing:hubs' => 'Maza',
              'cables:shifting' => 'Cambios',
              'dirt:cleaning' => 'Transmisión',
              _ => item['reason'] ?? 'Servicio',
            }) as String,
        detail = [
          if (item['side'] == 'front') 'Adelante',
          if (item['side'] == 'rear') 'Atrás',
          if (item['reason'] != null) item['reason'],
          if (item['labor_required'] == true) 'Repuesto + mano de obra',
        ].join(' · '),
        price = item['unit_price'] as num?;
  final String slot, name, detail;
  final num? price;
}

/// La vista previa es una lectura de la hoja y su propuesta en el mismo
/// instante. Los precios y el corte por envío son siempre del servidor.
class QuickReviewData {
  QuickReviewData(this.row)
      : sheet = QuickReviewSheet(
            row['diagnosis_sheet_data'] ?? const <String, dynamic>{}),
        keys = [
          for (final part in row['progress']?['parts'] ?? const [])
            if (quickReviewParts.containsKey(part['key']))
              part['key'] as String,
        ],
        items = [
          for (final item in row['items'] ?? const [])
            if (item['source'] == 'sheet' && item['slot'] != null)
              ReviewProposalItem(item),
        ];
  final Map<String, dynamic> row;
  final QuickReviewSheet sheet;
  final List<String> keys;
  final List<ReviewProposalItem> items;
  String get jobId => row['job_id'];
  String get jobBikeId => row['job_bike_id'];
  String get bikeName => _bikeName(row);
  String get request => (row['request'] as String?)?.trim() ?? '';
  String get status => row['status'];
  bool get available =>
      keys.isNotEmpty &&
      !const {'off', 'not_found', 'no_review'}.contains(status);
  bool get linked => row['linked'] == true;
  bool get writable => status == 'draft' || status == 'preview';
  bool removed(String slot) => row['removed']?.contains(slot) == true;
  bool managed(String slot) => row['lines']?[slot] != null;
}

abstract interface class QuickReviewStore {
  Future<QuickReviewData> read(String jobBikeId);
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt);
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove, String? restore});
}

class WorkshopQuickReviewStore implements QuickReviewStore {
  WorkshopQuickReviewStore(this.workshop);
  final BikeshopService workshop;
  ErpAuthorityScopeKey? _scope;
  void _checkOwner() {
    final current = _owner();
    _scope ??= current;
    if (_scope != current) throw const AuthorityScopeChangedException();
  }

  Future<QuickReviewData> _proposal(String id,
      {required bool preview, String? remove, String? restore}) async {
    _checkOwner();
    final result = await Supabase.instance.client.rpc<Map<String, dynamic>>(
      'quick_review_to_quote_v1',
      params: {
        'p_job_bike_id': id,
        'p_preview': preview,
        if (remove != null) 'p_remove': [remove],
        if (restore != null) 'p_restore': [restore],
      },
    );
    _checkOwner();
    return QuickReviewData(result);
  }

  @override
  Future<QuickReviewData> read(String jobBikeId) async {
    await JobIntakeService.shared.load();
    if (!JobIntakeService.shared.quickReviewEnabled) {
      return QuickReviewData({'status': 'off'});
    }
    return _proposal(jobBikeId, preview: true);
  }

  // El mismo comando del formulario, sin enviar las líneas ni la cabecera.
  // Una respuesta perdida se resuelve con la llave original de la bandeja.
  String? _pending;
  @override
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt) async {
    _checkOwner();
    JobLineSaveResult? receipt;
    if (_pending == key) {
      receipt = await workshop.settleJobLineSave(key);
      _checkOwner();
    }
    _pending = key;
    receipt ??= await workshop.saveJobLines(
      operationKey: key,
      label: seen.bikeName,
      params: jobLineSaveParams(
        jobId: seen.jobId,
        seenLines: null,
        lines: null,
        bikeFacts: const {},
        jobBikes: [
          JobBikeToSave.diagnosis(
            jobBikeId: seen.jobBikeId,
            bikeId: seen.row['bike_id'],
            seen: seen.row,
            sheet: sheet.json,
            editedAt: editedAt,
          )
        ],
      ),
    );
    _checkOwner();
    final row = receipt.jobBikes!.firstWhere((b) => b.id == seen.jobBikeId).row;
    _pending = null;
    return row;
  }

  @override
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove, String? restore}) async {
    final result = await _proposal(seen.jobBikeId,
        preview: false, remove: remove, restore: restore);
    if (result.status == 'draft') {
      await workshop.refreshAfterJobLineWrite(seen.jobId);
    }
    _checkOwner();
    return result;
  }
}
