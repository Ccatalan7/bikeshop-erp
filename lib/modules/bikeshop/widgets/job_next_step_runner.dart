import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../models/bikeshop_models.dart';
import '../models/job_next_step.dart';
import '../models/job_stage.dart';
import '../services/bikeshop_service.dart';
import '../services/job_approval_service.dart';
import '../services/job_completion_blocked.dart';
import '../services/job_next_step_service.dart';
import '../services/job_quote_versions_service.dart';
import '../services/job_status_service.dart';
import '../services/mechanic_job_status_transition_coordinator.dart';
import 'bike_fact_problems_snackbar.dart';
import 'job_completion_blocked_dialog.dart';
import 'job_status_undo_snackbar.dart';

/// Abre una ruta desde la pantalla que tocó el paso (la tabla con
/// `context.push`, el chat en su espacio de trabajo) y devuelve lo que la
/// ruta devolvió al cerrarse.
typedef JobStepNavigate = Future<Object?> Function(String route);

/// Lo que hace cada paso del botón (flujo del trabajo, bloque 1). Una sola
/// pieza para la tabla, el formulario, el chat y el teléfono: cada pantalla
/// pone el trabajo, el plan, el paso y cómo abrir una ruta; todo lo demás es
/// igual en las cuatro.
///
/// - Un paso que deja el trabajo en un estado va por el comando de siempre
///   (`transition_mechanic_job_status_v2`, por la bandeja), con el paso, el
///   estado que se veía y, si hace falta, el sí en el mismo toque.
/// - «Enviar presupuesto» manda el WhatsApp; el estado lo deja la base.
/// - Armar el presupuesto o pedir la aprobación de un cambio abren las
///   líneas del trabajo, donde está la barra «Aprobado · Actual».
/// - Cobrar abre el pago de la factura (la crea antes si falta) y entrega
///   cuando no queda saldo.
///
/// Devuelve verdadero si algo cambió.
Future<bool> runJobNextStep(
  BuildContext context, {
  required String jobId,
  required String? jobNumber,
  required JobNextPlan plan,
  required JobStepOption option,
  required JobStepNavigate navigate,
  BuildContext? anchorContext,
  String? conversationId,
  void Function(MechanicJob job)? onJobUpdated,
  VoidCallback? onChanged,
  void Function(MechanicJob job)? onMissingPart,
}) async {
  final runner = _JobStepRun(
    context: context,
    jobId: jobId,
    jobNumber: jobNumber,
    plan: plan,
    option: option,
    navigate: navigate,
    anchorContext: anchorContext,
    conversationId: conversationId,
    onJobUpdated: onJobUpdated,
    onChanged: onChanged,
    onMissingPart: onMissingPart,
  );
  return runner.run();
}

class _JobStepRun {
  _JobStepRun({
    required this.context,
    required this.jobId,
    required this.jobNumber,
    required this.plan,
    required this.option,
    required this.navigate,
    required this.anchorContext,
    required this.conversationId,
    required this.onJobUpdated,
    required this.onChanged,
    required this.onMissingPart,
  });

  final BuildContext context;
  final String jobId;
  final String? jobNumber;
  final JobNextPlan plan;
  final JobStepOption option;
  final JobStepNavigate navigate;
  final BuildContext? anchorContext;
  final String? conversationId;
  final void Function(MechanicJob job)? onJobUpdated;
  final VoidCallback? onChanged;
  final void Function(MechanicJob job)? onMissingPart;

  String get _label => jobNumber ?? 'Trabajo';

  Future<bool> run() async {
    switch (option.step) {
      case JobStepCode.prepareQuote:
      case JobStepCode.askChange:
      case JobStepCode.notifyChange:
        await navigate('/taller/pegas/$jobId?tab=products');
        _refresh();
        return false;
      case JobStepCode.sendQuote:
      case JobStepCode.resendQuote:
        return _sendQuote();
      case JobStepCode.approveChange:
        final channel = await _askApprovalChannel(allowNone: false);
        if (channel == null || channel.channel == null) return false;
        return _registerApproval(channel.channel!);
      case JobStepCode.approve:
      case JobStepCode.approvePhone:
        final channel = option.step == JobStepCode.approve
            ? JobApprovalChannel.inPerson
            : JobApprovalChannel.phone;
        if (!option.movesStatus) return _registerApproval(channel);
        return _move(approvalChannel: channel);
      case JobStepCode.collect:
        return _collect(deliverWhenPaid: false);
      case JobStepCode.collectDeliver:
        return _collect(deliverWhenPaid: true);
      case JobStepCode.backToWorkshop:
        final reason = await _askBackReason();
        if (reason == null) return false;
        return _move(reason: reason);
      case JobStepCode.pickedUp:
        return _move(
          reason: const JobStageMoveReason(JobStageMoveReasonCode.notApproved),
        );
      case JobStepCode.start:
      case JobStepCode.finish:
        if (plan.needsApproval) {
          final answer = await _askApprovalChannel(allowNone: true);
          if (answer == null) return false;
          return _move(approvalChannel: answer.channel);
        }
        return _move();
      case JobStepCode.diagnose:
      case JobStepCode.decline:
      case JobStepCode.release:
      case JobStepCode.missingPart:
      case JobStepCode.pause:
      case JobStepCode.partArrived:
      case JobStepCode.continueWithout:
      case JobStepCode.contacted:
      case JobStepCode.resume:
      case JobStepCode.deliver:
        return _move();
    }
  }

  void _refresh() {
    unawaited(JobNextStepService.shared.loadJobs([jobId]));
    // Un envío o un sí cambian lo que dicen las versiones del presupuesto.
    unawaited(JobQuoteVersionsService.shared.loadJobs([jobId]));
    onChanged?.call();
  }

  void _snack(String text, {bool success = false, bool danger = false}) {
    if (!context.mounted) return;
    final roles = VinabikeThemeRoles.of(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: success
            ? roles.success.accent
            : danger
                ? roles.danger.accent
                : null,
      ),
    );
  }

  /// El cambio de estado del paso, con el estado que se veía. Si el mismo
  /// toque anota el sí, va [approvalChannel].
  Future<bool> _move({
    JobApprovalChannel? approvalChannel,
    JobStageMoveReason? reason,
    String? targetStatusId,
  }) async {
    final statusId = targetStatusId ?? option.targetStatusId;
    if (statusId == null) return false;
    final bikeshop = context.read<BikeshopService>();
    final statuses = context.read<JobStatusService>();
    final target = statuses.getStatusById(statusId);
    try {
      final change = await bikeshop.changeJobStatus(
        jobId,
        statusId,
        operationKey: const Uuid().v4(),
        targetStatus: target,
        reason: reason,
        step: option.step.code,
        approvalChannel: approvalChannel?.code,
        seenStatusId: plan.statusId,
        onBikeFactProblems: (problems) {
          if (context.mounted) showBikeFactProblems(context, problems);
        },
      );
      JobNextStepService.shared
          .applyTransitionResponse(jobId, change.nextSteps);
      onJobUpdated?.call(change.job);
      if (context.mounted) {
        showJobStatusChangedSnackBar(
          context,
          change: change,
          statusName:
              '$_label · ${target?.name ?? option.targetName ?? option.step.label}',
          onUndo: () => _undo(change),
        );
      }
      onChanged?.call();
      if (option.step == JobStepCode.missingPart) {
        onMissingPart?.call(change.job);
      }
      return true;
    } on MechanicJobStatusTransitionPending catch (pending) {
      _refresh();
      _snack('$pending');
      return false;
    } on JobCompletionBlockedException catch (blocked) {
      _refresh();
      if (context.mounted) {
        await showJobCompletionBlocked(
          context,
          blocked,
          jobLabel: jobNumber,
          onReviewLines: () =>
              unawaited(navigate('/taller/pegas/$jobId?tab=products')),
        );
      }
      return false;
    } catch (error) {
      _refresh();
      _snack(describeJobStepError(error), danger: true);
      return false;
    }
  }

  Future<void> _undo(JobStatusChange change) async {
    if (!context.mounted) return;
    final bikeshop = context.read<BikeshopService>();
    final previous =
        context.read<JobStatusService>().getStatusById(change.fromStatusId);
    try {
      final undone = await undoJobStatusChange(
        bikeshop,
        change,
        previousStatus: previous,
      );
      JobNextStepService.shared
          .applyTransitionResponse(jobId, undone.nextSteps);
      onJobUpdated?.call(undone.job);
      if (previous != null) {
        _snack('Estado: $_label · ${previous.name}');
      }
    } on MechanicJobStatusTransitionPending catch (pending) {
      _snack('$pending');
    } catch (error) {
      if (context.mounted) showJobStatusUndoFailed(context, error);
    } finally {
      _refresh();
    }
  }

  Future<bool> _sendQuote() async {
    final result = await WhatsAppService().sendJobQuote(
      jobId: jobId,
      conversationId: conversationId,
    );
    _snack(
      result.sent
          ? result.sentMessageFor(jobNumber)
          : result.message ?? JobQuoteSendResult.fallbackMessage,
      success: result.sent,
      danger: !result.sent,
    );
    _refresh();
    return result.sent;
  }

  Future<bool> _registerApproval(JobApprovalChannel channel) async {
    try {
      final approval = await JobApprovalService().register(
        jobId: jobId,
        channel: channel,
        operationKey: const Uuid().v4(),
      );
      _snack('$_label · ${approval.headline}', success: true);
      _refresh();
      return true;
    } catch (error) {
      _snack(JobApprovalService.describeError(error), danger: true);
      _refresh();
      return false;
    }
  }

  /// «Cobrar» y «Cobrar y entregar»: el sí si falta, la factura si falta, el
  /// pago, y la entrega cuando no queda saldo.
  Future<bool> _collect({required bool deliverWhenPaid}) async {
    var changed = false;
    if (plan.needsApproval) {
      final answer = await _askApprovalChannel(allowNone: false);
      if (answer == null || answer.channel == null) return false;
      if (!await _registerApproval(answer.channel!)) return false;
      changed = true;
    }
    var invoiceId = plan.invoiceId;
    if (invoiceId == null) {
      invoiceId = await _createInvoice();
      if (invoiceId == null) {
        if (changed) _refresh();
        return changed;
      }
      changed = true;
    }
    await navigate('/sales/invoices/$invoiceId/payment');
    await JobNextStepService.shared.loadJobs([jobId]);
    final after = JobNextStepService.shared.planFor(jobId);
    if (!deliverWhenPaid || after == null) {
      onChanged?.call();
      return true;
    }
    if (after.balance >= 1) {
      _snack('$_label · Saldo ${jobStepMoney(after.balance)}');
      onChanged?.call();
      return changed;
    }
    final deliver = after.steps
        .where((candidate) =>
            candidate.step == JobStepCode.collectDeliver ||
            candidate.step == JobStepCode.deliver)
        .firstOrNull;
    return _move(targetStatusId: deliver?.targetStatusId);
  }

  /// La factura del presupuesto, la misma de «Facturar presupuesto»: un
  /// presupuesto con su bici se factura conservando la recepción.
  Future<String?> _createInvoice() async {
    final confirmed = await _confirmInvoice();
    if (confirmed != true || !context.mounted) return null;
    try {
      final result = await context.read<BikeshopService>().convertToBillableJob(
            jobId,
            targetType: JobType.service,
            operationKey: const Uuid().v4(),
          );
      final invoiceId = result.invoiceId;
      if (invoiceId == null) {
        _snack('$_label · Sin factura', danger: true);
      }
      return invoiceId;
    } catch (error) {
      _snack(describeJobStepError(error), danger: true);
      return null;
    }
  }

  Future<bool?> _confirmInvoice() {
    final theme = Theme.of(context);
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$_label · Factura'),
        content: Text(
          jobStepMoney(plan.total),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('job-next-step-create-invoice'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Crear factura y cobrar'),
          ),
        ],
      ),
    );
  }

  Future<({JobApprovalChannel? channel})?> _askApprovalChannel({
    required bool allowNone,
  }) {
    return _choose<({JobApprovalChannel? channel})>(
      title: 'Aprobación',
      options: [
        for (final channel in JobApprovalChannel.registrable)
          (label: channel.label, value: (channel: channel)),
        if (allowNone) (label: 'Sin aprobación', value: (channel: null)),
      ],
    );
  }

  Future<JobStageMoveReason?> _askBackReason() {
    return _choose<JobStageMoveReason>(
      title: 'Motivo',
      options: const [
        (
          label: 'Faltó terminar algo',
          value: JobStageMoveReason(JobStageMoveReasonCode.pendingWork),
        ),
        (
          label: 'Falló en la prueba',
          value: JobStageMoveReason(JobStageMoveReasonCode.failedTest),
        ),
        (
          label: 'El cliente pidió un cambio',
          value: JobStageMoveReason(JobStageMoveReasonCode.customerRequest),
        ),
        (
          label: 'Me equivoqué',
          value: JobStageMoveReason(JobStageMoveReasonCode.mistake),
        ),
      ],
    );
  }

  /// Una pregunta de un toque: anclada al botón en escritorio, desde abajo en
  /// el teléfono.
  Future<T?> _choose<T>({
    required String title,
    required List<({String label, T value})> options,
  }) {
    Widget list(BuildContext hostContext, {required bool touch}) =>
        _JobStepChoices<T>(
          title: title,
          options: options,
          touch: touch,
          onChosen: (value) => Navigator.pop(hostContext, value),
        );

    final anchor = anchorContext;
    if (anchor != null &&
        anchor.mounted &&
        !ResponsiveViewport.usesCompactShell(context)) {
      return showVbAnchoredPopover<T>(
        anchorContext: anchor,
        builder: (popoverContext) => list(popoverContext, touch: false),
      );
    }
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: list(sheetContext, touch: true),
      ),
    );
  }
}

class _JobStepChoices<T> extends StatelessWidget {
  const _JobStepChoices({
    required this.title,
    required this.options,
    required this.touch,
    required this.onChosen,
  });

  final String title;
  final List<({String label, T value})> options;
  final bool touch;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rowHeight = touch ? 48.0 : 38.0;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, touch ? 0 : 12, 16, 6),
          child: Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ),
        for (final option in options)
          InkWell(
            key: ValueKey('job-next-step-choice-${option.label}'),
            onTap: () => onChosen(option.value),
            child: SizedBox(
              height: rowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    option.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        SizedBox(height: touch ? 8 : 6),
      ],
    );
    if (touch) return content;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
        child: content,
      ),
    );
  }
}

/// Lo que se le dice a la persona cuando un paso no se pudo: el motivo de la
/// base en palabras del taller.
String describeJobStepError(Object error) {
  if (error is PostgrestException) {
    final message = error.message;
    if (message.contains('job_status_moved')) {
      return 'El trabajo ya cambió de estado';
    }
    if (message.contains('job_status_undo_expired')) {
      return const JobStatusUndoExpired().toString();
    }
    return message;
  }
  return '$error';
}
