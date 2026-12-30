import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_autopilot.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_matcher.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_engine.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_review_facts.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_codec.dart';

import '../../tool/bank_engine/manifest.dart' as build;
import '../../tool/bank_engine/wire.dart' as wire;

typedef Json = Map<String, dynamic>;

final _transfer = <String, dynamic>{
  'id': 'row',
  'file_sha256': 'a' * 64,
  'source_row_id': 'm',
  'ordinal': 1,
  'description': 'Transferencia a Proveedor Norte',
  'counterparty_observed': 'Proveedor Norte',
  'normalized_description': 'transferencia a proveedor norte',
  'direction': 'debit',
  'amount': 34000,
  'balance': 99000,
  'booking_date': '2026-05-08',
};

const _payment = {
  'target_id': 'c',
  'target_kind': 'purchase_payment',
  'label': 'Factura 28',
  'counterparty': 'Proveedor Norte',
  'direction': 'debit',
  'amount': 34000,
  'occurred_on': '2026-05-08',
};

const _linked = {
  ..._payment,
  'bank_evidence': [
    {'date': '2026-05-08', 'amount': 34000}
  ],
};

final _charge = {
  ..._transfer,
  'description': 'Pago: Librería Técnica',
  'normalized_description': 'pago libreria tecnica',
  'counterparty_observed': null,
};

const _rule = {
  'id': 'rule',
  'pattern': 'libreria',
  'direction': 'debit',
  'account_id': 'cost',
  'action': 'post_journal',
  'description': 'Suministros',
};

const _history = {
  'decisions': [
    {
      'direction': 'debit',
      'description': 'Pago: Librería Técnica',
      'amount': 10000,
      'action': 'post_journal',
      'account_id': 'cost',
      'text': 'Suministros',
    }
  ]
};

final _card = {
  ..._transfer,
  'direction': 'credit',
  'description': 'Abono tarjetas',
  'normalized_description': 'abono tarjetas',
  'counterparty_observed': null,
};

const _term = {
  'profile_id': 'term',
  'provider_code': 'transbank',
  'provider_name': 'Terminal',
  'terminal_name': 'Principal',
  'descriptor_patterns': ['abono tarjetas'],
  'payment_method_code': 'card_debit',
  'instrument': 'debit',
  'effective_from': '2026-01-01',
  'clearing_since': '2026-04-03',
  'clearing_account_id': 'bridge',
};

Json _facts({
  Json? row,
  Json? second,
  List<Json> candidates = const [],
  Json catalog = const {},
  List<Json> rules = const [],
  Json? terminal,
  int balance = 45000,
}) =>
    {
      'rows': [row ?? _transfer, if (second != null) second],
      'erp_account_id': 'acct',
      'catalog': {...catalog, 'candidates': candidates},
      'rules': rules,
      'terminals': [if (terminal != null) terminal],
      'clearing': [
        {'account_id': 'bridge', 'on': '2026-05-07', 'debit': balance}
      ],
      'accounts': [
        {'id': 'cost', 'name': 'Insumos', 'type': 'expense', 'code': '5100'},
      ],
      'payment_methods': [
        {
          'id': 'method',
          'account_id': 'acct',
          'code': 'transfer',
          'name': 'Transferencia'
        },
      ],
    };

final _incoming = {
  ..._transfer,
  'direction': 'credit',
  'description': 'Traspaso De: Cliente Taller Norte',
  'normalized_description': 'traspaso de cliente taller norte',
  'counterparty_observed': null,
};

final _sale = {
  ..._payment,
  'direction': 'credit',
  'target_kind': 'sales_payment',
  'label': 'Venta 41',
  'counterparty': 'Mostrador',
  'payment_method_code': 'transfer',
  'noted_at': '2026-05-08T10:00:00-04:00',
};

final _second = {
  ..._transfer,
  'id': 'another',
  'ordinal': 2,
  'source_row_id': 's',
  'balance': 65000
};

final _scenarios = <String, Json>{
  'paidWithRule': _facts(
    row: _charge,
    candidates: [
      {
        ..._payment,
        'target_kind': 'expense_payment',
        'counterparty': 'Librería Técnica',
        'label': 'Gasto 25'
      },
    ],
    rules: [
      {..._rule, 'action': 'create_expense'}
    ],
  ),
  'olderSalary': _facts(
    row: {
      ..._transfer,
      'description': 'App-traspaso a: Técnico Taller',
      'normalized_description': 'app traspaso a tecnico taller',
      'counterparty_observed': 'Técnico Taller'
    },
    candidates: [
      {
        ..._payment,
        'target_kind': 'expense_payment',
        'counterparty': 'Técnico Taller',
        'counterparty_kind': 'employee',
        'occurred_on': '2026-05-01',
        'label': 'Sueldo semana anterior'
      }
    ],
  ),
  'sixDaysLater': _facts(candidates: [
    {..._payment, 'occurred_on': '2026-05-14'}
  ]),
  'postedDeposit': _facts(row: _card, terminal: _term, candidates: [
    {
      ..._payment,
      'direction': 'credit',
      'target_kind': 'journal_entry',
      'label': 'Asiento 33',
      'counterparty': null
    }
  ]),
  'undone': _facts(
      row: {..._transfer, 'held_by_person': true, 'undone': true},
      candidates: [_payment]),
  'mixed': _facts(
      second: {..._card, 'id': 'card', 'ordinal': 2, 'source_row_id': 'card'},
      terminal: _term,
      candidates: [_payment]),
  'operation': _facts(candidates: [_payment]),
  'cardDeposit': _facts(row: _card, terminal: _term),
  'rule': _facts(row: _charge, rules: [_rule]),
  'expense': _facts(row: _charge, rules: [
    {..._rule, 'action': 'create_expense'}
  ]),
  'ruleOutOfRange': _facts(row: _charge, rules: [_rule], catalog: _history),
  'history': _facts(row: _charge, catalog: _history),
  'heldByPerson': _facts(
      row: {..._transfer, 'held_by_person': true}, candidates: [_payment]),
  'statementGap': {
    ..._facts(candidates: [_payment]),
    'gaps': [
      {
        'after': '2026-05-07',
        'before': '2026-05-09',
        'opening': 3000,
        'closing': 1200
      }
    ]
  },
  'cardNotCovered': _facts(row: _card, terminal: _term, balance: 33999),
  'cardBeforeClearing':
      _facts(row: _card, terminal: {..._term, 'clearing_since': '2026-05-15'}),
  'cardSaleInBank': _facts(row: _card, terminal: _term, candidates: [
    {
      ..._payment,
      'direction': 'credit',
      'target_kind': 'sales_payment',
      'payment_method_code': 'card_credit',
      'provider': 'transbank'
    }
  ]),
  'unreadable': _facts(row: {
    ..._transfer,
    'warning_codes': ['invalid_date']
  }),
  'nothingRegistered': _facts(),
  'amountDiffers': _facts(candidates: [
    {..._payment, 'amount': 33990}
  ]),
  'otherName': _facts(candidates: [
    {..._linked, 'counterparty': 'Mecánica Taller'}
  ]),
  'farWithoutName': _facts(row: {
    ..._transfer,
    'description': 'Abono',
    'counterparty_observed': null
  }, candidates: [
    {..._linked, 'counterparty': null, 'occurred_on': '2026-04-20'}
  ]),
  'twinOperations': _facts(candidates: [
    _payment,
    {..._payment, 'target_id': 'd', 'occurred_on': '2026-05-01'}
  ]),
  'severalPossible': _facts(candidates: [
    _payment,
    {..._payment, 'target_id': 'd'}
  ]),
  'estimate': _facts(candidates: [
    {..._linked, 'amount': 10000},
    {..._linked, 'amount': 24000, 'target_id': 'd'}
  ]),
  'twinMovements': _facts(
      second: {..._second, 'booking_date': '2026-05-15'},
      candidates: [_payment]),
  'sameDay': _facts(second: _second, candidates: [_payment]),
  // The server hands over the open movements older than its window as held.
  'rivalPastTheWindow': _facts(second: {
    ..._second,
    'booking_date': '2026-04-27',
    'held_by_person': true,
  }, candidates: [
    _payment
  ]),
  'supplier': _facts(catalog: {
    'parties': [
      {
        'display_name': 'Proveedor Norte',
        'kind': 'supplier',
        'purchase_count': 2
      }
    ]
  }),
  'payroll': _facts(row: {
    ..._transfer,
    'description': 'App-traspaso a: Técnico Taller',
    'normalized_description': 'app traspaso a tecnico taller',
    'counterparty_observed': 'Técnico Taller'
  }, catalog: {
    'payroll_lines': [
      {
        'amount': 34000,
        'period_end': '2026-05-03',
        'voucher_id': 'v',
        'line_id': 'line',
        'employee_name': 'Técnico Taller',
        'period_label': 'Semana 5',
        'status': 'confirmed'
      }
    ]
  }),
  'overlap': _facts(
      second: {..._transfer, 'id': 'another', 'file_sha256': 'b' * 64},
      candidates: [_payment]),
  // Two sales for the same amount: the notice of one says it is not this one.
  'noticed': {
    ..._facts(row: _incoming, candidates: [
      _sale,
      {..._sale, 'target_id': 'd', 'noted_at': '2026-05-12T16:30:00-04:00'}
    ]),
    'notices': [
      {
        'id': 'notice',
        'amount': 34000,
        'payer': 'Otra Persona',
        'received_at': '2026-05-12T16:10:00-04:00',
        'bank_day': '2026-05-13'
      }
    ]
  },
  'twoCards': _facts(row: {
    ..._card,
    'mailed': true
  }, second: {
    ..._card,
    'id': 'another',
    'file_sha256': 'b' * 64,
    'mailed': true,
    'balance': 136000
  }, terminal: _term),
};

Json _page(
    {bool movement = true,
    String day = '08/05',
    String? finalBalance = '66.000'}) {
  final lines = <Map<int, String>>[
    {0: 'Estado', 20: 'de', 30: 'Cuenta'},
    {218: 'N°   DE     CUENTA', 250: ': XXXXXXXX9021'},
    {
      152: 'DESDE',
      180: ':',
      184: '01/05/2026',
      210: 'HASTA',
      242: ':',
      246: '15/05/2026'
    },
    {
      14: 'FECHA',
      45: 'DETALLE',
      64: 'DE',
      70: 'TRANSACCION',
      119: 'SUCURSAL',
      152: 'N°',
      158: 'DOCTO',
      176: 'MONTO',
      192: 'CARGOS',
      213: 'MONTO',
      228: 'DEPOSITOS',
      265: 'SALDO'
    },
    {13: 'DIA/MES', 222: 'O', 226: 'ABONOS'},
    {
      15: '01/05',
      32: 'SALDO',
      44: 'INICIAL',
      movement ? 281 : 287: movement ? '100.000' : '0'
    },
    if (movement)
      {
        15: day,
        32: 'Cargo',
        52: 'Taller',
        114: 'INTERNET',
        200: '34.000',
        282: '66.000'
      },
    if (finalBalance != null)
      {
        15: '15/05',
        32: 'SALDO',
        44: 'FINAL',
        288 - finalBalance.length: finalBalance
      },
  ];
  return {
    'file_sha256': 'b' * 64,
    'pages': [
      [
        for (final (i, line) in lines.indexed)
          for (final token in line.entries)
            {
              'text': token.value,
              'left': token.key * 2,
              'top': i * 15,
              'bottom': i * 15 + 9
            }
      ],
    ],
  };
}

final _reading = {
  'ok': _page(),
  'balance_mismatch': _page(finalBalance: '66.001'),
  'missing_balance': _page(finalBalance: null),
  'outside_period': _page(day: '20/05'),
  'still': _page(movement: false, finalBalance: '0'),
  'unreadable_page': {
    'pages': [[]]
  },
};

Json _result(String name) =>
    jsonDecode(wire.decide(jsonEncode(_scenarios[name]))) as Json;
BankReview _review(String name) {
  final facts = BankReviewFacts.fromJson(_scenarios[name]!);
  return const BankReconciliationEngine()
      .review(statements: facts.statements, facts: facts);
}

class _CountRanking extends BankReconciliationMatcher {
  final calls = <List<BankMovementDirection>>[];

  @override
  BankReconciliationMatchResult analyze({
    required List<BankStatementMovement> movements,
    required List<BankReconciliationCandidate> candidates,
    List<BankTerminalMatchPolicy> terminalPolicies = const [],
  }) {
    calls.add(movements.map((m) => m.direction).toList());
    return super.analyze(
        movements: movements,
        candidates: candidates,
        terminalPolicies: terminalPolicies);
  }
}

const _integer = r'(?:0[xX][0-9a-fA-F_]+|[0-9][0-9_]*)';

/// Scan the compiler's actual inputs. BigInt keeps the check independent of
/// the platform running the test. The SDK and package implementations of
/// word rotation can use variable shifts; the engine must use small literals.
Iterable<String> _unsafeNumbers(String dart,
    {bool projectSource = true}) sync* {
  final source = dart.replaceAll(RegExp(r'/\*[\s\S]*?\*/|//[^\n]*'), ' ');
  final max = BigInt.parse('9007199254740991');
  BigInt number(String value) => BigInt.parse(value.replaceAll('_', ''));
  for (final n
      in RegExp(r'(?<![\w$])' + _integer + r'(?![\w$])').allMatches(source)) {
    if (number(n[0]!) > max) yield n[0]!;
  }
  final literalWidth = RegExp(
      r'(?:<<|>>>?)=?\s*(?:\(\s*(' + _integer + r')\s*\)|(' + _integer + r'))');
  for (final shift in literalWidth.allMatches(source)) {
    if (number(shift[1] ?? shift[2]!) >= BigInt.from(31)) yield shift[0]!;
  }
  if (projectSource) {
    for (final shift in RegExp('<<').allMatches(source)) {
      final operand = source.substring(shift.end);
      // A computed width cannot be proven safe from its first digit.
      if (!RegExp(r'^=?\s*(?:\(\s*)*' + _integer + r'\s*(?:[,;)\]}]|$)')
          .hasMatch(operand)) {
        yield 'nonliteral shift';
      }
    }
  }
}

Map<String, File> _sources(Json sources) {
  final roots = build.packageRoots();
  File resolve(String name) {
    final uri = Uri.parse(name);
    return uri.scheme == 'package'
        ? File.fromUri(roots[uri.pathSegments.first]!
            .resolve(uri.pathSegments.skip(1).join('/')))
        : File(name);
  }

  return {for (final name in sources.keys) name: resolve(name)};
}

void main() {
  const path = build.engineDir;
  final manifest =
      jsonDecode(File('$path/bank_engine.manifest.json').readAsStringSync())
          as Json;
  final Json sources = {
    for (final source in manifest['sources'] as List)
      source['path'] as String: source['sha256'],
  };
  final files = _sources(sources);
  test('No unsafe integer or 31-bit shift in the engine sources', () {
    for (final source in [
      '1 << 31;',
      '1 << 62;',
      '1 << (15 + 16);',
      'n >>>= (0x20);',
      '0x20_0000_0000_0000',
      '9_007_199_254_740_993',
    ]) {
      expect(_unsafeNumbers(source), isNotEmpty, reason: source);
    }
    expect(_unsafeNumbers('1 << 30; 9007199254740991; 0x1fffffffffffff;'),
        isEmpty);
    for (final file in files.entries) {
      expect(
          _unsafeNumbers(file.value.readAsStringSync(),
              projectSource: !file.key.startsWith('package:')),
          isEmpty,
          reason: file.key);
    }
  });
  test('Every transitive input and the executable match the manifest', () {
    expect(sources, contains('tool/bank_engine/main.dart'));
    expect(sources.keys, contains(endsWith('/bank_autopilot.dart')));
    for (final entry in sources.entries) {
      expect(build.hashFile(files[entry.key]!), entry.value,
          reason: '${entry.key} changed. Run scripts/dev/build_bank_engine.sh');
    }
    expect(manifest['engine_version'], build.engineHash(sources));
    expect(manifest['js_sha256'], build.hashFile(File('$path/bank_engine.js')));
  });
  test('Dart VM and the compiled JS return byte-identical JSON', () async {
    final inputs = [
      for (final facts in _scenarios.values) ['decide', jsonEncode(facts)],
      for (final page in _reading.values) ['read', jsonEncode(page)],
      ['decide', '{}'],
      ['read', '{'],
    ];
    // Node, because GitHub's runners have no Deno. It is the same V8.
    final p = await Process.start('node', [
      '--input-type=module',
      '-e',
      r'''
      import {readFileSync} from "node:fs";
      const source=readFileSync("./supabase/functions/bank-autopilot/bank_engine.js");
      const {decide,readStatement}=await import("data:text/javascript;base64,"+source.toString("base64"));
      const inputs=JSON.parse(readFileSync(0,"utf8"));
      console.log(JSON.stringify(inputs.map(([fn,s])=>(fn==="read"?readStatement:decide)(s))));
    '''
    ]);
    final output = p.stdout.transform(utf8.decoder).join();
    final stderr = p.stderr.transform(utf8.decoder).join();
    p.stdin.write(jsonEncode(inputs));
    await p.stdin.close();
    // A 32-bit sentinel overflow in JS used to stall the assignment loop.
    final status =
        await p.exitCode.timeout(const Duration(seconds: 12), onTimeout: () {
      p.kill();
      throw TimeoutException('The bank engine did not finish');
    });
    expect(status, 0, reason: await stderr);
    final actual = jsonDecode(await output) as List;
    expect(actual.length, inputs.length);
    for (final (index, input) in inputs.indexed) {
      final expected = (input.first == 'read'
          ? wire.readStatement
          : wire.decide)(input.last);
      expect(utf8.encode(actual[index]), utf8.encode(expected),
          reason: 'Scenario #$index');
    }
  });
  for (final close in BankAutopilotClose.values) {
    test('Shared selection and evidence for ${close.name}', () {
      final out = _result(close.name);
      final review = _review(close.name);
      final row = review.draft.rows.single;
      final decision = review.decisions.values.single;
      expect(decision.close, close);
      expect(row.isResolved, isTrue);
      final action = out['decisions'].single;
      expect(action['kind'], close.name);
      expect(action['evidence'], isNotEmpty);
      expect(action['evidence'], decision.evidence);
      expect(action['action'], BankStatementCodec.action(row, 'row'));
      expect(out['questions'], isEmpty);
    });
  }
  for (final doubt in BankAutopilotDoubt.values) {
    test('No preselection for ${doubt.name}', () {
      final out = _result(doubt.name);
      final review = _review(doubt.name);
      expect(review.decisions.values.first.doubt, doubt);
      expect(review.draft.rows.every((r) => !r.isResolved), isTrue);
      expect(out['decisions'], isEmpty);
      if (doubt == BankAutopilotDoubt.heldByPerson) {
        expect(out['questions'], isEmpty);
      } else {
        expect(out['questions'].first['reason'], doubt.name);
      }
    });
  }
  test('The registered expense of 34000 wins over the matching expense rule',
      () {
    final result = _result('paidWithRule');
    final d = result['decisions'].single;
    expect(d['kind'], 'operation');
    expect(d['action']['action'], 'associate_existing');
    expect(d['action']['allocations'].single['target_kind'], 'expense_payment');
    expect(result['questions'], isEmpty);
  });
  test('A missing salary cannot settle against the previous week', () {
    final result = _result('olderSalary');
    expect(result['decisions'], isEmpty);
    expect(result['questions'].single['reason'], 'farWithoutName');
  });
  test('A matching name and amount six days later need confirmation', () {
    final result = _result('sixDaysLater');
    expect(result['decisions'], isEmpty);
    expect(result['questions'].single['reason'], 'farWithoutName');
  });
  test('An existing journal for the deposit prevents a second posting', () {
    final result = _result('postedDeposit');
    expect(result['decisions'], isEmpty);
    expect(result['questions'].single['reason'], 'severalPossible');
    expect(
        _review('postedDeposit')
            .decisions
            .values
            .single
            .rivals
            .single
            .targetKind,
        BankReconciliationTargetKind.journalEntry);
  });
  test('A deposit without enough registered sales can wait for them', () {
    final question = _result('cardNotCovered')['questions'].single;
    expect(question['detail'], 'Faltan ventas con tarjeta por registrar');
    expect(question['options'], [
      {'label': 'Esperar (7 días)', 'wait_days': 7}
    ]);
    for (final card in ['cardBeforeClearing', 'cardSaleInBank']) {
      expect(_result(card)['questions'].single['options'], isEmpty);
    }
  });
  test('Nobody reads an internal account name in a question', () {
    for (final name in _scenarios.keys) {
      for (final question in _result(name)['questions']) {
        expect('${question['title']} ${question['detail']}'.toLowerCase(),
            isNot(contains('puente')),
            reason: name);
      }
    }
  });
  test('An undone row stays held but comes back as a question with its option',
      () {
    final result = _result('undone');
    expect(result['decisions'], isEmpty);
    expect(result['questions'].single['options'].single['action']['action'],
        'associate_existing');
    expect(_review('undone').draft.rows.single.isResolved, isFalse);
    expect(_result('heldByPerson')['questions'], isEmpty);
  });
  test('Questions reuse the decision ranking and skip the card combinations',
      () {
    final facts = BankReviewFacts.fromJson(_scenarios['mixed']!);
    final matcher = _CountRanking();
    final engine = BankReconciliationEngine(matcher: matcher);
    final worker = engine.review(
        statements: facts.statements, facts: facts, forQuestions: true);
    expect(matcher.calls, [
      [BankMovementDirection.debit]
    ]);
    matcher.calls.clear();
    final app = engine.review(statements: facts.statements, facts: facts);
    expect(matcher.calls.last, contains(BankMovementDirection.credit));
    expect(worker.decisions.values.map((d) => d.close),
        app.decisions.values.map((d) => d.close));
    final cards = BankReviewFacts.fromJson(_scenarios['twoCards']!);
    matcher.calls.clear();
    engine.review(
        statements: cards.statements, facts: cards, forQuestions: true);
    expect(matcher.calls, isEmpty);
  });
  test('A proposal ranked first cannot select an isolated row', () {
    final facts = BankReviewFacts.fromJson(_scenarios['amountDiffers']!);
    final m = facts.statements.single.movements.single;
    final ranked = const BankReconciliationMatcher()
        .analyze(movements: [m], candidates: facts.context.candidates)
        .proposals[m.sourceRowId]!
        .first;
    expect(ranked.isSelectedByDefault, isTrue);
    for (final p in [
      ranked,
      BankReconciliationProposal(
        sourceRowId: m.sourceRowId,
        matchKind: ranked.matchKind,
        confidence: ranked.confidence,
        allocations: ranked.allocations,
        reasons: ranked.reasons,
        isSelectedByDefault: true,
      )
    ]) {
      final row = BankReconciliationRowDraft(movement: m, proposals: [p]);
      expect(row.isResolved, isFalse);
      expect(row.selectedProposal, isNull);
    }
  });
  test('Opening one file cannot change a deposit or create a second claim', () {
    for (final name in ['twoCards', 'overlap']) {
      final facts = BankReviewFacts.fromJson(_scenarios[name]!);
      final server = _result(name);
      expect(server['decisions'], hasLength(1));
      for (final (index, s) in facts.statements.indexed) {
        final one = const BankReconciliationEngine()
            .review(statements: [s], facts: facts);
        expect(
            one.draft.rows.single.isResolved, name == 'overlap' || index == 0);
      }
    }
  });
  test('Two rows compete globally, as do two operations', () {
    final out = _result('sameDay');
    expect(out['decisions'], isEmpty);
    expect(out['questions'], hasLength(2));
    expect(_result('severalPossible')['questions'].single['options'],
        hasLength(2));
  });
  test('A rival older than the window is never closed, asked or forgotten', () {
    final out = _result('rivalPastTheWindow');
    expect(out['decisions'], isEmpty);
    expect(out['questions'].single['row_id'], 'row');
    expect(out['questions'].single['reason'], 'twinMovements');
    final sql = File('supabase/migrations/'
            '20261220163000_a_rival_past_the_window_still_counts.sql')
        .readAsStringSync();
    // 45: the catalog's first day before the window.
    expect(sql, contains('v_start-45-${BankAutopilot.twinDays} and today'));
  });
  test('Questions carry complete actions and only Siempre teaches', () {
    Json question(String name) => _result(name)['questions'].single as Json;
    expect(question('history')['title'], 'Librería Técnica');
    final history = question('history')['options'] as List;
    expect(history.map((o) => o['label']), ['Siempre', 'Sólo esta vez']);
    expect(history.first['action'], history.last['action']);
    expect(history.first['rule']['account_id'], 'cost');
    expect(history.last, isNot(contains('rule')));
    expect(question('supplier')['options'].single['wait_days'], 7);
    expect(question('payroll')['title'], 'Sueldo de Técnico Taller');
    expect(question('payroll')['options'].single['action']['action'],
        'pay_payroll');
    expect(question('ruleOutOfRange')['options'].single['action']['action'],
        'post_journal');
    expect(_result('expense')['decisions'].single['action']['action'],
        'create_expense');
  });
  test(
      'Overlapping statements preserve both physical rows and a single decision',
      () {
    final draft = _review('overlap').draft;
    expect(draft.rows, hasLength(1));
    for (final source in draft.sources) {
      final one = draft.forSource(source);
      expect(BankStatementCodec.importPayload(one)['rows'], hasLength(1));
      final row = one.rows.single;
      final action =
          BankStatementCodec.actions([row], {row.movement.sourceRowId: 'db'})
              .single;
      if (source == draft.sources.first) {
        expect(action['allocations'], hasLength(1));
      } else {
        expect(action['settled_elsewhere'], true);
      }
    }
  });
  for (final entry in _reading.entries) {
    test('Positioned words · ${entry.key}', () {
      final out = jsonDecode(wire.readStatement(jsonEncode(entry.value)));
      if (entry.key == 'ok' || entry.key == 'still') {
        expect(out['ok'], isTrue, reason: out.toString());
        expect(
            out['statement']['rows'], hasLength(entry.key == 'still' ? 0 : 1));
      } else {
        expect(out['reason'], entry.key);
      }
    });
  }
}
