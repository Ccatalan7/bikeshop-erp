import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/widgets/change_mark_copy.dart';

import '../support/fake_change_history_service.dart';

void main() {
  // Martes 29 de diciembre de 2026, 17:00 en el taller.
  final now = DateTime.utc(2026, 12, 29, 20);
  DateTime ago({int days = 0, int hours = 0, int minutes = 0}) =>
      now.subtract(Duration(days: days, hours: hours, minutes: minutes));

  RecordChange change(Map<String, dynamic> map) => RecordChange.fromMap(map)!;

  test('la hora, en el reloj del taller', () {
    expect(changeWhen(ago(minutes: 18), now: now), '16:42');
    expect(changeWhen(ago(minutes: 18), now: now, withDay: true), 'hoy 16:42');
    expect(changeWhen(ago(days: 1), now: now), 'ayer 17:00');
    expect(changeWhen(ago(days: 1), now: now, short: true), 'ayer');
    expect(changeWhen(ago(days: 4), now: now), 'vie 17:00');
    expect(changeWhen(ago(days: 20), now: now), '9 dic');
    expect(
      changeWhen(ago(days: 20), now: now, withDay: true),
      '9 dic 17:00',
    );
    expect(changeWhen(DateTime.utc(2025, 12, 12, 15), now: now), '12 dic 25');
    // 00:30 del 29 en el taller ya es «hoy», aunque en UTC sean las 3:30.
    expect(changeWhen(DateTime.utc(2026, 12, 29, 3, 30), now: now), '0:30');
    expect(
      changeWhen(DateTime.utc(2026, 12, 29, 2, 30), now: now),
      'ayer 23:30',
    );
    expect(changeDay(ago(days: 20), now: now), 'mié 9 dic');
    expect(changeDay(ago(days: 1), now: now), 'Ayer');
  });

  test('quién y cómo', () {
    (String, String?) said(
      Map<String, dynamic>? actor, {
      String aspect = 'deadline',
      String? what,
      String? note,
    }) {
      final parsed =
          change(changeMap(aspect, now, actor: actor, what: what, note: note));
      return (changeActorName(parsed.actor), changeHow(parsed));
    }

    expect(said(personActor('Vera Ejemplo')), ('Vera', null));
    expect(
      said(personActor('Vera Ejemplo', source: 'proposal')),
      ('Vera', 'Aceptó la propuesta de Claude'),
    );
    expect(said(claudeReadTheChat), ('Claude', 'Leyó el chat'));
    expect(said(customerButton), ('Cliente', 'Con el botón'));
    expect(
      said({'kind': 'supplier', 'source': 'mail'}),
      ('Proveedor', 'Por correo'),
    );
    expect(said(null), ('Sin firma', null));

    // La cuenta de alguien que no estaba: no se dice quién fue.
    expect(
      said(personActor('Vera Ejemplo', there: ['Beto'])),
      ('Cuenta de Vera', 'En el taller estaba Beto'),
    );
    expect(
      said(personActor('Vera Ejemplo', there: ['Beto', 'Rosa'])),
      ('Cuenta de Vera', 'En el taller estaban Beto y Rosa'),
    );
    expect(
      said(personActor('Vera Ejemplo', there: [])),
      ('Cuenta de Vera', 'No estaba en el taller'),
    );

    // Sí estaba, y no sola: firma ella, y se dice.
    final together = ChangeActor.fromMap(
      personActor('Vera Ejemplo', also: ['Beto']),
    );
    expect(changeActorName(together), 'Vera');
    expect(changeAlsoThere(together), 'También estaba Beto');
    expect(changeAlsoThere(null), isNull);

    // Lo que se movió solo dice con qué.
    expect(
      said(
        {'kind': 'system', 'source': 'rule', 'cause': customerButton},
        aspect: 'status',
        what: 'approve',
      ),
      ('Automático', 'Al aprobar el cliente'),
    );
    expect(
      said(
        {'kind': 'system', 'source': 'rule', 'cause': personActor('Vera E')},
        aspect: 'status',
      ),
      ('Automático', 'Con lo que hizo Vera'),
    );
    expect(
      said(personActor('Vera E'), aspect: 'approval', note: 'in_person'),
      ('Vera', 'En persona'),
    );
  });

  test('de qué a qué', () {
    ({String? before, String? after}) sides(Map<String, dynamic> map) =>
        changeSides(change(map), now: now);

    expect(
      sides(changeMap('deadline', now,
          before: '2026-12-28T20:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00')),
      (before: 'lun 28 dic', after: 'mié 30 dic'),
    );
    expect(
      sides(changeMap('deadline', now,
          before: '2026-12-30T15:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00')),
      (before: 'mié 30 dic 12:00', after: 'mié 30 dic 17:00'),
      reason: 'el mismo día a otra hora muestra la hora',
    );
    expect(
      sides(changeMap('deadline', now, before: '2026-12-30T15:00:00+00:00')),
      (before: 'mié 30 dic', after: 'Sin plazo'),
    );
    expect(
      sides(changeMap('priority', now, before: 'ALTA', after: 'NORMAL')),
      (before: 'Alta', after: 'Normal'),
    );
    expect(
      sides(changeMap('payment', now, amount: 40000, label: 'Efectivo')),
      (before: null, after: r'Efectivo · $40.000'),
    );
    expect(
      changeSides(
        change(changeMap('value', now, before: 'act', after: 'shadow')),
        now: now,
        label: (aspect, value) =>
            {'act': 'Lo hace', 'shadow': 'Propone'}[value],
      ),
      (before: 'Lo hace', after: 'Propone'),
      reason: 'un ajuste lo dice su pantalla',
    );
  });

  test('una fila de la historia', () {
    String line(Map<String, dynamic> map) {
      final said = changeLine(change(map), now: now);
      return [said.title, if (said.detail != null) said.detail].join(' | ');
    }

    expect(
      line(changeMap('deadline', now,
          before: '2026-12-28T20:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00',
          actor: claudeReadTheChat)),
      'Plazo de entrega: lun 28 dic → mié 30 dic | Leyó el chat',
    );
    expect(
      line(changeMap('approval', now,
          what: 'quote',
          amount: 60000,
          actor: customerButton,
          then: [
            {'aspect': 'status', 'what': 'approve', 'after': 'En curso'},
          ])),
      r'Presupuesto aprobado · $60.000 | Con el botón · pasó a En curso',
    );
    expect(
      line(changeMap('line', now,
          what: 'added',
          label: 'Cadena Beta · Piñón Alfa',
          count: 2,
          actor: personActor('Vera E'))),
      '2 ítems agregados · Cadena Beta · Piñón Alfa',
    );
    expect(
      line(changeMap('line', now,
          what: 'price',
          label: 'Cadena Beta',
          before: '10000',
          after: '12000',
          actor: personActor('Vera E'))),
      r'Cadena Beta: $10.000 → $12.000',
    );
    expect(
      line(changeMap('diagnosis', now,
          before: 'Nada',
          after: 'Un texto largo del diagnóstico',
          actor: personActor('Vera E', there: ['Beto']))),
      'Diagnóstico: Un texto largo del diagnóstico | '
      'Cuenta de Vera · en el taller estaba Beto',
    );
    // Se corta en una palabra; vacío, se dice.
    expect(
      line(changeMap('work', now,
          after: '${'Cambio de cadena y ajuste ' * 5}final')),
      'Trabajos a realizar: Cambio de cadena y ajuste Cambio de cadena y '
      'ajuste Cambio de cadena y ajuste Cambio de…',
    );
    expect(line(changeMap('notes', now, before: 'Avisar antes')),
        'Notas: Sin notas');
    expect(line(changeMap('created', now)), 'Recibida');
    expect(
      line(changeMap('notice', now, what: 'ready', actor: {
        'kind': 'system',
        'source': 'rule',
      })),
      'Aviso de lista para retiro',
    );
  });

  test('en una lista, una palabra', () {
    String short(String aspect, [String? what]) =>
        changeShort(change(changeMap(aspect, now, what: what)));
    expect(short('deadline'), 'Plazo');
    expect(short('line', 'added'), 'Ítems');
    expect(short('approval', 'quote'), 'Aprobado');
    expect(short('quote', 'sent'), 'Enviado');
    expect(short('created'), 'Recibida');
  });

  test('lo que la base no manda bien no rompe la pantalla', () {
    expect(RecordChange.fromMap({'aspect': 'x'}), isNull);
    expect(RecordChange.fromMap('nada'), isNull);
    expect(RecordHistory.fromMap(null).changes, isEmpty);
    expect(RecordMarks.fromMap([1, 2]).isEmpty, isTrue);
    expect(ChangeActor.fromMap({'kind': 'marciano'}), isNull);
    expect(changeField(change(changeMap('algo_nuevo', now))), 'Cambio');
  });
}
