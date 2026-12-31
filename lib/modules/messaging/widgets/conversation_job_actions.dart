import 'dart:async';
import '../../bikeshop/widgets/job_next_step_runner.dart';
import '../../bikeshop/widgets/job_move_questions.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/models/job_stage.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../bikeshop/services/job_approval_service.dart';
import '../../bikeshop/services/job_completion_blocked.dart';
import '../../bikeshop/services/job_next_step_service.dart';
import '../../bikeshop/services/job_quote_versions_service.dart';
import '../../bikeshop/services/job_status_service.dart';
import '../../bikeshop/services/mechanic_job_status_transition_coordinator.dart';
import '../../bikeshop/widgets/bike_fact_problems_snackbar.dart';
import '../../bikeshop/widgets/customer_account_qr_dialog.dart';
import '../../bikeshop/widgets/job_approval_block.dart'
    show showJobApprovalUndoDialog;
import '../../bikeshop/widgets/job_completion_blocked_dialog.dart';
import '../../bikeshop/widgets/job_quote_adjust_sheet.dart';
import '../../bikeshop/widgets/job_status_manager.dart';
import '../../bikeshop/widgets/job_status_undo_snackbar.dart';
import '../services/conversation_jobs_service.dart';
import 'chat_context_panel.dart' show showChatContextPreview;
import '../../../shared/utils/error_words.dart';

// Lo que se hace desde la franja del trabajo y el menú del chat (B2.2). Cada
// acción llama al mismo dueño que usa la tabla del taller: el menú de estado
// (`JobStatusManager`), los comandos de la aprobación, el envío del
// presupuesto y el pago de la factura. `onChanged` vuelve a leer la franja.

/// «Ver trabajo»: el trabajo sobre el chat, sin salir de él.
Future<void> openConversationJob(BuildContext context, ConversationJob job) =>
    showChatContextPreview(context, contextType: 'job', contextId: job.jobId);

/// «Cobrar»: el pago de la factura del trabajo, el mismo de la tabla.
Future<void> collectConversationJob(
  BuildContext context,
  ConversationJob job, {
  required VoidCallback onChanged,
}) async {
  final invoiceId = job.invoiceId;
  if (invoiceId == null) return;
  final paid = await context
      .read<WorkspaceManager>()
      .pushActiveWorkspace<bool>('/sales/invoices/$invoiceId/payment');
  if (paid == true) onChanged();
}

/// «Enviar presupuesto»: el mismo envío que sale solo al pasar a «Esperando
/// aprobación» (`send_job_quote_v1`), al número de este chat. Sin uno, al del
/// cliente.
Future<void> sendConversationJobQuote(
  BuildContext context,
  ConversationJob job, {
  required String? conversationId,
  required VoidCallback onChanged,
}) async {
  final result = await WhatsAppService().sendJobQuote(
    jobId: job.jobId,
    conversationId: conversationId,
  );
  if (!context.mounted) return;
  final roles = VinabikeThemeRoles.of(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        result.sent
            ? result.sentMessageFor(job.jobNumber)
            : result.message ?? JobQuoteSendResult.fallbackMessage,
      ),
      backgroundColor: result.sent ? roles.success.accent : roles.danger.accent,
    ),
  );
  if (result.sent) onChanged();
}

/// «Ajustar»: la hoja para dejar algo del presupuesto para después, por el
/// número de este chat si es de WhatsApp ([conversationId]).
Future<void> adjustConversationJobQuote(
  BuildContext context,
  ConversationJob job, {
  required String? conversationId,
  required VoidCallback onChanged,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showJobQuoteAdjustSheet(
    context,
    jobId: job.jobId,
    jobNumber: job.jobNumber,
    conversationId: conversationId,
  );
  if (result == null) return;
  showJobQuoteAdjustedSnackBar(messenger, result, jobNumber: job.jobNumber);
  unawaited(JobNextStepService.shared.loadJobs([job.jobId]));
  unawaited(JobQuoteVersionsService.shared.loadJobs([job.jobId]));
  onChanged();
}

/// «QR de la cuenta»: el mismo de la recepción.
Future<void> showConversationJobAccountQr(
  BuildContext context,
  ConversationJob job,
) async {
  final customerName = job.customerName;
  if (customerName == null) return;
  await showCustomerAccountQrDialog(
    context,
    jobId: job.jobId,
    customerName: customerName,
    customerId: job.customerId,
    customerPhone: job.customerPhone,
  );
}

/// El estado del trabajo con el menú de la tabla: estados, aprobación,
/// presupuesto y repuestos. Se lee el trabajo completo al tocarlo. La página del
/// trabajo abre el mismo, sin [conversationId].
Future<void> openConversationJobStatus({
  required BuildContext context,
  required BuildContext anchorContext,
  required ConversationJob job,
  required String? conversationId,
  required VoidCallback onChanged,
  VoidCallback? onMenuOpening,
}) async {
  final bikeshop = context.read<BikeshopService>();
  final statusService = context.read<JobStatusService>();
  final approvals = JobApprovalService();
  final messenger = ScaffoldMessenger.maybeOf(context);

  MechanicJob? full;
  var bikes = const <MechanicJobBike>[];
  JobApproval? approval;
  try {
    final results = await Future.wait<Object?>([
      bikeshop.getJobById(job.jobId),
      bikeshop.getJobBikes(job.jobId),
      approvals.activeForJob(job.jobId),
      JobNextStepService.shared
          .loadJobs([job.jobId]).then<Object?>((_) => null),
    ]);
    full = results[0] as MechanicJob?;
    bikes = results[1] as List<MechanicJobBike>;
    approval = results[2] as JobApproval?;
  } catch (error) {
    debugPrint('Conversation job status read failed: $error');
    messenger?.showSnackBar(
      const SnackBar(content: Text('No se pudo leer el trabajo.')),
    );
    return;
  }
  if (!context.mounted) return;
  final current = full;
  if (current == null) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('El trabajo ya no está.')),
    );
    onChanged();
    return;
  }
  if (current.isSaleWorkflow) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text(
          'La venta se gestiona por el estado y los pagos de su factura.',
        ),
      ),
    );
    return;
  }

  Widget manager(BuildContext hostContext, {bool asPopover = false}) =>
      JobStatusManager(
        asPopover: asPopover,
        job: current,
        jobBikes: bikes,
        jobStatusService: statusService,
        approval: approval,
        onPlannedStatusSelected: (status, presenter) =>
            _changeConversationJobStatus(
                context: context,
                managerContext: hostContext,
                job: current,
                status: status,
                reason: null,
                presenter: presenter,
                onChanged: onChanged),
        onPlannedAction: (option, presenter) async {
          final plan = JobNextStepService.shared.planFor(job.jobId);
          if (plan == null) return false;
          return runJobNextStep(context,
              jobId: plan.jobId,
              jobNumber: current.jobNumber,
              plan: plan,
              option: option,
              conversationId: conversationId,
              onChanged: onChanged,
              presenter: presenter,
              navigate: (route) => context
                  .read<WorkspaceManager>()
                  .pushActiveWorkspace<Object?>(route));
        },
        onPlanAction: (option) {
          final plan = JobNextStepService.shared.planFor(job.jobId);
          if (plan == null) return;
          unawaited(runJobNextStep(context,
              jobId: job.jobId,
              jobNumber: current.jobNumber,
              plan: plan,
              option: option,
              conversationId: conversationId,
              onChanged: onChanged,
              navigate: (route) => context
                  .read<WorkspaceManager>()
                  .pushActiveWorkspace<Object?>(route)));
        },
        onUndoMove: (change) => unawaited(_undoConversationJobStatus(
          bikeshop: bikeshop,
          statusService: statusService,
          messenger: messenger,
          job: current,
          change: change,
          onChanged: onChanged,
        )),
        onStatusSelected: (status, reason) => _changeConversationJobStatus(
          context: context,
          managerContext: hostContext,
          job: current,
          status: status,
          reason: reason,
          onChanged: onChanged,
        ),
        onRegisterApproval: (channel) {
          Navigator.pop(hostContext);
          unawaited(_registerApproval(context, current, channel, onChanged));
        },
        onUndoApproval: (active) {
          Navigator.pop(hostContext);
          unawaited(_undoApproval(context, current, active, onChanged));
        },
        onSendQuote: () {
          Navigator.pop(hostContext);
          unawaited(
            sendConversationJobQuote(
              context,
              job,
              conversationId: conversationId,
              onChanged: onChanged,
            ),
          );
        },
      );

  onMenuOpening?.call();
  final canAnchor =
      anchorContext.mounted && !ResponsiveViewport.usesCompactShell(context);
  if (canAnchor) {
    await showVbAnchoredPopover<void>(
      anchorContext: anchorContext,
      builder: (popoverContext) => manager(popoverContext, asPopover: true),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => manager(dialogContext),
  );
}

/// El cambio de estado por el mismo comando de la tabla, con sus mismas
/// respuestas: respaldado en la cola, terminado frenado por las líneas, o el
/// error tal cual. Con el motivo si la regla lo pidió, y «Deshacer» en la
/// franja (B4.2).
Future<bool> _changeConversationJobStatus({
  required BuildContext context,
  required BuildContext managerContext,
  JobMovePresenter? presenter,
  required MechanicJob job,
  required JobStatusCustom status,
  required JobStageMoveReason? reason,
  required VoidCallback onChanged,
}) async {
  final jobId = job.id;
  final statusId = status.id;
  if (jobId == null || statusId == null) return false;
  if (statusId == job.statusId) return true;
  final bikeshop = context.read<BikeshopService>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final statusService = context.read<JobStatusService>();
  try {
    final change = await runJobMove(
      context,
      jobId: jobId,
      navigate: (route) =>
          context.read<WorkspaceManager>().pushActiveWorkspace<Object?>(route),
      presenter: presenter,
      onBikeFactProblems: (problems) {
        if (context.mounted) showBikeFactProblems(context, problems);
      },
      target: status,
      reason: reason,
    );
    if (change == null) return false;
    if (context.mounted) {
      showJobStatusChangedSnackBar(
        context,
        change: change,
        statusName:
            '${job.jobNumber ?? 'Trabajo'} · ${statusService.getStatusById(change.job.statusId)?.name ?? status.name}',
        onUndo: () => _undoConversationJobStatus(
          bikeshop: bikeshop,
          statusService: statusService,
          messenger: messenger,
          job: job,
          change: change,
          onChanged: onChanged,
        ),
      );
    }
    onChanged();
    return true;
  } on MechanicJobStatusTransitionPending catch (pending) {
    // Respaldado con su llave: se aplica solo, en la cola del trabajo.
    onChanged();
    messenger?.showSnackBar(SnackBar(content: Text('$pending')));
    return false;
  } on JobCompletionBlockedException catch (blocked) {
    onChanged();
    if (context.mounted) {
      await showJobCompletionBlocked(
        context,
        blocked,
        jobLabel: job.jobNumber,
        onReviewLines: () {
          if (managerContext.mounted) Navigator.of(managerContext).pop();
          if (!context.mounted) return;
          unawaited(
            context
                .read<WorkspaceManager>()
                .pushActiveWorkspace('/taller/pegas/$jobId?tab=products'),
          );
        },
      );
    }
    return false;
  } catch (error) {
    onChanged();
    if (context.mounted) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text('No se pudo: ${errorWords(error)}'),
          backgroundColor: VinabikeThemeRoles.of(context).danger.accent,
        ),
      );
    }
    return false;
  }
}

/// «Deshacer» del chat, desde la franja o desde el menú.
Future<void> _undoConversationJobStatus({
  required BikeshopService bikeshop,
  required JobStatusService statusService,
  required ScaffoldMessengerState? messenger,
  required MechanicJob job,
  required JobStatusChange change,
  required VoidCallback onChanged,
}) async {
  final previous = statusService.getStatusById(change.fromStatusId);
  try {
    await undoJobStatusChange(bikeshop, change, previousStatus: previous);
    if (previous != null) {
      showJobStatusUndone(
        messenger,
        statusName: '${job.jobNumber ?? 'Trabajo'} · ${previous.name}',
      );
    }
  } on MechanicJobStatusTransitionPending catch (pending) {
    messenger?.showSnackBar(SnackBar(content: Text('$pending')));
  } catch (error) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          error is JobStatusUndoExpired
              ? errorSentence(error)
              : 'No se deshizo · ${errorSentence(error)}',
        ),
      ),
    );
  } finally {
    onChanged();
  }
}

Future<void> _registerApproval(
  BuildContext context,
  MechanicJob job,
  JobApprovalChannel channel,
  VoidCallback onChanged,
) async {
  final jobId = job.id;
  if (jobId == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final approval = await JobApprovalService().register(
      jobId: jobId,
      channel: channel,
      operationKey: const Uuid().v4(),
    );
    if (!context.mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text('${job.jobNumber ?? 'Trabajo'} · ${approval.headline}'),
        backgroundColor: VinabikeThemeRoles.of(context).success.accent,
      ),
    );
    onChanged();
  } catch (error) {
    if (!context.mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(JobApprovalService.describeError(error)),
        backgroundColor: VinabikeThemeRoles.of(context).danger.accent,
      ),
    );
  }
}

Future<void> _undoApproval(
  BuildContext context,
  MechanicJob job,
  JobApproval approval,
  VoidCallback onChanged,
) async {
  final reason = await showJobApprovalUndoDialog(
    context,
    jobNumber: job.jobNumber ?? 'Trabajo',
    approval: approval,
  );
  if (reason == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await JobApprovalService().undo(
      approvalId: approval.id,
      reason: reason.isEmpty ? null : reason,
    );
    messenger?.showSnackBar(
      SnackBar(
        content: Text('${job.jobNumber ?? 'Trabajo'} · Aprobación deshecha'),
      ),
    );
    onChanged();
  } catch (error) {
    if (!context.mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(JobApprovalService.describeError(error)),
        backgroundColor: VinabikeThemeRoles.of(context).danger.accent,
      ),
    );
  }
}
