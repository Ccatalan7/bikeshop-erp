import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';

void main() {
  // The owner, choosing the ribbon (2026-12-02): «que los posts de
  // Instagram cubran la altura completa del bloque».
  test('each photo is a story\'s shape, as tall as the ribbon', () {
    for (final layout in WebsiteRibbonLayout.all) {
      expect(layout.photoWidth / layout.height, closeTo(9 / 16, 1e-9));
      expect(layout.pitch, layout.photoWidth + layout.gap);
    }
    expect(WebsiteRibbonLayout.desktop.height, 620);
    expect(WebsiteRibbonLayout.desktop.photoWidth, closeTo(348.75, 1e-9));
  });

  test('beside the text, the photos start past it and fade under it', () {
    for (final layout in [
      WebsiteRibbonLayout.tablet,
      WebsiteRibbonLayout.desktop,
    ]) {
      final textEnd = layout.textLeft + layout.textWidth;
      expect(layout.fadeFrom, greaterThan(textEnd));
      expect(layout.stripStart, greaterThan(layout.fadeFrom));
    }
    expect(WebsiteRibbonLayout.desktop.fadeFrom, 512);
    expect(WebsiteRibbonLayout.desktop.stripStart, 600);
  });

  // The owner, on the phone with the title, text and button stacked over
  // the photos: «compacta mucho más la parte azul».
  test('on the phone the photos fill the block under one line', () {
    const phone = WebsiteRibbonLayout.phone;
    expect(phone.stacked, isTrue);
    expect(WebsiteRibbonLayout.phoneHeaderHeight, lessThan(phone.height * 0.2));
    expect(
      WebsiteRibbonLayout.iconButton,
      greaterThanOrEqualTo(44),
      reason: 'a touch target',
    );
  });

  test('a width picks its layout; a wide screen centers the text', () {
    expect(WebsiteRibbonLayout.forWidth(390).band, WebsiteRibbonBand.phone);
    expect(WebsiteRibbonLayout.forWidth(599).band, WebsiteRibbonBand.phone);
    expect(WebsiteRibbonLayout.forWidth(600).band, WebsiteRibbonBand.tablet);
    expect(WebsiteRibbonLayout.forWidth(1199).band, WebsiteRibbonBand.tablet);
    expect(WebsiteRibbonLayout.forWidth(1440).band, WebsiteRibbonBand.desktop);
    expect(WebsiteRibbonLayout.desktop.textLeftFor(1440), 120);
    expect(WebsiteRibbonLayout.desktop.textLeftFor(1920), 360);
    expect(WebsiteRibbonLayout.tablet.textLeftFor(800), 40);
    expect(WebsiteRibbonLayout.phone.textLeftFor(390), 16);
  });

  test('the gallery offers the ribbon, with the collage\'s controls', () {
    final gallery = websiteBaseBlockDefinitions[WebsiteBlockType.gallery]!;
    final layout = gallery.fields.firstWhere((field) => field.key == 'layout');
    expect(
      layout.options.map((option) => option.value),
      containsAll(['collage', 'ribbon']),
    );
    expect(
      layout.options.firstWhere((option) => option.value == 'ribbon').label,
      'Cinta',
    );
    expect(websiteGalleryIsRibbon(const {'layout': 'ribbon'}), isTrue);
    expect(websiteGalleryIsRibbon(const {'layout': 'collage'}), isFalse);
    expect(websiteGalleryIsInstagramWall(const {'layout': 'ribbon'}), isTrue);
    expect(websiteGalleryIsInstagramWall(const {'layout': 'collage'}), isTrue);
    expect(websiteGalleryIsInstagramWall(const {'layout': 'masonry'}), isFalse);
  });
}
