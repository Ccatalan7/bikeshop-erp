import '../../../shared/utils/shop_time.dart';
import '../services/job_approval_service.dart' show JobApprovalChannel;
import 'job_next_step.dart';
import 'job_phase_facts.dart';
import 'job_stage.dart';

// Las fases del trabajo (dueño, 2026-12-15: «no son sólo 5 etapas, hay
// diferentes fases… siempre desplegamos todo de una»). Tres fases con tres
// pasos cada una; la pantalla abre sólo la del trabajo. Aquí se decide qué
// está hecho, qué falta y qué se puede hacer; `job_phase_track.dart` y
// `job_phase_panel.dart` sólo lo dibujan.
//
// Los estados del taller no cambian: las cinco etapas de la base
// (`job_statuses.stage`) siguen rigiendo las reglas, y cada una cae en una
// fase.

enum JobPhase {
  reception('Recepción'),
  workshop('Taller'),
  handover('Entrega');

  const JobPhase(this.label);

  final String label;

  /// La fase de un estado. Cancelado no tiene: se llega desde cualquiera.
  static JobPhase? of(JobStage? stage, {String? statusCode}) {
    if ((statusCode ?? '').trim().toUpperCase() == 'CANCELADO') return null;
    return switch (stage) {
      JobStage.reception || JobStage.withCustomer => JobPhase.reception,
      JobStage.workshop => JobPhase.workshop,
      JobStage.readyForPickup || JobStage.closed => JobPhase.handover,
      null => null,
    };
  }
}

/// Cómo va un paso: lo dice su marca, con forma y color.
enum JobPhaseStepState {
  done,

  /// El que sigue en la fase del trabajo.
  next,

  /// En manos del cliente, o parado por un repuesto o una pausa.
  waiting,

  /// Algo que todavía requiere atención.
  missing,

  /// El movimiento omitió el paso. Nunca cuenta como hecho.
  skipped,
  pending,
}

enum JobPhaseDocument {
  intake,

  /// Las condiciones con que dejó su bici, aceptadas o por aceptar.
  reception,
  quote,
  approval,
  invoice,
  payment,
  delivery,

  /// El bodegaje, para quien decida sumarlo a la factura.
  storage,
  original
}

/// El panel entrega la elección al mismo dueño que abre la ficha o el chat.
/// Así se cierra antes de abrir el documento, también en el teléfono.
class JobDocumentOption extends JobStepOption {
  const JobDocumentOption(this.plan, this.kind, this.label,
      {this.id, this.version, this.pending = false})
      : super(step: JobStepCode.document);

  final JobNextPlan plan;
  final JobPhaseDocument kind;
  final String label;
  final String? id;
  final int? version;

  /// Todavía le falta algo: se ve marcado.
  final bool pending;
}

/// Algo que se puede hacer desde un paso.
class JobPhaseAction {
  const JobPhaseAction(this.option, {String? label}) : _label = label;

  final JobStepOption option;
  final String? _label;

  JobStepCode get step => option.step;
  String get label => _label ?? option.step.label;
}

class JobPhaseStep {
  const JobPhaseStep({
    required this.label,
    required this.state,
    this.note,
    this.action,
    this.approval,
    this.documents = const [],
  });

  final String label;
  final JobPhaseStepState state;

  /// Lo que pasó o lo que falta: «v2 · 12-12», «Esperando al cliente».
  final String? note;
  final JobPhaseAction? action;

  /// El paso se cumple registrando la aprobación: la pantalla ofrece cómo
  /// (`jobPhaseApprovalChannels`).
  final JobPhaseAction? approval;
  final List<JobDocumentOption> documents;

  bool get isDone => state == JobPhaseStepState.done;
}

class JobPhaseView {
  const JobPhaseView({
    required this.phase,
    required this.steps,
    this.extras = const [],
  });

  final JobPhase phase;

  /// Siempre tres.
  final List<JobPhaseStep> steps;

  /// Lo demás que se hace en esta fase, sin ser un paso.
  final List<JobPhaseAction> extras;
}

/// Cómo se registra una aprobación desde la pantalla, en el orden del panel.
const jobPhaseApprovalChannels = <({JobApprovalChannel channel, String label})>[
  (channel: JobApprovalChannel.inPerson, label: 'En persona'),
  (channel: JobApprovalChannel.phone, label: 'Por teléfono'),
  (channel: JobApprovalChannel.whatsappText, label: 'Por WhatsApp'),
  (channel: JobApprovalChannel.workshop, label: 'Autoriza el taller'),
];

/// El botón entre los pasos de la fase abierta.
enum JobPhaseKnob {
  /// Sin nada que hacer, o sin los datos para ofrecerlo.
  none,
  go,

  /// Le toca al cliente.
  customer,

  /// Parado por un repuesto o una pausa.
  hold,
}

/// Una fase plegada: cuánto lleva y si algo quedó pendiente en ella.
typedef JobPhaseFold = ({int done, bool alert});

/// Las fases de un trabajo, listas para dibujar.
class JobPhaseBoard {
  const JobPhaseBoard({
    required this.phase,
    required this.situation,
    required this.doneSteps,
    this.views = const [],
    this.knob = JobPhaseKnob.none,
    this.folds = const {},
    this.alert = false,
    JobPhase? opensAt,
    this.primaryStep,
    this.plan,
  }) : _opensAt = opensAt;

  /// La fase del trabajo. Nula: cancelado, o un estado sin etapa.
  final JobPhase? phase;

  /// Cómo va, en pocas palabras: «En cola», «Esperando aprobación».
  final String situation;

  /// Los tres pasos de la fase abierta, hechos o no.
  final List<bool> doneSteps;

  /// Las tres fases con sus pasos; vacía sin la lectura de la base.
  final List<JobPhaseView> views;
  final JobPhaseKnob knob;
  final Map<JobPhase, JobPhaseFold> folds;

  /// El trabajo avanzó sin su aprobación, o hay un cambio sin aprobar.
  final bool alert;
  final JobPhase? _opensAt;

  /// El paso que la base propone primero: su botón va lleno.
  final JobStepCode? primaryStep;
  final JobNextPlan? plan;

  /// La fase con que se abre: la que tiene algo pendiente o la del trabajo.
  JobPhase get opensAt => _opensAt ?? phase ?? JobPhase.reception;

  bool get hasActions => views.isNotEmpty;

  JobPhaseView view(JobPhase phase) =>
      views.firstWhere((view) => view.phase == phase);

  /// Cómo se llaman las tres etapas de la fase del trabajo. Vacía: cancelado.
  List<String> get stepLabels {
    final current = phase;
    if (current == null) return const [];
    if (views.isNotEmpty) {
      return [for (final step in view(current).steps) step.label];
    }
    return switch (current) {
      JobPhase.reception => const ['Diagnóstico', 'Presupuesto', 'Aprobación'],
      JobPhase.workshop => const ['Comenzar', 'En curso', 'Terminado'],
      JobPhase.handover => const ['Factura', 'Pago', 'Entrega'],
    };
  }

  /// Cómo va cada una de las tres. Siempre hay a lo más una «la que sigue».
  List<JobPhaseStepState> get stepStates {
    final current = phase;
    if (current != null && views.isNotEmpty) {
      return [for (final step in view(current).steps) step.state];
    }
    final next = current == null ? -1 : doneSteps.indexOf(false);
    return [
      for (var i = 0; i < 3; i++)
        doneSteps[i]
            ? JobPhaseStepState.done
            : i == next
                ? JobPhaseStepState.next
                : JobPhaseStepState.pending,
    ];
  }

  /// Sin la lectura de la base (recién abierta la pantalla, o el interruptor
  /// del taller apagado): la fase y sus pasos salen del estado, sin acciones.
  factory JobPhaseBoard.fromStatus({
    required JobStage? stage,
    required String? statusCode,
    String? statusName,
  }) {
    final code = (statusCode ?? '').trim().toUpperCase();
    final phase = JobPhase.of(stage, statusCode: code);
    final reached = switch (code) {
      'DIAGNOSTICO' => 1,
      'PRESUPUESTO' || 'ESPERANDO_APROBACION' => 2,
      'COMENZAR' || 'ESPERANDO_REPUESTOS' || 'EN_PAUSA' => 1,
      'EN_CURSO' || 'PROBADO' => 2,
      'ENTREGADO' => 3,
      _ => 0,
    };
    return JobPhaseBoard(
      phase: phase,
      situation: _situationOf(code, statusName),
      doneSteps: [for (var i = 0; i < 3; i++) i < reached],
      folds: {
        for (final other in JobPhase.values)
          if (other != phase)
            other: (
              done: phase == null ||
                      other.index > phase.index ||
                      // Se fue sin pasar por el taller.
                      (code == 'RETIRO_SIN_SERVICIO' &&
                          other == JobPhase.workshop)
                  ? 0
                  : 3,
              alert: false
            ),
      },
    );
  }

  factory JobPhaseBoard.fromPlan(
    JobNextPlan plan, {
    Map<JobStepCode, JobStepTarget> targets = const {},
    String? statusName,
  }) =>
      _JobPhaseBuilder(plan, targets, statusName).build();

  static String _situationOf(String code, String? statusName) => switch (code) {
        'PENDIENTE' => 'Pendiente',
        'DIAGNOSTICO' => 'Diagnóstico',
        'ESPERANDO_APROBACION' => 'Esperando aprobación',
        'COMENZAR' => 'En cola',
        'EN_CURSO' => 'En curso',
        'PROBADO' => 'Probada',
        'ESPERANDO_REPUESTOS' => 'Falta repuesto',
        'EN_PAUSA' => 'En pausa',
        'RETIRO_SIN_SERVICIO' => 'Sin servicio',
        'FINALIZADO' => 'Terminada',
        'ENTREGADO' => 'Entregada',
        'CANCELADO' => 'Cancelado',
        _ => statusName?.trim() ?? '',
      };
}

class _JobPhaseBuilder {
  _JobPhaseBuilder(this.plan, this.targets, this.statusName)
      : facts = plan.facts,
        code = (plan.statusCode ?? '').trim().toUpperCase();

  final JobNextPlan plan;
  final Map<JobStepCode, JobStepTarget> targets;
  final String? statusName;
  final JobPhaseFacts facts;
  final String code;

  // «Contactar» cuelga del lugar de donde salió: un llamado por una bici
  // terminada no la devuelve a recepción.
  late final JobStage? stage = JobStage.fromCode(
      code == 'CONTACTAR' ? plan.waitFromStage ?? plan.stage : plan.stage);
  late final JobPhase? phase = JobPhase.of(stage, statusCode: code);

  bool get standalone => facts.isQuotation && !facts.isInShop;
  String get quoteStatus => facts.quotationStatus ?? 'pending';
  bool get approved =>
      !facts.isQuotation || facts.approval != null || quoteStatus == 'approved';
  bool get rejected => facts.isQuotation && quoteStatus == 'rejected';
  bool get expired => facts.isQuotation && quoteStatus == 'expired';
  bool get hasAmount => plan.total >= 1;
  bool get sent => plan.quoteSentAt != null || plan.presentedAt != null;
  bool get quoteChanged {
    if (plan.hasMovePlan) return plan.changeDelta != null;
    final seen = plan.quoteTotal;
    return sent && seen != null && (plan.total - seen).abs() >= 1;
  }

  /// Lo que entró después de la aprobación, sin aprobar.
  late final double? change = plan.hasMovePlan
      ? plan.lacks('change')
          ? plan.changeDelta
          : null
      : facts.isQuotation && facts.approval != null
          ? plan.changeAmount
          : null;

  bool get withoutService => code == 'RETIRO_SIN_SERVICIO';
  bool get delivered => code == 'ENTREGADO';
  bool get onHold => code == 'ESPERANDO_REPUESTOS' || code == 'EN_PAUSA';

  /// El trabajo ya está en el taller, o terminado, y nadie anotó la
  /// aprobación.
  bool get approvalMissing =>
      plan.needsApproval &&
      !withoutService &&
      (phase == JobPhase.workshop || phase == JobPhase.handover);

  bool get paid {
    final invoice = facts.invoice;
    return invoice != null &&
        invoice.total >= 1 &&
        (plan.hasMovePlan ? invoice.paid >= invoice.total : plan.balance < 1);
  }

  /// Nada que cobrarle al cliente: garantía cubierta o un trabajo sin monto.
  bool get noCharge =>
      facts.coveredWarranty ||
      (plan.hasMovePlan
          ? plan.noCharge
          : (!hasAmount && (facts.invoice?.total ?? 0) < 1));

  JobPhaseBoard build() {
    final current = phase;
    final views = [
      for (final view in [_reception(), _workshop(), _handover()])
        plan.hasMovePlan ? _project(view) : view,
    ];
    final doneSteps = current == null
        ? const [false, false, false]
        : [
            for (final step in views[current.index].steps) step.isDone,
          ];
    final receptionAlert = approvalMissing || change != null;
    final closed = current == null || (delivered && plan.primary == null);
    return JobPhaseBoard(
      phase: current,
      situation: _situation(),
      doneSteps: doneSteps,
      views: views,
      primaryStep: plan.primary?.step,
      plan: plan.hasMovePlan ? plan : null,
      alert: receptionAlert,
      opensAt: plan.hasMovePlan
          ? (standalone ? JobPhase.reception : current)
          : receptionAlert
              ? JobPhase.reception
              : current,
      knob: closed
          ? JobPhaseKnob.none
          : onHold
              ? JobPhaseKnob.hold
              : _waitsForCustomer
                  ? JobPhaseKnob.customer
                  : JobPhaseKnob.go,
      folds: {
        for (final other in JobPhase.values)
          if (other != current)
            other: plan.hasMovePlan
                ? (
                    done:
                        views[other.index].steps.where((s) => s.isDone).length,
                    alert: other == JobPhase.reception && receptionAlert
                  )
                : switch (other) {
                    JobPhase.reception => (
                        done: current == null ? 0 : 3,
                        alert: receptionAlert
                      ),
                    JobPhase.workshop => (
                        done: current == JobPhase.handover
                            ? views[other.index]
                                .steps
                                .where((step) => step.isDone)
                                .length
                            : 0,
                        alert: false
                      ),
                    // Lo que ya se facturó o se pagó por adelantado.
                    JobPhase.handover => (
                        done: current == null
                            ? 0
                            : (facts.invoice == null ? 0 : 1) + (paid ? 1 : 0),
                        alert: false
                      ),
                  },
      },
    );
  }

  /// Un salto se lee del recibo, nunca de la posición de la bici. Un hecho
  /// posterior (p. ej. un pago en mesón) cierra únicamente ese pendiente.
  bool _skipped(JobStepCode step) =>
      plan.skipped.contains(step) &&
      switch (step) {
        JobStepCode.diagnose => facts.diagnosedAt == null,
        JobStepCode.sendQuote => !sent,
        JobStepCode.approve => !plan.hasApproval && plan.needsApproval,
        JobStepCode.toWorkshop => facts.queuedAt == null,
        JobStepCode.start => facts.startedAt == null,
        JobStepCode.finish => facts.finishedAt == null,
        JobStepCode.collect => !paid && !noCharge,
        _ => false,
      };

  static const _slots = [
    [JobStepCode.diagnose, JobStepCode.sendQuote, JobStepCode.approve],
    [JobStepCode.toWorkshop, JobStepCode.start, JobStepCode.finish],
    [null, JobStepCode.collect, JobStepCode.deliver],
  ];

  JobPhaseView _project(JobPhaseView view) {
    final reception = view.phase == JobPhase.reception;
    final sale = facts.workflowKind == 'sale';
    final warranty = facts.workflowKind == 'warranty';
    final canAct = phase != null && !sale;
    final slots = _slots[view.phase.index];
    JobPhaseStep decorate(int index) {
      final step = view.steps[index];
      final code = slots[index];
      final skip = code != null && _skipped(code);
      var state = step.state;
      var label = step.label;
      var note = step.note;
      var action = canAct ? step.action : null;
      var approval = canAct ? step.approval : null;
      if (code == JobStepCode.diagnose && warranty) {
        label = 'Garantía';
        note = switch (plan.warranty) {
          'covered' => 'Cubierta',
          'not_covered' => 'No cubierta',
          _ => 'Sin evaluar'
        };
        state = plan.lacks('warranty')
            ? JobPhaseStepState.waiting
            : JobPhaseStepState.done;
        action = canAct && plan.lacks('warranty')
            ? _plain(JobStepCode.evaluate)
            : null;
      }
      if (code == JobStepCode.approve) {
        if (plan.lacks('change')) {
          note = plan.missing.firstWhere((m) => m.code == 'change').label;
        } else if (plan.lacks('approval') && approval == null && canAct) {
          state = JobPhaseStepState.missing;
          note = 'Falta aprobación';
          approval = _plain(JobStepCode.approve);
        } else if (facts.approval?.channel == 'payment') {
          note = 'Al pagar';
        }
      }
      if (code == JobStepCode.sendQuote) {
        if (plan.primary?.step == JobStepCode.resendQuote) {
          action = _plain(JobStepCode.resendQuote);
        }
        if (plan.noCharge || plan.lacks('warranty')) {
          action = null;
          note = plan.noCharge ? 'Sin cargo' : null;
          state = JobPhaseStepState.pending;
        }
      }
      if (action?.step == JobStepCode.partArrived &&
          plan.primary?.step == JobStepCode.resume) {
        action = _plain(JobStepCode.resume, label: 'Retomar');
      }
      if (code == JobStepCode.collect &&
          plan.lacks('balance') &&
          phase != null) {
        action = _plain(JobStepCode.collect);
      }
      if (code == null && facts.invoice?.isDraft == true) {
        state = JobPhaseStepState.pending;
      }
      if (code == null && plan.lacks('amount')) note = 'Sin monto';
      if (skip && !(warranty && index == 0 && reception)) {
        state = JobPhaseStepState.skipped;
        note = 'Saltado';
      }
      return JobPhaseStep(
        label: label,
        state: state,
        note: note,
        action: action,
        approval: approval,
        documents: _documents(view.phase, index).toList(growable: false),
      );
    }

    final steps = [for (var i = 0; i < 3; i++) decorate(i)];
    final extras = [
      if (canAct)
        for (final extra in view.extras)
          if (extra.step != JobStepCode.notifyChange &&
              !(extra.step == JobStepCode.askChange &&
                  plan.changeToldAt != null) &&
              !steps.any((s) => s.action?.step == extra.step))
            extra,
      if (reception && plan.optionFor(JobStepCode.toSale) != null)
        _plain(JobStepCode.toSale),
    ];
    return JobPhaseView(phase: view.phase, steps: steps, extras: extras);
  }

  /// Sólo se anuncian adjuntos con identidad propia. El contenido completo
  /// de una versión se lee al abrirla, no por cada trabajo de la tabla.
  Iterable<JobDocumentOption> _documents(JobPhase phase, int index) sync* {
    final links = plan.documents;
    if (links.isEmpty) return;
    String? id(Object? raw) => raw is String && raw.isNotEmpty ? raw : null;
    switch ((phase, index)) {
      case (JobPhase.reception, 0):
        if (facts.isInShop && facts.receivedAt != null) {
          yield switch (facts.reception) {
            null => JobDocumentOption(
                plan, JobPhaseDocument.intake, 'Orden de ingreso'),
            JobPhaseReception(isAccepted: true) => JobDocumentOption(
                plan, JobPhaseDocument.reception, 'Recepción aceptada'),
            _ => JobDocumentOption(
                plan, JobPhaseDocument.reception, 'Recepción sin aceptar',
                pending: true),
          };
        }
        if (id(links['warranty_source_job_id']) case final String original) {
          yield JobDocumentOption(
              plan, JobPhaseDocument.original, 'Trabajo original',
              id: original);
        }
      case (JobPhase.reception, 1):
        if (links['quotes'] case final List quotes) {
          for (final q in quotes.whereType<Map>()) {
            final version = int.tryParse('${q['version']}');
            final total = double.tryParse('${q['total']}');
            final key = id(q['id']);
            if (key == null || version == null || total == null) continue;
            yield JobDocumentOption(plan, JobPhaseDocument.quote,
                'PDF v$version · ${jobStepMoney(total)}',
                id: key, version: version);
          }
        }
      case (JobPhase.reception, 2):
        if (facts.approval case final JobPhaseApproval approval) {
          yield JobDocumentOption(
              plan,
              JobPhaseDocument.approval,
              approval.channel == 'workshop'
                  ? 'Autorizó el taller'
                  : 'Ver autorización',
              id: approval.id);
        }
      case (JobPhase.handover, 0):
        if (id(plan.invoiceId) case final String invoice) {
          yield JobDocumentOption(plan, JobPhaseDocument.invoice, 'Ver factura',
              id: invoice);
        }
      case (JobPhase.handover, 1):
        if (links['payments'] case final List receipts) {
          for (final r in receipts.whereType<Map>()) {
            final total = double.tryParse('${r['amount']}');
            final key = id(r['id']);
            if (key == null || total == null) continue;
            yield JobDocumentOption(plan, JobPhaseDocument.payment,
                'Recibo · ${jobStepMoney(total)}',
                id: key);
          }
        }
      case (JobPhase.handover, 2):
        // Nunca se cobra solo: quien entrega lo suma a la factura, o no.
        if (facts.storage case final storage?
            when storage.charges && facts.deliveredAt == null) {
          if (id(plan.invoiceId) case final String invoice) {
            yield JobDocumentOption(
                plan, JobPhaseDocument.storage, 'Agregar a la factura',
                id: invoice);
          }
        }
        // Como en DeliveryDocumentPolicy, la primera entrega conserva
        // su comprobante, incluso si el trabajo volvió al taller.
        if (facts.workflowKind != 'sale' &&
            facts.isInShop &&
            (facts.deliveredAt != null ||
                id(links['first_delivered_at']) != null)) {
          yield JobDocumentOption(
              plan, JobPhaseDocument.delivery, 'Comprobante y garantía',
              id: id(links['customer_id']));
        }
    }
  }

  bool get _waitsForCustomer =>
      phase == JobPhase.reception &&
      plan.needsApproval &&
      sent &&
      !quoteChanged &&
      !expired;

  String _situation() {
    if (phase == JobPhase.reception) {
      if (rejected) return 'No aceptó';
      if (expired) return 'Presupuesto vencido';
      if (code == 'CONTACTAR') return 'Contactar';
      if (_waitsForCustomer) return 'Esperando aprobación';
      if (hasAmount && plan.needsApproval) {
        return plan.canMessage && (!sent || quoteChanged)
            ? 'Por enviar'
            : 'Por aprobar';
      }
      if (plan.primary?.step == JobStepCode.receive) return 'Por recibir';
      if (plan.lacks('warranty')) return 'Sin evaluar';
      if (hasAmount && approved) return 'Por comenzar';
    }
    if (phase == JobPhase.handover) {
      if (withoutService) return 'Sin servicio';
      if (code == 'CONTACTAR') return 'Contactar';
      if (!noCharge && !paid && plan.balance >= 1) return 'Por cobrar';
      return delivered ? 'Entregada' : 'Por entregar';
    }
    return JobPhaseBoard._situationOf(code, statusName);
  }

  /// Un paso con su estado: el que propuso la base para este trabajo, o el
  /// del catálogo del taller.
  JobPhaseAction? _action(JobStepCode step, {String? label}) {
    final option = plan.optionFor(step) ?? targets[step]?.option(step);
    return option == null ? null : JobPhaseAction(option, label: label);
  }

  /// Un paso que no lleva a un estado: abre algo, le escribe al cliente o
  /// anota la aprobación.
  JobPhaseAction _plain(JobStepCode step, {String? label}) => JobPhaseAction(
        plan.optionFor(step) ?? JobStepOption(step: step),
        label: label,
      );

  JobPhaseStepState _stateOf({
    required bool done,
    required bool isNext,
  }) =>
      done
          ? JobPhaseStepState.done
          : isNext
              ? JobPhaseStepState.next
              : JobPhaseStepState.pending;

  JobPhaseView _reception() {
    final here = phase == JobPhase.reception;
    final diagnosed = standalone ||
        hasAmount ||
        facts.diagnosedAt != null ||
        (!here && !withoutService) ||
        code == 'DIAGNOSTICO';
    final pendingQuote = facts.isQuotation && quoteStatus == 'pending';
    final open = pendingQuote && hasAmount && !approved;

    final approvalStep = _approvalStep(here: here, open: open);
    final quoteAction = !hasAmount
        ? rejected || phase == null || delivered
            ? null
            : _plain(JobStepCode.prepareQuote)
        : open && plan.canMessage && !sent
            ? _plain(JobStepCode.sendQuote)
            : open && plan.canMessage && quoteChanged
                ? _plain(JobStepCode.resendQuote)
                : null;
    return JobPhaseView(
      phase: JobPhase.reception,
      steps: [
        JobPhaseStep(
          label: standalone ? 'Solicitud' : 'Diagnóstico',
          state: _stateOf(done: diagnosed, isNext: here),
          note: _day(standalone ? facts.receivedAt : facts.diagnosedAt),
          action: diagnosed ? null : _action(JobStepCode.diagnose),
        ),
        JobPhaseStep(
          label: 'Presupuesto',
          state: _stateOf(done: hasAmount, isNext: here && diagnosed),
          // Con su botón al lado sólo cabe el monto.
          note: !hasAmount
              ? null
              : quoteAction != null
                  ? jobStepMoney(plan.total)
                  : _quoteNote(),
          action: quoteAction,
        ),
        approvalStep,
      ],
      extras: [
        if (change != null && plan.canMessage) ...[
          _plain(JobStepCode.askChange),
          _plain(JobStepCode.notifyChange),
        ],
        if (open && sent && plan.canMessage && !quoteChanged)
          _plain(JobStepCode.resendQuote),
        // El cliente ya lo vio, o se lo dijeron en persona: dejar algo para
        // después.
        if (open && (sent || !plan.canMessage)) _plain(JobStepCode.adjustQuote),
        if ((open || (expired && hasAmount)) &&
            (here || phase == JobPhase.workshop))
          if (_action(JobStepCode.decline) case final JobPhaseAction decline)
            decline,
        if (facts.approval != null && phase != null && !delivered)
          _plain(JobStepCode.undoApproval),
        if (here) ..._contacted(),
      ],
    );
  }

  JobPhaseStep _approvalStep({required bool here, required bool open}) {
    final approval = facts.approval;
    final pendingChange = change;
    if (pendingChange != null) {
      return JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.missing,
        note: '+${jobStepMoney(pendingChange)} sin aprobar',
        approval: _plain(JobStepCode.approveChange),
      );
    }
    if (approval != null) {
      final channel = JobApprovalChannel.fromCode(approval.channel);
      return JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.done,
        note: _join([
          channel == JobApprovalChannel.workshop
              ? 'Autorizó el taller'
              : channel?.shortLabel ?? approval.channel,
          _day(approval.at),
        ]),
      );
    }
    if (!facts.isQuotation) {
      return const JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.done,
        note: 'No requiere',
      );
    }
    if (quoteStatus == 'approved') {
      return const JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.done,
      );
    }
    if (rejected) {
      return JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.missing,
        note: 'No aceptó',
        action: here && facts.isInShop ? _action(JobStepCode.release) : null,
      );
    }
    if (!hasAmount) {
      return const JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.pending,
      );
    }
    final approve = JobPhaseAction(
      plan.optionFor(JobStepCode.approve) ??
          const JobStepOption(step: JobStepCode.approve),
    );
    if (expired) {
      return JobPhaseStep(
        label: 'Aprobación',
        state: JobPhaseStepState.waiting,
        note: 'Presupuesto vencido',
        approval: approve,
      );
    }
    return JobPhaseStep(
      label: 'Aprobación',
      state: approvalMissing
          ? JobPhaseStepState.missing
          : _waitsForCustomer
              ? JobPhaseStepState.waiting
              : JobPhaseStepState.next,
      note: approvalMissing
          ? 'Falta registrarla'
          : _waitsForCustomer
              ? 'Esperando al cliente'
              : null,
      approval: approve,
    );
  }

  JobPhaseView _workshop() {
    final here = phase == JobPhase.workshop;
    final past = phase == JobPhase.handover;
    final before = phase == JobPhase.reception && facts.isInShop && !rejected;
    // Parado, la base dice de dónde salió.
    final origin = (plan.waitFromCode ?? '').toUpperCase();
    final at = onHold ? origin : code;
    final running = here && (at == 'EN_CURSO' || at == 'PROBADO');
    final holdStep = !here || !onHold ? null : (running ? 1 : 0);
    final holdNote = !onHold
        ? null
        : code == 'EN_PAUSA'
            ? _join(['En pausa', _day(plan.waitSince)])
            : 'Falta repuesto';
    final holdAction = !onHold
        ? null
        : code == 'EN_PAUSA'
            ? _action(JobStepCode.resume)
            : _action(JobStepCode.partArrived);
    // Se puede ir sin servicio desde cualquier parte: ahí cuenta sólo lo que
    // alcanzó a pasar.
    final queued = here ||
        (withoutService ? (facts.queuedAt ?? facts.startedAt) != null : past);
    final started =
        running || (withoutService ? facts.startedAt != null : past);
    final finished = past && !withoutService;
    return JobPhaseView(
      phase: JobPhase.workshop,
      steps: [
        JobPhaseStep(
          label: 'Comenzar',
          state: holdStep == 0
              ? JobPhaseStepState.waiting
              : _stateOf(done: queued, isNext: false),
          note: holdStep == 0
              ? holdNote
              : queued
                  ? _day(facts.queuedAt)
                  : null,
          action: holdStep == 0
              ? holdAction
              : before
                  ? _action(JobStepCode.toWorkshop)
                  : null,
        ),
        JobPhaseStep(
          label: 'En curso',
          state: holdStep == 1
              ? JobPhaseStepState.waiting
              : _stateOf(done: started, isNext: here && holdStep == null),
          note: holdStep == 1
              ? holdNote
              : started
                  ? _day(facts.startedAt)
                  : null,
          action: holdStep == 1
              ? holdAction
              : !started && holdStep == null && (here || before)
                  ? _action(JobStepCode.start)
                  : null,
        ),
        JobPhaseStep(
          label: 'Terminado',
          state: _stateOf(
              done: finished, isNext: here && running && holdStep == null),
          note: finished ? _day(facts.finishedAt) : null,
          action: here || before ? _action(JobStepCode.finish) : null,
        ),
      ],
      extras: [
        if (here && code == 'ESPERANDO_REPUESTOS')
          if (_action(JobStepCode.continueWithout)
              case final JobPhaseAction without)
            without,
        if (here && !onHold)
          for (final step in [JobStepCode.missingPart, JobStepCode.pause])
            if (_action(step) case final JobPhaseAction action) action,
        if (here) ..._contacted(),
        ..._backToWorkshop(),
      ],
    );
  }

  JobPhaseView _handover() {
    final here = phase == JobPhase.handover;
    final invoice = facts.invoice;
    final free = noCharge || withoutService;
    final billed = invoice != null || (here && free);
    final settled = paid || (here && free);
    final canServe = facts.isInShop && !rejected && phase != null;
    final balance = plan.balance >= 1 ? plan.balance : plan.total;
    final partial = invoice != null && invoice.paid >= 1 && !paid;
    return JobPhaseView(
      phase: JobPhase.handover,
      steps: [
        JobPhaseStep(
          label: 'Factura',
          state: _stateOf(done: billed, isNext: here),
          note: invoice != null
              ? _join([
                  invoice.number,
                  if (invoice.isDraft) 'borrador',
                ])
              : facts.coveredWarranty
                  ? 'Garantía'
                  : here && free
                      ? 'Sin cobro'
                      : here
                          ? approvalMissing
                              ? 'Al registrar la aprobación'
                              : 'Sin factura'
                          : canServe && hasAmount
                              ? 'Al terminar'
                              : null,
        ),
        JobPhaseStep(
          label: 'Pago',
          state: _stateOf(done: settled, isNext: here && billed),
          note: paid
              ? _join([jobStepMoney(invoice!.total), _day(invoice.paidAt)])
              : free || !hasAmount
                  ? null
                  : partial
                      ? 'Saldo ${jobStepMoney(balance)}'
                      : jobStepMoney(balance),
          action: settled || free || !hasAmount || rejected || phase == null
              ? null
              : _plain(JobStepCode.collect),
        ),
        JobPhaseStep(
          label: 'Entrega',
          state: _stateOf(done: delivered, isNext: here && settled),
          note: delivered ? _day(facts.deliveredAt) : _storageNote(),
          action: delivered
              ? null
              : withoutService
                  ? _action(JobStepCode.pickedUp)
                  : canServe
                      ? _action(JobStepCode.deliver)
                      : null,
        ),
      ],
      extras: [
        if (here) ..._contacted(),
        ..._backToWorkshop(),
      ],
    );
  }

  List<JobPhaseAction> _contacted() => [
        if (code == 'CONTACTAR')
          if (_action(JobStepCode.contacted)
              case final JobPhaseAction contacted)
            contacted,
      ];

  List<JobPhaseAction> _backToWorkshop() => [
        if (phase == JobPhase.handover && !delivered)
          if (_action(JobStepCode.backToWorkshop)
              case final JobPhaseAction back)
            back,
      ];

  /// «Sin costo hasta el 12-01», «Bodegaje $4.000 · 4 días».
  String? _storageNote() {
    final storage = facts.storage;
    if (storage == null || !facts.isInShop) return null;
    if (!storage.charges) return 'Sin costo hasta el ${storage.freeUntil}';
    return 'Bodegaje ${jobStepMoney(storage.amount)} · '
        '${storage.days} ${storage.days == 1 ? 'día' : 'días'}';
  }

  /// «$110.000 · v2 · 12-12», «$47.000 · enviado 14-12».
  String? _quoteNote() {
    final version = facts.quoteVersion ?? 0;
    if (plan.presentedAt case final DateTime presented) {
      if (plan.quoteSentAt == null || presented.isAfter(plan.quoteSentAt!)) {
        return _join(
            [jobStepMoney(plan.total), 'presentado ${_day(presented)}']);
      }
    }
    final day = _day(plan.quoteSentAt);
    return _join([
      jobStepMoney(plan.total),
      if (sent && version > 1) ...['v$version', day],
      if (sent && version <= 1) 'enviado $day',
    ]);
  }

  static String? _join(List<String?> parts) {
    final shown = [
      for (final part in parts)
        if (part != null && part.isNotEmpty) part,
    ];
    return shown.isEmpty ? null : shown.join(' · ');
  }

  /// «12-12», en la hora del taller.
  static String? _day(DateTime? at) {
    if (at == null) return null;
    final local = shopTime(at);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}-${two(local.month)}';
  }
}
