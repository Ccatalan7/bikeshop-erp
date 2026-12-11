import 'dart:convert';

import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_product_page_template.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

void main() {
  group('the sizes of a part', () {
    test('each is one of its own, with its design and its range', () {
      final keys = <String>{};
      final variables = <String>{};
      for (final part in WebsitePagePart.values) {
        for (final field in websitePartMeasures(part)) {
          expect(keys.add(field.key), isTrue, reason: field.key);
          expect(
            variables.add(field.measure!.variable),
            isTrue,
            reason: field.measure!.variable,
          );
          expect(field.defaultValue, inInclusiveRange(field.min!, field.max!));
        }
      }
    });

    test('carries the ones a person changed, inside their range', () {
      expect(
        websitePartMeasureVars(WebsitePagePart.catalogList, {
          'filtersWidth': 300,
          'cardGap': 900,
          'heroHeight': 400,
        }),
        ['--fl-w:300px', '--cd-x:60px'],
      );
      expect(websitePartMeasureVars(WebsitePagePart.productBuy, const {}), []);
      expect(
        websitePartMeasureVars(WebsitePagePart.productBuy, {'photoWidth': 55}),
        ['--pd-ph:55'],
      );
    });

    test('reads what is stored whatever its order, and what is not one of '
        'them is left out', () {
      final sizes = websitePartSizes({'b': 2, 'a': 1.5, 'c': 'x', 'd': null});
      expect(jsonEncode(sizes), '{"a":1.5,"b":2.0}');
      expect(websitePartSizes('x'), isEmpty);
      expect(websitePartSizesWith(sizes, 'b', null), {'a': 1.5});
      expect(websitePartSizesWith(sizes, 'c', 3), {'a': 1.5, 'b': 2, 'c': 3});
    });
  });

  group('the letters of a text', () {
    test('read what is stored whatever its order; none is no letters', () {
      final letters = websiteTextLetters({
        'heroTitle': {'fontSize': 40, 'bold': true, 'textColor': null},
        'closingText': <String, Object?>{},
        'x': 3,
      });
      expect(jsonEncode(letters), '{"heroTitle":{"bold":true,"fontSize":40}}');
      expect(websiteTextLettersWith(letters, 'heroTitle', const {}), isEmpty);
      expect(
        websiteTextLettersWith(letters, 'helpText', {'italic': true}).keys,
        ['heroTitle', 'helpText']..sort(),
      );
    });
  });

  group('a page of the catalog', () {
    WebsiteCatalogPresentation page(
      String owner, {
      WebsiteCatalogLayout layout = WebsiteCatalogLayout.grid,
      bool ownLook = false,
    }) => WebsiteCatalogPresentation(
      categoryId: owner,
      slug: 'x',
      layout: layout,
      ownLook: ownLook,
      letters: const {
        'heroTitle': {'fontSize': 40.0},
      },
      sizes: const {'filtersWidth': 300, 'heroHeight': 240},
    );

    test('keeps its letters and its sizes as it is saved and read', () {
      final root = page(
        websiteServicesCatalogPresentationId,
        layout: WebsiteCatalogLayout.priceList,
      ).normalizedForOwner();
      final read = WebsiteCatalogPresentation.fromJson(
        jsonDecode(jsonEncode(root.toJson())) as Map<String, dynamic>,
      );
      expect(read.letters, root.letters);
      expect(read.sizes, {'filtersWidth': 300, 'heroHeight': 240});
      expect(read.hasSamePersistedValue(root), isTrue);
      // One without any is stored as it was before there were.
      final bare = WebsiteCatalogPresentation(categoryId: 'c', slug: 'c');
      expect(bare.toJson().keys, isNot(contains('letters')));
      expect(bare.toJson().keys, isNot(contains('sizes')));
    });

    test('its buttons keep what they change of the design', () {
      final root =
          WebsiteCatalogPresentation.catalogRoot(WebsiteCatalogRoot.services)
              .copyWith(
                layout: WebsiteCatalogLayout.priceList,
                heroAction: const WebsiteActionValue(
                  label: ' Agendar ',
                  href: '/contacto',
                  look: WebsiteButtonLook(fill: '#FF6600', width: 240),
                ),
                closingAction: const WebsiteActionValue(
                  label: 'Escribir',
                  href: '/contacto',
                ),
              )
              .normalizedForOwner();
      final read = WebsiteCatalogPresentation.fromJson(
        jsonDecode(jsonEncode(root.toJson())) as Map<String, dynamic>,
      );
      expect(read.heroAction!.label, 'Agendar');
      expect(read.heroAction!.look!.fill, '#FF6600');
      expect(read.heroAction!.look!.width, 240);
      expect(read.hasSamePersistedValue(root), isTrue);
      expect(
        (root.toJson()['closing_action'] as Map).keys,
        isNot(contains('look')),
      );
    });

    test('a grid has no portada: its list keeps its sizes', () {
      final root = page(
        WebsiteCatalogRoot.products.presentationId,
      ).normalizedForOwner();
      expect(root.letters, isEmpty);
      expect(root.sizes['filtersWidth'], 300);
    });

    test('they are the look of a category: the template\'s, or its own', () {
      final template = page(websiteCategoryTemplatePresentationId);
      expect(template.normalizedForOwner().sizes, template.sizes);
      expect(template.normalizedForOwner().letters, template.letters);
      final category = WebsiteCatalogPresentation(categoryId: 'c', slug: 'c');
      final drawn = category.withCategoryTemplate(template);
      expect(drawn.sizes, template.sizes);
      expect(drawn.letters, template.letters);
      final own = page('c', ownLook: true).copyWith(sizes: const {});
      expect(own.withCategoryTemplate(template).sizes, isEmpty);
      expect(own.hasSameLook(template), isFalse);
    });
  });

  test('the product page keeps its letters and its sizes', () {
    const template = WebsiteProductPageTemplate(
      letters: {
        'helpTitle': {'bold': true},
      },
      sizes: {'photoWidth': 50},
    );
    final read = WebsiteProductPageTemplate.decode(template.encode());
    expect(read, template);
    expect(read.letters['helpTitle'], {'bold': true});
    expect(read.sizes, {'photoWidth': 50});
    expect(read.copyWith(sizes: const {}), isNot(read));
    expect(
      const WebsiteProductPageTemplate().toJson().keys,
      isNot(anyOf(contains('letters'), contains('sizes'))),
    );
  });
}
