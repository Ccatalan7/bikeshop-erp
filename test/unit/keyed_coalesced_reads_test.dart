import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/coalesced_read.dart';

/// Una lectura por fila a la vez (2026-12-04): un guardado de un trabajo
/// manda varios avisos de la misma fila, y cada uno volvía a leerla entera.
void main() {
  test('una ráfaga de avisos de una fila son dos lecturas, no una por aviso',
      () async {
    final reads = <String>[];
    final gates = <Completer<void>>[];
    final keyed = KeyedCoalescedReads<String>((key) {
      reads.add(key);
      final gate = Completer<void>();
      gates.add(gate);
      return gate.future;
    });

    final all = [for (var i = 0; i < 6; i++) keyed.request('trabajo-1')];
    expect(reads, ['trabajo-1'], reason: 'la primera sale al tiro');

    gates[0].complete();
    await pumpEventQueue();
    expect(reads, ['trabajo-1', 'trabajo-1'],
        reason: 'los otros cinco avisos son una sola lectura más');

    gates[1].complete();
    await Future.wait(all);
    expect(reads.length, 2);
    expect(keyed.activeKeys, 0, reason: 'no guarda filas que ya no lee');
  });

  test('otra fila no espera a la primera', () async {
    final reads = <String>[];
    final gates = <String, Completer<void>>{};
    final keyed = KeyedCoalescedReads<String>((key) {
      reads.add(key);
      return (gates[key] = Completer<void>()).future;
    });

    final first = keyed.request('trabajo-1');
    final second = keyed.request('trabajo-2');
    expect(reads, ['trabajo-1', 'trabajo-2']);
    expect(keyed.activeKeys, 2);

    gates['trabajo-2']!.complete();
    await second;
    expect(keyed.activeKeys, 1, reason: 'sólo sigue la que no ha terminado');

    gates['trabajo-1']!.complete();
    await first;
    expect(keyed.activeKeys, 0);
  });

  test('un aviso después de terminar es una lectura nueva', () async {
    var reads = 0;
    final keyed = KeyedCoalescedReads<String>((_) async => reads++);

    await keyed.request('trabajo-1');
    await keyed.request('trabajo-1');

    expect(reads, 2);
    expect(keyed.activeKeys, 0);
  });

  test('una lectura que falla no deja la fila tomada', () async {
    var fail = true;
    var reads = 0;
    final keyed = KeyedCoalescedReads<String>((_) async {
      reads++;
      if (fail) throw StateError('sin red');
    });

    await expectLater(keyed.request('trabajo-1'), throwsStateError);
    expect(keyed.activeKeys, 0);

    fail = false;
    await keyed.request('trabajo-1');
    expect(reads, 2);
  });

  test('olvidar las filas no rompe una lectura en camino', () async {
    final gate = Completer<void>();
    var reads = 0;
    final keyed = KeyedCoalescedReads<String>((_) {
      reads++;
      return gate.future;
    });

    final inFlight = keyed.request('trabajo-1');
    keyed.clear();
    expect(keyed.activeKeys, 0);

    gate.complete();
    await inFlight;
    expect(reads, 1);
    expect(keyed.activeKeys, 0,
        reason: 'la que terminó no vuelve a anotar su fila');
  });
}
