import 'dart:math' as math;

import '../../../shared/services/right_toolbar_service.dart';
import '../models/conversation.dart';
import '../services/team_chats.dart';

/// En qué bandeja de la barra vive un chat. Los del equipo tienen la suya
/// cuando `team_chat_mode` está encendido; apagado van con los de clientes.
ToolbarTool chatInboxOf(Conversation chat) => chat.isSupplierConversation
    ? ToolbarTool.supplierMessages
    : chat.isInternal && TeamChats.shared.on
        ? ToolbarTool.team
        : ToolbarTool.messages;

/// Lo que espera en [inbox]: lo sin leer y las solicitudes por aceptar. En la
/// del equipo, también una pregunta ya leída que nadie contestó.
int chatInboxCount(Iterable<Conversation> chats, ToolbarTool inbox) {
  var count = 0;
  for (final chat in chats) {
    if (chatInboxOf(chat) != inbox) continue;
    final asks = chat.type == 'support' && chat.status == 'pending';
    count += asks ? math.max(1, chat.unreadCount) : chat.unreadCount;
  }
  return inbox == ToolbarTool.team
      ? math.max(count, TeamChats.shared.asksMe)
      : count;
}
