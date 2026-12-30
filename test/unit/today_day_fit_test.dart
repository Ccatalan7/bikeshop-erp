import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/tasks/models/today_day_fit.dart';
import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/models/today_turn.dart';

/// Cuántas bicis alcanzan hoy y cuáles no (20261231222000). Todo inventado.
void main() {
  // Miércoles 16 de diciembre, 13:30 en el taller; cierra a las 19:00.
  final now = DateTime.utc(2026, 12, 16, 16, 30);

  WorkshopDayFit fit(List<int> chances,
          {List<String> heavy = const [], String next = '2026-12-17'}) =>
      WorkshopDayFit.fromMap({
        'closes_at': '2026-12-16T22:00:00Z',
        'minutes': 330,
        'people': 1,
        'days': 40,
        'chances': chances,
        'heavy': heavy,
        'next_day': next,
      })!;

  AgentTodayCard bike(String id, {String? holder, String kind = 'workshop'}) =>
      AgentTodayCard(AgentTodayItem.fromMap({
        'key': 'job:$id:job_$kind',
        'kind': 'job_$kind',
        'group': kind,
        'job': {'id': id, 'bike': 'Marca $id'},
        if (holder != null)
          'assignee': {'id': 'a-$id', 'employee_id': holder, 'name': holder},
      })!);

  WorkshopDayPlan plan(List<int> chances, int count,
          {List<String> heavy = const []}) =>
      WorkshopDayPlan.of(fit(chances, heavy: heavy),
          [for (var i = 1; i <= count; i++) bike('$i')]);

  List<String> ids(List<AgentTodayCard> cards) =>
      [for (final card in cards) card.item.job!.id];

  test('apagado, o con el taller cerrado, no hay nada que decir', () {
    expect(WorkshopDayFit.fromMap(null), isNull);
    expect(
        WorkshopDayFit.fromMap({'closes_at': '2026-12-16T22:00:00Z'}), isNull);
  });

  test('alcanza lo que casi siempre sale; no, lo que casi nunca', () {
    final day = fit([83, 60, 52, 21, 20, 0]);
    expect(day.sure, 2);
    expect(day.most, 4);
  });

  test('las que alcanzan son las primeras de la lista', () {
    final day = plan([80, 45, 15, 0, 0, 0], 4);
    expect(ids(day.fits), ['1', '2']);
    expect(ids(day.waits), ['3', '4']);
    expect(day.title, 'Hoy alcanzan 1 o 2 bicis');
  });

  test('un trabajo largo no alcanza y no le quita el lugar a otro', () {
    final day = plan([80, 45, 15, 0, 0, 0], 4, heavy: ['1']);
    expect(ids(day.fits), ['2', '3']);
    expect(ids(day.waits), ['1', '4']);
  });

  test('sólo cuentan las bicis por terminar', () {
    final day = WorkshopDayPlan.of(fit([80, 10, 0, 0, 0, 0]),
        [bike('1', kind: 'pickup'), bike('2'), bike('3')]);
    expect(ids(day.fits), ['2']);
    expect(ids(day.waits), ['3']);
  });

  test('lo que dice arriba', () {
    String title(List<int> chances, int count) => plan(chances, count).title;
    expect(title([90, 80, 70, 65, 10, 0], 2), 'Hoy alcanzan las 2');
    expect(title([90, 30, 0, 0, 0, 0], 1), 'Hoy alcanza');
    expect(title([90, 10, 0, 0, 0, 0], 3), 'Hoy alcanza 1 bici');
    expect(title([90, 80, 10, 0, 0, 0], 3), 'Hoy alcanzan 2 bicis');
    expect(title([90, 50, 40, 10, 0, 0], 5), 'Hoy alcanzan de 1 a 3 bicis');
    expect(title([45, 10, 0, 0, 0, 0], 3), 'Hoy alcanza 1 bici a lo más');
    expect(title([45, 30, 0, 0, 0, 0], 3), 'Hoy alcanzan 2 bicis a lo más');
    expect(title([20, 0, 0, 0, 0, 0], 3), 'Hoy no alcanza ninguna más');
  });

  test('de quién es: la suya, y la de nadie si repara o no está quien repara',
      () {
    TodayPerson person(String id, {bool here = true, bool mechanic = false}) =>
        TodayPerson(
            employeeId: id, name: id, isHere: here, isMechanic: mechanic);
    final ana = person('ana');
    final beto = person('beto', mechanic: true);
    final both = TodayTeam(day: now, people: [ana, beto]);
    final alone = TodayTeam(day: now, people: [
      ana,
      person('beto', here: false, mechanic: true),
    ]);
    bool does(TodayPerson who, TodayTeam team, {String? holder}) =>
        todayDoesBike(bike('1', holder: holder),
            person: who, team: team, now: now);
    expect(does(beto, both), isTrue);
    expect(does(ana, both), isFalse);
    expect(does(ana, alone), isTrue);
    expect(does(ana, both, holder: 'ana'), isTrue);
    expect(does(beto, both, holder: 'ana'), isFalse);
  });

  group('la entrada que todavía no se marca', () {
    final day = DateTime.utc(2026, 12, 16);
    DateTime at(int hour) => DateTime.utc(2026, 12, 16, hour + 3);
    TodayPerson person(
      String id, {
      bool here = false,
      bool remote = false,
      bool mechanic = false,
      int? from,
      int until = 19,
    }) =>
        TodayPerson(
          employeeId: id,
          name: id,
          isHere: here,
          isRemote: remote,
          isMechanic: mechanic,
          shifts: [
            if (from != null)
              TodayShift(day: day, from: at(from), until: at(until)),
          ],
        );
    List<String> counted(List<TodayPerson> people) {
      final team = TodayTeam(day: day, people: people);
      return [
        for (final one in people)
          if (team.countsOn(one, now: now)) one.employeeId,
      ];
    }

    test('sin ninguna marca, se cuenta con quien tiene su turno ahora', () {
      expect(
        counted([
          person('ana', from: 11),
          person('llega a las 14', from: 14),
          person('se fue a las 13', from: 10, until: 13),
          person('no viene hoy'),
          person('a distancia', remote: true, from: 11),
        ]),
        ['ana'],
      );
    });

    test('con una marca, sólo con quien marcó', () {
      expect(counted([person('ana', from: 11), person('beto', here: true)]),
          ['beto']);
    });

    test('las de nadie son de quien repara, aunque no haya marcado', () {
      final ana = person('ana', from: 11);
      final beto = person('beto', from: 11, mechanic: true);
      bool hers(List<TodayPerson> people) => todayDoesBike(bike('1'),
          person: ana, team: TodayTeam(day: day, people: people), now: now);
      expect(hers([ana, beto]), isFalse);
      expect(hers([ana, person('beto', mechanic: true)]), isTrue);
    });

    test('no se dice una hora de llegada que ya pasó', () {
      String when(TodayPerson who) =>
          todayPersonWhen(who, day: day, now: now, short: true);
      String soon(TodayPerson who) => todayPersonSoon(who, day: day, now: now);
      expect(when(person('ana', from: 11)), 'hoy');
      expect(soon(person('ana', from: 11)), 'hoy');
      expect(when(person('ana', from: 14)), 'hoy 14:00');
      expect(soon(person('ana', from: 14)), '14:00');
    });
  });

  test('cuánto queda y qué día sigue', () {
    String? left(int minutes) =>
        todayLeftText(now.add(Duration(minutes: minutes)), now: now);
    expect(left(330), 'quedan 5 h 30');
    expect(left(65), 'quedan 1 h 05');
    expect(left(60), 'queda 1 h');
    expect(left(120), 'quedan 2 h');
    expect(left(25), 'quedan 25 min');
    expect(left(0), isNull);
    expect(todayNextDayLabel(fit([80]), now: now), 'Mañana');
    // El viernes, el que sigue es el lunes.
    expect(
        todayNextDayLabel(fit([80], next: '2026-12-21'), now: now), 'Lunes 21');
  });

  test('al cliente no se le dice para cuándo', () {
    expect(
      todayWaitsMessage(greeting: 'Marta', bike: 'Marca Uno'),
      'Hola Marta, hoy no alcanzamos a terminar su Marca Uno. '
      'Apenas esté lista le avisamos por aquí.',
    );
    expect(todayWaitsMessage(), startsWith('Hola, hoy no alcanzamos'));
    expect(todayWaitsMessage(), contains('su bicicleta'));
  });
}
