import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/messaging/widgets/entity_chat_sidebar.dart';

import '../support/silent_realtime.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  Widget sidebar(
    _RecordingMessagingService messaging, {
    String type = 'job',
    String id = 'job-1',
    String title = 'Trabajo #PG-00001',
    bool deferred = false,
  }) {
    return Provider<MessagingService>.value(
      value: messaging,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 800,
            child: Align(
              alignment: Alignment.centerRight,
              child: EntityChatSidebar(
                entityType: type,
                entityId: id,
                entityTitle: title,
                deferLoadingUntilExpanded: deferred,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('collapsed deferred sidebar performs no inbox work until opened',
      (tester) async {
    final messaging = _RecordingMessagingService();
    await tester.pumpWidget(sidebar(messaging, deferred: true));
    await tester.pumpAndSettle();

    expect(messaging.contextReads, 0);
    expect(messaging.conversationReads, 0);
    expect(messaging.subscriptions, 0);

    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    expect(messaging.contextReads, 1);
    expect(messaging.conversationReads, 0);
    expect(messaging.byIds, isEmpty);
    expect(messaging.titleReads, ['PG-00001']);
    expect(messaging.subscriptions, 1);
    expect(find.text('No hay conversaciones'), findsOneWidget);
  });

  testWidgets(
      'el vínculo visible tiene prioridad y al desaparecer vuelve el folio',
      (tester) async {
    final messaging = _RecordingMessagingService()
      ..linked = {'actual'}
      ..byTitle = {'antiguo', 'otro'};
    await tester.pumpWidget(sidebar(messaging,
        type: 'invoice', id: 'invoice-1', title: 'Factura #FV-00001'));
    await tester.pumpAndSettle();

    expect(messaging.byIds, [
      {'actual'}
    ]);
    expect(messaging.titleReads, isEmpty);
    expect(find.text('1'), findsOneWidget);

    // Un id vinculado puede dejar de verse por permisos.
    messaging.hidden.add('actual');
    messaging.onUpdate!();
    messaging.onUpdate!();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(messaging.contextReads, 2);
    expect(messaging.titleReads, ['FV-00001']);
    expect(messaging.byIds.last, {'antiguo', 'otro'});
    expect(find.text('2'), findsOneWidget);

    messaging.linked = {'nuevo'};
    messaging.onUpdate!();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(messaging.byIds.last, {'nuevo'});
    expect(messaging.titleReads, hasLength(1));
    expect(find.text('1'), findsOneWidget);
    expect(messaging.conversationReads, 0);
  });

  testWidgets(
      'una lectura tardía no publica ni pide los chats del trabajo anterior',
      (tester) async {
    final pending = Completer<Set<String>>();
    final messaging = _RecordingMessagingService()
      ..delayedContext = pending
      ..linked = {'nuevo'};
    await tester.pumpWidget(sidebar(messaging));
    expect(messaging.contextReads, 1);
    await tester
        .pumpWidget(sidebar(messaging, id: 'job-2', title: 'Otro trabajo'));
    pending.complete({'anterior'});
    await tester.pumpAndSettle();

    expect(messaging.contextReads, 2);
    expect(messaging.byIds, [
      {'nuevo'}
    ]);
    expect(messaging.conversationReads, 0);
    expect(messaging.titleReads, isEmpty);
    expect(find.text('1'), findsOneWidget);
  });
}

class _RecordingMessagingService extends MessagingService {
  int contextReads = 0;
  int conversationReads = 0;
  int subscriptions = 0;
  Set<String> linked = {};
  Set<String> byTitle = {};
  final hidden = <String>{};
  final byIds = <Set<String>>[];
  final titleReads = <String>[];
  Completer<Set<String>>? delayedContext;
  VoidCallback? onUpdate;

  @override
  Future<Set<String>> getConversationIdsForContext({
    required String contextType,
    required String contextId,
  }) async {
    contextReads++;
    final pending = delayedContext;
    delayedContext = null;
    if (pending != null) return pending.future;
    return linked;
  }

  @override
  Future<Set<String>> getConversationIdsByTitle(String identifier) async {
    titleReads.add(identifier);
    return byTitle;
  }

  @override
  Future<List<Conversation>> getConversationsByIds(
    Set<String> conversationIds, {
    String? type,
    bool includeContextHints = true,
  }) async {
    byIds.add(conversationIds);
    return [
      for (final id in conversationIds.difference(hidden))
        Conversation(
          id: id,
          type: 'support',
          channel: 'whatsapp',
          title: id,
          updatedAt: DateTime.utc(2026, 12, 19),
          participantIds: const [],
        ),
    ];
  }

  @override
  Future<List<Conversation>> getConversations({
    String? type,
    bool includeContextHints = true,
  }) async {
    conversationReads++;
    return const <Conversation>[];
  }

  @override
  RealtimeChannel subscribeToConversationsUpdates(
    VoidCallback onUpdate, {
    ValueChanged<MessageReceiptRealtimeUpdate>? onMessageReceiptUpdate,
  }) {
    subscriptions++;
    this.onUpdate = onUpdate;
    return Supabase.instance.client.channel('deferred-sidebar-test');
  }
}
