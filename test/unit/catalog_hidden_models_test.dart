import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_hide_band.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_web_models.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_web_service.dart';

/// What «Ocultos con stock» and the row of «Vender en la web» read and say
/// (20261211233000): the reason codes the base keeps, the details of a
/// hidden product, and the figures after a count.
void main() {
  test('a reason is the code the base keeps', () {
    expect(CatalogHiddenReason.stockWrong.code, 'stock_wrong');
    expect(CatalogHiddenReason.notForWeb.code, 'not_for_web');
    for (final reason in CatalogHiddenReason.values) {
      expect(CatalogHiddenReason.fromCode(reason.code), reason);
    }
    expect(CatalogHiddenReason.fromCode(null), isNull);
    expect(CatalogHiddenReason.fromCode('otro'), isNull);
  });

  test('a hidden product reads its date, reason, Google and last sale', () {
    final detail = CatalogHiddenDetail.fromRow(const {
      'id': 'p8',
      'hidden_since': '2026-11-21T14:46:19Z',
      'hidden_since_exact': false,
      'reason': 'stock_wrong',
      'google_impressions_21d': 58,
      'google_clicks_21d': 3,
      'last_sale_at': null,
    });
    expect(detail.hiddenSince, isNotNull);
    expect(detail.hiddenSinceExact, isFalse);
    expect(detail.reason, CatalogHiddenReason.stockWrong);
    expect(detail.googleImpressions21d, 58);
    expect(detail.googleClicks21d, 3);
    expect(detail.lastSaleAt, isNull);
  });

  test('a count carries the stock that was seen', () {
    const count = CatalogStockCount(productId: 'p1', seen: 3, count: 0);
    expect(count.delta, -3);
    expect(count.toJson(), {'product_id': 'p1', 'seen': 3, 'count': 0});
  });

  test('a count says what it does in figures', () {
    expect(catalogCountOutcome(-1, 0),
        '−1 u · Regularización por conteo · Queda Agotado · sigue en Google');
    expect(catalogCountOutcome(2, 5),
        '+2 u · Regularización por conteo · Queda con 5 · sigue a la venta');
    expect(catalogCountOutcome(0, 3), 'Sin diferencia · sigue a la venta');
  });

  test('the message after a count is labels and figures', () {
    final result = CatalogStockCorrectionResult.fromJson(const {
      'adjusted': 38,
      'unchanged': 1,
      'units_out': 49,
      'units_in': 0,
      'moved': ['p2', 'p3'],
      'not_counted': [],
      'shown': 0,
      'show_skipped_consumables': 0,
      'show_skipped_inactive': 0,
      'show_skipped_untaxed': 0,
    });
    expect(result.describe(),
        '38 conteos · −49 u · 1 sin diferencia · 2 con stock nuevo: no se corrigieron');

    final shown = CatalogStockCorrectionResult.fromJson(const {
      'adjusted': 1,
      'units_out': 1,
      'shown': 1,
    });
    expect(shown.describe(), '1 conteo · −1 u · 1 a la venta');
  });

  test('a short date drops the year only in the current one', () {
    final today = DateTime(2026, 12, 11);
    expect(catalogShortDate(DateTime(2026, 11, 21), today: today), '21 nov');
    expect(catalogShortDate(DateTime(2025, 11, 26), today: today),
        '26 nov 2025');
    expect(catalogShortDate(DateTime(2026, 1, 9), today: today), '9 ene');
  });
}
