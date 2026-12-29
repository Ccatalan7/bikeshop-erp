import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_changes.dart';

/// Lo que la base dice de cada fila: cuánto pesa y por qué, quién la tiene
/// abierta, si quizás ya está hecha y cuáles lleva dentro (20261231000000,
/// 20261231002000 y 20261231004000). Todo inventado.
void main() {
  Map<String, Object?> day(List<Map<String, Object?>> items,
          {bool byWeight = true}) =>
      {
        'day': '2026-12-16',
        'now': '2026-12-16T18:00:00Z',
        'by_weight': byWeight,
        'items': items,
      };

  test('lee el peso y sus razones, y salta la que no conoce', () {
    final item = AgentToday.fromMap(day([
      {
        'key': 'job:1:job_quote',
        'kind': 'job_quote',
        'group': 'first',
        'top': true,
        'weight': {
          'score': 53,
          'why': [
            {'c': 'inside', 'at': '2026-12-14T15:00:00Z'},
            {'c': 'algo_nuevo', 'n': 4},
            {'c': 'money', 'n': 121000},
            {'c': 'due', 'on': '2026-12-20'},
          ],
        },
      },
    ]))!
        .items
        .single;
    expect(item.isTop, isTrue);
    expect(item.weight!.score, 53);
    expect(item.weight!.why.map((why) => why.code), [
      AgentTodayReasonCode.inside,
      AgentTodayReasonCode.money,
      AgentTodayReasonCode.due,
    ]);
    expect(item.weight![AgentTodayReasonCode.inside]!.at,
        DateTime.utc(2026, 12, 14, 15));
    expect(item.weight![AgentTodayReasonCode.money]!.number, 121000);
    expect(item.weight![AgentTodayReasonCode.due]!.on, DateTime(2026, 12, 20));
    expect(item.weight![AgentTodayReasonCode.late], isNull);
  });

  test('dice hasta qué hora se puede empezar', () {
    final clock = AgentTodayReason.fromMap({
      'c': 'clock',
      'at': '2026-12-16T21:30:00Z',
      'by': '2026-12-16T20:45:00Z',
    })!;
    expect(clock.at, DateTime.utc(2026, 12, 16, 21, 30));
    expect(clock.by, DateTime.utc(2026, 12, 16, 20, 45));
    // «Paso mañana»: sin hora dicha, sólo hasta cuándo empezar.
    final loose =
        AgentTodayReason.fromMap({'c': 'clock', 'by': '2026-12-16T14:45:00Z'})!;
    expect(loose.at, isNull);
    expect(loose.by, isNotNull);
  });

  test('la app conoce todas las razones que manda la base', () {
    final migrations = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((file) => file.uri.pathSegments.last.compareTo('20261231') > 0)
        .map((file) => file.readAsStringSync())
        .where((sql) => sql.contains('agent_today_points_internal'));
    final sent = <String>{
      for (final sql in migrations)
        for (final match in RegExp(r"'c', '([a-z_]+)'").allMatches(sql))
          match.group(1)!,
    };
    expect(sent, containsAll(['waits', 'inside', 'assigned', 'left']));
    expect(
      sent.where((code) => AgentTodayReasonCode.fromCode(code) == null),
      isEmpty,
    );
    final asked = <String>{
      for (final sql in migrations)
        for (final match
            in RegExp(r"'doubt', jsonb_build_object\('what', '([a-z_]+)'")
                .allMatches(sql))
          match.group(1)!,
    };
    expect(asked, containsAll(['delivered', 'paid', 'stale']));
    expect(
      asked.where((what) => AgentTodayDoubt.fromMap({'what': what}) == null),
      isEmpty,
    );
  });

  test('sin peso, la fila es la de siempre', () {
    final today = AgentToday.fromMap(day([
      {'key': 'task:1', 'kind': 'task', 'group': 'calm'},
    ], byWeight: false))!;
    final item = today.items.single;
    expect(today.byWeight, isFalse);
    expect(item.weight, isNull);
    expect(item.isTop, isFalse);
    expect(item.doing, isNull);
    expect(item.doubt, isNull);
    expect(item.allKeys, ['task:1']);
  });

  test('la caja va donde dice la base sólo cuando la lista viene por peso', () {
    final cash = {
      'key': 'cash:2026-12-16',
      'kind': 'cash_count',
      'group': 'calm',
      'cash': {
        'days': 9,
        'last': 50000,
        'last_at': '2026-12-07T20:00:00Z',
      },
    };
    AgentTodayGroup group(bool byWeight) =>
        AgentToday.fromMap(day([cash], byWeight: byWeight))!.items.single.group;
    expect(group(true), AgentTodayGroup.calm);
    expect(group(false), AgentTodayGroup.first);
  });

  test('dice quién la tiene abierta, por quince minutos', () {
    final doing = AgentTodayDoing.fromMap({
      'user_id': 'u1',
      'name': 'Marta',
      'since': '2026-12-16T17:50:00Z',
    })!;
    expect(doing.name, 'Marta');
    expect(doing.isOn(DateTime.utc(2026, 12, 16, 18, 4)), isTrue);
    expect(doing.isOn(DateTime.utc(2026, 12, 16, 18, 5)), isFalse);
    expect(AgentTodayDoing.fromMap({'name': 'Marta'}), isNull);
    expect(AgentTodayDoing.fromMap({'since': '2026-12-16T17:50:00Z'})!.name,
        isNull);
  });

  test('pregunta lo que quizás ya está hecho', () {
    final taken = AgentTodayDoubt.fromMap(
        {'what': 'delivered', 'at': '2026-12-16T14:48:00Z'})!;
    expect(taken.what, AgentTodayDoubtKind.delivered);
    expect(taken.at, DateTime.utc(2026, 12, 16, 14, 48));
    expect(AgentTodayDoubt.fromMap({'what': 'paid', 'days': 4})!.days, 4);
    final stale = AgentTodayDoubt.fromMap({'what': 'stale', 'days': 9})!;
    expect(stale.what, AgentTodayDoubtKind.stale);
    expect(stale.days, 9);
    expect(AgentTodayDoubt.fromMap({'what': 'otra_cosa'}), isNull);
  });

  test('las iguales van dentro y se deciden juntas', () {
    final item = AgentToday.fromMap(day([
      {
        'key': 'quote:a1',
        'kind': 'web_quote',
        'group': 'first',
        'web': {'id': 'a1', 'number': 'COT-1'},
        'same': [
          {'key': 'quote:a2', 'id': 'a2', 'number': 'COT-2'},
          {'number': 'sin llave'},
        ],
      },
    ]))!
        .items
        .single;
    expect(item.same.single.number, 'COT-2');
    expect(item.allKeys, ['quote:a1', 'quote:a2']);
  });

  test('sacar una fila no le cambia el orden a la lista', () {
    final today = AgentToday.fromMap(day([
      {'key': 'task:1', 'kind': 'task', 'group': 'first'},
      {'key': 'task:2', 'kind': 'task', 'group': 'first'},
    ]))!;
    expect(today.without('task:1').byWeight, isTrue);
  });

  test('de un chat, sólo lo que mueve la lista la hace releer', () {
    AgentTodaySignal? signal(String table, String operation,
            [String? status]) =>
        AgentTodayChanges.messageSignal({
          'table': table,
          'operation': operation,
          'external_status': status,
        });
    expect(signal('messages', 'insert'), AgentTodaySignal.soon);
    expect(signal('messages', 'insert', 'queued'), AgentTodaySignal.soon);
    expect(signal('messages', 'update', 'failed'), AgentTodaySignal.soon);
    for (final status in ['accepted', 'sent', 'delivered', 'read']) {
      expect(signal('messages', 'update', status), isNull, reason: status);
    }
    expect(signal('messages', 'update'), AgentTodaySignal.regular);
    expect(signal('conversations', 'update'), AgentTodaySignal.regular);
    expect(signal('conversation_participants', 'update'), isNull);
  });
}
