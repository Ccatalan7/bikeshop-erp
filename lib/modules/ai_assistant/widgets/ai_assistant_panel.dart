import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/vb_view_tabs.dart';
import '../../bikeshop/widgets/chat_review_view.dart';
import '../../tasks/widgets/today_handoff_page.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_view.dart';
import 'ai_assistant_settings_view.dart';

/// El Asistente IA de la barra derecha: «Hoy», lo que toca hacer sin que nadie
/// pregunte, y la conversación con el asistente (dueño, 2026-12-16).
///
/// Encima se abren dos páginas, con su nombre y su «volver» en el encabezado
/// de la barra: los ajustes y lo que Claude registró en los chats. Esta última
/// es la misma [ChatReviewView] de `/taller/claude`: un trabajo se abre en el
/// espacio de trabajo, un chat en los chats de la barra, y de los dos se vuelve
/// a la misma fila.
class AIAssistantPanel extends StatefulWidget {
  const AIAssistantPanel({super.key, required this.conversation});

  /// La conversación con el asistente, como la arma la barra.
  final Widget conversation;

  @override
  State<AIAssistantPanel> createState() => _AIAssistantPanelState();
}

class _AIAssistantPanelState extends State<AIAssistantPanel> {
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
  }

  void _openChats(ChatReviewSection section) {
    _place.section = section;
    context.read<RightToolbarService>().selectAssistantTab(AssistantTab.chats);
  }

  @override
  Widget build(BuildContext context) {
    final toolbar = context.watch<RightToolbarService>();
    final urgent = context.select<AgentTodayController, int>(
      (today) => today.urgentCount,
    );
    final tab = toolbar.assistantTab;
    final talking = tab == AssistantTab.conversation;
    _conversationOpened |= talking;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!tab.isPage)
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
              // Debajo de la ficha de una de sus cosas, la lista sigue donde
              // estaba: al volver se está en la misma fila.
              if (tab == AssistantTab.today ||
                  tab == AssistantTab.item ||
                  tab == AssistantTab.proof)
                AgentTodayView(
                  open: tab == AssistantTab.item,
                  showsProof: tab == AssistantTab.proof,
                ),
              if (tab == AssistantTab.settings)
                AIAssistantSettingsView(onOpenChats: _openChats),
              if (tab == AssistantTab.handoff) const TodayHandoffPage(),
              if (tab == AssistantTab.chats)
                ChatReviewView(
                  place: _place,
                  showsMode: false,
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
