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
  /// botón de WhatsApp y el enlace del cliente llegan solos; el sí escrito
  /// suele anotarlo Claude, y si no lo vio, lo registra quien lo leyó (lienzo
  /// «Fases del trabajo», 2026-12-15).
  static const registrable = <JobApprovalChannel>[
    inPerson,
    phone,
    whatsappText,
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

/// Las dos salidas de la barra «Aprobado · Actual» que le escriben al
/// cliente (B3.3, `request_mechanic_job_change_v1`): pedirle el sí al cambio
/// o contarle uno que autorizó el taller.
enum JobChangeKind {
  request('approval', 'Pedir aprobación', 'Qué se encontró'),
  notify('notice', 'Notificar', 'Qué se hizo');

  const JobChangeKind(this.code, this.label, this.fieldLabel);

  final String code;
  final String label;
  final String fieldLabel;
}

/// El camino que usó el taller la última vez con el cliente: ese botón va
/// lleno en la barra (`last_choice` de `mechanic_job_change_context_v1`).
enum JobChangeChoice {
  request,
  notify,
  register;

  static JobChangeChoice? fromCode(Object? code) => switch (code) {
        'request' => request,
        'notify' => notify,
        'register' => register,
        _ => null,
      };
}

/// El texto que la base devuelve para cada motivo por el que un cambio no
/// sale (`job_change_request_refusal_internal`). La barra lo muestra antes
/// de mandar, con lo que lee del contexto.
String jobChangeBlockedLabel(String reason) => switch (reason) {
      'job_closed' => 'Trabajo entregado o cancelado.',
      'no_customer' => 'Trabajo sin cliente activo.',
      'no_mobile' => 'Cliente sin celular para WhatsApp.',
      'no_channel' => 'WhatsApp del taller sin conectar.',
      'template_not_approved' => 'Mensaje en revisión en Meta.',
      _ => 'No se puede mandar por WhatsApp.',
    };

/// Lo que la barra necesita para pedir o contar un cambio
/// (`mechanic_job_change_context_v1`): el saludo y la bici como los escribe
/// la plantilla, así la vista previa es el mensaje que sale.
class JobChangeContext {
  const JobChangeContext({
    required this.greeting,
    required this.item,
    required this.total,
    this.approvedTotal,
    this.blockedReason,
    this.approvalTemplateReady = false,
    this.noticeTemplateReady = false,
    this.lastChoice,
    this.pendingRequestAt,
  });

  final String? greeting;
  final String? item;
  final double? approvedTotal;
  final double total;
  final String? blockedReason;
  final bool approvalTemplateReady;
  final bool noticeTemplateReady;
  final JobChangeChoice? lastChoice;
  final DateTime? pendingRequestAt;

  double get amount => total - (approvedTotal ?? total);

  static JobChangeContext? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final total = (raw['total'] as num?)?.toDouble();
    if (total == null) return null;
    final templates = raw['templates'];
    final pending = raw['pending_request_at']?.toString();
    return JobChangeContext(
      greeting: raw['greeting']?.toString(),
      item: raw['item']?.toString(),
      total: total,
      approvedTotal: (raw['approved_total'] as num?)?.toDouble(),
      blockedReason: raw['blocked']?.toString(),
      approvalTemplateReady: templates is Map && templates['approval'] == true,
      noticeTemplateReady: templates is Map && templates['notice'] == true,
      lastChoice: JobChangeChoice.fromCode(raw['last_choice']),
      pendingRequestAt:
          pending == null ? null : DateTime.tryParse(pending)?.toLocal(),
    );
  }

  /// Por qué ese botón no puede mandar, o nulo si puede.
  String? blockedFor(JobChangeKind kind) {
    final reason = blockedReason;
    if (reason != null) return jobChangeBlockedLabel(reason);
    if (greeting == null || item == null) {
      return jobChangeBlockedLabel('no_customer');
    }
    final ready = switch (kind) {
      JobChangeKind.request => approvalTemplateReady,
      JobChangeKind.notify => noticeTemplateReady,
    };
    return ready ? null : jobChangeBlockedLabel('template_not_approved');
  }

  /// El mensaje tal como lo arma el despacho
  /// (`workshop_notice_dispatch_whatsapp_internal`, plantillas
  /// `taller_cambio_aprobacion_v1` y `taller_cambio_aviso_v1`).
  String preview(JobChangeKind kind, String description) {
    final text = normalizeJobChangeDescription(description);
    final shown = text.isEmpty ? '…' : text;
    return switch (kind) {
      JobChangeKind.request =>
        'Hola $greeting, durante el servicio de tu $item encontramos $shown. '
            'Este cambio tiene un valor de ${chatReviewMoney(amount)} y '
            'necesitamos tu confirmación antes de hacerlo.',
      JobChangeKind.notify =>
        'Hola $greeting, hicimos un cambio en el servicio de tu $item y te '
            'lo contamos: $shown. Con esto, el total queda en '
            '${chatReviewMoney(total)}. Si tienes alguna duda, lo conversamos '
            'por aquí.',
    };
  }
}

/// Como la base: sin espacios de más.
String normalizeJobChangeDescription(String raw) =>
    raw.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Lo que respondió la base al pedir o contar un cambio.
class JobChangeResult {
  const JobChangeResult({
    required this.ok,
    this.duplicate = false,
    this.reason,
    this.message,
    this.amount,
    this.total,
  });

  final bool ok;
  final bool duplicate;
  final String? reason;
  final String? message;
  final double? amount;
  final double? total;

  static JobChangeResult fromMap(Object? raw) {
    if (raw is! Map) {
      return const JobChangeResult(
        ok: false,
        message: 'No salió el aviso del cambio.',
      );
    }
    return JobChangeResult(
      ok: raw['ok'] == true,
      duplicate: raw['duplicate'] == true,
      reason: raw['reason']?.toString(),
      message: raw['message']?.toString(),
      amount: (raw['amount'] as num?)?.toDouble(),
      total: (raw['total'] as num?)?.toDouble(),
    );
  }
}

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

  /// El saludo, la bici, los montos y el último camino con el cliente, para
  /// la barra (`mechanic_job_change_context_v1`). Nulo si el trabajo no está.
  Future<JobChangeContext?> changeContext(String jobId) async {
    final data = await _supabase.rpc(
      'mechanic_job_change_context_v1',
      params: {'p_job_id': jobId},
    );
    return JobChangeContext.fromMap(data);
  }

  /// Le pide el sí al cambio o se lo cuenta por WhatsApp
  /// (`request_mechanic_job_change_v1`). La misma [operationKey] es un solo
  /// mensaje. Lo que no sale vuelve con su motivo, no como error.
  Future<JobChangeResult> requestChange({
    required String jobId,
    required JobChangeKind kind,
    required String description,
    required String operationKey,
  }) async {
    final data = await _supabase.rpc(
      'request_mechanic_job_change_v1',
      params: {
        'p_job_id': jobId,
        'p_kind': kind.code,
        'p_description': normalizeJobChangeDescription(description),
        'p_operation_key': operationKey,
      },
    );
    return JobChangeResult.fromMap(data);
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
