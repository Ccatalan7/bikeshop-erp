import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';

/// Con qué palabras se deja esperando una fila de «Hoy» y con cuáles vuelve
/// (20261231211000). Todo inventado.
void main() {
  // Un martes a las 15:00 en el taller.
  final now = DateTime.utc(2026, 12, 15, 18);
  AgentTodayWait way(Map<String, Object?> raw) => AgentTodayWait.fromMap({
        'until': '2026-12-17T13:30:00Z',
        ...raw,
      })!;
  String label(Map<String, Object?> raw) =>
      agentTodayWaitLabel(way(raw), now: now);
  String? limit(Map<String, Object?> raw) =>
      agentTodayWaitLimit(way(raw), now: now);
  String? back(String came, Map<String, Object?> raw, {String? at}) =>
      agentTodayReturnedText(
        AgentTodayReturned.fromMap({
          ...raw,
          'came': came,
          'at': at ?? '2026-12-15T17:55:00Z',
        })!,
        now: now,
      );

  test('cada manera dice qué espera y hasta cuándo', () {
    final reply = {'for': 'reply', 'conversation': 'c1', 'who': 'Paulina'};
    expect(label(reply), 'Cuando conteste Paulina');
    expect(limit(reply), 'o el jueves');
    final part = {'for': 'part', 'what': 'la cadena', 'on': '2026-12-18'};
    expect(label(part), 'Cuando llegue la cadena');
    expect(limit(part), 'viene el viernes');
    expect(label({'for': 'part', 'what': 'las pastillas de freno'}),
        'Cuando lleguen las pastillas de freno');
    expect(label({'for': 'part'}), 'Cuando lleguen las piezas');
    expect(limit({'for': 'part', 'on': '2026-12-16'}), 'vienen mañana');
    expect(limit({'for': 'part', 'what': 'la cadena'}), 'o el jueves');
    final bank = {'for': 'bank', 'until': '2027-01-04T13:30:00Z'};
    expect(label(bank), 'Cuando aparezca en el banco');
    expect(limit(bank), 'o el 4 ene');
    final visit = {'for': 'visit', 'until': '2026-12-19T13:30:00Z'};
    expect(label(visit), 'El sábado, si no ha venido');
    expect(limit(visit), isNull);
    expect(label({'for': 'day', 'until': '2026-12-16T13:30:00Z'}), 'Mañana');
    expect(limit({'for': 'day'}), isNull);
    expect(agentTodayWaitSaid(way(reply), now: now),
        'Vuelve cuando conteste Paulina');
    expect(agentTodayWaitSaid(way(visit), now: now),
        'Vuelve el sábado, si no ha venido');
  });

  test('al volver dice qué pasó, o que todavía no', () {
    final customer = {'for': 'reply', 'who': 'Paulina'};
    final supplier = {
      'for': 'reply',
      'who': 'Rodados del Sur',
      'supplier': true,
    };
    expect(back('reply', customer), 'Contestó hace 5 min');
    expect(back('reply', supplier), 'Contestó Rodados del Sur hace 5 min');
    expect(back('reply', customer, at: '2026-12-15T12:10:00Z'),
        'Contestó a las 9:10');
    expect(back('reply', customer, at: '2026-12-14T22:05:00Z'),
        'Contestó ayer a las 19:05');
    expect(back('late', customer), 'Todavía no contesta');
    expect(back('late', supplier), 'Rodados del Sur todavía no contesta');
    expect(
        back('part', {'for': 'part', 'what': 'la cadena'}), 'Llegó la cadena');
    expect(back('part', {'for': 'part'}), 'Llegaron las piezas');
    expect(back('late', {'for': 'part', 'what': 'la cadena'}),
        'Todavía no llega la cadena');
    expect(back('gone', {'for': 'part', 'what': 'la cadena'}),
        'Ya no hace falta la cadena');
    expect(back('bank', {'for': 'bank'}), 'Llegó la cartola y no está');
    expect(back('late', {'for': 'bank'}), 'Todavía no aparece en el banco');
    expect(back('late', {'for': 'visit'}), 'No ha venido');
    expect(back('late', {'for': 'day'}), isNull);
  });

  test('lo que vino de la base vuelve igual a la base', () {
    const raw = {
      'for': 'part',
      'until': '2026-12-22T13:30:00.000Z',
      'needs': ['n1', 'n2'],
      'what': 'la cadena',
      'on': '2026-12-18',
    };
    expect(AgentTodayWait.fromMap(raw)!.toMap(), raw);
    const reply = {
      'for': 'reply',
      'until': '2026-12-16T13:30:00.000Z',
      'conversation': 'c1',
      'who': 'Rodados del Sur',
      'supplier': true,
    };
    expect(AgentTodayWait.fromMap(reply)!.toMap(), reply);
    expect(
        AgentTodayWait.fromMap({'for': 'luna', 'until': '2026-12-16'}), isNull,
        reason: 'una base más nueva puede esperar otras cosas');
    expect(AgentTodayWait.fromMap({'for': 'day'}), isNull);
    expect(AgentTodayWait.listFrom(null), isEmpty);
  });

  test('sin lo nuevo, la lista sólo cuenta las que se dejaron', () {
    Map<String, Object?> day(Object? returns) => {
          'day': '2026-12-15',
          'now': '2026-12-15T18:00:00Z',
          'items': const [],
          'later': 2,
          'returns': returns,
        };
    expect(AgentToday.fromMap(day(null))!.returns, isNull);
    final today = AgentToday.fromMap(day([
      {
        'key': 'task:1',
        'kind': 'task',
        'group': 'calm',
        'task': {'id': '1', 'title': 'Una tarea', 'version': 1},
        'wait': {'for': 'day', 'until': '2026-12-16T13:30:00Z'},
      },
    ]))!;
    expect(today.returns!.single.wait!.what, AgentTodayWaitFor.day);
    expect(today.everything.single.key, 'task:1',
        reason: 'se abre desde su línea');
    expect(today.cards, isEmpty, reason: 'y no cuenta entre lo por hacer');
    expect(today.without('task:1').returns, isEmpty);
    final job = AgentToday.fromMap(day([
      {
        'key': 'job:1',
        'kind': 'job_workshop',
        'group': 'workshop',
        'job': {'id': '1', 'number': 'PG-1'},
        'asks': [
          {'key': 'ask:1'},
        ],
      },
      {
        'key': 'ask:1',
        'kind': 'ask',
        'group': 'workshop',
        'ask': {'id': '1', 'text': 'Preguntar el color'},
      },
    ]))!;
    expect(job.returnCards.single.items.length, 2,
        reason: 'lo de un mismo trabajo es una sola línea');
  });
}
