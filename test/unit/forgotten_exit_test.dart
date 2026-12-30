import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer_copy.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// La salida que no se marcó otro día: qué día fue, qué hora puede ser y cómo
/// se dice. Las horas son las del taller.
void main() {
  DateTime at(int day, int hour, [int minute = 0]) =>
      shopClockToUtc(2026, 12, day, hour, minute);

  // Entró el martes 15 a las 10:02 y hoy es miércoles 16, 10:05.
  final tuesday = ForgottenExit(since: at(15, 10, 2), out: at(15, 19));
  final now = at(16, 10, 5);

  test('se lee como la manda la base', () {
    final forgot = ForgottenExit.parse({
      'since': '2026-12-15T13:02:00+00:00',
      'out': '2026-12-15T20:15:00+00:00',
      'why': 'usual',
    })!;
    expect(forgot.since, DateTime.utc(2026, 12, 15, 13, 2));
    expect(forgot.out, DateTime.utc(2026, 12, 15, 20, 15));
    expect(forgot.isUsual, isTrue);

    final none = ForgottenExit.parse({'since': '2026-12-15T13:02:00+00:00'})!;
    expect(none.out, isNull);
    expect(none.isUsual, isFalse);
    expect(ForgottenExit.parse(null), isNull);
    expect(ForgottenExit.parse(const <String, Object?>{}), isNull);

    final person = ClockPerson.fromJson(const {
      'employee_id': 'p1',
      'first_name': 'Camila',
      'name': 'Camila Ejemplo',
      'forgot': {'since': '2026-12-15T13:02:00+00:00', 'why': 'close'},
    });
    expect(person.isIn, isFalse, reason: 'la de otro día no es estar adentro');
    expect(person.forgot, isNotNull);
    expect(
      ClockPerson.fromJson(const {
        'employee_id': 'p1',
        'name': 'Camila Ejemplo',
        'since': '2026-12-16T13:02:00+00:00',
      }).forgot,
      isNull,
    );
  });

  test('qué día fue', () {
    expect(tuesday.day(now), 'ayer');
    expect(tuesday.title(now), 'Salida de ayer');
    expect(tuesday.weekday, 'martes');
    // Un fin de semana de por medio.
    expect(tuesday.day(at(18, 10)), 'el martes 15');
    expect(tuesday.title(at(21, 10)), 'Salida del martes 15');
    expect(tuesday.title(at(22, 10)), 'Salida del 15 de diciembre');
    // El día del taller termina a las cuatro: quien entró a la una de la mañana
    // todavía era del lunes.
    expect(ForgottenExit(since: at(15, 1)).day(at(15, 10)), 'ayer');
    expect(ForgottenExit(since: at(15, 1)).weekday, 'lunes');
    // Y al cambiar el año.
    expect(
      ForgottenExit(since: at(31, 10)).day(shopClockToUtc(2027, 1, 2, 10)),
      'el jueves 31',
    );
  });

  test('una hora de esa jornada, y sólo de esa', () {
    expect(tuesday.at(18, 30), at(15, 18, 30));
    expect(tuesday.at(0, 40), at(16, 0, 40), reason: 'la madrugada que sigue');
    expect(tuesday.fits(tuesday.at(18, 30)), isTrue);
    expect(tuesday.fits(tuesday.at(3, 59)), isTrue);
    expect(tuesday.fits(tuesday.at(10, 2)), isFalse,
        reason: 'la misma de su entrada');
    expect(tuesday.fits(tuesday.at(9, 0)), isFalse);
    expect(tuesday.fits(tuesday.at(4, 30)), isFalse,
        reason: 'las 4:30 de ese día son de antes de entrar');
    expect(tuesday.fits(at(16, 4, 1)), isFalse);
  });

  test('qué quedó, después de marcar', () {
    ClockMark mark(Object? left) => ClockMark.fromJson({
          'employee_id': 'p1',
          'way': 'in',
          'at': '2026-12-16T13:05:00+00:00',
          if (left != null) 'left': left,
        });
    expect(mark(null).left, isNull);
    expect(mark(null).leftSaid(now), isNull);
    expect(
      mark({
        'since': '2026-12-15T13:02:00+00:00',
        'at': '2026-12-15T21:05:00+00:00',
      }).leftSaid(now),
      'Salida de ayer: 18:05',
    );
    expect(
      mark({'since': '2026-12-15T13:02:00+00:00', 'at': null}).leftSaid(now),
      'Salida de ayer: sin hora',
    );
  });

  test('en el computador del taller', () {
    final person = ShopPerson.fromJson(const {
      'employee_id': 'e-ciro',
      'first_name': 'Ciro',
      'name': 'Ciro Ejemplo',
      'forgot': {'since': '2026-12-15T13:02:00+00:00', 'why': 'close'},
      'comes': {'from': '2026-12-16T13:30:00Z'},
    });
    expect(person.isHere, isFalse);
    expect(ShopCopy.underName(person, now), 'Sin salida ayer');
    expect(ShopCopy.underName(person, at(19, 10)), 'Sin salida el martes 15');
    final mark = ClockMark(
      employeeId: 'e-ciro',
      leaving: false,
      at: now,
      left: (since: person.forgot!.since, at: null),
    );
    expect(ShopCopy.entered(person, mark, now),
        'Entrada de Ciro · 10:05\nSalida de ayer: sin hora');
    expect(
      ShopCopy.entered(person,
          ClockMark(employeeId: 'e-ciro', leaving: false, at: now), now),
      'Entrada de Ciro · 10:05',
    );
  });
}
