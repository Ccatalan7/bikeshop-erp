import '../../../hr/services/banco_chile_mailed_statement.dart';
import '../../../hr/services/payroll_bank_statement_parser.dart';
import '../../../hr/services/statement_text_layout.dart';
import '../models/bank_reconciliation_models.dart';
import 'bank_statement_account.dart';
import 'bank_statement_codec.dart';
import 'bank_statement_keys.dart';

/// Unattended imports use the app's layout, parser and persistence codec.
/// Only the unattended path requires every printed check to succeed.
abstract final class BankStatementReader {
  static Map<String, dynamic> readStatement(Map<String, dynamic> input) {
    if (input['action'] == 'keys') {
      return {'keys': bankStatementKeysFor(input['rut'] as String?)};
    }
    try {
      final pages = <List<StatementTextBand>>[
        for (final page in input['pages'] as List)
          statementTextBands([
            for (final word in page as List)
              if ((word['text'] as String).trim().isNotEmpty) _band(word),
          ]),
      ];
      if (pages.isEmpty || pages.any((page) => page.isEmpty)) {
        return _reject('unreadable_page');
      }
      if (repairStatementRows(pages) > 0) return _reject('reader_warning');
      return readPages(
        pages.map(renderStatementPage).toList(growable: false),
        fileSha256: input['file_sha256'] as String,
        mailMessageId: input['mail_message_id'] as String?,
      );
    } catch (_) {
      // Neither the decoder's exception text nor the original words cross
      // the function boundary.
      return _reject('invalid_input');
    }
  }

  static StatementTextBand _band(dynamic word) {
    double coordinate(String field) {
      final n = (word[field] as num).toDouble();
      if (!n.isFinite || n.abs() > 20000) throw const FormatException();
      return n;
    }

    final top = coordinate('top');
    final bottom = coordinate('bottom');
    if (bottom <= top) throw const FormatException();
    return StatementTextBand(top: top, bottom: bottom, tokens: [
      StatementTextToken(
          text: (word['text'] as String).trim(), left: coordinate('left')),
    ]);
  }

  static Map<String, dynamic> _reject(String reason) =>
      {'ok': false, 'reason': reason};

  static Map<String, dynamic> readPages(List<String> pages,
      {required String fileSha256, String? mailMessageId}) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fileSha256)) {
      return _reject('invalid_input');
    }
    if (!BancoChileMailedStatement.recognizes(pages)) {
      return _reject('unsupported_format');
    }
    final period = BankStatementPeriod.find(pages);
    if (period == null || period.from.compareTo(period.to) > 0) {
      return _reject('missing_period');
    }
    final account = BankStatementAccount.read(pages.take(2).join('\n'));
    if (account.ending == null) return _reject('missing_account');
    for (final page in pages) {
      if (!BancoChileMailedStatement.recognizes([page])) {
        return _reject('unreadable_page');
      }
      final printed = BankStatementPeriod.find([page]);
      if (printed != null &&
          (period.from != printed.from || period.to != printed.to)) {
        return _reject('missing_period');
      }
      if (BankStatementAccount.differ(
          [account, BankStatementAccount.read(page)])) {
        return _reject('missing_account');
      }
    }
    final parsed = const PayrollBankStatementParser()
        .parsePages(pages, statementYear: period.to.year);
    final opening = parsed.openingBalanceClp;
    final closing = parsed.closingBalanceClp;
    if (opening == null || closing == null) return _reject('missing_balance');
    if (parsed.warnings.isNotEmpty) {
      return _reject(
          parsed.warnings.any((w) => w.code.endsWith('balance_mismatch'))
              ? 'balance_mismatch'
              : 'reader_warning');
    }
    var balance = opening;
    for (final row in parsed.rows) {
      final date = row.bookingDate;
      if (date == null ||
          row.parseWarningCodes.isNotEmpty ||
          row.description.trim().isEmpty ||
          (row.debitAmountClp == null) == (row.creditAmountClp == null) ||
          (row.debitAmountClp ?? row.creditAmountClp ?? 0) <= 0) {
        return _reject('invalid_movement');
      }
      if (!period.contains(date)) return _reject('outside_period');
      balance += (row.creditAmountClp ?? 0) - (row.debitAmountClp ?? 0);
      if (row.balanceAmountClp != balance) return _reject('balance_mismatch');
    }
    if (balance != closing) return _reject('balance_mismatch');
    final movements = BankStatementCodec.mapMovements(parsed.rows);
    final from =
        BankCivilDate(period.from.year, period.from.month, period.from.day);
    final to = BankCivilDate(period.to.year, period.to.month, period.to.day);
    final draft = BankReconciliationPreparedDraft(
      fileSha256: fileSha256,
      filename: 'cartola.pdf',
      sourceType: 'pdf_text',
      accountFingerprint: account.fingerprint,
      parserName: BankStatementCodec.parserName,
      parserVersion: BankStatementCodec.parserVersion,
      sources: [
        BankStatementSource(
          fileSha256: fileSha256,
          filename: 'cartola.pdf',
          sourceType: 'pdf_text',
          accountEnding: account.ending,
          openingBalanceClp: opening,
          closingBalanceClp: closing,
          periodFrom: from,
          periodTo: to,
          mailMessageId: mailMessageId,
        )
      ],
      rows: [
        for (final movement in movements)
          BankReconciliationRowDraft(
              movement: movement, proposals: const [], selectDefault: false)
      ],
    );
    return {
      'ok': true,
      'statement': {
        ...BankStatementCodec.importPayload(draft),
        'period_from': from.toString(),
        'period_to': to.toString(),
      }
    };
  }
}
