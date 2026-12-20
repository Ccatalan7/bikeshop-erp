import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../../../hr/models/payroll_statement_reconciliation.dart';
import '../models/bank_reconciliation_models.dart';

class BankReconciliationServiceException implements Exception {
  const BankReconciliationServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Structured evidence and command payloads. No files, sessions or I/O.
abstract final class BankStatementCodec {
  static const parserName = 'banco_chile_statement';
  static const parserVersion = 'banco_chile_v2_accounting';

  static Map<String, dynamic> importPayload(
          BankReconciliationPreparedDraft draft) =>
      {
        'file_sha256': draft.fileSha256,
        'account_fingerprint': draft.accountFingerprint,
        'source_metadata': <String, dynamic>{
          'source_type': draft.sourceType,
          'parser_name': draft.parserName,
          'parser_version': draft.parserVersion,
          'filename_extension': _safeExtension(draft.filename),
          if (draft.sources.length == 1)
            if (draft.sources.single case final source) ...{
              if (source.periodFrom != null)
                'period_from': source.periodFrom.toString(),
              if (source.periodTo != null)
                'period_to': source.periodTo.toString(),
              if (source.mailMessageId case final mail?)
                'mail_message_id': mail,
              if (source.accountEnding case final ending?)
                'account_ending': ending,
              if (source.openingBalanceClp case final opening?)
                'opening_balance': opening,
              if (source.closingBalanceClp case final closing?)
                'closing_balance': closing,
            },
        },
        'rows': <Map<String, dynamic>>[
          for (final row in draft.rows) rowPayload(row.movement),
        ],
      };
  static List<Map<String, dynamic>> actions(
    List<BankReconciliationRowDraft> rows,
    Map<String, String> rowIdsBySourceRowId,
  ) {
    final actions = <Map<String, dynamic>>[];
    for (final row in rows) {
      final settled = row.settled;
      // Decided in an earlier sitting of this statement: final on the server.
      if (settled != null && settled.sameStatement) continue;
      final rowId = rowIdsBySourceRowId[row.movement.sourceRowId];
      if (rowId == null) {
        throw const BankReconciliationServiceException(
          'La evidencia guardada no coincide con la revisión.',
        );
      }
      if (settled != null) {
        // Settled by an overlapping statement: recorded as such, which the
        // server proves against that statement.
        final reason = 'Conciliado en otra cartola: ${settled.summary}';
        actions.add(<String, dynamic>{
          'row_id': rowId,
          'action': 'dismiss',
          'reason': reason.length > 500 ? reason.substring(0, 500) : reason,
          'settled_elsewhere': true,
        });
        continue;
      }
      // A row the screen does not count as resolved stays pending: an
      // unfinished form (a split that does not add up, operations that
      // leave part of the movement) never blocks the rows that are decided,
      // nor reaches the server half-filled.
      if (!row.isResolved) {
        actions.add(<String, dynamic>{'row_id': rowId, 'action': 'pending'});
        continue;
      }
      final resolution = row.effectiveResolution;
      final proposal = row.selectedProposal;
      final action = <String, dynamic>{
        'row_id': rowId,
        'action': switch (resolution.action) {
          BankReconciliationActionKind.pending => 'pending',
          BankReconciliationActionKind.associateExisting =>
            'associate_existing',
          BankReconciliationActionKind.createExpense => 'create_expense',
          BankReconciliationActionKind.classifyAccount => 'post_journal',
          BankReconciliationActionKind.dismiss => 'dismiss',
          BankReconciliationActionKind.payPayroll => 'pay_payroll',
          BankReconciliationActionKind.split => 'split',
        },
      };
      switch (resolution.action) {
        case BankReconciliationActionKind.pending:
          break;
        case BankReconciliationActionKind.associateExisting:
          if (proposal == null) {
            throw const BankReconciliationServiceException(
              'Elige la operación ERP que corresponde antes de guardar.',
            );
          }
          // Operations that leave part of the movement are linked for
          // their own amounts; the rest is a journal to the account named.
          final remainder = row.associationRemainderClp;
          action['allocations'] = <Map<String, dynamic>>[
            for (final allocation in proposal.allocations)
              <String, dynamic>{
                'row_id': rowId,
                'target_kind': _targetKindCode(allocation.candidate.targetKind),
                'target_id': allocation.candidate.targetId,
                'bank_amount': remainder == null
                    ? allocation.bankAmountClp
                    : allocation.candidate.amountClp,
                'target_amount': allocation.candidate.amountClp,
                'match_kind': _matchKindCode(proposal.matchKind),
                'confidence': proposal.confidence.name,
                'provider': _providerCode(allocation.candidate.provider),
                'instrument': allocation.candidate.instrument.name,
                'rationale': <String, dynamic>{
                  'reasons': proposal.reasons,
                  'estimated_gross': proposal.estimatedGrossClp,
                  'estimated_difference': proposal.estimatedDifferenceClp,
                },
              },
          ];
          if (remainder != null) {
            action['remainder'] = <String, dynamic>{
              'account_id': resolution.accountId,
              'description': resolution.description!.trim(),
              if (resolution.reference?.trim().isNotEmpty ?? false)
                'reference': resolution.reference!.trim(),
            };
          }
          break;
        case BankReconciliationActionKind.createExpense:
          if (row.movement.direction != BankMovementDirection.debit ||
              (resolution.accountId?.trim().isEmpty ?? true) ||
              (resolution.paymentMethodId?.trim().isEmpty ?? true) ||
              (resolution.description?.trim().isEmpty ?? true)) {
            throw const BankReconciliationServiceException(
              'Completa la cuenta, el medio de pago y la descripción del gasto.',
            );
          }
          action['expense'] = <String, dynamic>{
            'account_id': resolution.accountId,
            'payment_method_id': resolution.paymentMethodId,
            'description': resolution.description!.trim(),
            'supplier_name': resolution.counterparty?.trim(),
            'reference': resolution.reference?.trim(),
          };
          break;
        case BankReconciliationActionKind.classifyAccount:
          if ((resolution.accountId?.trim().isEmpty ?? true) ||
              (resolution.description?.trim().isEmpty ?? true)) {
            throw const BankReconciliationServiceException(
              'Completa la cuenta de contrapartida y la descripción contable.',
            );
          }
          action['journal'] = <String, dynamic>{
            'counterpart_account_id': resolution.accountId,
            'description': resolution.description!.trim(),
            'reference': resolution.reference?.trim(),
          };
          break;
        case BankReconciliationActionKind.dismiss:
          if (resolution.reason?.trim().isEmpty ?? true) {
            throw const BankReconciliationServiceException(
              'Explica por qué este movimiento se excluye de la conciliación.',
            );
          }
          action['reason'] = resolution.reason!.trim();
          break;
        case BankReconciliationActionKind.split:
          if (!row.isResolved) {
            throw const BankReconciliationServiceException(
              'Completa cada parte con cuenta, monto y descripción: juntas '
              'deben sumar el movimiento.',
            );
          }
          final parts = resolution.splitParts;
          action['split'] = <String, dynamic>{
            if (parts.any((part) => part.isExpense))
              'payment_method_id': resolution.paymentMethodId,
            'reference': resolution.reference?.trim(),
            'parts': <Map<String, dynamic>>[
              for (final part in parts)
                <String, dynamic>{
                  'account_id': part.accountId,
                  'amount': part.amountClp,
                  'description': part.description.trim(),
                  if (part.isExpense && part.supplierId != null)
                    'supplier_id': part.supplierId,
                },
            ],
          };
          break;
        case BankReconciliationActionKind.payPayroll:
          final payroll = resolution.payroll;
          if (row.movement.direction != BankMovementDirection.debit ||
              payroll == null) {
            throw const BankReconciliationServiceException(
              'Elige el sueldo de Nómina que paga esta transferencia.',
            );
          }
          action['payroll'] = <String, dynamic>{
            'voucher_id': payroll.voucherId,
            'voucher_line_id': payroll.lineId,
            'expected_amount': payroll.expectedAmountClp,
            'amount': payroll.amountClp,
            'payment_method_id': payroll.paymentMethodId,
            'confirm_draft': payroll.confirmDraft,
            if (payroll.advances.isNotEmpty)
              'advances': <Map<String, dynamic>>[
                for (final use in payroll.advances)
                  <String, dynamic>{
                    'advance_id': use.advance.advanceId,
                    'amount': use.amountClp,
                  },
              ],
          };
          break;
      }
      actions.add(action);
    }
    final paidLines = <String>{};
    for (final row in rows) {
      final payroll = row.effectiveResolution.action ==
              BankReconciliationActionKind.payPayroll
          ? row.effectiveResolution.payroll
          : null;
      if (payroll != null && !paidLines.add(payroll.lineId)) {
        throw BankReconciliationServiceException(
          'El sueldo de ${payroll.employeeName} (${payroll.voucherNumber}) '
          'está elegido en dos transferencias.',
        );
      }
    }

    return actions;
  }

  static Map<String, dynamic> action(
          BankReconciliationRowDraft row, String rowId) =>
      actions([row], {row.movement.sourceRowId: rowId}).single;
  static BankStatementMovement movementFromRow(Map<String, dynamic> row) {
    int? money(Object? value) =>
        value is num ? value.round() : num.tryParse('$value')?.round();
    return BankStatementMovement(
      sourceRowId: row['source_row_id'].toString(),
      ordinal: _intOf(row['ordinal']) ?? 1,
      bookingDate: _civilDate(row['booking_date']),
      operationDate: _civilDate(row['operation_date']),
      description: row['description'].toString(),
      normalizedDescription: row['normalized_description'].toString(),
      counterpartyObserved: row['counterparty_observed']?.toString(),
      documentNumber: row['document_number']?.toString(),
      direction: switch (row['direction']) {
        'debit' => BankMovementDirection.debit,
        'credit' => BankMovementDirection.credit,
        _ => BankMovementDirection.unknown,
      },
      amountClp: row['amount'] == null ? null : money(row['amount']),
      balanceClp: row['balance'] == null ? null : money(row['balance']),
      warningCodes: <String>[
        for (final code in row['warning_codes'] as List? ?? const [])
          code.toString(),
      ],
      sourcePage: _intOf(row['source_page']) ?? 1,
      sourceLineStart: _intOf(row['source_line_start']) ?? 1,
      sourceLineEnd: _intOf(row['source_line_end']) ?? 1,
      sourcePageEnd: _intOf(row['source_page_end']),
    );
  }

  static List<BankStatementMovement> mapMovements(
    List<PayrollStatementRow> rows,
  ) {
    return <BankStatementMovement>[
      for (final row in rows)
        BankStatementMovement(
          sourceRowId: row.sourceRowId,
          ordinal: row.evidence.sourceRowNumber,
          bookingDate: row.bookingDate == null
              ? null
              : BankCivilDate(
                  row.bookingDate!.year,
                  row.bookingDate!.month,
                  row.bookingDate!.day,
                ),
          description: row.description,
          normalizedDescription: row.normalizedDescription,
          counterpartyObserved: row.beneficiaryObserved,
          documentNumber: row.documentNumber,
          direction: switch (row.direction) {
            PayrollStatementMovementDirection.outgoing =>
              BankMovementDirection.debit,
            PayrollStatementMovementDirection.incoming =>
              BankMovementDirection.credit,
            PayrollStatementMovementDirection.unknown =>
              BankMovementDirection.unknown,
          },
          amountClp: switch (row.direction) {
            PayrollStatementMovementDirection.outgoing => row.debitAmountClp,
            PayrollStatementMovementDirection.incoming => row.creditAmountClp,
            PayrollStatementMovementDirection.unknown => null,
          },
          balanceClp: row.balanceAmountClp,
          warningCodes: row.parseWarningCodes,
          sourcePage: row.evidence.startPageNumber,
          sourceLineStart: row.evidence.startLineNumber,
          sourceLineEnd: row.evidence.endLineNumber,
          sourcePageEnd:
              row.evidence.endPageNumber != row.evidence.startPageNumber
                  ? row.evidence.endPageNumber
                  : null,
        ),
    ];
  }

  static BankCivilDate? _civilDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? null : BankCivilDate.fromDateTime(parsed);
  }

  static Map<String, dynamic> rowPayload(BankStatementMovement movement) {
    final base = <String>[
      movement.bookingDate?.toString() ?? '',
      movement.direction.name,
      movement.amountClp?.toString() ?? '',
      movement.normalizedDescription,
      _normalize(movement.counterpartyObserved ?? ''),
      _normalize(movement.documentNumber ?? ''),
      movement.ordinal.toString(),
    ].join('|');
    return <String, dynamic>{
      'source_row_id': movement.persistedRowId,
      'ordinal': movement.ordinal,
      'booking_date': movement.bookingDate?.toString(),
      'operation_date': movement.operationDate?.toString(),
      'direction': movement.direction.name,
      'amount': movement.amountClp,
      'description': movement.description,
      'normalized_description': movement.normalizedDescription,
      'counterparty_observed': movement.counterpartyObserved,
      'document_number': movement.documentNumber,
      'balance': movement.balanceClp,
      'warning_codes': movement.warningCodes,
      'source_page': movement.sourcePage,
      if (movement.sourcePageEnd != null)
        'source_page_end': movement.sourcePageEnd,
      'source_line_start': movement.sourceLineStart,
      'source_line_end': movement.sourceLineEnd,
      'fingerprint': sha256.convert(utf8.encode(base)).toString(),
    };
  }

  static String _safeExtension(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return '';
    return filename.substring(dot + 1).toLowerCase();
  }

  static int? _intOf(dynamic value) {
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '');
  }

  static String _targetKindCode(BankReconciliationTargetKind kind) =>
      switch (kind) {
        BankReconciliationTargetKind.salesPayment => 'sales_payment',
        BankReconciliationTargetKind.purchasePayment => 'purchase_payment',
        BankReconciliationTargetKind.expensePayment => 'expense_payment',
        BankReconciliationTargetKind.expense => 'expense',
        BankReconciliationTargetKind.journalEntry => 'journal_entry',
      };

  static String _matchKindCode(BankReconciliationMatchKind kind) =>
      switch (kind) {
        BankReconciliationMatchKind.direct => 'direct',
        BankReconciliationMatchKind.processorEstimate => 'processor_estimate',
        BankReconciliationMatchKind.transbankEstimate => 'transbank_estimate',
        BankReconciliationMatchKind.manual => 'manual',
        BankReconciliationMatchKind.thirdParty => 'manual',
      };

  static String _providerCode(BankSettlementProvider provider) =>
      switch (provider) {
        BankSettlementProvider.none => 'none',
        BankSettlementProvider.transbank => 'transbank',
        BankSettlementProvider.mercadoPago => 'mercadopago',
        BankSettlementProvider.other => 'other',
      };

  static String _normalize(String value) =>
      normalizePayrollReconciliationText(value);
}
