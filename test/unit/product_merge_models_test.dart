import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_cost_card.dart';
import 'package:vinabike_erp/modules/inventory/models/product_duplicate_group.dart';

/// Lo que la app lee de `product_duplicate_groups_v1`, `unmerge_products_v1`
/// y `product_cost_card_v1` (20261212000000…20261212003000).
void main() {
  Map<String, dynamic> member(
    String id,
    String sku, {
    String? mergedInto,
    num stock = 0,
    num? price,
  }) =>
      {
        'id': id,
        'sku': sku,
        'name': 'Ficha $sku',
        'stock': stock,
        'price': price,
        'merged_into_product_id': mergedInto,
        'sold_units': 1,
      };

  group('ProductDuplicateGroups', () {
    test('un grupo unido sabe cuál quedó y cuáles se pueden separar', () {
      final data = ProductDuplicateGroups.fromJson({
        'counts': {'sure': 0, 'review': 1, 'merged': 1, 'dismissed': 2},
        'groups': [
          {
            'id': 'g-merged',
            'confidence': 'sure',
            'status': 'merged',
            'merge_id': 'm-1',
            'products': [
              member('keep', 'S61433', stock: 5, price: 18000),
              member('a', '23309', mergedInto: 'keep', price: 19990),
              member('b', 'NNV33', mergedInto: 'keep'),
            ],
          },
          {
            'id': 'g-review',
            'confidence': 'review',
            'status': 'pending',
            'missing': 'Color de 19007',
            'products': [member('x', '4715575890579'), member('y', '19007')],
          },
        ],
      });

      expect(data.pending, 1);
      expect(data.dismissed, 2);
      final merged = data.groups.first;
      expect(merged.mergeId, 'm-1');
      expect(merged.canSeparate, isTrue);
      expect(merged.keptProduct?.sku, 'S61433');
      expect(merged.merged.map((p) => p.sku), ['23309', 'NNV33']);
      expect(merged.live.map((p) => p.sku), ['S61433']);
      expect(merged.priceRange, (min: 18000.0, max: 19990.0));

      final review = data.groups.last;
      expect(review.sure, isFalse);
      expect(review.missing, 'Color de 19007');
      expect(review.canSeparate, isFalse);
    });

    test('un grupo unido sin unión anotada no ofrece separar', () {
      final group = ProductDuplicateGroup.fromJson({
        'id': 'g',
        'confidence': 'sure',
        'status': 'merged',
        'products': [member('keep', 'A'), member('b', 'B', mergedInto: 'keep')],
      });
      expect(group.mergeId, isNull);
      expect(group.canSeparate, isFalse);
    });
  });

  group('ProductUnmergeResult', () {
    test('suma lo que volvió y dice si quedaron descartadas', () {
      final result = ProductUnmergeResult.fromJson({
        'member_ids': ['a', 'b'],
        'decision': 'dismiss',
        'survivor_stock': 0,
        'stock_moved': [
          {'product_id': 'a', 'quantity': 3},
          {'product_id': 'b', 'quantity': -1},
        ],
      });
      expect(result.memberCount, 2);
      expect(result.unitsBack, 2);
      expect(result.dismissed, isTrue);

      final review = ProductUnmergeResult.fromJson({
        'member_ids': ['a'],
        'decision': 'review',
        'stock_moved': [],
      });
      expect(review.dismissed, isFalse);
      expect(review.unitsBack, 0);
    });
  });

  group('ProductCostCard', () {
    ProductCostCard card() => ProductCostCard.fromJson({
          'product_id': 'p',
          'requested_product_id': 'p',
          'sku': 'PO02664033168',
          'name': 'Motor sellado VP-BC73',
          'tracked': true,
          'average_cost': 7520,
          'ledger_stock': 2,
          'stock': 3,
          'price': 14990,
          'tax_rate': 19,
          'alternate_codes': ['15125', ' ', null],
          'supplier_codes': 2,
          'opening': {'unit_cost': 7000, 'source': 'product_cost'},
          'rows': [
            {
              'movement_id': 'm1',
              'seq': 1,
              'occurred_at': '2026-10-01T12:00:00Z',
              'movement_type': 'purchase_invoice',
              'direction': 'in',
              'quantity': 2,
              'unit_cost': 7520,
              'cost_source': 'purchase',
              'average_cost_after': 7520,
              'stock_after': 2,
              'value_after': 15040,
              'document_number': 'FC-100',
            },
            {
              'movement_id': 'm2',
              'seq': 2,
              'occurred_at': '2026-11-01T12:00:00Z',
              'movement_type': 'count_gain',
              'direction': 'in',
              'quantity': 1,
              'unit_cost': 7520,
              'cost_source': 'average',
              'average_cost_after': 7520,
              'stock_after': 3,
              'value_after': 22560,
              'reference': 'AJ-0042',
            },
          ],
        });

    test('lee cifras, códigos y nombres de movimiento como en el taller', () {
      final value = card();
      expect(value.alternateCodes, ['15125']);
      expect(value.supplierCodes, 2);
      expect(value.openingCost, 7000);
      expect(value.purchases.single.label, 'Compra FC-100');
      expect(value.rows.last.label, 'Conteo AJ-0042');
      expect(value.rows.last.signedQuantity, 1);
      expect(value.stockDiffers, isTrue);
      expect(value.netPrice, closeTo(12596.6, 0.1));
      expect(value.marginRatio, closeTo((12596.6 - 7520) / 12596.6, 0.001));
    });
  });
}
