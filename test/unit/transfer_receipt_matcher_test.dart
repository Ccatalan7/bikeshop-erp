import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/receipt_option.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_matcher.dart';

import '../support/fake_transfer_receipt_service.dart';

ReceiptMatch match(
  String payee,
  int amount, {
  TransferReceiptSheet? sheet,
  DateTime? on,
  ReceiptParty? party,
}) =>
    TransferReceiptMatcher.match(
        readingOf(payee, amount, on: on), sheet ?? sheetOf(),
        party: party);

String keys(List<ReceiptOption> options) =>
    options.map((option) => option.key).join(' ');

RegisteredPayment paid(
  DateTime on, {
  String id = 'pago',
  List<String> names = const ['Tomás Vera'],
  bool other = false,
  bool same = false,
  DateTime? seenOn,
}) =>
    RegisteredPayment(
      targetKind: 'expense_payment',
      targetId: id,
      on: on,
      what: RegisteredPaymentKind.wages,
      from: d(12, 21),
      to: d(12, 27),
      partyKind: names.isEmpty ? null : ReceiptPartyKind.employee,
      partyId: names.isEmpty ? null : 'tomas',
      names: names,
      hasOtherProof: other,
      mayBeSameProof: same,
      seenOn: seenOn,
    );

void main() {
  group('una sola cosa calza', () {
    test('el sueldo de la semana que terminó', () {
      final it = match('Tomas Vera Diaz', 118300);
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.key, 'wages:tomas-21');
      expect(it.party!.name, 'Tomás Vera');
      expect(keys(it.others), 'advance:tomas expense');
    });

    test('el pedido de un proveedor, por cualquiera de sus nombres', () {
      final it = match('IMPORTADORA AUSTRAL SPA', 164900);
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.key, 'order:48213');
    });

    test('el pedido con lo que nos debían descontado', () {
      final supply = ReceiptSupply(
          key: order.key,
          kind: order.kind,
          supplier: order.supplier,
          total: 164900,
          on: order.on,
          owes: 5100,
          dues: const ['falta-1']);
      final it = match('Importadora Austral SpA', 159800,
          sheet: sheetOf(supplies: [supply]));
      expect(it.chosen!.pays, {
        'kind': 'supplier',
        'key': order.key,
        'dues': ['falta-1']
      });
    });

    test('el arriendo de este mes', () {
      final it = match('CLAUDIA RIVAS MORA', 420000,
          sheet: sheetOf(bills: [rent(12)]));
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.key, rent(12).key);
    });

    test('a quien siempre va a la misma categoría', () {
      final it = match('ANA LAGOS PEREZ', 15000);
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.pays,
          {'kind': 'expense', 'name': 'Ana Lagos', 'account': 'aseo'});
    });

    test('un proveedor sin nada anotado: la compra llega después', () {
      final it = match('Rodados del Sur', 90000, sheet: sheetOf(supplies: []));
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.pays, {'kind': 'supplier', 'key': 'supplier:rodados'});
    });
  });

  group('ya está anotado', () {
    test('con dos semanas iguales y una escrita a mano, no paga la otra', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(
              weeks: [week(tomas, d(12, 14))], registered: [paid(d(12, 28))]));
      expect(it.answer, ReceiptAnswer.registered);
      expect(it.chosen!.pays, {
        'kind': 'linked',
        'target_kind': 'expense_payment',
        'target_id': 'pago'
      });
      expect(keys(it.others), contains('wages:tomas-14'),
          reason: 'por si es otra');
    });

    test('escrito otro día cercano, se pregunta', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [paid(d(12, 30))]), on: d(12, 28));
      expect(it.answer, ReceiptAnswer.choose);
      expect(it.chosen, isNull);
      expect(keys(it.options), 'registered:pago wages:tomas-21');
    });

    test('el de la semana pasada, por el mismo monto, no estorba', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [paid(d(12, 21))]));
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.key, 'wages:tomas-21');
    });

    test('uno con otro comprobante es otra transferencia', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [paid(d(12, 28), other: true)]));
      expect(it.chosen!.key, 'wages:tomas-21');
    });

    test('sin número no se sabe si es el mismo: se muestra ése', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [paid(d(12, 27), same: true)]));
      expect(it.answer, ReceiptAnswer.registered);
    });

    test('la cartola lo mostró ese día, o lo mostró otro', () {
      expect(
          match('Tomas Vera Diaz', 118300,
                  sheet:
                      sheetOf(registered: [paid(d(12, 30), seenOn: d(12, 28))]))
              .answer,
          ReceiptAnswer.registered);
      expect(
          match('Tomas Vera Diaz', 118300,
                  sheet:
                      sheetOf(registered: [paid(d(12, 28), seenOn: d(12, 22))]))
              .chosen!
              .key,
          'wages:tomas-21');
    });

    test('uno de ese día sin decir a quién también se pregunta', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [paid(d(12, 28), names: const [])]));
      expect(it.answer, ReceiptAnswer.choose);
    });

    test('el de otra persona por el mismo monto no es éste', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(registered: [
            RegisteredPayment(
                targetKind: 'expense_payment',
                targetId: 'ajeno',
                on: d(12, 28),
                what: RegisteredPaymentKind.wages,
                partyKind: ReceiptPartyKind.employee,
                partyId: 'bruno',
                names: const ['Bruno Soto'])
          ]));
      expect(it.chosen!.key, 'wages:tomas-21');
    });
  });

  group('no se marca nada solo', () {
    test('con dos semanas iguales, la más cercana primero', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet:
              sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]));
      expect(it.answer, ReceiptAnswer.choose);
      expect(it.chosen, isNull);
      expect(keys(it.options), 'wages:tomas-21 wages:tomas-14');
    });

    // Agosto de 2026: la semana que se pagaba no estaba guardada, y la anterior
    // era la única pendiente de ese monto.
    test('si la única que calza no es la última que terminó', () {
      final it = match('Tomas Vera Diaz', 118300,
          sheet: sheetOf(weeks: [week(tomas, d(12, 14))]));
      expect(it.answer, ReceiptAnswer.choose);
      expect(keys(it.options), 'wages:tomas-14');
    });

    test('a un trabajador, por otro monto: anticipo o Nóminas', () {
      final it = match('Bruno Soto Leiva', 25000);
      expect(it.answer, ReceiptAnswer.choose);
      expect(keys(it.options), 'advance:bruno payroll');
    });

    test('el arriendo reajustado', () {
      final it = match('Claudia Rivas', 433000);
      expect(it.answer, ReceiptAnswer.choose);
      expect(keys(it.options), rent(12).key);
    });

    test('un proveedor por otro monto que su pedido', () {
      final it = match('Rodados del Sur', 90000);
      expect(it.answer, ReceiptAnswer.choose);
      expect(keys(it.options), 'order:48213 supplier:rodados');
    });
  });

  group('nadie conocido', () {
    test('es un gasto, y falta decir de qué', () {
      final it = match('FERRETERIA EL PERNO', 23990);
      expect(it.answer, ReceiptAnswer.expense);
      expect(it.party, isNull);
      expect((it.chosen! as ExpenseOption).account, isNull);
    });

    test('lo que se debe por ese monto a otro queda a mano, sin marcarlo', () {
      final it = match('Marta Vidal Rojas', 118300);
      expect(it.answer, ReceiptAnswer.expense);
      expect(keys(it.others), 'wages:tomas-21');
    });

    test('quien está mirando dice a quién fue', () {
      final it = match('Marta Vidal Rojas', 118300, party: tomas);
      expect(it.answer, ReceiptAnswer.one);
      expect(it.chosen!.key, 'wages:tomas-21');
    });

    test('y la vez siguiente ya se sabe', () {
      final it =
          match('Marta Vidal Rojas', 118300, sheet: sheetOf(known: tomas));
      expect(it.answer, ReceiptAnswer.one);
      expect(it.party!.name, 'Tomás Vera');
    });
  });

  test('el mismo comprobante, ya anotado', () {
    final noted = NotedReceipt(
        id: 'uno',
        amount: 118300,
        on: d(12, 28),
        payee: 'Tomas Vera Diaz',
        kind: NotedReceiptKind.wages);
    expect(
        match('Tomas Vera Diaz', 118300, sheet: sheetOf(noted: noted)).answer,
        ReceiptAnswer.noted);
  });
}
