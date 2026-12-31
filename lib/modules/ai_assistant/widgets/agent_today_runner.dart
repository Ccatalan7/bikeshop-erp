import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/access/erp_access.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/notification_deep_link.dart';
import '../../accounting/models/month_review.dart' show monthCode;
import '../../accounting/widgets/cash_freight_recorder.dart';
import '../../bikeshop/models/job_glance.dart' show jobPlainText;
import '../../bikeshop/models/job_next_step.dart';
import '../../bikeshop/services/chat_review_service.dart'
    show ChatReviewCommand;
import '../../bikeshop/services/job_parts_service.dart';
import '../../bikeshop/widgets/job_next_step_runner.dart';
import '../../bikeshop/widgets/job_parts_panel.dart';
import '../../bikeshop/widgets/job_status_undo_snackbar.dart'
    show JobStatusUndoExpired;
import '../../tasks/services/task_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import '../../../shared/utils/error_words.dart';

/// Lo que hace cada botón de «Hoy». No hay ningún camino nuevo: un paso del
/// trabajo corre igual que en la tabla, un chat se abre en la barra, una tarea
/// se termina con su comando. Aquí sólo se sabe a cuál ir.
///
/// Lo que abre algo queda anotado como «tomado»; la fila se va sola cuando el
/// trabajo, el chat o el pedido cambian.
///
/// Con [tell], lo que pasó se cuenta en su lugar, con «Deshacer»: en la ficha
/// abierta ([agentTodayTellsSheet]) o en la fila ([agentTodayTellsRow]). Sin él
/// va en el aviso al pie, que en la ficha tapaba el botón con que se sigue.
Future<void> runAgentTodayAction(
  BuildContext context, {
  required AgentTodayItem item,
  required AgentTodayButton button,
  BuildContext? anchorContext,
  JobStepTell? tell,
}) async {
  final today = context.read<AgentTodayController>();
  if (button.action == AgentTodayAction.retry) return today.refresh();

  // Un paso que se canceló en su pregunta, o que falló, no se tomó.
  if (button.action != AgentTodayAction.jobStep) {
    unawaited(today.mark(
      item,
      // Mirar el mes es todo lo que pide: abierto, sale de la lista.
      button.action == AgentTodayAction.openMonth
          ? AgentTodayDecision.done
          : AgentTodayDecision.acted,
    ));
  }
  await today.run<void>(item, () async {
    final toolbar = context.read<RightToolbarService>();
    final workspaces = context.read<WorkspaceManager>();
    // Abrir no ocupa la fila: en el escritorio la lista sigue al lado, y una
    // página puede quedar abierta toda la tarde.
    void open(String route) => unawaited(workspaces
        .pushActiveWorkspace<void>(route)
        .whenComplete(today.refreshSoon));
    void openJob([Map<String, String>? query]) {
      final id = item.job?.id;
      if (id == null) return;
      open(Uri(path: '/taller/pegas/$id', queryParameters: query).toString());
    }

    switch (button.action) {
      case AgentTodayAction.jobStep:
        final moved = await _runJobStep(
          context,
          item: item,
          step: button.step,
          anchorContext: anchorContext,
          openJob: openJob,
          tell: tell,
        );
        if (moved) unawaited(today.mark(item, AgentTodayDecision.acted));
      case AgentTodayAction.openJob:
        openJob();
      case AgentTodayAction.openCustomer:
        if (item.customerId case final id?) open('/clientes/$id');
      case AgentTodayAction.addLines:
        openJob({
          'tab': 'products',
          if (item.ask != null) 'claude': item.ask!.id,
        });
      case AgentTodayAction.addPending:
        openJob({'tab': 'pending'});
      case AgentTodayAction.call:
        if (item.delivery?.phone case final phone?) {
          try {
            if (await launchUrl(Uri(scheme: 'tel', path: phone))) return;
          } catch (_) {
            // Un equipo de escritorio puede no tener marcador.
          }
          if (context.mounted) _toast(context, 'Llamar al $phone');
        }
      case AgentTodayAction.reply:
        if (item.conversationId case final String chat) toolbar.openChat(chat);
      case AgentTodayAction.openSupplierChat:
        if (item.conversationId case final String chat) {
          toolbar.openChat(chat, supplier: true);
        }
      case AgentTodayAction.enterOrder:
        if (item.order case final order?) {
          // La factura ya anotada es de quien compra; la caja la ingresa
          // cualquiera del taller.
          final purchase = order.purchaseId;
          final buys = erpCan(
              context.read<CurrentUserProfileService?>()?.profile,
              ErpAccess.purchases);
          open(purchase == null || !buys
              ? '/purchases/box/${order.id}'
              : '/purchases/$purchase');
        }
      case AgentTodayAction.openParts:
        if (item.job?.id case final String jobId) {
          unawaited(showJobParts(
            context,
            jobId: jobId,
            anchorContext: anchorContext,
            onOpenJob: openJob,
          ).whenComplete(today.refreshSoon));
        }
      case AgentTodayAction.confirmOrdered:
        await _answerHeard(context, item, ChatReviewCommand.apply, tell);
      case AgentTodayAction.notOrdered:
        await _answerHeard(context, item, ChatReviewCommand.dismiss, tell);
      case AgentTodayAction.openWebOrder:
        if (item.web case final web?) {
          final path = Uri(
            path: '/website/orders',
            queryParameters: {'order': web.id},
          ).toString();
          open(item.kind.isPendingTransfer
              ? withNotificationOpenRequest(path)
              : path);
        }
      case AgentTodayAction.openWebQuote:
        if (item.web case final web?) open('/sales/quotes/${web.id}');
      case AgentTodayAction.completeTask:
        await _completeTask(context, item, tell);
      case AgentTodayAction.askUpdate:
        await _askUpdate(context, item, tell);
      case AgentTodayAction.openTask:
        if (item.task case final task?) {
          toolbar.openConversation(
            tool: ToolbarTool.tasks,
            conversationId: task.id,
          );
        }
      case AgentTodayAction.openTasks:
        toolbar.openTool(ToolbarTool.tasks);
      case AgentTodayAction.receiveBike:
        open(Uri(
          path: '/taller/pegas/nueva',
          queryParameters: item.customerId == null
              ? null
              : {
                  'customer_id': item.customerId!,
                  if (item.loose case final loose?) 'bike_id': loose.bikeId,
                },
        ).toString());
      case AgentTodayAction.openStockNeeds:
        open('/purchases/needs');
      case AgentTodayAction.openServicePrices:
        open('/inventory/services/prices');
      case AgentTodayAction.countCash:
        open('/accounting/cash/count');
      case AgentTodayAction.countStock:
        open(Uri(
          path: '/inventory/count',
          queryParameters: switch (item.shelf) {
            final shelf? => {'group': shelf.key},
            null => null,
          },
        ).toString());
      case AgentTodayAction.recordFreight:
        if (item.freight case final freight?) {
          await recordCashFreight(context, freight.order);
        }
      case AgentTodayAction.openTransferIn:
        if (item.transferIn case final transfer?) {
          open('/sales/transferencias/${transfer.id}');
        }
      case AgentTodayAction.openBill:
        if (item.bill case final bill?) {
          open(bill.route ??
              Uri(
                path: '/accounting/available',
                queryParameters: {'bill': bill.key},
              ).toString());
        }
      case AgentTodayAction.openMonth:
        open(Uri(
          path: '/accounting/months',
          queryParameters: switch (item.month) {
            final month? => {'month': monthCode(month.mark.month)},
            null => null,
          },
        ).toString());
      case AgentTodayAction.openHere:
      case AgentTodayAction.retry:
        break;
    }
  });
}

Future<bool> _runJobStep(
  BuildContext context, {
  required AgentTodayItem item,
  required JobStepCode? step,
  required BuildContext? anchorContext,
  required void Function([Map<String, String>? query]) openJob,
  required JobStepTell? tell,
}) async {
  final job = item.job;
  if (job == null || step == null) return false;
  final today = context.read<AgentTodayController>();
  final workspaces = context.read<WorkspaceManager>();
  return runJobStepByCode(
    context,
    jobId: job.id,
    jobNumber: job.number,
    step: step,
    // Sólo lo que dijo el chat puede saltarse pasos de la tabla.
    seenStatusCode: item.said == null ? null : job.status,
    onWithoutPlan: openJob,
    navigate: (route) {
      // Cobrar o presupuestar abren su página: la fila queda libre.
      today.release(item);
      return workspaces.pushActiveWorkspace<Object?>(route);
    },
    anchorContext: anchorContext,
    conversationId: item.conversationId,
    onChanged: today.refreshSoon,
    tell: tell,
  );
}

/// En qué quedó lo que se apretó en la ficha: ahí mismo.
JobStepTell agentTodayTellsSheet(BuildContext context, AgentTodayItem item) {
  final today = context.read<AgentTodayController>();
  final sheet = today.sheet;
  return (how, text, {undo}) {
    // Ya se está mirando otra: que no lo diga la que no es.
    if (sheet.item?.key != item.key) {
      if (context.mounted) _toast(context, text);
      return;
    }
    switch (how) {
      case JobStepTold.problem:
        sheet.showProblem(text);
      case JobStepTold.notice:
        sheet.showNotice(text);
      case JobStepTold.done:
        sheet.finish(_outcome(today, text, undo));
    }
  };
}

/// En qué quedó lo que se apretó en la lista: en el lugar de su fila, que iba
/// entre [among]. Lo que no dejó nada hecho se avisa al pie.
JobStepTell agentTodayTellsRow(
  BuildContext context,
  AgentTodayItem item, {
  required List<String> among,
}) {
  final today = context.read<AgentTodayController>();
  return (how, text, {undo}) {
    if (how == JobStepTold.done) {
      today.sheet.settle(item, _outcome(today, text, undo), among: among);
    } else if (context.mounted) {
      _toast(context, text, isProblem: how == JobStepTold.problem);
    }
  };
}

AgentTodayOutcome _outcome(
  AgentTodayController today,
  String text,
  Future<void> Function()? undo,
) =>
    AgentTodayOutcome(
      // Un estado que el taller escribió en mayúsculas se lee igual que los
      // demás.
      jobPlainText(text),
      undo: undo == null
          ? null
          : () async {
              try {
                await undo();
              } catch (error) {
                debugPrint('[AgentToday] undo failed: $error');
                return error is JobStatusUndoExpired
                    ? errorSentence(error)
                    : 'No se pudo deshacer';
              }
              // La fila ya está de vuelta cuando se deja de decir.
              await today.refresh(quiet: true);
              return null;
            },
    );

Future<void> _completeTask(
  BuildContext context,
  AgentTodayItem item,
  JobStepTell? tell,
) async {
  final task = item.task;
  if (task == null) return;
  final tasks = context.read<TaskService>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final today = context.read<AgentTodayController>();
  try {
    final done =
        await tasks.completeTask(task.id, expectedVersion: task.version);
    (tell ?? _tellsBelow(messenger))(
      JobStepTold.done,
      'Tarea terminada',
      undo: () async {
        await tasks.reopenTask(task.id, expectedVersion: done.version);
        today.refreshSoon();
      },
    );
  } catch (error) {
    debugPrint('[AgentToday] task failed: $error');
    (tell ?? _tellsBelow(messenger))(
        JobStepTold.problem, 'No se pudo terminar la tarea');
  }
}

/// El taller le dijo al cliente que ya pidió ese repuesto: queda pedido, con su
/// fecha, o vuelve a estar por pedir.
Future<void> _answerHeard(
  BuildContext context,
  AgentTodayItem item,
  ChatReviewCommand answer,
  JobStepTell? tell,
) async {
  final (jobId, heard) = (item.job?.id, item.part?.heard);
  if (jobId == null || heard == null) return;
  final parts = JobPartsService.shared;
  final today = context.read<AgentTodayController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await parts.answerHeard(jobId, heard, answer);
    (tell ?? _tellsBelow(messenger))(
      JobStepTold.done,
      answer == ChatReviewCommand.apply ? 'Ya se pidió' : 'Todavía no se pide',
      undo: () async {
        await parts.answerHeard(jobId, heard, ChatReviewCommand.undo);
        today.refreshSoon();
      },
    );
  } catch (error) {
    debugPrint('[AgentToday] part ordered failed: $error');
    (tell ?? _tellsBelow(messenger))(JobStepTold.problem, 'No se guardó');
  }
}

/// La tarea le llega a esa persona en su equipo, y la fila sale de la lista.
Future<void> _askUpdate(
  BuildContext context,
  AgentTodayItem item,
  JobStepTell? tell,
) async {
  final app = item.app;
  if (app == null) return;
  final tasks = context.read<TaskService>();
  final today = context.read<AgentTodayController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final task = await tasks.createTrayTask(
      title: app.onPhone ? 'Actualizar el celular' : 'Actualizar el programa',
      description: app.onPhone
          ? 'Al abrir la app, abajo, en el aviso de la versión nueva: '
              '«Instalar». Toma un minuto.'
          : 'Arriba a la derecha, en el aviso de la versión nueva: '
              '«Reiniciar». Toma 15 segundos.',
      assignedTo: app.userId,
      // Dos toques son la misma tarea.
      idempotencyKey: const Uuid().v5(Namespace.url.value, item.key),
    );
    await today.mark(item, AgentTodayDecision.done);
    (tell ?? _tellsBelow(messenger))(
      JobStepTold.done,
      'Tarea para ${app.person}',
      undo: () async {
        if (task.id case final String id) await tasks.cancelTask(id);
        await today.mark(item, AgentTodayDecision.back);
      },
    );
  } catch (error) {
    debugPrint('[AgentToday] ask for update failed: $error');
    (tell ?? _tellsBelow(messenger))(
        JobStepTold.problem, 'No se pudo crear la tarea');
  }
}

/// Los que esperan una respuesta al cerrar quedan para cuando se abra. Con
/// [inPlace] se dice donde estaban, y no al pie.
Future<void> deferAgentTodayReplies(
  BuildContext context,
  AgentTodayClosing closing, {
  bool inPlace = false,
}) async {
  final today = context.read<AgentTodayController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final items = closing.waiting;
  final count = closing.conversations.length;
  final error = await today.markAll(items, AgentTodayDecision.later,
      until: closing.nextOpensAt);
  if (error != null) {
    return _tellsBelow(messenger)(JobStepTold.problem, 'No se pudo guardar');
  }
  const said = 'Para el próximo día';
  Future<void> undo() async {
    if (await today.markAll(items, AgentTodayDecision.back) case final error?) {
      throw error;
    }
  }

  if (!inPlace) {
    return _tellsBelow(messenger)(JobStepTold.done, said, undo: undo);
  }
  today.sheet.settle(
    items.first,
    _outcome(today, said, undo),
    among: const [],
    title: count == 1 ? '1 respuesta' : '$count respuestas',
  );
}

/// En qué quedó, al pie de la pantalla.
JobStepTell _tellsBelow(ScaffoldMessengerState? messenger) =>
    (how, text, {undo}) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(text),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () => unawaited(undo().catchError(
                    (Object error) => debugPrint('[AgentToday] $error'))),
              ),
      ));

/// «Volver a abrir»: no estaba hecho.
Future<void> reopenAgentTodayItem(
  BuildContext context,
  AgentTodayDone done,
) async {
  final error = await context.read<AgentTodayController>().reopen(done);
  if (!context.mounted) return;
  _toast(context, error == null ? 'De vuelta en la lista' : 'No se pudo abrir');
}

void _toast(BuildContext context, String message, {bool isProblem = false}) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor:
          isProblem ? VinabikeThemeRoles.of(context).danger.accent : null,
    ));

/// Abrir la evidencia no responde la pregunta ni la marca como hecha.
void openBankFromToday(BuildContext context, AgentTodayItem item,
    {bool solos = false}) {
  final today = context.read<AgentTodayController>();
  final data = item.bank;
  final route = item.kind == AgentTodayKind.bankMissing
      // El pago se corrige o se deshace en su venta.
      ? '/sales/invoices/${data['invoice_id']}'
      : Uri(
          path: '/accounting/bank-reconciliation',
          queryParameters: <String, String>{
            if (item.kind == AgentTodayKind.bankQuestion &&
                data['row_id'] != null)
              'row': data['row_id'].toString(),
            if (item.kind == AgentTodayKind.bankUnread &&
                data['message_id'] != null)
              'message': data['message_id'].toString(),
            if (item.kind == AgentTodayKind.bankClosed &&
                data['import_id'] != null)
              'import': data['import_id'].toString(),
            if (solos) 'view': 'solos',
          },
        ).toString();
  unawaited(context
      .read<WorkspaceManager>()
      .pushActiveWorkspace<void>(route)
      .whenComplete(today.refreshSoon));
}
