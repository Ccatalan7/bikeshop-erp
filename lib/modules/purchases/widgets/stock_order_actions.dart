import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/services/workspace_manager.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/utils/shop_time.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/messaging_service.dart';
import '../../bikeshop/services/job_parts_service.dart';
import '../services/ali_purchase_tabs.dart';
import '../services/stock_needs_controller.dart';
import '../services/supplier_dues_service.dart';

/// Cómo se llama un pedido escrito y sin mandar en el chat del proveedor.
String stockOrderDraftTitle(StockOrder order) => 'Pedido a ${order.supplier}';

/// Lo que se hace con un pedido: lo mismo en «Lo que no puede faltar», en «Hoy» y
/// en el chat del asistente.
mixin StockOrderActions<T extends StatefulWidget> on State<T> {
  StockNeedsController get stockNeeds;

  @override
  void initState() {
    super.initState();
    stockNeeds.addListener(_stockNotice);
  }

  void _stockNotice() {
    final message = stockNeeds.takeNotice();
    if (message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stockToast(message);
      });
    }
  }

  Future<void> openStockCart(String id) async {
    final route = '/purchases/cart/${Uri.encodeComponent(id)}';
    final spaces = context.read<WorkspaceManager?>();
    if (spaces != null) {
      await spaces.pushActiveWorkspace<void>(route);
    } else {
      await context.push<void>(route);
    }
    if (mounted) unawaited(stockNeeds.load());
  }

  /// Abre la confirmación de AliExpress con todo ese pedido adentro. Nulo si el
  /// pedido no se compra ahí, o si hoy nada se puede comprar.
  VoidCallback? aliPurchaseOf(StockOrder order) {
    final spaces = context.read<WorkspaceManager?>();
    final now = shopNow();
    if (spaces == null ||
        !aliPurchaseSteps(stockNeeds, order, now: now)
            .any((step) => step.exact)) {
      return null;
    }
    return () {
      if (!openAliOrder(spaces, stockNeeds, order, now: now)) {
        stockToast('No se pudo abrir AliExpress');
      }
    };
  }

  /// El chat donde quedó escrito un pedido: cuando sale, la lista cambia.
  ChatProvider? _chats;
  String? _writtenIn;

  @override
  void dispose() {
    stockNeeds.removeListener(_stockNotice);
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
    final dues = SupplierDuesService.shared;
    final owed = dues.load();
    final ids = await stockNeeds.ask(order, inChat: true);
    if (ids == null) {
      stockToast('No se pudo preparar');
      return false;
    }
    final message = order.message(
      greeting: await greeting,
      dues: await owed.then((_) => dues.of(order.supplierId)),
    );
    final title = stockOrderDraftTitle(order);
    // Un pedido anterior sin mandar se reemplaza; otra cosa que ya estaba
    // preparada para ese chat se conserva.
    final before = chats.getConversationDraft(chatId);
    final kept = before == null || before.title == title ? '' : before.body;
    chats.setConversationDraft(
      chatId,
      kept.isEmpty || message.contains(kept) ? message : '$kept\n\n$message',
      title: title,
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
      // Con una acción, Flutter lo deja pegado si no se le dice que no.
      ..showSnackBar(
          SnackBar(content: Text(message), action: action, persist: false));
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
