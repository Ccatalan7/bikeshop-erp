import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_copy.dart';

Map<String, Object?> _bill(String key, String title, int amount, String on,
        {String kind = 'bill_unclear', String? missing}) =>
    {
      'key': 'bill:$key',
      'kind': kind,
      'group': 'calm',
      'audience': 'owner',
      'bill': {
        'key': key,
        'kind': 'planned',
        'title': title,
        'amount': amount,
        'on': on,
        if (missing != null) 'missing': missing,
      },
    };

AgentToday _today({Object? waiting, List<Object?> items = const []}) =>
    AgentToday.fromMap({
      'day': '2026-12-29',
      'now': '2026-12-29T21:00:00Z',
      'by_weight': true,
      'items': items,
      'waiting': waiting,
    })!;

void main() {
  test('lo que espera la cartola va aparte y no cuenta', () {
    final today = _today(waiting: {
      'n': 2,
      'total': 129300,
      'through': '2026-12-16',
      'items': [
        _bill('planned:1', 'Contador', 42000, '2026-12-20'),
        _bill('vat:2026-11', 'IVA de noviembre', 87300, '2026-12-21'),
      ],
    });
    final statement = today.statement!;
    expect(statement.items.map((item) => item.bill!.title),
        ['Contador', 'IVA de noviembre']);
    expect(statement.total, 129300);
    expect(statement.through, DateTime.utc(2026, 12, 16));
    expect(today.items, isEmpty);
    expect(today.urgent, 0);
    expect(today.remaining, 0);
  });

  test('uno contestado a mano sale de la línea, y el último la apaga', () {
    final today = _today(waiting: {
      'items': [
        _bill('planned:1', 'Contador', 42000, '2026-12-20'),
        _bill('planned:2', 'Seguro', 30000, '2026-12-21'),
      ],
    });
    final after = today.without('bill:planned:1');
    expect(after.statement!.total, 30000);
    expect(after.without('bill:planned:2').statement, isNull);
  });

  test('sin nada que esperar, o de una base que no lo dice, no hay línea', () {
    expect(_today().statement, isNull);
    expect(_today(waiting: {'n': 0, 'items': <Object?>[]}).statement, isNull);
  });

  test('lo que la cartola ya cubre y no trae dice hasta cuándo se miró', () {
    final today = _today(items: [
      _bill('planned:1', 'Contador', 42000, '2026-12-20',
          kind: 'bill_due', missing: '2027-01-13'),
    ]);
    expect(today.items.single.bill!.missing, DateTime.utc(2027, 1, 13));
  });

  group('cómo se lee', () {
    AgentTodayLine line(Map<String, Object?> raw) => agentTodayLine(
          AgentTodayItem.fromMap(raw)!,
          now: DateTime.utc(2027, 1, 14, 15),
        );
    String facts(AgentTodayLine line) =>
        [for (final fact in line.facts) fact.text].join(' · ');

    test('la línea cerrada: cuántos, cuánto y hasta dónde se sabe', () {
      final both = _today(waiting: {
        'through': '2026-12-16',
        'items': [
          _bill('planned:1', 'Contador', 42000, '2026-12-20'),
          _bill('planned:2', 'Seguro', 30000, '2026-12-21'),
        ],
      });
      expect(agentTodayStatementTitle(both.statement!), '2 esperan la cartola');
      expect(agentTodayStatementTotal(both.statement!), r'$72.000');
      expect(agentTodayStatementThrough(both.statement!),
          'Cartola hasta el 16 dic');
      expect(
          agentTodayStatementTitle(both.without('bill:planned:1').statement!),
          '1 espera la cartola');
    });

    test('uno que espera se abre como cualquiera de la lista', () {
      final today = _today(waiting: {
        'items': [_bill('planned:1', 'Contador', 42000, '2026-12-20')],
      });
      expect(today.waitsStatement('bill:planned:1'), isTrue);
      expect(today.waitsStatement('bill:planned:2'), isFalse);
      expect(today.everything.map((item) => item.key), ['bill:planned:1']);
    });

    test('el que la cartola no trae lo dice, y se contesta con un botón', () {
      final missing = line(_bill('planned:1', 'Contador', 42000, '2026-12-20',
          kind: 'bill_due', missing: '2027-01-13'));
      expect(
          facts(missing),
          r'$42.000 · no está en la cartola al 13 ene · '
          'venció el 20 de diciembre');
      expect(missing.facts[1].urgent, isTrue);
      expect(missing.label, 'Por pagar');
      expect(missing.primary!.label, 'Ya se pagó');
      expect(missing.primary!.looks, isFalse);
      // Uno que viene sólo se mira.
      final next = line(
          _bill('planned:2', 'Seguro', 30000, '2027-01-18', kind: 'bill_due'));
      expect(next.primary!.label, 'Ver');
      expect(next.primary!.looks, isTrue);
    });

    test('un sueldo que la cartola no trae se paga en Nóminas', () {
      final raw = _bill(
          'wages:2026-12-21', 'Sueldos de la semana', 131000, '2026-12-28',
          kind: 'bill_due', missing: '2027-01-13');
      (raw['bill']! as Map)['kind'] = 'wages';
      expect(line(raw).primary!.label, 'Pagar');
      expect(facts(line(raw)), contains('no está en la cartola al 13 ene'));
    });
  });
}
