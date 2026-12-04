import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';

/// La conversación abierta del personal (2026-12-04): se lee por PostgREST y
/// se vuelve a leer cuando la base avisa, en vez de dejar una suscripción a
/// `postgres_changes` que mantenía a Realtime preguntándole a la base 96 veces
/// por minuto.
void main() {
  test('lee al escuchar, de nuevo al unirse el tema y con cada aviso',
      () async {
    var reads = 0;
    late void Function() signal;
    final joined = Completer<void>();
    final values = <int>[];

    final subscription = MessagingService.signalDrivenStream<int>(
      read: () async => ++reads,
      listen: (onSignal) async {
        signal = onSignal;
        await joined.future;
        return () async {};
      },
    ).listen(values.add);

    await pumpEventQueue();
    expect(values, [1], reason: 'the first read does not wait for the join');

    joined.complete();
    await pumpEventQueue();
    expect(values, [1, 2], reason: 'what changed before the join is read');

    signal();
    await pumpEventQueue();
    expect(values, [1, 2, 3]);

    await subscription.cancel();
  });

  test('una ráfaga de avisos durante una lectura es una sola lectura más',
      () async {
    final gates = <Completer<int>>[];
    late void Function() signal;
    final values = <int>[];

    final subscription = MessagingService.signalDrivenStream<int>(
      read: () {
        final gate = Completer<int>();
        gates.add(gate);
        return gate.future;
      },
      listen: (onSignal) async {
        signal = onSignal;
        return () async {};
      },
    ).listen(values.add);

    await pumpEventQueue();
    expect(gates, hasLength(1));
    signal();
    signal();
    signal();
    await pumpEventQueue();
    expect(gates, hasLength(1), reason: 'the read in flight is not doubled');

    gates[0].complete(10);
    await pumpEventQueue();
    expect(gates, hasLength(2), reason: 'one more read covers the burst');
    gates[1].complete(20);
    await pumpEventQueue();

    expect(values, [10, 20]);
    expect(gates, hasLength(2));
    await subscription.cancel();
  });

  test('un error de lectura llega al que escucha y el siguiente aviso relee',
      () async {
    var reads = 0;
    late void Function() signal;
    final values = <int>[];
    final errors = <Object>[];

    final subscription = MessagingService.signalDrivenStream<int>(
      read: () async {
        reads += 1;
        if (reads == 1) throw StateError('sin red');
        return reads;
      },
      listen: (onSignal) async {
        signal = onSignal;
        return () async {};
      },
    ).listen(values.add, onError: errors.add);

    await pumpEventQueue();
    expect(errors, hasLength(1));

    signal();
    await pumpEventQueue();
    expect(values.last, greaterThan(1));
    await subscription.cancel();
  });

  test('al dejar de escuchar se suelta el tema y no se entrega nada más',
      () async {
    var released = 0;
    late void Function() signal;
    final slow = Completer<int>();
    final values = <int>[];
    var reads = 0;

    final subscription = MessagingService.signalDrivenStream<int>(
      read: () {
        reads += 1;
        return reads == 1 ? Future.value(1) : slow.future;
      },
      listen: (onSignal) async {
        signal = onSignal;
        return () async => released += 1;
      },
    ).listen(values.add);

    await pumpEventQueue();
    signal();
    await pumpEventQueue();
    await subscription.cancel();
    slow.complete(99);
    signal();
    await pumpEventQueue();

    expect(released, 1);
    expect(values, isNot(contains(99)));
  });

  test('un tema que se une después de dejar de escuchar se suelta al tiro',
      () async {
    var released = 0;
    final joined = Completer<void>();

    final subscription = MessagingService.signalDrivenStream<int>(
      read: () async => 1,
      listen: (onSignal) async {
        await joined.future;
        return () async => released += 1;
      },
    ).listen((_) {});

    await pumpEventQueue();
    await subscription.cancel();
    joined.complete();
    await pumpEventQueue();

    expect(released, 1);
  });
}
