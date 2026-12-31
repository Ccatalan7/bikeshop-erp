import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_changes.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/realtime_health.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';
import 'package:vinabike_erp/shared/services/tenant_table_changes.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_realtime_server.dart';

/// 2026-12-04: los oyentes del hub no leían ningún aviso.
///
/// El SDK entrega a `onBroadcast` el mensaje completo del canal
/// (`{type, event, payload, meta}`) y lo que mandó la base viene adentro, en
/// `payload`. El hub pasaba el mensaje tal cual y cada oyente buscaba `table`,
/// `operation` o `record` un nivel más arriba. Cada oyente tenía sus pruebas,
/// todas en verde: le pasaban el contenido ya sacado del mensaje. Aquí el
/// aviso entra por el socket, como lo manda el servidor, y se mira qué recibe
/// quien escucha.
void main() {
  late FakeRealtimeServer server;
  late SupabaseClient client;
  late Future<http.Response> Function(http.Request request) answer;

  setUp(() {
    server = FakeRealtimeServer();
    answer = (request) async => http.Response('{}', 503);
    client = SupabaseClient(
      'http://localhost:54321',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      realtimeClientOptions: RealtimeClientOptions(transport: server.open),
      httpClient: MockClient((request) => answer(request)),
    );
  });

  tearDown(() async {
    await TenantBroadcastHub.instance.reset();
    RealtimeHealth.instance.detachForTest();
    await client.dispose();
  });

  test('quien escucha recibe lo que mandó la base, sin el mensaje que lo trae',
      () async {
    final received = <Map<String, dynamic>>[];
    await TenantBroadcastHub.instance.listen(
      client: client,
      topic: 'messaging:tienda',
      onEvent: received.add,
    );
    await server.joined('messaging:tienda');

    server.send('messaging:tienda', {
      'event_id': 'aviso-1',
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-1',
      'conversation_id': 'chat-1',
      'external_status': null,
    });
    await until(() => received.isNotEmpty);

    expect(received.single, {
      'event_id': 'aviso-1',
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-1',
      'conversation_id': 'chat-1',
      'external_status': null,
      'id': realtimeMessageId,
    });
  });

  test('el SDK todavía entrega el mensaje completo', () async {
    // Si este caso falla, el SDK ya entrega sólo lo que mandó la base y
    // broadcastPayloadOf debe salir del hub: sacaría dos veces.
    final delivered = <Map<String, dynamic>>[];
    client
        .channel('directo', opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(event: 'changed', callback: delivered.add)
        .subscribe();
    await server.joined('directo');

    server.send('directo', {'table': 'products', 'operation': 'update'});
    await until(() => delivered.isNotEmpty);

    expect(delivered.single['type'], 'broadcast');
    expect(delivered.single['event'], 'changed');
    expect(delivered.single['payload'], {
      'table': 'products',
      'operation': 'update',
      'id': realtimeMessageId,
    });
    expect(delivered.single.containsKey('table'), isFalse);
  });

  test('un mensaje sin lo que mandó la base no llega a nadie', () async {
    final received = <Map<String, dynamic>>[];
    await TenantBroadcastHub.instance.listen(
      client: client,
      topic: 'messaging:tienda',
      onEvent: received.add,
    );
    await server.joined('messaging:tienda');

    server
        .sendRaw('messaging:tienda', {'type': 'broadcast', 'event': 'changed'});
    server.send('messaging:tienda', {'table': 'conversations'});
    await until(() => received.isNotEmpty);

    expect(
        received.single, {'table': 'conversations', 'id': realtimeMessageId});
  });

  test('la bandeja lee sólo el mensaje de un «entregado», no todo de nuevo',
      () async {
    var reloads = 0;
    final receipts = <MessageReceiptRealtimeUpdate>[];
    final service = MessagingService(client: client);
    await service.subscribeToTenantMessagingUpdates(
      tenantId: 'tienda',
      onUpdate: () => reloads += 1,
      onMessageReceiptUpdate: receipts.add,
    );
    await server.joined('messaging:tienda');

    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'update',
      'message_id': 'mensaje-1',
      'conversation_id': 'chat-1',
      'external_status': 'delivered',
    });
    await until(() => receipts.isNotEmpty);

    expect(receipts.single.messageId, 'mensaje-1');
    expect(receipts.single.conversationId, 'chat-1');
    expect(receipts.single.externalStatus, 'delivered');
    expect(reloads, 0);

    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-2',
      'conversation_id': 'chat-1',
      'external_status': null,
    });
    await until(() => reloads > 0);

    expect(reloads, 1);
    expect(receipts, hasLength(1));
  });

  test('la bandeja distingue un hilo, un recibo y un aviso sin destino',
      () async {
    var reloads = 0;
    final ids = <String>[];
    final receipts = <MessageReceiptRealtimeUpdate>[];
    await MessagingService(client: client).subscribeToTenantMessagingUpdates(
      tenantId: 'tienda',
      onUpdate: () => reloads++,
      onConversationUpdate: ids.add,
      onMessageReceiptUpdate: receipts.add,
    );
    await server.joined('messaging:tienda');

    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'conversation_id': 'chat-1',
      'message_id': 'mensaje-1',
    });
    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'update',
      'conversation_id': 'chat-1',
      'message_id': 'mensaje-1',
      'external_status': 'read',
    });
    server.send('messaging:tienda', {
      'table': 'conversation_participants',
      'operation': 'delete',
      'conversation_id': 'chat-2',
    });
    server.send('messaging:tienda', {
      'table': 'conversations',
      'operation': 'update',
      'conversation_id': 'chat-3',
    });
    for (final value in [null, ' ', 99]) {
      server.send('messaging:tienda', {
        'table': 'conversations',
        'operation': 'update',
        'conversation_id': value,
      });
    }
    await until(() => ids.length + receipts.length + reloads >= 7);
    expect(ids, ['chat-1', 'chat-2', 'chat-3']);
    expect(receipts.single.messageId, 'mensaje-1');
    expect(reloads, 3);
  });

  test('un chat abierto se lee de nuevo cuando cambia un mensaje suyo',
      () async {
    var reads = 0;
    answer = (request) async {
      if (!request.url.path.endsWith('/rest/v1/messages')) {
        return http.Response('{}', 503);
      }
      reads += 1;
      return http.Response(
        '[]',
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    };
    final service = MessagingService(client: client);
    final open = service
        .getMessagesStream('chat-1', staffTenantId: 'tienda')
        .listen((_) {});
    addTearDown(open.cancel);
    await server.joined('messaging:tienda');
    // Al abrirlo y al quedar unido al tema.
    await until(() => reads == 2);

    // De otro chat, y de este pero no un mensaje: no se lee.
    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-9',
      'conversation_id': 'chat-2',
      'external_status': null,
    });
    server.send('messaging:tienda', {
      'table': 'conversations',
      'operation': 'update',
      'conversation_id': 'chat-1',
    });
    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-1',
      'conversation_id': 'chat-1',
      'external_status': null,
    });
    await until(() => reads == 3);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(reads, 3);
  });

  test('un chat abierto lee sólo el mensaje que cambió, y lo último al volver',
      () async {
    // Con el tema ya andando, como en el ERP: lo escucha la bandeja.
    await MessagingService(client: client)
        .subscribeToTenantMessagingUpdates(tenantId: 'tienda', onUpdate: () {});
    await server.joined('messaging:tienda');
    await until(() => TenantBroadcastHub.instance.isLive('messaging:tienda'));

    final asked = <String>[];
    answer = (request) async {
      if (!request.url.path.endsWith('/rest/v1/messages')) {
        return http.Response('{}', 503);
      }
      final query = request.url.queryParameters;
      asked.add(query['id'] ?? 'los ${query['limit']} últimos');
      return http.Response('[]', 200,
          headers: {'content-type': 'application/json'}, request: request);
    };
    final open = MessagingService(client: client)
        .getMessagesStream('chat-1', staffTenantId: 'tienda')
        .listen((_) {});
    addTearDown(open.cancel);
    await until(() => asked.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(asked, ['los 250 últimos'], reason: 'no se perdió nada: una vez');

    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'message_id': 'mensaje-1',
      'conversation_id': 'chat-1',
      'external_status': null,
    });
    await until(() => asked.length == 2);
    expect(asked.last, 'in.("mensaje-1")');

    // Se corta dos veces seguidas: las dos se pone al día.
    for (final reads in [3, 4]) {
      server.drop();
      await until(() => asked.length == reads,
          within: const Duration(seconds: 12));
      expect(asked.last, 'los 40 últimos');
    }
  });

  test('un aviso, una pregunta y un visto no hacen leer la bandeja', () async {
    final said = <String>[];
    await MessagingService(client: client).subscribeToTenantMessagingUpdates(
      tenantId: 'tienda',
      onUpdate: () => said.add('todo'),
      onConversationUpdate: (id) => said.add('bandeja $id'),
      onTeamUpdate: (id, {required isReceipt}) =>
          said.add('${isReceipt ? 'aviso' : 'pregunta'} $id'),
      onRead: (id, {through}) =>
          said.add('leído $id${through == null ? '' : ' hasta $through'}'),
    );
    await server.joined('messaging:tienda');
    for (final (table, operation) in [
      ('messages', 'insert'),
      ('team_message_notices', 'update'),
      ('team_questions', 'insert'),
      ('conversation_participants', 'update'),
      ('conversation_participants', 'insert'),
    ]) {
      server.send('messaging:tienda', {
        'table': table,
        'operation': operation,
        'conversation_id': 'chat-1',
      });
    }
    // Uno con clientes dice hasta qué mensaje se leyó; sin ese número no se
    // sabe qué borrar.
    for (final through in [42, null]) {
      server.send('messaging:tienda', {
        'table': 'conversations',
        'operation': 'update',
        'conversation_id': 'chat-2',
        'read_through': through,
      });
    }
    await until(() => said.length >= 7);
    expect(said, [
      'bandeja chat-1',
      'aviso chat-1',
      'pregunta chat-1',
      'leído chat-1',
      'bandeja chat-1',
      'leído chat-2 hasta 42',
      'bandeja chat-2',
    ]);
  });

  test('quien quiere saber aparte de los mensajes, lo sabe', () async {
    final said = <String>[];
    await MessagingService(client: client).subscribeToTenantMessagingUpdates(
      tenantId: 'tienda',
      onUpdate: () => said.add('todo'),
      onConversationUpdate: (id) => said.add('cambió $id'),
      onMessage: (id) => said.add('mensaje $id'),
    );
    await server.joined('messaging:tienda');
    for (final (table, operation) in [
      ('messages', 'insert'),
      // Un audio que recibió su texto: es el mismo mensaje.
      ('messages', 'update'),
      ('conversations', 'insert'),
    ]) {
      server.send('messaging:tienda', {
        'table': table,
        'operation': operation,
        'conversation_id': 'chat-1',
      });
    }
    await until(() => said.length >= 3);
    expect(said, ['mensaje chat-1', 'cambió chat-1', 'cambió chat-1']);
  });

  test('Hoy junta los avisos del taller y del chat sin descargar las filas',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final paths = <String>[];
    answer = (request) async {
      paths.add(request.url.path);
      return http.Response(
          jsonEncode({'as_of': DateTime.now().toUtc().toIso8601String()}), 200);
    };
    final finance = FinancialProjectionRefreshCoordinator();
    addTearDown(finance.dispose);
    await finance.synchronizeTenant('tienda');
    final service = FakeAgentTodayService();
    final elapsed = Stopwatch()..start();
    var jump = Duration.zero;
    const scope = ErpAuthorityScopeKey(tenantId: 'tienda', userId: 'persona');
    final controller = AgentTodayController(
      service: service,
      now: () => FakeAgentTodayService.now.add(elapsed.elapsed + jump),
      remoteJitter: () => Duration.zero,
      scope: () => scope,
      changes: AgentTodayChanges(client, finance).listen,
    )
      ..watch()
      ..attach();
    addTearDown(controller.dispose);
    await server.joined('table-changes:tienda');
    await server.joined('messaging:tienda');
    await server.joined('erp-notifications:tienda:persona');
    expect(service.loads, 1);
    server.send('table-changes:tienda', {
      'table': 'mechanic_jobs',
      'operation': 'update',
      'count': 1,
      'rows': [
        {'id': 'uno'}
      ],
    });
    server.send('table-changes:tienda', {
      'table': 'online_orders',
      'operation': 'insert',
      'count': 70,
      'rows': null,
    });
    await until(() => service.loads == 2);
    controller.detach();
    jump += const Duration(minutes: 5);
    server.send('messaging:tienda', {
      'table': 'messages',
      'operation': 'insert',
      'conversation_id': 'chat',
    });
    await until(() => service.loads == 3);
    jump += const Duration(minutes: 5);
    server.send('erp-notifications:tienda:persona', {
      'operation': 'insert',
      'record': {'type': 'day_closed'},
    });
    await until(() => service.loads == 4);
    jump += const Duration(minutes: 5);
    finance.recordCommitted(const FinancialProjectionChange(
      kind: FinancialProjectionChangeKind.journalEntry,
      origin: FinancialProjectionChangeOrigin.remoteRealtime,
      tenantId: 'tienda',
    ));
    await until(() => service.loads == 5);
    finance.recordLifecycleResume();
    server.send('table-changes:tienda', {
      'table': 'email_push_subscriptions',
      'operation': 'update',
      'rows': null,
    });
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(service.loads, 5);
    expect(paths.every((path) => path.endsWith('/table_changes_since_v1')),
        isTrue);
    controller.unwatch();
    await until(() => TenantBroadcastHub.instance.openTopics == 0);
  });

  test('una lista en vivo se entera del cambio de su tabla', () async {
    final changes = <PostgresChangePayload>[];
    var reloads = 0;
    final subscription = await TenantTableChanges.instance.listen(
      client: client,
      tenantId: 'tienda',
      table: 'products',
      onChange: changes.add,
      onReload: () => reloads += 1,
      reader: (table, ids, columns) async => [
        for (final id in ids) {'id': id, 'name': 'Cámara 29'},
      ],
    );
    addTearDown(subscription.unsubscribe);
    await server.joined('table-changes:tienda');

    // De otra tabla: no es de esta lista.
    server.send('table-changes:tienda', {
      'table': 'customers',
      'operation': 'update',
      'count': 1,
      'rows': [
        {'id': 'cliente-1'},
      ],
    });
    server.send('table-changes:tienda', {
      'table': 'products',
      'operation': 'update',
      'count': 1,
      'rows': [
        {'id': 'producto-1'},
      ],
    });
    await until(() => changes.isNotEmpty);

    expect(changes.single.table, 'products');
    expect(changes.single.eventType, PostgresChangeEvent.update);
    expect(changes.single.newRecord, {'id': 'producto-1', 'name': 'Cámara 29'});
    expect(reloads, 0);
  });

  test(
      'al volver de un corte se le pregunta a la base y relee sólo quien cambió',
      () async {
    final asked = <Object?>[];
    answer = (request) async {
      if (!request.url.path.endsWith('/rest/v1/rpc/table_changes_since_v1')) {
        return http.Response('{}', 503);
      }
      final since = (jsonDecode(request.body) as Map)['p_since'];
      asked.add(since);
      return http.Response(
        jsonEncode({
          'as_of': DateTime.now().toUtc().toIso8601String(),
          'complete': true,
          'changes': [
            if (since != null)
              {
                'table': 'products',
                'operation': 'update',
                'count': 1,
                'rows': [
                  {'id': 'producto-9'},
                ],
              },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    };
    var productReloads = 0;
    var customerReloads = 0;
    final products = await TenantTableChanges.instance.listen(
      client: client,
      tenantId: 'tienda',
      table: 'products',
      readRows: false,
      onChange: (_) {},
      onReload: () => productReloads += 1,
    );
    addTearDown(products.unsubscribe);
    final customers = await TenantTableChanges.instance.listen(
      client: client,
      tenantId: 'tienda',
      table: 'customers',
      readRows: false,
      onChange: (_) {},
      onReload: () => customerReloads += 1,
    );
    addTearDown(customers.unsubscribe);
    await server.joined('table-changes:tienda');
    // La hora de la base, para saber desde cuándo contar.
    await until(() => asked.isNotEmpty);
    expect(asked.single, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    server.drop();
    // El SDK vuelve a conectar y a unir el tema por su cuenta.
    await until(
      () => productReloads > 0,
      within: const Duration(seconds: 12),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(server.connections, 2);
    expect(asked, hasLength(2), reason: 'una sola pregunta para los dos');
    expect(asked.last, isA<String>());
    expect(productReloads, 1);
    expect(customerReloads, 0, reason: 'nada suyo cambió: no lee');
  });

  test('lo de una persona llega por su propio tema', () async {
    final changes = <PostgresChangePayload>[];
    final subscription = await TenantTableChanges.instance.listenForUser(
      client: client,
      userId: 'persona-1',
      table: 'smart_tasks',
      userColumn: 'assigned_to',
      readRows: false,
      onChange: changes.add,
    );
    addTearDown(subscription.unsubscribe);
    await server.joined('my-table-changes:persona-1');

    server.send('my-table-changes:persona-1', {
      'table': 'smart_tasks',
      'operation': 'insert',
      'count': 1,
      'rows': [
        {'id': 'tarea-1', 'assigned_to': 'persona-1'},
      ],
    });
    await until(() => changes.isNotEmpty);

    expect(changes.single.eventType, PostgresChangeEvent.insert);
    expect(changes.single.newRecord['id'], 'tarea-1');
  });
}
