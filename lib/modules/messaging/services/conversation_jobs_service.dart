import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../bikeshop/models/job_stage.dart';
import '../../bikeshop/services/chat_review_service.dart' show chatReviewMoney;
import '../../bikeshop/models/job_quote_version.dart';
import '../../bikeshop/services/job_approval_service.dart';
import '../../bikeshop/services/job_quote_lines.dart';
import 'conversation_job_events.dart';

/// Un trabajo del chat, como lo devuelve `conversation_jobs_v1` (B2.1): el
/// número, el estado con su etapa, la bici, la aprobación vigente, el total,
/// lo pagado y el saldo con la regla de la tabla del taller.
class ConversationJob {
  const ConversationJob({
    required this.jobId,
    this.jobNumber,
    this.isPrimary = false,
    this.linked = true,
    this.isOpen = true,
    this.statusId,
    this.statusCode,
    this.statusName,
    this.statusColor,
    this.stage,
    this.bikeLabel,
    this.bikeCount = 0,
    this.workflowKind,
    this.quotationStatus,
    this.jobTotal = 0,
    this.invoiceId,
    this.invoiceNumber,
    this.invoiceStatus,
    this.total = 0,
    this.paid = 0,
    this.balance = 0,
    this.approval,
    this.updatedAt,
    this.customerId,
    this.customerName,
    this.customerPhone,
  });

  final String jobId;
  final String? jobNumber;

  /// El vínculo principal del chat.
  final bool isPrimary;

  /// Está en `conversation_contexts`; si no, es un abierto del cliente.
  final bool linked;
  final bool isOpen;
  final String? statusId;
  final String? statusCode;
  final String? statusName;
  final String? statusColor;
  final JobStage? stage;
  final String? bikeLabel;
  final int bikeCount;
  final String? workflowKind;
  final String? quotationStatus;

  /// El total de las líneas del trabajo (`mechanic_jobs.total_cost`).
  final double jobTotal;
  final String? invoiceId;
  final String? invoiceNumber;
  final String? invoiceStatus;

  /// El de la factura si existe; si no, el del trabajo.
  final double total;
  final double paid;
  final double balance;
  final JobApproval? approval;
  final DateTime? updatedAt;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;

  /// `PG-00743`; un trabajo sin número nunca muestra su id.
  String get numberLabel {
    final number = jobNumber?.trim();
    return number == null || number.isEmpty ? 'Trabajo' : number;
  }

  /// `Scott Aspect 960`, `Scott Aspect 960 +1`.
  String? get bikeTitle {
    final label = bikeLabel?.trim();
    if (label == null || label.isEmpty) return null;
    return bikeCount > 1 ? '$label +${bikeCount - 1}' : label;
  }

  bool get isQuotation => workflowKind == 'quotation';

  /// Una factura anulada no deja deuda (la base todavía guarda los dos
  /// nombres de cada estado de factura: B5.3 los junta).
  bool get invoiceCancelled => const {
        'cancelled',
        'canceled',
        'cancelado',
        'cancelada',
        'anulada',
      }.contains(invoiceStatus?.trim().toLowerCase());

  /// El presupuesto se puede enviar (o reenviar tras un cambio) mientras el
  /// trabajo no está para retirar ni cerrado, y si tiene líneas.
  bool get quoteCanBeSent =>
      isOpen &&
      isQuotation &&
      jobTotal > 0 &&
      stage != JobStage.readyForPickup &&
      stage != JobStage.closed;

  static ConversationJob? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final jobId = map['job_id']?.toString() ?? '';
    if (jobId.isEmpty) return null;
    final approvalId = map['approval_id']?.toString();
    return ConversationJob(
      jobId: jobId,
      jobNumber: _text(map['job_number']),
      isPrimary: map['is_primary'] == true,
      linked: map['linked'] != false,
      isOpen: map['is_open'] != false,
      statusId: _text(map['status_id']),
      statusCode: _text(map['status_code']),
      statusName: _text(map['status_name']),
      statusColor: _text(map['status_color']),
      stage: JobStage.fromCode(map['stage']),
      bikeLabel: _text(map['bike_label']),
      bikeCount: _amount(map['bike_count'])?.toInt() ?? 0,
      workflowKind: _text(map['workflow_kind']),
      quotationStatus: _text(map['quotation_status']),
      jobTotal: _amount(map['job_total']) ?? 0,
      invoiceId: _text(map['invoice_id']),
      invoiceNumber: _text(map['invoice_number']),
      invoiceStatus: _text(map['invoice_status']),
      total: _amount(map['total']) ?? 0,
      paid: _amount(map['paid']) ?? 0,
      balance: _amount(map['balance']) ?? 0,
      approval: approvalId == null || approvalId.isEmpty
          ? null
          : JobApproval.fromMap({
              'approval_id': approvalId,
              'job_id': jobId,
              'scope': map['approval_scope'],
              'channel': map['approval_channel'],
              'approved_total': map['approved_total'],
              'approved_at': map['approved_at'],
            }),
      updatedAt: DateTime.tryParse(map['updated_at']?.toString() ?? ''),
      customerId: _text(map['customer_id']),
      customerName: _text(map['customer_name']),
      customerPhone: _text(map['customer_phone']),
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

/// Un monto que llega como número o como texto (`numeric` por PostgREST).
double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// El trabajo que muestra la franja: el que eligió quien atiende; si no, el
/// vínculo principal si sigue abierto; si no, el abierto más reciente; si no,
/// el principal o el último. Un vínculo principal ya entregado no tapa al
/// trabajo nuevo del mismo cliente.
ConversationJob? conversationFocusJob(
  List<ConversationJob> jobs, {
  String? selectedJobId,
}) {
  if (jobs.isEmpty) return null;
  if (selectedJobId != null) {
    for (final job in jobs) {
      if (job.jobId == selectedJobId) return job;
    }
  }
  for (final job in jobs) {
    if (job.isPrimary && job.isOpen) return job;
  }
  for (final job in jobs) {
    if (job.isOpen) return job;
  }
  for (final job in jobs) {
    if (job.isPrimary) return job;
  }
  return jobs.first;
}

/// Lo aprobado, en una línea: `Aprobado $43.000`, `Sin aprobación ·
/// $43.000`. La misma regla de la tabla (B1.4): un trabajo de servicio o
/// cerrado sin aprobación registrada no dice nada.
/// Con [quote] (las versiones del presupuesto, flujo del trabajo, bloque 2),
/// un presupuesto que ya salió dice su versión y si cambió desde el envío:
/// `Enviado v1 $67.000 · Cambió +$6.000`.
String? conversationJobApprovalLine(
  ConversationJob job, {
  JobQuoteHistory? quote,
}) {
  final approval = job.approval;
  if (approval != null) {
    final approved = approval.approvedTotal ?? job.jobTotal;
    final line = 'Aprobado ${chatReviewMoney(approved)}';
    final difference = approval.differenceAgainst(job.jobTotal);
    if (difference != null && difference >= 1) {
      return '$line · +${chatReviewMoney(difference)} sin aprobar';
    }
    return line;
  }
  if (!job.isQuotation) return null;
  switch (job.quotationStatus) {
    case 'rejected':
      return 'No aceptó';
    case 'expired':
      return 'Presupuesto vencido';
    case 'approved':
      return 'Aprobado ${chatReviewMoney(job.jobTotal)}';
  }
  if (job.stage == JobStage.closed) return null;
  final sent = jobQuoteMoneyLine(quote);
  if (sent != null) return sent;
  return job.jobTotal <= 0
      ? 'Sin presupuesto'
      : 'Sin aprobación · ${chatReviewMoney(job.jobTotal)}';
}

/// El cliente ya tiene el presupuesto y no ha dicho que sí: se le puede dejar
/// algo para después.
bool conversationJobQuoteCanBeAdjusted(
  ConversationJob job, {
  JobQuoteHistory? quote,
}) =>
    job.quoteCanBeSent &&
    job.quotationStatus == 'pending' &&
    job.approval == null &&
    quote?.latest != null;

/// Lo que se debe: `Saldo $43.000` o `Pagado`. Antes de la factura sólo se
/// dice al estar para retirar o cerrado: en recepción el monto es el del
/// presupuesto, no una deuda.
String? conversationJobBalanceLine(ConversationJob job) {
  final owesNow = job.invoiceId != null ||
      job.stage == JobStage.readyForPickup ||
      job.stage == JobStage.closed;
  if (!owesNow || job.total <= 0 || job.invoiceCancelled) return null;
  if (job.balance >= 1) return 'Saldo ${chatReviewMoney(job.balance)}';
  return job.paid > 0 ? 'Pagado' : null;
}

/// La acción de la franja según la etapa.
enum ConversationJobAction {
  collect('Cobrar'),
  sendQuote('Enviar presupuesto');

  const ConversationJobAction(this.label);
  final String label;
}

/// [canSendQuote] es falso fuera de WhatsApp: el presupuesto sale por ahí.
ConversationJobAction? conversationJobAction(
  ConversationJob job, {
  bool canSendQuote = true,
}) {
  final stage = job.stage;
  if ((stage == JobStage.readyForPickup || stage == JobStage.closed) &&
      job.invoiceId != null &&
      !job.invoiceCancelled &&
      job.balance >= 1) {
    return ConversationJobAction.collect;
  }
  if (canSendQuote &&
      (stage == JobStage.reception || stage == JobStage.withCustomer) &&
      job.isQuotation &&
      job.quotationStatus == 'pending' &&
      job.approval == null &&
      job.jobTotal > 0) {
    return ConversationJobAction.sendQuote;
  }
  return null;
}

/// Lee los trabajos de un chat en un solo viaje (`conversation_jobs_v1`).
class ConversationJobsService {
  ConversationJobsService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Los hechos de los trabajos del chat (`conversation_job_events_v1`,
  /// B2.3): los 300 más nuevos, en el orden en que pasaron.
  Future<List<ConversationJobEvent>> eventsForConversation(
    String conversationId,
  ) async {
    final rows = await _supabase.rpc(
      'conversation_job_events_v1',
      params: {'p_conversation_id': conversationId},
    );
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (ConversationJobEvent.fromMap(row) case final event?) event,
    ];
  }

  /// Avisa cada trabajo y cada factura del taller que cambia, lo cambie quien
  /// lo cambie. Devuelve cómo dejar de oír; null si aquí no se oye.
  Future<Future<void> Function()?> watch(
    void Function(PostgresChangePayload change) onChange,
  ) async {
    final tenantId = TenantService().currentTenantId;
    if (tenantId == null || tenantId.isEmpty) return null;
    final heard = await Future.wait([
      for (final table in const ['mechanic_jobs', 'sales_invoices'])
        TenantTableChanges.instance.listen(
          client: _supabase,
          tenantId: tenantId,
          table: table,
          readRows: false,
          onChange: onChange,
        ),
    ]);
    return () => Future.wait([for (final one in heard) one.unsubscribe()]);
  }

  Future<List<ConversationJob>> forConversation(String conversationId) async {
    final rows = await _supabase.rpc(
      'conversation_jobs_v1',
      params: {'p_conversation_id': conversationId},
    );
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (ConversationJob.fromMap(row) case final job?) job,
    ];
  }
}
