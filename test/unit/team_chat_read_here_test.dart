import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reaction.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/silent_realtime.dart';

/// Un chat del equipo abierto en el computador del taller cuenta como leído sólo
/// si su dueño sigue ahí. Todo inventado.
class _Chats extends Fake implements MessagingService {
  _Chats(this.chat);

  final Conversation chat;
  final timeline = StreamController<List<Message>>.broadcast();

  /// Hasta qué mensaje se dijo que se leyó.
  final read = <String>[];

  @override
  String? get currentUserId => 'aurora';

  @override
  Future<List<Conversation>> getConversations(
          {String? type, bool includeContextHints = true}) async =>
      [chat];

  @override
  Future<List<Conversation>> getConversationsByIds(Set<String> conversationIds,
          {String? type, bool includeContextHints = true}) async =>
      [chat];

  @override
  Future<List<Message>> getRecentMessages(String conversationId,
          {int limit = 60}) async =>
      [];

  @override
  Stream<List<Message>> getMessagesStream(String conversationId,
          {String? staffTenantId, Stream<void>? missed}) =>
      timeline.stream;

  @override
  Stream<Map<String, List<MessageReaction>>> getReactionsStream(
          String conversationId,
          {String? staffTenantId}) =>
      const Stream.empty();

  @override
  Future<void> markAsRead(String conversationId,
          {required String readThroughMessageId}) async =>
      read.add(readThroughMessageId);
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
  final owner = Object();
  late _Chats service;
  late ChatProvider chats;
  late TenantService tenant;

  Message said(int minute) => Message(
        id: 'm$minute',
        conversationId: 'chat',
        senderId: 'benito',
        content: 'Mensaje $minute',
        type: 'text',
        metadata: const {},
        createdAt: DateTime.utc(2026, 1, 1, 12, minute),
      );

  Future<void> open({required bool internal}) async {
    service = _Chats(Conversation(
      id: 'chat',
      type: internal ? 'internal' : 'support',
      channel: internal ? 'internal' : 'whatsapp',
      status: 'active',
      updatedAt: DateTime.utc(2026, 1, 1, 12),
      participantIds: const ['aurora', 'benito'],
    ));
    tenant = TenantService.testing(
        currentUserId: () => null, profileLookup: (_) async => []);
    chats = ChatProvider.forInbox(service, tenant);
    await chats.loadConversations();
    chats.updateConversationView(
        owner: owner, conversationId: 'chat', visible: true);
  }

  Future<void> arrive(List<Message> messages) async {
    service.timeline.add(messages);
    await pumpEventQueue();
  }

  tearDown(() {
    NotificationService().teamMessagesAreElsewhere = null;
    chats.dispose();
    tenant.dispose();
  });

  test('si ya salió, lo que le escriben no queda visto', () async {
    var gone = false;
    NotificationService().teamMessagesAreElsewhere = () async => gone;
    await open(internal: true);
    await arrive([said(1)]);
    expect(service.read, ['m1']);

    gone = true;
    await arrive([said(2), said(1)]);
    expect(service.read, ['m1'], reason: 'está en su celular');

    // Vuelve, y lo ve.
    gone = false;
    chats.updateConversationView(
        owner: owner, conversationId: 'chat', visible: true);
    await pumpEventQueue();
    expect(service.read, ['m1', 'm2']);
  });

  test('dos avisos seguidos lo marcan una sola vez', () async {
    NotificationService().teamMessagesAreElsewhere = () async => false;
    await open(internal: true);
    service.timeline
      ..add([said(1)])
      ..add([said(1)]);
    await pumpEventQueue();
    expect(service.read, ['m1']);
  });

  test('el chat con un cliente se marca como siempre', () async {
    NotificationService().teamMessagesAreElsewhere = () async => true;
    await open(internal: false);
    await arrive([said(1)]);
    expect(service.read, ['m1']);
  });
}
