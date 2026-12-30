import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';

/// A quién le suena un mensaje del equipo. Todo inventado.
void main() {
  // Martes 29 de diciembre, 21:40 en el taller.
  final now = DateTime.parse('2026-12-30T00:40:00Z');
  TeamPerson person(Map<String, dynamic> said) => TeamPerson.fromJson(
      {'user_id': 'benito', 'name': 'Benito', 'rings': 'now', ...said});

  test('a qué hora le suena, con el reloj del taller', () {
    String at(String iso, {DateTime? from}) =>
        person({'rings': 'opening', 'rings_at': iso})
            .ringWords(now: from ?? now);
    expect(at('2026-12-30T13:30:00Z'), 'le suena mañana a las 10:30');
    expect(at('2026-12-31T13:30:00Z'), 'le suena el jueves a las 10:30');
    // Desde las 00:10 de Chile ya es hoy, aunque quien escribe siga en ayer.
    expect(at('2026-12-30T13:30:00Z', from: DateTime.utc(2026, 12, 30, 3, 10)),
        'le suena a las 10:30');
    expect(
        person({'rings': 'opening'}).ringWords(now: now), 'le suena al abrir');
  });

  test('en qué teléfono, o qué le falta', () {
    final rings = person({'here': true, 'phone': 'iPhone'});
    expect(rings.place, 'En el taller');
    expect(rings.ringWords(now: now), 'le suena en su iPhone');
    expect(rings.ringWords(now: now, short: true), 'le suena');
    for (final (name, words) in [
      ("Benito's S23 Ultra", 'le suena en su S23 Ultra'),
      ('Celular de Benito', 'le suena en su celular'),
      ('HONOR Magic7 Lite', 'le suena en su HONOR Magic7 Lite'),
      (' ', 'le suena'),
    ]) {
      expect(person({'phone': name}).ringWords(now: now), words);
    }
    for (final (why, words) in [
      ('needs_icon', 'Falta el ícono en su iPhone'),
      ('off', 'Sin activar en su iPhone'),
      ('blocked', 'Bloqueados en su iPhone'),
    ]) {
      final silent = person({'rings': 'no', 'why': why, 'phone': 'iPhone'});
      expect(silent.ringWords(now: now), 'no le suena');
      expect(silent.silenceWords, words);
    }
    expect(person({'rings': 'no'}).silenceWords, 'Ningún teléfono con avisos');
    expect(person({'out': true}).place, 'Fuera del taller');
    expect(person({}).place, isNull, reason: 'trabaja a distancia');
  });

  Conversation chat({
    String type = 'internal',
    bool group = false,
    List<String> who = const ['yo', 'benito'],
  }) =>
      Conversation(
        id: 'c',
        type: type,
        channel: type == 'internal' ? 'internal' : 'whatsapp',
        isGroup: group,
        updatedAt: now,
        participantIds: who,
      );

  test('la otra persona, sólo en un chat directo del equipo', () {
    final team = TeamPeople(read: () async => null, me: () => 'yo');
    expect(team.mateOf(chat()), 'benito');
    expect(team.mateOf(chat(group: true)), isNull);
    expect(team.mateOf(chat(type: 'support')), isNull);
    expect(team.mateOf(chat(who: ['yo'])), isNull);
    expect(team.mateOf(chat(who: ['yo', 'benito', 'camila'])), isNull);
    expect(TeamPeople(read: () async => null, me: () => null).mateOf(chat()),
        isNull);
  });

  test('se lee una vez a la vez, y lo de una cuenta no lo ve otra', () async {
    var me = 'yo', reads = 0;
    var at = now;
    Object? answer = {
      'people': [
        {'user_id': 'benito', 'name': 'Benito', 'rings': 'now'}
      ]
    };
    final team = TeamPeople(
      me: () => me,
      clock: () => at,
      read: () async {
        reads++;
        if (answer == null) throw StateError('sin red');
        return answer;
      },
    );
    await Future.wait([team.refresh(), team.refresh()]);
    expect(reads, 1);
    expect(team.of('benito')?.rings, TeamRings.now);
    await team.refresh(freshFor: const Duration(seconds: 30));
    expect(reads, 1);
    at = at.add(const Duration(minutes: 1));
    answer = null;
    await team.refresh(freshFor: const Duration(seconds: 30));
    expect(reads, 2);
    expect(team.of('benito')?.rings, TeamRings.now,
        reason: 'sin red queda lo último');
    me = 'otra';
    expect(team.people, isEmpty);
    expect(team.of('benito'), isNull);
  });
}
