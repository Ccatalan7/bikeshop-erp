// El siguiente paso de un trabajo (flujo del trabajo, bloque 1,
// 20261215003000). La base dice qué sigue (`mechanic_job_next_steps_v1`): el
// primer paso es el botón y los otros, hasta dos, las salidas a la vista. Esta
// es su forma en la app y lo que cada paso dice en pantalla. Qué hace cada uno
// lo decide `job_next_step_runner.dart`.

/// El interruptor del taller (`company_settings.job_next_step_mode`): sólo
/// con `on` la pantalla muestra el botón. Sin fila es sombra.
enum JobNextStepMode {
  off('off'),
  shadow('shadow'),
  on('on');

  const JobNextStepMode(this.code);

  final String code;

  static JobNextStepMode fromCode(Object? code) {
    final value = code?.toString().trim().toLowerCase();
    for (final mode in values) {
      if (mode.code == value) return mode;
    }
    return JobNextStepMode.shadow;
  }
}

/// Lo que hace un paso además de dejar el trabajo en su estado.
enum JobStepEffect {
  /// Cambia el estado por el comando de siempre, con el paso anotado.
  moves,

  /// Le escribe al cliente por WhatsApp; el estado queda como consecuencia.
  messages,

  /// Anota el sí del cliente.
  approves,

  /// Abre algo: las líneas del trabajo o el cobro.
  opens,
}

/// Cada paso con su código de la base y lo que dice en pantalla. [label] es
/// el del botón; [exitLabel], el de la salida que va al lado de otro paso
/// parecido («Aprobó en persona» y, al lado, «Por teléfono»).
enum JobStepCode {
  diagnose('diagnose', 'Diagnosticar', JobStepEffect.moves),
  prepareQuote('prepare_quote', 'Armar presupuesto', JobStepEffect.opens),
  sendQuote('send_quote', 'Enviar presupuesto', JobStepEffect.messages),
  resendQuote('resend_quote', 'Reenviar presupuesto', JobStepEffect.messages),
  approve('approve', 'Aprobó en persona', JobStepEffect.approves),
  approvePhone('approve_phone', 'Aprobó por teléfono', JobStepEffect.approves,
      exitLabel: 'Por teléfono'),
  decline('decline', 'No aceptó', JobStepEffect.moves),
  release('release', 'Para retirar', JobStepEffect.moves),
  pickedUp('picked_up', 'Retiró', JobStepEffect.moves),
  start('start', 'Empezar', JobStepEffect.moves),
  missingPart('missing_part', 'Falta repuesto', JobStepEffect.moves),
  pause('pause', 'Pausar', JobStepEffect.moves),
  finish('finish', 'Terminar', JobStepEffect.moves),
  partArrived('part_arrived', 'Llegó el repuesto', JobStepEffect.moves),
  continueWithout('continue_without', 'Seguir sin él', JobStepEffect.moves),
  contacted('contacted', 'Contactado', JobStepEffect.moves),
  resume('resume', 'Reanudar', JobStepEffect.moves),
  askChange('ask_change', 'Pedir aprobación', JobStepEffect.messages),
  notifyChange('notify_change', 'Notificar', JobStepEffect.messages),
  approveChange('approve_change', 'Aprobó', JobStepEffect.approves),
  backToWorkshop('back_to_workshop', 'Volver al taller', JobStepEffect.moves),
  deliver('deliver', 'Entregar', JobStepEffect.moves),
  collectDeliver('collect_deliver', 'Cobrar y entregar', JobStepEffect.opens),
  collect('collect', 'Cobrar', JobStepEffect.opens);

  const JobStepCode(this.code, this.label, this.effect, {String? exitLabel})
      : _exitLabel = exitLabel;

  final String code;
  final String label;
  final JobStepEffect effect;
  final String? _exitLabel;

  String get exitLabel => _exitLabel ?? label;

  /// Le escribe al cliente: el botón lo dice con el avión.
  bool get messagesCustomer => effect == JobStepEffect.messages;

  static JobStepCode? fromCode(Object? code) {
    final value = code?.toString().trim();
    for (final step in values) {
      if (step.code == value) return step;
    }
    return null;
  }
}

/// Un paso del plan, con el estado en que deja el trabajo (si lo deja en
/// uno: armar el presupuesto, cobrar o pedir la aprobación de un cambio no lo
/// mueven).
class JobStepOption {
  const JobStepOption({
    required this.step,
    this.targetStatusId,
    this.targetCode,
    this.targetName,
  });

  final JobStepCode step;
  final String? targetStatusId;
  final String? targetCode;
  final String? targetName;

  bool get movesStatus => targetStatusId != null;

  static JobStepOption? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final step = JobStepCode.fromCode(raw['code']);
    if (step == null) return null;
    String? text(Object? value) {
      final normalized = value?.toString().trim();
      return normalized == null || normalized.isEmpty ? null : normalized;
    }

    return JobStepOption(
      step: step,
      targetStatusId: text(raw['target_status_id']),
      targetCode: text(raw['target_code']),
      targetName: text(raw['target_name']),
    );
  }
}

/// Qué sigue en un trabajo, como lo leyó la base.
class JobNextPlan {
  const JobNextPlan({
    required this.jobId,
    required this.steps,
    this.statusId,
    this.statusCode,
    this.stage,
    this.needsApproval = false,
    this.total = 0,
    this.approvedTotal,
    this.balance = 0,
    this.invoiceId,
    this.canMessage = false,
    this.quoteSentAt,
    this.quoteTotal,
    this.waitSince,
    this.waitFromCode,
  });

  final String jobId;

  /// El primero es el botón; los otros, las salidas a la vista.
  final List<JobStepOption> steps;

  /// El estado que tenía el trabajo cuando se leyó: el paso viaja con él y
  /// la base no lo aplica si otro equipo ya movió el trabajo.
  final String? statusId;
  final String? statusCode;
  final String? stage;

  /// Hay monto y nadie anotó el sí: empezar o terminar pregunta cómo aprobó.
  final bool needsApproval;
  final double total;
  final double? approvedTotal;

  /// Lo que falta cobrar: de la factura si la hay, si no del total.
  final double balance;
  final String? invoiceId;

  /// El cliente tiene un celular para WhatsApp y el taller su canal.
  final bool canMessage;
  final DateTime? quoteSentAt;
  final double? quoteTotal;

  /// Desde cuándo espera y de qué estado salió (REPUESTOS, En Pausa,
  /// Contactar).
  final DateTime? waitSince;
  final String? waitFromCode;

  JobStepOption? get primary => steps.isEmpty ? null : steps.first;

  List<JobStepOption> get exits =>
      steps.length <= 1 ? const [] : steps.sublist(1);

  /// Lo que entró después del sí: «Pedir aprobación +$12.000».
  double? get changeAmount {
    final approved = approvedTotal;
    if (approved == null) return null;
    final difference = total - approved;
    return difference >= 1 ? difference : null;
  }

  static JobNextPlan? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final jobId = raw['job_id']?.toString().trim() ?? '';
    if (jobId.isEmpty) return null;
    final rawSteps = raw['steps'];
    final steps = <JobStepOption>[
      if (rawSteps is List)
        for (final item in rawSteps)
          if (JobStepOption.fromMap(item) case final JobStepOption option)
            option,
    ];
    final wait = raw['wait'];
    String? text(Object? value) {
      final normalized = value?.toString().trim();
      return normalized == null || normalized.isEmpty ? null : normalized;
    }

    return JobNextPlan(
      jobId: jobId,
      steps: List.unmodifiable(steps),
      statusId: text(raw['status_id']),
      statusCode: text(raw['status_code']),
      stage: text(raw['stage']),
      needsApproval: raw['needs_approval'] == true,
      total: _amount(raw['total']) ?? 0,
      approvedTotal: _amount(raw['approved_total']),
      balance: _amount(raw['balance']) ?? 0,
      invoiceId: text(raw['invoice_id']),
      canMessage: raw['can_message'] == true,
      quoteSentAt: _time(raw['quote_sent_at']),
      quoteTotal: _amount(raw['quote_total']),
      waitSince: wait is Map ? _time(wait['since']) : null,
      waitFromCode: wait is Map ? text(wait['from_code']) : null,
    );
  }
}

/// Lo que devolvió `mechanic_job_next_steps_v1`: el modo y los planes.
class JobNextStepsRead {
  const JobNextStepsRead({required this.mode, required this.plans});

  final JobNextStepMode mode;
  final Map<String, JobNextPlan> plans;

  static JobNextStepsRead? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final jobs = raw['jobs'];
    final plans = <String, JobNextPlan>{
      if (jobs is List)
        for (final item in jobs)
          if (JobNextPlan.fromMap(item) case final JobNextPlan plan)
            plan.jobId: plan,
    };
    return JobNextStepsRead(
      mode: JobNextStepMode.fromCode(raw['mode']),
      plans: plans,
    );
  }
}

/// Lo que dice el botón de un paso, con su monto cuando lo tiene.
String jobStepButtonLabel(JobStepOption option, JobNextPlan plan,
    {bool asExit = false}) {
  final step = option.step;
  if (step == JobStepCode.askChange) {
    final amount = plan.changeAmount;
    return amount == null
        ? step.label
        : '${step.label} +${jobStepMoney(amount)}';
  }
  return asExit ? step.exitLabel : step.label;
}

/// `$12.000`, sin decimales, como en el resto del taller.
String jobStepMoney(double amount) {
  final rounded = amount.round();
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${rounded < 0 ? '-' : ''}\$${buffer.toString()}';
}

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

DateTime? _time(Object? value) {
  final text = value?.toString();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}
