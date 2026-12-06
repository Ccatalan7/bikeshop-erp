import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';
import 'package:vinabike_erp/shared/services/tenant_table_changes.dart';

/// Los avisos de cambios por Broadcast (2026-12-04): la base dice «cambió
/// esta fila» y la app la vuelve a leer con su propia sesión, en vez de que
/// Realtime le pregunte a la base 96 veces por minuto qué cambió.
void main() {
  const tenantId = '11111111-1111-4111-8111-111111111111';

  Map<String, dynamic> signal(
    String operation,
    List<Map<String, dynamic>>? rows, {
    String table = 'customers',
  }) =>
      {
        'table': table,
        'operation': operation,
        'count': rows?.length ?? 80,
        'rows': rows,
      };

  ({
    TableChangeDispatcher dispatcher,
    List<PostgresChangePayload> delivered,
    List<List<String>> reads,
    List<String> reloads,
  }) build({
    PostgresChangeEvent event = PostgresChangeEvent.all,
    bool readRows = true,
    bool withReload = true,
    bool ownTopic = false,
    Map<String, String> where = const {},
    Map<String, Map<String, dynamic>>? visible,
    Future<List<Map<String, dynamic>>> Function(List<String> ids)? read,
  }) {
    final delivered = <PostgresChangePayload>[];
    final reads = <List<String>>[];
    final reloads = <String>[];
    final rowsById = visible ??
        {
          'a': {'id': 'a', 'name': 'Ana'},
          'b': {'id': 'b', 'name': 'Beto'},
        };
    final dispatcher = TableChangeDispatcher(
      table: 'customers',
      tenantId: ownTopic ? null : tenantId,
      event: event,
      readRows: readRows,
      columns: '*',
      where: where,
      reader: (table, ids, columns) async {
        reads.add(List.of(ids));
        if (read != null) return read(ids);
        return [
          for (final id in ids)
            if (rowsById[id] != null) rowsById[id]!,
        ];
      },
      onChange: delivered.add,
      onReload: withReload ? () => reloads.add('reload') : null,
    );
    return (
      dispatcher: dispatcher,
      delivered: delivered,
      reads: reads,
      reloads: reloads,
    );
  }

  test('un cambio se entrega con la fila leída de nuevo, no con lo que viaja',
      () async {
    final t = build();
    t.dispatcher.handle(signal('update', [
      {'id': 'a'},
    ]));
    await t.dispatcher.settled;

    expect(t.reads, [
      ['a'],
    ]);
    expect(t.delivered, hasLength(1));
    expect(t.delivered.single.eventType, PostgresChangeEvent.update);
    expect(t.delivered.single.table, 'customers');
    expect(t.delivered.single.newRecord, {'id': 'a', 'name': 'Ana'});
    expect(t.delivered.single.oldRecord, {'id': 'a'});
  });

  test('una fila que esta sesión no puede leer se queda en silencio', () async {
    final t = build();
    t.dispatcher.handle(signal('insert', [
      {'id': 'a'},
      {'id': 'oculta'},
    ]));
    await t.dispatcher.settled;

    expect(t.reads.single, ['a', 'oculta']);
    expect([for (final p in t.delivered) p.newRecord['id']], ['a']);
    expect(t.reloads, isEmpty);
  });

  test('un borrado dice qué fila se fue sin leer nada', () async {
    final t = build();
    t.dispatcher.handle(signal('delete', [
      {'id': 'a', 'parent_set_id': 'p1'},
    ]));
    await t.dispatcher.settled;

    expect(t.reads, isEmpty);
    expect(t.delivered.single.eventType, PostgresChangeEvent.delete);
    expect(t.delivered.single.newRecord, isEmpty);
    expect(t.delivered.single.oldRecord, {
      'id': 'a',
      'parent_set_id': 'p1',
      'tenant_id': tenantId,
    });
  });

  test('el aviso de otra tabla o de otra operación no llega', () async {
    final t = build(event: PostgresChangeEvent.update);
    t.dispatcher.handle(signal(
      'update',
      [
        {'id': 'a'},
      ],
      table: 'products',
    ));
    t.dispatcher.handle(signal('insert', [
      {'id': 'a'},
    ]));
    t.dispatcher.handle({'table': 'customers', 'operation': 'truncate'});
    await t.dispatcher.settled;

    expect(t.reads, isEmpty);
    expect(t.delivered, isEmpty);
  });

  test('las columnas de ruta filtran antes de leer', () async {
    final t = build(where: {'conversation_id': 'c1'});
    t.dispatcher.handle(signal('insert', [
      {'id': 'a', 'conversation_id': 'c1'},
      {'id': 'b', 'conversation_id': 'c2'},
      {'id': 'c'},
    ]));
    await t.dispatcher.settled;

    expect(t.reads.single, ['a']);
    expect([for (final p in t.delivered) p.newRecord['id']], ['a']);
  });

  test('más filas de las que el aviso nombra piden leer todo de nuevo',
      () async {
    final t = build();
    t.dispatcher.handle(signal('update', null));
    await t.dispatcher.settled;

    expect(t.reads, isEmpty);
    expect(t.delivered, isEmpty);
    expect(t.reloads, ['reload']);
  });

  test('quien sólo recarga no lee filas y recibe el aviso igual', () async {
    final t = build(readRows: false, withReload: false);
    t.dispatcher.handle(signal('update', [
      {'id': 'a', 'product_id': 'p9'},
    ]));
    t.dispatcher.handle(signal('insert', null));
    await t.dispatcher.settled;

    expect(t.reads, isEmpty);
    expect(t.delivered, hasLength(2));
    expect(t.delivered.first.newRecord, {
      'id': 'a',
      'product_id': 'p9',
      'tenant_id': tenantId,
    });
    expect(t.delivered.last.eventType, PostgresChangeEvent.insert);
    expect(t.delivered.last.newRecord, isEmpty);
  });

  test('un borrado no adelanta a la lectura de un cambio anterior', () async {
    final slowRead = Completer<List<Map<String, dynamic>>>();
    final t = build(read: (_) => slowRead.future);
    t.dispatcher.handle(signal('update', [
      {'id': 'a'},
    ]));
    t.dispatcher.handle(signal('delete', [
      {'id': 'a'},
    ]));
    await Future<void>.delayed(Duration.zero);
    expect(t.delivered, isEmpty, reason: 'the delete waits for the read');

    slowRead.complete([
      {'id': 'a', 'name': 'Ana'},
    ]);
    await t.dispatcher.settled;

    expect(
      [for (final p in t.delivered) p.eventType],
      [PostgresChangeEvent.update, PostgresChangeEvent.delete],
    );
  });

  test('si la fila no se puede leer se pide leer todo de nuevo', () async {
    final t = build(read: (_) => Future.error(StateError('sin red')));
    t.dispatcher.handle(signal('update', [
      {'id': 'a'},
    ]));
    await t.dispatcher.settled;

    expect(t.delivered, isEmpty);
    expect(t.reloads, ['reload']);
  });

  test('después de cerrar no se entrega nada, ni lo que venía en camino',
      () async {
    final slowRead = Completer<List<Map<String, dynamic>>>();
    final t = build(read: (_) => slowRead.future);
    t.dispatcher.handle(signal('update', [
      {'id': 'a'},
    ]));
    await Future<void>.delayed(Duration.zero);
    t.dispatcher.close();
    slowRead.complete([
      {'id': 'a', 'name': 'Ana'},
    ]);
    t.dispatcher.handle(signal('update', [
      {'id': 'b'},
    ]));
    t.dispatcher.reloadAfterGap();
    await t.dispatcher.settled;

    expect(t.delivered, isEmpty);
    expect(t.reloads, isEmpty);
  });

  test('al volver el tema después de un corte se lee todo de nuevo', () async {
    final t = build();
    t.dispatcher.reloadAfterGap();
    await t.dispatcher.settled;

    expect(t.reloads, ['reload']);
  });

  test('en el tema propio de una persona no se inventa una tienda', () async {
    final t = build(
      ownTopic: true,
      readRows: false,
      withReload: false,
      where: {'assigned_to': 'u1'},
    );
    t.dispatcher.handle(signal('delete', [
      {'id': 'a', 'assigned_to': 'u1'},
      {'id': 'b', 'assigned_to': 'u2'},
    ]));
    await t.dispatcher.settled;

    expect(t.delivered.single.oldRecord, {'id': 'a', 'assigned_to': 'u1'});
  });

  test('los temas se derivan igual que en la base', () {
    expect(tableChangesTopic(tenantId), 'table-changes:$tenantId');
    expect(myTableChangesTopic('u1'), 'my-table-changes:u1');
  });

  /// Al volver de un corte no se lee todo de nuevo: se le pregunta a la base
  /// qué mandó mientras no se escuchaba (`table_changes_since_v1`).
  group('al volver de un corte', () {
    Map<String, dynamic> told({
      bool complete = true,
      List<Map<String, dynamic>> changes = const [],
    }) =>
        {
          'as_of': DateTime.now().toUtc().toIso8601String(),
          'complete': complete,
          'changes': changes,
        };

    ({
      TableChangeGapLedger ledger,
      List<DateTime?> asked,
    }) ledgerWith(
      FutureOr<Map<String, dynamic>> Function(DateTime? since) answer,
    ) {
      final asked = <DateTime?>[];
      final ledger = TableChangeGapLedger(
        ask: (since) async {
          asked.add(since);
          return answer(since);
        },
        retryAfter: const [],
      );
      return (ledger: ledger, asked: asked);
    }

    /// A listener that joined, learnt the database's clock and then lost its
    /// topic.
    Future<TenantTableChangeSubscription> cut(
      TableChangeDispatcher dispatcher,
      TableChangeGapLedger ledger,
    ) async {
      final subscription = TenantTableChangeSubscription.detached(
        dispatcher: dispatcher,
        ledger: ledger,
      );
      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();
      subscription.debugStatus(TenantBroadcastStatus.degraded);
      return subscription;
    }

    Future<void> comeBack(TenantTableChangeSubscription subscription) async {
      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      await subscription.recovering;
      await pumpEventQueue();
    }

    test('la primera unión no pregunta por ningún corte', () async {
      final t = build();
      final l = ledgerWith((_) => told());
      final subscription = TenantTableChangeSubscription.detached(
        dispatcher: t.dispatcher,
        ledger: l.ledger,
      );
      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();

      expect(l.asked, [null], reason: 'sólo se pide la hora de la base');
      expect(t.reloads, isEmpty);
      expect(l.ledger.seen, isNotNull);
    });

    test('si nada cambió mientras no escuchaba, no se lee nada', () async {
      final t = build();
      final l = ledgerWith((_) => told());
      final subscription = await cut(t.dispatcher, l.ledger);
      final since = l.ledger.seen;
      await comeBack(subscription);

      expect(l.asked, [null, since]);
      expect(t.reloads, isEmpty);
      expect(t.delivered, isEmpty);
    });

    test('si cambió algo de su tabla, se lee de nuevo una sola vez', () async {
      final t = build();
      final l = ledgerWith(
        (since) => since == null
            ? told()
            : told(changes: [
                signal('update', [
                  {'id': 'a'},
                ]),
                signal('insert', [
                  {'id': 'b'},
                ]),
              ]),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await comeBack(subscription);

      expect(t.reloads, ['reload']);
    });

    test(
        'una primera entrada rechazada no abre otro camino: al entrar pregunta '
        'qué cambió desde que empezó a escuchar', () async {
      // Hasta el 2026-12-06 un rechazo abría `postgres_changes`; desde
      // 20261206081000 ese camino sólo oye el chat.
      final l = ledgerWith(
        (since) => since == null
            ? told()
            : told(changes: [
                signal('update', [
                  {'id': 'a'},
                ]),
              ]),
      );
      // Otro oyente ya trajo la hora de la base.
      TenantTableChangeSubscription.detached(
        dispatcher: build().dispatcher,
        ledger: l.ledger,
      ).debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();
      final since = l.ledger.seen;
      expect(since, isNotNull);

      final t = build();
      final subscription = TenantTableChangeSubscription.detached(
        dispatcher: t.dispatcher,
        ledger: l.ledger,
      );
      subscription.debugStatus(
        TenantBroadcastStatus.degraded,
        'Unauthorized: You do not have permissions to read from this '
        'Channel topic',
      );
      await pumpEventQueue();
      expect(t.reloads, isEmpty);

      await comeBack(subscription);

      expect(l.asked.last, since);
      expect(t.reloads, ['reload']);
    });

    test('un cambio de otra tabla no hace leer nada', () async {
      final t = build();
      final l = ledgerWith(
        (since) => since == null
            ? told()
            : told(changes: [
                signal(
                    'update',
                    [
                      {'id': 'a'},
                    ],
                    table: 'sales_invoices'),
              ]),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await comeBack(subscription);

      expect(t.reloads, isEmpty);
    });

    test('un aviso que dice cuántas filas y no cuáles hace leer de nuevo',
        () async {
      final t = build();
      final l = ledgerWith(
        (since) =>
            since == null ? told() : told(changes: [signal('update', null)]),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await comeBack(subscription);

      expect(t.reloads, ['reload']);
    });

    test('las columnas de ruta dicen si el cambio era suyo', () async {
      final mine = build(where: {'conversation_id': 'c1'});
      final other = build(where: {'conversation_id': 'c2'});
      final l = ledgerWith(
        (since) => since == null
            ? told()
            : told(changes: [
                signal('insert', [
                  {'id': 'a', 'conversation_id': 'c1'},
                ]),
              ]),
      );
      // Los dos escuchan el mismo tema: lo pierden en el mismo momento.
      final first = TenantTableChangeSubscription.detached(
        dispatcher: mine.dispatcher,
        ledger: l.ledger,
      );
      final second = TenantTableChangeSubscription.detached(
        dispatcher: other.dispatcher,
        ledger: l.ledger,
      );
      first.debugStatus(TenantBroadcastStatus.subscribed);
      second.debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();
      first.debugStatus(TenantBroadcastStatus.degraded);
      second.debugStatus(TenantBroadcastStatus.degraded);
      await comeBack(first);
      await comeBack(second);

      expect(mine.reloads, ['reload']);
      expect(other.reloads, isEmpty);
      expect(
        l.asked.where((since) => since != null),
        hasLength(1),
        reason: 'los que perdieron el tema en el mismo momento comparten '
            'una sola pregunta',
      );
    });

    test('quien sólo recarga recibe un aviso, no uno por cada cambio',
        () async {
      final t = build(readRows: false, withReload: false);
      final l = ledgerWith(
        (since) => since == null
            ? told()
            : told(changes: [
                for (final id in ['a', 'b', 'c'])
                  signal('update', [
                    {'id': id},
                  ]),
              ]),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await comeBack(subscription);
      await t.dispatcher.settled;

      expect(t.delivered, hasLength(1));
    });

    test('si la base no responde no se lee todo: se pregunta otra vez',
        () async {
      final t = build();
      var down = true;
      final l = ledgerWith((since) {
        if (since == null) return told();
        if (down) throw StateError('sin red');
        return told(changes: [
          signal('update', [
            {'id': 'a'},
          ]),
        ]);
      });
      final subscription = await cut(t.dispatcher, l.ledger);
      final since = l.ledger.seen;
      await comeBack(subscription);

      expect(t.reloads, isEmpty,
          reason: 'con la red mal, leer todo en cada vuelta es lo que más '
              'cuesta');

      // Un aviso de otra tabla prueba que el tema volvió.
      down = false;
      subscription.debugSignal(signal(
          'update',
          [
            {'id': 'z'},
          ],
          table: 'sales_invoices'));
      await subscription.recovering;
      await pumpEventQueue();

      expect(l.asked, [null, since, since],
          reason: 'se pregunta desde el mismo momento, no desde el aviso');
      expect(t.reloads, ['reload']);
    });

    test('cuando no se puede saber se lee todo, y no en cada vuelta', () async {
      final t = build();
      final l = ledgerWith(
        (since) => since == null ? told() : told(complete: false),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await comeBack(subscription);
      expect(t.reloads, ['reload']);

      subscription.debugStatus(TenantBroadcastStatus.degraded);
      await comeBack(subscription);
      expect(
        t.reloads,
        ['reload'],
        reason: 'un socket que se corta a cada rato no lee todas las listas '
            'en cada unión',
      );
    });

    test('un corte antes de saber la hora de la base se lee de nuevo',
        () async {
      final t = build();
      final never = Completer<Map<String, dynamic>>();
      final l = ledgerWith((since) {
        if (since == null) return never.future;
        return told();
      });
      final subscription = TenantTableChangeSubscription.detached(
        dispatcher: t.dispatcher,
        ledger: l.ledger,
      );
      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      subscription.debugStatus(TenantBroadcastStatus.degraded);
      await comeBack(subscription);

      expect(l.asked, [null]);
      expect(t.reloads, ['reload']);
    });

    test('si el tema se va otra vez mientras se pregunta, el corte sigue',
        () async {
      final t = build();
      final answers = <Completer<Map<String, dynamic>>>[];
      final l = ledgerWith((since) {
        if (since == null) return told();
        final answer = Completer<Map<String, dynamic>>();
        answers.add(answer);
        return answer.future;
      });
      final subscription = await cut(t.dispatcher, l.ledger);
      final since = l.ledger.seen;

      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();
      subscription.debugStatus(TenantBroadcastStatus.degraded);
      answers.single.complete(told());
      await pumpEventQueue();
      expect(t.reloads, isEmpty);

      // Vuelve: lo que pasó en el segundo corte también cuenta.
      await comeBack(subscription);
      expect(l.asked, [null, since],
          reason: 'la pregunta del mismo momento se comparte');
      expect(t.reloads, isEmpty);
    });

    test('después de cerrar no se pregunta ni se lee', () async {
      final t = build();
      final l = ledgerWith(
        (since) =>
            since == null ? told() : told(changes: [signal('update', null)]),
      );
      final subscription = await cut(t.dispatcher, l.ledger);
      await subscription.unsubscribe();
      subscription.debugStatus(TenantBroadcastStatus.subscribed);
      await pumpEventQueue();

      expect(l.asked, [null]);
      expect(t.reloads, isEmpty);
    });
  });
}
