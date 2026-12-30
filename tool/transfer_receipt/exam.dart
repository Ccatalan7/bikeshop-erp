// The exam of the receipt's criterion over the transfers the bank already
// showed: with only what the books held that evening, what would the receipt of
// each one have said it was? It reads a file of facts and prints; it posts
// nothing.
//
// The facts are the company's real books: they go to a private folder, never
// into the repository, a test or another model. `exam_facts.sql` builds
// temporary functions, so it runs inside a transaction that is rolled back.
//
//   dart run tool/transfer_receipt/exam.dart <private folder>/facts.json [detail]
//
// What matters is `WRONG`: a single option offered ready to press that was not
// the right one. It has to be 0. Choosing, or saying what the expense was, costs
// a tap or two.
import 'dart:convert';
import 'dart:io';

import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/receipt_option.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_matcher.dart';

typedef _Json = Map<String, dynamic>;

/// Whether an option is what the transfer turned out to be.
bool _isIt(ReceiptOption option, List<_Json> truth) => switch (option) {
      WagesOption(:final week) => truth.any((t) => t['line'] == week.line),
      // Nóminas takes any week of that person.
      PayrollOption() => truth.every((t) => t['line'] != null),
      AdvanceOption(:final party) =>
        truth.any((t) => t['employee'] == party.id),
      SupplyOption(:final supply) => truth.any((t) =>
          t['supplier'] == supply.supplier &&
          (supply.kind != ReceiptSupplyKind.purchase ||
              supply.key == 'purchase:${t['purchase']}')),
      SupplierOption(:final party) =>
        truth.any((t) => t['supplier'] == party.id),
      BillOption(:final bill) =>
        truth.any((t) => t['payee'] == bill.payee?.toLowerCase()),
      ExpenseOption(:final party, :final account) => truth.any((t) =>
          t['line'] == null &&
          t['supplier'] == null &&
          (account == null || t['account'] == account.id) &&
          (party == null ||
              party.names.any((name) => name.toLowerCase() == t['payee']))),
      RegisteredOption(:final payment) =>
        truth.any((t) => t['id'] == payment.targetId),
    };

String _kind(_Json truth) {
  if (truth['line'] != null) return 'wages';
  if (truth['employee'] != null) return 'advance';
  if (truth['supplier'] != null) return 'supplier';
  return 'expense';
}

String _verdict(ReceiptMatch match, List<_Json> truth) {
  if (match.answer == ReceiptAnswer.noted) return 'noted';
  if (truth.isEmpty) return 'nobody has said what it was';
  final isUnder = match.others.any((option) => _isIt(option, truth));
  switch (match.answer) {
    case ReceiptAnswer.one:
    case ReceiptAnswer.registered:
      return _isIt(match.chosen!, truth) ? 'right' : 'WRONG';
    case ReceiptAnswer.choose:
      if (match.options.any((option) => _isIt(option, truth))) {
        return 'the right one is in sight';
      }
      return isUnder ? 'the right one is one tap away' : 'not offered';
    case ReceiptAnswer.expense:
      if (_isIt(match.chosen!, truth)) return 'it was an expense';
      return isUnder ? 'the right one is one tap away' : 'not offered';
    case ReceiptAnswer.noted:
      return 'noted';
  }
}

void main(List<String> arguments) {
  final facts = jsonDecode(File(arguments.first).readAsStringSync()) as _Json;
  final detail = arguments.contains('detail');
  final cases = (facts['cases'] as List).cast<_Json>();
  final counts = <String, int>{};
  for (final one in cases) {
    final reading = TransferReceiptReading.fromMap(one['reading']);
    final sheet = TransferReceiptSheet.fromMap(one['sheet']);
    final truth = [...?(one['truth'] as List?)?.cast<_Json>()];
    if (reading == null || sheet == null) {
      counts.update('unreadable', (count) => count + 1, ifAbsent: () => 1);
      continue;
    }
    final match = TransferReceiptMatcher.match(reading, sheet);
    final verdict = _verdict(match, truth);
    final what = truth.map(_kind).toSet().join('+');
    counts.update(
        '${match.answer.name} · $what · $verdict', (count) => count + 1,
        ifAbsent: () => 1);
    if (!detail || verdict == 'right') continue;
    stdout.writeln('${one['id']} ${match.answer.name} · $verdict');
    stdout.writeln('  ${reading.amount} ${reading.payee} · $truth');
    stdout.writeln('  party ${match.party?.kind.name} ${match.party?.name}');
    stdout.writeln('  chosen ${match.chosen?.key}');
    stdout.writeln('  options ${match.options.map((o) => o.key).toList()}');
    stdout.writeln('  others ${match.others.map((o) => o.key).toList()}');
  }
  stdout.writeln('${cases.length} transfers');
  for (final key in counts.keys.toList()..sort()) {
    stdout.writeln('${counts[key]}  $key');
  }
}
