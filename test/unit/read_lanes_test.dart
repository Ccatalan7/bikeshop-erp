import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vinabike_erp/shared/services/network/network_resilience.dart';

/// Un servidor que no contesta hasta que se lo piden.
class _HeldSender implements StageAwareSender {
  final List<String> sent = [];
  final Map<String, Completer<http.StreamedResponse>> _held = {};

  @override
  Future<http.StreamedResponse> send(
    http.BaseRequest request, {
    required Duration headerTimeout,
    required Duration idleTimeout,
    bool freshConnection = false,
  }) {
    final name = '${request.method} ${request.url.pathSegments.last}';
    sent.add(name);
    return (_held[name] = Completer<http.StreamedResponse>()).future;
  }

  void answer(String name, [int status = 200]) => _held[name]!.complete(
        http.StreamedResponse(Stream.value(utf8.encode('[]')), status),
      );

  @override
  void close() {}
}

class _NoStore implements UnsavedChangesStore {
  @override
  Future<Map<String, String>> readAll() async => {};
  @override
  Future<void> remove(String id) async {}
  @override
  Future<void> write(String id, String value) async {}
}

void main() {
  const base = 'https://demo.supabase.co';

  test('salen de a pocas y en el orden en que se pidieron', () {
    fakeAsync((async) {
      final lanes = ReadLanes(width: 2);
      final started = <int>[];
      final done = [for (var i = 0; i < 5; i++) Completer<int>()];
      final got = <int>[];
      for (var i = 0; i < 5; i++) {
        unawaited(lanes.run(() {
          started.add(i);
          return done[i].future;
        }).then(got.add));
      }
      async.flushMicrotasks();
      expect(started, [0, 1]);
      expect(lanes.waiting, 3);

      done[1].complete(1);
      async.flushMicrotasks();
      expect(started, [0, 1, 2]);
      done[0].complete(0);
      done[2].complete(2);
      async.flushMicrotasks();
      expect(started, [0, 1, 2, 3, 4]);
      done[3].complete(3);
      done[4].complete(4);
      async.flushMicrotasks();
      expect(got, [1, 0, 2, 3, 4]);

      // Vuelve a caber lo mismo que al principio, ni más ni menos.
      for (var i = 0; i < 3; i++) {
        unawaited(lanes.run(() {
          started.add(10 + i);
          return Completer<int>().future;
        }));
      }
      async.flushMicrotasks();
      expect(started.skip(5), [10, 11]);
    });
  });

  test('una que falla entrega su lugar', () async {
    final lanes = ReadLanes(width: 1);
    final failed = lanes.run<int>(() async => throw StateError('cortada'));
    final next = lanes.run(() async => 7);
    await expectLater(failed, throwsStateError);
    expect(await next, 7);
  });

  test('una colgada deja pasar a las demás, y su lugar no se cuenta dos veces',
      () {
    fakeAsync((async) {
      final lanes = ReadLanes(width: 1, patience: const Duration(seconds: 4));
      final stuck = Completer<int>();
      final second = Completer<int>();
      final started = <String>[];
      unawaited(lanes.run(() {
        started.add('colgada');
        return stuck.future;
      }));
      unawaited(lanes.run(() {
        started.add('segunda');
        return second.future;
      }));
      unawaited(lanes.run(() async => started.add('tercera')));
      async.elapse(const Duration(seconds: 3));
      expect(started, ['colgada']);
      async.elapse(const Duration(seconds: 1));
      expect(started, ['colgada', 'segunda']);

      // La colgada contesta tarde: no abre un segundo lugar.
      stuck.complete(1);
      async.flushMicrotasks();
      expect(started, ['colgada', 'segunda']);
      second.complete(2);
      async.flushMicrotasks();
      expect(started, ['colgada', 'segunda', 'tercera']);
      expect(lanes.waiting, 0);
    });
  });

  // El teléfono vuelve de segundo plano, o se corta internet: ninguna de las que
  // estaban en camino contesta.
  test('si todas se cuelgan, igual les toca a todas', () {
    fakeAsync((async) {
      final lanes = ReadLanes(width: 6);
      final started = <int>[];
      for (var i = 0; i < 20; i++) {
        unawaited(lanes.run(() {
          started.add(i);
          return Completer<int>().future;
        }));
      }
      async.elapse(const Duration(seconds: 12));
      expect(started, [for (var i = 0; i < 20; i++) i]);
      expect(lanes.waiting, 0);
    });
  });

  test('quien se cansa de esperar no deja su lugar tomado', () {
    fakeAsync((async) {
      final lanes = ReadLanes(width: 1);
      final slow = Completer<int>();
      final seen = <String>[];
      unawaited(lanes
          .run(() => slow.future)
          .timeout(const Duration(seconds: 1), onTimeout: () => 0));
      unawaited(lanes.run(() async => seen.add('siguiente')));
      async.elapse(const Duration(seconds: 2));
      slow.complete(1);
      async.flushMicrotasks();
      expect(seen, contains('siguiente'));
      expect(lanes.waiting, 0);
    });
  });

  test('la que espera para reintentar no ocupa un lugar', () async {
    final sender = _HeldSender();
    final pause = Completer<void>();
    final client = ResilientHttpClient(
      sender: sender,
      status: ConnectionStatus(),
      journal: UnsavedChangesJournal(store: _NoStore()),
      readLanes: ReadLanes(width: 1),
      delay: (_) => pause.future,
    );
    final first = client.get(Uri.parse('$base/rest/v1/customers'));
    final second = client.get(Uri.parse('$base/rest/v1/bikes'));
    await pumpEventQueue();
    sender.answer('GET customers', 503);
    await pumpEventQueue();
    expect(sender.sent, ['GET customers', 'GET bikes']);
    pause.complete();
    await pumpEventQueue();
    expect(sender.sent, hasLength(2), reason: 'le toca después de la otra');
    sender.answer('GET bikes');
    await second;
    await pumpEventQueue();
    expect(sender.sent.last, 'GET customers');
    sender.answer('GET customers');
    expect((await first).statusCode, 200);
  });

  test('un guardado, una función y un archivo no esperan turno', () async {
    final sender = _HeldSender();
    final client = ResilientHttpClient(
      sender: sender,
      status: ConnectionStatus(),
      journal: UnsavedChangesJournal(store: _NoStore()),
      readLanes: ReadLanes(width: 1),
    );
    final first = client.get(Uri.parse('$base/rest/v1/customers'));
    final second = client.get(Uri.parse('$base/rest/v1/bikes'));
    final save = client.patch(
      Uri.parse('$base/rest/v1/mechanic_jobs?id=eq.1'),
      body: '{"notes":"x"}',
    );
    // Su nombre parte como el de una lectura, y corrige el stock.
    final count = client.post(
      Uri.parse('$base/rest/v1/rpc/count_online_order_shelf_v1'),
      body: '{"p_count":1}',
    );
    final function =
        client.post(Uri.parse('$base/functions/v1/ai'), body: '{}');
    final file = client.get(Uri.parse('$base/storage/v1/object/a.jpg'));
    await pumpEventQueue();
    expect(sender.sent, [
      'GET customers',
      'PATCH mechanic_jobs',
      'POST count_online_order_shelf_v1',
      'POST ai',
      'GET a.jpg',
    ]);

    sender.answer('GET customers');
    await first;
    await pumpEventQueue();
    expect(sender.sent.last, 'GET bikes');
    for (final name in [
      'GET bikes',
      'PATCH mechanic_jobs',
      'POST count_online_order_shelf_v1',
      'POST ai',
      'GET a.jpg'
    ]) {
      sender.answer(name);
    }
    await Future.wait([second, save, count, function, file]);
  });
}
