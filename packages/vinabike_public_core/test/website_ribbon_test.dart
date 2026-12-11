import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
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

  test('the text is in the middle of its side, the rest is the photos\'', () {
    for (final layout in [
      WebsiteRibbonLayout.tablet,
      WebsiteRibbonLayout.desktop,
    ]) {
      for (final width in [640.0, 1228.0, 1775.0, 2560.0]) {
        final margin = layout.marginFor(width);
        expect(margin, inInclusiveRange(32, 80));
        expect(layout.panelFor(width), layout.textWidth + margin * 2);
        expect(layout.panelFor(width), greaterThan(WebsiteRibbonLayout.fade));
      }
    }
    expect(WebsiteRibbonLayout.desktop.panelFor(1775), 340 + 160);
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

  test('a width picks its layout and the space around its text', () {
    expect(WebsiteRibbonLayout.forWidth(390).band, WebsiteRibbonBand.phone);
    expect(WebsiteRibbonLayout.forWidth(599).band, WebsiteRibbonBand.phone);
    expect(WebsiteRibbonLayout.forWidth(600).band, WebsiteRibbonBand.tablet);
    expect(WebsiteRibbonLayout.forWidth(1199).band, WebsiteRibbonBand.tablet);
    expect(WebsiteRibbonLayout.forWidth(1440).band, WebsiteRibbonBand.desktop);
    expect(WebsiteRibbonLayout.desktop.marginFor(1440), 72);
    expect(WebsiteRibbonLayout.tablet.marginFor(800), 40);
    expect(WebsiteRibbonLayout.phone.marginFor(390), 16);
  });

  // The owner, 2026-12-10: «debería también ajustar el ancho del bloque azul
  // para darle más espacio a las imágenes».
  test('a shorter ribbon is the same composition, smaller', () {
    const desktop = WebsiteRibbonLayout.desktop;
    final short = desktop.scaled(0.66);
    expect(short.height, closeTo(620 * 0.66, 1e-9));
    expect(short.titleSize, closeTo(64 * 0.66, 1e-9));
    expect(desktop.scaled(0.8).textWidth, closeTo(340 * 0.8, 1e-9));
    expect(short.panelFor(1228), lessThan(desktop.panelFor(1228) * 0.8));
    expect(desktop.scaled(0.3).textWidth, WebsiteRibbonLayout.minTextWidth);
    expect(WebsiteRibbonLayout.phone.scaled(0.5).noteSize, 13);
  });

  test('its sizes are the operator\'s to change', () {
    const desktop = WebsiteRibbonLayout.desktop;
    expect(identical(desktop.withSizes(const {}), desktop), isTrue);
    final own = desktop.withSizes(const {
      'ribbonTextWidth': 500,
      'ribbonInset': 20,
      'ribbonPhotoShape': 100,
      'ribbonGap': 4,
    });
    expect(own.textWidth, 500);
    expect(own.marginFor(1920), 20);
    expect(own.panelFor(1920), 540);
    expect(own.photoWidth, own.height);
    expect(own.pitch, own.height + 4);
    // On the phone the text is one line over the photos.
    final phone = WebsiteRibbonLayout.phone.withSizes(const {
      'ribbonTextWidth': 500,
      'ribbonInset': 200,
    });
    expect(phone.marginFor(390), 16);
  });

  test('each size of the ribbon is a size of the block, as a ribbon', () {
    final gallery = websiteBaseBlockDefinitions[WebsiteBlockType.gallery]!;
    const ribbon = [
      'ribbonTextWidth',
      'ribbonInset',
      'ribbonPhotoShape',
      'ribbonGap',
      'ribbonSpeed',
    ];
    expect(
      [
        for (final field in gallery.fields)
          if (field.measure != null &&
              field.appliesTo(const {'layout': 'ribbon'}))
            field.key,
      ],
      ribbon,
    );
    for (final key in ribbon) {
      final field = gallery.fields.firstWhere((field) => field.key == key);
      expect(field.appliesTo(const {'layout': 'masonry'}), isFalse);
    }
    expect(
      websiteBlockMeasureVars(gallery.fields, const {
        'layout': 'ribbon',
        'ribbonTextWidth': 9000,
        'ribbonSpeed': 8,
      }),
      ['--m-text:900px', '--m-speed:8s'],
    );
    expect(
      websiteBlockMeasureVars(gallery.fields, const {
        'layout': 'masonry',
        'ribbonTextWidth': 500,
      }),
      isEmpty,
    );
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
