import 'dart:async';
import 'package:flutter/material.dart';
import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../services/bikeshop_service.dart' show JobStatusChange;
import '../services/job_approval_service.dart';
import '../services/job_quote_versions_service.dart';
import '../widgets/job_approval_block.dart';
import '../services/job_status_service.dart';
import '../models/bikeshop_models.dart';
import '../models/job_parts_copy.dart';
import '../models/job_next_step.dart';
import '../models/job_move.dart';
import '../models/job_stage.dart';
import '../models/job_status_phases.dart';
import '../services/job_next_step_service.dart';
import '../services/job_parts_service.dart';
import '../widgets/job_parts_panel.dart';
import '../widgets/job_phase_panel.dart' show JobPhasePanel;
import '../widgets/job_stage_move_reason_panel.dart';
import '../widgets/job_status_phase_list.dart';
import 'job_move_questions.dart';
import 'job_status_undo_snackbar.dart' show jobStatusChangeToUndo;
import '../widgets/warranty_decision_pending_notice.dart';
import '../../purchases/widgets/stock_controls.dart' show stockUrgentInk;

// El menú de estado de un trabajo, el mismo en la tabla, el formulario, el
// calendario y el chat (R-27): los estados de la fase en que va, los repuestos
// que espera (`JobPartsPanel`) y la decisión de garantía. Con el plan completo
// cada falta abre su arreglo y los destinos anuncian sus efectos. La
// tabla abre también las fases aquí, desde «Pasos del trabajo». El último
// cambio se puede deshacer desde arriba mientras la base lo acepte. La ficha
// y el chat conservan su propio acceso. Crear, editar, ordenar o borrar
// estados es de «Estados personalizados» (`/taller/estados`). Quien lo abre
// decide qué hace cada acción: el menú no guarda nada por su cuenta. Con la
// regla de las etapas encendida (`on`), volver atrás entre etapas, cancelar o
// reabrir pide antes el motivo, en el mismo menú (B4.2).

/// La tinta de la línea de un repuesto. Nula si es la de siempre.
Color? jobPartsInk(BuildContext context, JobPartsTone tone) => switch (tone) {
      JobPartsTone.plain => null,
      JobPartsTone.urgent => stockUrgentInk(context),
      JobPartsTone.good => VinabikeThemeRoles.of(context).success.accent,
    };

class JobStatusManager extends StatefulWidget {
  final MechanicJob job;
  final List<MechanicJobBike> jobBikes;
  final JobStatusService jobStatusService;

  /// El estado que se está cambiando cuando no es el del trabajo: el de una
  /// bici en un trabajo de varias.
  final String? currentStatusId;

  /// Cambia el estado. [JobStageMoveReason] viene cuando la regla de las
  /// etapas pidió el motivo; si no, es nulo.
  final Future<bool> Function(
      JobStatusCustom status, JobStageMoveReason? reason) onStatusSelected;

  /// El menú del estado de una bici en un trabajo de varias no pregunta el
  /// motivo: ese estado no es el del trabajo.
  final bool asksStageMoveReason;
  final Future<void> Function(WarrantyOutcome)? onWarrantyOutcomeSelected;
  final Future<void> Function(QuotationStatus)? onQuotationStatusSelected;

  /// La aprobación vigente del trabajo y sus acciones (B1.4).
  final JobApproval? approval;
  final ValueChanged<JobApprovalChannel>? onRegisterApproval;
  final ValueChanged<JobApproval>? onUndoApproval;
  final VoidCallback? onSendQuote;
  final bool warrantyPaymentReviewRequired;

  /// La decisión de garantía que sigue en la bandeja del equipo: se muestra
  /// como pendiente, al lado de la aplicada.
  final WarrantyOutcome? pendingWarrantyOutcome;

  /// Render as an anchored popover surface instead of a centred dialog.
  /// Set by callers that have a trigger to anchor to; see guide S-05.
  final bool asPopover;

  /// El trabajo acaba de pasar a esperar un repuesto: abre en cuál.
  final bool startsWithParts;

  /// La bicicleta desde la que se abrió, en un trabajo de varias.
  final String? jobBikeId;

  /// La tabla aporta las fases y sus acciones para el trabajo completo.
  final Widget? jobSteps;

  /// El host conserva el contexto de navegación después de cerrar el menú.
  final ValueChanged<JobStepOption>? onPlanAction;
  final Future<bool> Function(JobStatusCustom, JobMovePresenter)?
      onPlannedStatusSelected;
  final Future<bool> Function(JobStepOption, JobMovePresenter)? onPlannedAction;

  /// Deshace el último cambio, con la misma función que la franja de quien lo
  /// abre. Se ofrece mientras la base lo acepte ([JobNextPlan.undo]).
  final ValueChanged<JobStatusChange>? onUndoMove;

  /// El estado lo puso Claude, o se movió solo: quién, cuándo y con qué frase
  /// del chat. Tocarlo abre su ficha, con «Deshacer» y la historia.
  final RecordChange? movedAlone;
  final ValueChanged<RecordChange>? onMovedAlone;

  const JobStatusManager({
    super.key,
    required this.job,
    this.jobBikes = const <MechanicJobBike>[],
    required this.jobStatusService,
    this.currentStatusId,
    required this.onStatusSelected,
    this.asksStageMoveReason = true,
    this.onWarrantyOutcomeSelected,
    this.onQuotationStatusSelected,
    this.approval,
    this.onRegisterApproval,
    this.onUndoApproval,
    this.onSendQuote,
    this.warrantyPaymentReviewRequired = false,
    this.pendingWarrantyOutcome,
    this.asPopover = false,
    this.startsWithParts = false,
    this.jobBikeId,
    this.jobSteps,
    this.onPlanAction,
    this.onPlannedStatusSelected,
    this.onPlannedAction,
    this.onUndoMove,
    this.movedAlone,
    this.onMovedAlone,
  });

  @override
  State<JobStatusManager> createState() => _JobStatusManagerState();
}

class _JobStatusManagerState extends State<JobStatusManager> {
  bool _isChangingStatus = false;
  late final _prompt = JobMovePresenter(() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  });

  bool get _hasActions =>
      widget.onPlanAction != null || widget.onPlannedAction != null;

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  JobNextPlan? get _plan {
    final plan = JobNextStepService.shared.planFor(widget.job.id);
    return plan?.hasMovePlan == true ? plan : null;
  }

  // Con la lectura habilitada pero sin respuesta, runJobMove intenta
  // releer una vez y, si sigue sin plan, encola el cambio directo.
  bool get _usePresenter =>
      widget.onPlannedStatusSelected != null &&
      (_plan != null ||
          (JobNextStepService.shared.enabled &&
              JobNextStepService.shared.planFor(widget.job.id) == null));

  /// El estado elegido que espera su motivo, y la clase del cambio.
  JobStatusCustom? _reasonTarget;
  JobStageMoveKind? _reasonKind;

  /// Los repuestos en vez de los estados.
  late bool _showsParts;
  bool _showsSteps = false;

  /// Recién pasó a esperar uno: todavía se está leyendo cuál.
  late bool _partsSettling = widget.startsWithParts;

  @override
  void initState() {
    super.initState();
    // El estado de una bici en un trabajo de varias se abre a cambiarlo.
    _showsParts = widget.startsWithParts ||
        (_plan == null &&
            widget.currentStatusId == null &&
            !widget.job.isStandaloneQuotation &&
            (JobPartsService.shared.forJob(widget.job.id)?.isWaiting ?? false));
  }

  /// La clase del cambio a [status] cuando la regla de las etapas está
  /// encendida y pide motivo: volver atrás entre etapas, cancelar o reabrir.
  /// Nula si no pregunta.
  JobStageMoveKind? _moveKindNeedingReason(JobStatusCustom status) {
    if (_usePresenter || !widget.asksStageMoveReason) return null;
    final service = widget.jobStatusService;
    final currentId = widget.job.statusId ?? widget.job.customStatus?.id;
    final current = currentId == null
        ? null
        : service.getStatusById(currentId) ?? widget.job.customStatus;
    return jobStageMoveNeedingReason(
      mode: service.stageRulesMode,
      fromStatusId: currentId,
      fromStage: current?.stage,
      toStatusId: status.id,
      toStage: status.stage,
      toCode: status.code,
    );
  }

  void _closeReasonStep() {
    FocusScope.of(context).unfocus();
    setState(() {
      _reasonTarget = null;
      _reasonKind = null;
    });
  }

  Future<void> _selectStatus(
    JobStatusCustom status, {
    JobStageMoveReason? reason,
  }) async {
    if (_isChangingStatus) return;
    if (reason == null) {
      final kind = _moveKindNeedingReason(status);
      if (kind != null) {
        FocusScope.of(context).unfocus();
        setState(() {
          _reasonTarget = status;
          _reasonKind = kind;
        });
        return;
      }
    }
    setState(() => _isChangingStatus = true);
    final planned = widget.onPlannedStatusSelected;
    final succeeded = _usePresenter && planned != null
        ? await planned(status, _prompt)
        : await widget.onStatusSelected(status, reason);
    if (!mounted) return;
    if (!succeeded) {
      setState(() => _isChangingStatus = false);
      return;
    }
    _reasonTarget = null;
    _reasonKind = null;

    if (status.promptsSupplyNeedCapture && !widget.job.isStandaloneQuotation) {
      setState(() {
        _isChangingStatus = false;
        _partsSettling = true;
        _showsParts = true;
      });
      return;
    }
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  Future<void> _selectAction(JobStepOption option) async {
    if (_isChangingStatus) return;
    final planned = widget.onPlannedAction;
    if (planned == null ||
        (widget.onPlanAction != null &&
            const {
              JobStepCode.prepareQuote,
              JobStepCode.adjustQuote,
              JobStepCode.undoApproval,
              JobStepCode.document
            }.contains(option.step))) {
      final action = widget.onPlanAction;
      Navigator.pop(context);
      action?.call(option);
      return;
    }
    setState(() => _isChangingStatus = true);
    final changed = await planned(option, _prompt);
    if (!mounted) return;
    if (changed && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    } else {
      setState(() => _isChangingStatus = false);
    }
  }

  /// Los repuestos del trabajo, desde la lista de estados.
  Widget? _buildPartsEntry(BuildContext context) {
    final line = jobPartsLine(
      JobPartsService.shared.forJob(widget.job.id),
      now: DateTime.now().toUtc(),
    );
    if (line == null) return null;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      key: const ValueKey('job-parts-entry'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _showsParts = true),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  line.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: jobPartsInk(context, line.tone) ?? scheme.onSurface,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Los repuestos ocupan el menú entero: un popover en el escritorio, la
  /// pantalla en el teléfono.
  Widget _buildParts(BuildContext context, {required bool compact}) {
    final panel = JobPartsPanel(
      jobId: widget.job.id!,
      jobBikeId: widget.jobBikeId,
      touch: compact,
      settling: _partsSettling,
      onClose: () => Navigator.pop(context),
      onChangeStatus: () => setState(() {
        _showsParts = false;
        _partsSettling = false;
      }),
    );
    if (widget.asPopover) return VbPopoverSurface(width: 396, child: panel);
    if (compact) return Dialog.fullscreen(child: SafeArea(child: panel));
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: panel,
      ),
    );
  }

  /// Cambiar de contenido dentro del menú mantiene el ancla y la ruta que
  /// cerrará la acción. El regreso sigue visible aunque haya que desplazarse.
  Widget _buildSteps(Widget steps, {required bool compact}) {
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextButton.icon(
                onPressed: () => setState(() => _showsSteps = false),
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: Size(0, compact ? 48 : 36),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Volver a estados'),
              ),
            ),
            Expanded(
              child: Text(
                widget.job.jobNumber ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded, semanticLabel: 'Cerrar'),
            ),
          ],
        ),
        Flexible(child: SingleChildScrollView(child: steps)),
      ],
    );
    if (widget.asPopover) {
      return VbPopoverSurface(width: JobPhasePanel.width + 2, child: panel);
    }
    return Dialog(
      insetPadding: EdgeInsets.all(compact ? 8 : 24),
      child: SizedBox(width: JobPhasePanel.width, child: panel),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
        [
          widget.jobStatusService,
          JobPartsService.shared,
          JobNextStepService.shared,
          _prompt,
        ],
      ),
      builder: (context, _) {
        final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);
        final panel = _prompt.panel;
        if (panel != null) {
          if (widget.asPopover) {
            return VbPopoverSurface(width: 360, child: panel);
          }
          if (usesCompactLayout) {
            return Padding(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: _bottomSheet(panel),
            );
          }
          return Dialog(child: SizedBox(width: 360, child: panel));
        }
        if (_showsParts && widget.job.id != null) {
          return _buildParts(
            context,
            compact: ResponsiveViewport.usesCompactShell(context),
          );
        }
        final steps = widget.jobSteps;
        final plan = _plan;
        final offer = plan?.offerOnly ?? widget.job.isStandaloneQuotation;
        final offerMenu = plan != null && offer && _hasActions;
        final sale = plan?.facts.workflowKind == 'sale';
        if (_showsSteps && steps != null) {
          return _buildSteps(steps, compact: usesCompactLayout);
        }
        final currentStatusId = widget.currentStatusId ??
            widget.job.statusId ??
            widget.job.customStatus?.id;
        final isWarranty = plan?.facts.workflowKind == 'warranty' ||
            widget.job.jobType == JobType.warranty;
        final statusMenu = jobStatusesByPhase(
          widget.jobStatusService.statuses,
          currentStatusId: currentStatusId,
          isWarranty: isWarranty,
        );
        final reasonTarget = _reasonTarget;
        final reasonKind = _reasonKind;
        final asksReason = reasonTarget != null && reasonKind != null;
        final jobNumber = widget.job.jobNumber?.trim() ?? '';
        final currentStatus = currentStatusId == null
            ? null
            : widget.jobStatusService.getStatusById(currentStatusId) ??
                widget.job.customStatus;

        final dialogTitle = asksReason
            ? Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        jobStageMoveTitle(reasonKind, reasonTarget.name),
                        if (jobNumber.isNotEmpty) jobNumber,
                      ].join(' · '),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('job-stage-move-reason-cancel'),
                    onPressed: _isChangingStatus ? null : _closeReasonStep,
                    style: TextButton.styleFrom(
                      minimumSize: Size(0, usesCompactLayout ? 48 : 36),
                    ),
                    child: const Text('Cancelar'),
                  ),
                ],
              )
            : Text([
                if (plan == null || jobNumber.isEmpty)
                  offer ? widget.job.proposalDocumentLabel : 'Estado',
                if (jobNumber.isNotEmpty) jobNumber,
              ].join(' · '));

        // La aprobación se registra desde las fases. Aquí, sólo en una
        // cotización sin bici, o con las fases apagadas en el taller.
        final showsApproval = !offerMenu &&
            (offer || !JobNextStepService.shared.enabled) &&
            (widget.job.isQuotationWorkflow || widget.approval != null);
        final parts = offer || sale || plan?.lacks('part') == true
            ? null
            : _buildPartsEntry(context);
        final undo = plan == null
            ? null
            : _undoEntry(context, plan, touch: usesCompactLayout);
        final showsHeadSections = plan != null || isWarranty || showsApproval;
        final statusContent = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_movedAloneEntry(context, touch: usesCompactLayout)
                case final entry?)
              entry,
            if (undo != null) undo,
            if (plan != null && !offerMenu && widget.jobBikeId == null)
              ..._pendingEntries(plan, touch: usesCompactLayout),
            if (offerMenu) ..._offerEntries(plan, touch: usesCompactLayout),
            if (isWarranty &&
                (plan == null ||
                    !_hasActions ||
                    widget.pendingWarrantyOutcome != null))
              _buildWarrantyOutcomeSection(),
            if (showsApproval)
              JobApprovalBlock(
                job: widget.job,
                approval: widget.approval,
                quoteHistory:
                    JobQuoteVersionsService.shared.historyFor(widget.job.id),
                density: widget.asPopover ? VbDensity.compact : null,
                onRegister: widget.job.isQuotationWorkflow
                    ? widget.onRegisterApproval
                    : null,
                onUndo: widget.onUndoApproval,
                onSendQuote:
                    widget.job.isQuotationWorkflow ? widget.onSendQuote : null,
                onReject: widget.onQuotationStatusSelected == null
                    ? null
                    : () => widget.onQuotationStatusSelected!(
                          QuotationStatus.rejected,
                        ),
                onReopen: widget.onQuotationStatusSelected == null
                    ? null
                    : () => widget.onQuotationStatusSelected!(
                          QuotationStatus.pending,
                        ),
              ),
            if (parts != null) parts,
            if (steps != null &&
                plan != null &&
                (plan.missing.isNotEmpty || offerMenu))
              const Divider(height: 10),
            if (steps != null)
              TextButton(
                key: const ValueKey('job-steps-entry'),
                onPressed: _isChangingStatus
                    ? null
                    : () => setState(() => _showsSteps = true),
                style: TextButton.styleFrom(
                  minimumSize: Size(0, usesCompactLayout ? 48 : 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.checklist_rounded, size: 18),
                    SizedBox(width: 10),
                    Expanded(child: Text('Pasos del trabajo')),
                    Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            if (!offer && !sale) ...[
              if (steps != null || parts != null || showsHeadSections)
                const Divider(height: 12),
              Flexible(child: _buildStatusList(statusMenu, currentStatusId)),
            ],
          ],
        );
        final reasonContent = asksReason
            ? JobStageMoveReasonPanel(
                key: ValueKey('job-stage-move-reason-${reasonTarget.id}'),
                kind: reasonKind,
                statusName: reasonTarget.name,
                fromStage: currentStatus?.stage,
                toStage: reasonTarget.stage,
                busy: _isChangingStatus,
                onConfirm: (reason) =>
                    _selectStatus(reasonTarget, reason: reason),
              )
            : null;
        final activeContent = reasonContent ?? statusContent;
        // Sólo los estados: el ancho de la lista. Con algo más que leer, o en el
        // motivo, el de siempre.
        final listOnly = !asksReason &&
            !showsHeadSections &&
            !widget.job.isStandaloneQuotation;
        final dialogContent = SizedBox(
          width: usesCompactLayout
              ? double.maxFinite
              : listOnly
                  ? 280
                  : 360,
          child: !widget.asPopover &&
                  (steps != null || plan != null) &&
                  !asksReason
              ? SingleChildScrollView(child: activeContent)
              : activeContent,
        );

        final dialogActions = asksReason
            ? const <Widget>[]
            : [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: usesCompactLayout
                        ? TextButton.styleFrom(
                            minimumSize: const Size(72, 48),
                          )
                        : null,
                    child: const Text('Cerrar')),
              ];

        // Anclado al estado que lo abrió. El diálogo queda para lo que no
        // tiene dónde anclarse (varios trabajos a la vez) y el teléfono.
        if (widget.asPopover) {
          return VbPopoverSurface(
            width: listOnly ? 268 : 360,
            child: listOnly
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(6),
                    child: statusContent,
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                        child: DefaultTextStyle(
                          style: Theme.of(context).textTheme.titleSmall ??
                              const TextStyle(fontWeight: FontWeight.w600),
                          child: dialogTitle,
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: dialogContent,
                        ),
                      ),
                    ],
                  ),
          );
        }

        if (usesCompactLayout && plan != null) {
          return _bottomSheet(Column(
            key: const ValueKey('workshop-status-manager-dialog'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 8, 0),
                  child: Row(children: [
                    Expanded(
                        child: DefaultTextStyle(
                            style: Theme.of(context).textTheme.titleMedium!,
                            child: dialogTitle)),
                    IconButton(
                        tooltip: 'Cerrar',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context))
                  ])),
              Flexible(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                      child: statusContent)),
            ],
          ));
        }
        return AlertDialog(
          key: const ValueKey('workshop-status-manager-dialog'),
          insetPadding: usesCompactLayout
              ? const EdgeInsets.all(8)
              : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
          titlePadding: usesCompactLayout
              ? const EdgeInsets.fromLTRB(20, 14, 10, 8)
              : null,
          contentPadding: usesCompactLayout
              ? const EdgeInsets.symmetric(horizontal: 16)
              : null,
          actionsPadding: usesCompactLayout
              ? const EdgeInsets.fromLTRB(12, 4, 12, 8)
              : null,
          title: dialogTitle,
          content: dialogContent,
          actions: dialogActions,
        );
      },
    );
  }

  Widget _bottomSheet(Widget body) => Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
              top: false, child: SizedBox(width: double.infinity, child: body)),
        ),
      );

  String? _effect(JobNextPlan plan, JobStatusCustom destination) {
    final target =
        jobMoveTarget(plan, destination.code.toUpperCase(), widget.jobBikeId);
    if (widget.jobBikeId != null && target == plan.statusCode) return null;
    final effects = planJobMove(plan,
            targetCode: destination.code.toUpperCase(),
            answers: JobMoveAnswers(jobBikeId: widget.jobBikeId))
        .effects;
    if (effects.contains(JobMoveEffect.withoutInvoice)) {
      // El motivo, no la consecuencia: es lo que se pregunta al elegirlo.
      return plan.missing
              .where((m) => const {'warranty', 'approval', 'change', 'amount'}
                  .contains(m.code))
              .firstOrNull
              ?.label ??
          'Sin factura';
    }
    if (effects.contains(JobMoveEffect.collects)) {
      return 'Cobra ${jobStepMoney(plan.balance)}';
    }
    if (target == 'CANCELADO' && (plan.facts.invoice?.paid ?? 0) > 0) {
      return 'Por devolver';
    }
    return switch (effects.firstOrNull) {
      JobMoveEffect.invoice => 'Factura ${jobStepMoney(plan.total)}',
      JobMoveEffect.invoiceToDraft => 'Factura a borrador',
      JobMoveEffect.voidsInvoice => 'Anula factura',
      JobMoveEffect.sendsQuote => 'Envía presupuesto',
      JobMoveEffect.withdrawsApproval => 'Quita aprobación',
      JobMoveEffect.tellsCustomer => 'Avisa al cliente',
      _ => null,
    };
  }

  /// Por qué está en este estado, cuando nadie del taller lo movió.
  Widget? _movedAloneEntry(BuildContext context, {required bool touch}) {
    final change = widget.movedAlone;
    if (change == null) return null;
    final scheme = Theme.of(context).colorScheme;
    final now = shopNow();
    final who = [
      changeActorName(change.actor),
      changeWhen(change.at, now: now, withDay: true),
    ].join(' · ');
    final why = change.quote == null ? changeHow(change) : '«${change.quote}»';
    void open() {
      Navigator.pop(context);
      widget.onMovedAlone?.call(change);
    }

    final onTap = widget.onMovedAlone == null ? null : open;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: onTap != null,
          label: [who, if (why != null) why].join(' · '),
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            key: const ValueKey('job-moved-alone'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: touch ? 48 : 38),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Center(child: ChangeSign(change.actor, size: 16)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            who,
                            style: TextStyle(
                              fontSize: touch ? 15 : 14,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          if (why != null)
                            Text(
                              why,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: touch ? 13 : 12,
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const Divider(height: 10),
      ],
    );
  }

  /// El último cambio, para quien se da cuenta tarde de que se equivocó: a
  /// qué estado vuelve y qué más se devuelve con él. Va primero y aparte,
  /// porque dura diez minutos y lo demás del menú es de siempre.
  Widget? _undoEntry(BuildContext context, JobNextPlan plan,
      {required bool touch}) {
    final onUndo = widget.onUndoMove;
    final undo = plan.undoAt(DateTime.now());
    if (onUndo == null || undo == null) return null;
    // Con varias bicis, el cambio pudo ser de una sola: el trabajo sigue en
    // su estado y la que vuelve es ella. En el menú de otra bici no va.
    final bikeId = widget.jobBikeId ??
        (undo.statusId == plan.statusId && undo.bikes.length == 1
            ? undo.bikes.keys.first
            : null);
    if (bikeId != null && !undo.bikes.containsKey(bikeId)) return null;
    final status = widget.jobStatusService
        .getStatusById(bikeId == null ? undo.statusId : undo.bikes[bikeId]);
    if (status == null) return null;
    final bike = widget.jobBikeId != null
        ? null
        : widget.jobBikes
            .where((link) => link.id == bikeId)
            .firstOrNull
            ?.displayName;
    final also = [
      if (bike != null) bike,
      for (final item in undo.returns) item.label,
    ].join(' · ');
    final scheme = Theme.of(context).colorScheme;
    final size = touch ? 15.0 : 14.0;
    void run() {
      final change = jobStatusChangeToUndo(widget.job, undo);
      Navigator.pop(context);
      onUndo(change);
    }

    final onTap = _isChangingStatus ? null : run;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          enabled: onTap != null,
          label: [
            'Deshacer',
            'Vuelve a ${status.name}',
            if (also.isNotEmpty) also,
          ].join(' · '),
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            key: const ValueKey('job-move-undo'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: touch ? 48 : 38),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 13, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.undo_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Deshacer',
                          style: TextStyle(
                            fontSize: size,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: status.colorValue,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  status.name,
                                  style: TextStyle(
                                    fontSize: size,
                                    fontWeight: FontWeight.w500,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (also.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        also,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: touch ? 13 : 12,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        const Divider(height: 10),
      ],
    );
  }

  /// La lectura ya trae la prioridad. Las piezas se abren en conjunto:
  /// «Llegó» necesita identificar una antes de anotar su llegada.
  Iterable<Widget> _pendingEntries(JobNextPlan plan,
      {required bool touch}) sync* {
    final next = plan.primary?.step;
    final seen = <String>{};
    for (final item in plan.missing) {
      if (!seen.add(item.code)) continue;
      if (item.code == 'part') {
        final line = jobPartsLine(JobPartsService.shared.forJob(plan.jobId),
            now: DateTime.now().toUtc());
        yield _actionRow(
            key: 'job-parts-entry',
            label: line?.text ?? item.label,
            verb: 'Ver',
            touch: touch,
            next: next == JobStepCode.partArrived,
            onTap: () => setState(() => _showsParts = true));
        continue;
      }
      if (!_hasActions) continue;
      final (step, verb) = switch (item.code) {
        'approval' => (JobStepCode.approve, 'Registrar'),
        'change' when next == JobStepCode.askChange => (
            JobStepCode.askChange,
            'Resolver'
          ),
        'change' => (JobStepCode.approveChange, 'Registrar'),
        'amount' => (JobStepCode.prepareQuote, 'Cargar líneas'),
        'warranty' => (JobStepCode.evaluate, 'Evaluar'),
        'balance' => (JobStepCode.collect, 'Cobrar'),
        _ => (null, ''),
      };
      if (step == null) continue;
      final text = switch (item.code) {
        'approval' =>
          'Falta aprobación · ${jobStepMoney(item.amount ?? plan.total)}',
        'warranty' => 'Garantía · Sin evaluar',
        _ => item.label
      };
      yield _planEntry(plan, step, text, verb, touch: touch);
    }
    if (!_hasActions) return;
    if (next == JobStepCode.sendQuote || next == JobStepCode.resendQuote) {
      yield _planEntry(
          plan, next!, 'Presupuesto · ${jobStepMoney(plan.total)}', next.label,
          touch: touch);
    }
    if (plan.facts.workflowKind == 'warranty' &&
        !plan.lacks('warranty') &&
        widget.pendingWarrantyOutcome == null) {
      yield _planEntry(
          plan,
          JobStepCode.evaluate,
          plan.facts.coveredWarranty
              ? 'Garantía · Cubierta'
              : 'Garantía · No cubierta',
          'Revisar',
          touch: touch);
    }
  }

  Iterable<Widget> _offerEntries(JobNextPlan plan,
      {required bool touch}) sync* {
    // Las salidas de la oferta vienen del plan. Aquí no se inventan estados
    // físicos ni se vuelve a pedir una respuesta ya registrada.
    for (final option in plan.steps) {
      final label = switch (option.step) {
        JobStepCode.approve => 'Registrar respuesta',
        JobStepCode.prepareQuote => 'Armar presupuesto',
        JobStepCode.sendQuote => 'Enviar presupuesto',
        JobStepCode.resendQuote => 'Reenviar presupuesto',
        JobStepCode.closeQuote => 'Cerrar cotización',
        _ => option.step.label
      };
      yield _planEntry(plan, option.step, label, '', touch: touch);
    }
  }

  Widget _planEntry(
          JobNextPlan plan, JobStepCode step, String label, String verb,
          {required bool touch}) =>
      _actionRow(
          key: 'job-plan-${step.code}',
          label: label,
          verb: verb,
          touch: touch,
          next: plan.primary?.step == step,
          onTap: () => unawaited(_selectAction(
              plan.optionFor(step) ?? JobStepOption(step: step))));

  Widget _actionRow(
      {required String key,
      required String label,
      required String verb,
      required bool touch,
      required bool next,
      required VoidCallback onTap}) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
        key: ValueKey(key),
        onTap: _isChangingStatus ? null : onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: touch ? 48 : 38),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(children: [
                  Expanded(
                      flex: 2,
                      child: Text(label,
                          style: TextStyle(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                              fontSize: touch ? 14 : 13))),
                  if (verb.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(verb,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                                fontSize: touch ? 14 : 13))),
                  ],
                  const SizedBox(width: 4),
                  Icon(
                      next
                          ? Icons.arrow_forward_rounded
                          : Icons.chevron_right_rounded,
                      size: 18,
                      color: next ? scheme.primary : scheme.onSurfaceVariant,
                      semanticLabel: next ? 'Sigue' : null),
                ]))));
  }

  Widget _buildWarrantyOutcomeSection() {
    final current = widget.job.warrantyOutcome ?? WarrantyOutcome.pending;
    final pending = widget.pendingWarrantyOutcome;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pending != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: WarrantyDecisionPendingNotice(outcome: pending),
          ),
        if (widget.warrantyPaymentReviewRequired)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              border: Border.all(color: Colors.orange.shade300),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Hay pagos vigentes. Para aceptar la garantía como cubierta, primero revisa el pago desde la factura.',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.orange.shade900,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Resultado de Garantía',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              letterSpacing: 0.5,
            ),
          ),
        ),
        Row(
          children: WarrantyOutcome.values.map((outcome) {
            final isSelected = outcome == current;
            final isPending = outcome == pending;
            final isBlockedByPayment = widget.warrantyPaymentReviewRequired &&
                outcome == WarrantyOutcome.covered;
            final Color color = switch (outcome) {
              WarrantyOutcome.covered => Colors.green,
              WarrantyOutcome.notCovered => Colors.red,
              WarrantyOutcome.pending => Colors.orange,
            };
            final String label = switch (outcome) {
              WarrantyOutcome.covered => 'Cubierto',
              WarrantyOutcome.notCovered => 'No cubierto',
              WarrantyOutcome.pending => 'Pendiente',
            };
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  // Con una decisión pendiente, elegirla la reenvía y elegir
                  // la aplicada la pone detrás; sin ella, la aplicada no se
                  // vuelve a elegir.
                  onTap: widget.onWarrantyOutcomeSelected != null
                      ? ((isSelected && pending == null) || isBlockedByPayment
                          ? null
                          : () => widget.onWarrantyOutcomeSelected!(outcome))
                      : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? color.withValues(alpha: 0.15)
                          : isBlockedByPayment
                              ? Colors.grey.shade100
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? color : Colors.grey.shade300,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSelected
                              ? Icons.check_circle
                              : isPending
                                  ? Icons.schedule
                                  : Icons.radio_button_unchecked,
                          size: 18,
                          color: isSelected
                              ? color
                              : isBlockedByPayment
                                  ? Colors.grey.shade400
                                  : Colors.grey,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isSelected
                                ? color
                                : isBlockedByPayment
                                    ? Colors.grey.shade400
                                    : Colors.grey.shade600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  /// Los estados por fase. El diálogo le da una altura fija y se desplaza la
  /// lista; el menú anclado se desplaza entero.
  Widget _buildStatusList(JobStatusPhaseMenu menu, String? currentStatusId) {
    final plan = _plan;
    final next = plan?.primary;
    // Para una acción sin avance (por ejemplo reenviar), la flecha va en
    // la acción de arriba, no en un estado que podría elegirse por separado.
    final nextId = widget.jobBikeId == null &&
            next?.step.effect == JobStepEffect.moves &&
            next?.step != JobStepCode.partArrived
        ? next?.targetStatusId
        : null;
    final list = JobStatusPhaseList(
      key: const ValueKey('workshop-status-phase-list'),
      menu: menu,
      currentStatusId: currentStatusId,
      nextStatusId: nextId,
      effectFor: plan == null ? null : (s) => _effect(plan, s),
      touch: ResponsiveViewport.usesCompactShell(context),
      onSelected: _isChangingStatus
          ? null
          : (status) => unawaited(_selectStatus(status)),
    );
    return widget.asPopover || widget.jobSteps != null || plan != null
        ? list
        : SingleChildScrollView(child: list);
  }
}
