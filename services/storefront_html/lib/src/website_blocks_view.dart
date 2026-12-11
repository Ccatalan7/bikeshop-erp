import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_content_scale.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_geometry.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_hero_content.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_anchor.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';
import 'package:vinabike_public_core/modules/website/models/website_destination.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_color_value.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'block_composition.dart';
import 'block_measures.dart';
import 'block_surface.dart';
import 'material_icons.dart';
import 'photo_sources.dart';
import 'storefront_fonts.dart';
import 'storefront_shell.dart';
import 'website_brand_logos_view.dart';
import 'website_canvas_view.dart';
import 'website_carousel_view.dart';
import 'website_category_grid_view.dart';
import 'website_content_blocks_view.dart';
import 'website_products_view.dart';
import 'website_section_blocks_view.dart';
import 'website_reviews_view.dart';
import 'website_route_view.dart';
import 'website_video_banner_view.dart';

/// Draws the editor's blocks as Flutter's `WebsiteBlockRenderer` does, for
/// the block types the HTML storefront already covers. A block it does not
/// cover yet is left out and named in [BlockRenderContext.uncovered].
class BlockRenderContext {
  BlockRenderContext({
    required this.shell,
    required this.theme,
    required this.storeUrl,
    this.products = const {},
    this.productLists = const {},
    this.prices = const {},
    this.thumbnails = const {},
    this.draft = false,
    this.tenantId,
    DateTime? now,
  }) : now = now ?? DateTime.now();

  final StorefrontShell shell;
  final WebsiteThemeRoles theme;
  final String storeUrl;

  /// The public, in-stock products the page's blocks pick, by id.
  final Map<String, Product> products;

  /// The lists the page's blocks ask for (the featured, the newest, a
  /// category's), by `BlockProductList.key`.
  final Map<String, List<Product>> productLists;

  /// What a visitor pays today for each product the page's words name the
  /// price of (`WebsiteCatalogPrice`), by id: in stock or sold with a
  /// dispatch time; one the cart does not take today is missing.
  final Map<String, double> prices;

  /// Smaller copies of product photos, by the photo's URL.
  final Map<String, PublicImageThumbnail> thumbnails;

  /// What an image of the photo [url], one of the block's own, takes to
  /// bring the copy its [places] need ([photoSources]). The editor's draft
  /// draws the photo itself: it has just been chosen.
  Map<String, String> photo(
    String url,
    List<PhotoPlace> places, {
    bool contain = false,
    bool deferred = false,
  }) => draft
      ? const {}
      : photoSources(
          shell.photoCopies,
          url,
          places,
          contain: contain,
          deferred: deferred,
        );
  final uncovered = <String>{};

  /// The editor's draft ([PageContext.draft]): its texts say which field
  /// they draw ([editText]).
  final bool draft;

  /// What changes in a family's own element when its block gets a height,
  /// said in the editor's draft so a drag of the block's edge draws it at
  /// once as this server will (owner, 2026-12-10: «los cambios igual deben
  /// verse inline en el momento»): the classes it takes ([sized]), the ones
  /// it has only without a height ([unsized]), and whether it takes the
  /// height itself ([height]). A [padded] class is the one it takes once a
  /// padding is set. Nothing outside the draft.
  Map<String, String> sizeHints({
    String? sized,
    String? unsized,
    bool height = false,
    String? padded,
  }) => {
    if (draft) ...{
      'data-vb-sized': ?sized,
      'data-vb-unsized': ?unsized,
      if (height) 'data-vb-sized-height': '',
      'data-vb-padded': ?padded,
    },
  };

  /// For the editor's draft, the preset a formatted text is drawn with
  /// ([textFormattingCss]'s arguments, and the declarations its `style` has
  /// before them, [extra]), so the page's toolbar draws a change at once
  /// as this server will (owner, 2026-12-10: «los cambios igual deben verse
  /// inline en el momento»). [onlyFormatted]: the text has a `style` only
  /// once it has a formatting ([formattedStyle]). Nothing for a visitor.
  Map<String, String> formatHint({
    required String family,
    required int weight,
    required String fallback,
    required double fontSize,
    required double lineHeight,
    bool responsiveSize = false,
    bool onlyFormatted = false,
    bool scaledSize = false,
    String extra = '',
  }) => {
    if (draft)
      'data-vb-fmt': jsonEncode({
        'f': family,
        'w': weight,
        'b': fallback,
        's': fontSize,
        'h': lineHeight,
        if (responsiveSize) 'r': 1,
        if (scaledSize) 'k': 1,
        if (onlyFormatted) 'o': 1,
        if (extra.isNotEmpty) 'x': extra,
        // The theme's families, for a text style that names one.
        't': [theme.headingFont, theme.bodyFont],
      }),
  };

  /// Where a text's formatting links it (`linkUrl`), as the public path;
  /// `null` for none, or for one a visitor may not follow.
  String? linkOf(Object? formatting) {
    if (formatting is! Map) return null;
    final raw = formatting['linkUrl'];
    return raw is String ? publicHref(raw) : null;
  }

  /// The moment the page is drawn at ([PageContext.now]): what a slide's
  /// dates are read against (R-42).
  final DateTime now;

  /// The shop the page belongs to, when the page knows it: a block that
  /// shows the shop's own logo falls back to the bundled one by it
  /// (`storefrontFirstLogoSource`).
  final String? tenantId;

  /// For the editor's draft, which field of the block an element draws, so
  /// the operator edits it where it is, as the Flutter canvas's
  /// `WebsiteInlineTextSlot`: the field's [keys] (its own and its aliases)
  /// and, for an item of a list (a slide, a question), the list's
  /// [collection] keys and the item's [index] —
  /// `title`, `subtitle,description`, `question@items#2`. Nothing for a
  /// visitor.
  Map<String, String> editText(
    List<String> keys, {
    List<String> collection = const [],
    int index = 0,
  }) {
    if (!draft) return const {};
    final field = keys.join(',');
    return {
      'data-edit-text': collection.isEmpty
          ? field
          : '$field@${collection.join(',')}#$index',
    };
  }

  /// One of the block's buttons, kept in [data] (the block's, or its
  /// item's): its size and colors where the operator changed them
  /// ([WebsiteButtonLook]).
  ///
  /// In the editor's draft, also which button it is
  /// ([WebsiteButtonFields.spec]: `cta`, `plan#2` for the plan stored at
  /// [index]), so the operator works it where it is, as the Flutter
  /// canvas's `WebsiteInlineActionSlot`; a visitor gets none of that.
  ///
  /// [looks] is the class the element takes for each look it draws apart,
  /// for the page to draw the look chosen at once as this server will
  /// (`data-vb-look`); its size is the `sz-*` class of its
  /// [WebsiteActionSize].
  Map<String, String> editButton(
    WebsiteButtonFields fields,
    Map<String, dynamic> data, {
    int index = 0,
    Map<WebsiteActionVariant, String> looks = const {},
  }) {
    final css = fields.lookIn(data).css;
    return {
      if (css.isNotEmpty) 'style': css,
      if (draft) ...{
        'data-edit-button': fields.spec(index),
        if (looks.isNotEmpty)
          'data-vb-look': jsonEncode({
            for (final MapEntry(:key, :value) in looks.entries)
              key.storageValue: value,
          }),
      },
    };
  }

  /// Marks, in the draft, the element that holds a button's words when it
  /// is not the button itself (beside an icon), for the operator to write
  /// them where they are. Nothing for a visitor.
  Map<String, String> get buttonLabel =>
      draft ? const {'data-vb-label': ''} : const {};

  /// Marks, in the draft, the element whose width is the block's «Ancho
  /// máximo» (`maxWidth`, drawn `width:min(Wpx,100%)` and centered): the
  /// page puts a handle on each of its sides and shows a drag as this
  /// server draws the value (stage 5, 2026-12-10). Nothing for a visitor.
  Map<String, String> get editWidth =>
      draft ? const {'data-vb-width': ''} : const {};

  /// For the editor's draft, which item of the block's list an element
  /// draws (`categories#2`: its list's canonical key and where the item is
  /// stored) and its name, so the operator moves, duplicates, deletes or
  /// adds one where it is (stage 4, 2026-12-10). Nothing for a visitor.
  ///
  /// A list drawn in groups that do not follow where items are stored (the
  /// category grid's large cards first, then the rest) names the card's
  /// [group], so a drag moves it only among its own; [room] is how many of
  /// that group a window of 600 px or more shows (a card past it shows only
  /// on the phone), and [adds] says whether a new item, which takes the
  /// list's defaults, lands right after this one.
  Map<String, String> editItem(
    List<String> collection,
    int index, {
    String? name,
    String? group,
    int? room,
    bool adds = true,
  }) {
    if (!draft || collection.isEmpty || index < 0) return const {};
    final named = name?.trim() ?? '';
    return {
      'data-edit-item': '${collection.first}#$index',
      if (named.isNotEmpty)
        'data-item-name': named.length > 40
            ? '${named.substring(0, 40)}…'
            : named,
      'data-item-group': ?group,
      if (room != null) 'data-item-room': '$room',
      if (!adds) 'data-item-adds': 'no',
    };
  }

  /// For the editor's draft, how a layer over a photo (its «Capa»,
  /// `overlayOpacity`) is drawn from its value: [style] is the element's
  /// whole style with `{k}` where the value times k goes, the formula this
  /// drawing used, so the page shows a drag as it will be drawn (stage 4,
  /// 2026-12-10). [item] names the slide it belongs to (`slides#2`).
  Map<String, String> editVeil(String style, {String? item}) {
    if (!draft) return const {};
    return {'data-vb-veil': style, 'data-vb-veil-for': ?item};
  }

  /// For the editor's draft, which of the block's photos an element draws
  /// ([WebsiteImageFields.spec]: `about`, `gallery#2` for the photo stored
  /// at [index]), so the operator replaces it where it is, as the Flutter
  /// canvas's `WebsiteInlineMediaSlot`. Nothing for a visitor.
  Map<String, String> editImage(WebsiteImageFields fields, {int index = 0}) {
    if (!draft) return const {};
    return {'data-edit-image': fields.spec(index)};
  }

  /// For the editor's draft, which canvas layer an element draws (its
  /// `id`), so a click picks that layer in the panel as on the Flutter
  /// canvas. Nothing for a visitor, or for a layer without an id.
  Map<String, String> editLayer(Object? id) {
    final value = id?.toString().trim() ?? '';
    if (!draft || value.isEmpty) return const {};
    return {'data-layer': value};
  }

  /// A link a visitor may follow, as the public path; `null` hides the
  /// control (`PublicStoreLayout.isHrefPubliclyEligible`).
  String? publicHref(String href) {
    final trimmed = href.trim();
    if (trimmed.isEmpty) return null;
    if (!shell.allowsHref(trimmed, storeUrl: storeUrl)) return null;
    final origin = Uri.tryParse(storeUrl);
    final destination = WebsiteDestination.parse(
      trimmed,
      internalOrigins: [if (origin != null && origin.hasScheme) origin],
    );
    // An e-mail or phone link opens the visitor's own app; otherwise the
    // destination as Flutter navigates to it (`navigateToHref`): only an
    // absolute http(s) URL leaves the store, and anything else, any other
    // scheme included, is a path inside it.
    if (Uri.tryParse(trimmed) case final uri?
        when uri.isScheme('mailto') || uri.isScheme('tel')) {
      return trimmed;
    }
    return shell.categoryHref(destination) ??
        StorefrontShell.publicPath(destination.href);
  }

  PublicWebsiteContactFacts get siteContact => PublicWebsiteContactFacts(
    phone: shell.setting('contact_phone'),
    email: shell.setting('contact_email'),
    address: shell.setting('contact_address'),
    whatsapp: shell.setting('whatsapp'),
    mapsUrl: shell.setting(
      'business_google_maps_url',
      shell.setting('google_maps_url'),
    ),
  );
}

/// The wrapper every block gets from `PageComposition`: the theme's side
/// padding unless full-bleed, its exact or minimum height, the space after
/// it and the bands it is drawn in. [fill] takes the canvas width (a widget that
/// expands); otherwise the block is as wide as its content and centered.
Component composedBlock(
  ComposedBlock composed, {
  required Component child,
  required bool fill,
  bool draft = false,
}) {
  final geometry = composed.block.geometry;
  final exact = geometry.exactHeight;
  // A minimum height lets the block grow and gives it no height of its own:
  // its content lays out as with none, inside at least this much.
  final minimum = exact == null ? geometry.minimumHeight : null;
  final surface = BlockSurface(
    composed.block.type,
    composed.data,
    composed.viewport,
  );
  // A carousel of layered slides that goes with its composition is the
  // saved height at the design width and proportionally less under it
  // (`.car-fit`): one version of the block serves every width, so the
  // design width of each viewport travels as a variable.
  final fit = exact != null && composed.block.type == WebsiteBlockType.carousel
      ? carouselHeightDesignWidths(composed.data)
      : null;
  // One without a height yet says, in the editor's draft, the design widths
  // it takes with its first one: a drag of its edge draws it as this server
  // will (`data-vb-fit`).
  final fitOnceSized =
      draft && exact == null && composed.block.type == WebsiteBlockType.carousel
      ? carouselHeightDesignWidths(composed.data)
      : null;
  // The height that composition is designed in, where its slide says it:
  // the tallest the block is drawn (`--cx*`), since the composition could
  // not fill a taller one.
  final fitHeights = fit != null || fitOnceSized != null
      ? carouselDesignHeights(composed.data)
      : const <String, double>{};
  // The size of its content, for a family that has one
  // (`WebsiteBlockContentScale`, `--cs`): drawn at that size as a whole
  // (`.zw`), in the same column and with the same padding (`--cz`), its
  // layout following the room it then has; or, a ribbon, by its stylesheet.
  final scale = geometry.contentScale;
  final scales = WebsiteBlockContentScale.appliesTo(
    composed.block.type,
    composed.data,
  );
  final magnified =
      WebsiteBlockContentScale.magnifies(composed.block.type, composed.data) &&
      (draft || scale != WebsiteBlockContentScale.standard);
  final content = magnified ? div(classes: 'zw', [child]) : child;
  final style = [
    if (composed.gapAfter > 0) '--gap:${_px(composed.gapAfter)}',
    if (scales && scale != WebsiteBlockContentScale.standard)
      '--cs:${_num(scale)}',
    if (exact != null && fit != null) ...[
      '--chh:${_num(exact)}',
      for (final MapEntry(:key, :value) in fit.entries)
        '--ch$key:${_num(value)}',
      for (final MapEntry(:key, :value) in fitHeights.entries)
        '--cx$key:${_num(value)}',
    ] else if (exact != null)
      'height:${_px(exact)}',
    if (minimum != null) 'min-height:${_px(minimum)}',
    ...surface.paddingVars,
    // The sizes of its design the operator changed ([WebsiteBlockMeasure]).
    if (websiteBaseBlockDefinitions[composed.block.type] case final own?)
      ...websiteBlockMeasureVars(own.fields, composed.data),
  ];
  return div(
    // Where a link to this section of the page goes.
    id: WebsiteSectionAnchor.of(composed.block.id),
    classes: [
      'blk',
      if (fill) 'fill',
      if (geometry.fullBleed) 'bleed',
      if (fit != null) 'car-fit',
      if (magnified) 'zm',
      if (minimum != null) 'minh',
      if (surface.ownsBackground) 'own-bg',
    ].join(' '),
    attributes: {
      'data-block': composed.block.blockType,
      // The editor's draft: which block a click picks, and its name.
      if (draft) 'data-block-id': composed.block.id,
      if (draft) 'data-block-label': draftBlockName(composed),
      if (draft)
        if (composed.hidden case final hidden?)
          'data-hidden': switch (hidden) {
            DraftHidden.here => 'aqui',
            DraftHidden.dates => 'fechas',
            DraftHidden.everywhere => '',
          },
      if (draft) 'data-hidden-label': ?composed.hiddenLabel,
      // What the block's bottom edge does in the editor's draft: enlarges
      // its content (`scale`), or nothing, for a block as tall as its
      // content (`auto`); a block that fills a height says nothing. A page
      // drawn for an editor that still sends a height for these families
      // does not offer a handle that this server would not draw.
      if (draft)
        // Its height, and the words on it with it.
        if (WebsiteBlockContentScale.goesWithHeight(composed.block.type))
          'data-vb-grows': ''
        else if (scales)
          'data-vb-size': 'scale'
        else if (geometry.heightBehavior ==
            WebsitePageBlockHeightBehavior.intrinsic)
          'data-vb-size': 'auto',
      // The sizes of its design, each with where the page drags it.
      if (draft)
        'data-vb-measures': ?blockMeasureHandles(
          composed.block.type,
          composed.data,
        ),
      if (draft && surface.padsWrapper) 'data-pad': 'wrap',
      if (fitOnceSized != null)
        'data-vb-fit': [
          for (final MapEntry(:key, :value) in fitOnceSized.entries)
            '--ch$key:${_num(value)}',
          for (final MapEntry(:key, :value) in fitHeights.entries)
            '--cx$key:${_num(value)}',
        ].join(';'),
      if (composed.bands case final bands?) 'data-bands': bands.join(' '),
      if (style.isNotEmpty) 'style': style.join(';'),
    },
    [
      // The block's own surface (`WebsiteBlockSurface`), painted once
      // around its family.
      if (surface.wraps)
        div(
          classes: 'srf',
          attributes: {
            if (surface.wrapperStyle.isNotEmpty) 'style': surface.wrapperStyle,
          },
          [content],
        )
      else
        content,
    ],
  );
}

/// What the editor calls [composed]'s block: its type's name.
String draftBlockName(ComposedBlock composed) {
  final type = composed.block.type;
  return type == null
      ? composed.block.blockType
      : websiteBaseBlockDefinitions[type]?.title ?? composed.block.blockType;
}

/// The block types an information page draws with [sharedBlock].
const coveredSharedBlockTypes = {
  WebsiteBlockType.hero,
  WebsiteBlockType.contact,
};

/// The block types a page drawn at the window's width (the home and the
/// editor's own pages) draws with [sharedBlock].
const pageCoveredBlockTypes = {
  WebsiteBlockType.hero,
  WebsiteBlockType.contact,
  WebsiteBlockType.carousel,
  WebsiteBlockType.products,
  WebsiteBlockType.categoryGrid,
  WebsiteBlockType.brandLogos,
  WebsiteBlockType.videoBanner,
  WebsiteBlockType.googleReviews,
  WebsiteBlockType.text,
  WebsiteBlockType.button,
  WebsiteBlockType.divider,
  WebsiteBlockType.faq,
  WebsiteBlockType.cta,
  WebsiteBlockType.features,
  WebsiteBlockType.about,
  WebsiteBlockType.stats,
  WebsiteBlockType.services,
  WebsiteBlockType.pricing,
  WebsiteBlockType.testimonials,
  WebsiteBlockType.gallery,
  WebsiteBlockType.team,
  WebsiteBlockType.partnersBanner,
  WebsiteBlockType.canvas,
  WebsiteBlockType.route,
};

/// Whether a page that draws [types] draws this block: its type, and what
/// the block holds (a canvas with a product layer is not drawn yet): a block
/// whose saved look the HTML would leave out is not drawn.
bool sharedBlockCovers(ComposedBlock composed, Set<WebsiteBlockType> types) {
  final type = composed.block.type;
  if (type == null || !types.contains(type)) return false;
  return _contentIsCovered[composed] ??= switch (type) {
    WebsiteBlockType.carousel => carouselIsCovered(composed.data),
    // A canvas reads its whole document: it resolves its own viewports.
    WebsiteBlockType.canvas => canvasBlockIsCovered(composed.block.blockData),
    _ => true,
  };
}

/// What a block holds is read once: a page asks for its blocks, for their
/// scripts and for what it leaves out.
final Expando<bool> _contentIsCovered = Expando('a block the HTML draws');

/// A block drawn by its shared renderer, or `null` when the HTML storefront
/// does not cover its type yet. The page decides which types it draws
/// ([sharedBlockCovers]): each one brings its stylesheet.
Component? sharedBlock(ComposedBlock composed, BlockRenderContext context) {
  return switch (composed.block.type) {
    WebsiteBlockType.hero => _HeroBlock(composed, context),
    WebsiteBlockType.contact => _ContactBlock(composed, context),
    WebsiteBlockType.carousel => CarouselBlockView(composed, context),
    WebsiteBlockType.products => ProductsBlockView(composed, context),
    WebsiteBlockType.categoryGrid => CategoryGridView(composed, context),
    WebsiteBlockType.brandLogos => BrandLogosView(composed, context),
    WebsiteBlockType.videoBanner => VideoBannerView(composed, context),
    WebsiteBlockType.googleReviews => GoogleReviewsView(composed, context),
    WebsiteBlockType.text => _TextBlock(composed, context),
    WebsiteBlockType.button => _ButtonBlock(composed, context),
    WebsiteBlockType.divider => _DividerBlock(composed),
    WebsiteBlockType.faq => FaqSectionView(composed, context),
    WebsiteBlockType.cta => CtaSectionView(composed, context),
    WebsiteBlockType.features => FeaturesBlockView(composed, context),
    WebsiteBlockType.about => AboutBlockView(composed, context),
    WebsiteBlockType.stats => StatsSectionView(composed, context),
    WebsiteBlockType.services => ServicesSectionView(composed, context),
    WebsiteBlockType.pricing => PricingSectionView(composed, context),
    WebsiteBlockType.testimonials => TestimonialsSectionView(composed, context),
    WebsiteBlockType.gallery => GallerySectionView(composed, context),
    WebsiteBlockType.team => TeamSectionView(composed, context),
    WebsiteBlockType.partnersBanner => PartnersStripView(composed, context),
    WebsiteBlockType.canvas => CanvasBlockView(composed, context),
    WebsiteBlockType.route => RouteBlockView(composed, context),
    _ => null,
  };
}

/// `WebsiteTextBlockContent`: the text in the theme's style for its preset
/// (heading, subheading, caption or paragraph) with the editor's
/// formatting, in a column at most `maxWidth` wide and centered.
class _TextBlock extends StatelessComponent {
  const _TextBlock(this.composed, this.context);

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final text = (data['text'] ?? '').toString();
    final preset = switch ((data['preset'] ?? 'paragraph').toString()) {
      'heading' => 'heading',
      'subheading' => 'subheading',
      'caption' => 'caption',
      _ => 'paragraph',
    };
    final rawFormatting = data['formatting'];
    final formatting = rawFormatting is Map
        ? Map<String, dynamic>.from(rawFormatting)
        : const <String, dynamic>{};
    final maxWidth = switch (data['maxWidth']) {
      final num value => value.toDouble(),
      final String value => double.tryParse(value.trim()),
      _ => null,
    };
    final width = maxWidth == null || !maxWidth.isFinite
        ? null
        : maxWidth.clamp(200.0, 1200.0);
    final heading = preset == 'heading' || preset == 'subheading';
    final family = heading ? context.theme.headingFont : context.theme.bodyFont;
    final weight = switch (preset) {
      'heading' => 700,
      'subheading' => 600,
      _ => 400,
    };
    final fallback = heading ? 'var(--head)' : 'var(--body)';
    final fontSize = switch (preset) {
      'heading' => context.theme.headingSize,
      'subheading' => 18.0,
      'caption' => context.theme.bodySize * 0.9,
      _ => context.theme.bodySize,
    };
    final lineHeight = switch (preset) {
      'heading' => 36 / 28,
      'subheading' => 28 / 22,
      _ => 1.5,
    };
    final extra = width == null
        ? ''
        : 'width:min(calc(${_px(width)} / var(--cz,1)),100%)';
    final style = <String>[
      if (extra.isNotEmpty) extra,
      ...textFormattingCss(
        formatting,
        theme: context.theme,
        family: family,
        weight: weight,
        fallback: fallback,
        fontSize: fontSize,
        lineHeight: lineHeight,
      ),
    ];
    return flutterText(
      preset == 'heading' ? 'h2' : 'p',
      classes: 'txt $preset',
      text: text,
      style: style,
      href: context.linkOf(formatting),
      attributes: {
        ...context.editText(const ['text']),
        ...context.editWidth,
        ...context.formatHint(
          family: family,
          weight: weight,
          fallback: fallback,
          fontSize: fontSize,
          lineHeight: lineHeight,
          extra: extra,
        ),
      },
    );
  }
}

/// The store's buttons (`.w-btn`): a class for each look, its own name.
const websiteButtonLooks = {
  WebsiteActionVariant.filled: 'filled',
  WebsiteActionVariant.outline: 'outline',
  WebsiteActionVariant.text: 'text',
};

/// A Flutter `Text` as an element: written whole, its line breaks as
/// references, so its own spaces and breaks are drawn (`pre-wrap`, class
/// `ft`) and the renderer, which indents every line of a raw string it
/// prints, cannot add any; a last break is one more line, as in Flutter.
Component flutterText(
  String tag, {
  required String classes,
  required String text,
  List<String> style = const [],
  Map<String, String> attributes = const {},

  /// Where the words link to ([formattedWords]), in their own look.
  String? href,
}) {
  final css = style.isEmpty
      ? ''
      : ' style="${_attribute.convert(style.join(';'))}"';
  final extra = [
    for (final MapEntry(:key, :value) in attributes.entries)
      ' $key="${_attribute.convert(value)}"',
  ].join();
  final lines = text.replaceAll('\r\n', '\n');
  final words = _content.convert(lines).replaceAll('\n', '&#10;');
  final content = href == null
      ? words
      : '<a class="ft-a" href="${_attribute.convert(href)}">$words</a>';
  final last = lines.endsWith('\n') ? ' data-break' : '';
  return RawText('<$tag class="ft $classes"$css$extra$last>$content</$tag>');
}

/// [textFormattingCss] as an element's `style`, only when the editor set
/// something: an unformatted text keeps its class's own rules. In the
/// editor's draft, the same preset is told to the page
/// ([BlockRenderContext.formatHint]) for its toolbar to draw a change as
/// this does.
Map<String, String> formattedStyle(
  Object? raw, {
  required BlockRenderContext context,
  required String family,
  required int weight,
  required String fallback,
  required double fontSize,
  required double lineHeight,
  bool responsiveSize = false,
  bool scaledSize = false,
}) {
  final hint = context.formatHint(
    family: family,
    weight: weight,
    fallback: fallback,
    fontSize: fontSize,
    lineHeight: lineHeight,
    responsiveSize: responsiveSize,
    scaledSize: scaledSize,
    onlyFormatted: true,
  );
  if (raw is! Map || raw.isEmpty) return hint;
  final rules = textFormattingCss(
    Map<String, dynamic>.from(raw),
    theme: context.theme,
    family: family,
    weight: weight,
    fallback: fallback,
    fontSize: fontSize,
    lineHeight: lineHeight,
    responsiveSize: responsiveSize,
    scaledSize: scaledSize,
  );
  return {...hint, if (rules.isNotEmpty) 'style': rules.join(';')};
}

/// A text of a block that the editor writes ([BlockRenderContext.editText])
/// and formats ([formattedStyle]) where it is: every text of a block takes
/// a format (owner, 2026-12-10, on one that had none: «acá ni siquiera
/// aparece ninguna opción»). In the theme's body font, or its heading font
/// ([heading]).
Map<String, String> writtenText(
  BlockRenderContext context,
  List<String> keys,
  Object? formatting, {
  required int weight,
  required double fontSize,
  required double lineHeight,
  bool heading = false,
  bool responsiveSize = false,
  bool scaledSize = false,
  List<String> collection = const [],
  int index = 0,
}) => {
  ...context.editText(keys, collection: collection, index: index),
  ...formattedStyle(
    formatting,
    context: context,
    family: heading ? context.theme.headingFont : context.theme.bodyFont,
    weight: weight,
    fallback: heading ? 'var(--head)' : 'var(--body)',
    fontSize: fontSize,
    lineHeight: lineHeight,
    responsiveSize: responsiveSize,
    scaledSize: scaledSize,
  ),
};

/// [TextFormatting.applyTo] as declarations over a preset's own style
/// ([family] at [weight]): the theme's text style it names (`textStyle`,
/// [WebsiteTextStyle]: family, weight, size, line height, spacing and case,
/// the page's `--ts-*` variables), then bold, the weight, italic,
/// underline, the size and line height (the preset's or the style's height
/// multiplier unless the editor set one), color (a theme color by
/// `colorRole`, [WebsiteTextColorRole], over `textColor`), letter spacing
/// and family. A family Flutter can only draw at its regular instance
/// (Oswald's variable file) is emboldened from 600 up
/// (`-webkit-text-stroke`, as the hero); any other draws its own weight.
///
/// The editor's page draws a change with a copy of this
/// (`draftFormattingScript`, held to it by `text_formatting_parity_test`).
///
/// A size over [largeTextSize] is never wider than the window lets it be
/// (12 % of it): what fills a title on a computer does not fit a phone, and
/// the size is one for both unless the editor sets the phone's own.
const largeTextSize = 40.0;

List<String> textFormattingCss(
  Map<String, dynamic> formatting, {
  required WebsiteThemeRoles theme,
  required String family,
  required int weight,
  required String fallback,
  required double fontSize,
  required double lineHeight,

  /// The preset's size changes with the width (a block title): an authored
  /// height alone is then a multiplier of whichever size is drawn.
  bool responsiveSize = false,

  /// The text goes with its block's height (`--ct`, the gallery's ribbon):
  /// an authored size does too.
  bool scaledSize = false,
}) {
  double? number(Object? raw) =>
      raw is num && raw.toDouble().isFinite ? raw.toDouble() : null;
  final style = WebsiteTextStyle.fromStorage(
    formatting[WebsiteTextFormattingKeys.textStyle],
  );
  final baseFamily = style == null
      ? family
      : style.usesHeadingFont
      ? theme.headingFont
      : theme.bodyFont;
  final baseFallback = style == null
      ? fallback
      : style.usesHeadingFont
      ? 'var(--head)'
      : 'var(--body)';
  final baseWeight = style?.weight ?? weight;
  final weightIndex = formatting['fontWeight'];
  final authoredWeight = formatting['bold'] == true
      ? 700
      : weightIndex is int && weightIndex >= 0 && weightIndex < 9
      ? (weightIndex + 1) * 100
      : null;
  final effectiveWeight = authoredWeight ?? baseWeight;
  final size = number(formatting['fontSize']);
  final sized = size != null && size > 0;
  final height = number(formatting['lineHeight']);
  final color = formatting['textColor'];
  final role = WebsiteTextColorRole.fromStorage(
    formatting[WebsiteTextFormattingKeys.colorRole],
  );
  final spacing = number(formatting['letterSpacing']);
  final authoredFamily = (formatting['fontFamily'] ?? '').toString().trim();
  final safeFamily =
      authoredFamily.isNotEmpty &&
      !authoredFamily.contains(RegExp(r'[";{}<>\\]'));
  final drawnFamily = safeFamily ? authoredFamily : baseFamily;
  final regularOnly = storefrontFontDrawsRegularOnly(drawnFamily);
  final align = switch (formatting['textAlign']) {
    'left' => 'left',
    'center' => 'center',
    'end' || 'right' => 'right',
    'justify' => 'justify',
    _ => null,
  };
  // The box the words fall into place in, centered where they are.
  final box = WebsiteTextFormattingKeys.boxWidthOf(formatting);
  return [
    if (box != null) ...[
      'width:min(${scaledSize ? 'calc(${_px(box)} * var(--ct,1))' : _px(box)},100%)',
      'max-width:none',
      'flex:0 1 auto',
      'margin-inline:${switch (align) {
        'center' => 'auto',
        'right' => 'auto 0',
        null => 'var(--bx,0)',
        _ => '0',
      }}',
    ],
    if (align != null) 'text-align:$align',
    if (style != null) 'font-family:$baseFallback',
    if (authoredWeight != null ||
        baseWeight != 400 ||
        safeFamily ||
        style != null)
      ...regularOnly
          ? [
              'font-weight:400',
              if (effectiveWeight >= 600)
                '-webkit-text-stroke:.032em currentColor'
              else if (style != null || authoredWeight != null)
                '-webkit-text-stroke:0',
            ]
          : ['font-weight:$effectiveWeight'],
    if (formatting['italic'] == true) 'font-style:italic',
    if (formatting['underline'] == true) 'text-decoration:underline',
    if (sized)
      switch ((
        scaledSize ? 'calc(${_px(size)} * var(--ct,1))' : _px(size),
        size > largeTextSize,
      )) {
        (final drawn, true) => 'font-size:min($drawn,12vw)',
        (final drawn, false) => 'font-size:$drawn',
      }
    else if (style != null)
      scaledSize
          ? 'font-size:calc(var(${style.cssVariable}) * var(--ct,1))'
          : 'font-size:var(${style.cssVariable})',
    if (style != null && !sized)
      height == null && !scaledSize
          ? 'line-height:var(${style.cssVariable}-lh)'
          : 'line-height:${_num(height ?? style.lineHeight)}'
    else if (sized && (scaledSize || size > largeTextSize))
      'line-height:${_num(height ?? style?.lineHeight ?? lineHeight)}'
    else if (sized || height != null)
      responsiveSize && !sized
          ? 'line-height:${_num(height!)}'
          : 'line-height:'
                '${((sized ? size : fontSize) * (height ?? style?.lineHeight ?? lineHeight)).round()}px',
    if (style != null)
      'text-transform:${style.uppercase ? 'uppercase' : 'none'}',
    if (role != null)
      'color:${role.css}'
    else if (color is int)
      'color:${WebsiteRgba.fromArgb(color).css}',
    if (spacing != null)
      'letter-spacing:${_px(spacing)}'
    else if (style != null)
      'letter-spacing:${style.letterSpacingEm == 0 ? '0' : '${_num(style.letterSpacingEm)}em'}',
    if (safeFamily) 'font-family:"$authoredFamily",$baseFallback',
  ];
}

/// A text's words: a link when its formatting has one a visitor may follow
/// (`linkUrl`), in the text's own look; the words alone otherwise.
Component formattedWords(
  BlockRenderContext context,
  String text,
  Object? formatting,
) {
  final href = context.linkOf(formatting);
  return href == null
      ? Component.text(text)
      : a(classes: 'ft-a', href: href, [Component.text(text)]);
}

/// The standalone button (`_buildButton`): the theme's button across the
/// block's width, filled with the accent or drawn in it, and absent when it
/// has no destination a visitor may follow. It grows a little under the
/// pointer (`HoverScale`).
class _ButtonBlock extends StatelessComponent {
  const _ButtonBlock(this.composed, this.context);

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final action = WebsiteActionValue.resolvePrimary(
      composed.data,
      labelKeys: WebsiteButtonFields.button.label,
      hrefKeys: WebsiteButtonFields.button.href,
      variantKeys: WebsiteButtonFields.button.variant,
      sizeKeys: WebsiteButtonFields.button.size,
      defaultLabel: 'Botón',
      defaultVariant: WebsiteActionVariant.fromStorage(
        composed.data['style']?.toString(),
      ),
    );
    final href = action == null ? null : context.publicHref(action.href);
    if (action == null || href == null) return Component.fragment(const []);
    return a(
      classes: [
        'w-btn b-blk ${action.variant.name}',
        ?action.size?.cssClass,
      ].join(' '),
      href: href,
      attributes: context.editButton(
        WebsiteButtonFields.button,
        composed.data,
        looks: websiteButtonLooks,
      ),
      [.text(action.label)],
    );
  }
}

/// `_buildDivider`: a line as thick as the block says (1 to 12), a share of
/// the width (10 % to all of it) and centered, in its color.
class _DividerBlock extends StatelessComponent {
  const _DividerBlock(this.composed);

  final ComposedBlock composed;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final thickness = (_number(data['thickness']) ?? 1).clamp(1.0, 12.0);
    final share = (_number(data['widthPct']) ?? 1).clamp(0.1, 1.0);
    final color =
        flutterHexColor((data['color'] ?? '#E0E0E0').toString()) ??
        WebsiteRgba.fromArgb(0xFFE0E0E0);
    return div(
      classes: 'dv',
      attributes: {
        'role': 'separator',
        'style':
            'width:${_num(share * 100)}%;height:${_px(thickness)};'
            'background:${color.css}',
      },
      const [],
    );
  }
}

/// `#RRGGBB` or `#AARRGGBB` (alpha first), the only colors the blocks' own
/// parsers in Flutter read (`_parseHexColor`, the CTA's `_parseColor`).
WebsiteRgba? flutterHexColor(String raw) {
  var hex = raw.trim().replaceAll('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : WebsiteRgba.fromArgb(value);
}

/// `website_hero_block_content.dart`: the photo or the dark fallback, the
/// overlay, and the title, subtitle and button centered (or to one side).
class _HeroBlock extends StatelessComponent {
  const _HeroBlock(this.composed, this.context);

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final theme = context.theme;
    final rawTitle = (data['title'] ?? 'Bienvenido').toString();
    final title = rawTitle.trim().isEmpty ? 'Título' : rawTitle.trim();
    final subtitle = (data['subtitle'] ?? '').toString().trim();
    final action = resolveWebsiteHeroAction(data);
    final href = action == null ? null : context.publicHref(action.href);
    final image = _firstString(data, const ['imageUrl', 'backgroundImage']);
    final alt =
        _firstString(data, const [
          'imageAltText',
          'backgroundImageAltText',
          'altText',
        ]) ??
        '';
    final showOverlay = data['showOverlay'] != false;
    final opacity = (_number(data['overlayOpacity']) ?? 0.5).clamp(0.0, 1.0);
    final overlay = WebsiteRgba.fromArgb(
      parseWebsiteThemeColorValue(data['overlayColor']?.toString() ?? '') ??
          0xFF000000,
    );
    final configuredHeight = _number(data['blockHeight']);
    final alignment = switch (data['alignment']
        ?.toString()
        .trim()
        .toLowerCase()) {
      'left' => 'start',
      'right' => 'end',
      _ => 'center',
    };
    final vertical = switch (data['verticalAlignment']
        ?.toString()
        .trim()
        .toLowerCase()) {
      'top' => 'start',
      'bottom' => 'end',
      _ => null,
    };
    final focalX =
        ((_number(data['focalPointX']) ?? 0.5).clamp(0.0, 1.0)) * 100;
    final focalY =
        ((_number(data['focalPointY']) ?? 0.5).clamp(0.0, 1.0)) * 100;

    return section(
      classes: [
        'hero-blk',
        if (configuredHeight == null || configuredHeight <= 0)
          data['isFullScreen'] == true ? 'screen' : 'auto',
      ].join(' '),
      attributes: {
        if (configuredHeight != null && configuredHeight > 0)
          'style': 'height:${_px(configuredHeight)}',
        ...context.sizeHints(
          unsized: data['isFullScreen'] == true ? 'screen' : 'auto',
          height: true,
        ),
      },
      [
        if (image != null && image.trim().isNotEmpty)
          img(
            classes: 'hero-img',
            src: image.trim(),
            alt: alt,
            attributes: {
              ...context.photo(image.trim(), [
                PhotoPlace.window(1, height: configuredHeight ?? 520),
              ]),
              'style': 'object-position:${_num(focalX)}% ${_num(focalY)}%',
              'fetchpriority': 'high',
              ...context.editImage(WebsiteImageFields.hero),
            },
          )
        else
          div(classes: 'hero-fallback', const []),
        // In the draft the layer is there at zero too, for its «Capa» to be
        // dragged into view.
        if ((showOverlay && opacity > 0) || context.draft)
          div(
            classes: 'hero-ov',
            attributes: {
              'style':
                  'background:linear-gradient('
                  '${overlay.withAlpha((showOverlay ? opacity : 0) * 0.5).css},'
                  '${overlay.withAlpha((showOverlay ? opacity : 0) * 0.8).css})',
              ...context.editVeil(
                'background:linear-gradient('
                '${overlay.cssWithAlpha('{0.5}')},'
                '${overlay.cssWithAlpha('{0.8}')})',
              ),
            },
            const [],
          ),
        div(
          classes: 'hero-in',
          attributes: {'data-align': alignment, 'data-valign': ?vertical},
          [
            h2(
              classes: 'hero-t',
              attributes: {
                ...context.editText(const ['title']),
                ...formattedStyle(
                  data['titleFormatting'],
                  context: context,
                  family: theme.headingFont,
                  weight: 900,
                  fallback: 'var(--head)',
                  fontSize: theme.headingSize,
                  lineHeight: 1.12,
                  responsiveSize: true,
                ),
              },
              [formattedWords(context, title, data['titleFormatting'])],
            ),
            if (subtitle.isNotEmpty)
              p(
                classes: 'hero-s',
                attributes: {
                  ...context.editText(const ['subtitle']),
                  ...formattedStyle(
                    data['subtitleFormatting'],
                    context: context,
                    family: theme.bodyFont,
                    weight: 600,
                    fallback: 'var(--body)',
                    fontSize: theme.bodySize,
                    lineHeight: 1.33,
                  ),
                },
                [formattedWords(context, subtitle, data['subtitleFormatting'])],
              ),
            if (action != null && href != null)
              a(
                classes: [
                  'w-btn on-dark ${action.variant.name}',
                  ?action.size?.cssClass,
                ].join(' '),
                href: href,
                attributes: context.editButton(
                  WebsiteButtonFields.hero,
                  data,
                  looks: websiteButtonLooks,
                ),
                [.text(action.label)],
              ),
          ],
        ),
      ],
    );
  }
}

/// `website_contact_block_content.dart`: the title and subtitle centered,
/// then the contact card (the block's data, or the store's settings), the
/// form and the map, laid out by the width the block has.
class _ContactBlock extends StatelessComponent {
  const _ContactBlock(this.composed, this.context);

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final rawTitle = (data['title'] ?? 'Contáctanos').toString().trim();
    final title = rawTitle.isEmpty ? 'Contáctanos' : rawTitle;
    final subtitle = (data['subtitle'] ?? '').toString().trim();
    final facts = resolveWebsiteContactBlockFacts(
      data,
      site: context.siteContact,
    );
    final showForm = data['showForm'] != false;
    final showMap = data['showMap'] == true;
    final mapUrl = (data['mapUrl'] ?? '').toString().trim();
    final mapHref = showMap ? context.publicHref(mapUrl) : null;
    final cards = <Component>[
      if (facts.hasAny)
        div(classes: 'c-card info', [
          h3([.text('Información de contacto')]),
          if (facts.phone.isNotEmpty)
            _detail(
              mdPhone,
              'Teléfono',
              facts.phone,
              'tel:${_digits(facts.phone)}',
            ),
          if (facts.email.isNotEmpty)
            _detail(
              mdEmailOutlined,
              'Correo',
              facts.email,
              'mailto:${facts.email}',
            ),
          if (facts.address.isNotEmpty)
            _detail(mdLocationOnOutlined, 'Dirección', facts.address, null),
        ]),
      if (showForm)
        div(classes: 'c-card form', [
          h3([.text('Envíanos un mensaje')]),
          for (final name in const ['Nombre', 'Correo electrónico'])
            label(classes: 'c-field', [
              span([.text(name)]),
              const input(disabled: true),
            ]),
          label(classes: 'c-field', [
            span([.text('Mensaje')]),
            const textarea([], rows: 4, disabled: true),
          ]),
          button(
            classes: 'c-send',
            attributes: {'disabled': ''},
            [.text('Enviar consulta')],
          ),
        ]),
      if (showMap)
        div(classes: 'c-card map', [
          h3([.text('Cómo llegar')]),
          div(classes: 'c-map', [
            RawText(materialIcon(mdMapOutlined, size: 64)),
          ]),
          if (mapHref != null)
            a(classes: 'c-map-link', href: mapHref, [
              RawText(materialIcon(mdArrowOutward, size: 18)),
              .text('Abrir mapa'),
            ]),
        ]),
    ];
    return section(classes: 'contact-blk', [
      div(classes: 'contact-in', [
        h2(
          classes: 'contact-t',
          attributes: writtenText(
            context,
            const ['title'],
            data['titleFormatting'],
            heading: true,
            weight: 600,
            fontSize: 40,
            lineHeight: 1.12,
            responsiveSize: true,
          ),
          [formattedWords(context, title, data['titleFormatting'])],
        ),
        if (subtitle.isNotEmpty)
          p(
            classes: 'contact-s',
            attributes: writtenText(
              context,
              const ['subtitle'],
              data['subtitleFormatting'],
              weight: 400,
              fontSize: 17,
              lineHeight: 1.45,
            ),
            [formattedWords(context, subtitle, data['subtitleFormatting'])],
          ),
        if (cards.isNotEmpty)
          div(
            classes: 'contact-cards',
            attributes: {'data-count': '${cards.length}'},
            cards,
          ),
      ]),
    ]);
  }

  Component _detail(String icon, String label, String value, String? href) {
    return div(classes: 'c-detail', [
      RawText(materialIcon(icon, size: 22)),
      div([
        p(classes: 'c-label', [.text(label)]),
        if (href == null)
          p(classes: 'c-value', [.text(value)])
        else
          p(classes: 'c-value', [
            a(href: href, [.text(value)]),
          ]),
      ]),
    ]);
  }

  static String _digits(String phone) =>
      phone.replaceAll(RegExp(r'[^\d+]'), '');
}

const _content = HtmlEscape(HtmlEscapeMode.element);
const _attribute = HtmlEscape(HtmlEscapeMode.attribute);

String? _firstString(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final value = data[key];
    if (value != null) return value.toString();
  }
  return null;
}

double? _number(Object? raw) {
  final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
  return value != null && value.isFinite ? value : null;
}

String _num(double value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(2);

String _px(double value) => '${_num(value)}px';
