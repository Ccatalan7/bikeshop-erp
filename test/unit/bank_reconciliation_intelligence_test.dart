import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_counterparty_identity.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_advisor.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_catalog_codec.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_matcher.dart';

// Cases follow the shapes of the June–September 2026 Banco de Chile
// statements and the ERP records they reconcile against. Every name is
// invented.
void main() {
  const matcher = BankReconciliationMatcher();
  const advisor = BankReconciliationAdvisor();

  group('names printed by the bank', () {
    BankIdentityStrength strength(String bank, List<String> names) =>
        BankCounterpartyIdentity.compare(bank, names).strength;

    test('legal name reordered, channel word inserted, accents dropped', () {
      expect(
        strength(
            'Reyes Fuentealba Internet Daniela Ignacia', ['Daniela Reyes']),
        BankIdentityStrength.strong,
      );
      expect(
        strength('Tomas Nunez Internet', ['Tomás Núñez']),
        BankIdentityStrength.strong,
      );
    });

    test('a misspelled ERP name and a nickname still identify the person', () {
      expect(
        strength('Renzo Paolo Fabbrizi Internet Carcamo', ['Renzo Fabrizi']),
        BankIdentityStrength.strong,
      );
      expect(
        strength('Valdebenito Soto Internet Francisca Javiera',
            ['Fran Valdebenitto']),
        BankIdentityStrength.strong,
      );
    });

    test('only the last bank word can be cut, and legal names count', () {
      expect(
        strength('Comercializadora Internet Bicicletas Univer', [
          'Derman',
          'Comercializadora Bicicletas Universal Dos Limitada',
        ]),
        BankIdentityStrength.strong,
      );
      expect(
        strength('Mauricio Kishinevsky Internet R. S.a.',
            ['MKR Imports', 'Mauricio Kishinevsky Rosental S.A.']),
        BankIdentityStrength.strong,
      );
      // "Ciclo" in the middle of the line is a whole word, not "CicloBar".
      expect(
        strength('Comercial Ciclo Spa Internet', ['CicloBar']),
        isNot(BankIdentityStrength.strong),
      );
    });

    test('placeholders identify nobody; two different people conflict', () {
      expect(
        strength('Josefa Andrea Lillo Paredes', ['Cliente Mostrador']),
        BankIdentityStrength.unknown,
      );
      expect(
        strength('Esteban Ignacio Urrutia Internet', ['Simón Lagos']),
        BankIdentityStrength.conflict,
      );
    });

    test('where a shop is says nothing about who it is', () {
      // A card charge prints the branch; the city hall is not behind it.
      expect(
        strength('Vina Del Mar Plaz', ['Municipalidad de Viña del Mar']),
        isNot(BankIdentityStrength.strong),
      );
      expect(
        strength('Ferreteria Concon', ['Panadería Concón']),
        isNot(BankIdentityStrength.strong),
      );
      expect(
        strength(
            'Municipalidad De Vina Del Mar', ['Municipalidad de Viña del Mar']),
        isNot(BankIdentityStrength.conflict),
      );
    });
  });

  group('direct movements', () {
    test('the bank name picks the right sale among equal amounts', () {
      final movements = [
        _movement('gonzalo', _d(6, 24), BankMovementDirection.credit, 20000,
            counterparty: 'Gonzalo Ignacio Pino Internet Saavedra'),
      ];
      final candidates = [
        _sale('rodrigo', _d(6, 19), 20000, 'Rodrigo Espinosa'),
        _sale('mostrador', _d(6, 17), 20000, 'Cliente Mostrador'),
        _sale('pino', _d(6, 24), 20000, 'Gonzalo Pino'),
      ];

      final proposal = matcher
          .match(movements: movements, candidates: candidates)['gonzalo']!
          .first;

      expect(proposal.allocations.single.candidate.targetId, 'pino');
      expect(proposal.isSelectedByDefault, isTrue);
      expect(proposal.reasons.join(' '), contains('Mismo titular'));
    });

    test('a salary rounded up by the transfer is still decisive', () {
      final proposal = matcher.match(
        movements: [
          _movement('tomas', _d(7, 23), BankMovementDirection.debit, 72000,
              counterparty: 'Tomas Nunez Internet'),
        ],
        candidates: [_salary('gto-169', _d(7, 23), 71750, 'Tomás Núñez')],
      )['tomas']!.single;

      expect(proposal.isSelectedByDefault, isTrue);
      expect(proposal.allocatedBankAmountClp, 72000);
    });

    test('someone else paying is proposed, never preselected', () {
      final proposal = matcher.match(
        movements: [
          _movement('urrutia', _d(6, 30), BankMovementDirection.credit, 76000,
              counterparty: 'Esteban Ignacio Urrutia Internet'),
        ],
        candidates: [_sale('fv-789', _d(6, 27), 76000, 'Simón Lagos')],
      )['urrutia']!.single;

      expect(proposal.isSelectedByDefault, isFalse);
      expect(proposal.reasons, contains('El banco muestra otro titular'));
    });

    test('a salary and its bonus are not lost to a look-alike card charge', () {
      // Nómina paid Tomás's week and an assumed bonus from one transfer.
      // The bonus is close in amount to a Google charge; a party the bank
      // contradicts must not take it from the transfer that paid it.
      final proposals = matcher.match(
        movements: [
          _movement('tomas', _d(9, 11), BankMovementDirection.debit, 122500,
              counterparty: 'Tomas Nunez Internet'),
          _movement('google', _d(9, 15), BankMovementDirection.debit, 2740,
              description: 'Pago: Google *google On Renca'),
        ],
        candidates: [
          _salary('salary', _d(9, 11), 120050, 'Tomás Núñez'),
          _salary('bonus', _d(9, 11), 2450, 'Tomás Núñez'),
        ],
      );

      final tomas = proposals['tomas']!.first;
      expect(tomas.isSelectedByDefault, isTrue);
      expect(
        tomas.allocations.map((item) => item.candidate.targetId).toSet(),
        {'salary', 'bonus'},
      );
      expect(
        proposals['google']!.where((proposal) => proposal.isSelectedByDefault),
        isEmpty,
      );
    });

    test('Nómina evidence ties one transfer to a salary and a reimbursement',
        () {
      final evidence = [
        BankObservedRowEvidence(date: _d(7, 10), amountClp: 22000),
      ];
      final proposal = matcher.match(
        movements: [
          _movement('rafael', _d(7, 10), BankMovementDirection.debit, 22000,
              counterparty: 'Rafael Mena Internet'),
        ],
        candidates: [
          _salary('gto-171', _d(7, 10), 10000, 'Rafael José Mena Carrasco',
              evidence: evidence),
          _salary('gto-150', _d(7, 10), 12000, 'Rafael José Mena Carrasco',
              evidence: evidence),
        ],
      )['rafael']!.single;

      expect(proposal.isSelectedByDefault, isTrue);
      expect(
        proposal.allocations.map((item) => item.bankAmountClp),
        containsAll(<int>[10000, 12000]),
      );
    });

    test('the best arrangement over all rows wins over the first certain row',
        () {
      // 14 Jul: Nómina tied 5.500 to the 135.000 transfer; the other 129.500
      // must come from a salary that no nearer transfer explains better.
      final movements = [
        _movement('jun-30', _d(6, 30), BankMovementDirection.debit, 129500,
            counterparty: 'Tomas Nunez Internet'),
        _movement('jul-14', _d(7, 14), BankMovementDirection.debit, 135000,
            counterparty: 'Tomas Nunez Internet'),
      ];
      final candidates = [
        _salary('gto-170', _d(7, 14), 5500, 'Tomás Núñez', evidence: [
          BankObservedRowEvidence(date: _d(7, 14), amountClp: 135000),
        ]),
        _salary('gto-127', _d(6, 29), 129500, 'Tomás Núñez'),
        _salary('gto-157', _d(8, 12), 129500, 'Tomás Núñez'),
        _salary('gto-100', _d(5, 27), 130200, 'Tomás Núñez'),
      ];

      final result =
          matcher.match(movements: movements, candidates: candidates);

      final june = result['jun-30']!.first;
      expect(june.allocations.single.candidate.targetId, 'gto-127');
      expect(june.isSelectedByDefault, isTrue);
      final july = result['jul-14']!.first;
      expect(
        july.allocations.map((item) => item.candidate.targetId),
        unorderedEquals(<String>['gto-170', 'gto-157']),
      );
    });
  });

  group('card deposits', () {
    test('the statement proves the real rate and a single-sale deposit fits',
        () {
      // Debit really costs 1,21% + VAT at 2 banking days; the configured
      // 1,75% at 1 day never fits.
      final sales = [
        _debitSale('a', _d(8, 19), 120000),
        _debitSale('b', _d(8, 20), 37000),
        _debitSale('c', _d(9, 2), 16000),
        _debitSale('d', _d(9, 4), 24000),
      ];
      final deposits = [
        _deposit('dep-a', _d(8, 21), 118272),
        _deposit('dep-b', _d(8, 24), 36467),
        _deposit('dep-c', _d(9, 4), 15769),
        _deposit('dep-d', _d(9, 8), 23655),
      ];

      final result = matcher.analyze(
        movements: deposits,
        candidates: sales,
        terminalPolicies: _policies(),
      );

      for (final deposit in deposits) {
        final proposal = result.proposals[deposit.sourceRowId]!.first;
        expect(proposal.isSelectedByDefault, isTrue,
            reason: deposit.sourceRowId);
        expect(proposal.reasons, contains('Cuadra al peso'));
      }
      expect(
        result.insights.map((item) => item.title).join(' '),
        contains('no cobra lo configurado en débito'),
      );
    });

    test('correcting the configuration keeps the next-day deposits', () {
      // Once Terminales POS says 1,21% at 2 days, a deposit that also carries
      // a sale from the previous banking day (Friday night, paid Monday) must
      // still fit to the peso, as it did while the configuration was wrong.
      final sales = [
        _debitSale('a', _d(8, 19), 120000),
        _debitSale('b', _d(8, 20), 37000),
        _debitSale('c', _d(9, 2), 16000),
        _debitSale('thursday', _d(9, 3), 5000),
        _debitSale('friday', _d(9, 4), 42000),
      ];
      final deposits = [
        _deposit('dep-a', _d(8, 21), 118272),
        _deposit('dep-b', _d(8, 24), 36467),
        _deposit('dep-c', _d(9, 4), 15769),
        _deposit('monday', _d(9, 7), 46322),
      ];

      final result = matcher.analyze(
        movements: deposits,
        candidates: sales,
        terminalPolicies: _policies(rateBps: 121, settlementDays: 2),
      );

      final monday = result.proposals['monday']!.first;
      expect(monday.isSelectedByDefault, isTrue);
      expect(monday.reasons, contains('Cuadra al peso'));
      expect(
        monday.allocations.map((item) => item.candidate.targetId).toSet(),
        {'thursday', 'friday'},
      );
      expect(
        result.insights.map((item) => item.title).join(' '),
        isNot(contains('no cobra lo configurado')),
      );
    });
  });

  test('a near deposit never credits a sale more than its gross', () {
    // 60.000 + 2.000 net 60.708 under the configured debit terms; the bank
    // paid 200 more. Putting the residue on the small sale would credit it
    // 2.158 for a 2.000 sale, which the database rejects for the whole review.
    final proposal = matcher
        .analyze(
          movements: [_deposit('near', _d(8, 11), 60908)],
          candidates: [
            _debitSale('big', _d(8, 10), 60000),
            _debitSale('small', _d(8, 10), 2000),
          ],
          terminalPolicies: _policies(),
        )
        .proposals['near']!
        .first;

    expect(proposal.isSelectedByDefault, isFalse);
    expect(proposal.allocatedBankAmountClp, 60908);
    for (final allocation in proposal.allocations) {
      expect(
        allocation.bankAmountClp,
        lessThanOrEqualTo(allocation.candidate.amountClp),
      );
    }
    expect(proposal.reasons.join(' '), contains('Diferencia de \$200'));
  });

  group('suggestions for unregistered movements', () {
    final options = BankReconciliationWorkspaceOptions(
      accounts: const [
        BankReconciliationLedgerAccountOption(
          accountId: 'rent',
          code: '6201',
          name: 'Arriendo de Locales',
          type: 'expense',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'digital',
          code: '6207',
          name: 'Servicios Digitales',
          type: 'expense',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'finance',
          code: '6601',
          name: 'Gastos Financieros',
          type: 'expense',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'misc',
          code: '6801',
          name: 'Gastos Varios',
          type: 'expense',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'fees',
          code: '6103',
          name: 'Honorarios Profesionales',
          type: 'expense',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'vat',
          code: '2150',
          name: 'IVA Débito Fiscal',
          type: 'liability',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'withdrawals',
          code: '3103',
          name: 'Retiros de socio · Sergio Valdés',
          type: 'equity',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'other-income',
          code: '4201',
          name: 'Otros Ingresos',
          type: 'income',
          category: 'nonOperatingIncome',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'sales',
          code: '4100',
          name: 'Ingresos Operacionales',
          type: 'income',
          category: 'operatingIncome',
        ),
        BankReconciliationLedgerAccountOption(
          accountId: 'clearing',
          code: '1140-POS',
          name: 'Fondos por recibir · Máquina',
          type: 'asset',
        ),
      ],
      paymentMethods: const [
        BankReconciliationPaymentMethodOption(
          paymentMethodId: 'transfer-id',
          code: 'transfer',
          name: 'Transferencia',
          accountId: 'bank',
        ),
        BankReconciliationPaymentMethodOption(
          paymentMethodId: 'card-id',
          code: 'card',
          name: 'Tarjeta',
          accountId: 'bank',
        ),
      ],
    );

    Map<String, BankReconciliationSuggestion> suggest(
      List<BankStatementMovement> movements,
      BankReconciliationContext context, {
      List<BankTerminalMatchPolicy> terminals = const [],
    }) =>
        advisor.suggest(
          movements: movements,
          proposals: const {},
          context: context,
          options: options,
          terminals: terminals,
        );

    test('a transfer returned the same day cancels its pair', () {
      final suggestions = suggest([
        _movement('out', _d(6, 5), BankMovementDirection.debit, 28000,
            counterparty: 'Tomas Nunez Internet'),
        _movement('back', _d(6, 5), BankMovementDirection.credit, 28000,
            counterparty: 'Tomas Nunez Lagos Internet'),
      ], BankReconciliationContext());

      expect(suggestions['out']!.kind, BankSuggestionKind.dismiss);
      expect(suggestions['back']!.relatedSourceRowId, 'out');
      expect(suggestions['back']!.resolution!.reason, contains('devuelta'));
    });

    BankPayrollExpectation owedSalary({
      String lineId = 'line',
      String status = 'draft',
      BankCivilDate? payableFrom,
    }) =>
        BankPayrollExpectation(
          voucherId: 'v37',
          voucherNumber: 'NOM-00037',
          periodLabel: 'Semana 35',
          periodEnd: _d(8, 30),
          lineId: lineId,
          employeeName: 'Hernán Ibáñez',
          names: const ['Hernán Ibáñez'],
          amountClp: 71400,
          paymentMethod: 'transfer',
          status: status,
          reconciliationVersion: 7,
          payableFrom: payableFrom,
          employeeId: 'hernan-id',
        );

    test('what a worker was paid before never hides the salary he is owed', () {
      // Tomás was once reimbursed for a part he bought; his salary still
      // arrives by transfer and must stay a salary, never a safe expense.
      const reimbursed = BankPriorDecision(
        action: BankReconciliationActionKind.createExpense,
        direction: BankMovementDirection.debit,
        description: 'App-traspaso A: Hernan Ibanez Internet',
        counterparty: 'Hernan Ibanez Internet',
        accountId: 'misc',
        paymentMethodId: 'transfer-id',
        text: 'Reembolso repuesto comprado en taller local',
      );
      final worker = BankCounterpartyProfile(
        kind: BankCounterpartyKind.employee,
        displayName: 'Hernán Ibáñez',
        names: const ['Hernán Ibáñez'],
      );
      final salary = suggest(
          [
            _movement('salary', _d(8, 31), BankMovementDirection.debit, 71400,
                counterparty: 'Hernan Ibanez Internet'),
          ],
          BankReconciliationContext(
            payrollLines: [owedSalary()],
            parties: [worker],
            decisions: [reimbursed],
          ))['salary']!;
      expect(salary.kind, BankSuggestionKind.payroll);
      expect(
          salary.resolution!.action, BankReconciliationActionKind.payPayroll);

      final other = suggest(
          [
            _movement('other', _d(8, 14), BankMovementDirection.debit, 5000,
                counterparty: 'Hernan Ibanez Internet'),
          ],
          BankReconciliationContext(
            parties: [worker],
            decisions: [reimbursed],
          ))['other']!;
      expect(other.kind, BankSuggestionKind.createExpense);
      expect(other.confidence, BankReconciliationConfidence.medium);
      expect(other.followUp, contains('Revisa si esta vez fue lo mismo'));
    });

    test('a salary Nómina still owes is paid here, through Nómina', () {
      final suggestion = suggest([
        _movement('hernan', _d(8, 31), BankMovementDirection.debit, 71400,
            counterparty: 'Hernan Ibanez Internet'),
      ], BankReconciliationContext(payrollLines: [owedSalary()]))['hernan']!;

      expect(suggestion.kind, BankSuggestionKind.payroll);
      expect(suggestion.confidence, BankReconciliationConfidence.high);
      expect(suggestion.followUp, isNull);
      final resolution = suggestion.resolution!;
      expect(resolution.action, BankReconciliationActionKind.payPayroll);
      final payroll = resolution.payroll!;
      expect(payroll.lineId, 'line');
      expect(payroll.voucherId, 'v37');
      expect(payroll.amountClp, 71400);
      expect(payroll.expectedAmountClp, 71400);
      expect(payroll.paymentMethodId, 'transfer-id');
      expect(payroll.confirmDraft, isTrue);
      expect(suggestion.reasons.join(' '), contains('se confirma'));
    });

    test('without a transfer method the salary is only pointed to Nómina', () {
      final suggestion = advisor.suggest(
        movements: [
          _movement('hernan', _d(8, 31), BankMovementDirection.debit, 71400,
              counterparty: 'Hernan Ibanez Internet'),
        ],
        proposals: const {},
        context: BankReconciliationContext(payrollLines: [owedSalary()]),
      )['hernan']!;

      expect(suggestion.kind, BankSuggestionKind.payroll);
      expect(suggestion.resolution, isNull);
      expect(suggestion.followUp, contains('NOM-00037'));
    });

    test('one owed salary is paid by one transfer only', () {
      final suggestions = suggest([
        _movement('first', _d(8, 31), BankMovementDirection.debit, 71400,
            counterparty: 'Hernan Ibanez Internet'),
        _movement('second', _d(9, 1), BankMovementDirection.debit, 71400,
            counterparty: 'Hernan Ibanez Internet'),
      ], BankReconciliationContext(payrollLines: [owedSalary()]));

      expect(
        suggestions['first']!.resolution?.action,
        BankReconciliationActionKind.payPayroll,
      );
      expect(
        suggestions['second']?.resolution?.action,
        isNot(BankReconciliationActionKind.payPayroll),
      );
    });

    test('a salary is paid from the week close, earlier money is an advance',
        () {
      // Nómina closes the Sunday week on Saturday: a Saturday or a later
      // Monday/Tuesday transfer pays it; a Friday one is an advance.
      BankReconciliationSuggestion on(BankCivilDate date) => suggest(
              [
                _movement('hernan', date, BankMovementDirection.debit, 71400,
                    counterparty: 'Hernan Ibanez Internet'),
              ],
              BankReconciliationContext(payrollLines: [
                owedSalary(payableFrom: _d(8, 29)),
              ]))['hernan']!;

      for (final date in [_d(8, 29), _d(8, 31), _d(9, 1), _d(9, 29)]) {
        expect(
          on(date).resolution?.action,
          BankReconciliationActionKind.payPayroll,
          reason: '$date',
        );
      }
      final friday = on(_d(8, 28));
      expect(friday.kind, BankSuggestionKind.payroll);
      expect(friday.resolution, isNull);
      expect(friday.followUp, contains('anticipo'));
    });

    group('advances', () {
      // Hernán, week 34: $40.600 owed, $30.000 in cash during the week,
      // $10.600 by transfer on the next Thursday.
      BankPayrollExpectation week34() => BankPayrollExpectation(
            voucherId: 'v36',
            voucherNumber: 'NOM-00036',
            periodLabel: 'Semana 34',
            periodEnd: _d(8, 23),
            payableFrom: _d(8, 22),
            lineId: 'line-34',
            employeeId: 'hernan-id',
            employeeName: 'Hernán Ibáñez',
            names: const ['Hernán Ibáñez'],
            amountClp: 40600,
            paymentMethod: 'transfer',
          );
      BankOpenAdvance cash(BankCivilDate paidOn) => BankOpenAdvance(
            advanceId: 'advance-1',
            employeeId: 'hernan-id',
            availableClp: 30000,
            paidOn: paidOn,
            paymentMethodCode: 'cash',
          );
      BankReconciliationSuggestion transfer(
        List<BankOpenAdvance> advances,
      ) =>
          suggest(
              [
                _movement(
                    'hernan', _d(8, 27), BankMovementDirection.debit, 10600,
                    counterparty: 'Hernan Ibanez Internet'),
              ],
              BankReconciliationContext(
                payrollLines: [week34()],
                openAdvances: advances,
              ))['hernan']!;

      test('a registered advance is discounted and the transfer pays the rest',
          () {
        final suggestion = transfer([cash(_d(8, 20))]);

        expect(suggestion.confidence, BankReconciliationConfidence.high);
        final payroll = suggestion.resolution!.payroll!;
        expect(payroll.amountClp, 10600);
        expect(payroll.advances.single.advance.advanceId, 'advance-1');
        expect(payroll.advances.single.amountClp, 30000);
        expect(payroll.owedAfterClp, 0);
        expect(suggestion.reasons.join(' '), contains('anticipo en efectivo'));
      });

      test('a forgotten advance is asked about, never assumed', () {
        final suggestion = transfer(const []);

        expect(suggestion.confidence, BankReconciliationConfidence.medium);
        expect(suggestion.title, startsWith('Parte del sueldo'));
        final payroll = suggestion.resolution!.payroll!;
        expect(payroll.amountClp, 10600);
        expect(payroll.advances, isEmpty);
        expect(payroll.owedAfterClp, 30000);
        expect(suggestion.followUp, contains('anticipo que no registraste'));
      });

      test('an advance paid after the week ends belongs to a later week', () {
        final suggestion = transfer([cash(_d(8, 24))]);

        expect(suggestion.resolution!.payroll!.advances, isEmpty);
        expect(suggestion.confidence, BankReconciliationConfidence.medium);
      });
    });

    test('a confirmed week is paid without confirming it again', () {
      final payroll = suggest(
              [
            _movement('hernan', _d(8, 31), BankMovementDirection.debit, 71400,
                counterparty: 'Hernan Ibanez Internet'),
          ],
              BankReconciliationContext(payrollLines: [
                owedSalary(status: 'confirmed'),
              ]))['hernan']!
          .resolution!
          .payroll!;

      expect(payroll.confirmDraft, isFalse);
    });

    test('the monthly rent is booked like the previous months', () {
      final suggestion = suggest(
          [
            _movement('rent', _d(9, 16), BankMovementDirection.debit, 499467,
                counterparty: 'Javiera Montecinos Internet'),
          ],
          BankReconciliationContext(parties: [
            BankCounterpartyProfile(
              kind: BankCounterpartyKind.payee,
              displayName: 'Javiera Montecinos',
              names: const ['Javiera Montecinos'],
              usual: const [
                BankUsualBooking(
                  accountId: 'rent',
                  paymentMethodCode: 'transfer',
                  uses: 3,
                  lastDescription: 'Gasto Arriendo',
                ),
              ],
            ),
          ]))['rent']!;

      expect(suggestion.confidence, BankReconciliationConfidence.high);
      expect(suggestion.resolution!.action,
          BankReconciliationActionKind.createExpense);
      expect(suggestion.resolution!.accountId, 'rent');
      expect(suggestion.resolution!.paymentMethodId, 'transfer-id');
      expect(suggestion.resolution!.counterparty, 'Javiera Montecinos');
    });

    test('a card charge is classified by its merchant', () {
      final suggestion = suggest([
        _movement('cloud', _d(9, 2), BankMovementDirection.debit, 9928,
            description: 'Pago: Google Cloud Jl5r Renca'),
      ], BankReconciliationContext())['cloud']!;

      expect(suggestion.resolution!.accountId, 'digital');
      expect(suggestion.resolution!.paymentMethodId, 'card-id');
      expect(suggestion.confidence, BankReconciliationConfidence.high);
    });

    test('a bank fee goes to financial expenses, not to a look-alike supplier',
        () {
      final suggestion = suggest(
          [
            _movement('fee', _d(9, 16), BankMovementDirection.debit, 459,
                description:
                    'Comision Compras En El Extranjero Oficina Central'),
          ],
          BankReconciliationContext(parties: [
            BankCounterpartyProfile(
              kind: BankCounterpartyKind.supplier,
              displayName: 'Bancook',
              names: const ['Bancook'],
              usual: const [BankUsualBooking(accountId: 'misc', uses: 1)],
            ),
          ]))['fee']!;

      expect(suggestion.kind, BankSuggestionKind.postJournal);
      expect(suggestion.resolution!.accountId, 'finance');
    });

    group('company rules', () {
      const personal = BankReconciliationRule(
        ruleId: 'youtube',
        pattern: 'youtu',
        direction: BankMovementDirection.debit,
        action: BankReconciliationActionKind.classifyAccount,
        accountId: 'withdrawals',
        description: 'Suscripción YouTube / Google Play (personal)',
      );

      test('what the company decided wins over the merchant table', () {
        final suggestions = suggest(
          [
            _movement('dl', _d(6, 9), BankMovementDirection.debit, 1799,
                description: 'Pago: Dl*google Youtube Renca'),
            _movement('play', _d(6, 15), BankMovementDirection.debit, 2690,
                description: 'Pago: Google Play Youtu Renca'),
            _movement('cloud', _d(9, 2), BankMovementDirection.debit, 9928,
                description: 'Pago: Google Cloud Jl5r Renca'),
          ],
          BankReconciliationContext(
            rules: const [personal],
            decisions: const [
              BankPriorDecision(
                action: BankReconciliationActionKind.createExpense,
                direction: BankMovementDirection.debit,
                description: 'Pago: Google Play Youtu Renca',
                accountId: 'digital',
                paymentMethodId: 'card-id',
              ),
            ],
          ),
        );

        for (final id in ['dl', 'play']) {
          final suggestion = suggestions[id]!;
          expect(suggestion.kind, BankSuggestionKind.postJournal);
          expect(suggestion.confidence, BankReconciliationConfidence.high);
          expect(suggestion.resolution!.action,
              BankReconciliationActionKind.classifyAccount);
          expect(suggestion.resolution!.accountId, 'withdrawals');
          expect(suggestion.resolution!.description,
              'Suscripción YouTube / Google Play (personal)');
          expect(suggestion.reasons.single, contains('Regla de la empresa'));
          expect(suggestion.ruleId, 'youtube');
        }
        // A Google line the rule does not name keeps the merchant table.
        expect(suggestions['cloud']!.resolution!.accountId, 'digital');
      });

      test('a rule never speaks for a person\'s transfer', () {
        final suggestion = suggest(
          [
            _movement('person', _d(7, 7), BankMovementDirection.debit, 2690,
                counterparty: 'Youtube Rodriguez'),
          ],
          BankReconciliationContext(rules: const [personal]),
        )['person'];

        expect(suggestion?.resolution?.accountId, isNot('withdrawals'));
      });
    });

    test('a card deposit leaves the account where its sales wait', () {
      // Excluded the last time: the sales kept waiting for a deposit that
      // had already arrived.
      final context = BankReconciliationContext(decisions: const [
        BankPriorDecision(
          action: BankReconciliationActionKind.dismiss,
          direction: BankMovementDirection.credit,
          description: 'Pago: Abonos Debito Y Credito Transbank',
          text: 'Abono de tarjetas',
        ),
      ]);
      final movements = [_deposit('deposit', _d(9, 9), 41234)];

      List<BankTerminalMatchPolicy> cleared(BankCivilDate? since) =>
          _policies(clearingAccountId: 'clearing', clearingSince: since);

      final waiting = suggest(movements, context,
          terminals: cleared(_d(8, 17)))['deposit']!;
      expect(waiting.kind, BankSuggestionKind.postJournal);
      expect(waiting.confidence, BankReconciliationConfidence.high);
      expect(waiting.resolution!.action,
          BankReconciliationActionKind.classifyAccount);
      expect(waiting.resolution!.accountId, 'clearing');

      // Card sales that go straight to the bank account are already there,
      // and so are the sales from before the account existed.
      for (final terminals in [
        _policies(),
        cleared(null),
        cleared(_d(9, 9)),
        cleared(_d(10, 1)),
      ]) {
        final direct =
            suggest(movements, context, terminals: terminals)['deposit']!;
        expect(direct.kind, BankSuggestionKind.dismiss);
      }
      // Money that leaves is never a deposit of the terminal.
      final out = suggest([
        _movement('out', _d(9, 9), BankMovementDirection.debit, 41234,
            description: 'Pago: Transbank'),
      ], BankReconciliationContext(), terminals: cleared(_d(8, 17)));
      expect(out['out']?.resolution?.accountId, isNot('clearing'));
    });

    test('an earlier decision for the same person is proposed again', () {
      final suggestion = suggest(
          [
            _movement('mother', _d(9, 20), BankMovementDirection.debit, 98000,
                counterparty: 'Maria Ines Internet Contreras'),
          ],
          BankReconciliationContext(decisions: const [
            BankPriorDecision(
              action: BankReconciliationActionKind.createExpense,
              direction: BankMovementDirection.debit,
              description: 'App-traspaso A: Maria Ines Internet Contreras',
              counterparty: 'Maria Ines Internet Contreras',
              accountId: 'misc',
              paymentMethodId: 'transfer-id',
              supplierName: 'María Inés Contreras',
              text: 'Devolución de préstamo',
            ),
          ]))['mother']!;

      expect(suggestion.confidence, BankReconciliationConfidence.high);
      expect(suggestion.resolution!.accountId, 'misc');
      expect(suggestion.resolution!.description, 'Devolución de préstamo');
    });

    group('what is not repeated', () {
      BankReconciliationSuggestion? next({
        required BankMovementDirection direction,
        required BankPriorDecision decision,
        List<BankCounterpartyProfile> parties = const [],
        String? description,
        String? counterparty = 'Hernan Ibanez Internet',
      }) =>
          suggest(
            [
              _movement('next', _d(9, 20), direction, 47000,
                  counterparty: counterparty, description: description),
            ],
            BankReconciliationContext(
              parties: parties,
              decisions: [decision],
            ),
          )['next'];

      test('a transfer left out because it came back', () {
        final suggestion = next(
          direction: BankMovementDirection.debit,
          decision: const BankPriorDecision(
            action: BankReconciliationActionKind.dismiss,
            direction: BankMovementDirection.debit,
            description: 'App-traspaso A: Hernan Ibanez Internet',
            counterparty: 'Hernan Ibanez Internet',
            text: 'Se le devolvió lo que mandó de más',
          ),
        );
        expect(suggestion?.kind, isNot(BankSuggestionKind.dismiss));
      });

      test('a sale nobody registered, for the same customer', () {
        final suggestion = next(
          direction: BankMovementDirection.credit,
          decision: const BankPriorDecision(
            action: BankReconciliationActionKind.classifyAccount,
            direction: BankMovementDirection.credit,
            description: 'Traspaso De: Hernan Ibanez Internet',
            counterparty: 'Hernan Ibanez Internet',
            accountId: 'sales',
            text: 'Venta no registrada',
          ),
        );
        expect(suggestion?.confidence, isNot(BankReconciliationConfidence.high),
            reason: 'esta vez la venta puede estar');
      });

      test('but money a customer returns to another account is', () {
        final suggestion = next(
          direction: BankMovementDirection.credit,
          decision: const BankPriorDecision(
            action: BankReconciliationActionKind.classifyAccount,
            direction: BankMovementDirection.credit,
            description: 'Traspaso De: Hernan Ibanez Internet',
            counterparty: 'Hernan Ibanez Internet',
            accountId: 'withdrawals',
            text: 'Devuelve un retiro',
          ),
        );
        expect(suggestion?.resolution?.accountId, 'withdrawals');
      });

      test('a purchase without its invoice, for a goods supplier', () {
        const booked = BankPriorDecision(
          action: BankReconciliationActionKind.classifyAccount,
          direction: BankMovementDirection.debit,
          description: 'App-traspaso A: Importadora Ruedas Spa Internet',
          counterparty: 'Importadora Ruedas Spa Internet',
          accountId: 'misc',
          text: 'Compra sin factura',
        );
        BankReconciliationSuggestion? paid(int purchases) => next(
              direction: BankMovementDirection.debit,
              counterparty: 'Importadora Ruedas Spa Internet',
              decision: booked,
              parties: [
                BankCounterpartyProfile(
                  kind: BankCounterpartyKind.supplier,
                  displayName: 'Importadora Ruedas',
                  names: const ['Importadora Ruedas'],
                  purchaseCount: purchases,
                ),
              ],
            );
        expect(paid(4)?.resolution?.accountId, isNot('misc'),
            reason: 'la próxima va por Compras');
        expect(paid(0)?.resolution?.accountId, 'misc');
      });

      test('a subscription charged to the card is, every month', () {
        final suggestion = next(
          direction: BankMovementDirection.debit,
          counterparty: null,
          description: 'Pago: Google Cloud Jl5r Renca',
          decision: const BankPriorDecision(
            action: BankReconciliationActionKind.dismiss,
            direction: BankMovementDirection.debit,
            description: 'Pago: Google Cloud X81k Renca',
            text: 'No es del taller',
          ),
        );
        expect(suggestion?.kind, BankSuggestionKind.dismiss);
      });
    });

    test('a transfer without a sale points at the same person\'s other sale',
        () {
      BankReconciliationCandidate sale(String method) =>
          BankReconciliationCandidate(
            targetKind: BankReconciliationTargetKind.salesPayment,
            targetId: 'fv-836-$method',
            direction: BankMovementDirection.credit,
            amountClp: 7000,
            occurredOn: _d(7, 7),
            label: 'Venta FV-00836',
            counterparty: 'Hugo Tobar',
            counterpartyNames: const ['Hugo Tobar'],
            paymentMethodCode: method,
          );
      final hugo = _movement(
          'hugo', _d(7, 7), BankMovementDirection.credit, 18000,
          counterparty: 'Hugo Aurelio Tobar Tobar');

      final linked = suggest(
        [hugo],
        BankReconciliationContext(candidates: [sale('transfer')]),
      )['hugo']!;
      expect(linked.confidence, BankReconciliationConfidence.medium);
      expect(linked.title, r'Venta FV-00836 y $11.000 sin registrar');
      expect(
        linked.reasons.first,
        allOf(contains('Venta FV-00836'), contains(r'$7.000'),
            contains('07/07'), contains('¿pagó esa venta y algo más')),
      );
      // The sale is linked for what it is and the rest is an unregistered
      // sale, booked where the sales kernel books one.
      expect(linked.resolution!.action,
          BankReconciliationActionKind.associateExisting);
      expect(linked.resolution!.accountId, 'sales');
      expect(linked.resolution!.description,
          startsWith('Venta no registrada · Hugo Aurelio Tobar'));
      final proposal = linked.proposal!;
      expect(proposal.allocations.single.candidate.targetId, 'fv-836-transfer');
      expect(
          proposal.reasons.single, startsWith('Misma persona: Venta FV-00836'));
      expect(linked.proposalId,
          BankReconciliationRowDraft.proposalIdentity(proposal));
      final accepted = BankReconciliationRowDraft(
        movement: hugo,
        proposals: <BankReconciliationProposal>[proposal],
        selectedProposalId: linked.proposalId,
        resolution: linked.resolution,
      );
      expect(accepted.associationRemainderClp, 11000);
      expect(accepted.isResolved, isTrue);

      // A sale paid in cash explains nothing about a transfer: the money is
      // offered as a sale nobody registered, never as a safe suggestion.
      final none = suggest(
        [hugo],
        BankReconciliationContext(candidates: [sale('cash')]),
      )['hugo']!;
      expect(none.reasons, hasLength(1));
      expect(none.confidence, BankReconciliationConfidence.low);
      expect(none.resolution!.action,
          BankReconciliationActionKind.classifyAccount);
      expect(none.resolution!.accountId, 'sales');
      expect(none.resolution!.description,
          startsWith('Venta no registrada · Hugo Aurelio Tobar'));
    });

    test('a transfer split before is proposed with its parts, never as safe',
        () {
      // Her repayments carry the accountant's fee and a monthly F29 that
      // changes: the fee repeats, the last part takes what is left.
      final suggestion = suggest(
          [
            _movement('mother', _d(6, 30), BankMovementDirection.debit, 151294,
                counterparty: 'Maria Ines Internet Contreras'),
          ],
          BankReconciliationContext(decisions: const [
            BankPriorDecision(
              action: BankReconciliationActionKind.split,
              direction: BankMovementDirection.debit,
              description: 'App-traspaso A: Maria Ines Internet Contreras',
              counterparty: 'Maria Ines Internet Contreras',
              paymentMethodId: 'transfer-id',
              parts: [
                BankPriorSplitPart(
                  accountId: 'fees',
                  amountClp: 50000,
                  description: 'Honorarios contador',
                  supplierId: 'pedro',
                  isExpense: true,
                ),
                BankPriorSplitPart(
                  accountId: 'vat',
                  amountClp: 48000,
                  description: 'F29 del mes',
                ),
              ],
            ),
          ]))['mother']!;

      expect(suggestion.kind, BankSuggestionKind.split);
      expect(suggestion.confidence, BankReconciliationConfidence.medium);
      final resolution = suggestion.resolution!;
      expect(resolution.action, BankReconciliationActionKind.split);
      expect(resolution.paymentMethodId, 'transfer-id');
      expect(
        resolution.splitParts.map((part) => (
              part.accountId,
              part.amountClp,
              part.supplierId,
              part.isExpense,
            )),
        [
          ('fees', 50000, 'pedro', true),
          ('vat', 101294, null, false),
        ],
      );
    });
  });

  test('the v2 catalog keeps identities, Nómina evidence and payroll lines',
      () {
    final context = const BankReconciliationCatalogCodec().context({
      'candidates': [
        {
          'target_kind': 'expense_payment',
          'target_id': 'gto-157',
          'direction': 'debit',
          'amount': 129500.0,
          'occurred_on': '2026-08-12',
          'label': 'Gasto GTO-00157',
          'counterparty': 'Proveedor',
          'counterparty_kind': 'employee',
          'counterparty_names': ['Tomas Nunez Lagos', 'Tomás Núñez'],
          'bank_evidence': [
            {'date': '2026-07-14', 'amount': 135000.0},
          ],
        },
      ],
      'payroll_lines': [
        {
          'voucher_id': 'v37',
          'voucher_number': 'NOM-00037',
          'period_label': 'Semana 35',
          'period_end': '2026-08-30',
          'line_id': 'line',
          'employee_name': 'Hernán Ibáñez',
          'amount': 71400.0,
          'payment_method': 'transfer',
        },
      ],
    });

    final candidate = context.candidates.single;
    expect(candidate.counterpartyKind, BankCounterpartyKind.employee);
    expect(candidate.identityNames, contains('Tomás Núñez'));
    expect(candidate.bankEvidence.single.amountClp, 135000);
    expect(context.payrollLines.single.amountClp, 71400);
  });
}

BankCivilDate _d(int month, int day) => BankCivilDate(2026, month, day);

BankStatementMovement _movement(
  String id,
  BankCivilDate date,
  BankMovementDirection direction,
  int amount, {
  String? counterparty,
  String? description,
}) {
  final text = description ??
      (direction == BankMovementDirection.credit
          ? 'Traspaso De: $counterparty'
          : 'App-traspaso A: $counterparty');
  return BankStatementMovement(
    sourceRowId: id,
    ordinal: 1,
    bookingDate: date,
    description: text,
    normalizedDescription: text.toLowerCase(),
    counterpartyObserved: counterparty,
    direction: direction,
    amountClp: amount,
    sourcePage: 1,
    sourceLineStart: 1,
    sourceLineEnd: 1,
  );
}

BankReconciliationCandidate _sale(
  String id,
  BankCivilDate date,
  int amount,
  String customer,
) =>
    BankReconciliationCandidate(
      targetKind: BankReconciliationTargetKind.salesPayment,
      targetId: id,
      direction: BankMovementDirection.credit,
      amountClp: amount,
      occurredOn: date,
      label: 'Venta $id',
      counterparty: customer,
      paymentMethodCode: 'transfer',
      counterpartyKind: BankCounterpartyKind.customer,
      counterpartyNames: <String>[customer],
    );

BankReconciliationCandidate _salary(
  String id,
  BankCivilDate date,
  int amount,
  String employee, {
  List<BankObservedRowEvidence> evidence = const [],
}) =>
    BankReconciliationCandidate(
      targetKind: BankReconciliationTargetKind.expensePayment,
      targetId: id,
      direction: BankMovementDirection.debit,
      amountClp: amount,
      occurredOn: date,
      label: 'Gasto $id',
      counterparty: 'Proveedor',
      paymentMethodCode: 'transfer',
      counterpartyKind: BankCounterpartyKind.employee,
      counterpartyNames: <String>[employee],
      bankEvidence: evidence,
    );

BankReconciliationCandidate _debitSale(
  String id,
  BankCivilDate date,
  int amount,
) =>
    BankReconciliationCandidate(
      targetKind: BankReconciliationTargetKind.salesPayment,
      targetId: id,
      direction: BankMovementDirection.credit,
      amountClp: amount,
      occurredOn: date,
      label: 'Venta $id',
      paymentMethodCode: 'card_debit',
      provider: BankSettlementProvider.transbank,
      instrument: BankPaymentInstrument.debit,
    );

BankStatementMovement _deposit(String id, BankCivilDate date, int amount) =>
    _movement(
      id,
      date,
      BankMovementDirection.credit,
      amount,
      description: 'Pago: Abonos Debito Y Credito Transbank 0966893109',
    );

List<BankTerminalMatchPolicy> _policies({
  int rateBps = 175,
  int settlementDays = 1,
  String? clearingAccountId,
  BankCivilDate? clearingSince,
}) =>
    [
      BankTerminalMatchPolicy(
        profileId: 'transbank',
        providerCode: 'transbank',
        providerName: 'Transbank',
        terminalName: 'Transbank POS',
        descriptorPatterns: const ['transbank', 'abonos debito y credito'],
        paymentMethodCode: 'card_debit',
        instrument: BankPaymentInstrument.debit,
        commissionRateBps: rateBps,
        commissionVatBps: 1900,
        settlementBusinessDays: settlementDays,
        bookingGraceBusinessDays: 2,
        amountToleranceClp: 1000,
        effectiveFrom: const BankCivilDate(2026, 5, 20),
        clearingAccountId: clearingAccountId,
        clearingSince: clearingSince,
      ),
    ];
