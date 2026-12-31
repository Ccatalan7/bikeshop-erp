import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../models/bikeshop_models.dart';
import '../models/job_next_step.dart';
import '../models/job_move.dart';
import '../models/job_parts.dart';
import '../services/job_parts_service.dart';
import 'job_move_questions.dart';
import 'job_move_intake.dart';
import 'job_phase_panel.dart' show showJobPhaseDocument;
import '../models/job_phase.dart';
import '../models/job_stage.dart';
import '../services/bikeshop_service.dart';
import '../services/job_approval_service.dart';
import '../services/job_completion_blocked.dart';
import '../services/job_next_step_service.dart';
import '../services/job_quote_versions_service.dart';
import '../services/job_status_service.dart';
import '../services/mechanic_job_status_transition_coordinator.dart';
import '../services/quick_review_service.dart';
import 'bike_fact_problems_snackbar.dart';
import 'job_accepted_question.dart';
import 'job_approval_block.dart' show showJobReasonDialog;
import 'job_completion_blocked_dialog.dart';
import 'job_quote_adjust_sheet.dart';
import 'job_status_undo_snackbar.dart';
import '../../../shared/utils/error_words.dart';

/// Abre una ruta desde la pantalla que tocó el paso (la tabla con
/// `context.push`, el chat en su espacio de trabajo) y devuelve lo que la
/// ruta devolvió al cerrarse.
typedef JobStepNavigate = Future<Object?> Function(String route);

/// Cómo salió un paso, para la pantalla que lo cuenta ella misma.
enum JobStepTold { done, notice, problem }

/// Cuenta en qué quedó el paso en vez del aviso al pie: en la ficha de «Hoy» ese
/// aviso tapaba el botón con que se sigue. [undo] lo deja como estaba, y lanza
/// si no se pudo.
typedef JobStepTell = void Function(
  JobStepTold how,
  String text, {
  Future<void> Function()? undo,
});

/// Puerta común de Estado y Sigue. El recibo, y no el estado seleccionado,
/// identifica el destino (por ejemplo «Sólo cobrar» deja la bici lista).
Future<JobStatusChange?> runJobMove(
  BuildContext context, {
  required String jobId,
  required JobStepNavigate navigate,
  required JobStatusCustom? target,
  JobNextPlan? plan,
  JobStepOption? option,
  BuildContext? anchorContext,
  JobMovePresenter? presenter,
  JobStageMoveReason? reason,
  JobMoveAnswers initial = const JobMoveAnswers(),
  bool confirmNewBalance = false,
  void Function(List<String>)? onBikeFactProblems,
}) async {
  final plans = JobNextStepService.shared;
  final service = context.read<BikeshopService>();
  plan ??= plans.planFor(jobId);
  if (plan == null && plans.enabled) {
    await plans.loadJobs([jobId]);
    if (!context.mounted) return null;
    plan = plans.planFor(jobId);
  }
  final id = target?.id ?? option?.targetStatusId ?? plan?.statusId;
  final code = target?.code ?? option?.targetCode ?? plan?.statusCode;
  if (id == null || code == null) return null;
  if (plan == null || !plan.hasMovePlan) {
    return service.changeJobStatus(jobId, id,
        operationKey: const Uuid().v4(),
        targetStatus: target,
        reason: reason,
        onBikeFactProblems: onBikeFactProblems);
  }
  if (plan.jobId != jobId) throw StateError('El trabajo ya cambió');
  final step = option?.step;
  var answers = initial;
  if (reason != null) answers = answers.answer('reason', reason.code.code);
  final payment = step == JobStepCode.collect;
  if (payment && !confirmNewBalance) {
    answers = answers.answer('payment', 'collect');
  }
  // Aceptó algo más y nadie lo agregó: se ofrece antes de terminar, sin detener
  // a quien sigue.
  if (plan.accepted case final extra?
      when code != plan.statusCode &&
          const {'FINALIZADO', 'ENTREGADO'}.contains(code)) {
    final reply = await presentJobMove(
      context,
      (done) => JobAcceptedQuestion(
        extra: extra,
        delivers: code == 'ENTREGADO',
        onDone: done,
      ),
      anchorContext: anchorContext,
      presenter: presenter,
    );
    if (reply == null || !context.mounted) return null;
    if (reply.amount == 'lines') {
      presenter?.close();
      await navigate('/taller/pegas/$jobId?tab=products&claude=${extra.id}');
      await plans.loadJobs([jobId]);
      final fresh = plans.planFor(jobId);
      // Volvió sin agregarlo, o alguien lo movió: no se termina solo.
      if (!context.mounted ||
          fresh == null ||
          fresh.accepted != null ||
          fresh.statusId != plan.statusId) {
        return null;
      }
      return runJobMove(context,
          jobId: jobId,
          navigate: navigate,
          target: target,
          plan: fresh,
          option: option,
          anchorContext: anchorContext,
          reason: reason,
          initial: initial,
          confirmNewBalance: confirmNewBalance,
          onBikeFactProblems: onBikeFactProblems);
    }
  }
  final standalone =
      const {JobStepCode.receive, JobStepCode.toSale}.contains(step);
  if (!standalone && jobMoveQuestions(plan, code, step, answers).isNotEmpty) {
    final reply = await presentJobMove(
      context,
      (done) => JobMoveQuestions(
          onDone: done,
          plan: plan!,
          targetCode: code,
          targetName:
              target?.name ?? option?.targetName ?? step?.label ?? 'Estado',
          action: step,
          initial: answers),
      anchorContext: anchorContext,
      presenter: presenter,
    );
    if (reply == null || !context.mounted) return null;
    if (reply.amount == 'lines') {
      presenter?.close();
      await navigate('/taller/pegas/$jobId?tab=products');
      await plans.loadJobs([jobId]);
      return null;
    }
    answers = reply;
  }
  final reasonCode = JobStageMoveReasonCode.values
      .where((r) => r.code == answers.reason)
      .firstOrNull;
  final confirms = answers.approval != null &&
      !const {'none', 'rejected'}.contains(answers.approval);
  final charges = const {'collect', 'only'}.contains(answers.payment);
  final JobStatusChange result;
  try {
    result = await service.changeJobStatus(
      jobId,
      id,
      targetStatus: target,
      step: step?.code,
      operationKey: const Uuid().v4(),
      reason: reason ??
          (reasonCode == null ? null : JobStageMoveReason(reasonCode)),
      answers: answers.toJson(),
      seenStatusId: plan.statusId,
      seenTotal: confirms || charges ? plan.total : null,
      onBikeFactProblems: onBikeFactProblems,
    );
  } catch (error) {
    if (!error.toString().contains('job_total_changed')) rethrow;
    await plans.loadJobs([jobId]);
    final fresh = plans.planFor(jobId);
    if (!context.mounted ||
        fresh == null ||
        !fresh.hasMovePlan ||
        fresh.statusId != plan.statusId ||
        fresh.total == plan.total) {
      rethrow;
    }
    if (payment && fresh.balance < 1) return null;
    // Ninguna respuesta anterior vale para el precio nuevo.
    return runJobMove(context,
        jobId: jobId,
        navigate: navigate,
        target: target,
        plan: fresh,
        option: option,
        reason: reason,
        anchorContext: anchorContext,
        presenter: presenter,
        confirmNewBalance: payment,
        initial: JobMoveAnswers(jobBikeId: initial.jobBikeId),
        onBikeFactProblems: onBikeFactProblems);
  }
  plans.applyTransitionResponse(jobId, result.nextSteps);
  unawaited(JobQuoteVersionsService.shared.loadJobs([jobId]));
  unawaited(JobPartsService.shared.loadJob(jobId));
  if (context.mounted &&
      const {'collect', 'only'}.contains(answers.payment) &&
      answers.approval != 'none' &&
      answers.warranty != 'covered') {
    final invoice = result.job.invoiceId;
    final before = plans.planFor(jobId)?.balance;
    if (invoice != null && before != null && before >= 1) {
      presenter?.close();
      await navigate('/sales/invoices/$invoice/payment');
      await plans.loadJobs([jobId]);
      final updated = await service.rereadJobAfterApproval(jobId);
      if (updated != null) {
        return JobStatusChange(
            job: updated,
            changed: result.changed,
            usedAnswers: true,
            fromStatusId: result.fromStatusId,
            // Un abono posterior tiene su propio recibo. Ya no es posible
            // revertir el estado junto con la factura anterior.
            transitionId: plans.planFor(jobId)?.balance == before
                ? result.transitionId
                : null);
      }
    }
  }
  return result;
}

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
/// [fromTableNext] sólo corresponde a «Sigue». En el panel de pasos la
/// persona ya eligió entre cobrar y entregar, o pulsó el envío expresamente.
/// Con él, diagnosticar y armar el presupuesto abren el diagnóstico rápido si
/// a la bici le falta ([pendingReviews]).
/// Devuelve verdadero si algo cambió.
Future<bool> runJobNextStep(
  BuildContext context, {
  required String jobId,
  required String? jobNumber,
  required JobNextPlan plan,
  required JobStepOption option,
  required JobStepNavigate navigate,
  JobApprovalChannel? approvalChannel,
  bool fromTableNext = false,
  JobMovePresenter? presenter,
  BuildContext? anchorContext,
  String? conversationId,
  void Function(MechanicJob job)? onJobUpdated,
  VoidCallback? onChanged,
  void Function(MechanicJob job)? onMissingPart,
  JobStepTell? tell,
  Future<List<QuickReviewTask>> Function(String jobId)? pendingReviews,
}) async {
  final runner = _JobStepRun(
    context: context,
    jobId: jobId,
    jobNumber: jobNumber,
    plan: plan,
    option: option,
    navigate: navigate,
    chosenChannel: approvalChannel,
    presenter: presenter,
    fromTableNext: fromTableNext,
    anchorContext: anchorContext,
    conversationId: conversationId,
    onJobUpdated: onJobUpdated,
    onChanged: onChanged,
    onMissingPart: onMissingPart,
    tell: tell,
    pendingReviews: pendingReviews ?? QuickReviewService.shared.pendingForJob,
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
  JobStepTell? tell,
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
    final text = '${jobNumber ?? 'El trabajo'} ya cambió';
    if (tell != null) {
      tell(JobStepTold.notice, text);
    } else {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));
    }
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
    tell: tell,
  );
}

typedef _ApprovalChoice = ({JobApprovalChannel? channel, bool sendQuote});

class _JobStepRun {
  _JobStepRun({
    required this.context,
    required this.jobId,
    required this.jobNumber,
    required this.plan,
    required this.option,
    required this.navigate,
    required this.chosenChannel,
    this.fromTableNext = false,
    this.presenter,
    required this.anchorContext,
    required this.conversationId,
    required this.onJobUpdated,
    required this.onChanged,
    required this.onMissingPart,
    this.tell,
    required this.pendingReviews,
  });

  final BuildContext context;
  final String jobId;
  final String? jobNumber;
  final JobNextPlan plan;
  final JobStepOption option;
  final JobStepNavigate navigate;
  final JobApprovalChannel? chosenChannel;
  final bool fromTableNext;
  final JobMovePresenter? presenter;
  final BuildContext? anchorContext;
  final String? conversationId;
  final void Function(MechanicJob job)? onJobUpdated;
  final VoidCallback? onChanged;
  final void Function(MechanicJob job)? onMissingPart;
  final JobStepTell? tell;
  final Future<List<QuickReviewTask>> Function(String jobId) pendingReviews;

  String get _label => jobNumber ?? 'Trabajo';

  Future<bool> run() async {
    final done = await _run();
    if (done && option.step == JobStepCode.diagnose) await _pendingReview();
    return done;
  }

  Future<bool> _run() async {
    if (fromTableNext &&
        (plan.jobId != jobId ||
            plan.primary?.step != option.step ||
            plan.primary?.targetStatusId != option.targetStatusId)) {
      _snack('$_label ya cambió');
      return false;
    }
    if (option is JobDocumentOption) {
      final document = option as JobDocumentOption;
      await showJobPhaseDocument(context, document, navigate);
      // De estos se vuelve con algo cambiado: la firma, la factura.
      if (const {JobPhaseDocument.reception, JobPhaseDocument.storage}
          .contains(document.kind)) {
        await _refresh();
      }
      return false;
    }
    if (plan.hasMovePlan &&
        !const {
          JobStepCode.prepareQuote,
          JobStepCode.adjustQuote,
          JobStepCode.undoApproval
        }.contains(option.step)) {
      return _planned();
    }
    switch (option.step) {
      case JobStepCode.receive:
      case JobStepCode.toSale:
      case JobStepCode.closeQuote:
      case JobStepCode.evaluate:
      case JobStepCode.document:
        return false;
      case JobStepCode.prepareQuote:
      case JobStepCode.askChange:
      case JobStepCode.notifyChange:
        if (option.step == JobStepCode.prepareQuote && await _pendingReview()) {
          return true;
        }
        await navigate('/taller/pegas/$jobId?tab=products');
        await _refresh();
        return false;
      case JobStepCode.sendQuote:
      case JobStepCode.resendQuote:
        if (fromTableNext) {
          final send = await _choose<bool>(
            title: 'Presupuesto · ${jobStepMoney(plan.total)}',
            options: [
              (label: '${option.step.label} por WhatsApp', value: true),
              (label: 'Cancelar', value: false),
            ],
          );
          if (send != true || !context.mounted) return false;
        }
        return _sendQuote();
      case JobStepCode.adjustQuote:
        return _adjustQuote();
      case JobStepCode.approve:
      case JobStepCode.approveChange:
        final answer = chosenChannel == null
            ? await _askApprovalChannel(allowNone: false)
            : null;
        if (!context.mounted) return false;
        if (answer?.sendQuote == true) return _sendQuote();
        final channel = chosenChannel ?? answer?.channel;
        if (channel == null) return false;
        if (option.step == JobStepCode.approveChange || !option.movesStatus) {
          return _registerApproval(channel);
        }
        return _move(approvalChannel: channel);
      case JobStepCode.undoApproval:
        return _undoApproval();
      case JobStepCode.collect:
      case JobStepCode.deliver:
        return _collectOrDeliver();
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
          if (answer == null || !context.mounted) return false;
          if (answer.sendQuote) return _sendQuote();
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
        return _move();
    }
  }

  /// «Sigue» lleva a mirar la bici: el diagnóstico rápido que falta arma el
  /// presupuesto. Sin uno pendiente, o si no se pudo leer, sigue lo de siempre.
  Future<bool> _pendingReview() async {
    if (!fromTableNext) return false;
    final String bike;
    try {
      final tasks = await pendingReviews(jobId);
      if (tasks.isEmpty || !context.mounted) return false;
      bike = tasks.first.jobBikeId;
    } catch (error) {
      debugPrint('[JobNextStep] review read failed: $error');
      return false;
    }
    await navigate('/taller/pegas/revision/${Uri.encodeComponent(bike)}');
    await _refresh();
    return true;
  }

  Future<bool> _planned() async {
    final step = option.step;
    final statuses = context.read<JobStatusService>();
    var answers = JobMoveAnswers(approval: chosenChannel?.code);
    try {
      if (step == JobStepCode.partArrived &&
          plan.missing.where((m) => m.code == 'part').length > 1) {
        final parts = JobPartsService.shared;
        await parts.loadJob(jobId);
        if (!context.mounted) return false;
        final choices = parts.forJob(jobId)?.waiting.toList() ?? [];
        if (choices.isEmpty) {
          await _refresh();
          return false;
        }
        final picked = await _choose<JobPart>(title: 'Llegó', options: [
          for (final p in choices) (label: p.name, value: p),
        ]);
        if (picked == null || !context.mounted) return false;
        await parts.decide(jobId, picked, JobPartDecision.here);
        await _refresh();
        return true;
      }
      if (step == JobStepCode.receive || step == JobStepCode.toSale) {
        final intake = await showJobIntake(context, plan,
            sale: step == JobStepCode.toSale,
            presenter: presenter,
            anchorContext: anchorContext);
        if (intake == null || !context.mounted) return false;
        answers = answers.answer('intake', intake);
      }
      if (step == JobStepCode.pickedUp ||
          step == JobStepCode.closeQuote ||
          step == JobStepCode.decline) {
        answers =
            answers.answer('reason', JobStageMoveReasonCode.notApproved.code);
      }
      final result = await runJobMove(context,
          jobId: jobId,
          anchorContext: anchorContext,
          presenter: presenter,
          plan: plan,
          target: statuses.getStatusById(option.targetStatusId),
          option: option,
          initial: answers,
          navigate: navigate, onBikeFactProblems: (problems) {
        if (context.mounted) showBikeFactProblems(context, problems);
      });
      if (result == null) return false;
      onJobUpdated?.call(result.job);
      onChanged?.call();
      final status = statuses.getStatusById(result.job.statusId);
      _moved(result, status?.name ?? option.targetName ?? step.label);
      if (context.mounted && step == JobStepCode.missingPart) {
        onMissingPart?.call(result.job);
      }
      return true;
    } on JobCompletionBlockedException catch (blocked) {
      if (context.mounted) {
        await showJobCompletionBlocked(context, blocked,
            jobLabel: _label,
            onReviewLines: () =>
                unawaited(navigate('/taller/pegas/$jobId?tab=products')));
      }
      return false;
    } catch (e) {
      await _refresh();
      _snack(describeJobStepError(e), danger: true);
      return false;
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
    if (tell case final tell?) {
      return tell(
        danger
            ? JobStepTold.problem
            : success
                ? JobStepTold.done
                : JobStepTold.notice,
        text,
      );
    }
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
    JobStepOption? movement,
  }) async {
    final move = movement ?? option;
    final statusId = move.targetStatusId;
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
        step: move.step.code,
        approvalChannel: approvalChannel?.code,
        seenStatusId: plan.statusId,
        onBikeFactProblems: (problems) {
          if (context.mounted) showBikeFactProblems(context, problems);
        },
      );
      JobNextStepService.shared
          .applyTransitionResponse(jobId, change.nextSteps);
      onJobUpdated?.call(change.job);
      _moved(change, target?.name ?? move.targetName ?? move.step.label);
      onChanged?.call();
      if (move.step == JobStepCode.missingPart) {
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

  /// El trabajo quedó en [status]: lo dice la pantalla que corrió el paso o,
  /// si nadie lo cuenta, el aviso con «Deshacer».
  void _moved(JobStatusChange change, String status) {
    if (!context.mounted) return;
    if (tell case final tell?) {
      // Se deshace también si la pantalla ya no está.
      final bikeshop = context.read<BikeshopService>();
      final previous =
          context.read<JobStatusService>().getStatusById(change.fromStatusId);
      return tell(
        JobStepTold.done,
        status,
        undo: change.canUndo
            ? () => _undoWith(bikeshop, change, previous).whenComplete(_refresh)
            : null,
      );
    }
    showJobStatusChangedSnackBar(
      context,
      change: change,
      statusName: '$_label · $status',
      onUndo: () => _undo(change),
    );
  }

  Future<void> _undoWith(
    BikeshopService bikeshop,
    JobStatusChange change,
    JobStatusCustom? previous,
  ) async {
    final undone = await undoJobStatusChange(
      bikeshop,
      change,
      previousStatus: previous,
    );
    onJobUpdated?.call(undone.job);
  }

  Future<void> _undo(JobStatusChange change) async {
    if (!context.mounted) return;
    final previous =
        context.read<JobStatusService>().getStatusById(change.fromStatusId);
    try {
      await _undoWith(context.read<BikeshopService>(), change, previous);
      if (context.mounted && previous != null) {
        showJobStatusUndone(
          ScaffoldMessenger.maybeOf(context),
          statusName: '$_label · ${previous.name}',
        );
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

  /// «Sigue» junta las dos salidas sólo si la base ofreció ambas. Una bici
  /// entregada con saldo conserva sólo «Cobrar». Una pagada se entrega.
  Future<bool> _collectOrDeliver() async {
    var selected = option;
    final pair = fromTableNext ? plan.deliveryChoice : null;
    if (pair != null) {
      final choice = await _choose<JobStepOption>(
        title: 'Entrega',
        options: [
          (label: 'Cobrar ${jobStepMoney(plan.balance)}', value: pair.collect),
          (label: 'Entregar sin cobrar', value: pair.deliver),
        ],
      );
      if (choice == null || !context.mounted) return false;
      selected = choice;
    }
    return selected.step == JobStepCode.collect
        ? _collect()
        : _move(movement: selected);
  }

  /// «Cobrar»: el sí si falta, la factura si falta y el pago. La entrega es
  /// otro paso; si la bici está lista y quedó pagada, el aviso la ofrece.
  Future<bool> _collect() async {
    var changed = false;
    var invoiceId = plan.invoiceId;
    if (plan.needsApproval) {
      final answer = await _askApprovalChannel(allowNone: false);
      if (answer == null || !context.mounted) return false;
      if (answer.sendQuote) return _sendQuote();
      final channel = answer.channel;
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
    // La ficha de «Hoy» ya cambia su botón a «Entregar».
    if (deliver == null || tell != null) {
      tell != null
          ? tell!(JobStepTold.notice, 'Pagado')
          : _snack('$_label · Pagado', success: true);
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
                pendingReviews: pendingReviews,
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

  Future<_ApprovalChoice?> _askApprovalChannel({
    required bool allowNone,
  }) {
    final send = plan.optionFor(JobStepCode.sendQuote);
    final resend = plan.optionFor(JobStepCode.resendQuote);
    final quote = fromTableNext &&
            plan.canMessage &&
            plan.needsApproval &&
            (send == null || resend == null)
        ? send ?? resend
        : null;
    return _choose<_ApprovalChoice>(
      title: fromTableNext && plan.total >= 1
          ? 'Aprobación · ${jobStepMoney(plan.total)}'
          : 'Aprobación',
      options: [
        for (final way in jobPhaseApprovalChannels)
          (label: way.label, value: (channel: way.channel, sendQuote: false)),
        if (quote != null)
          (
            label: '${quote.step.label} presupuesto por WhatsApp',
            value: (channel: null, sendQuote: true),
          ),
        if (allowNone)
          (label: 'Sin aprobación', value: (channel: null, sendQuote: false)),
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
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: rowHeight),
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
    // El teléfono pequeño o la mitad libre de una ventana pueden ser
    // más bajos que los canales de aprobación y las acciones adicionales.
    final choices = SingleChildScrollView(child: content);
    if (touch) return choices;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
        child: choices,
      ),
    );
  }
}

/// Lo que se le dice a la persona cuando un paso no se pudo: el motivo de la
/// base en palabras del taller.
String describeJobStepError(Object error) {
  return errorSentence(error, [
    ('job_status_moved', 'el trabajo ya cambió de estado'),
    ('job_total_changed', 'cambió el monto del trabajo'),
    ('job_status_undo_expired', const JobStatusUndoExpired().toString()),
  ]);
}
