import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_plan.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/tasks/models/today_turn.dart';

final _now = DateTime.utc(2026, 12, 29, 20);

/// Qué va a la vista en «Hoy» y qué abre su línea (2026-12-29).
void main() {
  Map<String, Object?> row(
    String key, {
    String kind = 'job_workshop',
    String group = 'calm',
    int? score,
    bool top = false,
    Map<String, Object?> extra = const {},
  }) =>
      {
        'key': key,
        'kind': kind,
        'group': group,
        if (top) 'top': true,
        if (score != null) 'weight': {'score': score, 'why': <Object?>[]},
        if (kind.startsWith('job_')) 'job': {'id': key, 'number': 'PG-$key'},
        ...extra,
      };

  AgentToday day(
    List<Map<String, Object?>> items, {
    bool byWeight = true,
    Map<String, Object?>? closing,
    List<Map<String, Object?>> done = const [],
    List<Map<String, Object?>> events = const [],
    bool owner = false,
  }) =>
      AgentToday.fromMap({
        'day': '2026-12-29',
        'now': _now.toIso8601String(),
        'by_weight': byWeight,
        if (owner) 'is_owner': true,
        'items': items,
        if (closing != null) 'closing': closing,
        'done': done,
        'claude': events,
      })!;

  AgentTodayPlan plan(
    AgentToday today, {
    List<QuickReviewTask> reviews = const [],
  }) =>
      AgentTodayPlan.of(
        today,
        turn: TodayTurn.of(today, phone: true, now: _now),
        now: _now,
        reviews: reviews,
      );

  List<String> keys(Iterable<AgentTodayCard> cards) =>
      [for (final card in cards) card.key];

  List<String> sorts(AgentTodayPlan plan) =>
      agentTodayRestSorts(plan, now: _now);

  QuickReviewTask bike(String job) => QuickReviewTask(
        jobId: job,
        jobBikeId: 'link-$job',
        bikeName: 'Bici',
        missing: 1,
        total: 8,
        arrivedAt: _now,
      );

  Map<String, Object?> question(int n) => row('b$n',
      kind: 'bank_question', extra: {'row_id': 'r$n', 'title': 'Pago $n'});

  group('las cinco', () {
    test('la primera arriba y cuatro más; lo demás, por lo que pesa', () {
      // La base las manda por parte y dentro de cada una por lo que pesan.
      final it = plan(day([
        row('a', group: 'first', score: 48, top: true),
        row('b', group: 'first', score: 46, top: true),
        row('c', group: 'first', score: 41, top: true),
        row('d', group: 'first', score: 36),
        row('e', kind: 'job_pickup', group: 'pickup', score: 9),
        row('f', group: 'workshop', score: 27),
        row('g', group: 'workshop', score: 14),
        row('h', kind: 'task', score: 26),
        row('i', kind: 'order_coming', group: 'coming'),
      ]));
      expect(it.lead!.key, 'a');
      expect(keys(it.shown), ['b', 'c', 'd', 'f']);
      expect(keys(it.rest), ['h', 'g', 'e', 'i']);
      expect(it.hidden, 4);
    });

    test('sin el orden por peso, como venían', () {
      final it = plan(day(byWeight: false, [
        for (final (n, group) in [
          'first', 'first', 'pickup', 'pickup', 'workshop', 'workshop', //
          'calm', 'calm', 'calm',
        ].indexed)
          row('$n', group: group),
      ]));
      expect(it.lead!.key, '0');
      expect(keys(it.shown), ['1', '2', '3', '4']);
      expect(keys(it.rest), ['5', '6', '7', '8']);
    });

    test('una o dos de más quedan a la vista; tres, no', () {
      List<Map<String, Object?>> rows(int count) => [
            for (var n = 0; n < count; n++)
              row('$n', group: 'first', score: 50 - n, top: n < 5),
          ];
      expect(plan(day(rows(7))).hides, isFalse);
      expect(plan(day(rows(7))).shown, hasLength(6));
      expect(plan(day(rows(8))).hides, isTrue);
      expect(plan(day(rows(8))).hidden, 3);
    });

    test('lo que se dice antes de cerrar ocupa su lugar entre las cinco', () {
      final it = plan(day([
        for (var n = 0; n < 9; n++)
          row('$n',
              kind: 'chat_reply',
              group: 'first',
              score: 50 - n,
              extra: {'conversation_id': 'conv-$n'}),
      ], closing: {
        'closes_at': _now.add(const Duration(minutes: 20)).toIso8601String(),
        'waiting_keys': ['0', '1', '2'],
        'other_keys': ['3'],
      }));
      expect(it.lead, isNull);
      expect(keys(it.shown), ['4']);
      expect(keys(it.rest), ['5', '6', '7', '8']);
    });

    test('una parte que no se leyó va siempre, sin quitarle el lugar a otra',
        () {
      final it = plan(day([
        for (var n = 0; n < 9; n++)
          row('$n', group: 'first', score: 50 - n, top: n < 5),
        row('down',
            kind: 'source_down', group: 'first', extra: {'source': 'chats'}),
      ]));
      expect(keys(it.shown), ['down', '1', '2', '3', '4']);
      expect(it.hidden, 4);
    });

    test('el banco espera en la línea sólo si ya hay cinco', () {
      final few = plan(day([
        row('a', group: 'first', score: 48, top: true),
        for (var n = 0; n < 6; n++) question(n),
      ]));
      expect(few.hides, isFalse);
      expect(few.bank, 6);
      final full = plan(day([
        for (var n = 0; n < 5; n++)
          row('$n', group: 'first', score: 50 - n, top: true),
        for (var n = 0; n < 6; n++) question(n),
      ]));
      expect(full.hides, isTrue);
      expect(full.hidden, 6);
      expect(sorts(full), ['6 del banco']);
    });

    test('la bici por revisar cuyo trabajo ya está no se repite', () {
      final it = plan(day([row('a', group: 'first', score: 48, top: true)]),
          reviews: [bike('a'), bike('z')]);
      expect([for (final task in it.reviews) task.jobId], ['z']);
    });
  });

  group('quien lleva el negocio', () {
    const his = {'audience': 'owner'};

    test('a la vista lo que sólo él puede hacer; lo del taller, en su línea',
        () {
      final it = plan(day(owner: true, [
        row('caja', kind: 'cash_count', group: 'first', score: 60, top: true),
        row('cobrar', kind: 'job_pickup', group: 'pickup', score: 44),
        row('iva', kind: 'bill_due', group: 'first', score: 30, extra: his),
        row('sueldo', kind: 'bill_due', group: 'calm', score: 52, extra: his),
        for (var n = 0; n < 4; n++) question(n),
      ]));
      expect(it.splitsShop, isTrue);
      expect(it.lead!.key, 'sueldo');
      expect(keys(it.shown), ['iva']);
      expect(keys(it.rest), ['caja', 'cobrar']);
      // El banco es suyo: va a la vista y la línea no lo cuenta.
      expect(it.bank, 4);
      expect(it.hidden, 2);
      expect(sorts(it).join(), isNot(contains('banco')));
    });

    test('sin nada suyo no sube nada del taller en su lugar', () {
      final it = plan(day(owner: true, [
        for (var n = 0; n < 3; n++)
          row('$n', group: 'first', score: 50 - n, top: true),
      ]));
      expect(it.lead, isNull);
      expect(it.shown, isEmpty);
      expect(keys(it.rest), ['0', '1', '2']);
      expect(it.hidden, 3);
    });

    test('con más de cinco suyas, las que sobran abren la línea', () {
      final it = plan(day(owner: true, [
        for (var n = 0; n < 7; n++)
          row('$n',
              kind: 'bill_due', group: 'first', score: 50 - n, extra: his),
        row('taller', group: 'workshop', score: 90),
      ]));
      expect(it.lead!.key, '0');
      expect(keys(it.shown), ['1', '2', '3', '4']);
      expect(keys(it.rest), ['5', '6', 'taller']);
    });

    test('una parte que no se leyó se le dice igual', () {
      final it = plan(day(owner: true, [
        row('down',
            kind: 'source_down', group: 'first', extra: {'source': 'chats'}),
        row('taller', group: 'workshop', score: 20),
      ]));
      expect(keys(it.shown), ['down']);
      expect(keys(it.rest), ['taller']);
    });

    test('si todo es suyo, la lista es la de siempre', () {
      final it = plan(day(owner: true, [
        for (var n = 0; n < 9; n++)
          row('$n',
              kind: 'bill_due', group: 'first', score: 50 - n, extra: his),
      ]));
      expect(it.splitsShop, isFalse);
      expect(it.hidden, 4);
    });
  });

  group('la línea', () {
    test('primero la gente, y después de lo que más hay', () {
      final it = plan(day([
        for (var n = 0; n < 5; n++)
          row('$n', group: 'first', score: 60 - n, top: true),
        for (var n = 5; n < 8; n++) row('$n', group: 'workshop', score: 20),
        row('p1', kind: 'job_pickup', group: 'pickup', score: 9),
        row('p2', kind: 'job_pickup', group: 'pickup', score: 9, extra: {
          'visit': {
            'from': '2026-12-29T13:00:00Z',
            'to': '2026-12-29T22:00:00Z',
            'purpose': 'pickup',
          },
        }),
        // Mañana no es hoy.
        row('p3', kind: 'job_pickup', group: 'pickup', score: 9, extra: {
          'visit': {
            'from': '2026-12-30T13:00:00Z',
            'to': '2026-12-30T22:00:00Z',
            'purpose': 'pickup',
          },
        }),
        row('r', kind: 'chat_reply', score: 5),
        row('q', kind: 'job_quote', score: 4),
        row('s', kind: 'price_review', score: 1),
      ]));
      expect(it.hidden, 9);
      expect(
          sorts(it),
          [
            '1 por contestar',
            '1 viene hoy',
            '3 en el taller',
            '2 para retirar',
            '1 presupuesto',
          ],
          reason: 'lo que es un aviso se cuenta y no se nombra');
    });

    test('todo tipo de fila se cuenta, y ninguno hace fallar la línea', () {
      for (final kind in AgentTodayKind.values) {
        final it = plan(day([
          for (var n = 0; n < 5; n++)
            row('$n', group: 'first', score: 60 - n, top: true),
          for (var n = 0; n < 3; n++) row('x$n', kind: kind.code, score: 3),
        ]));
        final apart = {
          AgentTodayKind.questions,
          AgentTodayKind.sourceDown,
        }.contains(kind);
        expect(it.hidden, apart ? 0 : 3, reason: kind.code);
        expect(sorts(it).length, lessThan(2), reason: kind.code);
      }
    });
  });

  test('lo hecho y lo automático, lo último arriba', () {
    final today = day(const [], done: [
      {
        'key': 'a',
        'kind': 'job_pickup',
        'title': 'Rosa · Marca Uno',
        'at': '2026-12-29T18:00:00Z',
        // Se hizo antes de que saliera de la lista.
        'actor': {
          'kind': 'person',
          'source': 'app',
          'at': '2026-12-29T15:00:00Z',
        },
      },
      {'key': 'b', 'title': 'Otra', 'at': '2026-12-29T16:00:00Z'},
    ], events: [
      {'what': 'notice', 'kind': 'ready', 'at': '2026-12-29T15:30:00Z'},
      {'what': 'notice', 'kind': 'ready', 'at': '2026-12-28T21:00:00Z'},
    ]);
    expect(
      [for (final past in agentTodayPast(today)) past.done?.key ?? 'solo'],
      ['b', 'solo', 'a', 'solo'],
    );
  });

  test('lo hecho dice qué se hizo, no sólo de quién era', () {
    String text(String kind, String title) =>
        agentTodayDoneText(AgentTodayDone.fromMap({
          'key': 'k',
          'kind': kind,
          'title': title,
          'at': _now.toIso8601String(),
        })!);
    expect(
        text('job_pickup', 'Rosa · Marca Uno'), 'Retiro de Rosa · Marca Uno');
    expect(text('chat_reply', 'Rosa'), 'Respuesta a Rosa');
    expect(text('job_workshop', 'Rosa · Marca Uno Sierra'),
        'Reparación de Rosa · Marca Uno Sierra');
    expect(text('order_enter', 'Distribuidora Valle'),
        'Caja de Distribuidora Valle');
    // Lo que ya es una frase se deja igual.
    for (final (kind, title) in [
      ('job_pickup', 'Marcar entregada la Marca Uno de Rosa'),
      ('chat_reply', 'Respuesta a un cliente'),
      ('task', 'Llamar al banco'),
      ('stock_buy', 'Pedido a Distribuidora Valle'),
    ]) {
      expect(text(kind, title), title);
    }
  });

  group('lo último resuelto', () {
    late DateTime now;
    late AgentTodaySheet sheet;
    AgentTodayItem item(String key) => AgentTodayItem.fromMap(row(key))!;
    const outcome = AgentTodayOutcome('Listo');

    setUp(() {
      now = _now;
      sheet = AgentTodaySheet(now: () => now);
      addTearDown(sheet.dispose);
    });

    test('sabe entre cuáles iba, y se va al minuto', () {
      sheet.settle(item('c'), outcome, among: ['a', 'b', 'c', 'd']);
      final last = sheet.receiptAt(now)!;
      expect(last.item.key, 'c');
      expect(last.before, ['b', 'a']);
      expect(sheet.receiptAt(now.add(AgentTodayReceipt.lasts)), isNull);
    });

    test('la resuelta en su ficha también; abrir otra la deja ir', () {
      sheet
        ..open(item('b'), among: ['a', 'b', 'c'])
        ..finish(outcome);
      expect(sheet.outcome, outcome);
      expect(sheet.receiptAt(now)!.before, ['a']);
      sheet.open(item('c'), among: ['a', 'c']);
      expect(sheet.receiptAt(now), isNull);
    });

    test('deshecha o sin guardar, vuelve a estar por hacer en las dos partes',
        () {
      sheet
        ..open(item('b'), among: ['a', 'b', 'c'])
        ..finish(outcome)
        // Mientras se guardaba, ya se miraba la que sigue.
        ..go(item('c'))
        ..takeBack('b');
      expect(sheet.receiptAt(now), isNull);
      sheet.go(item('b'));
      expect(sheet.outcome, isNull);
    });

    test('otra cuenta no ve lo de la anterior', () {
      sheet
        ..settle(item('c'), outcome, among: ['c'])
        ..clear();
      expect(sheet.receiptAt(now), isNull);
    });
  });
}
