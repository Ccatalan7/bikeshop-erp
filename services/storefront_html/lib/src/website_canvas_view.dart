import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_canvas_responsive_document.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';
import 'package:vinabike_public_core/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'block_composition.dart';
import 'block_product_picks.dart';
import 'css_values.dart';
import 'material_icons.dart';
import 'product_card.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';
import 'website_products_view.dart';

/// The width a canvas document's coordinates are written in when it does
/// not say (`CanvasBlock._kReferenceWidth`).
const canvasReferenceWidth = 1200.0;

/// The layer kinds [CanvasLayersView] draws: all of `CanvasBlock`'s, the
/// products the page reads with it ([canvasDocumentPicks]).
bool canvasLayerIsCovered(Map<String, dynamic> layer) =>
    WebsiteCanvasLayerKind.fromRaw(layer['type']) !=
    WebsiteCanvasLayerKind.unknown;

/// Whether [layer] is the ground of a composition designed [width] by
/// [height]: a picture that covers its box or a shape, as tall as the
/// design, that spans its whole width or lies beside it (the wings a wider
/// screen shows). A ground keeps covering what the composition is drawn in
/// when the rest of it is fitted in a shorter height.
bool canvasLayerIsGround(
  Map<String, dynamic> layer, {
  required double width,
  required double height,
}) {
  final kind = WebsiteCanvasLayerKind.fromRaw(layer['type']);
  final covers =
      kind == WebsiteCanvasLayerKind.shape ||
      (kind == WebsiteCanvasLayerKind.image && layer['fit'] != 'contain');
  if (!covers || (numberValue(layer['rotation']) ?? 0) != 0) return false;
  final x = numberValue(layer['x']) ?? 20;
  final y = numberValue(layer['y']) ?? 20;
  final w = numberValue(layer['w']) ?? 240;
  final h = numberValue(layer['h']) ?? 56;
  if (y > 0 || y + h < height) return false;
  return (x <= 0 && x + w >= width) || x + w <= 0 || x >= width;
}

/// Every layer of [document] the HTML storefront can draw, in every
/// viewport.
bool canvasDocumentIsCovered(Map<String, dynamic> document) {
  final viewports = _viewportsOf(document);
  for (final viewport in viewports) {
    for (final layer in WebsiteCanvasResponsiveDocument.visibleLayers(
      data: document,
      viewport: viewport,
    )) {
      if (!canvasLayerIsCovered(layer.data)) return false;
    }
  }
  return true;
}

/// The viewports a canvas switches between: the shared 600/900 bands for a
/// canonical document, phone and the rest for a legacy one
/// (`viewportForRenderedCanvasWidth`).
List<WebsiteViewport> _viewportsOf(Map<String, dynamic> document) =>
    WebsiteCanvasResponsiveDocument.isCanonical(document)
    ? const [
        WebsiteViewport.mobile,
        WebsiteViewport.tablet,
        WebsiteViewport.desktop,
      ]
    : const [WebsiteViewport.mobile, WebsiteViewport.desktop];

/// `CanvasBlock` as a visitor sees it: each layer placed in the document's
/// design width, scaled down to fit a narrower canvas (never up) and
/// centered in a wider one. Text keeps its size, unless the document says
/// its text goes with the canvas (`scaleText`); boxes, radii, borders and
/// button labels scale.
///
/// One set of layers per viewport the document draws differently, shown by
/// the width of the canvas (a container query): the stylesheet does the
/// scaling with container units, so the same HTML is right at every width.
class CanvasLayersView extends StatelessComponent {
  const CanvasLayersView(
    this.document,
    this.context, {
    this.deferImages = false,
    this.slide,
    this.headingTag = 'h2',
    this.firstImageFirst = false,
    this.fitHeight = false,
    super.key,
  });

  final Map<String, dynamic> document;
  final BlockRenderContext context;

  /// Whether the first image of each viewport's layers is fetched ahead of
  /// the rest of the page (`fetchpriority`): the ground of the slide a visit
  /// opens on is the largest thing on screen. It stays lazy, so only the
  /// viewport on screen fetches its own.
  final bool firstImageFirst;

  /// The element of a text layer marked as the section's title
  /// (`heading`): a slide's or a canvas block's is an `h2`.
  final String headingTag;

  /// For the editor's draft, the carousel slide these layers are of (its
  /// stored position), or `null` for a canvas block's own.
  final int? slide;

  /// Images name their file in `data-src`, for a script to load when they
  /// are about to show (a carousel's later slides).
  final bool deferImages;

  /// Whether the layers fit the height of what they are drawn in too, by
  /// the height the document says it is designed in (`blockHeight`, a
  /// slide's `designHeight`): a carousel made shorter shows the whole
  /// composition smaller instead of the top of it (owner, 2026-12-10: «el
  /// carrousel sigue sin adaptar el tamaño del contenido»). A canvas
  /// block's own height is its design's, so its layers never do.
  final bool fitHeight;

  @override
  Component build(BuildContext _) {
    final canonical = WebsiteCanvasResponsiveDocument.isCanonical(document);
    // viewport names → (design width, design height when the layers fit
    // it, layers), merged when identical.
    final sets =
        <
          String,
          ({double width, double? height, List<Map<String, dynamic>> layers})
        >{};
    final names = <String, List<String>>{};
    for (final viewport in _viewportsOf(document)) {
      final projected = WebsiteCanvasResponsiveDocument.project(
        data: document,
        viewport: viewport,
      );
      final declared = numberValue(projected['designWidth']);
      final width = declared != null && declared > 0
          ? declared
          : canvasReferenceWidth;
      final layers = [
        for (final layer in WebsiteCanvasResponsiveDocument.visibleLayers(
          data: document,
          viewport: viewport,
        ))
          layer.data,
      ];
      final designed = fitHeight ? numberValue(projected['blockHeight']) : null;
      final height = designed != null && designed > 0 ? designed : null;
      final key = jsonEncode([width, height, layers]);
      sets.putIfAbsent(
        key,
        () => (width: width, height: height, layers: layers),
      );
      final drawn = names.putIfAbsent(key, () => []);
      drawn.add(viewport.wireName);
      // A legacy document has no tablet of its own: its «desktop» starts at
      // 600.
      if (!canonical && viewport == WebsiteViewport.desktop) {
        drawn.add(WebsiteViewport.tablet.wireName);
      }
    }
    // For the editor's draft, how a dragged layer lands, as `CanvasBlock`
    // does: the grid it snaps to (0 when the document turns snapping off),
    // the distance in pixels that pulls it, and whether it may bleed past
    // the design area.
    final grid = document['snap'] == false
        ? 0.0
        : numberValue(document['gridSize']) ?? 8.0;
    final pull = numberValue(document['snapDistance']) ?? 6.0;
    return div(
      classes: 'cnv',
      attributes: context.draft
          ? {
              'data-canvas-slide': slide == null ? 'root' : '$slide',
              'data-grid': cssNum(grid > 0 ? grid : 0),
              'data-pull': cssNum(pull > 0 ? pull : 0),
              if (document['constrainElementsToSafeArea'] == false)
                'data-bleed': '',
            }
          : const {},
      [
        for (final MapEntry(:key, :value) in sets.entries)
          div(
            classes: value.height == null ? 'cnv-set' : 'cnv-set fit',
            attributes: {
              'data-vp': names[key]!.join(' '),
              'style': [
                '--dw:${cssNum(value.width)}',
                if (value.height case final height?) '--dh:${cssNum(height)}',
              ].join(';'),
            },
            [
              for (final (index, layer) in value.layers.indexed)
                if (canvasLayerIsCovered(layer))
                  ?_layer(
                    layer,
                    designWidth: value.width,
                    ground: switch (value.height) {
                      final height? => canvasLayerIsGround(
                        layer,
                        width: value.width,
                        height: height,
                      ),
                      null => false,
                    },
                    first:
                        firstImageFirst &&
                        index ==
                            value.layers.indexWhere(
                              (candidate) =>
                                  WebsiteCanvasLayerKind.fromRaw(
                                    candidate['type'],
                                  ) ==
                                  WebsiteCanvasLayerKind.image,
                            ),
                  ),
            ],
          ),
      ],
    );
  }

  Component? _layer(
    Map<String, dynamic> layer, {
    required double designWidth,
    bool first = false,
    bool ground = false,
  }) {
    final kind = WebsiteCanvasLayerKind.fromRaw(layer['type']);
    final x = numberValue(layer['x']) ?? 20;
    final y = numberValue(layer['y']) ?? 20;
    final w = numberValue(layer['w']) ?? 240;
    final h = numberValue(layer['h']) ?? 56;
    final rotation = numberValue(layer['rotation']) ?? 0;
    final anim = (layer['anim'] ?? 'none').toString();
    final duration = (numberValue(layer['animDurationMs']) ?? 420.0).clamp(
      120.0,
      2000.0,
    );
    final box = [
      '--x:${cssNum(x)}',
      '--y:${cssNum(y)}',
      '--w:${cssNum(w)}',
      '--h:${cssNum(h)}',
      if (rotation != 0) 'rotate:${cssNum(rotation)}deg',
      if (anim == 'fade' || anim == 'fadeUp') '--ad:${cssNum(duration)}ms',
    ];
    final classes = [
      'cl',
      // The ground of a composition fitted in its height (`cl-g`) keeps
      // going by the width.
      if (ground) 'cl-g',
      if (anim == 'fade' || anim == 'fadeUp') 'cl-a-$anim',
    ];
    final mark = context.editLayer(layer['id']);
    switch (kind) {
      case WebsiteCanvasLayerKind.text:
        return _text(layer, classes, box, mark);
      case WebsiteCanvasLayerKind.shape:
        return _shape(layer, classes, box, mark);
      case WebsiteCanvasLayerKind.image:
        return _image(
          layer,
          classes,
          box,
          mark,
          places: [
            // It goes with the canvas, which grows up to its design's width.
            PhotoPlace.window(
              w / designWidth,
              tall: h / designWidth,
              upTo: designWidth,
            ),
            PhotoPlace.pixels(w, height: h),
          ],
          first: first,
        );
      case WebsiteCanvasLayerKind.button:
        return _button(layer, classes, box, mark);
      case WebsiteCanvasLayerKind.product:
        return _product(layer, classes, box, mark, width: w);
      case WebsiteCanvasLayerKind.productsGallery:
        final gallery = CanvasProductGallery.of(layer);
        return _gallery(
          gallery,
          classes,
          [
            for (final part in box)
              part.startsWith('--h:')
                  ? '--h:${cssNum(gallery.height(w))}'
                  : part,
          ],
          mark,
          width: w,
        );
      case WebsiteCanvasLayerKind.unknown:
        return null;
    }
  }

  /// A product card (`PremiumProductCard`, price only) filling its box, or
  /// the box empty while the product is not public and in stock.
  Component _product(
    Map<String, dynamic> layer,
    List<String> classes,
    List<String> box,
    Map<String, String> mark, {
    required double width,
  }) {
    final product = switch (canvasLayerProductId(layer)) {
      final id? => context.products[id],
      null => null,
    };
    return div(
      classes: [...classes, 'cl-prod', if (product == null) 'empty'].join(' '),
      attributes: {
        ...mark,
        'style': box.join(';'),
        if (product != null) ...measuredList('lienzo-${layer['id']}', 'Lienzo'),
      },
      [
        if (product != null)
          productCard(
            product,
            context,
            showBrand: false,
            showSku: false,
            showPrice: true,
            sizes: '${cssNum((width - 32).clamp(1, double.infinity))}px',
          ),
      ],
    );
  }

  /// A gallery of product cards: a grid of 3:4 cards with 20 between them,
  /// scaled with the canvas, or a row of cards of their own width that
  /// scrolls sideways (still in the editor's draft); the box empty without
  /// products.
  Component _gallery(
    CanvasProductGallery gallery,
    List<String> classes,
    List<String> box,
    Map<String, String> mark, {
    required double width,
  }) {
    final shown = gallery.newest
        ? context.productLists[gallery.list.key] ?? const <Product>[]
        : [for (final id in gallery.ids) ?context.products[id]];
    final items = shown.take(gallery.maxProducts.clamp(0, shown.length));
    if (items.isEmpty) {
      return div(
        classes: [...classes, 'cl-gal', 'empty'].join(' '),
        attributes: {...mark, 'style': box.join(';')},
        const [],
      );
    }
    final card = gallery.carousel
        ? gallery.cardWidth
        : (width - (gallery.columns - 1) * 20) / gallery.columns;
    final sizes = '${cssNum((card - 32).clamp(1, double.infinity))}px';
    return div(
      classes: [...classes, 'cl-gal'].join(' '),
      attributes: {
        ...mark,
        'style': box.join(';'),
        ...measuredList('lienzo-${gallery.id}', 'Lienzo'),
      },
      [
        ul(
          classes: gallery.carousel
              ? ['cl-gal-row', if (context.draft) 'still'].join(' ')
              : 'cl-gal-grid',
          attributes: {
            'style': gallery.carousel
                ? '--cw:${cssPx(gallery.cardWidth)}'
                : '--cols:${gallery.columns}',
          },
          [
            for (final product in items)
              li([
                productCard(
                  product,
                  context,
                  showBrand: false,
                  showSku: false,
                  showPrice: true,
                  sizes: sizes,
                ),
              ]),
          ],
        ),
      ],
    );
  }

  /// A text or a button whose words ask for a price the catalog cannot
  /// give today (`WebsiteCatalogPrice.words`): nothing for a visitor, who
  /// never reads `{precio}` nor a price the store cannot honor; its box in
  /// the editor's draft, so the layer can still be picked and fixed.
  Component? _unpriced(
    String kind,
    List<String> classes,
    List<String> box,
    Map<String, String> mark,
  ) => context.draft
      ? div(
          classes: [...classes, kind, 'unpriced'].join(' '),
          attributes: {...mark, 'style': box.join(';')},
          const [],
        )
      : null;

  /// The words of a layer with today's price where they ask for it.
  String? _priced(String words, Map<String, dynamic> layer) =>
      WebsiteCatalogPrice.words(words, layer, (id) => context.prices[id]);

  Component? _text(
    Map<String, dynamic> layer,
    List<String> classes,
    List<String> box,
    Map<String, String> mark,
  ) {
    final source = _priced((layer['text'] ?? 'Texto').toString(), layer);
    if (source == null) return _unpriced('cl-text', classes, box, mark);
    final text = layer['uppercase'] == true ? source.toUpperCase() : source;
    final size = numberValue(layer['fontSize']) ?? 24;
    final weight = switch (layer['fontWeight']?.toString()) {
      'w400' => 400,
      'w500' => 500,
      'w700' => 700,
      _ => 600,
    };
    final color = hexColor(layer['color'], const WebsiteRgba(0.87, 0, 0, 0));
    final align = switch (layer['align']?.toString()) {
      'center' => 'center',
      'right' => 'right',
      _ => 'left',
    };
    final role = (layer['fontRole'] ?? 'heading').toString();
    final family = (layer['fontFamily'] ?? '').toString().trim();
    final heading = family.isEmpty && role != 'body';
    final height = (numberValue(layer['lineHeight']) ?? 1.1).clamp(0.8, 2.0);
    final spacing = numberValue(layer['letterSpacing']) ?? 0;
    // Text that goes with the canvas is sized in design units, like the
    // boxes: the line is the size times its height, at any scale.
    final scaled = document['scaleText'] == true;
    final skew = (numberValue(layer['skew']) ?? 0).clamp(-30.0, 30.0);
    final style = [
      'font:${layer['fontStyle'] == 'italic' ? 'italic ' : ''}'
          '${heading ? 400 : weight} '
          '${scaled ? 'calc(${cssNum(size)} * var(--s))/${cssNum(height)}' : '${cssPx(size)}/${lineHeightPx(size, height)}'} '
          '${family.isNotEmpty
              ? '"$family",var(--body)'
              : heading
              ? 'var(--head)'
              : 'var(--body)'}',
      'color:${color.css}',
      'text-align:$align',
      if (spacing != 0)
        'letter-spacing:${scaled ? 'calc(${cssNum(spacing)} * var(--s))' : cssPx(spacing)}',
      if (layer['decoration'] == 'underline') 'text-decoration:underline',
      if (heading && weight >= 600) headingWeightCss(weight),
      // Leaning like a race plate: the foot of the first letter stays put.
      if (skew != 0) ...[
        'transform:skewX(${cssNum(skew)}deg)',
        'transform-origin:0 100%',
      ],
    ];
    final lines = text.split('\n');
    return div(
      classes: [...classes, 'cl-text', 'al-$align'].join(' '),
      attributes: {...mark, 'style': box.join(';')},
      [
        Component.element(
          // The title of the slide or section, for a reader that goes by
          // headings; any other text is a paragraph.
          tag: layer['heading'] == true ? headingTag : 'p',
          attributes: {'style': style.join(';')},
          children: [
            for (var index = 0; index < lines.length; index++) ...[
              // A space before the break, which the line's end swallows on
              // screen: without it a reader joined the lines into one word,
              // «BICICLETASPARA NIÑOS», «NEUMÁTICOSMAXXIS» (R-42, 2026-12-09).
              if (index > 0) ...[.text(' '), br()],
              .text(lines[index]),
            ],
          ],
        ),
      ],
    );
  }

  Component _shape(
    Map<String, dynamic> layer,
    List<String> classes,
    List<String> box,
    Map<String, String> mark,
  ) {
    final fill = hexColor(layer['fillColor'], WebsiteRgba.fromArgb(0xFF1F2937));
    final border = hexColor(layer['borderColor'], fill);
    final borderWidth = numberValue(layer['borderWidth']) ?? 0;
    final radius = numberValue(layer['radius']) ?? 0;
    final ellipse = layer['shape'] == 'ellipse';
    return div(
      classes: [...classes, 'cl-shape'].join(' '),
      attributes: {
        ...mark,
        'style': [
          ...box,
          'background:${fill.css}',
          if (borderWidth > 0)
            'border:calc(${cssNum(borderWidth)} * var(--s)) solid ${border.css}',
          if (ellipse)
            'border-radius:50%'
          else if (radius > 0)
            'border-radius:min(calc(${cssNum(radius)} * var(--s)),999px)',
        ].join(';'),
      },
      const [],
    );
  }

  Component _image(
    Map<String, dynamic> layer,
    List<String> classes,
    List<String> box,
    Map<String, String> mark, {
    required List<PhotoPlace> places,
    bool first = false,
  }) {
    // A product's public photo when it takes one and the product is public
    // and in stock; otherwise its own.
    final product = switch (canvasLayerProductId(layer)) {
      final id? => context.products[id],
      null => null,
    };
    final productPhoto = product == null
        ? ''
        : publicProductPrimaryImageUrl(product)?.trim() ?? '';
    final url = productPhoto.isNotEmpty
        ? productPhoto
        : (layer['imageUrl'] ?? '').toString().trim();
    final fit = layer['fit'] == 'contain' ? 'contain' : 'cover';
    final fx = (numberValue(layer['focalPointX']) ?? 0.5).clamp(0.0, 1.0);
    final fy = (numberValue(layer['focalPointY']) ?? 0.5).clamp(0.0, 1.0);
    final radius = numberValue(layer['radius']) ?? 12;
    final style = [
      ...box,
      if (radius > 0) 'border-radius:calc(${cssNum(radius)} * var(--s))',
    ];
    if (url.isEmpty) {
      return div(
        classes: [...classes, 'cl-img', 'empty'].join(' '),
        attributes: {...mark, 'style': style.join(';')},
        const [],
      );
    }
    return Component.element(
      tag: 'img',
      classes: [...classes, 'cl-img'].join(' '),
      attributes: {
        ...mark,
        if (deferImages) 'data-src': url else 'src': url,
        ...context.photo(
          url,
          places,
          contain: fit == 'contain',
          deferred: deferImages,
        ),
        'alt': (layer['altText'] ?? '').toString(),
        'loading': 'lazy',
        if (first) 'fetchpriority': 'high',
        'decoding': 'async',
        'style': [
          ...style,
          'object-fit:$fit',
          'object-position:${cssNum(fx * 100)}% ${cssNum(fy * 100)}%',
        ].join(';'),
      },
    );
  }

  Component? _button(
    Map<String, dynamic> layer,
    List<String> classes,
    List<String> box,
    Map<String, String> mark,
  ) {
    final action =
        WebsiteActionValue.resolvePrimary(
          layer,
          labelKeys: const ['label'],
          hrefKeys: const ['link'],
          variantKeys: const ['style'],
          defaultLabel: 'Botón',
          defaultHref: '/',
          defaultVariant: WebsiteActionVariant.fromStorage(
            layer['style']?.toString(),
          ),
        ) ??
        const WebsiteActionValue(label: 'Botón', href: '/');
    final href = context.publicHref(action.href);
    if (href == null) return null;
    final words = _priced(action.label, layer);
    if (words == null) return _unpriced('cl-btn', classes, box, mark);
    final style = action.variant.storageValue;
    // The glyph a button carries: WhatsApp before its words, an arrow after
    // them. It takes the label's color and size.
    final icon = switch (layer['icon']?.toString()) {
      'whatsapp' => RawText(materialIcon(brandWhatsapp, classes: 'cl-ico')),
      'arrow' => RawText(materialIcon(mdArrowForward, classes: 'cl-ico')),
      _ => null,
    };
    final trailing = layer['icon'] == 'arrow';
    List<Component> content(String label) => [
      if (icon != null && !trailing) icon,
      if (icon == null) .text(label) else span([.text(label)]),
      if (icon != null && trailing) icon,
    ];
    final underline = layer['underline'] == true;
    // A button that takes the theme's look is `WebsiteActionButton` with no
    // colors of its own filling the layer: the site theme's Material button
    // (elevated, outlined or text), not the accent of the button block.
    if (layer['inheritTheme'] != false) {
      return a(
        classes: [
          ...classes,
          'cl-tbtn',
          'w-btn',
          style,
          if (icon != null) 'ico',
          if (underline) 'ul',
        ].join(' '),
        href: href,
        attributes: {...mark, 'style': box.join(';')},
        content(words),
      );
    }
    final size = numberValue(layer['fontSize']) ?? 14;
    final radius = numberValue(layer['radius']) ?? 10;
    final background = hexColor(layer['bgColor'], context.theme.accent);
    final foreground = hexColor(
      layer['fgColor'],
      const WebsiteRgba(1, 1, 1, 1),
    );
    final spacing = numberValue(layer['letterSpacing']) ?? 0;
    final label = layer['uppercase'] == true ? words.toUpperCase() : words;
    final weight = switch (layer['fontWeight']?.toString()) {
      'w400' => 400,
      'w500' => 500,
      'w700' => 700,
      _ => null,
    };
    return a(
      classes: [
        ...classes,
        'cl-btn',
        style,
        if (icon != null) 'ico',
        if (underline) 'ul',
      ].join(' '),
      href: href,
      attributes: {
        ...mark,
        'style': [
          ...box,
          'font-size:calc(${cssNum(size)} * var(--s))',
          'border-radius:calc(${cssNum(radius)} * var(--s))',
          if (weight != null) 'font-weight:$weight',
          if (spacing != 0) 'letter-spacing:${cssPx(spacing)}',
          if (style == 'filled') ...[
            'background:${background.css}',
            'color:${foreground.css}',
          ] else
            'color:${background.css}',
          if (style == 'outline') 'border-color:${background.css}',
          if (style == 'filled' && layer['shadow'] == true)
            'box-shadow:0 3px 5px -1px rgb(0 0 0 / .2),0 6px 10px rgb(0 0 0 / .14),0 1px 18px rgb(0 0 0 / .12)',
        ].join(';'),
      },
      content(label),
    );
  }
}

/// Whether the HTML storefront draws a canvas block: every layer it holds in
/// every viewport (a video behind them plays in HTML too).
bool canvasBlockIsCovered(Map<String, dynamic> data) =>
    canvasDocumentIsCovered(data);

/// Whether a viewport of the canvas plays a background video
/// ([canvasMediaScript] loads it).
bool canvasBlockPlaysVideo(Map<String, dynamic> data) =>
    _viewportsOf(data).any((viewport) {
      final projected = WebsiteCanvasResponsiveDocument.project(
        data: data,
        viewport: viewport,
      );
      return (projected['backgroundVideoUrl'] ?? '')
              .toString()
              .trim()
              .isNotEmpty ||
          (projected['backgroundYoutubeId'] ?? '').toString().trim().isNotEmpty;
    });

/// Plays the background video of a canvas stage while it is on screen or
/// about to be (200 px), once the page has loaded: a file pauses and a
/// YouTube one unloads when it leaves, or when a resize hides its stage, as
/// Flutter drops a video far off screen. Nothing for a visitor who asks for
/// less motion; a stage for another width never fetches its video.
const canvasMediaScript = r'''
(function(){if(matchMedia("(prefers-reduced-motion: reduce)").matches)return;
var near=new Map();
function apply(v){if(!v.offsetParent||!near.get(v)){if(v.tagName==="VIDEO")v.pause();else if(!v.dataset.vsrc&&v.src){v.dataset.vsrc=v.src;v.src="about:blank"}return}if(v.dataset.vsrc){v.src=v.dataset.vsrc;v.removeAttribute("data-vsrc")}if(v.play)v.play().catch(function(){})}
function all(){return document.querySelectorAll(".cv-media video,.cv-media iframe")}
function start(){if(!("IntersectionObserver" in window)){all().forEach(function(v){near.set(v,true);apply(v)});return}var io=new IntersectionObserver(function(es){es.forEach(function(e){near.set(e.target,e.isIntersecting);apply(e.target)})},{rootMargin:"200px 0px"});all().forEach(function(v){io.observe(v)})}
var t=0;addEventListener("resize",function(){clearTimeout(t);t=setTimeout(function(){all().forEach(apply)},200)});
if(document.readyState==="complete")start();else addEventListener("load",start);
})();
''';

/// The `canvas` block (`CanvasBlock`) as a visitor sees it: its stage — the
/// background color, the photo with its focal point and fit, the veil —
/// under the layers ([CanvasLayersView]). One stage per viewport the
/// document draws differently, shown by the width of the block.
///
/// The page gives it the saved height (`blockHeight`, exact, as
/// `PageComposition` does in Flutter's Preview and store). A document
/// without one takes Flutter's own: the height scaled with the width (half
/// to double), or a share of the window.
class CanvasBlockView extends StatelessComponent {
  const CanvasBlockView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    // The whole document: the canvas resolves its own viewports.
    final document = composed.block.blockData;
    final exact = composed.block.geometry.exactHeight != null;
    final canonical = WebsiteCanvasResponsiveDocument.isCanonical(document);
    final stages = <String, List<String>>{};
    final drawn = <String, Component>{};
    for (final viewport in _viewportsOf(document)) {
      final data = WebsiteCanvasResponsiveDocument.project(
        data: document,
        viewport: viewport,
      );
      final stage = _stage(data, document, exact: exact);
      final key = jsonEncode(stage.$1);
      drawn.putIfAbsent(key, () => stage.$2);
      final names = stages.putIfAbsent(key, () => []);
      names.add(viewport.wireName);
      if (!canonical && viewport == WebsiteViewport.desktop) {
        names.add(WebsiteViewport.tablet.wireName);
      }
    }
    return div(classes: ['cv', if (exact) 'exact'].join(' '), [
      for (final MapEntry(:key, :value) in drawn.entries)
        Component.element(
          tag: 'div',
          classes: 'cv-st',
          attributes: {'data-vp': stages[key]!.join(' ')},
          children: [value],
        ),
      CanvasLayersView(document, context),
    ]);
  }

  /// One viewport's stage: what makes it different (for merging equal
  /// stages) and what it draws.
  (List<Object?>, Component) _stage(
    Map<String, dynamic> data,
    Map<String, dynamic> document, {
    required bool exact,
  }) {
    final declared = numberValue(data['designWidth']);
    final designWidth = declared != null && declared > 0
        ? declared
        : canvasReferenceWidth;
    final viewportHeight =
        (data['heightMode'] ?? 'fixed').toString() == 'viewport';
    final share = (numberValue(data['vhPct']) ?? 0.7).clamp(0.2, 1.0);
    final height =
        numberValue(data['blockHeight']) ?? numberValue(data['height']) ?? 420;
    final background = hexColor(
      data['backgroundColor'],
      const WebsiteRgba(1, 1, 1, 1),
    );
    final image = (data['backgroundImageUrl'] ?? '').toString().trim();
    final contain =
        (data['backgroundFit'] ?? 'cover').toString().toLowerCase() ==
        'contain';
    final fx = (numberValue(data['focalPointX']) ?? 0.5).clamp(0.0, 1.0);
    final fy = (numberValue(data['focalPointY']) ?? 0.5).clamp(0.0, 1.0);
    final veil = data['overlayEnabled'] == true;
    // `withValues(alpha:)`: the opacity replaces the color's own alpha.
    final veilBase = hexColor(
      data['overlayColor'] ?? '#000000',
      const WebsiteRgba(1, 0, 0, 0),
    );
    final veilColor = WebsiteRgba(
      (numberValue(data['overlayOpacity']) ?? 0.35).clamp(0.0, 0.9),
      veilBase.r,
      veilBase.g,
      veilBase.b,
    );
    final style = [
      'background:${background.css}',
      if (!exact)
        viewportHeight
            ? 'height:calc(${cssNum(share * 100)}vh)'
            : 'height:clamp(${cssPx(height / 2)},'
                  'calc(${cssNum(height)} * 100cqw / ${cssNum(designWidth)}),'
                  '${cssPx(height * 2)})',
    ];
    final alt = (document['backgroundImageAltText'] ?? '').toString();
    // The video plays under the photo, as `CanvasBlock` stacks them (a photo
    // set over a video covers it); a YouTube one by its id.
    final file = (data['backgroundVideoUrl'] ?? '').toString().trim();
    final youtube = (data['backgroundYoutubeId'] ?? '').toString().trim();
    return (
      [style, image, contain, fx, fy, veil, veilColor.css, alt, file, youtube],
      div(
        classes: 'cv-bg',
        attributes: {'style': style.join(';')},
        [
          if (youtube.isNotEmpty || file.isNotEmpty)
            div(
              classes: 'cv-media',
              attributes: {'aria-hidden': 'true'},
              [
                if (youtube.isNotEmpty)
                  Component.element(
                    tag: 'iframe',
                    attributes: {
                      'data-vsrc':
                          'https://www.youtube.com/embed/$youtube?autoplay=1'
                          '&mute=1&loop=1&playlist=$youtube&controls=0&rel=0'
                          '&modestbranding=1&playsinline=1'
                          '&origin=${Uri.encodeQueryComponent(context.storeUrl)}',
                      'title': 'Video',
                      'allow': 'autoplay; encrypted-media',
                      'tabindex': '-1',
                    },
                  )
                else
                  Component.element(
                    tag: 'video',
                    attributes: {
                      'data-vsrc': file,
                      'muted': '',
                      'loop': '',
                      'playsinline': '',
                      'preload': 'none',
                    },
                  ),
              ],
            ),
          if (image.isNotEmpty)
            Component.element(
              tag: 'img',
              attributes: {
                'src': image,
                ...context.photo(image, contain: contain, [
                  PhotoPlace.window(1, height: height),
                ]),
                'alt': alt,
                'loading': 'lazy',
                'decoding': 'async',
                'style':
                    'object-fit:${contain ? 'contain' : 'cover'};'
                    'object-position:${cssNum(fx * 100)}% ${cssNum(fy * 100)}%',
              },
            ),
          if (veil)
            div(
              classes: 'cv-veil',
              attributes: {'style': 'background:${veilColor.css}'},
              const [],
            ),
        ],
      ),
    );
  }
}
