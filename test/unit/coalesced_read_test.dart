import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/coalesced_read.dart';

/// 2026-12-04: al marcar cincuenta notificaciones como leídas, cada ERP
/// abierto recibe cincuenta avisos. Una lectura por aviso eran cincuenta
/// lecturas a la vez por equipo para llegar a la misma cuenta.
void main() {
  test('una ráfaga de pedidos durante una lectura es una sola lectura más',
      () async {
    final reads = <Completer<void>>[];
    final read = CoalescedRead(() {
      final running = Completer<void>();
      reads.add(running);
      return running.future;
    });

    final first = read.request();
    expect(reads, hasLength(1));
    final burst = [for (var i = 0; i < 50; i++) read.request()];
    expect(reads, hasLength(1), reason: 'nadie lee mientras hay una en camino');

    reads[0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(reads, hasLength(2), reason: 'una más, que ya ve todo lo pedido');
    expect(read.isReading, isTrue);

    reads[1].complete();
    await Future.wait([first, ...burst]);
    expect(reads, hasLength(2));
    expect(read.isReading, isFalse);
  });

  test('quien pide durante una lectura espera la que empieza después',
      () async {
    final reads = <Completer<void>>[];
    final read = CoalescedRead(() {
      final running = Completer<void>();
      reads.add(running);
      return running.future;
    });

    unawaited(read.request());
    var answered = false;
    unawaited(read.request().then((_) => answered = true));

    reads[0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(answered, isFalse,
        reason: 'la primera lectura empezó antes de su pedido');

    reads[1].complete();
    await Future<void>.delayed(Duration.zero);
    expect(answered, isTrue);
  });

  test('sin nada en camino cada pedido lee', () async {
    var reads = 0;
    final read = CoalescedRead(() async => reads += 1);

    await read.request();
    await read.request();

    expect(reads, 2);
  });

  test('una lectura que falla no deja trabada la siguiente', () async {
    var reads = 0;
    final read = CoalescedRead(() async {
      reads += 1;
      if (reads == 1) throw StateError('sin red');
    });

    await expectLater(read.request(), throwsStateError);
    expect(read.isReading, isFalse);
    await read.request();

    expect(reads, 2);
  });
}
