import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_autopilot_questions.dart';

typedef Json = Map<String, dynamic>;

const _movement = <String, dynamic>{
  'id': 'row',
  'source_row_id': 'source',
  'ordinal': 1,
  'booking_date': '2026-05-08',
  'direction': 'debit',
  'amount': 43000,
  'balance': 71000,
  'description': 'App-traspaso a: Técnico Taller',
  'normalized_description': 'app traspaso a tecnico taller',
  'counterparty_observed': 'Técnico Taller',
};

const _payment = <String, dynamic>{
  'target_id': 'pay',
  'target_kind': 'expense_payment',
  'document_number': 'GTO-51',
  'label': 'Gasto',
  'counterparty': 'Técnico Taller',
  'direction': 'debit',
  'amount': 43000,
  'occurred_on': '2026-05-08',
};

final _incoming = <String, dynamic>{
  ..._movement,
  'direction': 'credit',
  'description': 'Traspaso de: Cliente Taller',
  'normalized_description': 'traspaso de cliente taller',
  'counterparty_observed': 'Cliente Taller',
};

const _salary = <String, dynamic>{
  'voucher_id': 'week',
  'period_label': 'Semana 17',
  'line_id': 'line',
  'employee_name': 'Técnico Taller',
  'period_end': '2026-05-10',
  'payable_from': '2026-05-09',
  'status': 'confirmed',
  'amount': 43000,
};

Json _facts({
  Json row = _movement,
  List<Json> candidates = const [],
  List<Json> history = const [],
  List<Json> salaries = const [],
  bool income = true,
}) =>
    {
      'erp_account_id': 'bank',
      'rows': [
        {...row, 'file_sha256': 'a' * 64}
      ],
      'catalog': {
        'candidates': candidates,
        'decisions': history,
        'payroll_lines': salaries,
      },
      'accounts': [
        {'id': 'cost', 'code': '5100', 'type': 'expense', 'name': 'Insumos'},
        if (income)
          {'id': 'income', 'code': '4100', 'type': 'income', 'name': 'Ventas'},
      ],
      'payment_methods': [
        {
          'id': 'method',
          'code': 'transfer',
          'name': 'Transferencia',
          'account_id': 'bank',
        }
      ],
    };

Json _question(Json facts) {
  final result = BankAutopilotQuestions.decide(facts);
  expect(result['decisions'], isEmpty);
  final question = result['questions'].single as Json;
  expect(question['row_id'], 'row');
  return question;
}

void main() {
  test('3 · deshacer vuelve a preguntar, un borrador conserva el silencio', () {
    final held = {..._movement, 'held_by_person': true};
    final draft = _facts(row: held, candidates: [_payment]);
    final result = BankAutopilotQuestions.decide(draft);
    expect(result['questions'], isEmpty);
    expect(result['decisions'], isEmpty);

    final question = _question(_facts(
      row: {...held, 'undone': true},
      candidates: [_payment],
    ));
    final action = question['options'].single['action'];
    expect(action['action'], 'associate_existing');
    expect(action['allocations'].single['target_id'], 'pay');
  });

  test('3 · una regla de una fila deshecha requiere confirmación', () {
    final question = _question({
      ..._facts(row: {
        ..._movement,
        'description': 'Pago: Librería Técnica',
        'normalized_description': 'pago libreria tecnica',
        'counterparty_observed': null,
        'held_by_person': true,
        'undone': true,
      }),
      'rules': [
        {
          'id': 'rule',
          'pattern': 'libreria',
          'direction': 'debit',
          'account_id': 'cost',
          'action': 'post_journal',
          'description': 'Suministros',
        },
      ],
    });
    expect(question['options'].single['action']['action'], 'post_journal');
  });

  test('13 · un peso de diferencia muestra documento y monto sin elegir', () {
    final question = _question(_facts(candidates: [
      {..._payment, 'amount': 42999}
    ]));
    expect(question['detail'], contains('GTO-51'));
    expect(question['detail'], contains(r'$42.999'));
    expect(question['options'], isEmpty);
  });

  test('13 · el sueldo tampoco se redondea con un toque', () {
    final question = _question(_facts(salaries: [
      {
        ..._salary,
        'period_end': '2026-05-03',
        'payable_from': '2026-05-02',
        'amount': 42999
      },
    ]));
    expect(question['detail'], contains(r'$42.999'));
    expect(question['options'], isEmpty);
  });

  for (final thirdParty in [false, true]) {
    test('14 · dos ventas en una transferencia, tercero $thirdParty', () {
      Json sale(String id, int amount) => {
            'target_id': id,
            'target_kind': 'sales_payment',
            'document_number': id,
            'label': 'Venta',
            'counterparty':
                thirdParty ? 'Comprador Mayorista' : 'Cliente Taller',
            'counterparty_id': 'buyer',
            'counterparty_kind': 'customer',
            'payment_method_code': 'transfer',
            'direction': 'credit',
            'amount': amount,
            'occurred_on': '2026-05-08',
            if (!thirdParty)
              'bank_evidence': [
                {'date': '2026-05-08', 'amount': 43000}
              ],
          };
      final question = _question(_facts(
        row: _incoming,
        candidates: [sale('FV-81', 19000), sale('FV-82', 24000)],
      ));
      expect(question['detail'], '2 operaciones suman esto');
      final option = question['options'].single;
      expect(option['label'], contains('FV-81'));
      expect(option['label'], contains('FV-82'));
      final action = option['action'];
      expect(action['action'], 'associate_existing');
      final parts = action['allocations'] as List;
      expect(parts.map((p) => p['target_id']),
          unorderedEquals(['FV-81', 'FV-82']));
      expect(
          parts.map((p) => p['bank_amount']), unorderedEquals([19000, 24000]));
      for (final part in parts) {
        expect(part['target_amount'], part['bank_amount']);
      }
    });
  }

  test('la pregunta dice a nombre de quién está, salvo una venta de mostrador',
      () {
    Json sale(String id, String name) => {
          ..._payment,
          'target_id': id,
          'target_kind': 'sales_payment',
          'document_number': id,
          'label': 'Venta $id',
          'counterparty': name,
          'direction': 'credit',
        };
    final row = {
      ..._incoming,
      'description': 'Traspaso de: Rosario Quiroz',
      'normalized_description': 'traspaso de rosario quiroz',
      'counterparty_observed': 'Rosario Quiroz',
    };
    final other = _question(
        _facts(row: row, candidates: [sale('FV-7', 'Fernanda Albornoz')]));
    expect(other['detail'], 'FV-7 · Fernanda Albornoz · Otro nombre');
    final two = _question(_facts(row: row, candidates: [
      sale('FV-7', 'Cliente Mostrador'),
      sale('FV-8', 'Fernanda Albornoz')
    ]));
    expect([for (final option in two['options']) option['label']],
        unorderedEquals(['FV-7 · 08/05', 'FV-8 · Fernanda Albornoz · 08/05']));
  });

  test('15 · venta sin registrar sólo si el consejero armó la acción', () {
    final question = _question(_facts(row: _incoming));
    final option = question['options'].single;
    expect(option['label'], 'Venta sin registrar');
    expect(option['action']['action'], 'post_journal');
    expect(option['action']['journal']['counterpart_account_id'], 'income');
    expect(
        _question(_facts(row: _incoming, income: false))['options'], isEmpty);
  });

  test('16 · un cargo repetido a una persona nunca ofrece una regla', () {
    final question = _question(_facts(history: [
      {
        'direction': 'debit',
        'description': _movement['description'],
        'counterparty': _movement['counterparty_observed'],
        'amount': 43000,
        'action': 'post_journal',
        'account_id': 'cost',
        'text': 'Reembolso',
      }
    ]));
    final option = question['options'].single;
    expect(option['label'], 'Es eso');
    expect(option, isNot(contains('rule')));
    expect(option['action']['action'], 'post_journal');
  });

  test('17 · antes del cierre semanal sólo se puede esperar', () {
    final question = _question(_facts(salaries: [_salary]));
    expect(question['title'], 'Sueldo de Técnico Taller');
    expect(question['detail'], 'Se paga al cerrar la semana');
    expect(question['options'].single, {'label': 'Esperar', 'wait_days': 7});
  });

  test('18 · una cartola ausente conserva la opción de importe exacto', () {
    final question = _question({
      ..._facts(candidates: [_payment]),
      'gaps': [
        {
          'after': '2026-05-07',
          'before': '2026-05-09',
          'opening': 30000,
          'closing': 70000
        }
      ],
    });
    expect(question['detail'], contains('Falta una cartola'));
    expect(question['detail'], contains('GTO-51'));
    final action = question['options'].single['action'];
    expect(action['allocations'].single['target_id'], 'pay');
  });
}
