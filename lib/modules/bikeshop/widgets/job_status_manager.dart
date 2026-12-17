import 'dart:async';
import 'package:flutter/material.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../services/job_approval_service.dart';
import '../services/job_quote_versions_service.dart';
import '../widgets/job_approval_block.dart';
import '../services/job_status_service.dart';
import '../models/bikeshop_models.dart';
import '../models/job_parts_copy.dart';
import '../models/job_stage.dart';
import '../models/job_status_phases.dart';
import '../services/job_next_step_service.dart';
import '../services/job_parts_service.dart';
import '../widgets/job_parts_panel.dart';
import '../widgets/job_stage_move_reason_panel.dart';
import '../widgets/job_status_phase_list.dart';
import '../widgets/warranty_decision_pending_notice.dart';
import '../../purchases/widgets/stock_controls.dart' show stockUrgentInk;

// El menú de estado de un trabajo, el mismo en la tabla, el formulario, el
// calendario y el chat (R-27): los estados de la fase en que va, los repuestos
// que espera (`JobPartsPanel`) y la decisión de garantía. Con algo por llegar,
// abre en los repuestos: es lo que se viene a mirar (dueño, 2026-12-17). La aprobación y los pasos del trabajo
// se hacen desde las fases («Etapa»); aquí queda sólo la de una cotización sin
// bici, que no las tiene. El menú sólo elige: crear, editar, ordenar o borrar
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
  });

  @override
  State<JobStatusManager> createState() => _JobStatusManagerState();
}

class _JobStatusManagerState extends State<JobStatusManager> {
  bool _isChangingStatus = false;

  /// El estado elegido que espera su motivo, y la clase del cambio.
  JobStatusCustom? _reasonTarget;
  JobStageMoveKind? _reasonKind;

  /// Los repuestos en vez de los estados.
  late bool _showsParts;

  /// Recién pasó a esperar uno: todavía se está leyendo cuál.
  late bool _partsSettling = widget.startsWithParts;

  @override
  void initState() {
    super.initState();
    // El estado de una bici en un trabajo de varias se abre a cambiarlo.
    _showsParts = widget.startsWithParts ||
        (widget.currentStatusId == null &&
            !widget.job.isStandaloneQuotation &&
            (JobPartsService.shared.forJob(widget.job.id)?.isWaiting ?? false));
  }

  /// La clase del cambio a [status] cuando la regla de las etapas está
  /// encendida y pide motivo: volver atrás entre etapas, cancelar o reabrir.
  /// Nula si no pregunta.
  JobStageMoveKind? _moveKindNeedingReason(JobStatusCustom status) {
    if (!widget.asksStageMoveReason) return null;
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
    final succeeded = await widget.onStatusSelected(status, reason);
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
    Navigator.pop(context);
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
        [widget.jobStatusService, JobPartsService.shared],
      ),
      builder: (context, _) {
        if (_showsParts && widget.job.id != null) {
          return _buildParts(
            context,
            compact: ResponsiveViewport.usesCompactShell(context),
          );
        }
        final currentStatusId = widget.currentStatusId ??
            widget.job.statusId ??
            widget.job.customStatus?.id;
        final isWarranty = widget.job.jobType == JobType.warranty;
        final statusMenu = jobStatusesByPhase(
          widget.jobStatusService.statuses,
          currentStatusId: currentStatusId,
          isWarranty: isWarranty,
        );
        final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);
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
                widget.job.isStandaloneQuotation
                    ? widget.job.proposalDocumentLabel
                    : 'Estado',
                if (jobNumber.isNotEmpty) jobNumber,
              ].join(' · '));

        // La aprobación se registra desde las fases. Aquí, sólo en una
        // cotización sin bici, o con las fases apagadas en el taller.
        final showsApproval = (widget.job.isStandaloneQuotation ||
                !JobNextStepService.shared.enabled) &&
            (widget.job.isQuotationWorkflow || widget.approval != null);
        final parts =
            widget.job.isStandaloneQuotation ? null : _buildPartsEntry(context);
        final showsHeadSections = isWarranty || showsApproval;
        final statusContent = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isWarranty) _buildWarrantyOutcomeSection(),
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
            if (parts != null ||
                showsHeadSections && !widget.job.isStandaloneQuotation)
              const Divider(height: 16),
            if (!widget.job.isStandaloneQuotation)
              Flexible(
                child: _buildStatusList(statusMenu, currentStatusId),
              ),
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
          child: activeContent,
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
    final list = JobStatusPhaseList(
      key: const ValueKey('workshop-status-phase-list'),
      menu: menu,
      currentStatusId: currentStatusId,
      touch: ResponsiveViewport.usesCompactShell(context),
      onSelected: _isChangingStatus
          ? null
          : (status) => unawaited(_selectStatus(status)),
    );
    return widget.asPopover ? list : SingleChildScrollView(child: list);
  }
}
