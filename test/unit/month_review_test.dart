import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/models/month_review.dart';
import 'package:vinabike_erp/modules/accounting/models/month_review_copy.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

import '../support/fake_month_review_service.dart';

/// El mes, cerrado y explicado (20261218013000).
void main() {
  final today = DateTime.utc(2026, 12, 17);
  final november = MonthDetail.fromMap(monthDetailsRaw()['2026-11'])!;
  final december = MonthDetail.fromMap(monthDetailsRaw()['2026-12'])!;

  MonthPart part(
    MonthPartKind kind,
    int value,
    int before,
    List<(String, int, int)> lines,
  ) =>
      MonthPart(
        kind: kind,
        value: value,
        before: before,
        lines: [
          for (final (label, now, then) in lines)
            MonthLine(key: label, label: label, value: now, before: then),
        ],
      );

  group('qué movió una parte', () {
    test('la línea que sola explica la mitad del cambio', () {
      final sales = part(MonthPartKind.sales, 800000, 900000, [
        ('Repuestos', 500000, 620000),
        ('Servicios', 300000, 280000),
      ]);
      expect(sales.driver?.label, 'Repuestos');
      expect(monthPartFacts(sales, partial: false),
          [r'$100.000 menos', 'Repuestos −\$120.000']);
    });

    test('si se reparte, ninguna', () {
      final sales = part(MonthPartKind.sales, 700000, 1000000, [
        ('Repuestos', 300000, 400000),
        ('Servicios', 250000, 350000),
        ('Accesorios', 150000, 250000),
      ]);
      expect(sales.driver, isNull);
      expect(monthPartFacts(sales, partial: false), [r'$300.000 menos']);
    });

    test('en un cambio chico no hay nada que explicar', () {
      final goods = part(MonthPartKind.goods, 516000, 519000, [
        ('Repuestos', 400000, 450000),
        ('Accesorios', 116000, 69000),
      ]);
      expect(goods.driver, isNull);
      expect(monthPartFacts(goods, partial: false), [r'$3.000 menos']);
    });

    test('con una sola línea ya lo dice la parte', () {
      final rent = part(
          MonthPartKind.rent, 600000, 500000, [('Arriendo', 600000, 500000)]);
      expect(rent.driver, isNull);
      expect(monthPartFacts(rent, partial: false), [r'$100.000 más']);
    });

    test('sin mes anterior no se compara, y menos de cien pesos es igual', () {
      expect(
          monthPartFacts(
              const MonthPart(kind: MonthPartKind.sales, value: 1000),
              partial: false),
          isEmpty);
      expect(
          monthPartFacts(
              const MonthPart(
                  kind: MonthPartKind.rent, value: 499467, before: 499466),
              partial: false),
          ['Igual']);
    });
  });

  test('lo que nadie anotó dice de dónde sale', () {
    List<String> facts(MonthPartKind kind, {bool estimated = true}) =>
        monthPartFacts(
          MonthPart(kind: kind, value: 1000, estimated: estimated),
          partial: true,
        );
    expect(facts(MonthPartKind.wages), ['Según las horas marcadas']);
    expect(facts(MonthPartKind.rent), ['Según el último arriendo']);
    expect(facts(MonthPartKind.rent, estimated: false), ['Lo que va del mes']);
  });

  group('la cifra grande', () {
    MonthMark mark(String month, int result, {bool partial = false}) =>
        MonthMark(month: monthFrom(month)!, result: result, partial: partial);

    test('quedaron, faltaron, y el que va corriendo', () {
      String label(MonthMark mark) => monthFigureLabel(mark, today: today);
      expect(label(mark('2026-11', 1)), 'En noviembre quedaron');
      expect(label(mark('2026-04', -1)), 'En abril faltaron');
      expect(label(mark('2025-12', 5)), 'En diciembre de 2025 quedaron');
      expect(label(mark('2026-12', -1, partial: true)),
          'En diciembre, hasta el 17, faltan');
      expect(label(mark('2026-12', 1, partial: true)),
          'En diciembre, hasta el 17, quedan');
    });

    test('contra el anterior, con su propia cifra', () {
      expect(monthBeforeLabel(mark('2026-03', -257753), today: today),
          r'En marzo faltaron $257.753');
    });

    test('en una barra angosta, en miles', () {
      expect(monthThousands(827476), '827');
      expect(monthThousands(-257753), '−258');
      expect(monthThousands(1250000), '1.250');
      expect(monthThousands(-300), '0');
    });
  });

  group('lo que falta para creerle', () {
    String text(MonthCheck check) {
      final said = monthCheckText(check, today: today);
      return [said.title, ...said.facts].join(' · ');
    }

    test('cada cosa con su nombre, y lo que esta versión no conoce no sale',
        () {
      expect([
        for (final check in november.checks) text(check)
      ], [
        r'Banco · 2 movimientos sin explicar · $65.000',
        r'Caja · Faltaron $15.000 · sin explicar',
        r'IVA de noviembre · $100.000 · vence el domingo 20',
        r'Ventas por cobrar · 1 venta · $44.000',
      ]);
      expect(text(december.checks.single),
          'Cartola · Llega hasta el 10 de diciembre');
    });

    test('un pago que no aparece no es uno que viene', () {
      MonthCheck vat(String on, {bool waiting = true}) => MonthCheck(
            kind: MonthCheckKind.bill,
            waiting: waiting,
            amount: 1000,
            title: 'IVA',
            on: DateTime.parse('${on}T00:00:00Z'),
          );
      expect(text(vat('2026-11-20', waiting: false)),
          r'IVA · $1.000 · no aparece pagado');
      expect(text(vat('2026-12-18')), r'IVA · $1.000 · vence mañana');
      expect(
          text(vat('2026-12-15')), r'IVA · $1.000 · venció el 15 de diciembre');
    });

    test('lo que sobró en la caja no es lo que faltó', () {
      expect(text(const MonthCheck(kind: MonthCheckKind.cash, amount: -5640)),
          r'Caja · Sobraron $5.640 · sin explicar');
    });

    test('cada cosa lleva adonde se arregla, o se abre ahí mismo', () {
      expect([
        for (final check in november.checks) monthCheckRoute(check)
      ], [
        null,
        '/accounting/cash',
        '/accounting/available?bill=vat%3A2026-11',
        null,
      ]);
      final owed = november.checks.last;
      expect(
          monthCheckLineRoute(owed, owed.lines.single), '/sales/invoices/f1');
      expect(
          monthCheckLineFacts(owed.lines.single), ['FV-1', '15 de noviembre']);
      final bank = november.checks.first;
      expect(monthCheckLineRoute(bank, bank.lines.first),
          '/accounting/bank-reconciliation');
    });
  });

  test('lo que quedaba al cerrar sale de lo que cambió', () {
    // Doce mil más de gastos y cinco mil más vendidos: quedaban siete mil más.
    expect(november.closedResult, 177000);
    expect(december.closedResult, isNull);
    expect(monthLateFact(november.late.first), 'Gasto del 5 de noviembre');
    expect(monthLateFact(november.late.last), 'Asiento del 25 de noviembre');
    expect(monthClosedLabel(november.closedAt!, today: today),
        'Cerrado el 4 de diciembre');
  });

  test('el mes viaja con su código', () {
    expect(monthCode(DateTime.utc(2026, 3)), '2026-03');
    expect(monthFrom('2026-03'), DateTime.utc(2026, 3));
    for (final wrong in ['2026-13', '2026-00', '2026-3', 'marzo', '', null]) {
      expect(monthFrom(wrong), isNull, reason: '$wrong');
    }
  });

  test('un taller sin ventas no tiene meses', () {
    final review = MonthReview.fromMap({'today': '2026-12-17', 'months': []})!;
    expect(review.months, isEmpty);
    expect(review.detail, isNull);
  });

  test('mirar un mes es una lectura, y aceptarlo no', () {
    RequestSafety safety(String rpc) => classifyRequest(
          'POST',
          Uri.parse('https://example.invalid/rest/v1/rpc/$rpc'),
        );
    expect(safety('month_review_v1').effect, RequestEffect.read);
    expect(safety('accept_month_v1').effect, isNot(RequestEffect.read));
    expect(safety('accept_month_v1').label, 'Cierre del mes');
  });
}
