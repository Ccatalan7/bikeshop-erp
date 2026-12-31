import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/website/models/website_block_registry.dart';
import 'package:vinabike_erp/modules/website/models/website_block_type.dart';

void main() {
  group('WebsiteProductsBlockContract selection compatibility', () {
    test('merges canonical then legacy IDs without loss or duplicates', () {
      final contract = WebsiteProductsBlockContract.fromData(
        const <String, dynamic>{
          'productIds': <Object?>['a', 42, ' a ', '', null],
          'selectedProducts': <Object?>['legacy', '42', 'b', 'legacy'],
        },
      );

      expect(contract.productIds, <String>['a', '42', 'legacy', 'b']);
      expect(contract.selectionFingerprint, 'a\u001f42\u001flegacy\u001fb');
    });

    test('reads documents from either generation', () {
      expect(
        WebsiteProductsBlockContract.fromData(
          const <String, dynamic>{
            'productIds': <String>['new']
          },
        ).productIds,
        <String>['new'],
      );
      expect(
        WebsiteProductsBlockContract.fromData(
          const <String, dynamic>{
            'selectedProducts': <int>[7, 9]
          },
        ).productIds,
        <String>['7', '9'],
      );
    });

    test('one selection command writes identical normalized generations', () {
      final update = WebsiteProductsBlockContract.selectionWrite(
        const <Object?>['first', ' first ', 2, null, ''],
      );

      expect(update.keys.toSet(), <String>{'productIds', 'selectedProducts'});
      expect(update['productIds'], <String>['first', '2']);
      expect(update['selectedProducts'], <String>['first', '2']);

      final reloaded = WebsiteProductsBlockContract.fromData(
        Map<String, dynamic>.from(
          jsonDecode(jsonEncode(update)) as Map,
        ),
      );
      expect(reloaded.productIds, <String>['first', '2']);
    });
  });

  group('WebsiteProductsBlockContract persisted defaults', () {
    test('new blocks use the canonical key and no ghost showStock', () {
      final defaults = WebsiteBlockRegistry.definitionFor(
        WebsiteBlockType.products,
      ).defaultData;

      expect(defaults['productIds'], isA<List<String>>());
      expect(defaults.containsKey('selectedProducts'), isFalse);
      expect(defaults.containsKey('showStock'), isFalse);
      expect(defaults, containsPair('showPrice', true));
      expect(defaults, containsPair('showSku', false));
      expect(defaults, containsPair('showBrand', false));
    });

    test('normalizes invalid enum and numeric payloads defensively', () {
      final contract = WebsiteProductsBlockContract.fromData(
        const <String, dynamic>{
          'productSource': 'unknown',
          'layout': 'stack',
          'itemsPerRow': 99,
          'maxProducts': '1',
          'showPrice': 'false',
        },
      );

      expect(contract.productSource, 'featured');
      expect(contract.layout, 'grid');
      expect(contract.itemsPerRow, 4);
      expect(contract.maxProducts, 4);
      expect(contract.showPrice, isTrue);
    });

    test('a block shows at most the limit a page reads ahead for it', () {
      // The home reads that many featured products for all its blocks; a
      // block of more would be cut to what was read.
      expect(
        WebsiteProductsBlockContract.fromData(const {
          'maxProducts': 99,
        }).maxProducts,
        WebsiteProductsBlockContract.maxProductsLimit,
      );
    });
  });

  // Chosen by the size on the visitor's tyre, and the list layout (guide
  // «Medidas de neumáticos», 2026-12-31).
  group('WebsiteProductsBlockContract by size', () {
    const byCategory = {
      'productSource': 'category',
      'categoryId': 'camaras',
      'bySize': true,
    };

    test('only a category can be chosen by size', () {
      expect(
        WebsiteProductsBlockContract.fromData(byCategory).choosesSize,
        isTrue,
      );
      for (final other in <Map<String, Object?>>[
        {'productSource': 'featured'},
        {'categoryId': '  '},
        {'bySize': 'true'},
        {
          'tabs': [
            {'id': 'a', 'productSource': 'trending'},
            {'id': 'b', 'productSource': 'newest'},
          ],
        },
      ]) {
        expect(
          WebsiteProductsBlockContract.fromData({...byCategory, ...other})
              .choosesSize,
          isFalse,
          reason: '$other',
        );
      }
    });

    test('it opens with the size written, or the most common one', () {
      String opening(Object? shown) => WebsiteProductsBlockContract.fromData(
            {...byCategory, 'sizeShown': shown},
          ).openingSize.label;
      expect(opening('26x2.10'), '26 x 2.10');
      expect(opening('algo que no es'), '29 x 2.25');
      expect(opening(null), WebsiteProductsBlockContract.defaultSize);
    });

    test('a list is a layout; an unknown one is a grid', () {
      String layout(Object? raw) =>
          WebsiteProductsBlockContract.fromData({'layout': raw}).layout;
      expect(layout('list'), 'list');
      expect(layout('carousel'), 'carousel');
      expect(layout('mosaico'), 'grid');
    });
  });

  // «Lo más visto», tabs, shuffle and autoplay (owner, 2026-11-30).
  group('WebsiteProductsBlockContract showcase', () {
    test('trending is a source; an old block keeps one list, still', () {
      final contract = WebsiteProductsBlockContract.fromData(
        const {'productSource': 'trending', 'categoryId': 'bicis'},
      );
      expect(contract.productSource, 'trending');
      expect(contract.hasTabs, isFalse);
      expect(contract.rotate, isFalse);
      expect(contract.autoplay, isFalse);
      expect(contract.shownLists, hasLength(1));
      expect(contract.shownLists.single.productSource, 'trending');
      expect(contract.shownLists.single.categoryId, 'bicis');
    });

    test(
        'two or more tabs are its lists, at most four, each id once, '
        'none of an unknown source', () {
      final contract = WebsiteProductsBlockContract.fromData(const {
        'productSource': 'manual',
        'rotate': true,
        'autoplay': true,
        'tabs': [
          {'id': 'a', 'label': '', 'productSource': 'trending'},
          {'id': 'a', 'label': 'Repetida', 'productSource': 'newest'},
          {'id': 'b', 'label': 'Lo nuevo', 'productSource': 'newest'},
          {'id': 'c', 'productSource': 'manual'},
          {'id': 'd', 'productSource': 'category', 'categoryId': ' x '},
          {'id': 'e', 'productSource': 'featured'},
          {'id': 'f', 'productSource': 'trending'},
          'not a tab',
        ],
      });
      expect(contract.hasTabs, isTrue);
      expect(contract.rotate, isTrue);
      expect(contract.autoplay, isTrue);
      expect(
        [for (final tab in contract.shownLists) tab.id],
        ['a', 'b', 'd', 'e'],
      );
      expect(contract.shownLists.first.shownLabel, 'Lo más visto');
      expect(contract.shownLists[1].shownLabel, 'Lo nuevo');
      expect(contract.shownLists[2].categoryId, 'x');
    });

    test('a tab writes back what it reads', () {
      const tab = WebsiteProductsTab(
        id: 'lista-1',
        label: 'Bicicletas',
        productSource: 'trending',
        categoryId: 'bicis',
      );
      final again = WebsiteProductsTab.fromData(
        jsonDecode(jsonEncode(tab.toJson())) as Map,
      )!;
      expect(again.toJson(), tab.toJson());
      expect(
        tab.copyWith(productSource: 'newest', clearCategory: true).toJson(),
        {'id': 'lista-1', 'label': 'Bicicletas', 'productSource': 'newest'},
      );
    });
  });
}
