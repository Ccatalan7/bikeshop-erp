import 'dart:async';

import 'package:test/test.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

void main() {
  test('reads take their turn in arrival order', () async {
    final gate = DatabaseGate(limit: 2);
    final started = <int>[];
    final finish = [for (var i = 0; i < 5; i++) Completer<void>()];
    final runs = [
      for (var i = 0; i < 5; i++)
        gate.run(() async {
          started.add(i);
          await finish[i].future;
          return i;
        }),
    ];
    await pumpEventQueue();
    expect(started, [0, 1]);
    expect(gate.running, 2);

    finish[1].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2]);

    for (final done in finish) {
      if (!done.isCompleted) done.complete();
    }
    expect(await Future.wait(runs), [0, 1, 2, 3, 4]);
    expect(gate.running, 0);
  });

  test('a read that fails gives its place to the next', () async {
    final gate = DatabaseGate(limit: 1);
    final failing = gate.run<int>(() async => throw StateError('500'));
    final next = gate.run(() async => 7);
    await expectLater(failing, throwsStateError);
    expect(await next, 7);
    expect(gate.running, 0);
  });

  test('a read that waits too long gives up and keeps no place', () async {
    final gate = DatabaseGate(
      limit: 1,
      maxWait: const Duration(milliseconds: 30),
    );
    final hold = Completer<void>();
    final holding = gate.run(() => hold.future);
    await expectLater(gate.run(() async => 1), throwsA(isA<DatabaseBusy>()));

    hold.complete();
    await holding;
    expect(gate.running, 0);
    // The place it never took is free for the next one.
    expect(await gate.run(() async => 2), 2);
    expect(gate.running, 0);
  });

  // A read the database cancels at its limit costs it far more than one it
  // answers: while it is strained the server sends it two at a time, and
  // goes back to four when it has rested (2026-12-03).
  test('a strained database is sent fewer reads at once', () async {
    var strained = false;
    final gate = DatabaseGate(
      limit: 4,
      strainedLimit: 2,
      strained: () => strained,
    );
    final started = <int>[];
    final finish = [for (var i = 0; i < 9; i++) Completer<void>()];
    Future<int> read(int i) => gate.run(() async {
      started.add(i);
      await finish[i].future;
      return i;
    });

    final runs = [for (var i = 0; i < 4; i++) read(i)];
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3]);

    strained = true;
    runs.addAll([for (var i = 4; i < 7; i++) read(i)]);
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3]);

    // Four are out: the first two to end hand no place over.
    finish[0].complete();
    finish[1].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3]);
    expect(gate.running, 2);

    // From here each one that ends lets the next in: two at a time.
    finish[2].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3, 4]);
    expect(gate.running, 2);
    finish[3].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3, 4, 5]);
    expect(gate.running, 2);

    // Rested: four at once again, and whoever waited is not forgotten.
    strained = false;
    runs.addAll([read(7), read(8)]);
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3, 4, 5, 7, 8]);
    expect(gate.running, 4);
    finish[4].complete();
    await pumpEventQueue();
    expect(started, [0, 1, 2, 3, 4, 5, 7, 8, 6]);

    for (final done in finish) {
      if (!done.isCompleted) done.complete();
    }
    expect((await Future.wait(runs)).toSet(), {0, 1, 2, 3, 4, 5, 6, 7, 8});
    expect(gate.running, 0);
  });
}
