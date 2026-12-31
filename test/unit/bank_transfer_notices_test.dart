import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_autopilot_questions.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_transfer_notices.dart';

typedef Json = Map<String, dynamic>;

Json _credit(String id, String day, String who,
        {int amount = 9000, int ordinal = 1}) =>
    {
      'id': id,
      'file_sha256': 'a' * 64,
      'source_row_id': id,
      'ordinal': ordinal,
      'booking_date': day,
      'direction': 'credit',
      'amount': amount,
      'balance': 100000 + ordinal,
      'description': 'Traspaso De: $who',
      'normalized_description': 'traspaso de ${who.toLowerCase()}',
    };

Json _sale(String id, String customer, String noted, {int amount = 9000}) => {
      'target_id': id,
      'target_kind': 'sales_payment',
      'direction': 'credit',
      'amount': amount,
      'occurred_on': noted.substring(0, 10),
      'noted_at': '$noted-03:00',
      'label': 'Venta $id',
      'document_number': id,
      'counterparty': customer,
      'counterparty_kind': 'customer',
      'counterparty_names': [customer],
      'payment_method_code': 'transfer',
    };

Json _notice(String id, String payer, String received, String bankDay,
        {int amount = 9000, String? of}) =>
    {
      'id': id,
      'amount': amount,
      'payer': payer,
      'received_at': '$received-03:00',
      'bank_day': bankDay,
      if (of != null) 'payment_id': of,
    };

Json _settled(String day, String who, {int amount = 9000}) => {
      'import_id': 'antes',
      'file_sha256': 'b' * 64,
      'source_row_id': 'antes-$day',
      'booking_date': day,
      'direction': 'credit',
      'amount': amount,
      'disposition': 'reconciled',
      'action': 'associate_existing',
      'description': 'Traspaso De: $who',
    };

Json _decide(
  List<Json> rows, {
  List<Json> sales = const [],
  List<Json> notices = const [],
  List<Json> settled = const [],
}) =>
    BankAutopilotQuestions.decide({
      'erp_account_id': 'bank',
      'rows': rows,
      'notices': notices,
      'catalog': {'candidates': sales, 'reconciled_rows': settled},
      'accounts': [
        {'id': 'income', 'code': '4100', 'type': 'income', 'name': 'Ventas'},
      ],
    });

List<String> _labels(Json question) =>
    [for (final option in question['options'] as List) option['label']];

/// The sale each movement was closed with, or what was asked about it.
Map<String, String> _outcome(Json result) => {
      for (final Json decision in result['decisions'])
        decision['row_id']:
            decision['action']['allocations'].single['target_id'],
      for (final Json question in result['questions'])
        question['row_id']: '${question['detail']}: ${_labels(question)}',
    };

void main() {
  // What happened on 2026-12-30, with invented people: a transfer of the
  // 10th in the evening, and a sale written down on the 23rd, an hour after
  // somebody else's notice for the same amount.
  final movement = _credit('abono', '2026-12-11', 'Rosa Elvira Tapia Mena');
  final sale = _sale('FV-90001', 'Escuela', '2026-12-23T15:08:00');
  final itsNotice =
      _notice('n1', 'Rosa Tapia Mena', '2026-12-10T15:58:00', '2026-12-11');
  final other =
      _notice('n2', 'Bruno Salas Vidal', '2026-12-23T14:11:00', '2026-12-24');

  test('una venta que pagó otra persona ya no se ofrece', () {
    expect(_outcome(_decide([movement], sales: [sale])),
        {'abono': 'FV-90001 · Escuela · Fecha distante: [Es esa]'},
        reason: 'sin los avisos sólo se ve el mismo monto');
    expect(
        _outcome(
            _decide([movement], sales: [sale], notices: [itsNotice, other])),
        {'abono': 'Sin venta por este monto: [Venta sin registrar]'});
    expect(_outcome(_decide([movement], sales: [sale], notices: [other])),
        {'abono': 'Sin venta por este monto: [Venta sin registrar]'},
        reason: 'basta el aviso de la venta: la cartola ya dice quién pagó');
  });

  test('y se cierra sola con el abono de quien avisó el banco', () {
    final result = _decide([
      movement,
      _credit('suyo', '2026-12-24', 'Bruno Andres Salas Vidal', ordinal: 2),
    ], sales: [
      sale
    ], notices: [
      itsNotice,
      other
    ]);
    expect(_outcome(result), {
      'suyo': 'FV-90001',
      'abono': 'Sin venta por este monto: [Venta sin registrar]',
    });
    expect(
        result['decisions'].single['evidence'],
        'Venta FV-90001 · aviso del banco con ese nombre y monto, '
        'un día antes');
  });

  test('dos pagos iguales del mismo cliente anotados juntos', () {
    // The measured exception: the closest notice would have taken the first
    // payment away from its own movement.
    final sales = [
      _sale('FV-1', 'Elena Prado Rivas', '2026-10-22T18:26:00'),
      _sale('FV-2', 'Elena Prado Rivas', '2026-10-22T19:07:00'),
    ];
    final notices = [
      _notice('n1', 'Elena Prado', '2026-10-19T12:44:00', '2026-10-19'),
      _notice('n2', 'Elena Prado', '2026-10-22T18:24:00', '2026-10-23'),
    ];
    final first = _credit('antes', '2026-10-19', 'Elena Prado Rivas');
    expect(_outcome(_decide([first], sales: sales, notices: notices)),
        _outcome(_decide([first], sales: sales)),
        reason: 'no descarta ninguna: decide una persona, como hasta ahora');
    expect(
        _labels(_decide([first], sales: sales, notices: notices)['questions']
            .single),
        hasLength(2));
  });

  group('qué movimientos descarta', () {
    List<BankReconciliationCandidate> tie(List<Json> sales, List<Json> notices,
            [List<BankReconciledRow> settled = const []]) =>
        BankTransferNotices.tie([
          for (final s in sales)
            BankReconciliationCandidate(
              targetKind: BankReconciliationTargetKind.salesPayment,
              targetId: s['target_id'],
              direction: BankMovementDirection.credit,
              amountClp: s['amount'],
              occurredOn:
                  BankCivilDate.fromDateTime(DateTime.parse(s['occurred_on'])),
              label: s['label'],
              counterparty: s['counterparty'],
              paymentMethodCode: s['payment_method_code'],
              notedAt: DateTime.parse(s['noted_at']),
            )
        ], notices: [
          for (final n in notices)
            BankTransferNotice(
              id: n['id'],
              amountClp: n['amount'],
              receivedAt: DateTime.parse(n['received_at']),
              bankDay:
                  BankCivilDate.fromDateTime(DateTime.parse(n['bank_day'])),
              payer: n['payer'],
              paymentId: n['payment_id'],
            )
        ], settled: settled);
    bool allow(BankReconciliationCandidate sale, String day, String who,
            [int amount = 9000]) =>
        BankTransferNotices.allow(
            BankStatementMovement(
              sourceRowId: 'm',
              ordinal: 1,
              bookingDate: BankCivilDate.fromDateTime(DateTime.parse(day)),
              description: 'Traspaso De: $who',
              normalizedDescription: 'traspaso de',
              direction: BankMovementDirection.credit,
              amountClp: amount,
              sourcePage: 1,
              sourceLineStart: 1,
              sourceLineEnd: 1,
            ),
            sale);

    test('sin aviso, ninguno', () {
      final alone = tie([sale], const []).single;
      expect(allow(alone, '2026-12-11', 'Rosa Tapia'), isTrue);
    });

    test('el mismo día a otro nombre también', () {
      final tied = tie([sale], [other]).single;
      expect(allow(tied, '2026-12-24', 'Bruno Salas'), isTrue);
      expect(allow(tied, '2026-12-24', 'Rosa Elvira Tapia'), isFalse);
      expect(allow(tied, '2026-12-24', 'Bruno Salas', 18000), isFalse,
          reason: 'el aviso dice el monto: no es parte de algo más grande');
    });

    test('un hábil antes o después sigue siendo el suyo', () {
      // At 13:59 on a Friday the bank may show it on Monday.
      final tied = tie([
        _sale('FV-3', 'Escuela', '2026-12-18T14:30:00')
      ], [
        _notice('n', 'Bruno Salas', '2026-12-18T13:59:00', '2026-12-18')
      ]).single;
      expect(allow(tied, '2026-12-21', 'Bruno Salas'), isTrue);
      expect(allow(tied, '2026-12-22', 'Bruno Salas'), isFalse);
    });

    test('la que se anota mirando el teléfono, antes de que llegue el correo',
        () {
      BankReconciliationCandidate noted(String at) =>
          tie([_sale('FV-9', 'Escuela', at)], [other]).single;
      expect(noted('2026-12-23T14:07:00').notices, hasLength(1));
      expect(noted('2026-12-23T13:50:00').notices, isEmpty);
    });

    test('un aviso que puede ser de dos ventas no prueba nada', () {
      final sales = tie([
        sale,
        _sale('FV-4', 'Club de Paseo', '2026-12-23T14:40:00'),
      ], [
        other
      ]);
      expect(sales.every((s) => s.notices.isEmpty), isTrue);
    });

    test('el que ya tiene su movimiento conciliado tampoco', () {
      final tied = tie([
        sale
      ], [
        other
      ], [
        BankReconciledRow(
          importId: 'i',
          fileSha256: 'f',
          sourceRowId: 'r',
          bookingDate: const BankCivilDate(2026, 12, 24),
          direction: BankMovementDirection.credit,
          amountClp: 9000,
          disposition: BankReconciliationDisposition.reconciled,
          action: 'associate_existing',
          description: 'Traspaso De: Bruno Andres Salas Vidal',
        )
      ]).single;
      expect(tied.notices, isEmpty);
    });

    test('a nombre del cliente puede ser otra transferencia suya', () {
      // Written down ten days after the only notice in that name: the one it
      // records may be another, whose bank mailed nothing.
      final late = tie([
        _sale('FV-5', 'Elena Prado Rivas', '2026-11-20T10:00:00')
      ], [
        _notice('n', 'Elena Prado', '2026-11-10T09:00:00', '2026-11-10')
      ]).single;
      expect(late.notices, hasLength(1));
      expect(allow(late, '2026-11-19', 'Elena Prado Rivas'), isTrue);
      expect(allow(late, '2026-11-19', 'Rosa Elvira Tapia'), isFalse);

      final right = tie([
        _sale('FV-6', 'Elena Prado Rivas', '2026-11-10T09:20:00')
      ], [
        _notice('n', 'Elena Prado', '2026-11-10T09:00:00', '2026-11-10')
      ]).single;
      expect(allow(right, '2026-11-04', 'Elena Prado Rivas'), isFalse,
          reason: 'anotada justo después de su aviso, es ésa');

      final byAnother = tie([sale], [other]).single;
      expect(allow(byAnother, '2026-12-28', 'Escuela'), isTrue,
          reason: 'calzar por la hora no pesa más que el nombre del cliente');
    });
  });

  // Somebody pays for the shop's customer and the phone asks. It is answered
  // at night, eight hours later: neither the name nor the hour says which of
  // the two sales it is.
  group('la que alguien confirmó desde el teléfono', () {
    final paid = [_credit('abono', '2026-12-23', 'Bruno Andres Salas Vidal')];
    final atNight = _sale('FV-9', 'Escuela', '2026-12-23T19:10:00');
    final another = _sale('FV-14', 'Club de Paseo', '2026-12-22T12:00:00');
    Json told([String? of]) =>
        _notice('n', 'Bruno Salas Vidal', '2026-12-23T11:05:00', '2026-12-23',
            of: of);

    test('se cierra sola: no se pregunta dos veces', () {
      expect(
          _outcome(_decide(paid, sales: [atNight, another], notices: [told()]))[
              'abono'],
          contains('2 ventas por este monto'));
      expect(
          _outcome(_decide(paid,
              sales: [atNight, another], notices: [told('FV-9')])),
          {'abono': 'FV-9'});
    });

    test('aunque quien pagó tenga una venta igual a su nombre', () {
      final his = _sale('FV-10', 'Bruno Salas Vidal', '2026-12-28T10:00:00');
      expect(
          _outcome(_decide([
            ...paid,
            _credit('otro', '2026-12-28', 'Bruno Andres Salas Vidal',
                ordinal: 2),
          ], sales: [
            atNight,
            his
          ], notices: [
            told('FV-9'),
            _notice(
                'n2', 'Bruno Salas Vidal', '2026-12-28T09:50:00', '2026-12-28',
                of: 'FV-10'),
          ])),
          {'abono': 'FV-9', 'otro': 'FV-10'});
    });

    test('ya no es de otra transferencia del mismo cliente', () {
      // Nobody has written down the one of the 9th.
      final sale = _sale('FV-11', 'Elena Prado Rivas', '2026-11-12T19:30:00');
      final before = [_credit('antes', '2026-11-09', 'Elena Prado Rivas')];
      Json notice([String? of]) =>
          _notice('n', 'Elena Prado', '2026-11-12T11:00:00', '2026-11-12',
              of: of);
      expect(_outcome(_decide(before, sales: [sale], notices: [notice()])),
          {'antes': 'FV-11'},
          reason: 'por el nombre, el monto y los días, se la llevaba');
      expect(
          _outcome(_decide(before, sales: [sale], notices: [notice('FV-11')])),
          {'antes': 'Sin venta por este monto: [Venta sin registrar]'});
    });

    test('con su pago en la cartola, no es de nadie más', () {
      final noted = _sale('FV-12', 'Club de Paseo', '2026-12-23T11:20:00');
      final row = [_credit('abono', '2026-12-29', 'Rosa Elvira Tapia')];
      expect(_outcome(_decide(row, sales: [noted], notices: [told()])),
          {'abono': 'Sin venta por este monto: [Venta sin registrar]'},
          reason: 'la que se anotó al lado parecía la suya');
      expect(_outcome(_decide(row, sales: [noted], notices: [told('FV-9')])),
          _outcome(_decide(row, sales: [noted])));
    });

    test('de dos iguales, la que ya está en la cartola es la otra', () {
      expect(
          _outcome(_decide(paid, sales: [
            atNight,
            another
          ], notices: [
            told('FV-9'),
            _notice(
                'n2', 'Bruno Salas Vidal', '2026-12-23T11:09:00', '2026-12-23',
                of: 'FV-13'),
          ], settled: [
            _settled('2026-12-24', 'Bruno Andres Salas Vidal')
          ])),
          {'abono': 'FV-9'});
    });
  });

  test('otra venta con su aviso deja de ser gemela', () {
    final rows = [_credit('abono', '2026-12-15', 'Clara Ines Muñoz Rey')];
    final mine = _sale('FV-7', 'Venta de mostrador', '2026-12-15T11:00:00');
    final twin = _sale('FV-8', 'Escuela', '2026-12-17T16:30:00');
    expect(_outcome(_decide(rows, sales: [mine, twin]))['abono'],
        contains('2 ventas por este monto'));
    expect(
        _outcome(_decide(rows, sales: [
          mine,
          twin
        ], notices: [
          _notice('n', 'Bruno Salas', '2026-12-17T16:10:00', '2026-12-18')
        ])),
        {'abono': 'FV-7'});
  });

  test('lo ya conciliado se lee del catálogo', () {
    final result = _decide([movement],
        sales: [sale],
        notices: [other],
        settled: [_settled('2026-12-24', 'Bruno Andres Salas Vidal')]);
    expect(_outcome(result)['abono'], contains('Es esa'),
        reason: 'ese aviso ya tiene dueño: la venta queda como antes');
  });
}
