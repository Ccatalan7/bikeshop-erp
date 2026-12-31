import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_controller.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_service.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';
import 'package:vinabike_erp/shared/services/realtime_health.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/fake_realtime_server.dart';
import '../support/silent_realtime.dart';

const _topic = 'messaging:tienda';

class _Service extends MessagingService {
  _Service(SupabaseClient client) : super(client: client);

  @override
  String? get currentUserId => 'aurora';
}

/// Con la señal de los trabajos andando.
class _Jobs extends ConversationJobsService {
  _Jobs(SupabaseClient client) : super(client: client);

  @override
  Future<Future<void> Function()?> watch(
          void Function(PostgresChangePayload change) onChange) async =>
      () async {};
}

/// La base con un chat de WhatsApp: contesta lo que se le pide, lo anota, y
/// avisa sus cambios como `broadcast_messaging_change`.
class _Base {
  _Base({required this.saysWhat}) {
    client = SupabaseClient(
      'http://localhost:54321',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      realtimeClientOptions: RealtimeClientOptions(transport: server.open),
      httpClient: MockClient((request) async {
        final path = request.url.pathSegments.last;
        asked.add(path);
        // Cada viaje se demora, como desde la tienda.
        await Future<void>.delayed(const Duration(milliseconds: 120));
        final answer = _answer(path, request);
        return http.Response.bytes(
          utf8.encode(jsonEncode(answer)),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  /// Con la migración 20261231850000.
  final bool saysWhat;
  final server = FakeRealtimeServer();
  late final SupabaseClient client;
  final asked = <String>[];
  final messages = <Map<String, dynamic>>[];
  int readThrough = 0;

  Map<String, dynamic> get _chat => {
        'id': 'chat',
        'type': 'support',
        'channel': 'whatsapp',
        'status': 'active',
        'updated_at': messages.last['created_at'],
        'last_message_at': messages.last['created_at'],
        'staff_last_read_message_sequence': readThrough,
        if (readThrough > 0)
          'staff_last_read_at': messages[readThrough - 1]['created_at'],
        'conversation_participants': <Object>[],
        'conversation_contexts': <Object>[],
      };

  List<Object> get _unread => [
        {
          'conversation_id': 'chat',
          'unread_count': messages
              .where((row) =>
                  row['message_direction'] == 'inbound' &&
                  (row['message_sequence'] as int) > readThrough)
              .length,
        }
      ];

  List<Object> get _latest => messages.reversed.take(3).toList();

  Object _answer(String path, http.Request request) {
    switch (path) {
      case 'inbox_conversations_v1' || 'inbox_conversations_by_ids_v1':
        return [_chat];
      case 'conversation_unread_counts' || 'inbox_unread_counts_by_ids_v1':
        return _unread;
      case 'inbox_latest_messages_v1':
        return _latest;
      case 'inbox_changes_v1':
        return {
          'conversations': [_chat],
          'unread': _unread,
          'latest': _latest
        };
      case 'messages':
        final ids = request.url.queryParameters['id'];
        return [
          for (final row in messages.reversed)
            if (ids == null || ids.contains('"${row['id']}"')) row
        ];
      case 'mark_conversation_read':
        readThrough = messages.last['message_sequence'] as int;
        unawaited(Future(() => _read()));
        return <String, Object>{};
      case 'staff_names_v1':
        return <String, Object>{};
      default:
        return <Object>[];
    }
  }

  /// Las señales se pierden en el camino.
  bool deaf = false;

  void _say(Map<String, dynamic> payload) {
    if (!deaf) server.send(_topic, payload);
  }

  void _chatMoved({int? through}) {
    if (saysWhat && through == null) return;
    _say({
      'table': 'conversations',
      'operation': 'update',
      'conversation_id': 'chat',
      if (saysWhat) 'read_through': through,
    });
  }

  void _read() {
    _say({
      'table': 'conversation_participants',
      'operation': 'update',
      'conversation_id': 'chat',
    });
    _chatMoved(through: readThrough);
  }

  void _message(String operation) => _say({
        'table': 'messages',
        'operation': operation,
        'conversation_id': 'chat',
        'message_id': messages.last['id'],
        'external_status': messages.last['external_status'],
        if (saysWhat) 'message_sequence': messages.last['message_sequence'],
      });

  void write(String direction, {String? status}) {
    final number = messages.length + 1;
    messages.add({
      'id': 'm$number',
      'conversation_id': 'chat',
      'content': 'Mensaje $number',
      'type': 'text',
      'metadata': {'external_provider': 'whatsapp'},
      'sender_id': direction == 'outbound' ? 'benito' : null,
      'message_direction': direction,
      'external_status': status,
      'message_sequence': number,
      'created_at': DateTime.utc(2026, 12, 31, 15, number).toIso8601String(),
    });
  }

  /// Entra uno del cliente.
  void arrives() {
    write('inbound');
    _chatMoved();
    _message('insert');
  }

  /// Sale uno del taller, con lo que va pasando mientras se entrega.
  Future<void> leaves() async {
    write('outbound', status: 'queued');
    readThrough = messages.length;
    _chatMoved(through: readThrough);
    _message('insert');
    await _pause();
    // El envío vuelve a escribir la fila del chat.
    _chatMoved();
    for (final status in ['accepted', 'sent', 'delivered', 'read']) {
      await _pause();
      messages.last['external_status'] = status;
      messages.last['external_message_id'] = 'wamid.1';
      _message('update');
    }
  }
}

Future<void> _pause() =>
    Future<void>.delayed(const Duration(milliseconds: 350));

/// Cuántas lecturas cuesta un WhatsApp en un aparato que tiene la app abierta
/// (R-392). El 2026-12-31, en el Mac de la tienda: 17 por uno que entra y 21
/// por uno que sale con ese chat abierto; 7 y 11 en los demás.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  late _Base base;
  late ChatProvider chats;
  late TenantService tenant;
  late ConversationJobsController jobs;
  final window = Object();

  /// El aviso de este computador, como `NotificationService` y `main.dart`.
  Future<void> rings() async {
    final notices = NotificationService()
      ..setForegroundPresentationPolicy(
          window,
          (message) => !chats.isConversationVisible(
              message.data['conversation_id'] as String));
    await TenantBroadcastHub.instance.listen(
      client: base.client,
      topic: _topic,
      onEvent: (signal) async {
        if (!notices.mayRingHere(signal)) return;
        final rows = await base.client
            .from('messages')
            .select()
            .inFilter('id', [signal['message_id'] as String]);
        final row = rows.single;
        if (row['message_direction'] == 'inbound') {
          chats.applyIncomingNotification(RemoteMessage(data: row));
        }
      },
    );
  }

  void franja() => jobs.messagesChanged(chats.messagesForConversation('chat'));

  Future<void> start({required bool open, required bool saysWhat}) async {
    base = _Base(saysWhat: saysWhat)..write('inbound');
    base.readThrough = 1;
    tenant = TenantService.testing(
      currentUserId: () => 'aurora',
      profileLookup: (_) async => [
        {'tenant_id': 'tienda', 'role': 'admin', 'is_active': true},
      ],
    );
    chats = ChatProvider.forInbox(_Service(base.client), tenant);
    jobs = ConversationJobsController(
      conversationId: 'chat',
      service: _Jobs(base.client),
      refreshDelay: const Duration(milliseconds: 100),
    );
    addTearDown(() async {
      NotificationService().clearForegroundPresentationPolicy(window);
      chats.removeListener(franja);
      jobs.dispose();
      chats.dispose();
      tenant.dispose();
      await TenantBroadcastHub.instance.reset();
      RealtimeHealth.instance.detachForTest();
      await base.client.dispose();
    });
    unawaited(chats.synchronizeSessionScope(clearBeforeResolution: true));
    await base.server.joined(_topic);
    await until(() => chats.conversations.isNotEmpty);
    await rings();
    if (open) {
      chats.updateConversationView(
          owner: base, conversationId: 'chat', visible: true);
      await until(() => chats.messagesForConversation('chat').isNotEmpty);
      unawaited(jobs.load());
      unawaited(jobs.watch());
      franja();
      chats.addListener(franja);
    }
    await _pause();
    await _pause();
    base.asked.clear();
  }

  test('el computador sólo lee los mensajes que puede avisar', () {
    final notices = NotificationService();
    addTearDown(() => notices.clearForegroundPresentationPolicy(window));
    notices.setForegroundPresentationPolicy(
        window, (message) => message.data['conversation_id'] != 'a la vista');
    bool rings(String chat, {String operation = 'insert', String? status}) =>
        notices.mayRingHere({
          'table': 'messages',
          'operation': operation,
          'conversation_id': chat,
          'message_id': 'm1',
          'external_status': status,
        });
    expect(rings('otro'), isTrue);
    expect(rings('a la vista'), isFalse);
    expect(rings('otro', status: 'queued'), isFalse, reason: 'sale del taller');
    expect(rings('otro', operation: 'update'), isFalse);
    expect(
        notices.mayRingHere({'table': 'conversations', 'operation': 'insert'}),
        isFalse);
  });

  Map<String, int> counted() {
    final by = <String, int>{};
    for (final path in base.asked) {
      by[path] = (by[path] ?? 0) + 1;
    }
    debugPrint('${base.asked.length} lecturas: $by');
    return by;
  }

  /// Lo que pasó mientras este aparato no oía: lo del cliente se leyó en otro,
  /// el taller contestó, y el cliente volvió a escribir.
  void missed() {
    base
      ..deaf = true
      ..readThrough = base.messages.length
      ..write('outbound', status: 'read')
      ..readThrough = base.messages.length
      ..write('inbound')
      ..deaf = false;
  }

  Map<String, Object?> listed() {
    final chat = chats.conversations.single;
    return {'sin leer': chat.unreadCount, 'último': chat.lastMessageId};
  }

  List<String> shown() => [
        for (final message in chats.messagesForConversation('chat'))
          '${message.id} ${message.metadata['external_status'] ?? ''}'.trim()
      ];

  test('se corta la conexión: al volver, la lista lee lo que faltó', () async {
    await start(open: false, saysWhat: true);
    base.arrives();
    await until(() => listed()['sin leer'] == 1);
    base.server.drop();
    missed();
    await until(() => listed()['último'] == 'm4',
        within: const Duration(seconds: 15));
    // Ni «leído hasta el segundo» ni los dos mensajes avisaron.
    expect(listed(), {'sin leer': 1, 'último': 'm4'});
  }, timeout: const Timeout(Duration(seconds: 40)));

  test(
      'se corta con el chat abierto: al volver están los mensajes y los vistos',
      () async {
    await start(open: true, saysWhat: true);
    base.write('outbound', status: 'sent');
    base.messages.last['external_message_id'] = 'wamid.1';
    base._message('insert');
    await until(() => shown().contains('m2 sent'));
    base.server.drop();
    base.messages.last['external_status'] = 'read';
    missed();
    await until(() => shown().length == 4, within: const Duration(seconds: 15));
    expect(shown(), ['m1', 'm2 read', 'm3 read', 'm4']);
    await until(() => listed()['último'] == 'm4');
    await until(() => listed()['sin leer'] == 0);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('se pierden los avisos sin cortarse: al abrir el chat está todo',
      () async {
    await start(open: false, saysWhat: true);
    base.arrives();
    await until(() => listed()['último'] == 'm2');
    await _pause();
    missed();
    await _pause();
    expect(listed(), {'sin leer': 1, 'último': 'm2'}, reason: 'nadie avisó');
    chats.updateConversationView(
        owner: base, conversationId: 'chat', visible: true);
    await until(() => shown().length == 4);
    expect(shown(), ['m1', 'm2', 'm3 read', 'm4']);
    await until(() => base.asked.contains('mark_conversation_read'));
    await until(() => listed()['último'] == 'm4');
    expect(listed(), {'sin leer': 0, 'último': 'm4'});
  });

  for (final (next, unread) in [('visto', 1), ('leído', 0), ('mensaje', 2)]) {
    test('se pierde el aviso de uno, y lo delata otro: $next', () async {
      await start(open: false, saysWhat: true);
      missed();
      switch (next) {
        case 'visto':
          base.write('outbound', status: 'delivered');
          base._message('update');
        case 'leído':
          base.readThrough = base.messages.length;
          base._read();
        case 'mensaje':
          base.arrives();
      }
      await until(() => listed()['último'] == base.messages.last['id']);
      await _pause();
      expect(listed()['sin leer'], unread);
    });
  }

  for (final saysWhat in [true, false]) {
    final which = saysWhat ? '' : ', con la base de antes';

    test('entra uno con el chat abierto$which', () async {
      await start(open: true, saysWhat: saysWhat);
      base.arrives();
      await until(() => chats.messagesForConversation('chat').length == 2);
      await _pause();
      await _pause();
      expect(chats.conversations.single.unreadCount, 0);
      expect(chats.conversations.single.lastMessageId, 'm2');
      expect(counted(), {
        'messages': 1,
        'mark_conversation_read': 1,
        'inbox_changes_v1': saysWhat ? 1 : 2,
      });
    });

    test('entra uno sin ese chat abierto$which', () async {
      await start(open: false, saysWhat: saysWhat);
      base.arrives();
      await until(() => chats.conversations.single.unreadCount == 1);
      await _pause();
      await _pause();
      expect(chats.conversations.single.unreadCount, 1);
      // Uno para avisarlo, y la fila de la lista.
      expect(counted(), {'messages': 1, 'inbox_changes_v1': 1});

      // Lo lee otra persona, en otro aparato.
      base.asked.clear();
      base.readThrough = 2;
      base._read();
      await until(() => chats.conversations.single.unreadCount == 0);
      await _pause();
      expect(counted(), saysWhat ? isEmpty : {'inbox_changes_v1': 1});
    });

    for (final open in [true, false]) {
      test('sale uno ${open ? 'con' : 'sin'} ese chat abierto$which', () async {
        await start(open: open, saysWhat: saysWhat);
        await base.leaves();
        await _pause();
        await _pause();
        expect(chats.conversations.single.lastMessageId, 'm2');
        expect(chats.conversations.single.lastMessageExternalStatus, 'read');
        if (open) {
          expect(
              chats
                  .messagesForConversation('chat')
                  .last
                  .metadata['external_status'],
              'read');
        }
        expect(counted(), {
          // Al guardarse y al aceptarlo WhatsApp; los vistos se pintan solos.
          if (open) 'messages': 2,
          'inbox_changes_v1': saysWhat ? 1 : 2,
        });
      });
    }
  }
}
