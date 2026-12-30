import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../modules/messaging/models/conversation.dart';
import '../../modules/messaging/providers/chat_provider.dart';
import '../../modules/messaging/services/team_chats.dart';
import '../../modules/messaging/services/team_desk.dart';
import '../../modules/messaging/services/team_people.dart';
import '../../modules/messaging/widgets/chat_window.dart';
import '../../modules/messaging/widgets/team_chat_parts.dart';
import '../../modules/messaging/widgets/team_inbox_list.dart';
import '../services/right_toolbar_service.dart';
import 'conversation_inbox_host.dart';
import 'vb_notice.dart';

/// Los mensajes entre quienes trabajan aquí: una persona, una fila; se toca y
/// se escribe. Existe con `team_chat_mode` encendido
/// (docs/architecture/mensajes-del-equipo.md).
class QuickTeamMessagesPanel extends StatefulWidget {
  const QuickTeamMessagesPanel({
    super.key,
    this.onConversationVisibilityChanged,
  });

  /// Avisa a quien la hospeda que se abrió o cerró una conversación, para que
  /// pueda cederle la altura.
  final ValueChanged<bool>? onConversationVisibilityChanged;

  @override
  State<QuickTeamMessagesPanel> createState() => _QuickTeamMessagesPanelState();
}

class _QuickTeamMessagesPanelState extends State<QuickTeamMessagesPanel>
    with ConversationInboxHost<QuickTeamMessagesPanel> {
  /// La persona cuyo chat se está creando.
  String? _openingId;

  @override
  ToolbarTool get inboxTool => ToolbarTool.team;

  @override
  void onConversationVisibilityChanged(bool visible) =>
      widget.onConversationVisibilityChanged?.call(visible);

  @override
  Future<void> loadInboxData() => Future.wait([
        TeamChats.shared.lookAtTeam(),
        TeamDesk.shared.refresh(),
      ]);

  @override
  void initState() {
    super.initState();
    initInboxHost();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    didChangeInboxDependencies();
  }

  @override
  void dispose() {
    disposeInboxHost();
    super.dispose();
  }

  Future<void> _open(TeamRow row) async {
    final chatId = row.chatId;
    if (chatId != null) {
      openConversationInPanel(chatId);
      context.read<ChatProvider>().setActiveConversation(chatId);
      return;
    }
    if (_openingId != null) return;
    setState(() => _openingId = row.person.userId);
    final provider = context.read<ChatProvider>();
    try {
      await provider.createInternalChat(row.person.userId);
      final created = provider.activeConversationId;
      if (!mounted || created == null) return;
      await provider.ensureConversationListed(created);
      if (mounted) openConversationInPanel(created);
      unawaited(TeamChats.shared.lookAtTeam());
    } catch (error) {
      debugPrint('Team chat not opened: ${error.runtimeType}');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            const SnackBar(content: Text('No se pudo abrir el chat.')));
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  void _openGroup(Conversation group) {
    openConversationInPanel(group.id);
    context.read<ChatProvider>().setActiveConversation(group.id);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ChatProvider>();
    final open = provider.conversations
        .where((chat) => chat.id == selectedConversationId)
        .firstOrNull;
    final awaiting =
        open == null && isAwaitingConversation(selectedConversationId);
    // Con la lista ya cargada, un chat que no está en ella no se espera más.
    if (selectedConversationId != null &&
        open == null &&
        !awaiting &&
        provider.conversations.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final id = selectedConversationId;
        if (mounted && id != null) returnToInbox(id);
      });
    }
    announceConversationVisibility(open != null || awaiting);
    if (awaiting) return buildAwaitingConversation();
    if (open != null) {
      return ChatWindow(
        conversation: open,
        compact: true,
        onSystemBack: () => leaveConversation(open.id),
        initialThreadRootMessageId: selectedThreadRootMessageId,
        headerLeading: IconButton(
          key: const ValueKey('team-back-to-inbox'),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: backLabel(inbox: 'Volver al equipo'),
          onPressed: () => leaveConversation(open.id),
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([TeamChats.shared, TeamDesk.shared]),
      builder: (context, _) => _buildList(context, provider),
    );
  }

  Widget _buildList(BuildContext context, ChatProvider provider) {
    final rows = TeamChats.shared.rows;
    if (TeamDesk.shared.away) {
      return Column(children: [
        TeamDeskList(rows: rows),
        const Expanded(child: TeamCover()),
      ]);
    }
    final listed = rows.isNotEmpty || TeamChats.shared.listed;
    if (!listed || !TeamDesk.shared.known) {
      if (listed || !TeamChats.shared.failed || isRefreshing) {
        return const Center(child: CircularProgressIndicator());
      }
      return Align(
        alignment: Alignment.topCenter,
        child: VbNotice(
          title: 'No se pudo cargar el equipo',
          tone: VbNoticeTone.danger,
          action: TextButton(
            key: const ValueKey('team-inbox-retry'),
            onPressed: refreshInbox,
            child: const Text('Reintentar'),
          ),
        ),
      );
    }
    final groups = [
      for (final chat in provider.conversations)
        if (chat.isInternal &&
            TeamPeople.shared.mateOf(chat) == null &&
            teamGroupIsAlive(chat, DateTime.now()))
          chat
    ];
    return RefreshIndicator(
      onRefresh: refreshInbox,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 20),
        children: [
          TeamInboxList(
            rows: rows,
            openingId: _openingId,
            onOpen: (row) => unawaited(_open(row)),
          ),
          if (groups.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 22, 4, 6),
              child: Text(
                'Grupos',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            TeamRows(children: [
              for (final group in groups)
                TeamGroupRow(
                  key: ValueKey('team-group-${group.id}'),
                  title: provider.getChatTitle(group),
                  words: group.lastMessageContent?.trim() ?? '',
                  at: group.lastMessageAt,
                  unread: group.unreadCount,
                  onOpen: () => _openGroup(group),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Un grupo sin movimiento en dos meses no ocupa lugar en el panel: sigue en
/// Mensajería, y vuelve aquí solo cuando alguien escribe.
@visibleForTesting
bool teamGroupIsAlive(Conversation group, DateTime now) =>
    group.unreadCount > 0 ||
    now.difference(group.lastMessageAt ?? group.updatedAt).inDays < 60;
