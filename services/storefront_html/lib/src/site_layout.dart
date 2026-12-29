import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_models.dart';
import 'package:vinabike_public_core/modules/website/models/website_part_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_texts.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/header_menu_help.dart';
import 'package:vinabike_public_core/public_store/models/public_business_hours.dart';
import 'package:vinabike_public_core/public_store/models/public_checkout_capabilities.dart';
import 'package:vinabike_public_core/public_store/models/public_payment_claims.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';
import 'package:vinabike_public_core/public_store/seo/public_business_identity.dart';
import 'package:vinabike_public_core/public_store/seo/public_business_structured_data.dart';
import 'package:vinabike_public_core/public_store/seo/public_page_structured_data.dart';
import 'package:vinabike_public_core/public_store/seo/public_product_structured_data.dart';
import 'package:vinabike_public_core/public_store/utils/social_url.dart';
import 'package:vinabike_public_core/shared/models/public_product_visibility_policy.dart';

import 'block_measures.dart';
import 'material_icons.dart';
import 'mega_menu_view.dart';
import 'part_text.dart';
import 'phone_menu_view.dart';
import 'search_overlay_view.dart';
import 'shared_files.dart';
import 'site_header_look.dart';
import 'storefront_css.dart';
import 'storefront_fonts.dart';
import 'storefront_shell.dart';

/// The brand's square icon Hosting serves from `web/icons` (192 px).
const storeIconPath = '/icons/Icon-192.png';

/// The next page starts arriving before the click (Speculation Rules, read
/// by Chrome, Edge and the Android browsers built on them; the others
/// ignore the block). With `moderate` the browser asks for a link's page
/// when the pointer rests on it for 200 ms or, on a phone, when the visitor
/// stops scrolling near it: the wait for the page (most of what a visitor
/// far from the server feels, 2026-11-28) is spent while they decide.
///
/// Only read, never drawn (`prefetch`, not `prerender`): no script of the
/// next page runs before the visit, so nothing is measured twice. The
/// visitor's own pages (cart, checkout, quote, order, account) are left
/// out: they are read when asked for.
const nextPageSpeculationRules =
    '{"prefetch":[{"where":{"and":['
    '{"href_matches":"/*"},'
    '{"not":{"href_matches":["/carrito*","/checkout*","/cotizacion*",'
    '"/pedido/*","/cuenta*","/auth/*","/buscar*","/app/*","/_html/*"]}},'
    '{"not":{"selector_matches":"[target=_blank],[download]"}}'
    ']},"eagerness":"moderate"}]}';

/// What one page says about itself in its `<head>`.
class PageMeta {
  const PageMeta({
    required this.title,
    required this.description,
    required this.canonicalUrl,
    required this.indexable,
    this.ogType = 'website',
    this.imageUrl = '',
    this.preloadImage,
    this.preloadImageMedia,
    this.structuredData = const [],
    this.preloadHeadingFont = false,
    this.styles = '',
    this.siteStyles = const [],
    this.overlayHeader = false,
    this.overlayHeaderMedia,
  });

  final String title;
  final String description;
  final String canonicalUrl;
  final bool indexable;
  final String ogType;

  /// The photo of what this page is about: the product's, a category's hero
  /// or first product, the one the editor gave it. A shared link shows it and
  /// Google is told it is the page's (`withPublicPagePhoto`): one owner, so
  /// the two never differ. Empty on a page without one: a shared link then
  /// shows the site's ([StorefrontShell.shareImage]) and Google chooses.
  final String imageUrl;
  final ({String src, String? srcset, String? sizes})? preloadImage;

  /// The widths at which [preloadImage] is on screen, as a media query;
  /// `null` is every width. A picture only a phone draws is fetched ahead
  /// only there.
  final String? preloadImageMedia;
  final List<Map<String, dynamic>> structuredData;

  /// The heading font (172 KB for Oswald) draws the price of a product page
  /// at first sight; a catalog page uses only the body font, and preloading
  /// the other one took bandwidth from its first photo (2026-10-05).
  final bool preloadHeadingFont;

  /// The page's own rules after the shared stylesheet: an editor page's
  /// theme colors and its blocks.
  final String styles;

  /// The page's rules that change only with the site's theme, as files
  /// ([siteStylesheet]): linked after the theme's values and before
  /// [styles], where they were inline until 2026-12-05, so the cascade is
  /// the same. The editor's draft carries them inline.
  final List<SharedFile> siteStyles;

  /// The header floats over the page's first block, clear with a dark veil
  /// until the page scrolls 50 px (`_StickyHeaderScaffold` with
  /// `allowOverlayAtTop`, which the store gives only to its home).
  final bool overlayHeader;

  /// The widths at which the header floats ([overlayHeader]), as a media
  /// query; `null` is every width. A guide that opens with a carousel only
  /// a phone draws floats its header there, and on every other screen keeps
  /// the painted header above its title.
  final String? overlayHeaderMedia;
}

/// Request facts every page needs.
class PageContext {
  const PageContext({
    required this.shell,
    required this.tenantId,
    required this.fallbackOrigin,
    required this.path,
    required this.hidden,
    this.query = '',
    this.supabaseUrl = '',
    this.publishableKey = '',
    this.draft = false,
    this.showsHidden = false,
    this.searchOrigin = '',
    required this.now,
  });

  final StorefrontShell shell;

  /// The moment the visit is served at, once for the whole page: what the
  /// blocks' and slides' dates are read against (R-42).
  final DateTime now;
  final String tenantId;
  final String fallbackOrigin;

  /// The public path being served, without the hidden prefix.
  final String path;

  /// The request's query, as sent.
  final String query;

  /// The public URL being served, without the hidden prefix.
  Uri get uri => Uri(path: path, query: query.isEmpty ? null : query);

  /// Served under `/_html` next to the Flutter page it mirrors: never
  /// indexed, never measured.
  final bool hidden;

  String get storeUrl => shell.storeOrigin(fallbackOrigin);

  /// Where the search box reads its suggestions; empty for this origin
  /// (`StorefrontConfig.searchOrigin`).
  final String searchOrigin;

  /// Where the browser reaches Supabase with the publishable key, as the
  /// Flutter store does: the customer's session (header, checkout, order).
  final String supabaseUrl;
  final String publishableKey;

  /// The editor's draft (`POST /editor/borrador`): one page in one answer,
  /// never measured nor kept.
  final bool draft;

  /// The draft while the operator edits (not «Ver como cliente»): blocks
  /// the store does not show are drawn veiled, as the canvas edits them, and
  /// what a click picks is named on the page ([pick]).
  final bool showsHidden;

  /// In the editor's draft, the attributes that make an element the part
  /// [selectionId] names (a block's id, `header`, `footer`, a catalog or
  /// product page section), called [label] as on the canvas: a click on it
  /// selects that part in the panel.
  Map<String, String> pick(
    String selectionId,
    String label, {
    WebsitePagePart? part,
  }) => showsHidden
      ? {
          'data-block-id': selectionId,
          'data-block-label': label,
          // The header's and the footer's sizes are dragged as a block's,
          // and those of a page that is not made of blocks.
          if (WebsiteSitePart.of(selectionId) case final part?)
            'data-vb-measures': sitePartHandles(part)
          else if (part != null)
            'data-vb-measures': pagePartHandles(part),
        }
      : const {};
}

/// The whole document around a page's content.
Component sitePage({
  required PageContext context,
  required PageMeta meta,
  required List<Component> content,
  List<Component> afterFooter = const [],

  /// Scripts that use what the page script sets up (`window.vinabikeCart`),
  /// so they run after it.
  List<Component> pageScripts = const [],

  /// Flutter's pages that scroll on their own (`_buildPageNoScroll`: the
  /// customer portal) show no store footer.
  bool showFooter = true,

  /// What the page's content carries for all of it ([PageHeading.style]).
  String? contentStyle,
}) {
  final s = context.shell;
  final roles = WebsiteThemeRoles.resolve(s.setting);
  final indexable = meta.indexable && !context.hidden;
  final menuColors = headerMenuPalette(s, roles);
  final headerLook = SiteHeaderLook.of(s.setting);
  final menus = s
      .menuFor(MenuLocation.header, mobile: false, storeUrl: context.storeUrl)
      .any((item) => item.children.any((c) => c.isVisible && c.showOnDesktop));
  final stylesheet = sharedStylesheet(
    lightMenuSurface: menuColors.surfaceLight,
    menus: menus,
  );
  final business = _businessNode(context);
  final shareImage = meta.imageUrl.isNotEmpty ? meta.imageUrl : s.shareImage;
  return Document(
    lang: 'es-CL',
    // No <base>: it would turn in-page anchors into links to the home.
    base: null,
    title: meta.title,
    meta: {
      'description': meta.description,
      // A large preview lets Google show the page's photo at full width in
      // results and Discover; without it the size is Google's choice.
      'robots': indexable
          ? 'index,follow,max-image-preview:large'
          : 'noindex,follow',
      'theme-color': s.primaryColor,
    },
    head: [
      link(rel: 'canonical', href: meta.canonicalUrl),
      // The photos come from there: the connection is ready when the first
      // one is asked for (0.1 to 0.3 s on a phone).
      if (Uri.tryParse(context.supabaseUrl) case final photos?
          when photos.hasAuthority)
        link(rel: 'preconnect', href: photos.origin),
      // The brand's icons, the files `web/index.html` declares for the
      // Flutter store: the tab and the search result show them (2026-10-24;
      // the server pages had none, and `/favicon.ico` answered 404).
      Component.element(
        tag: 'link',
        attributes: {
          'rel': 'icon',
          'type': 'image/png',
          'sizes': '192x192',
          'href': storeIconPath,
        },
      ),
      // The tab icon. Chrome scores every candidate against 16 and 32 px
      // and downloads one: with only 16 and 192 the 16 won by exact match
      // and a Retina screen showed it stretched to double (dueño,
      // 2026-11-13: «se empezó a ver tan pixeleado»). The 32 px file wins
      // now; 48 and 64 serve the denser screens and Windows.
      for (final size in const [32, 48, 64])
        Component.element(
          tag: 'link',
          attributes: {
            'rel': 'icon',
            'type': 'image/png',
            'sizes': '${size}x$size',
            'href': '/favicon-$size.png',
          },
        ),
      Component.element(
        tag: 'link',
        attributes: {
          'rel': 'icon',
          'type': 'image/png',
          'sizes': '16x16',
          'href': '/favicon.png',
        },
      ),
      link(rel: 'apple-touch-icon', href: storeIconPath),
      _property('og:type', meta.ogType),
      _property('og:url', meta.canonicalUrl),
      _property('og:title', meta.title),
      _property('og:description', meta.description),
      _property('og:site_name', s.storeName),
      _property('og:locale', 'es_CL'),
      if (shareImage.isNotEmpty) _property('og:image', shareImage),
      _name('twitter:card', 'summary_large_image'),
      _name('twitter:title', meta.title),
      _name('twitter:description', meta.description),
      if (shareImage.isNotEmpty) _name('twitter:image', shareImage),
      if (meta.preloadHeadingFont)
        _preload(storefrontLatinFontUrl(_fontFile(s.headingFont)), 'font'),
      if (meta.preloadImage case final image?)
        Component.element(
          tag: 'link',
          attributes: {
            'rel': 'preload',
            'as': 'image',
            'href': image.src,
            'imagesrcset': ?image.srcset,
            'imagesizes': ?image.sizes,
            'media': ?meta.preloadImageMedia,
            'fetchpriority': 'high',
          },
        ),
      // The rules every page shares, as a file the browser keeps
      // ([SharedFile]); the editor's draft carries them inline, as it did.
      if (!context.draft) link(rel: 'stylesheet', href: stylesheet.path),
      Component.element(
        tag: 'style',
        children: [
          if (context.draft) RawText(stylesheet.text),
          RawText(
            storefrontThemeCss(
              primary: s.primaryColor,
              accent: s.accentColor,
              headingFont: s.headingFont,
              bodyFont: s.bodyFont,
              onSurface: roles.onSurface.css,
              onSurfaceVariant: roles.onSurfaceVariant.css,
              outlineVariant: roles.outlineVariant.css,
              measures: [
                websiteSiteMeasuresCss(s.setting),
                headerLook.css,
              ].where((css) => css.isNotEmpty).join(';'),
            ),
          ),
          if (productPageColorsCss(s.setting) case final own
              when own.isNotEmpty)
            RawText(own),
          if (menus) RawText(headerMenuThemeCss(menuColors)),
          if (meta.overlayHeader)
            if (meta.overlayHeaderMedia case final media?)
              RawText(floatingHeaderCssAt(media)),
          RawText(SiteFooter.wrapCss(s)),
          if (context.draft)
            for (final file in meta.siteStyles) RawText(file.text),
          // After the site's files when there are any: the same order as
          // when they were all here.
          if (meta.styles.isNotEmpty &&
              (context.draft || meta.siteStyles.isEmpty))
            RawText(meta.styles),
        ],
      ),
      if (!context.draft && meta.siteStyles.isNotEmpty) ...[
        for (final file in meta.siteStyles)
          link(rel: 'stylesheet', href: file.path),
        if (meta.styles.isNotEmpty)
          Component.element(tag: 'style', children: [RawText(meta.styles)]),
      ],
      for (final data in [
        business,
        ...withPublicPagePhoto(
          meta.structuredData,
          pageUrl: meta.canonicalUrl,
          pageName: meta.title,
          photoUrl: meta.imageUrl,
        ),
      ])
        // Escaped by the shared encoder: no «<» can close the script.
        script(
          attributes: {'type': 'application/ld+json'},
          content: encodeStructuredDataForHtml(data),
        ),
      if (!context.hidden && s.googleAnalyticsId != null)
        script(
          content: measurementScript(
            gaId: s.googleAnalyticsId!,
            storeHost: s.canonicalHost(context.fallbackOrigin),
            pixelId: s.setting('seo_fb_pixel_id'),
          ),
        ),
      if (!context.hidden && !context.draft)
        script(
          attributes: {'type': 'speculationrules'},
          content: nextPageSpeculationRules,
        ),
    ],
    body: Component.fragment([
      a(classes: 'skip', href: '#contenido', [.text('Ir al contenido')]),
      SiteHeader(
        context,
        look: headerLook,
        overlay: meta.overlayHeader && headerLook.floats,
        overlayMedia: meta.overlayHeaderMedia,
      ),
      searchOverlay(
        offersOutOfStock: PublicProductVisibilityPolicy.offersOutOfStockSearch(
          context.shell.settings,
        ),
        api: context.searchOrigin,
      ),
      main_(id: 'contenido', attributes: {'style': ?contentStyle}, content),
      if (showFooter) SiteFooter(context),
      ...afterFooter,
      a(
        classes: 'chat-fab',
        href: '/cuenta/chats',
        attributes: {'aria-label': 'Conversar con ${s.storeName}'},
        [RawText(materialIcon(mdChat))],
      ),
      script(content: _bodyData(context)),
      // Where they ran inline and in the same order, so a page's own scripts
      // after them still find what they set up.
      for (final file in sharedScripts(menus: menus))
        sharedScriptTag(context, file),
      ...pageScripts,
    ]),
  );
}

/// A shared script where it runs: linked as its file ([SharedFile]), or
/// inline in the editor's draft, as it was.
Component sharedScriptTag(PageContext context, SharedFile file) =>
    context.draft ? script(content: file.text) : script(src: file.path);

/// Sets the cart identity on the body before the page script reads it: the
/// tenant and `flutter.public_store_cart_v2.<base64url(tenant)>`, the key
/// Flutter's `SharedPreferencesCartStore.storageKeyForTenant` builds.
String _bodyData(PageContext context) {
  final key =
      'flutter.public_store_cart_v2.${base64Url.encode(utf8.encode(context.tenantId))}';
  return '${context.showsHidden ? 'document.body.dataset.editing="1";' : ''}'
      'document.body.dataset.tenant=${jsonEncode(context.tenantId)};'
      'document.body.dataset.cartKey=${jsonEncode(key)};'
      'document.body.dataset.sbUrl=${jsonEncode(context.supabaseUrl)};'
      'document.body.dataset.sbKey=${jsonEncode(context.publishableKey)};';
}

/// The `BikeStore` node every public page carries, as the Flutter store's
/// `index.html` has it after the build completes it.
Map<String, dynamic> _businessNode(PageContext context) {
  final s = context.shell;
  final logo = storefrontFirstLogoSource(
    configuredUrl: s.settings['logo_url'] ?? '',
    tenantId: context.tenantId,
  );
  final storeUrl = context.storeUrl;
  return completePublicBusinessStructuredData(
    buildPublicBusinessIdentity(s.settings),
    logoUrl: logo.isEmpty || logo.startsWith('https://')
        ? logo
        : '$storeUrl/$logo',
    imageUrl: s.setting('seo_og_image'),
    mapUrl: s.setting(
      'seo_google_maps_url',
      s.setting('business_google_maps_url', s.setting('google_maps_url')),
    ),
    hours: parsePublicBusinessHours(s.setting('business_hours_json')),
    returnPolicyUrl: s.pagePublication.isPublishedPath('/devoluciones')
        ? '$storeUrl/devoluciones'
        : '',
  );
}

/// The desktop menu only while it fits (2026-11-21). From 1080 px the bar
/// shows the whole menu; when the menu and the 24 px between its last entry
/// and the tools are longer than the room the logo and the tools leave
/// (eight entries need ~1310 px), its entries come closer, down to 10 px
/// between them (`--hd-fit`, 2026-12-10: the menu fits the bar it is in, so
/// a 1280 px laptop keeps it). Only when that is not enough, the page is
/// marked `menu-compact` and the bar turns compact, as on a phone, instead
/// of the menu running under the search and the cart. Measured while the
/// page is parsed, again when the fonts arrive and on every resize; without
/// scripts the bar stays as it was.
const _menuFitScript =
    '(function(h){var r=document.documentElement,n=h.querySelector("nav.menu"),'
    'u=n&&n.querySelector(":scope>ul");if(!u)return;function f(){'
    'var s=r.style,o,g;r.classList.remove("menu-compact");'
    's.removeProperty("--hd-fit");if(innerWidth<1080)return;'
    'o=u.scrollWidth+24-n.clientWidth;if(o<=0)return;'
    'g=parseFloat(getComputedStyle(u).columnGap)-o/(u.children.length-1||1);'
    'if(g>=10)s.setProperty("--hd-fit",g+"px");'
    'else r.classList.add("menu-compact")}'
    'f();addEventListener("resize",f);addEventListener("vb-patched",f);'
    'document.fonts&&document.fonts.ready.then(f)})'
    '(document.currentScript.parentNode)';

const _overlayHeaderScript =
    '(function(h){function f(){h.classList.toggle("clear",scrollY<=50)}'
    'f();addEventListener("scroll",f,{passive:true})})'
    '(document.currentScript.parentNode)';

/// The texts of the site's header, or of its footer, with the letters a
/// person gave them in the editor; in its draft, each is written where it
/// is.
class _SiteTexts {
  _SiteTexts(PageContext page, WebsiteSitePart part)
    : _shell = page.shell,
      _texts = PartTexts(page, websiteSiteLetters(part, page.shell.setting));

  final StorefrontShell _shell;
  final PartTexts _texts;

  /// The words of the site's setting [key], or its design's.
  String setting(String key) => _shell.setting(key, websiteSiteTexts[key]!);

  /// The attributes of the element that draws [text], of design [fontSize]
  /// at [weight]; its words are kept at [place].
  Map<String, String> of(
    WebsitePartText text,
    WebsiteSiteTextPlace place, {
    int weight = 400,
    required double fontSize,
    double lineHeight = 1.5,
    bool heading = false,
  }) => _texts.of(
    text,
    weight: weight,
    fontSize: fontSize,
    lineHeight: lineHeight,
    heading: heading,
    place: place,
  );

  /// The [words] inside what draws them (a link, a button), whose
  /// attributes ([of]) are [attributes].
  static Component line(Map<String, String> attributes, String words) =>
      attributes.isEmpty
      ? Component.text(words)
      : span(attributes: attributes, [.text(words)]);
}

class SiteHeader extends StatelessComponent {
  const SiteHeader(
    this.page, {
    required this.look,
    this.overlay = false,
    this.overlayMedia,
    super.key,
  });

  final PageContext page;
  final SiteHeaderLook look;

  /// See [PageMeta.overlayHeader].
  final bool overlay;

  /// See [PageMeta.overlayHeaderMedia].
  final String? overlayMedia;

  @override
  Component build(BuildContext context) {
    final s = page.shell;
    final logo = storefrontFirstLogoSource(
      configuredUrl: s.settings['logo_url'] ?? '',
      tenantId: page.tenantId,
    );
    final banner = s.setting('header_show_top_banner') == 'true'
        ? s.setting('top_banner_text')
        : '';
    // The desktop menu as Flutter's header gets it (`forDesktop`); the
    // phone's drawer reads its own projection (`PhoneMenu`).
    final items = s.menuFor(
      MenuLocation.header,
      mobile: false,
      storeUrl: page.storeUrl,
    );
    final phone = PhoneMenu(s, storeUrl: page.storeUrl, path: page.path);
    final help = HeaderMenuHelp.resolve(
      s.setting,
      whatsappDigits: s.whatsappDigits,
      storeName: s.storeName,
    );
    final texts = _SiteTexts(page, WebsiteSitePart.header);
    final letter = websiteSiteMeasure(
      WebsiteSitePart.header,
      'header_letter',
      s.setting,
    );
    Component entry(WebsiteNavigation item) => _SiteTexts.line(
      texts.of(
        WebsitePartText.menuLink,
        WebsiteSiteTextPlace.menu(item.id),
        weight: 500,
        fontSize: letter,
      ),
      item.label,
    );
    return header(
      classes: [
        'top',
        if (overlay) overlayMedia == null ? 'over' : 'over-b',
        if (look.classes.isNotEmpty) look.classes,
      ].join(' '),
      attributes: page.pick('header', 'Encabezado'),
      [
        if (banner.isNotEmpty)
          p(
            classes: 'banner',
            attributes: texts.of(
              WebsitePartText.topBanner,
              const WebsiteSiteTextPlace.setting('top_banner_text'),
              weight: 600,
              fontSize: 13,
              lineHeight: 1.3,
            ),
            [.text(banner)],
          ),
        // Without JavaScript a checkbox opens the phone menu (a sheet from the
        // bottom, as Flutter's); it comes before the sheet for `~`.
        Component.element(
          tag: 'input',
          id: 'menu-toggle',
          classes: 'menu-toggle',
          attributes: {'type': 'checkbox', 'aria-label': 'Abrir el menú'},
        ),
        div(classes: 'wrap bar', [
          a(classes: 'logo', href: '/', [
            // No logo of its own: the store writes its name, as in Flutter.
            if (logo.isEmpty)
              span(classes: 'logo-name', [.text(s.storeName)])
            else
              img(
                src: logo.startsWith('http') ? logo : '/$logo',
                alt: s.storeName,
                width: 150,
                height: 40,
              ),
          ]),
          // The full menu, from 1.080 px (`PublicStoreHeaderGeometry`).
          nav(
            classes: 'menu',
            attributes: {'aria-label': 'Principal'},
            [
              ul([for (final item in items) ?_menuItem(item, entry(item))]),
            ],
          ),
          div(classes: 'tools', [
            // The search box over the page (`searchOverlay`); without
            // JavaScript, the catalog's search field.
            a(
              href: '/productos#buscar',
              attributes: {
                'aria-label': 'Buscar productos',
                'aria-haspopup': 'dialog',
                'aria-keyshortcuts': '/',
                'data-search-open': '',
              },
              [RawText(materialIcon(mdSearch))],
            ),
            a(
              classes: 'cart-link',
              href: '/carrito',
              attributes: {'aria-label': 'Carrito'},
              [
                RawText(materialIcon(mdCartOutlined)),
                span(
                  classes: 'cart-count',
                  attributes: {'data-cart-count': '', 'hidden': ''},
                  [.text('0')],
                ),
              ],
            ),
            a(classes: 'login', href: '/cuenta/login', [
              RawText(materialIcon(mdPersonOutline)),
              _SiteTexts.line(
                texts.of(
                  WebsitePartText.loginLabel,
                  const WebsiteSiteTextPlace.setting('header_login_label'),
                  weight: 600,
                  fontSize: 13,
                  lineHeight: 18 / 13,
                ),
                texts.setting('header_login_label'),
              ),
            ]),
            _accountMenu(),
            Component.element(
              tag: 'label',
              classes: 'menu-button',
              attributes: {'for': 'menu-toggle', 'title': 'Menú'},
              children: [RawText(materialIcon(mdMenu))],
            ),
          ]),
        ]),
        Component.element(
          tag: 'label',
          classes: 'sheet-scrim',
          attributes: {'for': 'menu-toggle', 'aria-hidden': 'true'},
        ),
        // The phone's menu (`PhoneMenu`). Its levels go in a file of their
        // own, the same for every page of the site; the editor's draft keeps
        // them in the page, as it keeps the shared rules and scripts.
        if (page.draft || phone.levels.isEmpty)
          phone.sheet(help: help)
        else
          AsyncBuilder(
            builder: (_) async =>
                phone.sheet(help: help, levelsFile: await phone.levelsFile()),
          ),
        // Run while the page is parsed, before anything under the header is
        // painted: clear at the top, solid after 50 px of scroll. Without
        // scripts the header stays solid, which is always readable.
        if (overlay) script(content: _overlayHeaderScript),
        // A customer seen on an earlier page shows as signed in from the first
        // paint; the page script confirms it (or reverts) with the base.
        script(content: _accountFirstPaintScript(page)),
        if (items.isNotEmpty) script(content: _menuFitScript),
      ],
    );
  }

  /// `CustomerAccountMenu` signed in: the initial, the first name over «Mi
  /// cuenta» and the portal's sections; the page script fills and opens it.
  Component _accountMenu() => div(
    classes: 'acct',
    attributes: {'data-acct': '', 'hidden': ''},
    [
      button(
        classes: 'acct-btn',
        attributes: {
          'type': 'button',
          'title': 'Mi cuenta',
          'aria-haspopup': 'menu',
          'aria-expanded': 'false',
        },
        [
          span(classes: 'acct-av', attributes: {'data-acct-initial': ''}, []),
          span(classes: 'acct-text', [
            b(attributes: {'data-acct-name': ''}, [.text('Mi cuenta')]),
            Component.element(
              tag: 'small',
              attributes: {'data-acct-sub': '', 'hidden': ''},
              children: [.text('Mi cuenta')],
            ),
          ]),
          RawText(materialIcon(mdArrowDropDown)),
        ],
      ),
      div(
        classes: 'acct-menu',
        attributes: {'role': 'menu', 'hidden': ''},
        [
          for (final (icon, label, href) in _accountItems) ...[
            a(
              classes: 'acct-item',
              href: href,
              attributes: {'role': 'menuitem'},
              [
                RawText(materialIcon(icon, size: 18)),
                span([.text(label)]),
              ],
            ),
            if (href == '/cuenta') hr(),
          ],
          hr(),
          button(
            classes: 'acct-item',
            attributes: {
              'type': 'button',
              'role': 'menuitem',
              'data-act': 'sign-out',
            },
            [
              RawText(materialIcon(mdLogout, size: 18)),
              span([.text('Cerrar sesión')]),
            ],
          ),
        ],
      ),
    ],
  );

  /// `CustomerAccountMenu._items`: the portal's sections, same words.
  static const _accountItems = [
    (mdHomeOutlined, 'Resumen', '/cuenta'),
    (mdReceiptLongOutlined, 'Pedidos', '/cuenta/pedidos'),
    (mdDescriptionOutlined, 'Cotizaciones', '/cuenta/cotizaciones'),
    (mdBuildOutlined, 'Taller', '/cuenta/servicios'),
    (mdPedalBikeOutlined, 'Bicicletas', '/cuenta/bicicletas'),
    (mdChatBubbleOutline, 'Soporte', '/cuenta/chats'),
    (mdPersonOutline, 'Perfil y seguridad', '/cuenta/perfil'),
    (mdLocationOnOutlined, 'Direcciones', '/cuenta/direcciones'),
  ];

  /// Flutter marks an item only on its own page (`matchedLocation == href`),
  /// never a parent of it: `/productos` is not current on a category.
  bool _current(String href) => Uri.parse(href).path == page.path;

  /// A desktop item: its link, or the wide panel or compact list of its
  /// children (`headerMenuItem`).
  Component? _menuItem(WebsiteNavigation item, Component name) {
    if (item.children.any((c) => c.isVisible && c.showOnDesktop)) {
      return headerMenuItem(page.shell, item, name: name);
    }
    final href = page.shell.hrefFor(item);
    if (href == null) return null;
    return li([
      a(
        href: href,
        attributes: {if (_current(href)) 'aria-current': 'page'},
        [name],
      ),
    ]);
  }
}

/// TikTok's mark (Simple Icons, CC0).
const _tiktokIcon =
    '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" '
    'aria-hidden="true"><path d="M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 '
    '1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89'
    '-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 '
    '1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31'
    '-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 '
    '1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 '
    '4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 '
    '1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19'
    '-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z"/>'
    '</svg>';

class SiteFooter extends StatelessComponent {
  const SiteFooter(this.page, {super.key});

  final PageContext page;

  @override
  Component build(BuildContext context) {
    final s = page.shell;
    final phone = s.setting('contact_phone');
    final email = s.setting('contact_email');
    final address = s.setting('contact_address');
    final logo = storefrontFirstLogoSource(
      configuredUrl: s.settings['logo_url'] ?? '',
      tenantId: page.tenantId,
    );
    // Font Awesome's brand glyphs, from the font Flutter already serves.
    final socials = <(String, String?, String)>[
      (
        'Facebook',
        normalizeSocialUrl(
          s.setting('facebook', s.setting('facebook_handle')),
          'https://facebook.com/',
        ),
        '\u{f09a}',
      ),
      (
        'Instagram',
        normalizeSocialUrl(
          s.setting('instagram', s.setting('instagram_handle')),
          'https://instagram.com/',
        ),
        '\u{f16d}',
      ),
      (
        'X',
        normalizeSocialUrl(
          s.setting('twitter', s.setting('twitter_handle')),
          'https://twitter.com/',
        ),
        '\u{e61b}',
      ),
      (
        'YouTube',
        normalizeSocialUrl(
          s.setting('youtube', s.setting('youtube_handle')),
          'https://youtube.com/',
          keepAtPrefix: true,
        ),
        '\u{f167}',
      ),
      (
        'TikTok',
        normalizeSocialUrl(
          s.setting('tiktok', s.setting('tiktok_handle')),
          'https://tiktok.com/@',
        ),
        '',
      ),
      (
        'WhatsApp',
        s.whatsappDigits.isEmpty
            ? null
            : 'https://wa.me/${s.whatsappDigits}?text='
                  '${Uri.encodeComponent('Hola ${s.storeName}, vengo desde el sitio web')}',
        '\u{f232}',
      ),
    ];
    Component logoLink(int height) => a(href: '/', classes: 'foot-logo', [
      if (logo.isEmpty)
        span(classes: 'foot-name', [.text(s.storeName)])
      else
        img(
          src: logo.startsWith('http') ? logo : '/$logo',
          alt: s.storeName,
          height: height,
          loading: MediaLoading.lazy,
        ),
    ]);
    Component socialLinks({required bool round}) =>
        div(classes: round ? 'foot-social round' : 'foot-social', [
          for (final (label, url, glyph) in socials)
            if (url != null)
              a(
                href: url,
                attributes: {
                  'aria-label': label,
                  'title': label,
                  'rel': 'noopener',
                  'target': '_blank',
                },
                [
                  // The brands' font the store serves holds only the glyphs
                  // the app draws, and TikTok's is not one of them.
                  if (glyph.isEmpty)
                    const RawText(_tiktokIcon)
                  else
                    span(
                      classes: 'fab',
                      attributes: {'aria-hidden': 'true'},
                      [.text(glyph)],
                    ),
                ],
              ),
        ]);
    final hasContact = _hasContact(s);
    final texts = _SiteTexts(page, WebsiteSitePart.footer);
    double size(String key) =>
        websiteSiteMeasure(WebsiteSitePart.footer, key, s.setting);
    final wide = size('footer_letter');
    final narrow = size('footer_letter_narrow');
    Component contactLine(String key, String words, double letter) =>
        _SiteTexts.line(
          texts.of(
            WebsitePartText.footContact,
            WebsiteSiteTextPlace.setting(key),
            fontSize: letter,
          ),
          words,
        );
    Component contactList(double letter) => ul(classes: 'contact', [
      if (address.isNotEmpty)
        li([
          RawText(materialIcon(mdLocationOnOutlined, size: 20)),
          span([contactLine('contact_address', address, letter)]),
        ]),
      if (phone.isNotEmpty)
        li([
          RawText(materialIcon(mdPhoneOutlined, size: 20)),
          a(href: 'tel:${phone.replaceAll(' ', '')}', [
            contactLine('contact_phone', phone, letter),
          ]),
        ]),
      if (email.isNotEmpty)
        li(classes: 'mail', [
          RawText(materialIcon(mdEmailOutlined, size: 20)),
          a(href: 'mailto:$email', [
            contactLine('contact_email', email, letter),
          ]),
        ]),
    ]);
    Component link(WebsiteNavigation link, double letter) => _SiteTexts.line(
      texts.of(
        WebsitePartText.footLink,
        WebsiteSiteTextPlace.menu(link.id),
        fontSize: letter,
      ),
      link.label,
    );
    // The columns' titles: an entry of the menu each, and one of the
    // site's.
    Map<String, String> title(WebsiteSiteTextPlace? place, double letter) =>
        place == null
        ? const {}
        : texts.of(
            WebsitePartText.footTitle,
            place,
            fontSize: letter,
            heading: true,
          );
    const contactPlace = WebsiteSiteTextPlace.setting('footer_contact_title');
    final contactTitle = texts.setting('footer_contact_title');
    final legal = p(
      classes: 'legal',
      attributes: texts.of(
        WebsitePartText.footLegal,
        const WebsiteSiteTextPlace.setting('footer_legal'),
        fontSize: 14,
      ),
      [
        .text(
          websiteFooterLegal(
            texts.setting('footer_legal'),
            year: DateTime.now().year,
            store: s.storeName,
          ),
        ),
      ],
    );
    Component collapsible(
      String words,
      WebsiteSiteTextPlace? place,
      Component body,
    ) => details(classes: 'foot-sec', [
      summary([
        span(attributes: title(place, narrow - 2), [.text(words)]),
        RawText(materialIcon(mdExpandMore)),
      ]),
      body,
    ]);
    final mobileColumns = _footerFor(s, desktop: false);

    // Flutter draws one footer from 800 px up and another below; so does
    // this page, with the same breakpoint.
    return footer(
      classes: 'foot',
      attributes: page.pick('footer', 'Pie de página'),
      [
        div(classes: 'foot-wide', [
          div(classes: 'foot-grid', [
            div(classes: 'foot-brand', [
              logoLink(60),
              if (s.storeDescription.isNotEmpty)
                p(
                  classes: 'foot-about',
                  attributes: texts.of(
                    WebsitePartText.footAbout,
                    const WebsiteSiteTextPlace.setting('store_description'),
                    fontSize: wide + 2,
                  ),
                  [.text(s.storeDescription)],
                ),
              socialLinks(round: false),
            ]),
            for (final column in _footerFor(s, desktop: true))
              div(classes: 'foot-col', [
                p(
                  classes: 'foot-title',
                  attributes: title(column.place, wide + 2),
                  [.text(column.title)],
                ),
                ul([
                  for (final entry in column.links)
                    li([
                      // Bold for the page being read, as Flutter's desktop
                      // footer (`matchedLocation == href`).
                      a(
                        href: s.hrefFor(entry)!,
                        attributes: {
                          if (s.hrefFor(entry) == page.path)
                            'aria-current': 'page',
                        },
                        [link(entry, wide)],
                      ),
                    ]),
                ]),
              ]),
            if (hasContact)
              div(classes: 'foot-col', [
                p(
                  classes: 'foot-title',
                  attributes: title(contactPlace, wide + 2),
                  [.text(contactTitle)],
                ),
                contactList(wide),
              ]),
          ]),
          if (s.footerPaymentMethods && s.paymentClaims.isNotEmpty)
            div(
              classes: 'payments',
              attributes: {
                'role': 'group',
                'aria-label': 'Medios de pago aceptados',
              },
              [
                p(
                  attributes: texts.of(
                    WebsitePartText.footPayments,
                    const WebsiteSiteTextPlace.setting('footer_payments_title'),
                    fontSize: 11,
                    lineHeight: 16 / 11,
                  ),
                  [.text(texts.setting('footer_payments_title'))],
                ),
                ul([
                  for (final code in s.paymentClaims) li([_paymentBadge(code)]),
                ]),
              ],
            ),
          hr(classes: 'foot-rule'),
          legal,
        ]),
        div(classes: 'foot-narrow', [
          logoLink(50),
          for (final column in mobileColumns) ...[
            collapsible(
              column.title,
              column.place,
              ul([
                for (final entry in column.links)
                  li([
                    a(href: s.hrefFor(entry)!, [link(entry, narrow)]),
                  ]),
              ]),
            ),
            hr(classes: 'foot-rule'),
          ],
          if (hasContact) ...[
            collapsible(contactTitle, contactPlace, contactList(narrow)),
            hr(classes: 'foot-rule'),
          ],
          if (socials.any((entry) => entry.$2 != null)) ...[
            p(
              classes: 'follow',
              attributes: title(
                const WebsiteSiteTextPlace.setting('footer_follow_title'),
                14,
              ),
              [.text(texts.setting('footer_follow_title'))],
            ),
            socialLinks(round: true),
          ],
          legal,
        ]),
      ],
    );
  }

  static bool _hasContact(StorefrontShell shell) =>
      shell.setting('contact_address').isNotEmpty ||
      shell.setting('contact_phone').isNotEmpty ||
      shell.setting('contact_email').isNotEmpty;

  /// Flutter lays the wide footer's columns out in a `Wrap` as wide as its
  /// widest run, centered, each run starting at its left edge: between 800
  /// and about 1000 px the «Contacto» column drops under the logo, not under
  /// the middle. A wrapping flex line cannot shrink to its widest run, so
  /// the width the `Wrap` takes is worked out here for every width the
  /// footer's inside can have (the brand's column, the others, the space
  /// between them: `websiteSiteMeasures`) and set with container queries.
  static String wrapCss(StorefrontShell shell) {
    double size(String key) =>
        websiteSiteMeasure(WebsiteSitePart.footer, key, shell.setting);
    final brand = size('footer_brand');
    final column = size('footer_column');
    final spacing = size('footer_gap');
    final inside = size('footer_width').round();
    final widths = [
      brand,
      for (final _ in _footerFor(shell, desktop: true)) column,
      if (_hasContact(shell)) column,
    ];
    // The widest run: how many of the columns it holds (the brand's is in
    // the first one only).
    ({double width, int from, int count}) widest(int available) {
      var best = (width: 0.0, from: 0, count: 0);
      var run = (width: 0.0, from: 0, count: 0);
      for (final (index, width) in widths.indexed) {
        if (run.count > 0 && run.width + spacing + width > available) {
          if (run.width > best.width) best = run;
          run = (width: width, from: index, count: 1);
        } else {
          run = (
            width: run.count == 0 ? width : run.width + spacing + width,
            from: run.from,
            count: run.count + 1,
          );
        }
      }
      return run.width > best.width ? run : best;
    }

    // In the sizes' own properties, so it goes with one being dragged.
    String css(({double width, int from, int count}) run) {
      final columns = run.count - (run.from == 0 ? 1 : 0);
      return 'calc(${[if (run.from == 0) 'var(--ft-brand,250px)', if (columns > 0) '$columns*var(--ft-col,200px)', if (run.count > 1) '${run.count - 1}*var(--ft-gap,32px)'].join(' + ')})';
    }

    // Each rule below holds until the next narrower one takes over.
    var current = widest(inside);
    final rules = StringBuffer(
      '.foot-wide{container:foot/inline-size}'
      '.foot-grid{justify-content:flex-start;width:${css(current)};'
      'max-width:100%;margin:0 auto}',
    );
    for (var available = inside - 1; available >= 250; available--) {
      final run = widest(available);
      if (run.width == current.width) continue;
      rules.write(
        '@container foot (width<${available + 1}px){'
        '.foot-grid{width:${css(run)}}}',
      );
      current = run;
    }
    return rules.toString();
  }

  static Component _paymentBadge(PublicCheckoutPaymentCode code) {
    final claim = kPublicStorePaymentClaims[code]!;
    if (claim.imageUrl case final url?) {
      return img(
        classes: 'pay-logo',
        src: url,
        alt: claim.label,
        attributes: {'title': claim.label},
        loading: MediaLoading.lazy,
      );
    }
    return span(classes: 'pay-chip', [
      RawText(materialIcon(mdAccountBalanceOutlined, size: 15)),
      .text(claim.label),
    ]);
  }

  /// The Flutter footer's rule for one audience: among the roots shown to
  /// it, the ones with navigable descendants are columns (a structural item
  /// without a destination passes its published children up); when none
  /// has, every navigable root is a link under «Enlaces».
  static List<_FooterColumn> _footerFor(
    StorefrontShell shell, {
    required bool desktop,
  }) {
    bool shown(WebsiteNavigation item) =>
        item.isVisible && (desktop ? item.showOnDesktop : item.showOnMobile);
    bool navigable(WebsiteNavigation item) => shell.hrefFor(item) != null;
    List<WebsiteNavigation> descendants(Iterable<WebsiteNavigation> nodes) {
      final result = <WebsiteNavigation>[];
      void visit(Iterable<WebsiteNavigation> current) {
        for (final node in current) {
          if (!shown(node)) continue;
          if (navigable(node)) {
            result.add(node);
          } else {
            visit(shell.childrenOf(node));
          }
        }
      }

      visit(nodes);
      return result;
    }

    final roots = [
      for (final root in shell.topLevel(MenuLocation.footer))
        if (shown(root)) root,
    ];
    final sections = [
      for (final root in roots)
        if (descendants(shell.childrenOf(root)) case final links
            when links.isNotEmpty)
          _FooterColumn(
            root.label,
            links,
            place: WebsiteSiteTextPlace.menu(root.id),
          ),
    ];
    if (sections.isNotEmpty) return sections;
    final flat = [
      for (final root in roots)
        if (navigable(root)) root,
    ];
    return flat.isEmpty ? const [] : [_FooterColumn('Enlaces', flat)];
  }
}

class _FooterColumn {
  const _FooterColumn(this.title, this.links, {this.place});
  final String title;
  final List<WebsiteNavigation> links;

  /// Where its title is kept; `null` for one the menu does not have.
  final WebsiteSiteTextPlace? place;
}

/// The page shown when the editor unpublished the site, as Flutter shows it.
Component unpublishedPage(PageContext context) {
  final s = context.shell;
  final label = s.storeName.isNotEmpty ? s.storeName : 'Mi Tienda';
  return Document(
    lang: 'es-CL',
    base: null,
    title: '$label no está publicado',
    meta: {'robots': 'noindex,nofollow'},
    head: [
      Component.element(
        tag: 'style',
        children: [
          RawText(
            storefrontCss(
              primary: s.primaryColor,
              accent: s.accentColor,
              headingFont: s.headingFont,
              bodyFont: s.bodyFont,
            ),
          ),
        ],
      ),
    ],
    body: main_(classes: 'holding', [
      h1([.text('$label no está publicado')]),
      p([.text('Este sitio está en construcción. Vuelve pronto.')]),
    ]),
  );
}

/// GA4 and the Meta Pixel, behind the same two gates as the Flutter store's
/// `index.html` (`scripts/sync_seo_index.sh`): only on the store's own host,
/// and never in a browser marked with `?sin_medir` (cookie `vb_sin_medir` or
/// its localStorage copy). The browser decides it: Firebase Hosting strips
/// every cookie but `__session` before a request reaches Cloud Run, so the
/// server never sees the mark.
String measurementScript({
  required String gaId,
  required String storeHost,
  required String pixelId,
}) {
  final pixel = RegExp(r'^\d+$').hasMatch(pixelId) ? pixelId : '';
  return '''
window.dataLayer = window.dataLayer || [];
function gtag() { dataLayer.push(arguments); }
(function () {
  var storeHost = ${jsonEncode(storeHost)};
  var host = (window.location.host || '').toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  window.vinabikeMeasurementAllowed = false;
  if (host !== storeHost) return;
  var markName = 'vb_sin_medir';
  function readMark() {
    if (('; ' + document.cookie + ';').indexOf('; ' + markName + '=1;') !== -1) return true;
    try { return window.localStorage.getItem(markName) === '1'; } catch (e) { return false; }
  }
  function writeMark(on) {
    document.cookie = markName + '=' + (on ? '1' : '') + '; Domain=' + storeHost +
      '; Path=/; Max-Age=' + (on ? 34560000 : 0) + '; SameSite=Lax; Secure';
    try {
      if (on) { window.localStorage.setItem(markName, '1'); }
      else { window.localStorage.removeItem(markName); }
    } catch (e) { /* the cookie alone still works */ }
  }
  function showNote(text) {
    function place() {
      var note = document.createElement('div');
      note.setAttribute('role', 'status');
      note.className = 'mark-note';
      note.textContent = text;
      document.body.appendChild(note);
      window.setTimeout(function () { note.remove(); }, 7000);
    }
    if (document.body) { place(); } else {
      document.addEventListener('DOMContentLoaded', place, { once: true });
    }
  }
  try {
    var params = new URLSearchParams(window.location.search || '');
    var asked = params.has('sin_medir') ? true : params.has('medir') ? false : null;
    if (asked !== null) {
      writeMark(asked);
      params.delete('sin_medir');
      params.delete('medir');
      var query = params.toString();
      window.history.replaceState(window.history.state, '',
        window.location.pathname + (query ? '?' + query : '') + window.location.hash);
      showNote(asked
        ? 'Listo: las visitas de este navegador ya no se cuentan en Google Analytics.'
        : 'Listo: las visitas de este navegador vuelven a contarse en Google Analytics.');
    }
  } catch (e) { /* an old browser keeps whatever mark it had */ }
  if (readMark()) { writeMark(true); return; }
  window.vinabikeMeasurementAllowed = true;

  gtag('js', new Date());
  gtag('config', ${jsonEncode(gaId)});
  var pixelId = ${jsonEncode(pixel)};
  if (pixelId) {
    var fbq = window.fbq = function () {
      fbq.callMethod ? fbq.callMethod.apply(fbq, arguments) : fbq.queue.push(arguments);
    };
    if (!window._fbq) window._fbq = fbq;
    fbq.push = fbq; fbq.loaded = true; fbq.version = '2.0'; fbq.queue = [];
    fbq('init', pixelId);
    fbq('track', 'PageView');
  }
  function load() {
    var tag = document.createElement('script');
    tag.async = true;
    tag.src = 'https://www.googletagmanager.com/gtag/js?id=' + encodeURIComponent(${jsonEncode(gaId)});
    document.head.appendChild(tag);
    if (pixelId) {
      var px = document.createElement('script');
      px.async = true;
      px.src = 'https://connect.facebook.net/en_US/fbevents.js';
      document.head.appendChild(px);
    }
  }
  function schedule() {
    if ('requestIdleCallback' in window) {
      window.requestIdleCallback(load, { timeout: 2500 });
    } else {
      window.setTimeout(load, 0);
    }
  }
  if (document.readyState === 'complete') { schedule(); }
  else { window.addEventListener('load', schedule, { once: true }); }
})();
''';
}

Component _property(String property, String content) => Component.element(
  tag: 'meta',
  attributes: {'property': property, 'content': content},
);

Component _name(String name, String content) => Component.element(
  tag: 'meta',
  attributes: {'name': name, 'content': content},
);

Component _preload(String href, String as) => Component.element(
  tag: 'link',
  attributes: {
    'rel': 'preload',
    'href': href,
    'as': as,
    'type': 'font/woff2',
    'crossorigin': '',
  },
);

/// The face of a heading family the page preloads (its Latin subset).
String _fontFile(String family) =>
    family == 'Oswald' ? 'Oswald-wght' : 'Barlow-SemiBold';

/// Where the store keeps a customer's session (`sb-<ref>-auth-token`, the
/// key `supabase_flutter` uses) and, per tab, the profile the header last
/// showed for it.
String accountSessionKey(String supabaseUrl) {
  final host = Uri.tryParse(supabaseUrl)?.host ?? '';
  return 'sb-${host.split('.').first}-auth-token';
}

String accountProfileKey(String tenantId) =>
    'vinabike.account-profile.v1.$tenantId';

/// Before the first paint: a session in this browser whose customer this tab
/// already read shows as signed in; the page script (`paintAccount`) draws
/// the same thing and confirms it with the base, or reverts it.
String _accountFirstPaintScript(PageContext page) =>
    '(function(h){try{'
    'var s=JSON.parse(localStorage.getItem(${jsonEncode(accountSessionKey(page.supabaseUrl))})||"null");'
    'var p=JSON.parse(sessionStorage.getItem(${jsonEncode(accountProfileKey(page.tenantId))})||"null");'
    'if(!(s&&s.user&&p&&p.uid===s.user.id))return;'
    'h.querySelector("[data-acct-initial]").textContent=p.initial;'
    'h.querySelector("[data-acct-name]").textContent=p.first||"Mi cuenta";'
    'h.querySelector("[data-acct-sub]").hidden=!p.first;'
    'h.querySelector("[data-acct]").hidden=false;'
    'h.querySelectorAll(".login,.sheet-login").forEach(function(e){e.hidden=true});'
    'h.querySelectorAll(".sheet-account").forEach(function(e){e.hidden=false})'
    '}catch(e){}})(document.currentScript.parentNode);';
