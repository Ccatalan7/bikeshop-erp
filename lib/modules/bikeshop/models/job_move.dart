import 'job_next_step.dart';

enum JobMoveKind { advance, skip, back, wait, cancel, reopen, same }

enum JobMoveAsk {
  reason,
  pickup,
  quote,
  withdrawApproval,
  warranty,
  warrantyReason,
  amount,
  approval,
  part,
  payment
}

enum JobMoveEffect {
  sendsQuote,
  withdrawsApproval,
  invoice,
  withoutInvoice,
  invoiceToDraft,
  voidsInvoice,
  collects,
  tellsCustomer
}

class JobMove {
  const JobMove(
      {required this.kind,
      required this.asks,
      required this.effects,
      required this.skipped});
  final JobMoveKind kind;
  final List<JobMoveAsk> asks;
  final List<JobMoveEffect> effects;
  final List<JobStepCode> skipped;
}

/// Una elección local no es un hecho. El comando recibe la cadena completa.
class JobMoveAnswers {
  const JobMoveAnswers(
      {this.reason,
      this.pickup,
      this.quote,
      this.withdrawApproval = false,
      this.warranty,
      this.warrantyReason,
      this.amount,
      this.approval,
      this.parts = const [],
      this.payment,
      this.intake,
      this.change,
      this.jobBikeId});
  final String? reason,
      pickup,
      quote,
      warranty,
      warrantyReason,
      amount,
      approval,
      payment,
      change,
      jobBikeId;
  final bool withdrawApproval;
  final List<Map<String, dynamic>> parts;
  final Map<String, dynamic>? intake;
  factory JobMoveAnswers.fromJson(Map<String, dynamic> raw) => JobMoveAnswers(
        reason: raw['reason'],
        pickup: raw['pickup'],
        quote: raw['quote'],
        withdrawApproval: raw['withdraw_approval'] == true,
        warranty: raw['warranty'],
        warrantyReason: raw['warranty_reason'],
        amount: raw['amount'],
        approval: raw['approval'],
        payment: raw['payment'],
        parts: [
          for (final item in raw['parts'] as List? ?? const [])
            Map<String, dynamic>.from(item)
        ],
        intake: raw['intake'] == null
            ? null
            : Map<String, dynamic>.from(raw['intake']),
        change: raw['change'],
        jobBikeId: raw['job_bike_id'],
      );
  Map<String, dynamic> toJson() => {
        if (reason != null) 'reason': reason,
        if (pickup != null) 'pickup': pickup,
        if (quote != null) 'quote': quote,
        if (withdrawApproval) 'withdraw_approval': true,
        if (warranty != null) 'warranty': warranty,
        if (warrantyReason != null) 'warranty_reason': warrantyReason,
        if (amount != null) 'amount': amount,
        if (approval != null) 'approval': approval,
        if (parts.isNotEmpty) 'parts': parts,
        if (payment != null) 'payment': payment,
        if (intake != null) 'intake': intake,
        if (jobBikeId != null) 'job_bike_id': jobBikeId,
        if (change != null) 'change': change,
      };
  JobMoveAnswers answer(String key, Object value) =>
      JobMoveAnswers.fromJson({...toJson(), key: value});
}

const _wait = {'CONTACTAR', 'EN_PAUSA', 'ESPERANDO_REPUESTOS'};
int jobMoveOrder(String? code) => switch (code) {
      'DIAGNOSTICO' || 'GARANTA' || 'GARANTIA' => 1,
      'PRESUPUESTO' || 'DESGLOSAR' || 'CONTACTAR' => 2,
      'ESPERANDO_APROBACION' => 3,
      'COMENZAR' => 4,
      'EN_CURSO' || 'PROBADO' || 'EN_PAUSA' || 'ESPERANDO_REPUESTOS' => 5,
      'FINALIZADO' || 'RETIRO_SIN_SERVICIO' => 6,
      'ENTREGADO' || 'CANCELADO' => 7,
      _ => 0,
    };

/// Al mover una sola bicicleta los documentos siguen a la más atrasada.
/// El UUID del vínculo desempata como en la base, aun con el mapa reordenado.
String jobMoveTarget(JobNextPlan plan, String target, String? bikeId) {
  if (bikeId == null || !plan.bikeStatuses.containsKey(bikeId)) return target;
  String? earliest;
  for (final id in plan.bikeStatuses.keys.toList()..sort()) {
    final code = id == bikeId ? target : plan.bikeStatuses[id]!;
    if (earliest == null || jobMoveOrder(code) < jobMoveOrder(earliest)) {
      earliest = code;
    }
  }
  return earliest ?? target;
}

/// La misma vigencia que usa decide_mechanic_job_warranty_claim, fijada
/// cuando se registró el reclamo. Sin fecha, cubrir requiere justificación.
bool jobWarrantyReasonRequired(String? outcome, String? eligibility) =>
    outcome == 'not_covered' ||
    (outcome == 'covered' && eligibility != 'within_window');

bool _needsWarrantyReason(JobNextPlan plan, JobMoveAnswers answers) =>
    jobWarrantyReasonRequired(answers.warranty, plan.warrantyEligibility) &&
    (answers.warrantyReason?.trim().isEmpty ?? true);

/// Preguntas del recuadro, incluidas las acciones que sólo registran un
/// hecho. El recorrido de paridad con la base consume esta misma función.
List<JobMoveAsk> jobMoveQuestions(JobNextPlan plan, String target,
    JobStepCode? step, JobMoveAnswers answers) {
  if (answers.approval == 'rejected') return [];
  if (const {
    JobStepCode.askChange,
    JobStepCode.notifyChange,
    JobStepCode.sendQuote,
    JobStepCode.resendQuote,
  }.contains(step)) {
    return [
      if (answers.approval == null &&
          answers.quote == null &&
          answers.change == null)
        JobMoveAsk.quote,
    ];
  }
  if (step == JobStepCode.evaluate) {
    return [
      if (answers.warranty == null) JobMoveAsk.warranty,
      if (_needsWarrantyReason(plan, answers)) JobMoveAsk.warrantyReason,
    ];
  }
  if (step == JobStepCode.approve || step == JobStepCode.approveChange) {
    return [if (answers.approval == null) JobMoveAsk.approval];
  }
  final asks = planJobMove(plan, targetCode: target, answers: answers).asks;
  if (step == JobStepCode.collect &&
      answers.payment == null &&
      answers.approval != 'none' &&
      !asks.contains(JobMoveAsk.payment)) {
    return [...asks, JobMoveAsk.payment];
  }
  return asks;
}

/// Sólo las preguntas que aún no tienen respuesta. Tanto la vista previa
/// como cada paso del diálogo se calculan sobre la misma lectura.
JobMove planJobMove(JobNextPlan plan,
    {required String targetCode,
    JobMoveAnswers answers = const JobMoveAnswers()}) {
  final source = plan.statusCode;
  if (answers.jobBikeId != null) {
    targetCode = jobMoveTarget(plan, targetCode, answers.jobBikeId);
    if (targetCode == source) {
      return const JobMove(
          kind: JobMoveKind.same, asks: [], effects: [], skipped: []);
    }
  }
  final from =
      jobMoveOrder(_wait.contains(source) ? plan.waitFromCode : source);
  final to = jobMoveOrder(targetCode);
  final backFromWait =
      _wait.contains(source) && targetCode == plan.waitFromCode;
  final kind = switch (targetCode) {
    _ when source == targetCode => JobMoveKind.same,
    'CANCELADO' => JobMoveKind.cancel,
    _ when source == 'CANCELADO' || source == 'ENTREGADO' => JobMoveKind.reopen,
    _ when _wait.contains(targetCode) => JobMoveKind.wait,
    _ when backFromWait => JobMoveKind.advance,
    _ when to < from => JobMoveKind.back,
    _ when to > from + 1 => JobMoveKind.skip,
    _ => JobMoveKind.advance,
  };
  final facts = plan.facts;
  final invoice = facts.invoice;
  final delivered = targetCode == 'ENTREGADO';
  final finish = delivered || targetCode == 'FINALIZADO';
  final cancel = kind == JobMoveKind.cancel;
  final enters = from < 4 &&
      (to == 4 ||
          to == 5 ||
          targetCode == 'ESPERANDO_REPUESTOS' ||
          targetCode == 'EN_PAUSA');
  // Cobrar o evaluar en la misma etapa no retira la aprobación.
  final waiting = source != targetCode && targetCode == 'ESPERANDO_APROBACION';
  final needsWarranty = plan.lacks('warranty') && answers.warranty == null;
  final free = answers.amount == 'no_charge' ||
      plan.noCharge ||
      facts.coveredWarranty ||
      answers.warranty == 'covered';
  final charged = !free && plan.total >= 1;
  final approved = answers.approval != null
      ? !const {'none', 'rejected'}.contains(answers.approval)
      : !answers.withdrawApproval &&
          !plan.needsApproval &&
          !plan.lacks('change') &&
          !plan.lacks('approval') &&
          !(plan.lacks('warranty') && answers.warranty == 'not_covered');
  final authorize = (finish || enters) &&
      charged &&
      !approved &&
      !needsWarranty &&
      answers.warranty != 'later';
  final withdraw = waiting && plan.hasApproval && !plan.lacks('change');
  final quote = waiting &&
      charged &&
      (!withdraw || answers.withdrawApproval) &&
      (answers.withdrawApproval ||
          plan.quoteSentAt == null && plan.presentedAt == null ||
          plan.changeDelta != null);
  final pickup = cancel &&
      facts.isInShop &&
      source != 'ENTREGADO' &&
      source != 'RETIRO_SIN_SERVICIO';
  final parts = plan.missing.where((m) => m.code == 'part');
  final unresolved =
      parts.any((m) => !answers.parts.any((a) => a['id'] == m.id));
  final billable = !free && !needsWarranty && answers.warranty != 'later';
  final collect =
      delivered && billable && plan.balance >= 1 && answers.approval != 'none';
  final moving = kind != JobMoveKind.same;
  final reason = const {
    JobMoveKind.cancel,
    JobMoveKind.back,
    JobMoveKind.reopen
  }.contains(kind);
  final asks = <JobMoveAsk>[
    if (reason && answers.reason == null) JobMoveAsk.reason,
    if (pickup && answers.pickup == null) JobMoveAsk.pickup,
    if (quote && answers.quote == null) JobMoveAsk.quote,
    if (withdraw && !answers.withdrawApproval) JobMoveAsk.withdrawApproval,
    if ((finish || enters) && needsWarranty) JobMoveAsk.warranty,
    if (_needsWarrantyReason(plan, answers)) JobMoveAsk.warrantyReason,
    if (finish &&
        billable &&
        !charged &&
        answers.amount == null &&
        (plan.lacks('amount') || answers.warranty == 'not_covered'))
      JobMoveAsk.amount,
    if (authorize && answers.approval == null) JobMoveAsk.approval,
    if (finish && unresolved) JobMoveAsk.part,
    if (collect && answers.payment == null) JobMoveAsk.payment,
  ];
  final unpaid = invoice != null && invoice.paid == 0;
  final unconfirmed = invoice == null ||
      invoice.isDraft ||
      invoice.status == 'sent' ||
      invoice.status == 'enviada';
  final rollback = unpaid &&
      !unconfirmed &&
      (from >= 6 || source == 'CANCELADO') &&
      !finish &&
      !cancel &&
      !_wait.contains(targetCode);
  final effects = <JobMoveEffect>[
    if (withdraw) JobMoveEffect.withdrawsApproval,
    if (quote && plan.canMessage && answers.quote != 'known')
      JobMoveEffect.sendsQuote,
    if (cancel && unpaid) JobMoveEffect.voidsInvoice,
    if (rollback) JobMoveEffect.invoiceToDraft,
    if (finish && charged && unconfirmed && source != 'RETIRO_SIN_SERVICIO')
      if (approved &&
          billable &&
          !plan.offerOnly &&
          !answers.parts.any((a) =>
              a['decision'] == 'open' &&
              parts.any((m) => m.id == a['id'] && m.linked)))
        JobMoveEffect.invoice
      else
        JobMoveEffect.withoutInvoice,
    if (collect && approved && answers.payment != 'later')
      JobMoveEffect.collects,
    if (moving &&
        plan.notices &&
        plan.canMessage &&
        (finish || targetCode == 'RETIRO_SIN_SERVICIO') &&
        !(source == 'ENTREGADO' && !delivered) &&
        answers.payment != 'only')
      JobMoveEffect.tellsCustomer,
  ];
  final skipped = <JobStepCode>[
    if (!cancel &&
        targetCode != 'RETIRO_SIN_SERVICIO' &&
        !_wait.contains(targetCode) &&
        to > from) ...[
      if (from < 1 && to > 1 && facts.diagnosedAt == null) JobStepCode.diagnose,
      if (from < 4 &&
          to >= 4 &&
          plan.quoteSentAt == null &&
          plan.presentedAt == null &&
          charged &&
          !plan.hasApproval)
        JobStepCode.sendQuote,
      if (to >= 4 && charged && !approved) JobStepCode.approve,
      if (from < 4 && to > 4 && facts.queuedAt == null) JobStepCode.toWorkshop,
      if (from < 5 && to > 5 && facts.startedAt == null) JobStepCode.start,
      if (from < 6 &&
          delivered &&
          facts.finishedAt == null &&
          answers.payment != 'only')
        JobStepCode.finish,
      if (delivered && plan.balance >= 1 && !free && answers.payment == 'later')
        JobStepCode.collect,
    ],
  ];
  return JobMove(kind: kind, asks: asks, effects: effects, skipped: skipped);
}

/// El recibo puede reordenar las claves JSON, pero debe confirmar cada
/// respuesta, incluso las decisiones por repuesto y los valores nulos.
bool sameJobMoveRequest(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameJobMoveRequest(a[k], b[k]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        a.indexed.every((e) => sameJobMoveRequest(e.$2, b[e.$1]));
  }
  return a == b;
}
