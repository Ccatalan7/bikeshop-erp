import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/bikeshop/models/shop_manual.dart';

/// El manual como lo entrega `shop_manual_v1` (20261217233000).
void main() {
  Map<String, Object?> entry([Map<String, Object?> extra = const {}]) => {
        'id': 'e1',
        'area': 'taller',
        'title': 'Antes de avisar',
        'body': 'Probarla andando.',
        'source_kind': 'records',
        'source_note': '40 trabajos',
        'said_on': '2026-12-17',
        ...extra,
      };
  String source(Map<String, Object?> extra) =>
      shopManualSource(ShopManualEntry.fromMap(entry(extra))!);

  test('de dónde sale cada regla', () {
    expect(source({'pending': true}), 'Por confirmar · 40 trabajos');
    expect(source({'live': true}), 'Al día · 40 trabajos');
    expect(source({'pending': true, 'source_note': null}), 'Por confirmar');
    expect(source({'source_kind': 'owner', 'said_on': '2026-07-08'}),
        'Dicho por el dueño · julio de 2026');
    expect(source({'source_kind': 'team', 'said_on': null}),
        'Dicho por el equipo');
    // El mes es el del taller: en la base ya es enero, aquí no.
    expect(source({'reviewed_at': '2027-01-01T01:30:00Z'}),
        'Confirmado · diciembre de 2026');
  });

  test('lo que no conoce esta versión no entra', () {
    final manual = ShopManual.fromMap({
      'entries': [
        entry(),
        entry({'id': 'e2', 'area': 'marte'}),
        entry({'id': 'e3', 'body': ' '}),
        'texto',
      ],
      'questions': [
        {'id': 'q1', 'area': 'local', 'question': '¿Cómo se abre?'},
        {'id': 'q2', 'area': 'local'},
      ],
    })!;
    expect([for (final entry in manual.entries) entry.id], ['e1']);
    expect([for (final question in manual.questions) question.id], ['q1']);
    expect(ShopManual.fromMap({'questions': <Object?>[]}), isNull);
  });

  test('corregir pone la nueva en el lugar de la anterior', () {
    final manual = ShopManual.fromMap({
      'entries': [
        for (final id in ['a', 'b', 'c']) entry({'id': id}),
      ],
    })!;
    final saved = ShopManualEntry.fromMap(entry({'id': 'b2'}))!;
    List<String> ids(ShopManual manual) =>
        [for (final entry in manual.entries) entry.id];
    expect(ids(manual.put(saved, replaces: 'b')), ['a', 'b2', 'c']);
    expect(ids(manual.put(saved)), ['b2', 'a', 'b', 'c']);
    expect(ids(manual.without('a')), ['b', 'c']);
  });

  group('lo de «Hoy»', () {
    AgentToday day(Map<String, Object?> ask, {int count = 2}) =>
        AgentToday.fromMap({
          'day': '2026-12-17',
          'now': '2026-12-17T13:40:00Z',
          'items': [
            {
              'key': 'questions:2026-12-17',
              'kind': 'questions',
              'group': 'calm',
              'count': count,
              'ask': ask,
            },
          ],
        })!;

    test('va en su propia parte, no entre las cosas por hacer', () {
      final today = day({
        'kind': 'entry',
        'id': 'e1',
        'title': 'Antes de avisar',
        'body': 'Probarla andando.',
        'note': '40 trabajos',
        'done': 1,
        'total': 34,
      });
      expect(today.cards, isEmpty);
      expect(today.remaining, 0);
      final ask = today.manual!;
      expect(ask.isQuestion, isFalse);
      expect(ask.progress, '2 de 3');
      expect(ask.total, 34);
      expect(today.items.single.ask, isNull,
          reason: 'no es algo que Claude leyó en un chat');
    });

    test('una pregunta vale sin contexto; una regla sin texto, no', () {
      expect(
          day({'kind': 'question', 'id': 'q1', 'title': '¿Cómo?'})
              .manual!
              .isQuestion,
          isTrue);
      expect(
          day({'kind': 'entry', 'id': 'e1', 'title': 'Algo'}).manual, isNull);
    });
  });
}
