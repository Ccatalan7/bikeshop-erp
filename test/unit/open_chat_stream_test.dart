import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';

Message _said(int number, {String? status, bool accepted = false}) => Message(
      id: 'm$number',
      conversationId: 'chat',
      senderId: 'benito',
      content: 'Mensaje $number',
      type: 'text',
      metadata: {
        if (status != null) 'external_status': status,
        if (accepted) 'external_message_id': 'wamid.$number',
      },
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
  late void Function(String id, String status) receipt;
  late ValueChanged<int> missed;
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
        listen: (
            {required onMessage,
            required onReceipt,
            required onMissed,
            required onGap}) async {
          say = onMessage;
          receipt = onReceipt;
          missed = onMissed;
          comesBack = onGap;
          return () async => released++;
        },
      ).listen(seen.add, onError: errors.add);

  void arrives(int number, {String? status}) {
    rows[number] = _said(number, status: status);
    say('m$number');
  }

  List<String> get shown => [for (final message in seen.last) message.id];
  String? status(int number) => seen.last
      .firstWhere((message) => message.id == 'm$number')
      .metadata['external_status'] as String?;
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

    await open.cancel();
    expect(chat.released, 1);
  });

  test('un WhatsApp que sale se lee dos veces, y sus vistos ninguna', () async {
    final chat = _Chat(1);
    final open = chat.open();
    await pumpEventQueue();
    chat.arrives(2, status: 'queued');
    await pumpEventQueue();
    // Aceptado trae el número que le puso el proveedor: con él se le contesta.
    chat.rows[2] = _said(2, status: 'accepted', accepted: true);
    chat.receipt('m2', 'accepted');
    await pumpEventQueue();
    expect(chat.asked, [
      250,
      {'m2'},
      {'m2'}
    ]);
    for (final status in ['sent', 'delivered', 'read']) {
      chat.receipt('m2', status);
      await pumpEventQueue();
      expect(chat.status(2), status);
    }
    expect(chat.asked, hasLength(3));
    // Uno que llega atrasado no lo devuelve: se mira qué más cambió.
    chat.rows[2] = _said(2, status: 'read', accepted: true);
    chat.receipt('m2', 'delivered');
    await pumpEventQueue();
    expect(chat.asked, hasLength(4));
    expect(chat.status(2), 'read');
    await open.cancel();
  });

  test('uno que falla se lee, porque ahí viene el motivo', () async {
    final chat = _Chat(0)..rows[1] = _said(1, status: 'sent', accepted: true);
    final open = chat.open();
    await pumpEventQueue();
    chat.rows[1] = _said(1, status: 'failed', accepted: true);
    chat.receipt('m1', 'failed');
    await pumpEventQueue();
    expect(chat.asked.last, {'m1'});
    expect(chat.status(1), 'failed');
    await open.cancel();
  });

  test('una lectura que salió antes del visto no lo devuelve', () async {
    final chat = _Chat(0)
      ..rows[1] = _said(1, status: 'accepted', accepted: true);
    final open = chat.open();
    await pumpEventQueue();
    final held = chat.hold = Completer<void>();
    chat.say('m1');
    await pumpEventQueue();
    chat.receipt('m1', 'delivered');
    await pumpEventQueue();
    expect(chat.status(1), 'delivered');
    held.complete();
    await pumpEventQueue();
    expect(chat.status(1), 'delivered');
    await open.cancel();
  });

  test('si la lista muestra uno que aquí no llegó, se pone al día', () async {
    final chat = _Chat(1);
    final open = chat.open();
    await pumpEventQueue();
    // Viene en camino: no se pide otra vez.
    final held = chat.hold = Completer<void>();
    chat.arrives(2);
    chat.missed(2);
    held.complete();
    await pumpEventQueue();
    expect(chat.asked, [
      250,
      {'m2'}
    ]);
    // El aviso no llegó.
    chat.rows[3] = _said(3);
    chat.missed(3);
    await pumpEventQueue();
    expect(chat.asked.last, MessagingService.afterGapLimit);
    expect(chat.shown, ['m1', 'm2', 'm3']);
    // Uno que esta persona no puede ver no se busca sin fin.
    chat.missed(9);
    await pumpEventQueue();
    expect(chat.asked, hasLength(4));
    await open.cancel();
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
