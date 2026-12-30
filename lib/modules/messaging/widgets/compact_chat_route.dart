import 'package:flutter/material.dart';

import '../models/conversation.dart';
import 'chat_window.dart';
import 'compact_messaging_viewport.dart';
import '../../../shared/services/return_navigation.dart';

export 'compact_messaging_viewport.dart';

/// Una conversación a pantalla completa en compacto.
///
/// **Por qué existe.** El módulo empujaba `ChatWindow` como un
/// `MaterialPageRoute` pelado: sin `Scaffold`, sin barra y sin nadie que
/// consumiera el inset superior. `ChatWindow` pinta su propio encabezado desde
/// el borde del viewport, así que el nombre del contacto y sus chips quedaban
/// debajo del reloj, la señal y la batería del sistema.
///
/// Un hijo a pantalla completa **fuera del shell** tiene que traer su propio
/// contrato de inset. Eso es esta clase, y no
/// un `SafeArea` suelto en `ChatWindow`: la misma ventana se compone embebida
/// dentro del rail derecho y de la bitácora, donde el inset ya lo consumió el
/// shell y volver a consumirlo dejaría un hueco.
class CompactChatRoute extends StatelessWidget {
  const CompactChatRoute({
    super.key,
    required this.conversation,
    this.initialThreadRootMessageId,
  });

  final Conversation conversation;
  final String? initialThreadRootMessageId;

  @override
  Widget build(BuildContext context) {
    return CompactMessagingViewport(
      child: ChatWindow(
        conversation: conversation,
        compact: true,
        initialThreadRootMessageId: initialThreadRootMessageId,
        headerLeading: IconButton(
          key: const ValueKey('compact-chat-back'),
          tooltip: 'Volver a mensajes',
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              ReturnNavigation.close(context, fallbackRoute: '/chat'),
        ),
      ),
    );
  }
}
