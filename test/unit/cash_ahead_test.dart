import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_ahead.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_ahead_copy.dart';
import 'package:vinabike_erp/modules/accounting/models/purchase_month.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_ahead_service.dart';

import '../support/fake_cash_ahead_service.dart';

/// Cuánto hay, qué viene y cuánto queda para comprar (20261218010000). Los
/// números los prueba la base; aquí, lo que se resta al comprar y cómo se dice.
void main() {
  final ahead = CashAhead.fromMap(cashAheadRaw())!;
  final today = DateTime.utc(2026, 12, 17);
  DateTime day(int year, int month, int day) => DateTime.utc(year, month, day);

  group('el presupuesto del mes', () {
    final plan = ahead.plan!;

    test('lo que queda es el presupuesto menos lo comprado y lo pedido', () {
      expect(plan.budget! - plan.bought - plan.ordered, plan.left);
      expect(purchaseLeftLabel(plan), 'Para comprar en diciembre');
      expect(purchaseBudgetFacts(plan).join(' · '),
          r'de $675.000 · comprado $230.000 · pedido $97.000');
    });

    test('una compra cabe hasta el último peso', () {
      String said(int amount) {
        final label = purchaseFitLabel(plan, amount, today: today);
        return '${label.state} · ${label.detail}';
      }

      expect(said(118431), r'Cabe · quedan $230.000 para diciembre');
      expect(said(348000), r'Cabe · quedan $0 para diciembre');
      expect(plan.fits(348001), isFalse);
      expect(said(400000), r'Se pasa · $52.000 sobre el presupuesto');
    });

    test('en los últimos días dice con cuánto parte el otro mes', () {
      expect(
        purchaseFitLabel(plan, 400000, today: day(2026, 12, 29)).detail,
        r'$52.000 sobre el presupuesto · enero parte con $650.000',
      );
      expect(
        purchaseFitLabel(plan, 700000, today: day(2026, 12, 29)).detail,
        r'$352.000 sobre el presupuesto',
        reason: 'tampoco cabe en enero',
      );
    });

    test('lo que ya se pasó no es plata para comprar', () {
      final over = PurchaseMonth.fromMap(purchaseMonthRaw(left: -30000))!;
      expect(purchaseLeftLabel(over), 'Pasado en diciembre');
      expect(purchaseFitLabel(over, 1000, today: today).detail,
          r'$31.000 sobre el presupuesto');
    });

    test('cada mes contra su parte de lo que entró', () {
      final november = plan.turns[11];
      expect(plan.budgetOf(november), 625000);
      expect(november.percent, 35);
      expect(purchaseTurnFacts(november, plan).join(' · '),
          r'35 % de $2.500.000 que entraron');
      // El que corre cuenta lo que falta por entrar, y lo pedido.
      expect(plan.budgetOf(plan.turns.last), 675000);
      expect(plan.spentIn(plan.turns.last), 327000);
      expect(purchaseTurnFacts(plan.turns.last, plan).join(' · '),
          r'16 % de $1.400.000 que van · pedido $97.000');
      expect(
          purchaseMonthName(plan.turns.first.month, plan), 'diciembre de 2025');
    });

    test('quien compra sin contabilidad recibe lo que queda, y no la parte',
        () {
      final buyer = PurchaseMonth.fromMap({
        'month': '2026-12-01',
        'left': 348000,
        'bought': 230000,
        'ordered': 97000,
      })!;
      expect(buyer.isOpen, isFalse);
      expect(buyer.fits(348000), isTrue);
      expect(PurchaseMonth.fromMap(null), isNull);
    });
  });

  test('lo que no aparece pagado va aparte, y el mismo día manda el monto', () {
    expect([for (final bill in ahead.unclear) bill.title], ['IVA de octubre']);
    expect(
      [for (final bill in ahead.coming) bill.title].take(3),
      ['IVA de noviembre', 'Contador', 'Sueldos'],
    );
  });

  group('lo que falta que aparezca en el banco', () {
    final tuesday = day(2026, 12, 29);
    CashAhead read([Map<String, Object?>? raw]) =>
        CashAhead.fromMap(raw ?? cashAheadWaitingRaw())!;
    List<String> said(CashBill bill) =>
        aheadWaitingBillFacts(bill, today: tuesday);

    test('se resta de lo que hay, y se dice cuánto y qué es', () {
      final ahead = read();
      expect(
          ahead.total, ahead.funds.cash + ahead.funds.bank + ahead.funds.cards);
      expect(ahead.available, 780000);
      expect(ahead.available, cashAheadWaitingRaw()['available'],
          reason: 'la misma resta que hace la base');
      final waiting = ahead.waiting!;
      expect(waiting.through, day(2026, 12, 16));
      expect(aheadWaitingTitle(waiting), 'Falta que aparezcan 3 pagos');
      expect(aheadWaitingFacts(waiting),
          ['Contador', 'IVA de noviembre', 'Sueldos']);
      expect(waiting.rows.map(said), [
        ['Venció el 20 de diciembre'],
        ['Venció el 21 de diciembre', 'estimado'],
        ['Venció el 21 de diciembre'],
      ]);
    });

    test('no se pregunta ni va en lo que viene', () {
      final ahead = read();
      expect(ahead.unclear, isEmpty);
      expect([for (final bill in ahead.coming) bill.on.day], [28, 4, 5, 11]);
    });

    test('dos semanas de sueldos son un renglón, como en «Hoy»', () {
      final waiting = read(cashAheadWaitingRaw(weeks: 2)).waiting!;
      expect(aheadWaitingTitle(waiting), 'Falta que aparezcan 3 pagos');
      final wages = waiting.rows.last;
      expect([wages.title, wages.amount], ['Sueldos de 2 semanas', 200000]);
      expect(wages.route, '/hr/payroll?voucher=v1', reason: 'la más vieja');
      expect(waiting.rows.fold(0, (sum, bill) => sum + bill.amount),
          waiting.total);
    });

    test('uno que alguien dijo que salió del banco sigue restando', () {
      final raw = cashAheadWaitingRaw();
      ((raw['waiting']! as Map)['items'] as List).removeRange(1, 3);
      (((raw['waiting']! as Map)['items'] as List).single as Map)['paid'] =
          '2026-12-22';
      (raw['waiting']! as Map)['total'] = 10000;
      final ahead = read(raw);
      expect(ahead.available, 990000);
      expect(aheadWaitingTitle(ahead.waiting!), 'Falta que aparezca 1 pago');
      final paid = ahead.waiting!.rows.single;
      expect(said(paid), ['Pagado el 22 de diciembre']);
      expect(paid.canSettle, isFalse, reason: 'ya se contestó');
    });

    test('lo que la cartola cubre y no trae se debe, y dice hasta cuándo', () {
      final raw = cashAheadWaitingRaw();
      final bills = (raw['bills']! as List).cast<Map<String, Object?>>();
      bills[1]
        ..remove('unclear')
        ..remove('waits')
        ..['missing'] = '2027-01-03';
      bills[2]['missing'] = '2027-01-03';
      final coming = read(raw).coming;
      expect(aheadBillFacts(coming.first, today: tuesday), [
        'Venció el 21 de diciembre',
        'no está en la cartola al 3 ene',
        'estimado',
      ]);
      expect(aheadWeekFacts(coming[1], today: tuesday), [
        'Venció el 28 de diciembre',
        'nómina guardada',
        'no está en la cartola al 3 ene',
      ]);
    });

    test('una base que todavía no lo trae muestra lo de antes', () {
      expect(ahead.waiting, isNull);
      expect(ahead.available, ahead.total);
      expect(CashWaiting.fromMap({'total': 0, 'items': <Object?>[]}), isNull);
    });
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
