import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Which account a statement is of, as far as the statement says. The file the
/// bank's site downloads prints the whole number; the one it mails hides it
/// («XXXXXXXX1234») and prints a document number of its own, different in each
/// file.
class BankStatementAccount {
  const BankStatementAccount({this.fingerprint, this.ending});

  /// The hash of the whole number, when the statement prints it.
  final String? fingerprint;

  /// Its last four digits: all that both kinds of statement tell.
  final String? ending;

  static final _hidden = RegExp(r'[x*]{3,}[\s\-]*([0-9]{4})\b');

  static final _whole = <RegExp>[
    RegExp(
      r'cuenta\s*(?:corriente\s*)?(?:n(?:ro\.?|[°ºo])\s*)?:?\s*'
      r'([0-9][0-9.\-\s]{5,30})',
      caseSensitive: false,
    ),
    RegExp(
      r'n[uú]mero\s+de\s+cuenta\s*:?\s*([0-9][0-9.\-\s]{5,30})',
      caseSensitive: false,
    ),
  ];

  static BankStatementAccount read(String header) {
    for (final line in header.split('\n')) {
      final lower = line.toLowerCase();
      if (!lower.contains('cuenta')) continue;
      final ending = _hidden.firstMatch(lower)?.group(1);
      if (ending != null) return BankStatementAccount(ending: ending);
    }
    for (final pattern in _whole) {
      final observed = pattern.firstMatch(header)?.group(1);
      final digits = observed?.replaceAll(RegExp(r'[^0-9]'), '') ?? '';
      if (digits.length >= 6 && digits.length <= 24) {
        return BankStatementAccount(
          fingerprint:
              sha256.convert(utf8.encode('banco_chile|$digits')).toString(),
          ending: digits.substring(digits.length - 4),
        );
      }
    }
    return const BankStatementAccount();
  }

  /// Whether two statements can only be of different accounts.
  static bool differ(Iterable<BankStatementAccount> accounts) =>
      accounts.map((account) => account.ending).nonNulls.toSet().length > 1 ||
      accounts.map((account) => account.fingerprint).nonNulls.toSet().length >
          1;
}
