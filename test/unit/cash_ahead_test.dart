import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_ahead.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_ahead_copy.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_ahead_service.dart';

import '../support/fake_cash_ahead_service.dart';

/// Cuánto hay, qué viene y cuánto queda para comprar (20261218010000). Los
/// números los prueba la base; aquí, lo que se resta al comprar y cómo se dice.
void main() {
  final ahead = CashAhead.fromMap(cashAheadRaw())!;
  final today = DateTime.utc(2026, 12, 17);
  DateTime day(int year, int month, int day) => DateTime.utc(year, month, day);

  group('lo que queda', () {
    test('cada semana resta lo que se compra hasta entonces', () {
      // $41.000 a la semana: 4, 11, 18 y 25 días.
      expect(ahead.leftByWeek(), [555571, 884571, 1243571, 100571]);
    });

    test('una compra de hoy reemplaza las de esta semana', () {
      final outcome = ahead.spendOutcome(50000)!;
      expect(outcome.state, SpendState.enough);
      expect(outcome.perWeek, 32000);
      expect(ahead.leftByWeek(spend: 50000), [529000, 867000, 1235000, 101000]);
    });

    test('comprar poco no sube lo que queda por semana', () {
      expect(ahead.spendOutcome(1000)!.perWeek, lessThanOrEqualTo(41000));
    });

    test('justo si baja de una semana de sueldos, y no alcanza bajo cero', () {
      final tight = ahead.spendOutcome(200000)!;
      expect(tight.state, SpendState.tight);
      expect(tight.left, 47000);
      expect(tight.week.to, day(2027, 1, 10));
      final short = ahead.spendOutcome(300000)!;
      expect(short.state, SpendState.short);
      expect(short.left, -53000);
    });

    test('sin monto no dice nada', () {
      expect(ahead.spendOutcome(0), isNull);
    });

    // La base contesta lo mismo al asistente (`cash_ahead_spend_internal`): estos
    // casos y estas respuestas están también en
    // `supabase/tests/assistant_available_funds.sql`. Se cambian juntos.
    test('la misma cuenta que hace la base', () {
      String said(int amount) {
        final outcome = ahead.spendOutcome(amount)!;
        final enough = outcome.state == SpendState.enough;
        return '$amount: ${outcome.state.name} ${outcome.left} '
            '${outcome.week.to.toIso8601String().substring(0, 10)}'
            '${enough ? ' ${outcome.perWeek}' : ''}';
      }

      expect([
        for (final amount in [1000, 50000, 147000, 147001, 247000, 247001])
          said(amount),
      ], [
        '1000: enough 246000 2027-01-10 41000',
        '50000: enough 197000 2027-01-10 32000',
        '147000: enough 100000 2027-01-10 0',
        '147001: tight 99999 2027-01-10',
        '247000: tight 0 2027-01-10',
        '247001: short -1 2027-01-10',
      ]);
    });
  });

  test('lo que no aparece pagado va aparte, y el mismo día manda el monto', () {
    expect([for (final bill in ahead.unclear) bill.title], ['IVA de octubre']);
    expect(
      [for (final bill in ahead.coming) bill.title].take(3),
      ['IVA de noviembre', 'Contador', 'Sueldos'],
    );
  });

  test('los sueldos y las compras no se dan por pagados aquí', () {
    expect(
      {
        for (final bill in ahead.bills)
          if (!bill.canSettle) bill.kind,
      },
      {CashBillKind.wages, CashBillKind.purchase},
    );
  });

  test('la nómina guardada dice su día, y abre esa semana', () {
    CashBill week(int day, int amount, {String? voucher, bool known = false}) =>
        CashBill(
          key: 'wages:$day',
          kind: CashBillKind.wages,
          title: 'Sueldos',
          amount: amount,
          on: DateTime.utc(2026, 12, day),
          estimated: !known,
          refId: voucher,
        );
    final saturday = DateTime.utc(2026, 12, 19);
    List<String> said(List<CashBill> wages) =>
        aheadWagesFacts(wages, today: saturday);

    final saved = week(21, 200000, voucher: 'v1', known: true);
    expect(said([saved, week(28, 210000)]),
        ['Lunes 21', 'nómina guardada', 'después cada lunes']);
    expect(said([saved]), ['Lunes 21', 'nómina guardada']);
    expect(said([week(21, 190000), week(28, 210000)]), [
      'Lunes 21',
      'según las horas marcadas',
      'después cada lunes',
    ]);
    expect(
      aheadWagesFacts([saved], today: DateTime.utc(2026, 12, 22)).first,
      'Venció el 21 de diciembre',
    );
    expect(saved.route, '/hr/payroll?voucher=v1');
    expect(week(21, 190000).route, '/hr/payroll');
    expect(saved.canSettle, isFalse);
  });

  test('una base más nueva puede traer algo que esta versión no conoce', () {
    final raw = cashAheadRaw();
    (raw['bills']! as List).add({
      'key': 'otra:1',
      'kind': 'loan',
      'title': 'Crédito',
      'amount': 1,
      'on': '2026-12-20',
    });
    expect(CashAhead.fromMap(raw)!.bills, hasLength(8));
    expect(CashAhead.fromMap({'total': 1}), isNull);
    expect(CashAhead.fromMap(null), isNull);
  });

  group('con qué palabras', () {
    test('las fechas', () {
      expect(aheadLongDay(today), 'jueves 17 de diciembre');
      expect(aheadWhen(today, today: today), 'hoy');
      expect(aheadWhen(day(2026, 12, 18), today: today), 'mañana');
      expect(aheadWhen(day(2026, 12, 20), today: today), 'domingo 20');
      expect(aheadWhen(day(2027, 1, 16), today: today), '16 de enero');
      expect(aheadDay(day(2027, 7, 31), today: today), '31 de julio de 2027');
      expect(aheadWeekTitle(ahead.weeks[1]), 'Del 21 al 27 de diciembre');
      expect(
          aheadWeekTitle(ahead.weeks[2]), 'Del 28 de diciembre al 3 de enero');
    });

    test('las etiquetas de las barras, siempre en miles', () {
      expect(aheadRound(365700), r'$366 mil');
      expect(aheadRound(1050600), r'$1.051 mil');
      expect(aheadRound(-80400), '−\$80 mil');
      expect(aheadRound(0), r'$0');
    });

    test('de qué ventas son las tarjetas', () {
      expect(aheadCardsDetail(ahead.funds), 'Ventas del 15 y 16 dic');
      expect(
        aheadCardsDetail(
            CashFunds(cardsFrom: day(2026, 12, 30), cardsTo: day(2027, 1, 2))),
        'Ventas del 30 dic al 2 ene',
      );
      expect(
        aheadCardsDetail(CashFunds(cardsFrom: today, cardsTo: today)),
        'Ventas del 17 dic',
      );
      expect(aheadCardsDetail(const CashFunds()), isNull);
    });

    test('lo que se sabe de cada pago', () {
      List<String> facts(String title) {
        final bill = ahead.bills.firstWhere((bill) => bill.title == title);
        return aheadBillFacts(
          bill,
          today: today,
          planned: ahead.planned
              .where((entry) => entry.id == bill.refId)
              .firstOrNull,
        );
      }

      expect(facts('IVA de noviembre'), ['Domingo 20', 'estimado']);
      expect(facts('Contador'), ['Domingo 20', 'cada mes']);
      expect(facts('Máquina nueva'), ['5 de enero']);
      expect(facts('Mayorista Prueba'), ['Martes 22', 'compra por pagar']);
      expect(
        aheadBillFacts(
          CashBill(
            key: 'purchase:c9',
            kind: CashBillKind.purchase,
            title: 'Otro',
            amount: 1,
            on: day(2026, 12, 1),
          ),
          today: today,
        ),
        ['Venció el 1 de diciembre', 'compra por pagar'],
      );
      expect(
        aheadWagesFacts([
          for (final bill in ahead.bills)
            if (bill.kind == CashBillKind.wages) bill,
        ], today: today),
        ['Cada lunes', 'promedio de seis semanas'],
      );
    });

    test('cómo queda una compra', () {
      String said(int amount) {
        final label =
            aheadSpendLabel(ahead.spendOutcome(amount)!, today: today);
        return '${label.state} · ${label.detail}';
      }

      // Hasta el domingo tocan $23.000: lo que cabe ahí no baja lo que viene.
      expect(said(10000), r'Alcanza · quedan $13.000 esta semana');
      expect(said(50000), r'Alcanza · $32.000 a la semana desde el lunes');
      expect(said(200000), r'Justo · al 10 de enero quedan $47.000');
      expect(said(300000), r'No alcanza · al 10 de enero faltan $53.000');
      // Lo que va a quedar es una proyección: en miles.
      expect(said(200109), r'Justo · al 10 de enero quedan $47.000');
    });

    test('la temporada, sólo si cambia', () {
      expect(aheadSeason(ahead.weeks), 'Enero vende 20 % menos');
      expect(aheadSeason(ahead.weeks.take(3).toList()), isNull);
    });
  });

  test('sin permiso no es una falla', () {
    expect(
      CashAheadService.isForbidden(const PostgrestException(
          message: 'cash_ahead_forbidden', code: '42501')),
      isTrue,
    );
    expect(CashAheadService.isForbidden(Exception('sin red')), isFalse);
  });
}
