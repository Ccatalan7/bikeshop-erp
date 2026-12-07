import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../services/job_approval_service.dart';
import '../widgets/job_approval_block.dart';
import '../services/job_status_service.dart';
import '../models/bikeshop_models.dart';
import '../widgets/warranty_decision_pending_notice.dart';
import '../widgets/job_supply_needs_panel.dart';
import '../../purchases/models/intelligent_purchasing_models.dart';

// El menú de estado de un trabajo: elegir un estado, editar la lista de
// estados del taller, la aprobación del cliente (B1.4), los repuestos que
// faltan y la decisión de garantía. Era privado de la tabla del taller
// (`pegas_table_page.dart`); vive aquí desde B2.2 para que el chat de
// WhatsApp abra el mismo menú (R-27). Quien lo abre decide qué hace cada
// acción con los callbacks: el menú no guarda nada por su cuenta salvo la
// lista de estados (`JobStatusService`).

class JobStatusManager extends StatefulWidget {
  final MechanicJob job;
  final List<MechanicJobBike> jobBikes;
  final JobSupplyAttention? supplyAttention;
  final JobStatusService jobStatusService;
  final Future<bool> Function(JobStatusCustom) onStatusSelected;
  final ValueChanged<String>? onSupplyNeedResolve;
  final ValueChanged<SupplyNeed>? onSupplyNeedCreated;
  final ValueChanged<SupplyNeed>? onSupplyNeedUpdated;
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
  final bool initiallyCapturingSupplyNeed;
  final String? initialSupplyJobBikeId;

  const JobStatusManager({
    super.key,
    required this.job,
    this.jobBikes = const <MechanicJobBike>[],
    this.supplyAttention,
    required this.jobStatusService,
    required this.onStatusSelected,
    this.onSupplyNeedResolve,
    this.onSupplyNeedCreated,
    this.onSupplyNeedUpdated,
    this.onWarrantyOutcomeSelected,
    this.onQuotationStatusSelected,
    this.approval,
    this.onRegisterApproval,
    this.onUndoApproval,
    this.onSendQuote,
    this.warrantyPaymentReviewRequired = false,
    this.pendingWarrantyOutcome,
    this.asPopover = false,
    this.initiallyCapturingSupplyNeed = false,
    this.initialSupplyJobBikeId,
  });

  @override
  State<JobStatusManager> createState() => _JobStatusManagerState();
}

class _JobStatusManagerState extends State<JobStatusManager> {
  bool _isEditMode = false;
  bool _isChangingStatus = false;
  bool _isCapturingSupplyNeed = false;
  bool _supplyCaptureHasOpened = false;
  bool _supplyPanelStartsCreating = true;
  JobSupplyAttention? _localSupplyAttention;
  JobStatusCustom? _editingStatus;
  final _nameController = TextEditingController();
  String _selectedColor = '#6B7280';
  StatusPhase _selectedPhase = StatusPhase.inProgress;
  bool _promptsSupplyNeedCapture = false;

  // 18 preset colors
  static const List<String> _colors = [
    '#6B7280',
    '#EF4444',
    '#F97316',
    '#F59E0B',
    '#EAB308',
    '#84CC16',
    '#22C55E',
    '#10B981',
    '#14B8A6',
    '#06B6D4',
    '#0EA5E9',
    '#3B82F6',
    '#6366F1',
    '#8B5CF6',
    '#A855F7',
    '#D946EF',
    '#EC4899',
    '#F43F5E',
  ];

  @override
  void initState() {
    super.initState();
    _localSupplyAttention = widget.supplyAttention;
    _isCapturingSupplyNeed = widget.initiallyCapturingSupplyNeed;
    _supplyCaptureHasOpened = widget.initiallyCapturingSupplyNeed;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _startEditing(JobStatusCustom? status) {
    setState(() {
      _isEditMode = true;
      _editingStatus = status;
      _nameController.text = status?.name ?? '';
      _selectedColor = status?.color ?? '#6B7280';
      _selectedPhase = status?.phase ?? StatusPhase.inProgress;
      _promptsSupplyNeedCapture = status?.promptsSupplyNeedCapture ?? false;
    });
  }

  void _cancelEditing() {
    setState(() {
      _isEditMode = false;
      _editingStatus = null;
      _nameController.clear();
      _selectedColor = '#6B7280';
      _selectedPhase = StatusPhase.inProgress;
      _promptsSupplyNeedCapture = false;
    });
  }

  void _openSupplyPanel({required bool create}) {
    FocusScope.of(context).unfocus();
    setState(() {
      if (!_supplyCaptureHasOpened) {
        _supplyPanelStartsCreating = create;
      }
      _isCapturingSupplyNeed = true;
      _supplyCaptureHasOpened = true;
    });
  }

  void _supplyNeedCreated(SupplyNeed need) {
    final current = _localSupplyAttention;
    setState(() {
      _localSupplyAttention = JobSupplyAttention(
        jobId: widget.job.id ?? '',
        promptsSupplyNeedCapture: current?.promptsSupplyNeedCapture ?? true,
        activeNeedCount: (current?.activeNeedCount ?? 0) + 1,
        unresolvedIdentityCount: (current?.unresolvedIdentityCount ?? 0) +
            (need.hasConfirmedProduct ? 0 : 1),
        requiresCapture: false,
        latestNeedUpdatedAt: need.updatedAt,
      );
    });
    widget.onSupplyNeedCreated?.call(need);
  }

  void _supplyNeedUpdated(SupplyNeed need) {
    final current = _localSupplyAttention;
    if (current != null) {
      setState(() {
        _localSupplyAttention = JobSupplyAttention(
          jobId: current.jobId,
          promptsSupplyNeedCapture: current.promptsSupplyNeedCapture,
          activeNeedCount: current.activeNeedCount,
          unresolvedIdentityCount: current.unresolvedIdentityCount,
          requiresCapture: false,
          latestNeedUpdatedAt: need.updatedAt,
        );
      });
    }
    widget.onSupplyNeedUpdated?.call(need);
  }

  Future<void> _selectStatus(JobStatusCustom status) async {
    if (_isChangingStatus) return;
    setState(() => _isChangingStatus = true);
    final succeeded = await widget.onStatusSelected(status);
    if (!mounted) return;
    if (!succeeded) {
      setState(() => _isChangingStatus = false);
      return;
    }

    final currentAttention = _localSupplyAttention;
    final activeNeeds = currentAttention?.activeNeedCount ?? 0;
    _localSupplyAttention = JobSupplyAttention(
      jobId: widget.job.id ?? '',
      promptsSupplyNeedCapture: status.promptsSupplyNeedCapture,
      activeNeedCount: activeNeeds,
      unresolvedIdentityCount: currentAttention?.unresolvedIdentityCount ?? 0,
      requiresCapture: status.promptsSupplyNeedCapture && activeNeeds == 0,
      latestNeedUpdatedAt: currentAttention?.latestNeedUpdatedAt,
    );

    final shouldCapture = status.promptsSupplyNeedCapture &&
        widget.onSupplyNeedResolve != null &&
        !widget.job.isStandaloneQuotation;
    if (shouldCapture) {
      setState(() => _isChangingStatus = false);
      _openSupplyPanel(create: true);
      return;
    }
    Navigator.pop(context);
  }

  Future<void> _saveStatus() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    try {
      if (_editingStatus != null) {
        // Update existing
        final updated = _editingStatus!.copyWith(
          name: name,
          color: _selectedColor,
          phase: _selectedPhase,
          promptsSupplyNeedCapture: _promptsSupplyNeedCapture,
        );
        await widget.jobStatusService.updateStatus(updated);
      } else {
        // Create new
        final code = name
            .toUpperCase()
            .replaceAll(' ', '_')
            .replaceAll(RegExp(r'[^A-Z0-9_]'), '');
        await widget.jobStatusService.createStatus(
          name: name,
          code: code,
          color: _selectedColor,
          phase: _selectedPhase,
          promptsSupplyNeedCapture: _promptsSupplyNeedCapture,
        );
      }
      _cancelEditing();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteStatus(JobStatusCustom status) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar estado?'),
        content: Text(
            'Se eliminará "${status.name}". Los trabajos con este estado quedarán sin estado asignado.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await widget.jobStatusService.deleteStatus(status.id!);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Color _parseColor(String hex) {
    try {
      return Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16));
    } catch (_) {
      return const Color(0xFF6B7280);
    }
  }

  Widget _buildSupplyTraceEntry(BuildContext context) {
    final attention = _localSupplyAttention;
    final active = attention?.activeNeedCount ?? 0;
    final unresolved = attention?.unresolvedIdentityCount ?? 0;
    final latest = attention?.latestNeedUpdatedAt;
    final subtitle = active == 0
        ? 'Todavía no se registró qué falta para continuar.'
        : <String>[
            active == 1 ? '1 repuesto activo' : '$active repuestos activos',
            if (unresolved > 0)
              unresolved == 1
                  ? '1 por identificar'
                  : '$unresolved por identificar',
            if (latest != null)
              'actualizado ${DateFormat('dd/MM · HH:mm').format(latest.toLocal())}',
          ].join(' · ');
    return ListTile(
      key: const ValueKey('workshop-supply-trace-entry'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        active == 0
            ? Icons.add_shopping_cart_outlined
            : Icons.inventory_2_outlined,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text(active == 0 ? 'Definir repuestos' : 'Repuestos del trabajo'),
      subtitle: Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(active == 0 ? 'Registrar' : 'Ver'),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () => _openSupplyPanel(create: active == 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.jobStatusService,
      builder: (context, _) {
        final statusesByPhase = widget.jobStatusService.statusesByPhase;
        final currentStatusId =
            widget.job.statusId ?? widget.job.customStatus?.id;
        final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);
        final activeSupplyNeedCount =
            _localSupplyAttention?.activeNeedCount ?? 0;
        final showsSupplyTrace =
            _localSupplyAttention?.promptsSupplyNeedCapture == true ||
                widget.job.customStatus?.promptsSupplyNeedCapture == true ||
                activeSupplyNeedCount > 0;

        final dialogTitle = Row(
          children: [
            if (_isCapturingSupplyNeed)
              IconButton(
                key: const ValueKey('supply-need-back-to-statuses'),
                icon: const Icon(
                  Icons.arrow_back,
                  size: 20,
                  semanticLabel: 'Volver a estados',
                ),
                tooltip: 'Volver a estados',
                constraints: BoxConstraints.tight(const Size(48, 48)),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  setState(() => _isCapturingSupplyNeed = false);
                },
              ),
            Expanded(
              child: Text(_isCapturingSupplyNeed
                  ? 'Repuestos del trabajo'
                  : _isEditMode
                      ? (_editingStatus != null
                          ? 'Editar Estado'
                          : 'Nuevo Estado')
                      : widget.job.isStandaloneQuotation
                          ? 'Gestionar ${widget.job.proposalDocumentLabelLower}'
                          : widget.job.isServiceBudget
                              ? 'Estado operativo y presupuesto'
                              : 'Cambiar Estado'),
            ),
            if (!_isCapturingSupplyNeed &&
                !_isEditMode &&
                !widget.job.isStandaloneQuotation)
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 22),
                tooltip: 'Agregar estado',
                constraints: BoxConstraints.tight(const Size(48, 48)),
                onPressed: () => _startEditing(null),
              ),
            if (_isCapturingSupplyNeed)
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: 'Cerrar',
                constraints: BoxConstraints.tight(const Size(48, 48)),
                onPressed: () => Navigator.pop(context),
              ),
          ],
        );

        final statusContent = _isEditMode
            ? _buildEditForm()
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.job.jobType == JobType.warranty)
                    _buildWarrantyOutcomeSection(),
                  // La aprobación arriba del menú (B1.4): el estado y su
                  // acción en un solo lugar, sin congelar nada.
                  if (widget.job.isQuotationWorkflow || widget.approval != null)
                    JobApprovalBlock(
                      job: widget.job,
                      approval: widget.approval,
                      density: widget.asPopover ? VbDensity.compact : null,
                      onRegister: widget.job.isQuotationWorkflow
                          ? widget.onRegisterApproval
                          : null,
                      onUndo: widget.onUndoApproval,
                      onSendQuote: widget.job.isQuotationWorkflow
                          ? widget.onSendQuote
                          : null,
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
                  if (widget.job.jobType == JobType.warranty ||
                      widget.job.isServiceBudget)
                    const Divider(height: 16),
                  if (showsSupplyTrace &&
                      !widget.job.isStandaloneQuotation) ...[
                    _buildSupplyTraceEntry(context),
                    const Divider(height: 16),
                  ],
                  if (!widget.job.isStandaloneQuotation)
                    Flexible(
                      child: _buildStatusList(statusesByPhase, currentStatusId),
                    ),
                ],
              );
        final supplyContent = JobSupplyNeedsPanel(
          job: widget.job,
          jobBikes: widget.jobBikes,
          initiallyCreating: _supplyPanelStartsCreating,
          initialJobBikeId: widget.initialSupplyJobBikeId,
          onNeedCreated: _supplyNeedCreated,
          onNeedUpdated: _supplyNeedUpdated,
          onResolve: (need) => widget.onSupplyNeedResolve?.call(need.id),
        );
        final activeContent = !_supplyCaptureHasOpened
            ? statusContent
            : Stack(
                fit: StackFit.loose,
                children: [
                  Offstage(
                    offstage: _isCapturingSupplyNeed,
                    child: statusContent,
                  ),
                  Offstage(
                    offstage: !_isCapturingSupplyNeed,
                    child: supplyContent,
                  ),
                ],
              );
        final dialogContent = SizedBox(
          width: usesCompactLayout ? double.maxFinite : 360,
          child: activeContent,
        );

        final dialogActions = _isCapturingSupplyNeed
            ? const <Widget>[]
            : _isEditMode
                ? [
                    TextButton(
                      onPressed: _cancelEditing,
                      style: usesCompactLayout
                          ? TextButton.styleFrom(
                              minimumSize: const Size(88, 48),
                            )
                          : null,
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: _saveStatus,
                      style: usesCompactLayout
                          ? FilledButton.styleFrom(
                              minimumSize: const Size(96, 48),
                            )
                          : null,
                      child: const Text('Guardar'),
                    ),
                  ]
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

        // Guide S-05: a select opens as a popover anchored to its trigger, and
        // "jamás un modal centrado". The centred AlertDialog stays only for the
        // paths that have no anchor to attach to (bulk toolbar, compact shell,
        // where the guide asks for a sheet instead).
        if (widget.asPopover) {
          return VbPopoverSurface(
            width: 360,
            child: Column(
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
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: dialogContent,
                  ),
                ),
                if (dialogActions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: dialogActions,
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

  Widget _buildEditForm() {
    final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Name field
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nombre del estado',
              hintText: 'Ej: En Revisión',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _saveStatus(),
          ),
          const SizedBox(height: 16),

          // Phase selector
          const Text('Fase',
              style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
          const SizedBox(height: 8),
          SegmentedButton<StatusPhase>(
            segments: const [
              ButtonSegment(value: StatusPhase.todo, label: Text('Por Hacer')),
              ButtonSegment(
                  value: StatusPhase.inProgress, label: Text('En Progreso')),
              ButtonSegment(
                  value: StatusPhase.complete, label: Text('Completado')),
            ],
            selected: {_selectedPhase},
            onSelectionChanged: (selected) =>
                setState(() => _selectedPhase = selected.first),
            style: ButtonStyle(
              visualDensity: usesCompactLayout
                  ? VisualDensity.standard
                  : VisualDensity.compact,
              tapTargetSize: usesCompactLayout
                  ? MaterialTapTargetSize.padded
                  : MaterialTapTargetSize.shrinkWrap,
              minimumSize: usesCompactLayout
                  ? const WidgetStatePropertyAll(Size(0, 48))
                  : null,
            ),
          ),
          const SizedBox(height: 16),

          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Solicitar captura de repuestos'),
            subtitle: const Text(
              'Después de cambiar a este estado, invita a definir los productos necesarios.',
            ),
            value: _promptsSupplyNeedCapture,
            onChanged: (value) =>
                setState(() => _promptsSupplyNeedCapture = value),
          ),
          const SizedBox(height: 8),

          // Color picker
          const Text('Color',
              style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: usesCompactLayout ? 0 : 8,
            runSpacing: usesCompactLayout ? 0 : 8,
            children: _colors.indexed.map((entry) {
              final colorIndex = entry.$1;
              final color = entry.$2;
              final isSelected = _selectedColor == color;
              final colorValue = _parseColor(color);
              return Semantics(
                button: true,
                selected: isSelected,
                label: 'Seleccionar color ${colorIndex + 1}',
                child: InkResponse(
                  onTap: () => setState(() => _selectedColor = color),
                  radius: 24,
                  child: SizedBox(
                    width: usesCompactLayout ? 48 : 32,
                    height: usesCompactLayout ? 48 : 32,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: colorValue,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                isSelected ? Colors.white : Colors.transparent,
                            width: 3,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: colorValue.withValues(alpha: 0.5),
                                    blurRadius: 8,
                                    spreadRadius: 2,
                                  ),
                                ]
                              : null,
                        ),
                        child: isSelected
                            ? const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 18,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Preview
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _parseColor(_selectedColor).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: _parseColor(_selectedColor).withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _parseColor(_selectedColor),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _nameController.text.isEmpty
                      ? 'Vista previa'
                      : _nameController.text,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _parseColor(_selectedColor),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusList(
      Map<StatusPhase, List<JobStatusCustom>> statusesByPhase,
      String? currentStatusId) {
    // Build a flat list with phase headers as separators
    // Each item is either a header (non-draggable) or a status (draggable)
    final List<_StatusListItem> items = [];

    // Por Hacer
    if (statusesByPhase[StatusPhase.todo]?.isNotEmpty == true) {
      items.add(_StatusListItem.header('Por Hacer', StatusPhase.todo));
      for (final status in statusesByPhase[StatusPhase.todo]!) {
        items.add(_StatusListItem.status(status));
      }
    }

    // En Progreso
    if (statusesByPhase[StatusPhase.inProgress]?.isNotEmpty == true) {
      items.add(_StatusListItem.header('En Progreso', StatusPhase.inProgress));
      for (final status in statusesByPhase[StatusPhase.inProgress]!) {
        items.add(_StatusListItem.status(status));
      }
    }

    // Completado
    if (statusesByPhase[StatusPhase.complete]?.isNotEmpty == true) {
      items.add(_StatusListItem.header('Completado', StatusPhase.complete));
      for (final status in statusesByPhase[StatusPhase.complete]!) {
        items.add(_StatusListItem.status(status));
      }
    }

    Widget buildItem(BuildContext context, int index) {
      final item = items[index];
      if (item.isHeader) {
        return _buildPhaseHeaderItem(
          key: ValueKey('header_${item.phase}'),
          title: item.title!,
          phase: item.phase!,
        );
      }
      return _buildDraggableStatusTile(
        key: ValueKey(item.status!.id),
        status: item.status!,
        currentStatusId: currentStatusId,
        index: index,
      );
    }

    if (ResponsiveViewport.usesCompactShell(context)) {
      return ListView.builder(
        key: const ValueKey('workshop-status-compact-list'),
        itemCount: items.length,
        itemBuilder: buildItem,
      );
    }

    return ReorderableListView.builder(
      shrinkWrap: true,
      buildDefaultDragHandles: false,
      itemCount: items.length,
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            final animValue = Curves.easeInOut.transform(animation.value);
            final elevation = lerpDouble(0, 6, animValue)!;
            return Material(
              elevation: elevation,
              borderRadius: BorderRadius.circular(8),
              child: child,
            );
          },
          child: child,
        );
      },
      onReorder: (oldIndex, newIndex) async {
        final item = items[oldIndex];
        if (item.isHeader) return; // Can't drag headers

        // Adjust newIndex
        if (newIndex > oldIndex) newIndex--;
        if (newIndex < 0) newIndex = 0;
        if (newIndex >= items.length) newIndex = items.length - 1;

        // Determine target phase based on where it's dropped
        StatusPhase targetPhase = StatusPhase.todo;
        for (int i = newIndex; i >= 0; i--) {
          if (items[i].isHeader) {
            targetPhase = items[i].phase!;
            break;
          }
        }

        // Calculate new sort order within the target phase
        int newSortOrder = 0;
        int countInPhase = 0;
        for (int i = 0; i < items.length; i++) {
          if (items[i].isHeader && items[i].phase == targetPhase) {
            // Found the target phase header, count items after it until next header or end
            for (int j = i + 1; j < items.length; j++) {
              if (items[j].isHeader) break;
              if (j < newIndex || (j == newIndex && oldIndex > newIndex)) {
                countInPhase++;
              }
            }
            newSortOrder = countInPhase;
            break;
          }
        }

        final status = item.status!;
        final jobStatusService = context.read<JobStatusService>();

        // Update the dragged status with new phase and sort order
        final updatedStatus = status.copyWith(
          phase: targetPhase,
          sortOrder: newSortOrder,
        );
        await jobStatusService.updateStatus(updatedStatus);

        // Reorder other items in the target phase to make room
        final allStatuses = jobStatusService.statuses;
        final targetPhaseStatuses = allStatuses
            .where((s) => s.phase == targetPhase && s.id != status.id)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

        for (int i = 0; i < targetPhaseStatuses.length; i++) {
          final s = targetPhaseStatuses[i];
          final expectedOrder = i >= newSortOrder ? i + 1 : i;
          if (s.sortOrder != expectedOrder) {
            await jobStatusService
                .updateStatus(s.copyWith(sortOrder: expectedOrder));
          }
        }
      },
      itemBuilder: buildItem,
    );
  }

  Widget _buildPhaseHeaderItem({
    required Key key,
    required String title,
    required StatusPhase phase,
  }) {
    final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);

    return Material(
      key: key,
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4, top: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            // Quick add button for this phase
            IconButton(
              icon: const Icon(Icons.add, size: 16),
              tooltip: 'Agregar en $title',
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tight(
                Size.square(usesCompactLayout ? 48 : 24),
              ),
              onPressed: () {
                _selectedPhase = phase;
                _startEditing(null);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraggableStatusTile({
    required Key key,
    required JobStatusCustom status,
    required String? currentStatusId,
    required int index,
  }) {
    final isSelected = currentStatusId == status.id;
    final statusColor = status.colorValue;
    final usesCompactLayout = ResponsiveViewport.usesCompactShell(context);

    if (usesCompactLayout) {
      return Material(
        key: key,
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  selected: isSelected,
                  label: 'Cambiar estado a ${status.name}',
                  child: InkWell(
                    onTap:
                        _isChangingStatus ? null : () => _selectStatus(status),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? statusColor
                                    : statusColor.withValues(alpha: 0.5),
                                width: isSelected ? 3 : 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              status.name,
                              style: TextStyle(
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSelected ? statusColor : null,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: statusColor,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                key: ValueKey('workshop-status-actions-${status.id}'),
                tooltip: 'Gestionar ${status.name}',
                constraints: const BoxConstraints(
                  minWidth: 220,
                  maxWidth: 300,
                ),
                onSelected: (action) {
                  if (action == 'edit') {
                    _startEditing(status);
                  } else if (action == 'delete') {
                    _deleteStatus(status);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'edit',
                    height: 56,
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined),
                        SizedBox(width: 12),
                        Expanded(child: Text('Editar estado')),
                      ],
                    ),
                  ),
                  if (!status.isSystem)
                    PopupMenuItem(
                      value: 'delete',
                      height: 56,
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Eliminar estado',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.more_horiz),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Lo mismo que en teléfono: sin esto el lector anunciaba un grupo «En
    // Curso» sin acción y once «Editar» iguales (C1/C4 web, 2026-09-30).
    return Material(
      key: key,
      color: Colors.transparent,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: 'Cambiar estado a ${status.name}',
        child: InkWell(
          onTap: _isChangingStatus ? null : () => _selectStatus(status),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                // Drag handle
                ReorderableDragStartListener(
                  index: index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.drag_indicator,
                        size: 16,
                        color: Colors.grey[400],
                      ),
                    ),
                  ),
                ),
                // Color dot
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? statusColor
                          : statusColor.withValues(alpha: 0.5),
                      width: isSelected ? 3 : 1,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Name
                Expanded(
                  child: Text(
                    status.name,
                    style: TextStyle(
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? statusColor : null,
                      fontSize: 14,
                    ),
                  ),
                ),
                // Edit button
                IconButton(
                  icon: Icon(Icons.edit_outlined,
                      size: 16, color: Colors.grey[400]),
                  tooltip: 'Editar ${status.name}',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _startEditing(status),
                ),
                // Delete button (only for non-system statuses)
                if (!status.isSystem)
                  IconButton(
                    icon: Icon(Icons.delete_outline,
                        size: 16, color: Colors.grey[400]),
                    tooltip: 'Eliminar ${status.name}',
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: () => _deleteStatus(status),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Helper class for unified list items (headers + statuses)
class _StatusListItem {
  final bool isHeader;
  final String? title;
  final StatusPhase? phase;
  final JobStatusCustom? status;

  _StatusListItem._({
    required this.isHeader,
    this.title,
    this.phase,
    this.status,
  });

  factory _StatusListItem.header(String title, StatusPhase phase) {
    return _StatusListItem._(isHeader: true, title: title, phase: phase);
  }

  factory _StatusListItem.status(JobStatusCustom status) {
    return _StatusListItem._(isHeader: false, status: status);
  }
}
