import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

Conversation _chat(String id, int order,
    {int unread = 0,
    String? receipt,
    ConversationContextHint? hint,
    String? creator,
    String? name}) {
  final time = DateTime.utc(2026, 1, 1).add(Duration(minutes: order));
  return Conversation(
      id: id,
      type: 'support',
      channel: 'whatsapp',
      updatedAt: time,
      lastMessageAt: time,
      lastMessageId: 'm-$id-$order',
      lastMessageSequence: order,
      lastMessageExternalStatus: receipt,
      unreadCount: unread,
      contextHint: hint,
      createdBy: creator,
      creatorName: name,
      participantIds: const []);
}

class _Inbox extends Fake implements MessagingService {
  final rows = <String, Conversation>{};
  final reads = <Set<String>?>[];
  final filters = <String?>[];
  final prefetched = <String>[];
  Completer<void>? hold;
  bool fail = false;
  Map<String, String>? names;
  int namesAsked = 0;
  @override
  String? get currentUserId => null;

  @override
  Future<Map<String, String>> staffNames() async {
    namesAsked++;
    return names ?? (throw StateError('Sin conexión'));
  }

  Future<List<Conversation>> _read(Set<String>? ids, String? type) async {
    reads.add(ids);
    filters.add(type);
    final snapshot =
        rows.values.where((c) => ids == null || ids.contains(c.id)).toList();
    final pending = hold;
    hold = null;
    if (pending != null) await pending.future;
    if (fail) throw StateError('Sin conexión');
    return snapshot..sort(Conversation.compareActivity);
  }

  @override
  Future<List<Conversation>> getConversations(
          {String? type, bool includeContextHints = true}) =>
      _read(null, type);

  @override
  Future<List<Conversation>> getConversationsByIds(Set<String> conversationIds,
          {String? type, bool includeContextHints = true}) =>
      _read(conversationIds, type);

  @override
  Future<List<Message>> getRecentMessages(String conversationId,
      {int limit = 60}) async {
    prefetched.add(conversationId);
    return [];
  }

  /// Los mensajes que se leyeron por su visto.
  final receipts = <String>[];

  @override
  Future<Map<String, Message>> getMessagesByIds(
      Iterable<String> messageIds) async {
    receipts.addAll(messageIds);
    return {};
  }

  @override
  Future<Map<String, Message>> getLatestMessagesForConversations(
          Iterable<String> conversationIds) async =>
      {};
}

MessageReceiptRealtimeUpdate _receipt(int number, String status,
        {bool numbered = true}) =>
    MessageReceiptRealtimeUpdate(
        conversationId: 'a',
        messageId: 'm-a-$number',
        messageSequence: numbered ? number : null,
        externalStatus: status);

void _exercise(void Function(FakeAsync, _Inbox, ChatProvider) body) {
  fakeAsync((clock) {
    final service = _Inbox();
    final tenant = TenantService.testing(
        currentUserId: () => null, profileLookup: (_) async => []);
    final provider = ChatProvider.forInbox(service, tenant);
    try {
      body(clock, service, provider);
    } finally {
      provider.dispose();
      tenant.dispose();
      clock.flushMicrotasks();
    }
  });
}

void main() {
  const window = Duration(milliseconds: 100);

  test('una ráfaga lee los dos chats afectados y conserva los otros 39', () {
    _exercise((clock, service, provider) {
      for (var i = 0; i < 41; i++) {
        service.rows['c$i'] = _chat('c$i', i, unread: 1);
      }
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      final unchanged = provider.conversations.first;
      service.rows['c1'] = _chat('c1', 50, unread: 4);
      service.rows.remove('c2');
      for (var i = 0; i < 30; i++) {
        provider.conversationChanged(i.isEven ? 'c1' : 'c2');
      }
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, [
        null,
        {'c1', 'c2'}
      ]);
      expect(provider.conversations, hasLength(40));
      expect(provider.conversations.first.id, 'c1');
      expect(provider.conversations.first.unreadCount, 4);
      expect(provider.conversations[1], same(unchanged));
      expect(service.prefetched, ['c40', 'c39', 'c38']);
      for (var i = 0; i < 16; i++) {
        unawaited(provider.loadConversations());
        clock.flushMicrotasks();
      }
      expect(service.prefetched, hasLength(3));
    });
  });

  test('los nombres del equipo se leen una vez, y si fallan se piden de nuevo',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      expect(provider.isTenantStaffUser('u1'), isFalse);
      expect(provider.conversations, hasLength(1));

      service.names = {'u1': 'Ulpiano Cárcamo'};
      for (var i = 0; i < 3; i++) {
        unawaited(provider.loadConversations());
        clock.flushMicrotasks();
      }
      expect(service.namesAsked, 2);
      expect(provider.tenantUserDisplayName('u1'), 'Ulpiano Cárcamo');
      expect(provider.isTenantStaffUser('u1'), isTrue);
      expect(provider.isTenantStaffUser('u2'), isFalse);
    });
  });

  test('el mismo id que cambia en vuelo se vuelve a pedir junto con el nuevo',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations(type: 'support'));
      clock.flushMicrotasks();
      final held = service.hold = Completer<void>();
      provider.conversationChanged('a');
      clock.elapse(window);
      service.rows['a'] = _chat('a', 3, unread: 2);
      service.rows['b'] = _chat('b', 3);
      provider.conversationChanged('a');
      clock.elapse(window);
      provider.conversationChanged('b');
      clock.elapse(window);
      expect(service.reads, hasLength(2));
      held.complete();
      clock.flushMicrotasks();
      expect(service.reads, [
        null,
        {'a'},
        {'a', 'b'}
      ]);
      expect(service.filters, everyElement('support'));
      expect(provider.conversations.map((c) => c.id), ['a', 'b']);
      expect(provider.conversations.first.unreadCount, 2);
    });
  });

  test(
      'una reconciliación completa domina el lote y su futuro espera la respuesta',
      () {
    _exercise((clock, service, provider) {
      final held = service.hold = Completer<void>();
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['c'] = _chat('c', 1);
      provider.conversationChanged('c');
      clock.elapse(window);
      var done = false;
      unawaited(provider.loadConversations().then((_) {
        done = true;
      }));
      provider.conversationChanged('d');
      clock.elapse(window);
      expect(done, isFalse);
      held.complete();
      clock.flushMicrotasks();
      expect(done, isTrue);
      expect(service.reads, [null, null]);
      expect(provider.conversations.single.id, 'c');
      expect(service.prefetched, ['c']);
    });
  });

  test('el aviso del teléfono y el del taller para el mismo chat se juntan',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['a'] = _chat('a', 2, unread: 1);
      provider.applyIncomingNotification(const RemoteMessage(data: {
        'conversation_id': 'a',
        'message_id': 'm-a-2',
        'message_sequence': 2,
        'content': 'Uno',
      }));
      provider.conversationChanged('a');
      clock.elapse(const Duration(seconds: 2));
      expect(service.reads, [
        null,
        {'a'}
      ]);
      expect(provider.conversations.single.unreadCount, 1);
      provider.applyIncomingNotification(const RemoteMessage(data: {}));
      provider.conversationChanged('a');
      clock.elapse(const Duration(seconds: 2));
      expect(service.reads, [
        null,
        {'a'},
        null
      ]);
    });
  });

  test('un aviso de un mensaje que la lista ya trajo no suma otro sin leer',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['a'] = _chat('a', 2, unread: 1);
      provider.conversationChanged('a');
      clock.elapse(window);
      for (final data in [
        // El computador trae el número; el teléfono, sólo cuál es.
        {'id': 'otro', 'message_sequence': 2},
        {'message_id': 'm-a-2'},
      ]) {
        provider.applyIncomingNotification(
            RemoteMessage(data: {'conversation_id': 'a', ...data}));
        clock.elapse(const Duration(seconds: 1));
      }
      expect(provider.conversations.single.unreadCount, 1);
      expect(service.reads, [
        null,
        {'a'}
      ]);
    });
  });

  test('lo que otra persona leyó se borra sin pedir el chat', () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 3, unread: 2);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      // La señal de la persona no dice hasta dónde: la del chat viene con ella.
      provider.conversationRead('a');
      clock.elapse(window);
      expect(provider.conversations.single.unreadCount, 2);
      provider.conversationRead('a', through: 3);
      clock.elapse(window);
      expect(provider.conversations.single.unreadCount, 0);
      expect(service.reads, [null]);

      // Leyó hasta el tercero y ya hay un cuarto: se pregunta cuánto falta.
      service.rows['a'] = _chat('a', 4, unread: 1);
      provider.conversationChanged('a');
      clock.elapse(window);
      provider.conversationRead('a', through: 3);
      clock.elapse(window);
      expect(provider.conversations.single.unreadCount, 1);
      expect(service.reads, hasLength(3));
    });
  });

  test('una lectura que salió antes no devuelve el «sin leer»', () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 2);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      // Llega el tercero, y mientras se lee el chat otra persona lo abre.
      service.rows['a'] = _chat('a', 3, unread: 1);
      final held = service.hold = Completer<void>();
      provider.conversationChanged('a');
      clock.elapse(window);
      provider.conversationRead('a', through: 3);
      clock.elapse(window);
      held.complete();
      clock.flushMicrotasks();
      expect(provider.conversations.single.lastMessageSequence, 3);
      expect(provider.conversations.single.unreadCount, 0);
    });
  });

  test('un visto que avanza se pinta con la señal, sin leer nada', () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 3, receipt: 'queued');
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      for (final status in ['accepted', 'sent', 'delivered', 'read']) {
        provider.receiptSignalled(_receipt(3, status));
        expect(provider.conversations.single.lastMessageExternalStatus, status);
      }
      // Uno anterior no cambia la lista.
      provider.receiptSignalled(_receipt(1, 'read'));
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, [null]);
      expect(service.receipts, isEmpty);
      // Una base que no dice el número: puede ser anterior o uno que se perdió.
      provider.receiptSignalled(_receipt(1, 'read', numbered: false));
      clock.elapse(const Duration(seconds: 1));
      expect(service.receipts, ['m-a-1']);
    });
  });

  test('un visto se lee si falló, si no avanzó o si la lista va atrasada', () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 3, receipt: 'sent');
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      provider.receiptSignalled(_receipt(3, 'failed'));
      clock.elapse(window);
      expect(service.receipts, ['m-a-3']);
      // El mismo estado: al mensaje le cambió otra cosa.
      provider.receiptSignalled(_receipt(3, 'sent'));
      clock.elapse(window);
      expect(service.receipts, ['m-a-3', 'm-a-3']);
      // El cuarto se está leyendo.
      final held = service.hold = Completer<void>();
      provider.conversationChanged('a');
      clock.elapse(window);
      provider.receiptSignalled(_receipt(4, 'sent'));
      clock.elapse(window);
      expect(service.receipts.last, 'm-a-4');
      held.complete();
      clock.flushMicrotasks();
    });
  });

  test(
      'si se perdió el aviso de un mensaje, lo delata su visto o quien lo leyó',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 3, unread: 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['a'] = _chat('a', 4, receipt: 'sent');
      provider.receiptSignalled(_receipt(4, 'sent'));
      clock.elapse(window);
      expect(provider.conversations.single.lastMessageSequence, 4);
      service.rows['a'] = _chat('a', 5);
      provider.conversationRead('a', through: 5);
      clock.elapse(window);
      expect(provider.conversations.single.lastMessageSequence, 5);
      expect(service.reads, [
        null,
        {'a'},
        {'a'}
      ]);
    });
  });

  test('un error de red no elimina filas ni provoca un ciclo de reintentos',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.fail = true;
      provider.conversationChanged('a');
      clock.elapse(const Duration(seconds: 2));
      expect(service.reads, [
        null,
        {'a'},
        null
      ]);
      expect(provider.conversations.single.id, 'a');
    });
  });

  test('una fila atrasada mantiene el recibo y el contexto del chat', () {
    _exercise((clock, service, provider) {
      const hint = ConversationContextHint(jobId: 'j');
      service.rows['a'] = _chat('a', 3, receipt: 'read', hint: hint);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['a'] = _chat('a', 3, receipt: 'sent');
      provider.conversationChanged('a');
      clock.elapse(window);
      expect(provider.conversations.single.contextHint?.jobId, 'j');
      expect(provider.conversations.single.lastMessageExternalStatus, 'read');
    });
  });

  test('cerrar sesión invalida el lote en vuelo y el aviso pendiente', () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1);
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      final held = service.hold = Completer<void>();
      provider.conversationChanged('a');
      clock.elapse(window);
      provider.conversationChanged('b');
      unawaited(provider.synchronizeSessionScope(clearBeforeResolution: true));
      held.complete();
      clock.elapse(window);
      expect(provider.conversations, isEmpty);
      expect(service.reads, [
        null,
        {'a'}
      ]);
    });
  });

  test('la lectura sin datos de contacto conserva el nombre del mismo autor',
      () {
    _exercise((clock, service, provider) {
      service.rows['a'] = _chat('a', 1, creator: 'u', name: 'Contacto A');
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      service.rows['a'] = _chat('a', 2, creator: 'u');
      provider.conversationChanged('a');
      clock.elapse(window);
      expect(provider.conversations.single.creatorName, 'Contacto A');
      service.rows['a'] = _chat('a', 3, creator: 'v');
      provider.conversationChanged('a');
      clock.elapse(window);
      expect(provider.conversations.single.creatorName, isNull);
    });
  });

  test('desmontar la bandeja libera a quien espera la lectura en cola', () {
    fakeAsync((clock) {
      final service = _Inbox();
      final tenant = TenantService.testing(
          currentUserId: () => null, profileLookup: (_) async => []);
      final provider = ChatProvider.forInbox(service, tenant);
      final held = service.hold = Completer<void>();
      unawaited(provider.loadConversations());
      clock.flushMicrotasks();
      var done = false;
      unawaited(provider.loadConversations().then((_) {
        done = true;
      }));
      provider.dispose();
      clock.flushMicrotasks();
      expect(done, isTrue);
      held.complete();
      clock.flushMicrotasks();
      expect(service.reads, [null]);
      tenant.dispose();
    });
  });
}
