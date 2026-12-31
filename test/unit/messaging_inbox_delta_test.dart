import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';

class _Inbox extends MessagingService {
  _Inbox(SupabaseClient client) : super(client: client);

  String? actor = 'staff';
  @override
  String? get currentUserId => actor;
}

Map<String, dynamic> _row(String id) => {
      'id': id,
      'type': 'support',
      'channel': 'whatsapp',
      'created_by': 'author-$id',
      'updated_at': '2026-12-12T10:00:00Z',
      'conversation_participants': [
        {'user_id': 'staff'},
      ],
      'conversation_contexts': [
        {'context_type': 'job', 'context_id': 'job-$id', 'is_primary': true},
      ],
    };

http.Response _json(Object value, {int status = 200}) => http.Response(
      jsonEncode(value),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

String _path(http.Request request) => request.url.pathSegments.last;
Map<String, dynamic> _params(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

/// Lo que `inbox_changes_v1` junta: cada parte se contesta por su nombre.
const _parts = {
  'conversations': 'inbox_conversations_by_ids_v1',
  'unread': 'inbox_unread_counts_by_ids_v1',
  'latest': 'inbox_latest_messages_v1',
};

http.Response _together(
    http.Request request, http.Response Function(http.Request) respond) {
  final answer = <String, Object?>{};
  for (final MapEntry(:key, value: name) in _parts.entries) {
    final part = http.Request('POST', request.url.resolve(name))
      ..body = request.body;
    final response = respond(part);
    if (response.statusCode != 200) return response;
    answer[key] = jsonDecode(utf8.decode(response.bodyBytes));
  }
  return _json(answer);
}

void main() {
  late _Inbox service;
  late List<http.Request> calls;
  late http.Response Function(http.Request) respond;
  late bool oldBase;

  setUp(() {
    calls = [];
    oldBase = false;
    final client = SupabaseClient(
      'http://localhost:54321',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls.add(request);
        final response = _path(request) != 'inbox_changes_v1'
            ? respond(request)
            : oldBase
                ? _json({'code': 'PGRST202', 'message': 'no está'}, status: 404)
                : _together(request, respond);
        return http.Response.bytes(response.bodyBytes, response.statusCode,
            request: request, headers: response.headers);
      }),
    );
    addTearDown(client.dispose);
    service = _Inbox(client);
  });

  test('el delta arma la misma fila y sólo completa los chats visibles',
      () async {
    respond = (request) {
      switch (_path(request)) {
        case 'inbox_conversations_v1':
          return _json([_row('a'), _row('b')]);
        case 'inbox_conversations_by_ids_v1':
          return _json([_row('a')]);
        case 'conversation_unread_counts':
        case 'inbox_unread_counts_by_ids_v1':
          return _json([
            {'conversation_id': 'a', 'unread_count': 4},
          ]);
        case 'inbox_latest_messages_v1':
          return _json([
            {
              'conversation_id': 'a',
              'message_sequence': 9,
              'type': 'text',
              'id': 'ultimo',
              'content': '¿Llegó?',
            },
            {'conversation_id': 'a', 'id': 'anterior'},
          ]);
        case 'whatsapp_conversation_bindings':
          return _json([
            {'conversation_id': 'a', 'contact_name': 'Contacto A'},
          ]);
        case 'customers':
          return _json([]);
        case 'inbox_context_hint_rows_v1':
          return _json({
            'mechanic_jobs': [
              {'id': 'job-a', 'job_number': 'PG-01001'},
            ],
          });
        default:
          throw StateError(_path(request));
      }
    };

    final full = await service.getConversations(type: 'support');
    expect(full, hasLength(2));
    expect(calls.map(_path), contains('conversation_unread_counts'));
    calls.clear();
    final delta =
        await service.getConversationsByIds({'a', 'removed'}, type: 'support');
    final row = delta.single;
    expect(row.id, 'a');
    expect(row.unreadCount, 4);
    expect(row.lastMessageId, 'ultimo');
    expect(row.lastMessageContent, '¿Llegó?');
    expect(row.lastMessageSequence, full.first.lastMessageSequence);
    expect(row.participantIds, full.first.participantIds);
    expect(row.creatorName, 'Contacto A');
    expect(row.contextHint?.jobNumber, 'PG-01001');
    expect(row.contextHint?.toJson(), full.first.contextHint?.toJson());

    final byPath = {for (final call in calls) _path(call): call};
    expect(calls, hasLength(4));
    expect(_params(byPath['inbox_changes_v1']!), {
      'p_type': 'support',
      'p_conversation_ids': ['a', 'removed'],
    });
    expect(_params(byPath['inbox_context_hint_rows_v1']!)['p_conversation_ids'],
        ['a']);
    expect(
        _params(byPath['inbox_context_hint_rows_v1']!)['p_job_ids'], ['job-a']);
    expect(
        byPath['whatsapp_conversation_bindings']!
            .url
            .queryParameters['conversation_id'],
        'in.("a")');
    expect(byPath['customers']!.url.queryParameters['auth_user_id'],
        'in.("author-a")');
  });

  test('el chat muestra el trabajo terminado que nadie ha retirado', () async {
    Future<String?> shown(String newest, String older) async {
      respond = (request) => switch (_path(request)) {
            'inbox_conversations_by_ids_v1' => _json([
                {..._row('a'), 'context_type': null, 'context_id': null},
              ]),
            'inbox_context_hint_rows_v1' => _json({
                'bindings': [
                  {'conversation_id': 'a', 'customer_id': 'cliente'},
                ],
                'customers': [
                  {'id': 'cliente', 'name': 'Cliente'},
                ],
                'mechanic_jobs': [
                  {
                    'id': 'nuevo',
                    'customer_id': 'cliente',
                    'job_number': 'NUEVO',
                    'status': newest,
                    'status_updated_at': '2026-12-26T12:00:00Z',
                  },
                  {
                    'id': 'antiguo',
                    'customer_id': 'cliente',
                    'job_number': 'ANTIGUO',
                    'status': older,
                    'status_updated_at': '2026-11-02T12:00:00Z',
                  },
                ],
              }),
            _ => _json([]),
          };
      final rows = await service.getConversationsByIds({'a'});
      return rows.single.contextHint?.jobNumber;
    }

    expect(await shown('FINALIZADO', 'ENTREGADO'), 'NUEVO');
    expect(await shown('FINALIZADO', 'PENDIENTE'), 'NUEVO');
    expect(await shown('ENTREGADO', 'FINALIZADO'), 'ANTIGUO');
    expect(await shown('ENTREGADO', 'CANCELADO'), isNull);
  });

  test('vacío no pide nada y un chat invisible no genera lecturas secundarias',
      () async {
    respond = (_) => _json([]);
    expect(await service.getConversationsByIds({}), isEmpty);
    expect(calls, isEmpty);
    expect(await service.getConversationsByIds({'removed'}), isEmpty);
    expect(calls.map(_path), ['inbox_changes_v1']);
  });

  test('sin contexto, un chat que cambió es una sola pregunta', () async {
    respond = (call) => _json(switch (_path(call)) {
          'inbox_conversations_by_ids_v1' => [_row('a')],
          'inbox_unread_counts_by_ids_v1' => [
              {'conversation_id': 'a', 'unread_count': 2},
            ],
          _ => [
              {'conversation_id': 'a', 'id': 'ultimo', 'message_sequence': 9},
            ],
        });
    Future<(int, String?)> read() async {
      calls.clear();
      final chat = (await service
              .getConversationsByIds({'a'}, includeContextHints: false))
          .single;
      return (chat.unreadCount, chat.lastMessageId);
    }

    expect(await read(), (2, 'ultimo'));
    expect(calls.map(_path), ['inbox_changes_v1']);

    // Una base que todavía no la tiene contesta lo mismo, de a una.
    oldBase = true;
    expect(await read(), (2, 'ultimo'));
    expect(calls.map(_path),
        unorderedEquals(['inbox_changes_v1', ..._parts.values]));
  });

  test('una falla de lectura no se interpreta como chat eliminado', () async {
    for (final name in [
      'inbox_conversations_by_ids_v1',
      'inbox_latest_messages_v1',
      'inbox_unread_counts_by_ids_v1',
      'inbox_context_hint_rows_v1',
      'whatsapp_conversation_bindings',
      'customers',
    ]) {
      respond = (call) {
        if (_path(call) == name) {
          return _json({'code': '42501', 'message': 'error'}, status: 403);
        }
        if (_path(call) == 'inbox_conversations_by_ids_v1') {
          return _json([_row('a')]);
        }
        return _json([]);
      };
      await expectLater(service.getConversationsByIds({'a'}),
          throwsA(isA<PostgrestException>()),
          reason: name);
    }
  });

  test('descarta una respuesta de la sesión anterior antes de completar',
      () async {
    respond = (_) {
      service.actor = 'other';
      return _json([_row('a')]);
    };
    await expectLater(service.getConversationsByIds({'a'}), throwsStateError);
    expect(calls, hasLength(1));
  });

  test('un lote mayor que el tope de últimas vistas no pierde chats', () async {
    final ids = List.generate(501, (i) => 'a$i');
    respond = (call) {
      final batch =
          (_params(call)['p_conversation_ids'] as List).cast<String>();
      if (_path(call) == 'inbox_conversations_by_ids_v1') {
        return _json(batch.map(_row).toList());
      }
      return _json([]);
    };
    final result = await service.getConversationsByIds(ids.toSet(),
        includeContextHints: false);
    expect(result.map((c) => c.id), ids..sort());
    final batches =
        calls.map((call) => _params(call)['p_conversation_ids'] as List);
    expect(batches.every((batch) => batch.length <= 500), isTrue);
    expect(batches.expand((batch) => batch), unorderedEquals(ids));
  });

  test('el lateral busca sólo identificadores por folio, sin comodines',
      () async {
    respond = (_) => _json([
          {'id': 'a'},
        ]);
    expect(await service.getConversationIdsByTitle('FV-%'), isEmpty);
    expect(calls, isEmpty);
    expect(await service.getConversationIdsByTitle('pg-101'), {'a'});
    expect(_path(calls.single), 'conversations');
    expect(calls.single.url.queryParameters['select'], 'id');
    expect(calls.single.url.queryParameters['title'], 'ilike.%pg-101%');
  });
}
