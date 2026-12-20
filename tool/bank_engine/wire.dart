import 'dart:convert';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_autopilot_questions.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_reader.dart';

String readStatement(String input) {
  try {
    return jsonEncode(BankStatementReader.readStatement(jsonDecode(input)));
  } catch (_) {
    return '{"ok":false,"reason":"invalid_input"}';
  }
}

String decide(String input) {
  try {
    return jsonEncode(BankAutopilotQuestions.decide(jsonDecode(input)));
  } catch (_) {
    return '{"error":"invalid_facts"}';
  }
}
