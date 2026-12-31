import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/messaging/services/message_outbox.dart';

const _refused = PostgrestException(message: 'no', code: '42501');

/// La tabla de los mensajes, con la llave que no deja repetir uno.
class _Table {
  final rows = <Map<String, dynamic>>[];
  int asked = 0;

  /// Lo que pasa en cada intento, por orden. Sin nada más, se guarda.
  final next = <Future<void> Function(Map<String, dynamic> row)>[];

  void keep(Map<String, dynamic> row) {
    final key = (row['metadata'] as Map)['client_message_id'];
    if (rows
        .any((one) => (one['metadata'] as Map)['client_message_id'] == key)) {
      throw const PostgrestException(message: 'duplicate', code: '23505');
    }
    rows.add(row);
  }

  Future<void> insert(Map<String, dynamic> row) async {
    asked++;
    if (next.isEmpty) return keep(row);
    await next.removeAt(0)(row);
  }

  List<String> get said => [for (final row in rows) row['content'] as String];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const aurora = (userId: 'aurora', tenantId: 'taller');

  OutgoingMessage write(String content, {String chat = 'chat', String? key}) =>
      OutgoingMessage.write(
        conversationId: chat,
        content: content,
        metadata: {
          'awaits_reply': false,
          if (key != null) 'client_message_id': key
        },
      );

  void run(
    void Function(FakeAsync clock, _Table table, MessageOutbox outbox,
            StreamController<void> back)
        body, {
    MessageSender? Function()? sender,
  }) {
    fakeAsync((clock) {
      final table = _Table();
      final back = StreamController<void>.broadcast();
      final outbox = MessageOutbox(
        insert: table.insert,
        sender: sender ?? () => aurora,
        reconnections: () => back.stream,
      );
      body(clock, table, outbox, back);
      clock.elapse(const Duration(minutes: 5));
      unawaited(back.close());
    });
  }

  /// Qué pasó con un envío: nulo mientras sigue.
  String? Function() follow(Future<void> sent) {
    String? end;
    sent.then<void>((_) => end = 'llegó', onError: (Object error) {
      end = error is PostgrestException ? 'rechazado' : 'esperando';
    });
    return () => end;
  }

  test('si se perdió la respuesta queda uno solo, y no vuelve a la caja', () {
    run((clock, table, outbox, back) {
      table.next.add((row) async {
        table.keep(row);
        throw TimeoutException('Load failed');
      });
      final end = follow(outbox.send(write('¿Quedó lista?')));
      clock.elapse(const Duration(milliseconds: 100));
      expect(table.said, ['¿Quedó lista?']);
      expect(end(), isNull, reason: 'todavía no se sabe');
      clock.elapse(const Duration(seconds: 2));
      expect(end(), 'llegó');
      expect(table.asked, 2);
      expect(table.said, ['¿Quedó lista?']);
    });
  });

  test('los de un chat salen de a uno y en orden; otro chat no espera', () {
    run((clock, table, outbox, back) {
      final slow = Completer<void>();
      table.next.add((row) => slow.future.then((_) => table.keep(row)));
      final first = follow(outbox.send(write('Primero')));
      final second = follow(outbox.send(write('Segundo')));
      final other = follow(outbox.send(write('Al otro', chat: 'otro')));
      clock.elapse(const Duration(seconds: 1));
      expect(table.said, ['Al otro']);
      expect([first(), second(), other()], [null, null, 'llegó']);
      slow.complete();
      clock.elapse(const Duration(milliseconds: 10));
      expect(table.said, ['Al otro', 'Primero', 'Segundo']);
    });
  });

  test('sin conexión sigue intentando, y sale apenas vuelve', () {
    run((clock, table, outbox, back) {
      for (var i = 0; i < 6; i++) {
        table.next.add((_) async => throw TimeoutException('sin red'));
      }
      final end = follow(outbox.send(write('Ya voy')));
      // 1 + 2 + 4 + 8 + 15: al sexto intento descansa treinta segundos.
      clock.elapse(const Duration(seconds: 31));
      expect(table.asked, 6);
      expect(end(), isNull);
      back.add(null);
      clock.elapse(const Duration(milliseconds: 10));
      expect(end(), 'llegó');
      expect(table.said, ['Ya voy']);
    });
  });

  test('un intento que no contesta no detiene al siguiente', () {
    run((clock, table, outbox, back) {
      table.next.add((_) => Completer<void>().future);
      final end = follow(outbox.send(write('Hola')));
      clock.elapse(const Duration(seconds: 17));
      expect(end(), 'llegó');
    });
  });

  test('lo que la base rechaza vuelve, y el que sigue sale igual', () {
    run((clock, table, outbox, back) {
      table.next.add((_) async => throw _refused);
      final refused = follow(outbox.send(write('No puede')));
      final next = follow(outbox.send(write('Sí puede')));
      clock.elapse(const Duration(milliseconds: 100));
      expect(refused(), 'rechazado');
      expect(next(), 'llegó');
      expect(table.said, ['Sí puede']);
      late List<OutgoingMessage> left;
      outbox.waiting().then((messages) => left = messages);
      clock.flushMicrotasks();
      expect(left, isEmpty, reason: 'ya se le devolvió a la persona');
    });
  });

  test('una sesión que se está renovando no es un rechazo', () {
    run((clock, table, outbox, back) {
      for (final code in ['PGRST301', '57014', '503']) {
        table.next.add((_) async =>
            throw PostgrestException(message: 'espera', code: code));
      }
      final end = follow(outbox.send(write('Hola')));
      clock.elapse(const Duration(seconds: 8));
      expect(end(), 'llegó');
      expect(table.asked, 4);
    });
  });

  test('cerrar la app no lo pierde, y sale con la misma llave', () {
    run((clock, table, outbox, back) {
      for (var i = 0; i < 20; i++) {
        table.next.add((_) async => throw TimeoutException('sin red'));
      }
      follow(outbox.send(write('Uno', key: 'temp-1')));
      follow(outbox.send(write('Dos', key: 'temp-2')));
      clock.elapse(const Duration(seconds: 1));

      // La app se abrió de nuevo.
      final again = MessageOutbox(
        insert: table.insert,
        sender: () => aurora,
        reconnections: () => back.stream,
      );
      late List<OutgoingMessage> left;
      again.waiting().then((messages) => left = messages);
      clock.flushMicrotasks();
      expect(left.map((message) => message.key), ['temp-1', 'temp-2']);
      expect(left.first.metadata['awaits_reply'], isFalse);

      table.next.clear();
      left.forEach(again.send);
      clock.elapse(const Duration(seconds: 40));
      expect(table.said, ['Uno', 'Dos']);
      again.waiting().then((messages) => left = messages);
      clock.flushMicrotasks();
      expect(left, isEmpty);
    });
  });

  test('con otra cuenta no sale: queda para su dueño', () {
    MessageSender now = aurora;
    run((clock, table, outbox, back) {
      table.next.add((_) async => throw TimeoutException('sin red'));
      final end = follow(outbox.send(write('Mío')));
      clock.elapse(const Duration(milliseconds: 100));
      now = (userId: 'benito', tenantId: 'taller');
      clock.elapse(const Duration(seconds: 5));
      expect(end(), 'esperando');
      expect(table.said, isEmpty);
      late List<OutgoingMessage> left;
      outbox.waiting().then((messages) => left = messages);
      clock.flushMicrotasks();
      expect(left, isEmpty, reason: 'no es de Benito');
      now = aurora;
      outbox.waiting().then((messages) => left = messages);
      clock.flushMicrotasks();
      expect(left.single.content, 'Mío');
    }, sender: () => now);
  });

  test('pedirlo dos veces es un solo envío', () {
    run((clock, table, outbox, back) {
      final message = write('Hola');
      outbox.send(message);
      outbox.send(message);
      clock.elapse(const Duration(seconds: 1));
      expect(table.asked, 1);
    });
  });
}
