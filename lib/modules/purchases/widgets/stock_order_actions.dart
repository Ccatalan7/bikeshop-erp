import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/messaging_service.dart';
import '../../bikeshop/services/job_parts_service.dart';
import '../services/stock_needs_controller.dart';

/// Lo que se hace con un pedido: lo mismo en «Lo que no puede faltar» y en el
/// chat del asistente.
mixin StockOrderActions<T extends StatefulWidget> on State<T> {
  StockNeedsController get stockNeeds;

  /// El chat donde quedó escrito un pedido: cuando sale, la lista cambia.
  ChatProvider? _chats;
  String? _writtenIn;

  @override
  void dispose() {
    _chats?.removeListener(_chatChanged);
    super.dispose();
  }

  /// Deja el pedido escrito en el chat del proveedor. Lo manda una persona, y
  /// desde que sale cuenta como «viene». Devuelve si quedó escrito.
  Future<bool> writeStockOrder(StockOrder order) async {
    final chatId = order.chatId;
    if (chatId == null) return false;
    final chats = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    final greeting = _greeting(order.supplierId);
    final ids = await stockNeeds.ask(order, inChat: true);
    if (ids == null) {
      stockToast('No se pudo preparar');
      return false;
    }
    chats.setConversationDraft(
      chatId,
      order.message(greeting: await greeting),
      title: 'Pedido a ${order.supplier}',
      subtitle: 'Sin enviar',
    );
    if (mounted) _waitForChat(chats, chatId);
    // Quien lo escribió puede cerrar esto: la tabla igual se entera.
    if (order.jobs.isNotEmpty) {
      JobPartsService.shared.reloadWhenSent(chats, chatId);
    }
    toolbar.openChat(chatId, supplier: true);
    return true;
  }

  /// Ya se pidió, en su portal o por otro lado. Devuelve si quedó anotado.
  Future<bool> markStockOrdered(StockOrder order) async {
    final ids = await stockNeeds.ask(order, inChat: false);
    if (ids == null) {
      stockToast('No se guardó');
      return false;
    }
    stockToast(
      'Pedido a ${order.supplier}',
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () =>
            unawaited(stockNeeds.cancelAsks(order.supplierId, ids)),
      ),
    );
    return true;
  }

  void stockToast(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  /// Cómo se saluda a su vendedor, como lo dice su ficha.
  Future<String?> _greeting(String supplierId) async {
    try {
      return await context
          .read<MessagingService>()
          .getSupplierPrimaryContactGreeting(supplierId);
    } catch (error) {
      debugPrint('[StockNeeds] greeting: $error');
      return null;
    }
  }

  void _waitForChat(ChatProvider chats, String chatId) {
    _chats?.removeListener(_chatChanged);
    _writtenIn = chatId;
    _chats = chats..addListener(_chatChanged);
  }

  void _chatChanged() {
    final chats = _chats;
    final chatId = _writtenIn;
    if (chats == null || chatId == null) return;
    if (chats.getConversationDraft(chatId) != null) return;
    chats.removeListener(_chatChanged);
    _chats = null;
    _writtenIn = null;
    // El mensaje acaba de salir: la base lo ve al guardarse.
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) unawaited(stockNeeds.load());
    });
  }
}
