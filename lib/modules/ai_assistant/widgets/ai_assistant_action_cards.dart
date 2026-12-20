import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/whatsapp_outgoing_preview.dart';
import '../../bikeshop/models/job_next_step.dart';
import '../../bikeshop/services/job_next_step_service.dart';
import '../../bikeshop/widgets/job_next_step_runner.dart';
import '../../purchases/widgets/stock_controls.dart' show StockQuietButton;
import '../models/agent_today_copy.dart' show agentTodayStepLabel;
import '../models/ai_assistant_destination.dart';
import '../models/ai_assistant_turn_contracts.dart';
import 'ai_assistant_answer_pieces.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

/// Lo que acompaña a una respuesta del asistente (2026-12-16): los registros
/// que nombra, un renglón cada uno, y lo que espera un sí.
///
/// Un trabajo lleva el botón del paso que sigue, el mismo de la tabla y de
/// «Hoy». Lo que se propone (una tarea, una línea, un diagnóstico, un reporte)
/// nunca corre solo: lo confirma su botón.
class AIAssistantActionCards extends StatelessWidget {
  const AIAssistantActionCards({
    super.key,
    required this.cards,
    required this.latest,
    required this.onCard,
    required this.canResolveApproval,
    required this.approvalInFlightId,
    required this.approvalDecisionInFlight,
    required this.approvalErrorFor,
    required this.onApproval,
    required this.onOption,
    required this.onOptionPreview,
  });

  final List<AIAssistantActionCard> cards;

  /// Bajo la última respuesta: los pasos y las continuaciones se tocan.
  final bool latest;
  final void Function(AIAssistantActionCard card) onCard;
  final bool Function(AIAssistantActionCard card) canResolveApproval;
  final String? approvalInFlightId;
  final AIAssistantApprovalDecision? approvalDecisionInFlight;
  final String? Function(String approvalId) approvalErrorFor;
  final Future<void> Function(
    AIAssistantActionCard card,
    AIAssistantApprovalDecision decision,
  ) onApproval;
  final void Function(AIAssistantActionCard card, AIAssistantCardOption option)
      onOption;

  /// El texto EXACTO que se enviará, resuelto como lo resuelve el envío.
  final Future<String?> Function(
    AIAssistantActionCard card,
    AIAssistantCardOption option,
  ) onOptionPreview;

  /// Las plantillas se eligen sólo bajo la última respuesta: más arriba, la
  /// tarjeta abre el chat y ahí se ve qué pasó desde entonces.
  bool _offersTemplates(AIAssistantActionCard card) =>
      latest &&
      card.optionKind == 'whatsapp_template' &&
      card.options.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    // Los registros seguidos van en un solo recuadro; lo que se decide, en el
    // suyo.
    final groups = <List<AIAssistantActionCard>>[];
    // Lo que espera un sí va primero: es por lo que se preguntó.
    for (final card in <AIAssistantActionCard>[
      ...cards.where((card) => card.approvalRef != null),
      ...cards.where((card) => card.approvalRef == null),
    ]) {
      final alone = card.approvalRef != null || _offersTemplates(card);
      final previous = groups.lastOrNull?.first;
      final joins = !alone &&
          previous != null &&
          previous.approvalRef == null &&
          !_offersTemplates(previous);
      joins ? groups.last.add(card) : groups.add([card]);
    }
    final followUps = <(AIAssistantActionCard, AIAssistantCardOption)>[
      if (latest)
        for (final card in cards)
          if (card.optionKind == 'follow_up')
            for (final option in card.options) (card, option),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (index, group) in groups.indexed) ...<Widget>[
          if (index > 0) const SizedBox(height: 12),
          if (group.first.approvalRef case final approval?)
            _DecisionCard(
              card: group.first,
              approval: approval,
              enabled: canResolveApproval(group.first),
              busy: approval.id == approvalInFlightId,
              decisionInFlight: approval.id == approvalInFlightId
                  ? approvalDecisionInFlight
                  : null,
              error: approvalErrorFor(approval.id),
              onDecision: (decision) => onApproval(group.first, decision),
            )
          else if (_offersTemplates(group.first))
            _TemplatesCard(
              card: group.first,
              onSend: (option) => onOption(group.first, option),
              onPreview: (option) => onOptionPreview(group.first, option),
            )
          else
            _RecordsCard(cards: group, latest: latest, onCard: onCard),
        ],
        if (followUps.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          AIAssistantOptionChips(
            labels: <String>[for (final (_, option) in followUps) option.label],
            onPick: (label) {
              final (card, option) =
                  followUps.firstWhere((one) => one.$2.label == label);
              onOption(card, option);
            },
          ),
        ],
      ],
    );
  }
}

/// Los registros que la respuesta nombra.
class _RecordsCard extends StatefulWidget {
  const _RecordsCard({
    required this.cards,
    required this.latest,
    required this.onCard,
  });

  final List<AIAssistantActionCard> cards;
  final bool latest;
  final void Function(AIAssistantActionCard card) onCard;

  @override
  State<_RecordsCard> createState() => _RecordsCardState();
}

class _RecordsCardState extends State<_RecordsCard> {
  @override
  void initState() {
    super.initState();
    final jobs = <String>[
      for (final card in widget.cards)
        if (_jobIdOf(card) case final String id) id,
    ];
    if (widget.latest && jobs.isNotEmpty) {
      unawaited(JobNextStepService.shared.loadJobs(jobs));
    }
  }

  static String? _jobIdOf(AIAssistantActionCard card) {
    final ref = card.entityRef;
    return ref?.kind == AIAssistantEntityKind.workshopJob &&
            card.destination == AIAssistantDestination.workshopJobs
        ? ref!.id
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: VinabikeThemeRoles.of(context).hairline);
    return AISurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (index, card) in widget.cards.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: index > 0 ? Border(top: line) : null,
              ),
              child: _RecordRow(
                card: card,
                jobId: widget.latest ? _jobIdOf(card) : null,
                onTap: () => widget.onCard(card),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.card, required this.onTap, this.jobId});

  final AIAssistantActionCard card;
  final VoidCallback onTap;

  /// El trabajo, cuando se puede dar su siguiente paso desde aquí.
  final String? jobId;

  /// De qué es el paso, cuando su botón no alcanza a decirlo.
  static String? _about(JobStepCode? step) => switch (step) {
        JobStepCode.sendQuote => 'presupuesto por enviar',
        JobStepCode.resendQuote => 'presupuesto por reenviar',
        JobStepCode.partArrived => 'espera un repuesto',
        _ => null,
      };

  @override
  Widget build(BuildContext context) => jobId == null
      ? _row(context)
      : ListenableBuilder(
          listenable: JobNextStepService.shared,
          builder: (context, _) => _row(
            context,
            about: _about(
              JobNextStepService.shared.planFor(jobId!)?.primary?.step,
            ),
          ),
        );

  Widget _row(BuildContext context, {String? about}) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final details = <String>[
      if ((card.subtitle ?? '').isNotEmpty) card.subtitle!,
      ...card.chips,
      if (about != null) about,
    ].join(' · ');
    final description = (card.description ?? '').trim();
    final quiet = TextStyle(
      fontSize: 12.8,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    final step = jobId == null
        ? null
        : _JobStepButton(jobId: jobId!, jobNumber: card.title);
    return Semantics(
      // Un nodo propio: con un solo registro, se fundía con el texto de la
      // respuesta.
      container: true,
      button: true,
      label: '${card.ctaLabel}: ${card.title}',
      value: details.isEmpty ? null : details,
      child: InkWell(
        // Dos registros de la misma clase pueden venir en una respuesta.
        key: ValueKey<String>(
          'ai-action-card-${card.kind}-${card.destination.name}',
        ),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AISurface.inset,
            vertical: touch ? 12 : 10,
          ),
          child: Row(
            children: <Widget>[
              Icon(_iconFor(card), size: 19, color: scheme.onSurfaceVariant),
              const SizedBox(width: 13),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: touch ? 15 : 14.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (details.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          details,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: quiet,
                        ),
                      ],
                      if (description.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: quiet,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (step != null)
                step
              else
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconFor(AIAssistantActionCard card) => switch (card.kind) {
        'customer' => Icons.person_outline,
        'customer_contact' || 'conversation' => Icons.chat_bubble_outline,
        'job' => Icons.pedal_bike_outlined,
        'sales_invoice' => Icons.receipt_long_outlined,
        'purchase_invoice' => Icons.inventory_outlined,
        'inventory' => Icons.inventory_2_outlined,
        'task' => Icons.check_circle_outline,
        'supplier' => Icons.local_shipping_outlined,
        'expense' => Icons.receipt_outlined,
        'stock_event' => Icons.event_outlined,
        'problem_report' => Icons.flag_outlined,
        _ => Icons.link,
      };
}

/// El paso que sigue en un trabajo, leído al mostrarse. Sin plan (o con el
/// trabajo cerrado) queda la flecha de siempre.
class _JobStepButton extends StatefulWidget {
  const _JobStepButton({required this.jobId, required this.jobNumber});

  final String jobId;
  final String jobNumber;

  @override
  State<_JobStepButton> createState() => _JobStepButtonState();
}

class _JobStepButtonState extends State<_JobStepButton> {
  bool _busy = false;

  Future<void> _run(BuildContext anchor, JobNextPlan plan) async {
    final option = plan.primary;
    if (option == null || _busy) return;
    final workspaces = context.read<WorkspaceManager>();
    setState(() => _busy = true);
    try {
      await runJobNextStep(
        context,
        jobId: widget.jobId,
        jobNumber: widget.jobNumber,
        plan: plan,
        option: option,
        navigate: (route) {
          // Cobrar o presupuestar abren su página: el botón queda libre.
          if (mounted) setState(() => _busy = false);
          return workspaces.pushActiveWorkspace<Object?>(route);
        },
        anchorContext: anchor,
        onChanged: () => unawaited(
          JobNextStepService.shared.loadJobs(<String>[widget.jobId]),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return ListenableBuilder(
      listenable: JobNextStepService.shared,
      builder: (context, _) {
        final plan = JobNextStepService.shared.planFor(widget.jobId);
        final step = plan?.primary?.step;
        if (plan == null || step == null) {
          return Icon(
            Icons.chevron_right,
            size: 20,
            color: scheme.onSurfaceVariant,
          );
        }
        final label = agentTodayStepLabel(step);
        return Builder(
          builder: (anchor) => AIRowButton(
            key: ValueKey<String>('ai-job-step-${widget.jobId}'),
            label: label,
            semanticLabel: '${_spoken(step)}: ${widget.jobNumber}',
            busy: _busy,
            touch: touch,
            width: AIRowButton.columnWidth,
            onPressed: () => unawaited(_run(anchor, plan)),
          ),
        );
      },
    );
  }

  /// El paso entero, para quien lo escucha sin ver la fila.
  static String _spoken(JobStepCode step) => switch (step) {
        JobStepCode.sendQuote => 'Enviar presupuesto',
        JobStepCode.resendQuote => 'Reenviar presupuesto',
        JobStepCode.partArrived => 'Llegó el repuesto',
        _ => agentTodayStepLabel(step),
      };
}

/// Lo que espera un sí: qué es, lo que va a quedar y sus dos botones.
class _DecisionCard extends StatelessWidget {
  const _DecisionCard({
    required this.card,
    required this.approval,
    required this.enabled,
    required this.busy,
    required this.decisionInFlight,
    required this.error,
    required this.onDecision,
  });

  final AIAssistantActionCard card;
  final AIAssistantApprovalRef approval;
  final bool enabled;
  final bool busy;
  final AIAssistantApprovalDecision? decisionInFlight;
  final String? error;
  final Future<void> Function(AIAssistantApprovalDecision decision) onDecision;

  bool get _report =>
      approval.action == AIAssistantApprovalAction.createProblemReport;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pending = approval.state == AIAssistantApprovalState.pending;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    final description = (card.description ?? '').trim();
    final subtitle = (card.subtitle ?? '').trim();
    // Lo que ya dice el subtítulo no se repite, ni que hay que confirmarla.
    final extras = <String>[
      for (final chip in card.chips)
        if (chip != 'Requiere confirmación' &&
            !subtitle.toLowerCase().contains(chip.toLowerCase()))
          chip,
    ];
    final facts = <String>[
      if (subtitle.isNotEmpty) subtitle,
      if (!_report) ...extras,
    ].join(' · ');
    return KeyedSubtree(
      key: ValueKey<String>(
        _report
            ? 'ai-problem-report-preview-${approval.id}'
            : 'ai-action-card-${card.kind}-${card.destination.name}'
                '-${approval.id}',
      ),
      child: AISurface(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(card.eyebrow ?? 'Por confirmar', style: quiet),
                ),
                const SizedBox(width: 10),
                _ApprovalState(approval: approval, style: quiet),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              _report && description.isNotEmpty ? description : card.title,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                fontWeight: _report ? FontWeight.w600 : FontWeight.w700,
                letterSpacing: -0.15,
                color: scheme.onSurface,
              ),
            ),
            if (facts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 3),
              Text(facts, style: quiet),
            ],
            if (!_report && description.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                description,
                style: quiet.copyWith(color: scheme.onSurface),
              ),
            ],
            if (_report)
              for (final line in card.chips)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.check,
                          size: 16,
                          color: VinabikeThemeRoles.of(context).success.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          line,
                          style: quiet.copyWith(color: scheme.onSurface),
                        ),
                      ),
                    ],
                  ),
                ),
            if ((error ?? '').isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                error!,
                key: ValueKey<String>('ai-approval-${approval.id}-error'),
                style: quiet.copyWith(color: scheme.error),
              ),
            ],
            if (pending) ...<Widget>[
              const SizedBox(height: 13),
              _buttons(context),
              if (_report) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  'Al confirmar, Claude lo revisa y te responde aquí.',
                  style: quiet,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buttons(BuildContext context) {
    final approving =
        busy && decisionInFlight == AIAssistantApprovalDecision.approve;
    final discarding =
        busy && decisionInFlight == AIAssistantApprovalDecision.discard;
    final (approve, working) = switch (approval.action) {
      AIAssistantApprovalAction.createTask => ('Crear tarea', 'Creando…'),
      AIAssistantApprovalAction.updateDiagnosis => (
          'Actualizar diagnóstico',
          'Actualizando…',
        ),
      AIAssistantApprovalAction.addWorkshopItem => (
          'Agregar al trabajo',
          'Agregando…',
        ),
      AIAssistantApprovalAction.createStockEvent => (
          'Guardar evento',
          'Guardando…',
        ),
      AIAssistantApprovalAction.createProblemReport => (
          'Sí, ese es el problema',
          'Creando el reporte…',
        ),
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        VbButton(
          key: ValueKey<String>('ai-approval-${approval.id}-approve'),
          label: approving ? working : approve,
          busy: approving,
          onPressed: enabled
              ? () => unawaited(onDecision(AIAssistantApprovalDecision.approve))
              : null,
        ),
        StockQuietButton(
          key: ValueKey<String>('ai-approval-${approval.id}-discard'),
          label: discarding
              ? (_report ? 'Un momento…' : 'Descartando…')
              : (_report ? 'No, falta algo' : 'Descartar'),
          touch: MediaQuery.sizeOf(context).width < 900,
          onPressed: enabled
              ? () => unawaited(onDecision(AIAssistantApprovalDecision.discard))
              : null,
        ),
      ],
    );
  }
}

class _ApprovalState extends StatelessWidget {
  const _ApprovalState({required this.approval, required this.style});

  final AIAssistantApprovalRef approval;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final done = approval.state == AIAssistantApprovalState.approved;
    final label = switch (approval.state) {
      AIAssistantApprovalState.pending =>
        _approvalCountdownLabel(approval.expiresAt),
      AIAssistantApprovalState.approved => switch (approval.action) {
          AIAssistantApprovalAction.createTask => 'Tarea creada',
          AIAssistantApprovalAction.updateDiagnosis =>
            'Diagnóstico actualizado',
          AIAssistantApprovalAction.addWorkshopItem => 'Línea agregada',
          AIAssistantApprovalAction.createStockEvent => 'Evento guardado',
          AIAssistantApprovalAction.createProblemReport => 'Reporte creado',
        },
      AIAssistantApprovalState.discarded =>
        approval.action == AIAssistantApprovalAction.createProblemReport
            ? 'Seguimos conversando'
            : 'Propuesta descartada',
      AIAssistantApprovalState.expired => 'Propuesta vencida',
    };
    return Row(
      key: ValueKey<String>('ai-approval-${approval.id}-status'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (done) ...<Widget>[
          Icon(
            Icons.check,
            size: 16,
            color: VinabikeThemeRoles.of(context).success.accent,
          ),
          const SizedBox(width: 5),
        ],
        Text(label, style: style),
      ],
    );
  }
}

/// Cuánto le queda a la PROPUESTA, no a lo que propone.
///
/// Una cuenta regresiva no necesita zona horaria ni fecha, y por eso no puede
/// confundirse con la fecha de vencimiento de la tarea que está al lado.
String _approvalCountdownLabel(DateTime value) {
  final left = value.toUtc().difference(DateTime.now().toUtc());
  if (left.isNegative) return 'Propuesta vencida';
  final minutes = left.inMinutes;
  if (minutes < 1) return 'Vale menos de 1 min';
  if (minutes < 60) return 'Vale $minutes min';
  final hours = left.inHours;
  return 'Vale $hours ${hours == 1 ? 'hora' : 'horas'}';
}

/// Fuera de las 24 horas sólo se puede mandar una plantilla. Elegir una no la
/// envía: la abre como le va a llegar al cliente, y ahí se manda.
class _TemplatesCard extends StatefulWidget {
  const _TemplatesCard({
    required this.card,
    required this.onSend,
    required this.onPreview,
  });

  final AIAssistantActionCard card;
  final ValueChanged<AIAssistantCardOption> onSend;
  final Future<String?> Function(AIAssistantCardOption option) onPreview;

  @override
  State<_TemplatesCard> createState() => _TemplatesCardState();
}

class _TemplatesCardState extends State<_TemplatesCard> {
  AIAssistantCardOption? _open;
  String? _text;

  Future<void> _toggle(AIAssistantCardOption option) async {
    if (_open?.id == option.id) return _close();
    setState(() {
      _open = option;
      _text = null;
    });
    final text = await widget.onPreview(option);
    if (!mounted || _open?.id != option.id) return;
    setState(() => _text = text ?? option.description ?? option.label);
  }

  void _close() => setState(() {
        _open = null;
        _text = null;
      });

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final line = VinabikeThemeRoles.of(context).hairline;
    return AISurface(
      key: ValueKey<String>(
        'ai-action-card-${card.kind}-${card.destination.name}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 13, AISurface.inset, 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'WhatsApp a ${card.title}',
                    style: TextStyle(
                      fontSize: 14.4,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.15,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Con plantilla',
                  style: TextStyle(
                    fontSize: 12.6,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (final option in card.options) ...<Widget>[
            Container(height: 1, color: line),
            Semantics(
              expanded: _open?.id == option.id,
              child: InkWell(
                // Dos clientes en el mismo hilo ofrecen las mismas plantillas.
                key: Key(
                  'ai-card-option-${card.kind}'
                  '-${card.entityRef?.id ?? card.title}-${option.id}',
                ),
                onTap: () => unawaited(_toggle(option)),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AISurface.inset,
                    vertical: touch ? 14 : 10,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          option.label,
                          style: TextStyle(
                            fontSize: touch ? 14.4 : 13.6,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      Icon(
                        _open?.id == option.id
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_open?.id == option.id)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AISurface.inset, 0, AISurface.inset, 12),
                child: _text == null
                    ? const Center(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : WhatsAppOutgoingPreview(
                        key: const Key('ai-card-option-preview'),
                        text: _text!,
                        onCancel: _close,
                        onSend: () {
                          _close();
                          widget.onSend(option);
                        },
                      ),
              ),
          ],
        ],
      ),
    );
  }
}
