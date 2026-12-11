import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_content_scale.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';

/// The size of a block's content (owner, 2026-12-10: «¿por qué el contenido
/// no se adapta a la nueva altura?»).
void main() {
  test('a block composed at a height, a line and the footer have no size', () {
    for (final type in [
      WebsiteBlockType.carousel,
      WebsiteBlockType.canvas,
      WebsiteBlockType.divider,
      WebsiteBlockType.footer,
    ]) {
      expect(WebsiteBlockContentScale.appliesTo(type, const {}), isFalse);
      expect(
        WebsiteBlockContentScale.resolve(type, const {'contentScale': 1.5}),
        1,
      );
    }
    expect(
      WebsiteBlockContentScale.appliesTo(WebsiteBlockType.gallery, const {
        'layout': 'collage',
      }),
      isFalse,
    );
  });

  test('the words of a hero and a video go with its height', () {
    for (final type in [WebsiteBlockType.hero, WebsiteBlockType.videoBanner]) {
      expect(WebsiteBlockContentScale.goesWithHeight(type), isTrue);
      expect(WebsiteBlockContentScale.appliesTo(type, const {}), isTrue);
      // The block keeps its height: only its words are enlarged.
      expect(WebsiteBlockContentScale.magnifies(type, const {}), isFalse);
      expect(
        WebsiteBlockContentScale.resolve(type, const {'contentScale': 1.3}),
        1.3,
      );
    }
    expect(
      WebsiteBlockContentScale.goesWithHeight(WebsiteBlockType.products),
      isFalse,
    );
  });

  test('every other block has one, enlarged as a whole but the ribbon', () {
    for (final type in [
      WebsiteBlockType.products,
      WebsiteBlockType.categoryGrid,
      WebsiteBlockType.brandLogos,
      WebsiteBlockType.googleReviews,
      WebsiteBlockType.text,
      WebsiteBlockType.button,
      WebsiteBlockType.faq,
      WebsiteBlockType.cta,
      WebsiteBlockType.services,
    ]) {
      expect(WebsiteBlockContentScale.magnifies(type, const {}), isTrue);
    }
    const ribbon = {'layout': 'ribbon'};
    expect(
      WebsiteBlockContentScale.appliesTo(WebsiteBlockType.gallery, ribbon),
      isTrue,
    );
    expect(
      WebsiteBlockContentScale.magnifies(WebsiteBlockType.gallery, ribbon),
      isFalse,
    );
  });

  test('a size is read inside its limits, with two decimals', () {
    double of(Object? raw) => WebsiteBlockContentScale.resolve(
      WebsiteBlockType.products,
      {'contentScale': raw},
    );
    expect(of(null), 1);
    expect(of('1.234'), 1.23);
    expect(of(0.1), 0.5);
    expect(of(9), 2);
    expect(of(double.nan), 1);
    expect(of(-1), 1);
    expect(
      WebsiteBlockContentScale.resolve(WebsiteBlockType.gallery, const {
        'layout': 'ribbon',
        'contentScale': 0.5,
      }),
      0.6,
    );
  });

  test('a text keeps the width of its box inside its limits', () {
    double? of(Object? raw) =>
        WebsiteTextFormattingKeys.boxWidthOf({'boxWidth': raw});
    expect(of(null), isNull);
    expect(of(320), 320);
    expect(of(10), WebsiteTextFormattingKeys.boxWidthMin);
    expect(of(9000), WebsiteTextFormattingKeys.boxWidthMax);
  });
}
