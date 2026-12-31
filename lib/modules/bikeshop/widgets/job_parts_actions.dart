import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/messaging_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../models/job_parts.dart';
import '../models/job_parts_copy.dart';
import '../services/job_parts_service.dart';

/// Lo que se abre desde el seguimiento de un repuesto. Un mensaje queda escrito
/// en el chat de la derecha y lo manda una persona: aquí no sale nada solo.
///
/// Se arma antes de cerrar el panel: después su contexto ya no sirve.
class JobPartsActions {
  JobPartsActions(BuildContext context, {JobPartsService? parts})
      : _parts = parts ?? JobPartsService.shared,
        _messenger = ScaffoldMessenger.maybeOf(context),
        _router = GoRouter.maybeOf(context),
        _workspaces = _read<WorkspaceManager>(context),
        _toolbar = _read<RightToolbarService>(context),
        _chats = _read<ChatProvider>(context),
        _messaging = _read<MessagingService>(context),
        _purchases = _read<PurchaseService>(context);

  final JobPartsService _parts;
  final ScaffoldMessengerState? _messenger;
  final GoRouter? _router;
  final WorkspaceManager? _workspaces;
  final RightToolbarService? _toolbar;
  final ChatProvider? _chats;
  final MessagingService? _messaging;
  final PurchaseService? _purchases;

  bool get canWrite => _toolbar != null && _chats != null;

  /// La compra o, si todavía no entra, lo que trae la caja.
  void openOrder(JobPartOrder order) {
    final route = switch (order) {
      JobPartOrder(:final purchaseId?) => '/purchases/$purchaseId',
      JobPartOrder(:final id?) => '/purchases/box/$id',
      _ => null,
    };
    if (route != null) open(route);
  }

  void open(String route) {
    final workspaces = _workspaces;
    unawaited(
      (workspaces == null
              ? _router?.push<void>(route) ?? Future<void>.value()
              : workspaces.pushActiveWorkspace<void>(route))
          .whenComplete(_parts.load),
    );
  }

  /// El chat del cliente, donde se dijo que ya se pidió.
  void openChat(String conversationId) => _toolbar?.openChat(conversationId);

  /// Pregunta por un pedido, en el chat del proveedor.
  Future<void> askSupplier(JobPartOrder order, Iterable<JobPart> parts) =>
      _write(() async {
        final supplierId = order.supplierId!;
        final chat = await _purchases!.supplierOrderChat(supplierId);
        final chatId = chat.conversationId;
        if (chatId == null) {
          return _say('${order.supplier ?? 'El proveedor'} no tiene chat');
        }
        _chats!.setConversationDraft(
          chatId,
          jobPartsSupplierMessage(
            order,
            parts,
            now: DateTime.now().toUtc(),
            greeting: await _greeting(supplierId),
          ),
          title: 'Pregunta por el pedido',
          subtitle: 'Sin enviar',
        );
        _toolbar!.openChat(chatId, supplier: true);
      });

  /// Le dice al cliente para cuándo llega lo suyo, en su chat.
  Future<void> tellCustomer(JobParts job) => _write(() async {
        final message =
            jobPartsCustomerMessage(job, now: DateTime.now().toUtc());
        final contact = await WhatsAppService()
            .customerContactForAssistant(job.customerId!);
        if (message == null || contact == null) {
          return _say('No se le puede escribir');
        }
        final chats = _chats!;
        final chatId = await chats.openWhatsAppConversationForHandoff(
          phoneNumber: contact.phone,
          contactName: contact.name,
          customerId: job.customerId,
          contextType: 'job',
          contextId: job.jobId,
        );
        await _parts.tell(
          job.jobId,
          conversationId: chatId,
          promisedOn: message.on,
          dayText: message.day,
        );
        chats.setConversationDraft(
          chatId,
          message.text,
          title: 'Aviso del repuesto',
          subtitle: 'Sin enviar',
        );
        _parts.reloadWhenSent(chats, chatId);
        _toolbar!.openChat(chatId);
      });

  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      debugPrint('[JobParts] chat: $error');
      _say(error is StateError ? error.message : 'No se abrió el chat');
    }
  }

  Future<String?> _greeting(String supplierId) async {
    try {
      return await _messaging?.getSupplierPrimaryContactGreeting(supplierId);
    } catch (error) {
      debugPrint('[JobParts] greeting: $error');
      return null;
    }
  }

  void _say(String message) => _messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

T? _read<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}
