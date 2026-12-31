import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/messaging/widgets/entity_chat_sidebar.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/silent_realtime.dart';

const _person = '00000000-0000-4000-8000-000000000001';

class _Messaging extends MessagingService {
  int linkReads = 0;
  final chatReads = <Set<String>>[];
  Set<String> linked = {'suyo'};
  late void Function(Map<String, dynamic> signal) says;

  @override
  Future<Set<String>> getConversationIdsForContext({
    required String contextType,
    required String contextId,
  }) async {
    linkReads++;
    return linked;
  }

  @override
  Future<List<Conversation>> getConversationsByIds(
    Set<String> conversationIds, {
    String? type,
    bool includeContextHints = true,
  }) async {
    chatReads.add(conversationIds);
    return [
      for (final id in conversationIds)
        Conversation(
          id: id,
          type: 'support',
          channel: 'whatsapp',
          title: id,
          updatedAt: DateTime.utc(2026, 12, 31),
          participantIds: const [],
        ),
    ];
  }

  @override
  Future<TenantBroadcastListener> subscribeToTenantMessagingUpdates({
    required String tenantId,
    required VoidCallback onUpdate,
    ValueChanged<String>? onConversationUpdate,
    ValueChanged<String>? onMessage,
    void Function(String conversationId, {required bool isReceipt})?
        onTeamUpdate,
    void Function(String conversationId, {int? through})? onRead,
    ValueChanged<MessageReceiptRealtimeUpdate>? onMessageReceiptUpdate,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
  }) {
    says = (signal) => MessagingService.readMessagingSignal(
          signal,
          onUpdate: onUpdate,
          onConversationUpdate: onConversationUpdate,
          onMessage: onMessage,
          onTeamUpdate: onTeamUpdate,
          onRead: onRead,
          onMessageReceiptUpdate: onMessageReceiptUpdate,
        );
    // Sin socket: la prueba habla por [says].
    return Completer<TenantBroadcastListener>().future;
  }
}

/// El panel de chat de una factura abierta (2026-12-31): buscaba sus chats con
/// cada mensaje de cualquier otro.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
      httpClient: MockClient((request) async => http.Response(
            jsonEncode([
              {'tenant_id': 'tienda', 'role': 'admin', 'permissions': {}}
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          )),
    );
    final expires =
        DateTime.now().add(const Duration(hours: 4)).millisecondsSinceEpoch ~/
            1000;
    String part(Map<String, Object?> value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
          '${part({'sub': _person, 'exp': expires})}.x',
      'refresh_token': 'inventado',
      'token_type': 'bearer',
      'expires_in': 14400,
      'expires_at': expires,
      'user': {
        'id': _person,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'taller@example.invalid',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
    expect(await TenantService().getTenantId(), 'tienda');
  });

  testWidgets('sólo atiende sus chats, y busca otros si uno cambió de verdad',
      (tester) async {
    final messaging = _Messaging();
    await tester.pumpWidget(Provider<MessagingService>.value(
      value: messaging,
      child: const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 800,
            child: EntityChatSidebar(
              entityType: 'invoice',
              entityId: 'factura',
              entityTitle: 'Factura #FV-00001',
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(messaging.linkReads, 1);
    expect(messaging.chatReads, [
      {'suyo'}
    ]);

    Future<void> hears(String chat, String table, String operation,
        [Map<String, Object?> more = const {}]) async {
      messaging.says({
        'table': table,
        'operation': operation,
        'conversation_id': chat,
        ...more,
      });
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    // Lo de los demás chats: un mensaje, y alguien que lo leyó.
    await hears('ajeno', 'messages', 'insert');
    await hears('ajeno', 'conversations', 'update', {'read_through': 7});
    await hears('ajeno', 'conversation_participants', 'update');
    expect(messaging.linkReads, 1);
    expect(messaging.chatReads, hasLength(1));

    // Un mensaje en el suyo: se lee ese chat, no de quién es.
    await hears('suyo', 'messages', 'insert');
    expect(messaging.linkReads, 1);
    expect(messaging.chatReads, hasLength(2));

    // Vinculan otro a esta factura.
    messaging.linked = {'suyo', 'ajeno'};
    await hears('ajeno', 'conversations', 'update');
    expect(messaging.linkReads, 2);
    expect(messaging.chatReads.last, {'ajeno'});
    expect(find.text('2'), findsOneWidget);
  });
}
