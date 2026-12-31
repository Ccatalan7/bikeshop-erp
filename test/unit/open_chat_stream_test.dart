import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';

Message _said(int number, {String? status}) => Message(
      id: 'm$number',
      conversationId: 'chat',
      senderId: 'benito',
      content: 'Mensaje $number',
      type: 'text',
      metadata: {if (status != null) 'external_status': status},
      createdAt: DateTime.utc(2026).add(Duration(minutes: number)),
      messageSequence: number,
    );

/// La base y la señal en vivo de un chat abierto.
class _Chat {
  _Chat(int messages) {
    for (var i = 1; i <= messages; i++) {
      rows[i] = _said(i);
    }
  }

  final rows = <int, Message>{};

  /// Lo que se le pidió a la base: cuántos, o cuáles.
  final asked = <Object>[];
  Completer<void>? hold;
  Object? fails;
  late ValueChanged<String?> say;
  late VoidCallback comesBack;
  int released = 0;

  final seen = <List<Message>>[];
  final errors = <Object>[];

  Future<List<Message>> read({Set<String>? ids, required int limit}) async {
    asked.add(ids ?? limit);
    final answer = [
      for (final row in rows.values.toList().reversed)
        if (ids == null || ids.contains(row.id)) row
    ].take(limit).toList().reversed.toList();
    await hold?.future;
    if (fails case final error?) {
      fails = null;
      throw error;
    }
    return answer;
  }

  StreamSubscription<List<Message>> open() => MessagingService.openChatStream(
        read: read,
        listen: ({required onMessage, required onGap}) async {
          say = onMessage;
          comesBack = onGap;
          return () async => released++;
        },
      ).listen(seen.add, onError: errors.add);

  void arrives(int number, {String? status}) {
    rows[number] = _said(number, status: status);
    say('m$number');
  }

  List<String> get shown => [for (final message in seen.last) message.id];
}

/// El chat abierto (2026-12-31): los 250 últimos una vez, y después sólo lo que
/// cambia.
void main() {
  test('se abre con lo último y después lee sólo el mensaje que llega',
      () async {
    final chat = _Chat(3);
    final open = chat.open();
    await pumpEventQueue();
    expect(chat.asked, [250], reason: 'una sola vez, con el tema ya andando');
    expect(chat.shown, ['m1', 'm2', 'm3']);

    chat.arrives(4);
    await pumpEventQueue();
    expect(chat.asked, [
      250,
      {'m4'}
    ]);
    expect(chat.shown, ['m1', 'm2', 'm3', 'm4']);

    // Un visto de WhatsApp cambia uno que ya estaba.
    chat.arrives(2, status: 'read');
    await pumpEventQueue();
    expect(chat.asked.last, {'m2'});
    expect(chat.shown, ['m1', 'm2', 'm3', 'm4']);
    expect(chat.seen.last[1].metadata['external_status'], 'read');
    await open.cancel();
    expect(chat.released, 1);
  });

  test('una ráfaga mientras se lee es una lectura más', () async {
    final chat = _Chat(1);
    final held = chat.hold = Completer<void>();
    final open = chat.open();
    await pumpEventQueue();
    for (final number in [2, 3, 4]) {
      chat.arrives(number);
    }
    await pumpEventQueue();
    expect(chat.asked, [250]);
    held.complete();
    await pumpEventQueue();
    expect(chat.asked, [
      250,
      {'m2', 'm3', 'm4'}
    ]);
    expect(chat.shown, ['m1', 'm2', 'm3', 'm4']);
    await open.cancel();
  });

  test('lo que llegó sin señal aparece al volver, cada vez', () async {
    final chat = _Chat(1);
    final open = chat.open();
    await pumpEventQueue();
    for (final number in [2, 3]) {
      // Nadie avisó: el tema no estaba.
      chat.rows[number] = _said(number);
      chat.comesBack();
      await pumpEventQueue();
      expect(chat.asked.last, MessagingService.afterGapLimit);
      expect(chat.shown.last, 'm$number');
    }
    await open.cancel();
  });

  test('uno que esta persona no puede ver no cambia nada', () async {
    final chat = _Chat(1);
    final open = chat.open();
    await pumpEventQueue();
    chat.say('ajeno');
    await pumpEventQueue();
    expect(chat.seen, hasLength(1));
    await open.cancel();
  });

  test('un chat vacío lo dice', () async {
    final chat = _Chat(0);
    final open = chat.open();
    await pumpEventQueue();
    expect(chat.seen, [isEmpty]);
    await open.cancel();
  });

  test('si una lectura falla, el próximo aviso lee todo', () async {
    final chat = _Chat(1);
    final open = chat.open();
    await pumpEventQueue();
    chat.fails = StateError('sin red');
    chat.arrives(2);
    await pumpEventQueue();
    expect(chat.errors, hasLength(1));
    expect(chat.shown, ['m1']);
    chat.arrives(3);
    await pumpEventQueue();
    expect(chat.asked.last, 250);
    expect(chat.shown, ['m1', 'm2', 'm3']);
    await open.cancel();
  });

  test('no guarda más de los que muestra', () async {
    final chat = _Chat(250);
    final open = chat.open();
    await pumpEventQueue();
    chat.arrives(251);
    await pumpEventQueue();
    expect(chat.shown, hasLength(250));
    expect(chat.shown.first, 'm2');
    expect(chat.shown.last, 'm251');
    await open.cancel();
  });
}
