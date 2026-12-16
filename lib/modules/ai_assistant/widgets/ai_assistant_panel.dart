import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../../bikeshop/services/chat_review_controller.dart';
import '../../bikeshop/widgets/chat_review_view.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_view.dart';

/// El Asistente IA de la barra derecha y sus tres pestañas: «Hoy», lo que toca
/// hacer sin que nadie pregunte (dueño, 2026-12-16); la conversación con el
/// asistente; y «Claude en los chats» (dueño, 2026-12-10: «claude en los chats
/// debería estar disponible como un tab del asistente de IA»).
///
/// La última dibuja la misma [ChatReviewView] de la página `/taller/claude`.
/// Un trabajo se abre en el espacio de trabajo, un chat en los chats de la
/// barra, y de los dos se vuelve a la misma fila.
class AIAssistantPanel extends StatefulWidget {
  const AIAssistantPanel({super.key, required this.conversation});

  /// La conversación con el asistente, como la arma la barra.
  final Widget conversation;

  @override
  State<AIAssistantPanel> createState() => _AIAssistantPanelState();
}

class _AIAssistantPanelState extends State<AIAssistantPanel> {
  late final ChatReviewController _reviews =
      context.read<ChatReviewController>();
  late final ChatReviewPlace _place;

  /// La conversación se monta la primera vez que se mira y desde ahí sigue
  /// montada: cambiar de pestaña no borra lo que se estaba escribiendo.
  bool _conversationOpened = false;

  @override
  void initState() {
    super.initState();
    final toolbar = context.read<RightToolbarService>();
    final saved =
        toolbar.panelSession<ChatReviewPlace>(ToolbarTool.aiAssistant);
    _place = saved ?? ChatReviewPlace();
    if (saved == null) {
      toolbar.savePanelSession(ToolbarTool.aiAssistant, _place);
    }
    // El número de la pestaña se lee también desde la conversación.
    _reviews.attach();
  }

  @override
  void dispose() {
    _reviews.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toolbar = context.watch<RightToolbarService>();
    final pending = context.select<ChatReviewController, int>(
      (reviews) => reviews.pendingCount,
    );
    final urgent = context.select<AgentTodayController, int>(
      (today) => today.urgentCount,
    );
    final tab = toolbar.assistantTab;
    final talking = tab == AssistantTab.conversation;
    _conversationOpened |= talking;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: VbViewTabs<AssistantTab>(
              value: tab,
              onChanged: toolbar.selectAssistantTab,
              tabs: [
                VbViewTab(
                  value: AssistantTab.today,
                  label: 'Hoy',
                  count: urgent,
                ),
                const VbViewTab(
                  value: AssistantTab.conversation,
                  label: 'Asistente',
                ),
                VbViewTab(
                  value: AssistantTab.chats,
                  label: 'Claude en los chats',
                  count: pending,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_conversationOpened)
                Offstage(
                  offstage: !talking,
                  child: TickerMode(
                    enabled: talking,
                    child: ExcludeFocus(
                      excluding: !talking,
                      child: widget.conversation,
                    ),
                  ),
                ),
              if (tab == AssistantTab.today) const AgentTodayView(),
              if (tab == AssistantTab.chats)
                ChatReviewView(
                  place: _place,
                  openRoute: context
                      .read<WorkspaceManager>()
                      .pushActiveWorkspace<void>,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
