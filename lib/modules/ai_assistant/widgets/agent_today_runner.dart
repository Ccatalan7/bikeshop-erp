import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/access/erp_access.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/notification_deep_link.dart';
import '../../accounting/models/month_review.dart' show monthCode;
import '../../accounting/widgets/cash_freight_recorder.dart';
import '../../bikeshop/models/job_next_step.dart';
import '../../bikeshop/widgets/job_next_step_runner.dart';
import '../../bikeshop/widgets/job_parts_panel.dart';
import '../../tasks/services/task_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../services/agent_today_controller.dart';

/// Lo que hace cada botón de «Hoy». No hay ningún camino nuevo: un paso del
/// trabajo corre igual que en la tabla, un chat se abre en la barra, una tarea
/// se termina con su comando. Aquí sólo se sabe a cuál ir.
///
/// Lo que abre algo queda anotado como «tomado»; la fila se va sola cuando el
/// trabajo, el chat o el pedido cambian.
Future<void> runAgentTodayAction(
  BuildContext context, {
  required AgentTodayItem item,
  required AgentTodayButton button,
  BuildContext? anchorContext,
}) async {
  final today = context.read<AgentTodayController>();
  if (button.action == AgentTodayAction.markPaid) {
    return markAgentTodayItem(context, item, AgentTodayDecision.done);
  }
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
        await _completeTask(context, item);
      case AgentTodayAction.askUpdate:
        await _askUpdate(context, item);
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
      case AgentTodayAction.openStockCart:
        if (item.turn case final turn?) {
          open('/purchases/cart/${turn.supplierId}');
        }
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
      case AgentTodayAction.markPaid:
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
  );
}

Future<void> _completeTask(BuildContext context, AgentTodayItem item) async {
  final task = item.task;
  if (task == null) return;
  final tasks = context.read<TaskService>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final today = context.read<AgentTodayController>();
  try {
    final done =
        await tasks.completeTask(task.id, expectedVersion: task.version);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: const Text('Tarea terminada'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(() async {
            await tasks.reopenTask(task.id, expectedVersion: done.version);
            today.refreshSoon();
          }()),
        ),
      ));
  } catch (error) {
    debugPrint('[AgentToday] task failed: $error');
    if (context.mounted) _toast(context, 'No se pudo terminar la tarea');
  }
}

/// La tarea le llega a esa persona en su equipo, y la fila sale de la lista.
Future<void> _askUpdate(BuildContext context, AgentTodayItem item) async {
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
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text('Tarea para ${app.person}'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(() async {
            if (task.id case final String id) await tasks.cancelTask(id);
            await today.mark(item, AgentTodayDecision.back);
          }()),
        ),
      ));
  } catch (error) {
    debugPrint('[AgentToday] ask for update failed: $error');
    if (context.mounted) _toast(context, 'No se pudo crear la tarea');
  }
}

/// «Después», «No corresponde» o «Ya está»: sale de la lista y el aviso la
/// devuelve.
Future<void> markAgentTodayItem(
  BuildContext context,
  AgentTodayItem item,
  AgentTodayDecision decision,
) =>
    _mark(context, [item], decision);

/// Lo mismo con la tarjeta de un trabajo. «Después» deja para después todo lo
/// de ese trabajo; «No corresponde» saca sólo su fila, y cada paso de adentro
/// tiene el suyo.
Future<void> markAgentTodayCard(
  BuildContext context,
  AgentTodayCard card,
  AgentTodayDecision decision,
) =>
    _mark(
      context,
      decision == AgentTodayDecision.later ? card.items : [card.item],
      decision,
    );

Future<void> deferAgentTodayReplies(
  BuildContext context,
  AgentTodayClosing closing,
) =>
    _mark(context, closing.waiting, AgentTodayDecision.later,
        until: closing.nextOpensAt);

Future<void> _mark(
  BuildContext context,
  List<AgentTodayItem> items,
  AgentTodayDecision decision, {
  DateTime? until,
}) async {
  final today = context.read<AgentTodayController>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final error = await today.markAll(items, decision, until: until);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    error != null
        ? const SnackBar(content: Text('No se pudo guardar'))
        : SnackBar(
            persist: false,
            content: Text(switch (decision) {
              AgentTodayDecision.later => 'Para el próximo día',
              AgentTodayDecision.dismissed => 'Fuera de la lista',
              _ => 'Listo',
            }),
            action: SnackBarAction(
              label: 'Deshacer',
              onPressed: () =>
                  unawaited(today.markAll(items, AgentTodayDecision.back)),
            ),
          ),
  );
}

/// «Volver a abrir»: no estaba hecho.
Future<void> reopenAgentTodayItem(
  BuildContext context,
  AgentTodayDone done,
) async {
  final error = await context.read<AgentTodayController>().reopen(done);
  if (!context.mounted) return;
  _toast(context, error == null ? 'De vuelta en la lista' : 'No se pudo abrir');
}

void _toast(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));

/// Abrir la evidencia no responde la pregunta ni la marca como hecha.
void openBankFromToday(BuildContext context, AgentTodayItem item,
    {bool solos = false}) {
  final today = context.read<AgentTodayController>();
  final data = item.bank;
  final route = Uri(
    path: '/accounting/bank-reconciliation',
    queryParameters: <String, String>{
      if (item.kind == AgentTodayKind.bankQuestion && data['row_id'] != null)
        'row': data['row_id'].toString(),
      if (item.kind == AgentTodayKind.bankUnread && data['message_id'] != null)
        'message': data['message_id'].toString(),
      if (item.kind == AgentTodayKind.bankClosed && data['import_id'] != null)
        'import': data['import_id'].toString(),
      if (solos) 'view': 'solos',
    },
  );
  unawaited(context
      .read<WorkspaceManager>()
      .pushActiveWorkspace<void>(route.toString())
      .whenComplete(today.refreshSoon));
}
