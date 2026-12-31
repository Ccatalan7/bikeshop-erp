import 'dart:convert';

import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';

/// Where the editor's page drags a size of a block's design
/// ([WebsiteBlockMeasure]): an edge of the element that shows it.
class MeasureHandle {
  const MeasureHandle(
    this.key, {
    required this.on,
    this.of = 'width',
    this.at = 'right',
    this.by = 0,
    this.page = false,
  });

  /// The block itself, for a handle [on] it, and what holds it.
  static const itself = ':scope';
  static const holder = ':parent';

  /// The block's field.
  final String key;

  /// The element of the block that shows it: the first that the size
  /// changes, of those the selector finds.
  final String on;

  /// What of the element it changes: its `width`, its `height`, where it
  /// starts (`left`), or the `gap` to the one beside it.
  final String of;

  /// The edge the handle is on (`inner`: the side towards the middle of
  /// what holds it), and how far past it.
  final String at;
  final double by;

  /// Whether the page's content carries the size, not the block: it changes
  /// what is around the block too.
  final bool page;

  Map<String, Object> toJson() => {
    'k': key,
    'on': on,
    'of': of,
    'at': at,
    if (by != 0) 'by': by,
    if (page) 'page': true,
  };
}

/// For the editor's draft, the handles of a block of [type] holding [data],
/// those of the sizes it has as it is drawn now
/// (`WebsiteBlockFieldSchema.appliesTo`); `null` for none.
String? blockMeasureHandles(WebsiteBlockType? type, Map<String, dynamic> data) {
  final own = {
    for (final field
        in websiteBaseBlockDefinitions[type]?.fields ?? const <Never>[])
      if (field.measure != null && field.appliesTo(data)) field.key,
  };
  final handles = [
    for (final handle in _handles[type] ?? const <MeasureHandle>[])
      if (own.contains(handle.key)) handle.toJson(),
  ];
  return handles.isEmpty ? null : jsonEncode(handles);
}

/// For the editor's draft, the handles of the site's [part]
/// (`websiteSiteMeasures`), those it has on wide and on narrow screens: the
/// page gives each the ones that show.
String sitePartHandles(WebsiteSitePart part) => jsonEncode([
  for (final handle in switch (part) {
    WebsiteSitePart.header => const [
      MeasureHandle('header_height', on: '.bar', of: 'height', at: 'bottom'),
      MeasureHandle(
        'header_height_narrow',
        on: '.bar',
        of: 'height',
        at: 'bottom',
      ),
      MeasureHandle(
        'header_logo_height',
        on: '.logo img',
        of: 'height',
        at: 'bottom',
      ),
      MeasureHandle(
        'header_logo_height_narrow',
        on: '.logo img',
        of: 'height',
        at: 'bottom',
      ),
      MeasureHandle('header_side', on: '.logo', of: 'left', at: 'left'),
      MeasureHandle('header_side_narrow', on: '.logo', of: 'left', at: 'left'),
      MeasureHandle('header_gap', on: '.menu>ul>li', of: 'gap'),
    ],
    WebsiteSitePart.footer => const [
      // Inside its edge, which is the page's end: past it there is no
      // window to press.
      MeasureHandle(
        'footer_space',
        on: '.foot-wide',
        of: 'height',
        at: 'bottom',
        by: -12,
      ),
      MeasureHandle(
        'footer_space_narrow',
        on: '.foot-narrow',
        of: 'height',
        at: 'bottom',
        by: -12,
      ),
      MeasureHandle(
        'footer_logo_height',
        on: '.foot-wide .foot-logo img',
        of: 'height',
        at: 'bottom',
      ),
      MeasureHandle(
        'footer_logo_height_narrow',
        on: '.foot-narrow>.foot-logo img',
        of: 'height',
        at: 'bottom',
      ),
      MeasureHandle('footer_width', on: '.foot-wide>.foot-rule'),
      MeasureHandle('footer_brand', on: '.foot-brand'),
      MeasureHandle('footer_column', on: '.foot-col'),
      MeasureHandle('footer_gap', on: '.foot-grid>*', of: 'gap'),
    ],
  })
    handle.toJson(),
]);

/// For the editor's draft, the handles of a [part] of a page that is not
/// made of blocks (`websitePartMeasures`).
String pagePartHandles(WebsitePagePart part) => jsonEncode([
  for (final handle in switch (part) {
    WebsitePagePart.servicesHero => const [
      MeasureHandle('heroSpace', on: '.pl-hero-in', of: 'height', at: 'bottom'),
    ],
    WebsitePagePart.servicesClosing => const [
      MeasureHandle(
        'closingSpace',
        on: '.pl-closing-in',
        of: 'height',
        at: 'bottom',
      ),
    ],
    WebsitePagePart.categoryHero => const [
      MeasureHandle(
        websiteCategoryHeroHeight,
        on: MeasureHandle.itself,
        of: 'height',
        at: 'bottom',
      ),
    ],
    WebsitePagePart.categoryGuide => const [
      MeasureHandle('guideSpace', on: '.guide-in', of: 'height', at: 'bottom'),
    ],
    WebsitePagePart.catalogList => const [
      MeasureHandle('filtersWidth', on: '.filters-panel'),
      MeasureHandle('cardGap', on: '.cards>*', of: 'gap'),
    ],
    WebsitePagePart.productBuy => const [
      MeasureHandle('photoWidth', on: '.gallery', at: 'inner'),
    ],
    WebsitePagePart.productSheet => const [
      MeasureHandle('helpWidth', on: '.help', at: 'inner'),
    ],
    WebsitePagePart.infoHeading => const [
      MeasureHandle('sideWidth', on: MeasureHandle.itself, page: true),
      MeasureHandle('sideGap', on: MeasureHandle.itself, of: 'gap', page: true),
      MeasureHandle('pageWidth', on: MeasureHandle.holder, page: true),
    ],
    WebsitePagePart.contactHeading => const [
      MeasureHandle('headWidth', on: '.page-head>div', page: true),
      MeasureHandle(
        'headBelow',
        on: MeasureHandle.itself,
        of: 'height',
        at: 'bottom',
        page: true,
      ),
    ],
    WebsitePagePart.guideHeading => const [
      MeasureHandle('columnWidth', on: '.guide-head>div', page: true),
      MeasureHandle(
        'spaceBelow',
        on: MeasureHandle.itself,
        of: 'height',
        at: 'bottom',
        page: true,
      ),
    ],
  })
    handle.toJson(),
]);

/// The column a block's content is in, at its right edge.
MeasureHandle _column(String on, {double by = 0}) =>
    MeasureHandle('contentWidth', on: on, by: by);

/// The space between a block's items, between two of them side by side.
MeasureHandle _gap(String on) => MeasureHandle('itemGap', on: on, of: 'gap');

final Map<WebsiteBlockType, List<MeasureHandle>> _handles = {
  WebsiteBlockType.products: [
    _column('.prod-in'),
    _gap('.prod-row>li,.prod-grid>li'),
    const MeasureHandle(
      'photoHeight',
      on: '.pcard-shot',
      of: 'height',
      at: 'bottom',
    ),
  ],
  WebsiteBlockType.categoryGrid: [
    _gap('.cat'),
    const MeasureHandle(
      'largeHeight',
      on: '.cat.lg',
      of: 'height',
      at: 'bottom',
    ),
    const MeasureHandle(
      'smallHeight',
      on: '.cat.sm',
      of: 'height',
      at: 'bottom',
    ),
  ],
  WebsiteBlockType.brandLogos: [_gap('.brand')],
  WebsiteBlockType.googleReviews: [
    const MeasureHandle('itemWidth', on: '.rv-card'),
    const MeasureHandle(
      'itemHeight',
      on: '.rv-card',
      of: 'height',
      at: 'bottom',
    ),
    _gap('.rv-card+.rv-card'),
  ],
  WebsiteBlockType.videoBanner: [_column('.vb-in')],
  WebsiteBlockType.features: [
    _column('.ft-in'),
    const MeasureHandle('itemWidth', on: '.ft-card'),
    _gap('.ft-card+.ft-card'),
  ],
  WebsiteBlockType.about: [
    _column('.ab-in'),
    const MeasureHandle('photoWidth', on: '.ab-media', at: 'inner'),
    const MeasureHandle(
      'photoHeight',
      on: '.ab-media',
      of: 'height',
      at: 'bottom',
    ),
  ],
  WebsiteBlockType.stats: [_column('.sec-in'), _gap('.st-m')],
  WebsiteBlockType.services: [
    _column('.sec-in'),
    const MeasureHandle('photoWidth', on: '.sv-fig', at: 'inner'),
    const MeasureHandle(
      'photoHeight',
      on: '.sv-fig img',
      of: 'height',
      at: 'bottom',
    ),
  ],
  WebsiteBlockType.pricing: [_column('.sec-in')],
  WebsiteBlockType.testimonials: [
    _column('.sec-in'),
    const MeasureHandle('sideWidth', on: '.ts-score'),
  ],
  WebsiteBlockType.gallery: [
    const MeasureHandle(
      'ribbonInset',
      on: '.rb-tx',
      of: 'left',
      at: 'left',
      by: 18,
    ),
    // Where the text's side ends and the photos start.
    const MeasureHandle(
      'ribbonTextWidth',
      on: '.rb-rail',
      of: 'left',
      at: 'left',
      by: -WebsiteRibbonLayout.fade,
    ),
    const MeasureHandle('ribbonPhotoShape', on: '.rb-c'),
    const MeasureHandle('ribbonGap', on: '.rb-c+.rb-c', of: 'gap'),
    _column('.sec-in'),
    const MeasureHandle(
      'rowHeight',
      on: '.gl-mosaic .gl-cell',
      of: 'height',
      at: 'bottom',
    ),
    const MeasureHandle(
      'photoHeight',
      on: '.gl-grid .gl-cell',
      of: 'height',
      at: 'bottom',
    ),
    _gap('.gl-cell'),
  ],
  WebsiteBlockType.team: [
    _column('.sec-in'),
    const MeasureHandle('photoSize', on: '.tm-av'),
    _gap('.tm-m'),
  ],
  WebsiteBlockType.faq: [
    _column('.sec-in'),
    const MeasureHandle('sideWidth', on: '.fq-side'),
  ],
  WebsiteBlockType.partnersBanner: [_column('.pb-in'), _gap('.pb-n')],
  WebsiteBlockType.cta: [
    _column('.ct-in', by: -32),
    const MeasureHandle('sideWidth', on: '.ct-dl', at: 'inner'),
  ],
  WebsiteBlockType.contact: [
    _column('.contact-in'),
    const MeasureHandle('sideWidth', on: '.contact-cols.two>.contact-main'),
    const MeasureHandle(
      'columnGap',
      on: '.contact-cols.two>.contact-main',
      of: 'gap',
    ),
    _gap('.contact-cards>*'),
  ],
  WebsiteBlockType.route: [
    _column('.rt-body', by: -16),
    const MeasureHandle('mapWidth', on: '.rt-map', at: 'inner'),
    const MeasureHandle('mapHeight', on: '.rt-map', of: 'height', at: 'bottom'),
  ],
  WebsiteBlockType.figure: [_column('.fg-key', by: -16)],
  WebsiteBlockType.table: [_column('.tb-in', by: -16)],
};
