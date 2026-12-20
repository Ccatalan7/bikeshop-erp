import '../models/payroll_statement_reconciliation.dart';

/// The statement Banco de Chile mails («Estado de Cuenta»): the movements its
/// site also downloads, in another drawing.
///
/// - It comes in pages of the account, one every thirty movements or so and
///   one at the end of the month, each starting where the last one ended.
/// - Amounts are right-aligned under their column, and the balance is printed
///   only on the last movement of each day; the others say 0. The balance of
///   every movement is worked out from the opening one, and the printed ones
///   prove the reading to the peso.
/// - Names come cut at the width of the column.
///
/// The numbers in the comments are columns of the text the extraction renders.
class BancoChileMailedStatement {
  const BancoChileMailedStatement._();

  static bool recognizes(List<String> pages) => pages
      .expand((page) => page.split('\n'))
      .any((line) => _Columns.tryParse(line) != null);

  static PayrollBankStatementParseResult parse(
    List<String> pages, {
    required int statementYear,
  }) {
    final period = BankStatementPeriod.find(pages);
    final rows = <PayrollStatementRow>[];
    final warnings = <PayrollStatementParseWarning>[];
    int? opening;
    int? closing;
    int? balance;

    for (var page = 0; page < pages.length; page++) {
      final lines = pages[page].split('\n');
      _Columns? columns;
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index].replaceAll(' ', ' ');
        final header = _Columns.tryParse(line);
        if (header != null) {
          columns = header;
          continue;
        }
        if (columns == null) continue;
        final date = _datePattern.firstMatch(line);
        if (date == null) continue;
        final cells = columns.read(line, from: date.end);
        final words = normalizePayrollReconciliationText(cells.description);
        if (words.startsWith('saldo inicial')) {
          // A statement of several pages repeats it on each.
          if (cells.balance == null) {
            warnings.add(const PayrollStatementParseWarning(
              code: 'missing_balance',
              message: 'Saldo inicial ilegible.',
            ));
          }
          opening ??= cells.balance;
          balance ??= opening;
          continue;
        }
        if (words.startsWith('saldo final')) {
          if (cells.balance == null) {
            warnings.add(const PayrollStatementParseWarning(
              code: 'missing_balance',
              message: 'Saldo final ilegible.',
            ));
          }
          closing = cells.balance;
          columns = null;
          continue;
        }

        final evidence = PayrollStatementRowEvidence(
          sourceRowNumber: rows.length + 1,
          startPageNumber: page + 1,
          startLineNumber: index + 1,
          endPageNumber: page + 1,
          endLineNumber: index + 1,
        );
        final codes = <String>[];
        final bookingDate = _date(
          int.parse(date.group(1)!),
          int.parse(date.group(2)!),
          period: period,
          statementYear: statementYear,
        );
        if (bookingDate == null) codes.add('invalid_date');
        final debit = cells.debit;
        final credit = cells.credit;
        final direction = (debit != null) == (credit != null)
            ? PayrollStatementMovementDirection.unknown
            : debit != null
                ? PayrollStatementMovementDirection.outgoing
                : PayrollStatementMovementDirection.incoming;
        if (direction == PayrollStatementMovementDirection.unknown) {
          codes.add('missing_transaction_amount');
        }
        if (balance != null) balance += (credit ?? 0) - (debit ?? 0);
        final printed = cells.balance;
        if (printed != null && printed != 0) {
          if (balance != null && balance != printed) {
            codes.add('balance_mismatch');
          }
          balance = printed;
        }
        for (final code in codes) {
          warnings.add(PayrollStatementParseWarning(
            code: code,
            message: _message(code, cells.description),
            evidence: evidence,
          ));
        }
        rows.add(PayrollStatementRow(
          bookingDate: bookingDate,
          description: cells.description,
          beneficiaryObserved:
              direction == PayrollStatementMovementDirection.outgoing
                  ? _beneficiary.firstMatch(cells.description)?.group(1)?.trim()
                  : null,
          documentNumber: cells.document,
          debitAmountClp: debit,
          creditAmountClp: credit,
          balanceAmountClp: balance,
          direction: direction,
          evidence: evidence,
          parseWarningCodes: codes,
        ));
      }
    }
    if (closing != null && balance != null && closing != balance) {
      warnings.add(PayrollStatementParseWarning(
        code: 'closing_balance_mismatch',
        message: 'La suma de los movimientos no llega al saldo final de la '
            'cartola: falta alguno o se leyó mal un monto.',
        evidence: rows.isEmpty ? null : rows.last.evidence,
      ));
    }
    return PayrollBankStatementParseResult(
      rows: rows,
      warnings: warnings,
      openingBalanceClp: opening,
      closingBalanceClp: closing,
    );
  }

  static final _datePattern = RegExp(r'^\s*(\d{1,2})/(\d{1,2})(?=\s|$)');
  static final _beneficiary = RegExp(
    r'^app[\s-]*traspaso\s+a\s*:\s*(.{2,160})$',
    caseSensitive: false,
  );

  /// The row prints day and month; the year is the one that falls inside the
  /// period of the header, which in January covers two.
  static PayrollCivilDate? _date(
    int day,
    int month, {
    required BankStatementPeriod? period,
    required int statementYear,
  }) {
    final years = period == null
        ? <int>[statementYear]
        : <int>{period.to.year, period.from.year}.toList();
    PayrollCivilDate? first;
    for (final year in years) {
      if (!PayrollCivilDate.isValid(year, month, day)) continue;
      final date = PayrollCivilDate(year, month, day);
      first ??= date;
      if (period == null || period.contains(date)) return date;
    }
    return first;
  }

  static String _message(String code, String description) => switch (code) {
        'invalid_date' => '«$description» trae una fecha que no existe.',
        'balance_mismatch' =>
          'Después de «$description» el saldo no calza con el que imprime la '
              'cartola.',
        _ => 'No se reconoció el monto de «$description».',
      };
}

/// «DESDE : 15/09/2026   HASTA : 30/09/2026».
class BankStatementPeriod {
  const BankStatementPeriod(this.from, this.to);

  final PayrollCivilDate from;
  final PayrollCivilDate to;

  bool contains(PayrollCivilDate date) =>
      date.compareTo(from) >= 0 && date.compareTo(to) <= 0;

  static final _pattern = RegExp(
    r'desde\s*:\s*(\d{1,2})/(\d{1,2})/(\d{4})\s+'
    r'hasta\s*:\s*(\d{1,2})/(\d{1,2})/(\d{4})',
    caseSensitive: false,
  );

  static BankStatementPeriod? find(List<String> pages) {
    for (final page in pages) {
      final match = _pattern.firstMatch(page);
      if (match == null) continue;
      PayrollCivilDate? read(int at) {
        final day = int.parse(match.group(at)!);
        final month = int.parse(match.group(at + 1)!);
        final year = int.parse(match.group(at + 2)!);
        return PayrollCivilDate.isValid(year, month, day)
            ? PayrollCivilDate(year, month, day)
            : null;
      }

      final from = read(1);
      final to = read(4);
      if (from != null && to != null) return BankStatementPeriod(from, to);
    }
    return null;
  }
}

class _Cells {
  const _Cells({
    required this.description,
    required this.document,
    required this.debit,
    required this.credit,
    required this.balance,
  });

  final String description;
  final String? document;
  final int? debit;
  final int? credit;
  final int? balance;
}

class _Columns {
  const _Columns({
    required this.branch,
    required this.document,
    required this.debit,
    required this.credit,
    required this.balance,
  });

  /// Where each heading starts.
  final int branch;
  final int document;
  final int debit;
  final int credit;
  final int balance;

  /// The branch is printed a little before its heading («INTERNET» at 114
  /// under «SUCURSAL» at 119), and no description gets that far.
  static const _branchGutter = 8;

  static final _heading = RegExp(
    r'detalle\s+de\s+transacci[oó]n\s+(sucursal)\s+'
    r'(n(?:ro|[°º])?\.?\s*docto)\.?\s+(monto\s+cargos)\s+'
    r'(monto\s+dep[oó]sitos)\s.*?(saldo)',
    caseSensitive: false,
  );

  static _Columns? tryParse(String line) {
    final match = _heading.firstMatch(line);
    if (match == null) return null;
    int at(int group, {int from = 0}) =>
        line.indexOf(match.group(group)!, from);
    final branch = at(1, from: match.start);
    final document = at(2, from: branch);
    final debit = at(3, from: document);
    final credit = at(4, from: debit);
    return _Columns(
      branch: branch,
      document: document,
      debit: debit,
      credit: credit,
      balance: at(5, from: credit),
    );
  }

  _Cells read(String line, {required int from}) {
    final description = <String>[];
    String? documentNumber;
    int? debitAmount;
    int? creditAmount;
    int? balanceAmount;
    for (final token in RegExp(r'\S+').allMatches(line, from)) {
      final text = token.group(0)!;
      if (token.start < branch - _branchGutter) {
        description.add(text);
        continue;
      }
      // Amounts are right-aligned: what tells the column is where they end.
      if (!_amount.hasMatch(text)) continue;
      final amount = int.parse(text.replaceAll('.', ''));
      if (token.end <= debit) {
        if (amount != 0) documentNumber = text;
      } else if (token.end <= credit) {
        debitAmount = amount == 0 ? null : amount;
      } else if (token.end <= balance) {
        creditAmount = amount == 0 ? null : amount;
      } else {
        // Zero can be the printed opening or closing balance. It only
        // means "not printed" on the intermediate movements of a day.
        balanceAmount ??= amount;
      }
    }
    return _Cells(
      description: description.join(' '),
      document: documentNumber,
      debit: debitAmount,
      credit: creditAmount,
      balance: balanceAmount,
    );
  }

  static final _amount = RegExp(r'^-?\d{1,3}(?:\.\d{3})*$|^-?\d+$');
}
