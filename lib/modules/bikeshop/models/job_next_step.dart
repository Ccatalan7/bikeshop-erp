import 'job_phase_facts.dart';

// El siguiente paso de un trabajo (flujo del trabajo, bloque 1,
// 20261215003000, y las fases, 20261215100000). La base dice qué sigue
// (`mechanic_job_next_steps_v1`): el primero es el paso que sigue y los
// otros, lo demás que suele hacerse desde ahí. Trae además los hechos de cada
// fase y a qué estado lleva cada paso. Cómo se ve lo arma `job_phase.dart`;
// qué hace cada paso lo decide `job_next_step_runner.dart`.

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

/// Cada paso con su código de la base y lo que dice en pantalla. El título de
/// la fase ya dice de qué se habla, así que el nombre es corto: «Armar» en
/// «Presupuesto», «Cobrar» en «Pago».
enum JobStepCode {
  diagnose('diagnose', 'Diagnosticar', JobStepEffect.moves),
  prepareQuote('prepare_quote', 'Armar', JobStepEffect.opens),
  sendQuote('send_quote', 'Enviar', JobStepEffect.messages),
  resendQuote('resend_quote', 'Reenviar', JobStepEffect.messages),

  /// Sólo de la pantalla: abre la hoja para dejar algo para después.
  adjustQuote('adjust_quote', 'Ajustar', JobStepEffect.opens),

  /// Un solo paso: cómo aprobó se elige al registrarlo.
  approve('approve', 'Registrar aprobación', JobStepEffect.approves),

  /// Sólo de la pantalla: la base no lo propone.
  undoApproval('undo_approval', 'Deshacer aprobación', JobStepEffect.approves),
  decline('decline', 'No aceptó', JobStepEffect.moves),
  release('release', 'Para retirar', JobStepEffect.moves),
  pickedUp('picked_up', 'Retiró', JobStepEffect.moves),
  toWorkshop('to_workshop', 'Pasar al taller', JobStepEffect.moves),
  start('start', 'Empezar', JobStepEffect.moves),
  missingPart('missing_part', 'Falta repuesto', JobStepEffect.moves),
  pause('pause', 'Pausar', JobStepEffect.moves),
  finish('finish', 'Terminar', JobStepEffect.moves),
  partArrived('part_arrived', 'Llegó', JobStepEffect.moves),
  continueWithout('continue_without', 'Seguir sin él', JobStepEffect.moves),
  contacted('contacted', 'Contactado', JobStepEffect.moves),
  resume('resume', 'Reanudar', JobStepEffect.moves),
  askChange('ask_change', 'Pedir aprobación', JobStepEffect.messages),
  notifyChange('notify_change', 'Notificar', JobStepEffect.messages),
  approveChange('approve_change', 'Aprobó', JobStepEffect.approves),
  backToWorkshop('back_to_workshop', 'Volver al taller', JobStepEffect.moves),
  deliver('deliver', 'Entregar', JobStepEffect.moves),
  document('document', 'Ver', JobStepEffect.opens),
  receive('receive', 'Recibir', JobStepEffect.opens),
  evaluate('evaluate', 'Evaluar', JobStepEffect.opens),
  toSale('to_sale', 'Pasar a venta', JobStepEffect.opens),
  closeQuote('close_quote', 'Cerrar', JobStepEffect.moves),
  collect('collect', 'Cobrar', JobStepEffect.opens);

  const JobStepCode(this.code, this.label, this.effect);

  final String code;
  final String label;
  final JobStepEffect effect;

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

/// El estado del taller al que lleva un paso. Viene con cada lectura, uno por
/// paso: la pantalla ofrece también los de otra fase.
class JobStepTarget {
  const JobStepTarget({required this.statusId, this.code, this.name});

  final String statusId;
  final String? code;
  final String? name;

  JobStepOption option(JobStepCode step) => JobStepOption(
        step: step,
        targetStatusId: statusId,
        targetCode: code,
        targetName: name,
      );

  static Map<JobStepCode, JobStepTarget> mapFrom(Object? raw) {
    if (raw is! Map) return const {};
    final targets = <JobStepCode, JobStepTarget>{};
    for (final entry in raw.entries) {
      final step = JobStepCode.fromCode(entry.key);
      final value = entry.value;
      if (step == null || value is! Map) continue;
      final statusId = value['status_id']?.toString().trim() ?? '';
      if (statusId.isEmpty) continue;
      targets[step] = JobStepTarget(
        statusId: statusId,
        code: value['code']?.toString(),
        name: value['name']?.toString(),
      );
    }
    return targets;
  }
}

class JobMissing {
  const JobMissing(this.code,
      {this.amount, this.name, this.id, this.count, this.linked = false});
  final String code;
  final double? amount;
  final String? name;
  final String? id;
  final int? count;
  final bool linked;

  String get label => switch (code) {
        'warranty' => 'Sin evaluar',
        'approval' => 'Falta aprobación',
        'change' => amount == null || amount == 0
            ? 'Cambio sin aprobar'
            : '${amount! > 0 ? '+' : ''}${jobStepMoney(amount!)} sin aprobar',
        'part' => (count ?? 1) > 1
            ? 'Faltan $count repuestos'
            : name ?? 'Falta repuesto',
        'amount' => 'Sin monto',
        'balance' => '${jobStepMoney(amount ?? 0)} por cobrar',
        _ => 'Revisar',
      };
}

/// Algo que el cliente aceptó por el chat y todavía no está en el trabajo
/// (20261231219000).
class JobAccepted {
  const JobAccepted({required this.id, required this.names, this.amount});

  /// La propuesta de Claude con que se agrega.
  final String id;
  final List<String> names;

  /// Cuánto suma. Nulo si no se acordó un precio.
  final double? amount;

  static JobAccepted? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final names = [
      if (raw['names'] case final List list)
        for (final name in list)
          if (name?.toString().trim() case final String text
              when text.isNotEmpty)
            text,
    ];
    if (id.isEmpty || names.isEmpty) return null;
    return JobAccepted(id: id, names: names, amount: _amount(raw['amount']));
  }
}

/// Lo que se devuelve junto con el estado al deshacer el último cambio.
enum JobUndoReturn {
  invoiceToDraft('invoice_draft', 'Factura a borrador'),
  voidsInvoice('invoice_void', 'Anula factura'),
  restoresInvoice('invoice_back', 'Repone factura'),
  approval('approval', 'Quita aprobación'),
  quote('quote', 'Reabre presupuesto'),
  warranty('warranty', 'Quita evaluación'),
  intake('intake', 'Quita recepción'),
  part('part', 'Repuesto pendiente');

  const JobUndoReturn(this.code, this.label);

  final String code;
  final String label;
}

/// El último cambio de un trabajo, mientras la base acepte deshacerlo. Viaja
/// con el plan: lo ofrece también el equipo que no hizo el cambio.
class JobMoveUndo {
  const JobMoveUndo({
    required this.transitionId,
    required this.statusId,
    required this.until,
    this.bikes = const {},
    this.returns = const [],
  });

  /// La fila del registro que se deshace.
  final String transitionId;

  /// El estado del trabajo antes del cambio.
  final String statusId;

  /// La base dice cuántos segundos quedan, no una hora: el reloj de un equipo
  /// atrasado no lo esconde antes ni lo ofrece después.
  final DateTime until;

  /// A qué estado vuelve cada bici que cambió, por su vínculo.
  final Map<String, String> bikes;
  final List<JobUndoReturn> returns;

  static JobMoveUndo? fromMap(Object? raw, {DateTime? now}) {
    if (raw is! Map) return null;
    final transitionId = raw['transition_id']?.toString().trim() ?? '';
    final statusId = raw['status_id']?.toString().trim() ?? '';
    final seconds = _amount(raw['expires_in'])?.floor() ?? 0;
    if (transitionId.isEmpty || statusId.isEmpty || seconds <= 0) return null;
    final bikes = raw['bikes'];
    final returns = raw['returns'];
    return JobMoveUndo(
      transitionId: transitionId,
      statusId: statusId,
      until: (now ?? DateTime.now()).add(Duration(seconds: seconds)),
      bikes: Map.unmodifiable({
        if (bikes is Map)
          for (final entry in bikes.entries)
            if (entry.value != null) '${entry.key}': '${entry.value}',
      }),
      returns: List.unmodifiable([
        for (final value in JobUndoReturn.values)
          if (returns is List && returns.contains(value.code)) value,
      ]),
    );
  }
}

/// Qué sigue en un trabajo, como lo leyó la base.
class JobNextPlan {
  const JobNextPlan({
    this.accepted,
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
    this.waitFromStage,
    this.facts = JobPhaseFacts.none,
    this.hasMovePlan = false,
    this.missing = const [],
    this.skipped = const [],
    this.presentedAt,
    this.changeToldAt,
    this.changeDelta,
    this.noCharge = false,
    this.warranty,
    this.warrantyEligibility,
    this.notices = false,
    this.documents = const {},
    this.bikeStatuses = const {},
    this.undo,
  });

  final String jobId;

  /// El primero es el paso que sigue; los otros, lo demás que suele hacerse
  /// desde ahí.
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

  /// Desde cuándo espera y de qué estado y etapa salió (REPUESTOS, En Pausa,
  /// Contactar).
  final DateTime? waitSince;
  final String? waitFromCode;
  final String? waitFromStage;

  /// Lo que pasó en cada paso de las tres fases, con su fecha.
  final JobPhaseFacts facts;

  // La presencia de missing distingue un plan completo (incluso sin
  // pendientes) de una lectura de un servidor anterior.
  final bool hasMovePlan;
  final List<JobMissing> missing;
  final List<JobStepCode> skipped;
  final DateTime? presentedAt;
  final DateTime? changeToldAt;
  final double? changeDelta;
  final bool noCharge;
  final String? warranty;

  /// Vigencia al registrar el reclamo, incluso si el plazo ya pasó.
  final String? warrantyEligibility;
  final bool notices;
  final Map<String, dynamic> documents;

  /// Estado por vínculo del trabajo, en el mismo orden que usa el servidor.
  final Map<String, String> bikeStatuses;

  /// Lo que el cliente aceptó por el chat y nadie agregó.
  final JobAccepted? accepted;

  /// El último cambio, si al leerlo la base todavía aceptaba deshacerlo.
  final JobMoveUndo? undo;

  JobMoveUndo? undoAt(DateTime now) =>
      undo != null && now.isBefore(undo!.until) ? undo : null;

  bool lacks(String code) => missing.any((m) => m.code == code);
  bool get offerOnly => facts.isQuotation && !facts.isInShop;
  bool get hasApproval =>
      facts.approval != null || facts.quotationStatus == 'approved';

  JobStepOption? get primary => steps.isEmpty ? null : steps.first;

  JobStepOption? optionFor(JobStepCode step) {
    for (final option in steps) {
      if (option.step == step) return option;
    }
    return null;
  }

  /// La acción dicha entera, para donde el nombre de su fase no está al lado.
  /// Nulo si el paso se dice con su nombre o con el del estado al que lleva.
  String? spelledOut(JobStepCode step) => switch (step) {
        JobStepCode.prepareQuote => 'Armar presupuesto',
        JobStepCode.askChange when hasMovePlan => 'Pedir aprobación',
        JobStepCode.approve when offerOnly => 'Registrar respuesta',
        JobStepCode.closeQuote => 'Cerrar',
        JobStepCode.partArrived when hasMovePlan => 'Llegó',
        JobStepCode.resume when hasMovePlan => 'Retomar',
        JobStepCode.contacted when hasMovePlan => 'Contactado',
        JobStepCode.sendQuote => 'Enviar presupuesto',
        JobStepCode.resendQuote => 'Reenviar presupuesto',
        JobStepCode.approveChange => 'Aprobar cambio',
        JobStepCode.pickedUp => 'Retiró sin servicio',
        _ => null,
      };

  /// El atajo de entrega sólo puede mostrar el destino y ofrecer la elección
  /// si el taller admite las dos acciones para esta misma bicicleta.
  ({JobStepOption collect, JobStepOption deliver})? get deliveryChoice {
    if (balance < 1 || facts.coveredWarranty) return null;
    final collect = optionFor(JobStepCode.collect);
    final deliver = optionFor(JobStepCode.deliver);
    if (collect == null || deliver == null || !deliver.movesStatus) return null;
    return (collect: collect, deliver: deliver);
  }

  /// Lo que entró después del sí: «Pedir aprobación +$12.000».
  double? get changeAmount {
    if (hasMovePlan) return changeDelta;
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
      waitFromStage: wait is Map ? text(wait['from_stage']) : null,
      facts: JobPhaseFacts.fromMap(raw['facts']),
      hasMovePlan: raw['missing'] is List,
      accepted: JobAccepted.fromMap(raw['accepted']),
      missing: List.unmodifiable([
        if (raw['missing'] case final List rows)
          for (final row in rows.whereType<Map>())
            if (text(row['code']) case final String code)
              JobMissing(code,
                  id: text(row['id']),
                  linked: row['linked'] == true,
                  amount: _amount(row['amount']),
                  name: text(row['name']),
                  count: _amount(row['count'])?.toInt()),
      ]),
      skipped: List.unmodifiable([
        if (raw['skipped'] case final List codes)
          for (final code in codes)
            if (JobStepCode.fromCode(code) case final JobStepCode step) step,
      ]),
      presentedAt: _time(raw['presented_at']),
      changeToldAt:
          raw['change'] is Map ? _time(raw['change']['told_at']) : null,
      changeDelta:
          raw['change'] is Map ? _amount(raw['change']['amount']) : null,
      noCharge: raw['no_charge'] == true,
      warranty: text(raw['warranty']),
      warrantyEligibility: text(raw['warranty_eligibility']),
      notices: raw['notices'] == true,
      documents:
          Map<String, dynamic>.from(raw['documents'] as Map? ?? const {}),
      bikeStatuses: Map<String, String>.unmodifiable(
          raw['bike_statuses'] as Map? ?? const {}),
      undo: JobMoveUndo.fromMap(raw['undo']),
    );
  }
}

/// Lo que devolvió `mechanic_job_next_steps_v1`: el modo, los planes y a qué
/// estado lleva cada paso.
class JobNextStepsRead {
  const JobNextStepsRead({
    required this.mode,
    required this.plans,
    this.targets = const {},
  });

  final JobNextStepMode mode;
  final Map<String, JobNextPlan> plans;
  final Map<JobStepCode, JobStepTarget> targets;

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
      targets: JobStepTarget.mapFrom(raw['targets']),
    );
  }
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

String jobDeltaLabel(double? amount) => amount == null || amount == 0
    ? 'Cambió'
    : '${amount > 0 ? '+' : ''}${jobStepMoney(amount)}';
