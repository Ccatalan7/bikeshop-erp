import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Detect both inline folding and queries prepared on a preceding line.
// Include nullable fields and split lines. A literal such as contains('paid')
// is a business rule, not something typed into a list.
final _comparison = RegExp(
  r'\.toLowerCase\(\)\s*\??\.contains\(\s*(?=[A-Za-z_])'
  r'|\.contains\(\s*_?(?:q|[a-zA-Z_]*(?:[qQ]uery|[tT]erm|[sS]earch|[nN]eedle|[kK]eyword)'
  r'(?:Text|Term|Lower|LowerCase|String|Value)?|lower|lowered|folded|filter|pattern|'
  r'textFilter|filterText|searchController|input|userInput|keyWord|typed|searchWord|token)'
  r'\b(?=\s*(?:\)|\.(?:toLowerCase|trim|text)\b))',
);

// Reviewed, non-list comparisons only. Keep separate budgets per file so
// deleting one cannot fund a new raw filter elsewhere. Ratchet down on removal.
const _remaining = <String, int>{
  // Debug controls, identity matching, document parsing and state codes.
  'dev/agent_input.dart': 4,
  'modules/accounting/bank_reconciliation/services/bank_counterparty_identity.dart':
      6,
  'modules/accounting/bank_reconciliation/services/bank_reconciliation_third_party.dart':
      1,
  'modules/ai_assistant/models/assistant_formula.dart': 3,
  'modules/ai_assistant/services/ai_service.dart': 9,
  'modules/ai_assistant/widgets/ai_assistant_action_cards.dart': 1,
  'modules/bikeshop/widgets/bike_record_panel.dart': 1,
  'modules/inventory/pages/product_duplicates_page.dart': 1,
  'modules/inventory/services/product_identity/product_identity_extractor.dart':
      3,
  'modules/purchases/services/supply_need_effective_criteria.dart': 2,
  'modules/website/models/online_order_shipment.dart': 1,
  'shared/services/error_reporting_service.dart': 1,
  'shared/services/supplier_need_portal_search.dart': 2,
  'shared/services/supplier_portal_headless_runner.dart': 1,
  'shared/services/supplier_store_browser_reading.dart': 2,
  'shared/widgets/quick_access_expense_rail.dart': 3,
  // Ranking by prefix, search grammar and URL completion.
  'modules/inventory/services/bulk_product_edit_service.dart': 1,
  'modules/mail/services/mail_recipient_directory.dart': 1,
  'shared/services/global_search/global_search_commands.dart': 2,
  'shared/services/global_search/global_search_query.dart': 1,
  'shared/utils/bike_finder_search.dart': 1,
  'shared/utils/browser_omnibox.dart': 3,
};

void main() {
  test('detects raw local text filters, including preprocessed queries', () {
    expect(_comparison.allMatches('''
        name?.toLowerCase()
            .contains(
              _searchQuery.toLowerCase())
        name.contains(loweredQuery)
        label.contains(searchController.text)
        status.contains('paid')
        query.matches([name])
    '''), hasLength(3));
  });

  test('local filters use RowSearch and raw comparisons only decrease', () {
    final actual = <String, int>{};
    for (final file in Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      // Flutter's default DropdownMenu filter is itself a raw contains().
      if (source.contains('enableFilter:')) {
        final menus =
            RegExp(r'enableFilter:(?!\s*false\b)').allMatches(source).length;
        for (final callback in ['filterDropdownRows', 'highlightDropdownRow']) {
          expect(callback.allMatches(source).length, menus,
              reason: '${file.path} · $callback');
        }
      }
      final count = _comparison.allMatches(source).length;
      if (count == 0) continue;
      final path =
          file.path.substring(4).replaceAll(Platform.pathSeparator, '/');
      actual[path] = count;
      expect(count, lessThanOrEqualTo(_remaining[path] ?? 0),
          reason: '$path: usa RowSearch para filtrar por texto.');
    }
    expect(actual, equals(_remaining),
        reason: 'Baja los conteos eliminados de la lista de excepciones.');
  });
}
