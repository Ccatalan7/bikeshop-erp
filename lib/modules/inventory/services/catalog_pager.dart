import '../../../shared/services/list_pager.dart';
import '../models/catalog_page.dart';
import '../models/inventory_models.dart';

class CatalogPager extends ListPager<CatalogQuery, CatalogPage, Product> {
  CatalogPager(
      {required super.fetch,
      required super.changed,
      required super.failed,
      super.idle})
      : super(pageSize: CatalogQuery.size);

  List<Product> get components => [
        for (final page in pages) ...page.components,
      ];
  Map<String, int> get quantities => {
        for (final page in pages) ...page.quantities,
      };
}
