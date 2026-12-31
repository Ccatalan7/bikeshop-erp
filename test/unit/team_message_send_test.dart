import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/models/message_delivery_state.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reaction.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/message_outbox.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/silent_realtime.dart';

Message _said(int number, {String from = 'benito'}) => Message(
      id: 'm$number',
      conversationId: 'chat',
      senderId: from,
      content: 'Mensaje $number',
      type: 'text',
      metadata: const {},
      createdAt: DateTime.now().add(Duration(minutes: number)),
      messageSequence: number,
      isMe: from == 'aurora',
    );

/// Un chat de Aurora con Benito. Todo inventado.
class _Chats extends Fake implements MessagingService {
  final timeline = StreamController<List<Message>>.broadcast();
  int last = 1;
  int unread = 0;

  /// Lo que se mandó, y cómo termina cada envío.
  final sent = <Map<String, dynamic>>[];
  Completer<void>? answer;

  List<OutgoingMessage> left = [];
  final again = <String>[];
  final forgotten = <String>[];
  final inboxReads = <Set<String>?>[];

  /// Cuántas veces se le dijo al chat abierto que le falta algo.
  int missedTold = 0;

  @override
  String? get currentUserId => 'aurora';

  Conversation get _chat => Conversation(
        id: 'chat',
        type: 'internal',
        channel: 'internal',
        status: 'active',
        updatedAt: DateTime.now(),
        lastMessageAt: DateTime.now(),
        lastMessageId: 'm$last',
        lastMessageSequence: last,
        unreadCount: unread,
        participantIds: const ['aurora', 'benito'],
      );

  @override
  Future<List<Conversation>> getConversations(
      {String? type, bool includeContextHints = true}) async {
    inboxReads.add(null);
    return [_chat];
  }

  @override
  Future<List<Conversation>> getConversationsByIds(Set<String> conversationIds,
      {String? type, bool includeContextHints = true}) async {
    inboxReads.add(conversationIds);
    return [_chat];
  }

  @override
  Future<List<Message>> getRecentMessages(String conversationId,
          {int limit = 60}) async =>
      [];

  @override
  Stream<List<Message>> getMessagesStream(String conversationId,
      {String? staffTenantId, Stream<void>? missed}) {
    missed?.listen((_) => missedTold++);
    return timeline.stream;
  }

  @override
  Stream<Map<String, List<MessageReaction>>> getReactionsStream(
          String conversationId,
          {String? staffTenantId}) =>
      const Stream.empty();

  @override
  Future<void> markAsRead(String conversationId,
      {required String readThroughMessageId}) async {}

  @override
  Future<void> sendMessage({
    required String conversationId,
    required String content,
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? threadRootMessageId,
  }) async {
    sent.add({'content': content, 'metadata': metadata});
    await answer?.future;
  }

  @override
  Future<List<OutgoingMessage>> messagesLeftToSend() async => left;

  @override
  Future<void> sendAgain(OutgoingMessage message) async {
    again.add(message.key);
    await answer?.future;
  }

  @override
  Future<void> forgetUnsent(OutgoingMessage message) async =>
      forgotten.add(message.key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  void run(
      void Function(FakeAsync clock, _Chats service, ChatProvider chats) body) {
    fakeAsync((clock) {
      final service = _Chats();
      final tenant = TenantService.testing(
          currentUserId: () => null, profileLookup: (_) async => []);
      final chats = ChatProvider.forInbox(service, tenant);
      unawaited(chats.loadConversations());
      clock.flushMicrotasks();
      try {
        body(clock, service, chats);
      } finally {
        chats.dispose();
        tenant.dispose();
        clock.elapse(const Duration(seconds: 5));
      }
    });
  }

  MessageDeliveryStage stage(ChatProvider chats) =>
      MessageDeliveryState.fromMessage(
              chats.messagesForConversation('chat').last)
          .stage;

  test('la burbuja aparece al tiro; el reloj, sólo si se demora', () {
    run((clock, service, chats) {
      final answer = service.answer = Completer<void>();
      unawaited(chats.sendMessage('Hola', conversationId: 'chat'));
      clock.flushMicrotasks();
      expect(chats.messagesForConversation('chat').single.content, 'Hola');
      expect(stage(chats), MessageDeliveryStage.none);
      clock.elapse(const Duration(milliseconds: 1100));
      expect(stage(chats), MessageDeliveryStage.pending);
      answer.complete();
      clock.flushMicrotasks();
      expect(stage(chats), MessageDeliveryStage.none);
      expect(service.sent.single['metadata'], isNot(contains('pending')),
          reason: 'el reloj es de este equipo');
    });
  });

  test('uno que sale rápido nunca muestra el reloj', () {
    run((clock, service, chats) {
      unawaited(chats.sendMessage('Hola', conversationId: 'chat'));
      clock.elapse(const Duration(seconds: 3));
      expect(stage(chats), MessageDeliveryStage.none);
    });
  });

  test('lo que está saliendo va al final aunque el reloj esté atrasado', () {
    run((clock, service, chats) {
      chats.setActiveConversation('chat');
      service.timeline.add([_said(30)]);
      clock.flushMicrotasks();
      service.answer = Completer<void>();
      unawaited(chats.sendMessage('Voy', conversationId: 'chat'));
      clock.flushMicrotasks();
      expect(
          chats
              .messagesForConversation('chat')
              .map((message) => message.content),
          ['Mensaje 30', 'Voy']);
    });
  });

  test('lo que quedó de antes vuelve a su chat y sale; lo viejo espera', () {
    run((clock, service, chats) {
      OutgoingMessage left(String key, String text, Duration ago) =>
          OutgoingMessage(
            key: key,
            id: key,
            conversationId: 'chat',
            content: text,
            metadata: {'client_message_id': key},
            writtenAt: DateTime.now().subtract(ago),
          );
      service.left = [
        left('temp-viejo', 'De anteayer', const Duration(days: 2)),
        left('temp-1', 'De recién', const Duration(minutes: 3)),
      ];
      final answer = service.answer = Completer<void>();
      unawaited(chats.resumeUnsentMessages());
      clock.flushMicrotasks();
      expect(service.again, ['temp-1']);
      expect(chats.messagesForConversation('chat').single.content, 'De recién');
      expect(stage(chats), MessageDeliveryStage.pending);
      expect(service.forgotten, ['temp-viejo']);
      expect(chats.getConversationDraft('chat')?.body, 'De anteayer');

      // La base lo rechaza: también vuelve a la persona.
      answer.completeError(
          const PostgrestException(message: 'no', code: '42501'));
      clock.flushMicrotasks();
      expect(chats.messagesForConversation('chat'), isEmpty);
      expect(
          chats.getConversationDraft('chat')?.body, 'De anteayer\n\nDe recién');
    });
  });

  test('si la lista trae algo que el chat abierto no tiene, él lo busca', () {
    run((clock, service, chats) {
      chats.setActiveConversation('chat');
      service.timeline.add([_said(1)]);
      clock.flushMicrotasks();
      unawaited(chats.loadConversations());
      clock.flushMicrotasks();
      expect(service.missedTold, 0);

      service.last = 2;
      unawaited(chats.loadConversations());
      clock.flushMicrotasks();
      expect(service.missedTold, 1);
    });
  });

  test('que el otro lo leyó no relee la bandeja; con algo por leer aquí, sí',
      () {
    TeamPeople.shared =
        TeamPeople(me: () => 'aurora', read: () async => const {'chat': true});
    final asked = <String>[];
    TeamChats.shared = TeamChats(call: (name, params) async {
      asked.add(name);
      return {'mode': 'on', 'people': const []};
    });
    addTearDown(() {
      TeamPeople.shared = TeamPeople();
      TeamChats.shared = TeamChats();
    });
    run((clock, service, chats) {
      unawaited(TeamPeople.shared.refresh());
      clock.flushMicrotasks();
      final stop = TeamChats.shared.watch('chat');
      clock.flushMicrotasks();
      asked.clear();
      final before = service.inboxReads.length;

      chats.conversationRead('chat');
      clock.elapse(const Duration(seconds: 1));
      expect(service.inboxReads, hasLength(before));
      expect(asked, ['team_chat_v1', 'team_inbox_v1']);

      // Salió el aviso de un mensaje: sólo lo que va bajo él.
      asked.clear();
      TeamChats.shared.changed('chat', receipt: true);
      clock.elapse(const Duration(seconds: 1));
      expect(asked, ['team_chat_v1']);

      service.unread = 1;
      unawaited(chats.loadConversations());
      clock.flushMicrotasks();
      final full = service.inboxReads.length;
      chats.conversationRead('chat');
      clock.elapse(const Duration(seconds: 1));
      expect(service.inboxReads.skip(full), [
        {'chat'}
      ]);
      stop();
    });
  });
}
