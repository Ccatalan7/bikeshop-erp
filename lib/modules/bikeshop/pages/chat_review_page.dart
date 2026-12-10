import 'package:flutter/material.dart';

import '../../../shared/widgets/main_layout.dart';
import '../widgets/chat_review_view.dart';

/// Taller › Claude en los chats, a página completa: el aviso de la campana y
/// el menú. La entrada de todos los días es la pestaña del Asistente IA de la
/// barra derecha, con esta misma vista.
class ChatReviewPage extends StatelessWidget {
  const ChatReviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      title: 'Claude en los chats',
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: const ChatReviewView(),
      ),
    );
  }
}
