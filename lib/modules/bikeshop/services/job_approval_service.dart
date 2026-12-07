import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/utils/shop_time.dart';
import 'chat_review_service.dart' show chatReviewMoney, chatReviewWhen;

/// Por dónde llegó el sí del cliente (`mechanic_job_approvals.channel`,
/// 20261207080000 y 20261207090000). Los nombres son los de la base
/// (`mechanic_job_approval_channel_label`), para que el historial y la
/// pantalla digan lo mismo.
enum JobApprovalChannel {
  whatsappButton('whatsapp_button', 'WhatsApp', 'WhatsApp'),
  whatsappText('whatsapp_text', 'WhatsApp escrito', 'WhatsApp'),
  inPerson('in_person', 'En persona', 'En persona'),
  phone('phone', 'Por teléfono', 'Teléfono'),
  workshop('workshop', 'Autorización del taller', 'Taller'),
  customerLink('customer_link', 'Enlace del cliente', 'Enlace'),
  erp('erp', 'En el ERP', 'ERP');

  const JobApprovalChannel(this.code, this.label, this.shortLabel);

  final String code;
  final String label;

  /// Para la segunda línea de la tabla, donde no cabe el nombre entero.
  final String shortLabel;

  /// Lo que una persona registra desde el ERP («Registrar aprobación ▾»). El
  /// botón de WhatsApp, el sí escrito que lee Claude y el enlace del cliente
  /// llegan solos.
  static const registrable = <JobApprovalChannel>[
    inPerson,
    phone,
    workshop,
  ];

  static JobApprovalChannel? fromCode(Object? code) {
    for (final channel in values) {
      if (channel.code == code) return channel;
    }
    return null;
  }
}

/// Una aprobación vigente: el canal, lo aprobado y cuándo. No congela nada
/// (B1.3): las líneas se siguen editando y la diferencia queda a la vista.
class JobApproval {
  const JobApproval({
    required this.id,
    required this.jobId,
    required this.channelCode,
    required this.approvedAt,
    this.scope = 'quote',
    this.approvedTotal,
    this.note,
  });

  final String id;
  final String jobId;
  final String channelCode;
  final String scope;
  final double? approvedTotal;
  final DateTime approvedAt;
  final String? note;

  JobApprovalChannel? get channel => JobApprovalChannel.fromCode(channelCode);

  /// `WhatsApp`, `En persona`…; un canal que la app no conoce se muestra tal
  /// cual, nunca se esconde.
  String get channelLabel => channel?.label ?? channelCode;

  bool get isChange => scope == 'change';

  /// `Aprobado · WhatsApp` o `Cambio aprobado · En persona`.
  String get headline =>
      '${isChange ? 'Cambio aprobado' : 'Aprobado'} · $channelLabel';

  /// La misma línea con el canal corto, para la tabla.
  String get compactHeadline =>
      '${isChange ? 'Cambio aprobado' : 'Aprobado'} · '
      '${channel?.shortLabel ?? channelCode}';

  /// Lo aprobado contra el total de hoy; nulo si no se sabe el monto.
  double? differenceAgainst(double? currentTotal) {
    final approved = approvedTotal;
    if (approved == null || currentTotal == null) return null;
    return currentTotal - approved;
  }

  static JobApproval? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = (map['approval_id'] ?? map['id'])?.toString() ?? '';
    final jobId = map['job_id']?.toString() ?? '';
    final channel = map['channel']?.toString() ?? '';
    final approvedAt = DateTime.tryParse(map['approved_at']?.toString() ?? '');
    if (id.isEmpty || jobId.isEmpty || channel.isEmpty || approvedAt == null) {
      return null;
    }
    final note = map['note']?.toString().trim();
    return JobApproval(
      id: id,
      jobId: jobId,
      channelCode: channel,
      scope: map['scope']?.toString() ?? 'quote',
      approvedTotal: _amount(map['approved_total']),
      approvedAt: approvedAt.toUtc(),
      note: note == null || note.isEmpty ? null : note,
    );
  }
}

/// Un monto que llega como número o como texto (`numeric` por jsonb).
double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// Lo que dice la aprobación de un trabajo en una línea: `Aprobado ·
/// WhatsApp`, `Sin aprobación`. Un trabajo ya facturado sin aprobación
/// registrada no dice nada: su sí se dio antes de que existiera el hecho.
String? jobApprovalLine({
  required JobApproval? approval,
  required bool awaitsApproval,
}) {
  if (approval != null) return approval.headline;
  return awaitsApproval ? 'Sin aprobación' : null;
}

/// `jue 04-12, 12:36 · $43.000`, en la hora del taller cualquiera sea la
/// zona del equipo.
String jobApprovalDetail(JobApproval approval) => [
      chatReviewWhen(shopTime(approval.approvedAt)),
      if (approval.approvedTotal != null)
        chatReviewMoney(approval.approvedTotal!),
    ].join(' · ');

/// Lee y registra la aprobación del cliente por los comandos de la base
/// (`register_mechanic_job_approval_v1`, `undo_mechanic_job_approval_v1`).
class JobApprovalService {
  JobApprovalService({
    SupabaseClient? client,
    Future<String?> Function()? tenantId,
  })  : _client = client,
        _tenantId = tenantId;

  final SupabaseClient? _client;
  final Future<String?> Function()? _tenantId;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// La aprobación vigente más nueva de cada trabajo del taller, en una sola
  /// lectura: la tabla de aprobaciones es chica (un sí por trabajo, y un
  /// cambio de vez en cuando), así que no se pide trabajo por trabajo.
  Future<Map<String, JobApproval>> activeByJob() async {
    final tenantId = await _requireTenantId();
    final rows = await _supabase
        .from('mechanic_job_approvals')
        .select('id, job_id, scope, channel, approved_total, approved_at, note')
        .eq('tenant_id', tenantId)
        .isFilter('undone_at', null)
        .order('approved_at', ascending: false)
        .limit(5000);
    final byJob = <String, JobApproval>{};
    for (final raw in rows as List) {
      final approval = JobApproval.fromMap(raw);
      if (approval == null) continue;
      byJob.putIfAbsent(approval.jobId, () => approval);
    }
    return byJob;
  }

  /// La aprobación vigente más nueva de un trabajo.
  Future<JobApproval?> activeForJob(String jobId) async {
    final tenantId = await _requireTenantId();
    final rows = await _supabase
        .from('mechanic_job_approvals')
        .select('id, job_id, scope, channel, approved_total, approved_at, note')
        .eq('tenant_id', tenantId)
        .eq('job_id', jobId)
        .isFilter('undone_at', null)
        .order('approved_at', ascending: false)
        .limit(1);
    final list = rows as List;
    return list.isEmpty ? null : JobApproval.fromMap(list.first);
  }

  /// Registra el sí que llegó en persona, por teléfono o como autorización
  /// del taller. La misma [operationKey] no registra dos veces.
  Future<JobApproval> register({
    required String jobId,
    required JobApprovalChannel channel,
    required String operationKey,
    String? note,
  }) async {
    final data = await _supabase.rpc(
      'register_mechanic_job_approval_v1',
      params: {
        'p_job_id': jobId,
        'p_channel': channel.code,
        'p_note': note,
        'p_operation_key': operationKey,
      },
    );
    final approval = JobApproval.fromMap(data);
    if (approval == null) {
      throw StateError('La aprobación volvió sin datos. Vuelve a intentarlo.');
    }
    return approval;
  }

  /// Deshace una aprobación. Si era la única vigente, el presupuesto vuelve
  /// a esperar el sí.
  Future<void> undo({required String approvalId, String? reason}) async {
    await _supabase.rpc(
      'undo_mechanic_job_approval_v1',
      params: {'p_approval_id': approvalId, 'p_reason': reason},
    );
  }

  /// El error de la base dicho al equipo.
  static String describeError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'Tu cuenta no puede registrar aprobaciones.';
      }
      if (error.code == 'P0001' ||
          error.code == '23514' ||
          error.code == '22023' ||
          error.code == 'P0002') {
        final message = error.message.trim();
        if (message.isNotEmpty && !message.contains('_')) return message;
      }
    }
    if (error is StateError) return error.message;
    return 'No se pudo registrar. Vuelve a intentarlo.';
  }

  Future<String> _requireTenantId() async {
    final tenantId = await (_tenantId?.call() ?? TenantService().getTenantId());
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }
}
