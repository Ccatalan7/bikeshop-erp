import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/whatsapp_service.dart';

/// Los cuatro momentos en que el taller le avisa al cliente
/// (20261105130000). Desde el 2026-11-08 la preferida de cada uno es la
/// versión con trato humano; las anteriores siguen de respaldo mientras Meta
/// la revisa.
enum WorkshopNoticeKind {
  received(
    code: 'received',
    title: 'Bici recibida',
    when: 'Al crear el trabajo',
    templateName: WhatsAppService.workshopReceivedV3TemplateName,
    fallbackTemplateNames: [
      WhatsAppService.workshopReceivedTemplateName,
      WhatsAppService.workshopReceivedV1TemplateName,
    ],
    receptionTemplateName: WhatsAppService.workshopReceptionPdfV2TemplateName,
    // Los que dicen para cuándo llega un repuesto también se crean desde aquí;
    // salen sólo donde `job_parts_tell` los enciende. Los de la recepción que
    // se acepta, donde `workshop_reception_mode`.
    ownTemplateNames: [
      WhatsAppService.workshopReceivedV3TemplateName,
      WhatsAppService.workshopReceptionPdfV2TemplateName,
      WhatsAppService.workshopReceptionSignedTemplateName,
      WhatsAppService.workshopPartOrderedTemplateName,
      WhatsAppService.workshopPartLateTemplateName,
    ],
  ),
  quoteReady(
    code: 'quote_ready',
    title: 'Presupuesto listo',
    when: 'Al pasar a «Esperando aprobación»',
    templateName: WhatsAppService.workshopQuotePdfV2TemplateName,
    fallbackTemplateNames: [
      WhatsAppService.workshopQuotePdfTemplateName,
      WhatsAppService.workshopQuoteReadyTemplateName,
      WhatsAppService.workshopQuoteReadyV1TemplateName,
      'seguimiento_presupuesto_bicicleta',
    ],
    // El presupuesto en dos toques (2026-12-02) también se crea desde aquí,
    // en su última versión (la v4 dice dónde está el PDF); sale sólo donde
    // `workshop_quote_review_step` lo enciende, así que la preferida sigue
    // siendo la v2.
    ownTemplateNames: [
      WhatsAppService.workshopQuotePdfV2TemplateName,
      WhatsAppService.workshopQuotePdfV4TemplateName,
      WhatsAppService.workshopQuoteReadyTemplateName,
    ],
  ),
  ready(
    code: 'ready',
    title: 'Lista para retirar',
    when: 'Al terminar el trabajo, si no la retiran en 10 minutos',
    templateName: WhatsAppService.workshopReadyV4TemplateName,
    fallbackTemplateNames: [
      WhatsAppService.workshopReadyTemplateName,
      WhatsAppService.workshopReadyV2TemplateName,
      WhatsAppService.workshopReadyV1TemplateName,
      'bicicleta_lista_retiro',
    ],
    receptionTemplateName: WhatsAppService.workshopReadyV5TemplateName,
    ownTemplateNames: [
      WhatsAppService.workshopReadyV4TemplateName,
      WhatsAppService.workshopReadyV5TemplateName,
      WhatsAppService.workshopStorageNoticeTemplateName,
    ],
  ),
  delivered(
    code: 'delivered',
    title: 'Entregada',
    when: 'Al entregarla, con el comprobante y la garantía',
    templateName: WhatsAppService.workshopDeliveredPdfV2TemplateName,
    fallbackTemplateNames: [
      WhatsAppService.workshopDeliveredPdfTemplateName,
      WhatsAppService.workshopDeliveredTemplateName,
      WhatsAppService.workshopDeliveredV1TemplateName,
    ],
    // El que pregunta por la próxima mantención, y ese aviso, también se crean
    // desde aquí; salen sólo donde `maintenance_reminder` los enciende.
    ownTemplateNames: [
      WhatsAppService.workshopDeliveredPdfV2TemplateName,
      WhatsAppService.workshopDeliveredPdfV3TemplateName,
      WhatsAppService.workshopMaintenanceTemplateName,
      WhatsAppService.workshopDeliveredTemplateName,
    ],
  );

  const WorkshopNoticeKind({
    required this.code,
    required this.title,
    required this.when,
    required this.templateName,
    this.fallbackTemplateNames = const [],
    this.receptionTemplateName,
    this.ownTemplateNames,
  });

  final String code;
  final String title;
  final String when;

  /// La plantilla con título, pie y botón (20261107120000).
  final String templateName;

  /// Las ya aprobadas con que sale mientras Meta revisa [templateName], en
  /// el orden en que la base las prefiere.
  final List<String> fallbackTemplateNames;

  /// Con la recepción encendida, la que va primero; [templateName] la cubre.
  final String? receptionTemplateName;

  final List<String>? ownTemplateNames;

  /// Las que crea «Crear plantillas en Meta»: la mejor y, cuando esa lleva
  /// PDF, también la de botón con que sale un trabajo que no puede llevarlo.
  List<String> get createdTemplateNames => ownTemplateNames ?? [templateName];

  static WorkshopNoticeKind? fromCode(String? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

enum WorkshopNoticeChannel {
  email('email', 'Correo'),
  whatsapp('whatsapp', 'WhatsApp');

  const WorkshopNoticeChannel(this.code, this.label);

  final String code;
  final String label;

  static WorkshopNoticeChannel? fromCode(String? code) {
    for (final channel in values) {
      if (channel.code == code) return channel;
    }
    return null;
  }
}

/// Lo que pasó con los avisos de un momento por un canal en 30 días.
class WorkshopNoticeTally {
  const WorkshopNoticeTally({
    this.sent = 0,
    this.waiting = 0,
    this.failed = 0,
    this.skipped = const {},
  });

  final int sent;
  final int waiting;
  final int failed;

  /// Omitidos, por motivo.
  final Map<String, int> skipped;

  int get skippedTotal => skipped.values.fold(0, (sum, count) => sum + count);

  WorkshopNoticeTally add(String state, String? reason, int count) {
    switch (state) {
      case 'sent':
        return WorkshopNoticeTally(
            sent: sent + count,
            waiting: waiting,
            failed: failed,
            skipped: skipped);
      case 'pending':
      case 'sending':
        return WorkshopNoticeTally(
            sent: sent,
            waiting: waiting + count,
            failed: failed,
            skipped: skipped);
      case 'failed':
        return WorkshopNoticeTally(
            sent: sent,
            waiting: waiting,
            failed: failed + count,
            skipped: skipped);
      default:
        final key = reason ?? 'skipped';
        return WorkshopNoticeTally(
          sent: sent,
          waiting: waiting,
          failed: failed,
          skipped: {...skipped, key: (skipped[key] ?? 0) + count},
        );
    }
  }
}

/// La plantilla con que sale hoy un aviso por WhatsApp.
enum WorkshopNoticeTemplateState {
  /// La del taller, aprobada.
  approved,

  /// La del taller está en revisión y sale con la aprobada de antes.
  fallback,

  /// En revisión de Meta y sin una anterior: espera.
  pending,

  /// Meta la rechazó.
  rejected,

  /// Meta la rechazó y sale con la aprobada de antes.
  rejectedFallback,

  /// Todavía no existe en Meta.
  missing,

  /// Todavía no existe en Meta y sale con la aprobada de antes.
  missingFallback,

  /// Meta la dejó como publicidad (MARKETING) y un aviso no sale con ella
  /// (20261107140000): sin una anterior, el aviso espera.
  marketing,

  /// Meta la dejó como publicidad y sale con la aprobada de antes.
  marketingFallback,

  /// No se pudo preguntar a Meta.
  unknown,
}

/// Lo que el cliente acepta al dejar su bici y lo que el taller le garantiza.
/// Cada documento guarda los que tenía al aceptarse (20261224020000).
@immutable
class WorkshopTerms {
  const WorkshopTerms({
    this.freeDays = 15,
    this.dailyAmount = 1000,
    this.capAmount = 30000,
    this.serviceDays = 45,
    this.partsMonths = 6,
  });

  /// De `reception` y `warranty` en `workshop_customer_notice_overview_v1`.
  factory WorkshopTerms.fromMap(Map reception, Map warranty) {
    int read(Object? value, int otherwise) =>
        (value as num?)?.toInt() ?? otherwise;
    return WorkshopTerms(
      freeDays: read(reception['free_days'], 15),
      dailyAmount: read(reception['daily_amount'], 1000),
      capAmount: read(reception['cap_amount'], 30000),
      serviceDays: read(warranty['service_days'], 45),
      partsMonths: read(warranty['parts_months'], 6),
    );
  }

  /// Días sin costo desde el aviso de que está lista.
  final int freeDays;

  /// Bodegaje por día, después. En cero no hay bodegaje.
  final int dailyAmount;

  /// Lo más que puede sumar el bodegaje. En cero no tiene tope.
  final int capAmount;

  /// Garantía del trabajo, en días.
  final int serviceDays;

  /// Garantía de los repuestos nuevos, en meses.
  final int partsMonths;

  @override
  bool operator ==(Object other) =>
      other is WorkshopTerms &&
      other.freeDays == freeDays &&
      other.dailyAmount == dailyAmount &&
      other.capAmount == capAmount &&
      other.serviceDays == serviceDays &&
      other.partsMonths == partsMonths;

  @override
  int get hashCode =>
      Object.hash(freeDays, dailyAmount, capAmount, serviceDays, partsMonths);
}

class WorkshopNoticeOverview {
  const WorkshopNoticeOverview({
    required this.startedAt,
    required this.canEdit,
    required this.emailSwitch,
    required this.whatsappSwitch,
    required this.emailReady,
    required this.whatsappReady,
    required this.tallies,
    required this.lastSentAt,
    required this.templates,
    required this.templateCheckFailed,
    this.terms = const WorkshopTerms(),
    this.receptionOn = false,
    this.receptionReceived = 0,
    this.receptionAccepted = 0,
  });

  factory WorkshopNoticeOverview.fromMap(
    Map<String, dynamic> data, {
    required bool templateCheckFailed,
  }) {
    final tallies =
        <(WorkshopNoticeKind, WorkshopNoticeChannel), WorkshopNoticeTally>{};
    for (final raw in data['counts'] as List? ?? const []) {
      if (raw is! Map) continue;
      final kind = WorkshopNoticeKind.fromCode(raw['kind']?.toString());
      final channel =
          WorkshopNoticeChannel.fromCode(raw['channel']?.toString());
      if (kind == null || channel == null) continue;
      final key = (kind, channel);
      tallies[key] = (tallies[key] ?? const WorkshopNoticeTally()).add(
        raw['state']?.toString() ?? '',
        raw['reason']?.toString(),
        (raw['count'] as num?)?.toInt() ?? 0,
      );
    }
    final templates = <String, WhatsAppTemplateReviewStatus>{};
    for (final raw in data['templates'] as List? ?? const []) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString();
      if (name == null || name.isEmpty) continue;
      templates[name] = WhatsAppTemplateReviewStatus.fromMap(raw);
    }
    final reception = data['reception'] as Map? ?? const {};
    return WorkshopNoticeOverview(
      startedAt: DateTime.tryParse('${data['started_at'] ?? ''}')?.toLocal(),
      canEdit: data['can_edit'] == true,
      emailSwitch: data['email_switch'] != false,
      whatsappSwitch: data['whatsapp_switch'] != false,
      emailReady: data['email_ready'] == true,
      whatsappReady: data['whatsapp_ready'] == true,
      tallies: tallies,
      lastSentAt: DateTime.tryParse('${data['last_sent_at'] ?? ''}')?.toLocal(),
      templates: templates,
      templateCheckFailed: templateCheckFailed,
      terms: WorkshopTerms.fromMap(
          reception, data['warranty'] as Map? ?? const {}),
      receptionOn: reception['on'] == true,
      receptionReceived: (reception['received'] as num?)?.toInt() ?? 0,
      receptionAccepted: (reception['accepted'] as num?)?.toInt() ?? 0,
    );
  }

  final DateTime? startedAt;
  final bool canEdit;
  final bool emailSwitch;
  final bool whatsappSwitch;

  /// La tienda tiene el remitente de correo listo.
  final bool emailReady;

  /// La tienda tiene un número de WhatsApp activo.
  final bool whatsappReady;
  final Map<(WorkshopNoticeKind, WorkshopNoticeChannel), WorkshopNoticeTally>
      tallies;
  final DateTime? lastSentAt;
  final Map<String, WhatsAppTemplateReviewStatus> templates;
  final bool templateCheckFailed;
  final WorkshopTerms terms;

  /// La recepción con condiciones está encendida: el aviso de «Bici recibida»
  /// lleva su documento y se acepta con un botón.
  final bool receptionOn;

  /// Trabajos con documento de recepción y con su sí, en 30 días.
  final int receptionReceived;
  final int receptionAccepted;

  bool get emailOn => emailSwitch && emailReady;
  bool get whatsappOn => whatsappSwitch && whatsappReady;

  WorkshopNoticeTally tally(
          WorkshopNoticeKind kind, WorkshopNoticeChannel channel) =>
      tallies[(kind, channel)] ?? const WorkshopNoticeTally();

  int get sentTotal => tallies.values.fold(0, (sum, tally) => sum + tally.sent);

  /// Una plantilla con que un aviso puede salir: aprobada y de servicio,
  /// como la elige la base (`workshop_notice_template_usable_internal`,
  /// 20261107140000). Meta dejó `taller_lista_v2` como MARKETING al crearla;
  /// una revisión sin categoría sigue valiendo.
  static bool _usable(WhatsAppTemplateReviewStatus? review) =>
      review != null && review.isApproved && !_notUtility(review);

  static bool _notUtility(WhatsAppTemplateReviewStatus review) =>
      review.category != null && review.category != 'UTILITY';

  WorkshopNoticeTemplateState templateState(WorkshopNoticeKind kind) {
    final reception = receptionOn ? kind.receptionTemplateName : null;
    final own = templates[reception ?? kind.templateName];
    if (_usable(own)) return WorkshopNoticeTemplateState.approved;
    // Una anterior aprobada cubre el aviso, pero no dice nada de la nueva:
    // falta, está en revisión o la rechazaron (2026-11-07, al llegar las
    // `_v2` todas faltaban y la tarjeta las daba «en revisión»).
    final covered = [
      if (reception != null) kind.templateName,
      ...kind.fallbackTemplateNames,
    ].any((name) => _usable(templates[name]));
    if (own == null) {
      if (templateCheckFailed) return WorkshopNoticeTemplateState.unknown;
      return covered
          ? WorkshopNoticeTemplateState.missingFallback
          : WorkshopNoticeTemplateState.missing;
    }
    if (own.status == 'REJECTED') {
      return covered
          ? WorkshopNoticeTemplateState.rejectedFallback
          : WorkshopNoticeTemplateState.rejected;
    }
    if (_notUtility(own)) {
      return covered
          ? WorkshopNoticeTemplateState.marketingFallback
          : WorkshopNoticeTemplateState.marketing;
    }
    return covered
        ? WorkshopNoticeTemplateState.fallback
        : WorkshopNoticeTemplateState.pending;
  }

  /// Las plantillas del taller que todavía no existen en Meta.
  List<String> get missingTemplates => [
        if (!templateCheckFailed)
          for (final kind in WorkshopNoticeKind.values)
            for (final name in kind.createdTemplateNames)
              if (!templates.containsKey(name)) name,
      ];
}

/// Un aviso enviado u omitido, para la lista de lo último.
class WorkshopNoticeRecord {
  const WorkshopNoticeRecord({
    required this.id,
    required this.jobId,
    required this.kind,
    required this.channel,
    required this.state,
    required this.reason,
    required this.createdAt,
    required this.sentAt,
    this.jobNumber,
    this.customerName,
    this.accepted,
  });

  final String id;
  final String jobId;
  final WorkshopNoticeKind kind;
  final WorkshopNoticeChannel channel;
  final String state;
  final String? reason;
  final DateTime createdAt;
  final DateTime? sentAt;
  final String? jobNumber;
  final String? customerName;

  /// El cliente aceptó las condiciones de esa recepción. Nulo si ese aviso no
  /// las lleva.
  final bool? accepted;

  WorkshopNoticeRecord withJob(String? number, String? customer,
          {bool? accepted}) =>
      WorkshopNoticeRecord(
        id: id,
        jobId: jobId,
        kind: kind,
        channel: channel,
        state: state,
        reason: reason,
        createdAt: createdAt,
        sentAt: sentAt,
        jobNumber: number,
        customerName: customer,
        accepted: accepted,
      );
}

/// Avisos del taller al cliente y garantía del taller (Taller › Avisos y
/// garantía): qué se manda, por dónde, cómo van las plantillas en Meta y lo
/// que el taller garantiza en cada entrega.
class WorkshopCustomerNoticeService {
  WorkshopCustomerNoticeService({
    SupabaseClient? client,
    WhatsAppService? whatsApp,
    Future<String?> Function()? tenantId,
  })  : _client = client,
        _whatsApp = whatsApp,
        _tenantId = tenantId;

  final SupabaseClient? _client;
  final WhatsAppService? _whatsApp;
  final Future<String?> Function()? _tenantId;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;
  WhatsAppService get _templates => _whatsApp ?? WhatsAppService();

  static const freeDaysRange = (min: 0, max: 90);
  static const dailyAmountRange = (min: 0, max: 20000);
  static const capAmountRange = (min: 0, max: 500000);
  static const serviceDaysRange = (min: 0, max: 365);
  static const partsMonthsRange = (min: 0, max: 24);

  /// Lo mínimo que garantiza la Ley 19.496: 30 días hábiles un servicio
  /// (art. 41) y 6 meses un producto nuevo (art. 21).
  static const legalServiceDays = 42;
  static const legalPartsMonths = 6;

  /// El motivo de un aviso omitido, dicho al equipo.
  static String reasonLabel(String? reason) {
    final code = reason ?? '';
    if (code.startsWith('send_')) return 'No salió';
    return switch (code) {
      'no_email' => 'Sin correo',
      'no_mobile' => 'Sin celular',
      'customer_opted_out' => 'El cliente lo apagó',
      'job_moved_on' => 'El trabajo ya avanzó',
      'already_delivered' => 'Ya la retiraron',
      'template_not_approved' => 'Sin plantilla aprobada',
      'expired' => 'Venció sin salir',
      'channel_off' => 'Canal apagado',
      'no_customer' => 'Sin cliente',
      'job_deleted' => 'Trabajo archivado',
      'no_actor' => 'Sin quién lo mande',
      'no_channel' => 'Sin número de WhatsApp',
      'no_store_url' => 'Sin dirección de la tienda',
      'no_warranty' => 'Sin garantía registrada',
      'no_reception' => 'Sin documento de recepción',
      'sender_not_enabled' => 'Correo sin remitente',
      _ => 'Omitido',
    };
  }

  Future<WorkshopNoticeOverview> load({bool refreshTemplates = true}) async {
    final tenantId = await _requireTenantId();
    var templateCheckFailed = false;
    if (refreshTemplates) {
      // Listar en Meta deja el estado de cada plantilla en la base, que es lo
      // que lee la pasada de los avisos.
      try {
        await _templates.getSupplierTemplateReviewStatuses();
      } catch (error) {
        debugPrint('[WorkshopNotices] estado de las plantillas: $error');
        templateCheckFailed = true;
      }
    }
    final data = await _supabase.rpc(
      'workshop_customer_notice_overview_v1',
      params: {'p_tenant_id': tenantId},
    );
    return WorkshopNoticeOverview.fromMap(
      data is Map ? Map<String, dynamic>.from(data) : const {},
      templateCheckFailed: templateCheckFailed,
    );
  }

  Future<List<WorkshopNoticeRecord>> recent({int limit = 12}) async {
    final tenantId = await _requireTenantId();
    final rows = await _supabase
        .from('workshop_customer_notices')
        .select('id, job_id, customer_id, kind, channel, state, reason, '
            'created_at, sent_at')
        .eq('tenant_id', tenantId)
        .order('created_at', ascending: false)
        .limit(limit);
    final records = <WorkshopNoticeRecord>[];
    final customerIds = <String>{};
    final customerOf = <String, String>{};
    for (final row in (rows as List).whereType<Map>()) {
      final kind = WorkshopNoticeKind.fromCode(row['kind']?.toString());
      final channel =
          WorkshopNoticeChannel.fromCode(row['channel']?.toString());
      final createdAt = DateTime.tryParse('${row['created_at'] ?? ''}');
      if (kind == null || channel == null || createdAt == null) continue;
      final customerId = row['customer_id']?.toString();
      if (customerId != null) {
        customerIds.add(customerId);
        customerOf[row['id'].toString()] = customerId;
      }
      records.add(WorkshopNoticeRecord(
        id: row['id'].toString(),
        jobId: row['job_id'].toString(),
        kind: kind,
        channel: channel,
        state: row['state']?.toString() ?? '',
        reason: row['reason']?.toString(),
        createdAt: createdAt.toLocal(),
        sentAt: DateTime.tryParse('${row['sent_at'] ?? ''}')?.toLocal(),
      ));
    }
    if (records.isEmpty) return records;

    final jobIds = {for (final record in records) record.jobId}.toList();
    final jobs = await _supabase
        .from('mechanic_jobs')
        .select('id, job_number')
        .eq('tenant_id', tenantId)
        .inFilter('id', jobIds);
    final numbers = {
      for (final row in (jobs as List).whereType<Map>())
        row['id'].toString(): row['job_number']?.toString(),
    };
    final names = <String, String?>{};
    if (customerIds.isNotEmpty) {
      final customers = await _supabase
          .from('customers')
          .select('id, name')
          .eq('tenant_id', tenantId)
          .inFilter('id', customerIds.toList());
      for (final row in (customers as List).whereType<Map>()) {
        names[row['id'].toString()] = row['name']?.toString();
      }
    }
    // Cuáles llevaron condiciones y cuáles se aceptaron. Si no se puede leer,
    // la lista se ve igual, sin esa marca.
    final withTerms = <String>{}, accepted = <String>{};
    final receivedIds = {
      for (final record in records)
        if (record.kind == WorkshopNoticeKind.received) record.jobId,
    }.toList();
    if (receivedIds.isNotEmpty) {
      try {
        final (documents, acceptances) = await (
          _supabase
              .from('mechanic_job_reception_documents')
              .select('job_id')
              .eq('tenant_id', tenantId)
              .inFilter('job_id', receivedIds),
          _supabase
              .from('mechanic_job_reception_acceptances')
              .select('job_id')
              .eq('tenant_id', tenantId)
              .inFilter('job_id', receivedIds),
        ).wait;
        withTerms.addAll(documents.map((row) => row['job_id'].toString()));
        accepted.addAll(acceptances.map((row) => row['job_id'].toString()));
      } catch (error) {
        debugPrint('[WorkshopNotices] recepciones aceptadas: $error');
      }
    }
    return [
      for (final record in records)
        record.withJob(
          numbers[record.jobId],
          names[customerOf[record.id]],
          accepted: record.kind == WorkshopNoticeKind.received &&
                  withTerms.contains(record.jobId)
              ? accepted.contains(record.jobId)
              : null,
        ),
    ];
  }

  Future<WorkshopNoticeOverview> update({
    bool? emailEnabled,
    bool? whatsappEnabled,
    WorkshopTerms? terms,
    bool? receptionOn,
  }) async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'update_workshop_customer_notice_settings_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_settings': {
          if (emailEnabled != null) 'email_enabled': emailEnabled,
          if (whatsappEnabled != null) 'whatsapp_enabled': whatsappEnabled,
          if (terms != null) ...{
            'pickup_free_days': terms.freeDays,
            'storage_daily_amount': terms.dailyAmount,
            'storage_cap_amount': terms.capAmount,
            'service_warranty_days': terms.serviceDays,
            'parts_warranty_months': terms.partsMonths,
          },
          if (receptionOn != null) 'reception_mode': receptionOn ? 'on' : 'off',
        },
      },
    );
    return WorkshopNoticeOverview.fromMap(
      data is Map ? Map<String, dynamic>.from(data) : const {},
      templateCheckFailed: false,
    );
  }

  /// Manda a revisión de Meta las plantillas que faltan, una por una.
  /// Devuelve cuántas quedaron creadas.
  Future<int> createTemplates(Iterable<String> names) async {
    var created = 0;
    Object? lastError;
    for (final name in names) {
      try {
        await _templates.createTemplateInMeta(name);
        created++;
      } catch (error) {
        lastError = error;
      }
    }
    if (created == 0 && lastError != null) throw lastError;
    return created;
  }

  /// El error de la base dicho al equipo.
  static String describeError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'Sólo administración puede cambiar esto.';
      }
      if (error.code == '22023') return 'Revisa los valores.';
    }
    if (error is StateError) return error.message;
    return 'No se pudo guardar. Vuelve a intentarlo.';
  }

  Future<String> _requireTenantId() async {
    final tenantId = await (_tenantId?.call() ?? TenantService().getTenantId());
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }
}
