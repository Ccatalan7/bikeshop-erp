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
import '../models/job_phase.dart';
import '../models/job_stage.dart';
import '../services/bikeshop_service.dart';
import '../services/job_approval_service.dart';
import '../services/job_completion_blocked.dart';
import '../services/job_next_step_service.dart';
import '../services/job_quote_versions_service.dart';
import '../services/job_status_service.dart';
import '../services/mechanic_job_status_transition_coordinator.dart';
import 'bike_fact_problems_snackbar.dart';
import 'job_approval_block.dart' show showJobReasonDialog;
import 'job_completion_blocked_dialog.dart';
import 'job_quote_adjust_sheet.dart';
import 'job_status_undo_snackbar.dart';

/// Abre una ruta desde la pantalla que tocó el paso (la tabla con
/// `context.push`, el chat en su espacio de trabajo) y devuelve lo que la
/// ruta devolvió al cerrarse.
typedef JobStepNavigate = Future<Object?> Function(String route);

/// Lo que hace cada paso de las fases (flujo del trabajo, bloque 1 y las
/// fases). Una sola pieza para la tabla, el formulario, el chat y el
/// teléfono: cada pantalla pone el trabajo, el plan, el paso y cómo abrir una
/// ruta; todo lo demás es igual en las cuatro.
///
/// - Un paso que deja el trabajo en un estado va por el comando de siempre
///   (`transition_mechanic_job_status_v2`, por la bandeja), con el paso, el
///   estado que se veía y, si hace falta, el sí en el mismo toque.
/// - «Enviar» manda el WhatsApp; el estado lo deja la base.
/// - Armar el presupuesto o pedir la aprobación de un cambio abren las
///   líneas del trabajo, donde está la barra «Aprobado · Actual».
/// - Cobrar abre el pago de la factura (la crea antes si falta). Entregar es
///   otro paso: hay quien paga y la retira otro día. Con la bici terminada y
///   pagada, el aviso lo ofrece ahí mismo.
///
/// [approvalChannel] es cómo aprobó el cliente, cuando ya se eligió.
/// Devuelve verdadero si algo cambió.
Future<bool> runJobNextStep(
  BuildContext context, {
  required String jobId,
  required String? jobNumber,
  required JobNextPlan plan,
  required JobStepOption option,
  required JobStepNavigate navigate,
  JobApprovalChannel? approvalChannel,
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
    chosenChannel: approvalChannel,
    anchorContext: anchorContext,
    conversationId: conversationId,
    onJobUpdated: onJobUpdated,
    onChanged: onChanged,
    onMissingPart: onMissingPart,
  );
  return runner.run();
}

/// Un paso del trabajo por su código, desde una lista que puede estar vieja
/// («Hoy», «Claude en los chats», la nota bajo un mensaje): se lee el plan de
/// recién, porque otro equipo pudo mover el trabajo.
///
/// Un paso que la base no propone —el chat dice que está terminada y la tabla
/// sigue en «Pendiente»— corre igual mientras el trabajo siga en
/// [seenStatusCode], el estado que mostraba la lista. Si ya cambió, no se
/// mueve: se dice.
Future<bool> runJobStepByCode(
  BuildContext context, {
  required String jobId,
  required String? jobNumber,
  required JobStepCode step,
  required JobStepNavigate navigate,
  String? seenStatusCode,
  BuildContext? anchorContext,
  String? conversationId,
  VoidCallback? onChanged,
  VoidCallback? onWithoutPlan,
}) async {
  final steps = JobNextStepService.shared;
  await steps.loadJobs([jobId]);
  if (!context.mounted) return false;
  final plan = steps.planFor(jobId);
  if (plan == null) {
    onWithoutPlan?.call();
    return false;
  }
  final still = seenStatusCode != null &&
      plan.statusCode?.toUpperCase() == seenStatusCode.toUpperCase();
  final option = plan.optionFor(step) ??
      // No es de una fase: la hoja dice si el presupuesto ya no se ajusta.
      (step == JobStepCode.adjustQuote ? JobStepOption(step: step) : null) ??
      (step == JobStepCode.sendQuote
          ? plan.optionFor(JobStepCode.resendQuote)
          : null) ??
      (still ? steps.optionFor(jobId, step) : null);
  if (option == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('${jobNumber ?? 'El trabajo'} ya cambió')),
    );
    onChanged?.call();
    return false;
  }
  return runJobNextStep(
    context,
    jobId: jobId,
    jobNumber: jobNumber,
    plan: plan,
    option: option,
    navigate: navigate,
    anchorContext: anchorContext,
    conversationId: conversationId,
    onChanged: onChanged,
  );
}

class _JobStepRun {
  _JobStepRun({
    required this.context,
    required this.jobId,
    required this.jobNumber,
    required this.plan,
    required this.option,
    required this.navigate,
    required this.chosenChannel,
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
  final JobApprovalChannel? chosenChannel;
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
        await _refresh();
        return false;
      case JobStepCode.sendQuote:
      case JobStepCode.resendQuote:
        return _sendQuote();
      case JobStepCode.adjustQuote:
        return _adjustQuote();
      case JobStepCode.approve:
      case JobStepCode.approveChange:
        final channel = chosenChannel ??
            (await _askApprovalChannel(allowNone: false))?.channel;
        if (channel == null) return false;
        if (option.step == JobStepCode.approveChange || !option.movesStatus) {
          return _registerApproval(channel);
        }
        return _move(approvalChannel: channel);
      case JobStepCode.undoApproval:
        return _undoApproval();
      case JobStepCode.collect:
        return _collect();
      case JobStepCode.backToWorkshop:
        final reason = await _askBackReason();
        if (reason == null) return false;
        return _move(reason: reason);
      case JobStepCode.pickedUp:
        return _move(
          reason: const JobStageMoveReason(JobStageMoveReasonCode.notApproved),
        );
      case JobStepCode.toWorkshop:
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

  /// Todo lo que muestra el trabajo, como quedó en la base. La fila va antes
  /// que la carga de la pantalla: esa carga puede partir de la copia guardada
  /// y, al revés, devolvía la fila de antes (2026-12-15: deshecha la
  /// aprobación, «Total» seguía diciendo «Aprobado»).
  Future<void> _refresh() async {
    unawaited(JobNextStepService.shared.loadJobs([jobId]));
    // Un envío o un sí cambian lo que dicen las versiones del presupuesto.
    unawaited(JobQuoteVersionsService.shared.loadJobs([jobId]));
    await _rereadJob();
    onChanged?.call();
  }

  /// Registrar o deshacer una aprobación, enviar el presupuesto y facturar
  /// cambian el trabajo sin pasar por el comando de estado.
  Future<void> _rereadJob() async {
    final update = onJobUpdated;
    if (update == null || !context.mounted) return;
    try {
      final job =
          await context.read<BikeshopService>().rereadJobAfterApproval(jobId);
      if (job != null) update(job);
    } catch (error) {
      debugPrint('[JobNextStep] reread failed: $error');
    }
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
      await _refresh();
      _snack('$pending');
      return false;
    } on JobCompletionBlockedException catch (blocked) {
      await _refresh();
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
      await _refresh();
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
      await _refresh();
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
    await _refresh();
    return result.sent;
  }

  /// La hoja para ajustar el presupuesto. Lo que se hizo ahí —enviar, anotar
  /// el sí o guardar— ya quedó: acá sólo se vuelve a leer.
  Future<bool> _adjustQuote() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await showJobQuoteAdjustSheet(
      context,
      jobId: jobId,
      jobNumber: jobNumber,
      conversationId: conversationId,
    );
    if (result == null) return false;
    showJobQuoteAdjustedSnackBar(messenger, result, jobNumber: jobNumber);
    await _refresh();
    return true;
  }

  Future<bool> _registerApproval(JobApprovalChannel channel) async {
    try {
      final approval = await JobApprovalService().register(
        jobId: jobId,
        channel: channel,
        operationKey: const Uuid().v4(),
      );
      _snack('$_label · ${approval.headline}', success: true);
      await _refresh();
      return true;
    } catch (error) {
      _snack(JobApprovalService.describeError(error), danger: true);
      await _refresh();
      return false;
    }
  }

  Future<bool> _undoApproval() async {
    final approval = plan.facts.approval;
    if (approval == null) return false;
    final channel = JobApprovalChannel.fromCode(approval.channel);
    final reason = await showJobReasonDialog(
      context,
      title: 'Deshacer aprobación · $_label',
      detail: 'Aprobado · ${channel?.label ?? approval.channel}',
      confirmLabel: 'Deshacer',
    );
    if (reason == null) return false;
    try {
      await JobApprovalService().undo(
        approvalId: approval.id,
        reason: reason.isEmpty ? null : reason,
      );
      _snack('$_label · Aprobación deshecha');
      await _refresh();
      return true;
    } catch (error) {
      _snack(JobApprovalService.describeError(error), danger: true);
      await _refresh();
      return false;
    }
  }

  /// «Cobrar»: el sí si falta, la factura si falta y el pago. La entrega es
  /// otro paso; si la bici está lista y quedó pagada, el aviso la ofrece.
  Future<bool> _collect() async {
    var changed = false;
    var invoiceId = plan.invoiceId;
    if (plan.needsApproval) {
      final channel = (await _askApprovalChannel(allowNone: false))?.channel;
      if (channel == null) return false;
      if (!await _registerApproval(channel)) return false;
      changed = true;
      // Con el trabajo ya terminado, registrar la aprobación crea su factura.
      await JobNextStepService.shared.loadJobs([jobId]);
      invoiceId =
          JobNextStepService.shared.planFor(jobId)?.invoiceId ?? invoiceId;
    }
    if (invoiceId == null) {
      invoiceId = await _createInvoice();
      if (invoiceId == null) {
        if (changed) await _refresh();
        return changed;
      }
      changed = true;
    }
    await navigate('/sales/invoices/$invoiceId/payment');
    await Future.wait([
      JobNextStepService.shared.loadJobs([jobId]),
      _rereadJob(),
    ]);
    onChanged?.call();
    final after = JobNextStepService.shared.planFor(jobId);
    if (after == null) return true;
    if (after.balance >= 1) {
      _snack('$_label · Saldo ${jobStepMoney(after.balance)}');
      return changed;
    }
    _offerDelivery(after);
    return true;
  }

  /// Pagada y lista: casi siempre se la lleva en ese momento.
  void _offerDelivery(JobNextPlan after) {
    final deliver = after.stage == JobStage.readyForPickup.code
        ? after.optionFor(JobStepCode.deliver)
        : null;
    if (deliver == null) {
      _snack('$_label · Pagado', success: true);
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('job-paid-snackbar'),
          content: Text('$_label · Pagado'),
          duration: const Duration(seconds: 10),
          persist: false,
          action: SnackBarAction(
            key: const ValueKey('job-paid-deliver'),
            label: deliver.step.label,
            onPressed: () => unawaited(
              _JobStepRun(
                context: context,
                jobId: jobId,
                jobNumber: jobNumber,
                plan: after,
                option: deliver,
                navigate: navigate,
                chosenChannel: null,
                anchorContext: null,
                conversationId: conversationId,
                onJobUpdated: onJobUpdated,
                onChanged: onChanged,
                onMissingPart: onMissingPart,
              ).run(),
            ),
          ),
        ),
      );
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
        for (final way in jobPhaseApprovalChannels)
          (label: way.label, value: (channel: way.channel)),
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
