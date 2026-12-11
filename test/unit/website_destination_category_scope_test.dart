import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_catalog_query.dart';
import 'package:vinabike_erp/modules/website/services/website_destination_audit_service.dart';

void main() {
  test('a category counts its own products apart from those inside it', () {
    // As `catalog_category_counts_v1` answers them.
    final counts = WebsiteCategoryProductCounts.fromRows(const [
      {'category_id': 'transmission', 'selling': 6, 'selling_direct': 1},
      {'category_id': 'chains', 'selling': 5, 'selling_direct': 2},
      {'category_id': 'motors', 'selling': null, 'selling_direct': null},
    ]);

    expect(counts.countFor('chains', WebsiteCatalogCategoryScope.direct), 2);
    expect(counts.countFor('chains', WebsiteCatalogCategoryScope.subtree), 5);
    expect(
      counts.countFor('transmission', WebsiteCatalogCategoryScope.subtree),
      6,
    );
    expect(counts.countFor('motors', WebsiteCatalogCategoryScope.subtree), 0);
    expect(counts.countFor('retired', WebsiteCatalogCategoryScope.direct), 0);
  });
}
