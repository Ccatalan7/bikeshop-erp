import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_responsive_authoring.dart';

/// The sizes of a block's design a person changes (owner, 2026-12-10: «toda
/// implementación, recuadro o elemento del sitio debe ser ajustable»).
void main() {
  test('every block that draws items or a column lets them be sized', () {
    for (final type in [
      WebsiteBlockType.products,
      WebsiteBlockType.categoryGrid,
      WebsiteBlockType.brandLogos,
      WebsiteBlockType.googleReviews,
      WebsiteBlockType.videoBanner,
      WebsiteBlockType.features,
      WebsiteBlockType.about,
      WebsiteBlockType.stats,
      WebsiteBlockType.services,
      WebsiteBlockType.pricing,
      WebsiteBlockType.testimonials,
      WebsiteBlockType.gallery,
      WebsiteBlockType.team,
      WebsiteBlockType.faq,
      WebsiteBlockType.partnersBanner,
      WebsiteBlockType.cta,
      WebsiteBlockType.contact,
      WebsiteBlockType.route,
    ]) {
      expect(websiteBlockDesignMeasures(type), isNotEmpty, reason: type.name);
    }
  });

  test('a size is a field of its block, changed per device', () {
    for (final type in WebsiteBlockType.values) {
      final own = websiteBaseBlockDefinitions[type]?.fields ?? const [];
      for (final field in websiteBlockDesignMeasures(type)) {
        expect(own, contains(field), reason: '${type.name}.${field.key}');
        expect(
          field.responsivePolicy,
          WebsiteResponsivePropertyPolicy.responsiveOptional,
        );
        // The design's value is one the panel can show.
        expect(field.defaultValue, isA<num>());
        expect(
          field.defaultValue as num,
          inInclusiveRange(field.min!, field.max!),
          reason: '${type.name}.${field.key}',
        );
      }
      expect(
        own.map((field) => field.key).toSet().length,
        own.length,
        reason: 'two fields of ${type.name} share a key',
      );
    }
  });

  test('two sizes drawn at once never share a property of the page', () {
    for (final type in WebsiteBlockType.values) {
      final sizes = websiteBlockDesignMeasures(type);
      final layouts = {
        '',
        for (final size in sizes) ...?size.appliesWhen?.values,
      };
      for (final layout in layouts) {
        final variables = [
          for (final size in sizes)
            if (size.appliesTo({'layout': layout})) size.measure!.variable,
        ];
        expect(
          variables.toSet().length,
          variables.length,
          reason: '${type.name} «$layout»: $variables',
        );
      }
    }
  });

  test('a block carries the sizes its operator changed, inside their range', () {
    final products = websiteBaseBlockDefinitions[WebsiteBlockType.products]!;
    expect(websiteBlockMeasureVars(products.fields, const {}), isEmpty);
    expect(
      websiteBlockMeasureVars(products.fields, const {
        'contentWidth': 900,
        'itemGap': 500,
        'photoHeight': '125',
      }),
      ['--m-col:900px', '--m-gap:80px', '--m-shape:125'],
    );
    final about = websiteBaseBlockDefinitions[WebsiteBlockType.about]!;
    expect(
      websiteBlockMeasureVars(about.fields, const {'photoWidth': 40}),
      ['--m-side:40%'],
    );
  });

  test('a number is read with its unit', () {
    expect(const WebsiteBlockMeasure('--m-col').shownUnit, 'px');
    expect(const WebsiteBlockMeasure('--m-side', unit: '%').shownUnit, '%');
    expect(const WebsiteBlockMeasure('--m-shape', unit: '').shownUnit, '%');
    expect(const WebsiteBlockMeasure('--m-speed', unit: 's').shownUnit, 's');
  });
}
