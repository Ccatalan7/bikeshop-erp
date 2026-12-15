import 'package:vinabike_public_core/modules/website/theme/website_theme_color_value.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import 'storefront_fonts.dart';

/// The rules of a header that floats over the page's first block, for the
/// header that carries the class [over]; [light] selects it while its words
/// are white.
String _floatingHeaderRules(String over, String light) =>
    '''
.top.$over{position:fixed;top:0;left:0;right:0}
.top.$over.goes{position:absolute}
.top.$over:not(.clear) .banner{display:none}
.top.$over.clear:not(.mega-open){background-color:transparent;box-shadow:none}
.top.$over.clear::before{content:"";position:absolute;inset:0;z-index:-1;background:linear-gradient(rgb(0 0 0 / .52),rgb(0 0 0 / .24));pointer-events:none;transition:opacity .3s ease-in-out}
.top.$over.ink.clear::before{background:linear-gradient(rgb(255 255 255 / .72),rgb(255 255 255 / .3))}
.top.$over.clear.mega-open::before{opacity:0}
$light .logo img{filter:brightness(0) invert(1)}
$light :is(.logo-name,.menu>ul>li>a,.menu>ul>li>button,.tools,.menu-button){color:#fff}
$light .menu>ul>li>a[aria-current]{color:#fff;border-bottom-color:#fff}
$light .tools>a.login{background:rgb(0 0 0 / .18);border-color:rgb(255 255 255 / .36)}
$light .acct{color:#fff}
$light .tools>a.login:hover{background:linear-gradient(rgb(255 255 255 / .08),rgb(255 255 255 / .08)),rgb(0 0 0 / .18)}''';

/// The same floating header only at the widths of [media], for a header that
/// carries `over-b`: a guide that opens with a carousel only a phone draws
/// floats its header there and keeps the painted one, in the page's flow, on
/// every other screen.
String floatingHeaderCssAt(String media) =>
    '@media $media{'
    "${_floatingHeaderRules('over-b', '.top.over-b.clear:not(.mega-open,.ink)')}"
    '}';

/// The storefront's stylesheet. Colors and fonts come from the editor's theme
/// (`theme_primary_color`, `theme_accent_color`, `theme_heading_font`,
/// `theme_body_font` through `WebsiteFontRegistry`); the logo and the full
/// fonts are the files Firebase Hosting already serves for the Flutter store,
/// with a Latin subset of each font in front (`storefront_fonts.dart`).
///
/// Header, footer and theme are drawn twice (here and in Flutter) only until
/// phase 2 moves the editor canvas to this renderer, so they follow the
/// Flutter store's: white header with uppercase navigation, slate footer
/// (`PublicStoreTheme.textPrimary`), the catalog's navy hero band.
///
/// The theme's values ([storefrontThemeCss]) and the rules that read them
/// ([storefrontRulesCss]) together; a public page carries only the values and
/// links the rules as a file the browser keeps (`shared_files.dart`).
String storefrontCss({
  required String primary,
  required String accent,
  required String headingFont,
  required String bodyFont,
  String onSurface = 'rgb(0 0 0 / .867)',
  String onSurfaceVariant = 'rgb(61.2 61.2 61.2 / .899)',
  String outlineVariant = '#d7d7d7',
  bool lightMenuSurface = true,
  String measures = '',
}) =>
    '${storefrontRulesCss(lightMenuSurface: lightMenuSurface)}\n'
    '${storefrontThemeCss(primary: primary, accent: accent, headingFont: headingFont, bodyFont: bodyFont, onSurface: onSurface, onSurfaceVariant: onSurfaceVariant, outlineVariant: outlineVariant, measures: measures)}';

/// The editor's theme as the custom properties [storefrontRulesCss] reads:
/// the only part of the store's stylesheet that changes from one site to
/// another, so a page carries it inline.
String storefrontThemeCss({
  required String primary,
  required String accent,
  required String headingFont,
  required String bodyFont,
  // The theme's roles the phone sheet paints with (`colorScheme.onSurface`,
  // `onSurfaceVariant`, `outlineVariant` in Flutter's sheet).
  String onSurface = 'rgb(0 0 0 / .867)',
  String onSurfaceVariant = 'rgb(61.2 61.2 61.2 / .899)',
  String outlineVariant = '#d7d7d7',
  // The header's and the footer's own sizes (`websiteSiteMeasuresCss`).
  String measures = '',
}) =>
    ':root{--primary:$primary;--accent:$accent;--sheet-on:$onSurface;'
    '--sheet-onv:$onSurfaceVariant;--sheet-line:$outlineVariant;'
    '--head:"$headingFont","Arial Narrow",Arial,sans-serif;'
    '--body:"$bodyFont","Segoe UI",Roboto,Arial,sans-serif'
    '${measures.isEmpty ? '' : ';$measures'}}';

/// The product page's own colors («Tema» → «Ficha de producto»): its price
/// and buttons, its words and its lines, where the site's [setting] values
/// hold them; '' while they are the theme's.
String productPageColorsCss(String Function(String key) setting) {
  String? color(String key) =>
      switch (parseWebsiteThemeColorValue(setting(key))) {
        final argb? => WebsiteRgba.fromArgb(argb).css,
        null => null,
      };
  final text = color('theme_product_detail_text_color');
  final rules = [
    if (color('theme_product_detail_accent_color') case final accent?)
      '--primary:$accent',
    if (text != null) ...[
      '--ink:$text',
      '--c-2nd:color-mix(in srgb,$text 68%,#fff)',
      '--c-muted:color-mix(in srgb,$text 48%,#fff)',
    ],
    if (color('theme_product_detail_line_color') case final line?)
      '--c-line:$line',
  ];
  return rules.isEmpty ? '' : 'body:has(.pdp) #contenido{${rules.join(';')}}';
}

/// The store's rules, the same on every site but for the header's words on
/// an open wide menu: white on a dark surface ([lightMenuSurface], from
/// `HeaderMenuPalette`).
String storefrontRulesCss({required bool lightMenuSurface}) {
  // The header with white words: clear over the home's first block, or
  // painted with a dark menu surface.
  // A header whose background asks for them (`lit`) has them too while it
  // is painted.
  final light =
      ':is(.top.over.clear:not(.mega-open,.ink),'
      '.top.lit:not(.mega-open,.clear.ink)'
      '${lightMenuSurface ? ',.top.mega-open' : ''})';
  return '''
${storefrontFontFacesCss()}
:root{--ink:#1e293b;--on-variant:#475569;--outline-variant:#cbd5e1;--chevron:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cpath d='M7.41 8.59 12 13.17l4.59-4.58L18 10l-6 6-6-6z'/%3E%3C/svg%3E");--muted:#5b6b7f;--faint:#94a3b8;--line:#e2e8f0;--soft:#f4f6f9;--ok:#15803d;--bad:#b42318;--foot:#1e293b;--r:14px;--c-line:#e8e2d8;--c-2nd:#666d7a;--c-muted:#93989f;--c-soft:#f6f6f6;--c-ok:#10b981}
/* Flutter's own font, Roboto 400 as its engine loads it from Google, for
   the texts Flutter draws without a family (a button's bare TextStyle);
   Chrome does not embolden it, so its bold is a stroke of Skia's fake-bold
   width (1/24 of the size at 9 px to 1/32 at 36 px). Fetched only where such
   a text shows. */
@font-face{font-family:"vb-roboto";src:url(https://fonts.gstatic.com/s/roboto/v32/KFOmCnqEu92Fr1Me4GZLCzYlKw.woff2) format("woff2");font-weight:400;font-display:swap}
[hidden]{display:none!important}*{box-sizing:border-box}html{-webkit-text-size-adjust:100%}
body{margin:0;background:#fff;color:var(--ink);font:400 17px/1.55 var(--body);display:flex;flex-direction:column;min-height:100vh;min-height:100dvh}
#contenido{flex:1 0 auto}
img{max-width:100%;display:block}a{color:var(--primary)}
.wrap{max-width:1280px;margin:0 auto;padding-inline:24px}
.skip{position:absolute;left:-999px}.skip:focus{left:16px;top:8px;z-index:20;background:#fff;padding:8px 12px}
.sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)}
a:focus-visible,button:focus-visible,input:focus-visible,select:focus-visible,summary:focus-visible{outline:3px solid var(--accent);outline-offset:2px}

/* Header */
.top{position:sticky;top:0;z-index:10;background:var(--hd-bg,#fff);box-shadow:var(--hd-shadow,none)}
.top.goes{position:relative}
.banner{margin:0;padding:7px 16px;background:var(--primary);color:#fff;text-align:center;font:600 13px/1.3 var(--body);letter-spacing:.04em}
/* Its sizes are the site's (`websiteSiteMeasures`), with the design's after
   them. */
.top .wrap.bar{max-width:none;padding-inline:var(--hd-x,24px)}
.bar{display:flex;align-items:center;min-height:var(--hd-h,56px)}
.logo{display:flex;align-items:center;flex:none;margin-right:22px}.logo img{display:block;height:var(--hd-logo,38px);width:auto;max-width:none}
.logo-name{font:400 calc(var(--hd-logo,38px)*.632) var(--head);text-transform:uppercase;color:var(--ink);text-decoration:none}
.menu{flex:1;display:flex;align-items:center;min-width:0}.menu-toggle{position:absolute;opacity:0;pointer-events:none}.menu-button,.menu-sheet,.sheet-scrim{display:none}
/* `--hd-fit` is the widest gap that fits the bar (`_menuFitScript`). */
.menu>ul{display:flex;gap:min(var(--hd-fit,80px),var(--hd-gap,24px));list-style:none;margin:0;padding:0}
.menu>ul>li{position:relative;display:flex;align-items:center;height:var(--hd-h,56px)}
/* Links and the buttons that open a menu (`mega_menu_view.dart`) share one
   line: same font, height and underline, so the row reads as one. */
.menu>ul>li>a{display:flex;align-items:center;height:calc(var(--hd-tx,14px)*1.5 + 10px);padding:2px 0 0;font:500 var(--hd-tx,14px)/1.5 var(--body);letter-spacing:.06em;text-transform:var(--hd-case,uppercase);color:var(--ink);text-decoration:none;border-bottom:2px solid transparent;white-space:nowrap}
.menu>ul>li>a:hover{border-bottom-color:color-mix(in srgb,currentColor 35%,transparent)}
/* The current item takes the header's own text color (`_buildNavItemLink`
   gets `textColor`), not the brand's. */
.menu>ul>li>a[aria-current]{color:var(--ink);font-weight:600;border-bottom-color:currentColor}
.tools{display:flex;align-items:center;gap:2px;margin-left:auto;color:var(--ink)}.tools>a{color:inherit;display:flex;align-items:center;justify-content:center;width:40px;height:40px}.tools>a svg{width:22px;height:22px}
.cart-link{position:relative}
.cart-count{position:absolute;top:-8px;right:-10px;min-width:19px;height:19px;padding:0 5px;border-radius:999px;background:var(--accent);color:#fff;font:700 11px/19px var(--body);text-align:center}
.tools>a.login{width:auto;height:auto;min-height:40px;margin-left:10px;gap:8px;border:1.2px solid rgba(203,213,225,.9);border-radius:10px;padding:9px 12.8px;background:rgba(255,255,255,.92);font:600 13px/18px "vb-roboto",var(--body)!important;-webkit-text-stroke:.04em currentColor;letter-spacing:.15px;text-transform:uppercase;text-decoration:none;white-space:nowrap}
.tools>a.login svg{width:17px;height:17px}
.login:hover{background:rgba(30,41,59,.05)}
/* Signed in (`CustomerAccountMenu`): the initial in a 34 px circle, the first
   name over «Mi cuenta», a drop-down; the menu opens 50 px below the
   button's top, right-aligned, as Material's PopupMenuButton places it. */
.acct{position:relative;margin-left:10px;color:rgb(0 0 0 / .87)}
.acct-btn{display:flex;align-items:center;height:37px;padding:0;border:0;border-radius:4px;background:none;color:inherit;cursor:pointer}
.acct-btn:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.acct-av{display:grid;place-items:center;width:34px;height:34px;margin-right:8px;border-radius:50%;background:color-mix(in srgb,currentColor 10%,transparent);font:400 16px/1 var(--head);-webkit-text-stroke:.032em currentColor}
.acct-text{display:flex;flex-direction:column;align-items:flex-start;text-align:left}
.acct-text b{font:700 14px/20px var(--body);letter-spacing:.25px;white-space:nowrap}
.acct-text small{font:400 11px/16px var(--body);letter-spacing:.25px;opacity:.6;white-space:nowrap}
.acct-btn>svg{width:24px;height:24px}
.acct-menu{position:absolute;top:50px;right:0;z-index:40;min-width:168px;padding:8px 0;border-radius:4px;background:#ededed;box-shadow:0 1px 3px rgb(0 0 0 / .3),0 4px 8px 3px rgb(0 0 0 / .15)}
.acct-menu hr{margin:7.5px 0;border:0;border-top:1px solid #d7d7d7}
.acct-item{display:flex;align-items:center;gap:12px;box-sizing:border-box;width:100%;height:48px;padding:0 12px;border:0;background:none;color:#202020;font:500 14px/20px var(--body);letter-spacing:.1px;text-align:left;text-decoration:none;white-space:nowrap;cursor:pointer}
.acct-item svg{flex:none;color:#4f4f4f}
.acct-item:hover,.acct-item:focus-visible{background:rgb(32 32 32 / .08);outline:0}
/* The home's header over its first block (`_StickyHeaderScaffold` with
   `allowOverlayAtTop`): fixed, clear under a dark veil with a white logo and
   white words while the page is at the top, solid after 50 px of scroll.
   The color fades in 300 ms (`AnimatedPhysicalModel`); the veil and the
   words switch at once, as in Flutter. An open wide menu paints the header
   with the menu's surface and its words by contrast
   (`MegaMenuController.isAnyMenuOpen`): header and panel are one surface.
   The veil is a layer of its own that fades out with that color; until
   2026-10-25 it stayed over the surface and the open header was a dim grey. */
${_floatingHeaderRules('over', light)}

/* Product page: product_detail_page.dart and product_spec_sheet_view.dart.
   Its colors are the store theme's commerce roles: text #1e293b, accent the
   primary color, line #e8e2d8, secondary and muted text at 68 % and 48 %. */
/* As Specialized and Canyon (measured 2026-10-24): the photo's grey runs to
   the window's edge under the breadcrumb, a line closes it above and below,
   and another divides it from the buy column, whose sections are lines too. */
.details-in,.related{width:min(1420px,calc(100% - 96px));margin-inline:auto}
.pdp{--stage:color-mix(in srgb,var(--ink) 6%,#fff);border-block:1px solid var(--c-line)}
/* The breadcrumb in its own row above the photo (dueño, 2026-10-24: «en
   una fila independiente arriba de la foto»), lined up with the header's
   logo: one line of quiet links, chevrons between them, the product last. */
.crumbs{padding:13px 24px 12px}
.crumbs ol{display:flex;align-items:center;gap:10px;list-style:none;margin:0;padding:0;overflow-x:auto;white-space:nowrap;scrollbar-width:none}
.crumbs ol::-webkit-scrollbar{display:none}
.crumbs ol.more-l{-webkit-mask-image:linear-gradient(90deg,transparent,#000 32px);mask-image:linear-gradient(90deg,transparent,#000 32px)}
.crumbs ol.more-r{-webkit-mask-image:linear-gradient(270deg,transparent,#000 32px);mask-image:linear-gradient(270deg,transparent,#000 32px)}
.crumbs ol.more-l.more-r{-webkit-mask-image:linear-gradient(90deg,transparent,#000 32px,#000 calc(100% - 32px),transparent);mask-image:linear-gradient(90deg,transparent,#000 32px,#000 calc(100% - 32px),transparent)}
.crumbs li{flex:none;display:flex;align-items:center;gap:10px}
.crumbs li+li::before{content:"";width:5px;height:5px;margin-right:2px;border-top:1.5px solid var(--c-muted);border-right:1.5px solid var(--c-muted);transform:rotate(45deg)}
.crumbs a{font:500 13px/1.5 var(--body);color:var(--c-2nd);text-decoration:none}.crumbs a:hover{color:var(--ink);text-decoration:underline;text-underline-offset:3px}
.crumbs .plain{font:500 13px/1.5 var(--body);color:var(--c-2nd)}
.crumbs [aria-current] span{font:600 13px/1.5 var(--body);color:var(--ink)}
.product{display:grid;grid-template-columns:calc(var(--pd-ph,62)*1%) minmax(0,1fr);align-items:stretch}
.photos-right{grid-template-columns:minmax(0,1fr) calc(var(--pd-ph,62)*1%)}.photos-right>.gallery{order:2}
/* While the buy column scrolls, the photo stays in sight under the header,
   as Specialized and Canyon keep their buy panel. */
.gallery{container-type:inline-size;min-width:0;position:sticky;top:var(--top-h,56px);align-self:start}
/* The photo as Specialized and Canyon show it (measured 2026-10-24: #F1F1F1
   and #F2F2F2, square, edge to edge on a phone): a flat light grey that a
   white supplier photo melts into. */
.stage{position:relative;display:grid;place-items:center;height:clamp(460px,68cqw,760px);margin:0;background:var(--stage);color:var(--c-muted)}
.slides{position:absolute;inset:0;display:flex;overflow-x:auto;overflow-y:hidden;scroll-snap-type:x mandatory;overscroll-behavior-x:contain;scrollbar-width:none;background:var(--stage)}
.slides::-webkit-scrollbar{display:none}
.slides:focus-visible{outline:2px solid var(--ink);outline-offset:-2px}
.slide{position:relative;flex:0 0 100%;scroll-snap-align:center;scroll-snap-stop:always}
.stage img{position:absolute;inset:6%;width:88%;height:88%;object-fit:contain;mix-blend-mode:multiply}
.thumbs{display:flex;justify-content:safe center;gap:12px;list-style:none;margin:16px 0 24px;padding:0 24px;overflow-x:auto}
.thumbs button{display:block;width:92px;height:92px;padding:8px;border:1px solid transparent;border-radius:0;background:var(--stage);cursor:pointer}
.thumbs button[aria-current]{padding:7px;border:2px solid var(--ink)}
.thumbs img{width:100%;height:100%;object-fit:contain;mix-blend-mode:multiply}
.dots{display:none}
@media (prefers-reduced-motion:reduce){.dots span{transition:none}}
.buy{container-type:inline-size;min-width:0;padding:28px clamp(24px,3.4vw,48px) 48px;border-left:1px solid var(--c-line)}
.photos-right .buy{border-left:0;border-right:1px solid var(--c-line)}
.buy h1{margin:3px 0 0;font:400 34px/1.2 var(--head);letter-spacing:.2px;color:var(--ink);overflow-wrap:anywhere;text-wrap:balance}
.buy hr{margin:24px 0;border:0;border-top:1px solid var(--c-line)}
/* The buy column as international brands lay it out (owner, 2026-11-20:
   «muchísimo mejor… casi no se nota que es IA»): the brand in one quiet
   line, the name, one sentence that sells it, the price with its tax note
   beside it; then the sizes and colors, one box for stock, dispatch and
   pickup, the buttons, one small line with the SKU and the limit, two
   links and a row of reasons to trust the store. Secondary things are
   lighter, never gone («ordenar sin borrar»). */
.brand-line{margin:0 0 8px;font:700 12.5px/1.2 var(--body);letter-spacing:.16em;text-transform:uppercase;color:var(--c-2nd)}
.lede{max-width:46ch;margin:12px 0 0;font:400 16px/1.5 var(--body);color:var(--c-2nd)}
.price-row{display:flex;align-items:baseline;flex-wrap:wrap;gap:4px 12px;margin:20px 0 0}
.price-row .tax{margin:0}
/* Colors as photo tiles and sizes as buttons, each one its own page
   (20261120230000); a size this color does not come in, or that cannot be
   bought now, is crossed out. */
.variant-picker{display:grid;gap:22px;margin:0 0 24px}
.pick-head{margin:0 0 10px;font:500 14.5px/1.3 var(--body);color:var(--c-2nd)}
.pick-head strong{font-weight:700;color:var(--ink)}
.swatch-list,.size-list{display:flex;flex-wrap:wrap;gap:10px;margin:0;padding:0;list-style:none}
.swatch-opt{display:block;width:68px;height:68px;padding:5px;border:1px solid var(--c-line);border-radius:14px;background:var(--stage);-webkit-tap-highlight-color:transparent}
.swatch-opt img{width:100%;height:100%;object-fit:contain;mix-blend-mode:multiply}
a.swatch-opt:hover{border-color:var(--ink)}
.swatch-opt.on{padding:4px;border:2px solid var(--ink)}
.swatch-opt.off img{opacity:.5}
.size-opt{display:inline-grid;place-items:center;min-width:72px;height:48px;padding:0 18px;border:1px solid #cdd4de;border-radius:12px;background:#fff;color:var(--ink);font:600 15px/1 var(--body);text-decoration:none;-webkit-tap-highlight-color:transparent}
a.size-opt:hover{border-color:var(--ink)}
.size-opt.on{border-color:var(--ink);background:var(--ink);color:#fff}
.size-opt.off{border-color:#e3e7ee;color:#6b7686;background:linear-gradient(to top right,transparent calc(50% - .75px),#cbd2dc calc(50% - .75px),#cbd2dc calc(50% + .75px),transparent calc(50% + .75px)),#f6f7f9}
span.size-opt.off{cursor:not-allowed}
/* The size guide (canvas approved on 2026-12-15): each size says the height
   it is for under its name, three to a row as wide as the column gives, and
   a short table under the selector compares them. */
.pick-head.guided{display:flex;flex-wrap:wrap;align-items:baseline;justify-content:space-between;gap:2px 16px}
.pick-note{font:400 13px/1.3 var(--body);color:var(--c-2nd)}
.size-list.guided{display:grid;grid-template-columns:repeat(3,minmax(0,128px))}
@container (min-width:542px){.size-list.guided{grid-template-columns:repeat(4,minmax(0,128px))}}
.guided .size-opt{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4px;width:100%;min-width:0;height:60px;padding:0 4px;white-space:nowrap}
.guided .size-opt b{font:600 18px/1 var(--head)}
.guided .size-opt span{font:500 13px/1.2 var(--body)}
.size-guide{margin:0 0 24px}
.size-guide h2{margin:0 0 10px;font:600 16px/1.3 var(--head);letter-spacing:.5px;text-transform:uppercase;color:var(--ink)}
.size-guide table{width:100%;border:1px solid var(--c-line);border-radius:12px;border-collapse:separate;border-spacing:0;overflow:clip;font:400 14px/1.4 var(--body);font-variant-numeric:tabular-nums;color:var(--ink)}
.size-guide :is(th,td){padding:9px 14px;border-bottom:1px solid var(--c-line);text-align:left}
.size-guide :is(th,td):first-child{width:22%}
.size-guide :is(th,td):nth-child(3){width:32%;text-align:right}
.size-guide thead th{font-weight:600;color:var(--c-2nd);background:color-mix(in srgb,var(--ink) 3%,#fff)}
.size-guide tbody th{font-weight:700}
.size-guide tbody tr:last-child>*{border-bottom:0}
.size-guide tr[aria-current]>*{background:color-mix(in srgb,var(--ink) 7.5%,#fff)}
.size-guide p{margin:10px 0 0;font:400 13px/1.45 var(--body);color:var(--c-2nd)}
.avail{display:flex;flex-direction:column;gap:12px;margin:0 0 22px;padding:18px 20px;border:1px solid var(--c-line);border-radius:16px;background:#fbfcfd}
.avail p{display:flex;align-items:flex-start;gap:12px;margin:0;font:500 14.5px/1.45 var(--body);color:var(--c-2nd)}
.avail svg{flex:none;color:var(--ink)}
.avail p.avail-ok{font-weight:700;color:var(--ok)}.avail p.avail-ok svg{color:var(--ok)}
.avail p.avail-out{font-weight:700;color:var(--ink)}
.buy-cap{margin:12px 0 0;font:500 13px/1.4 var(--body);color:var(--c-2nd);text-align:center}
.buy-links{display:flex;flex-wrap:wrap;justify-content:center;gap:10px 24px;margin:16px 0 0}
.ask-link,.buy-links .quote-link{display:inline-flex;align-items:center;gap:8px;margin:0;padding:6px 0;border:0;background:none;font:600 14px/1.3 var(--body);color:var(--ink);text-decoration:underline;text-underline-offset:3px;cursor:pointer}
.ask-link svg{flex:none}
.ask-link:hover,.buy-links .quote-link:hover{color:var(--primary)}
.trust{display:grid;grid-auto-flow:column;grid-auto-columns:minmax(0,1fr);gap:16px;margin:26px 0 0;padding:22px 0 0;list-style:none;border-top:1px solid var(--c-line)}
.trust li{display:flex;flex-direction:column;gap:6px;color:var(--ink)}
.trust li svg{flex:none}
.trust li>a,.trust li>div{display:flex;flex-direction:column;gap:2px;font:500 13px/1.35 var(--body);color:var(--c-2nd);text-decoration:none}
.trust strong{font:700 13.5px/1.3 var(--body);color:var(--ink)}
.trust li>a:hover strong{text-decoration:underline;text-underline-offset:3px}
.price{margin:0;font:400 40px/.95 var(--head);color:var(--primary);font-variant-numeric:tabular-nums}
.tax{margin:6px 0 0;font-size:13px;line-height:1.4;color:var(--c-2nd)}
/* What decides the purchase as a table of lines, not a box. */
.highlights{display:grid;grid-template-columns:1fr 1fr;gap:1px;margin:24px 0 0;border-block:1px solid var(--c-line);background:var(--c-line)}
.highlights div{display:flex;flex-direction:column-reverse;justify-content:flex-end;gap:3px;padding:13px 16px 14px;background:#fff}
.highlights div:nth-child(odd),.highlights .wide{padding-left:0}
.highlights .wide{grid-column:1/-1}
.highlights dd{margin:0;font:400 16.5px/1.3 var(--head);color:var(--ink)}
.highlights dt{font:500 12.5px/1.3 var(--body);color:var(--c-2nd)}
@container (max-width:299px){.highlights{grid-template-columns:1fr}.highlights div{padding-left:0}}
.to-sheet{display:inline-flex;align-items:center;gap:8px;min-height:44px;margin-top:6px;padding:10px 4px;font:700 13px/1.2 var(--body);color:var(--primary);text-decoration:none}
.to-sheet:hover{background:color-mix(in srgb,var(--primary) 6%,transparent)}
.to-sheet+hr{margin-top:6px}.buy h1+hr,.lede+hr,.price-row+hr{margin-top:24px}
.cart{display:grid;grid-template-columns:136px minmax(0,1fr);gap:12px}
.qty{display:grid;grid-template-columns:42px minmax(0,1fr) 42px;align-items:center;height:56px;border:1px solid #cdd4de;border-radius:14px;background:#fff;overflow:hidden}
.qty-step{display:grid;place-items:center;width:100%;height:100%;border:0;background:none;color:var(--ink);cursor:pointer}
.qty-step:hover{background:rgba(0,0,0,.04)}
.qty label{display:block;height:100%}
.qty input{width:100%;height:100%;min-width:0;margin:0;padding:0;border:0;background:none;font:700 16px var(--body);color:var(--ink);text-align:center;-moz-appearance:textfield}
.qty input::-webkit-inner-spin-button,.qty input::-webkit-outer-spin-button{-webkit-appearance:none;margin:0}
.add{display:flex;align-items:center;justify-content:center;gap:10px;height:56px;padding:0 16px;border:0;border-radius:14px;background:var(--primary);color:#fff;font:700 16px var(--body);cursor:pointer;transition:background .2s}
.add:hover{filter:brightness(1.1)}
.add .done,.add.is-done .idle{display:none}.add.is-done .done{display:block}.add.is-done{background:var(--c-ok)}
/* The button names the size it adds (2026-12-15): whole where it fits, with
   the short word («Agregar · Talla S2») in a narrow column. */
.add-tight,.add.is-done .add-size{display:none}
@container (max-width:379px){.add-wide,.add.again .add-size{display:none}.add-tight{display:inline}}
/* The phone's buy bar (2026-10-24): only under 768 px, while the form's
   button is out of sight; the chat button rises above it. */
.buybar{display:none}
@media (max-width:767px){
.buybar:not([hidden]){position:fixed;left:0;right:0;bottom:0;z-index:20;display:flex;align-items:center;gap:12px;padding:10px 16px calc(10px + env(safe-area-inset-bottom,0px));background:#fff;border-top:1px solid var(--line);box-shadow:0 -10px 28px -14px rgb(15 23 42 / .3)}
.buybar-info{flex:1;min-width:0;display:flex;flex-direction:column;gap:1px}
.buybar-name{font:500 13px/1.3 var(--body);color:var(--on-variant);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.buybar-price{font:700 18px/1.2 var(--body);font-variant-numeric:tabular-nums;color:var(--ink)}
.buybar-add{flex:none;display:inline-flex;align-items:center;gap:8px;height:48px;padding:0 18px;border:0;border-radius:12px;background:var(--primary);color:#fff;font:700 15px var(--body);cursor:pointer}
.buybar-add .done,.buybar-add.is-done .idle{display:none}.buybar-add.is-done .done{display:block}.buybar-add.is-done{background:var(--c-ok)}
/* With sizes: how many, and the size the button names. Each half of the
   counter is its − or its +, with the number over both. */
.buybar.sized{gap:10px}
.buybar-qty{position:relative;flex:none;display:grid;grid-template-columns:1fr 1fr;width:104px;height:52px;border:1px solid #cdd4de;border-radius:12px;background:#fff;overflow:hidden}
.buybar-qty button{display:flex;align-items:center;padding:0 11px;border:0;background:none;color:var(--ink);cursor:pointer}
.buybar-qty button+button{justify-content:flex-end}
.buybar-qty span{position:absolute;inset:0;display:grid;place-items:center;font:700 16px/1 var(--body);font-variant-numeric:tabular-nums;color:var(--ink);pointer-events:none}
.sized .buybar-add{flex:1;min-width:0;justify-content:center;height:52px;padding:0 12px}
.sized .buybar-add span{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.has-buybar .chat-fab{bottom:calc(88px + env(safe-area-inset-bottom,0px))}
.has-buybar body{padding-bottom:76px}
}
/* The sticky bar's layer for sizes and colors (2026-11-21): a sheet from
   the bottom on a phone, a card in the middle on a wider screen. */
.opts-sheet{width:min(480px,calc(100% - 32px));max-height:min(86vh,720px);margin:auto;padding:0;border:0;border-radius:20px;background:#fff;color:var(--ink);box-shadow:0 30px 80px -24px rgb(15 23 42 / .5);overflow:hidden}
.opts-sheet::backdrop{background:rgb(15 23 42 / .48)}
.opts-in{--stage:color-mix(in srgb,var(--ink) 6%,#fff);display:flex;flex-direction:column;gap:18px;max-height:inherit;margin:0;padding:20px 20px calc(20px + env(safe-area-inset-bottom,0px));overflow-y:auto;overscroll-behavior:contain}
.opts-head{display:grid;grid-template-columns:64px minmax(0,1fr) 44px;align-items:center;gap:14px}
.opts-shot{display:grid;place-items:center;width:64px;height:64px;padding:4px;border-radius:12px;background:var(--stage);color:var(--c-muted);object-fit:contain;mix-blend-mode:multiply}
.opts-what{min-width:0}
.opts-name{margin:0;font:500 13.5px/1.35 var(--body);color:var(--c-2nd);display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.opts-price{margin:4px 0 0;font:400 26px/1 var(--head);color:var(--primary);font-variant-numeric:tabular-nums}
.opts-x{display:grid;place-items:center;width:44px;height:44px;margin:-6px -8px 0 0;align-self:start;border:0;border-radius:50%;background:none;color:var(--ink);cursor:pointer}
.opts-x:hover{background:rgba(0,0,0,.05)}
.opts-title{margin:2px 0 -4px;font:700 17px/1.3 var(--body);color:var(--ink)}
.opts-pick .variant-picker{margin:0;gap:18px}
.opts-stock{display:flex;flex-direction:column;gap:6px}
.opts-stock p{display:flex;align-items:center;gap:10px;margin:0;font:600 14px/1.4 var(--body);color:var(--ink)}
.opts-stock svg{flex:none}
.opts-stock .avail-ok{color:var(--ok)}
.opts-add{width:100%}
.opts-add:disabled{background:#e8ebf0;color:#5b6575;cursor:not-allowed;filter:none}
.opts-note{margin:-6px 0 0;font:500 13px/1.4 var(--body);color:var(--c-2nd);text-align:center}
html:has(.opts-sheet[open]){overflow:hidden}
@media (max-width:767px){
.opts-sheet{width:100%;max-width:none;max-height:90vh;max-height:90dvh;margin:auto 0 0;border-radius:20px 20px 0 0}
.opts-sheet[open]{animation:vb-sheet .25s cubic-bezier(.2,0,0,1)}
.opts-in::before{content:"";align-self:center;width:40px;height:4px;margin:-8px 0 -4px;border-radius:2px;background:#e0e0e0}
}
@media (prefers-reduced-motion:reduce){.opts-sheet[open]{animation:none}}
/* While another size or color is on its way: what changes fades, the
   choice already shows. */
.product[aria-busy=true] .price-row,.product[aria-busy=true] .avail,.product[aria-busy=true] .cart,.product[aria-busy=true] .buy-cap,.opts-sheet[aria-busy=true] .opts-stock,.opts-sheet[aria-busy=true] .opts-price,.opts-sheet[aria-busy=true] .opts-add{opacity:.45;transition:opacity .2s}
.service-booking .book{text-decoration:none;margin-top:4px}
.buy-now{grid-column:1/-1;height:56px;border:1.5px solid var(--ink);border-radius:14px;background:#fff;color:var(--ink);font:700 16px var(--body);cursor:pointer}
.buy-now:hover{background:color-mix(in srgb,var(--ink) 4%,#fff)}
.unavailable{margin:0;padding:12px 0;font:700 13px/1.4 var(--body);letter-spacing:1px;color:var(--c-2nd)}
.cart-note{display:flex;align-items:center;gap:8px;margin-top:14px;font-size:13px;line-height:1.4;color:var(--c-2nd)}
.cart-note svg{flex:none;color:var(--primary)}.cart-note span{flex:1}
.cart-note a{font-weight:700;color:var(--primary);text-decoration:none}
.cart-note[data-state=error] span{color:var(--bad)}
.quote-box{margin-top:16px;padding:16px;border:1px solid var(--line);border-radius:12px;background:var(--soft)}
.quote-box-title{margin:0;font:700 15px/21px var(--body);color:var(--ink)}
.quote-box-text{margin:4px 0 12px;font:400 13px/19px var(--body);color:var(--c-2nd)}
.quote-box-row{display:flex;flex-wrap:wrap;gap:10px;align-items:center}
.quote-box-row .add{flex:1;min-width:200px}
.quote-link{display:block;margin:12px 0 0;padding:0;border:0;background:none;font:600 13px/18px var(--body);color:var(--c-2nd);text-decoration:underline;cursor:pointer}
.quote-link:hover{color:var(--primary)}
.promises{list-style:none;margin:28px 0 0;padding:0;border-top:1px solid var(--c-line)}
.promises li{display:flex;align-items:flex-start;gap:12px;padding:14px;border-bottom:1px solid var(--c-line)}
.promises li:last-child{border-bottom-color:transparent}
.promises .dot{flex:none;width:8px;height:8px;margin-top:5px;border-radius:50%;background:var(--primary)}
.promises div{flex:1;display:grid;gap:3px}
.promises strong{font:700 13px/1.4 var(--body);color:var(--ink)}
.promises div span{font-size:13px;line-height:1.45;color:var(--c-2nd)}
.promises svg{flex:none;color:var(--c-2nd)}
.details{margin-top:64px;padding-block:54px;background:#fff;scroll-margin-top:40px}
.details-in{max-width:1320px}
.section-title{margin:0;font:400 28px/1.2 var(--head);letter-spacing:.2px;text-transform:uppercase;color:var(--ink)}
.section-title::after{content:"";display:block;width:72px;height:2px;margin-top:10px;background:var(--primary)}
.section-title.accent{color:var(--primary)}
.section-title:is([style*="text-align:center"],[style*="text-align: center"])::after{margin-inline:auto}
.section-title:is([style*="text-align:right"],[style*="text-align: right"])::after{margin-left:auto}
.sheet-row{display:grid;grid-template-columns:minmax(0,1fr) var(--hp-w,340px);align-items:start;gap:56px}
.sheet{min-width:0;max-width:820px}
.sheet h3{margin:0;font:800 12px/1.4 var(--body);letter-spacing:1px;text-transform:uppercase;color:var(--primary)}
.description{max-width:720px;margin:0;font-size:15.5px;line-height:1.7;color:var(--ink)}.description p{margin:0 0 12px}.description p:last-child{margin-bottom:0}
/* The description and the sheet folded, the description open (owner,
   2026-11-20: «bloque → plegable»). */
.pd-fold{border-top:1px solid var(--c-line)}
.pd-fold:last-child{border-bottom:1px solid var(--c-line)}
.pd-fold summary{display:flex;align-items:center;justify-content:space-between;gap:16px;padding:22px 0;cursor:pointer;list-style:none}
.pd-fold summary::-webkit-details-marker{display:none}
.pd-fold summary h2{margin:0;font:500 24px/1.2 var(--head);color:var(--ink)}
.pd-fold summary h2[style*="text-align:"]{flex:1 1 auto}
.pd-fold .fold-chev{flex:none;color:var(--ink);transition:transform .2s}
.pd-fold[open] .fold-chev{transform:rotate(180deg)}
.pd-fold-body{padding:0 0 28px}
.group+.group{margin-top:28px}
.group dl{margin:8px 0 0}
.group dl>div{display:grid;grid-template-columns:5fr 7fr;padding:12px 0;border-bottom:1px solid var(--c-line)}
.group dt{padding:1px 16px 0 0;font-size:14px;line-height:1.4;color:var(--c-2nd)}
.group dd{margin:0}
.group .value{display:block;font:700 14.5px/1.4 var(--body);color:var(--ink)}
.group .detail{display:block;font-size:12.5px;line-height:1.4;color:var(--c-muted)}
.group .hint{grid-column:1/-1;margin:4px 0 0;font-size:12.5px;line-height:1.45;color:var(--c-muted)}
.origin{margin:16px 0 0;font-size:12.5px;color:var(--c-muted)}
.help{padding:22px;border:1px solid var(--c-line);border-radius:8px;background:var(--c-soft);color:var(--primary)}
.sheet-row.only-help{grid-template-columns:minmax(0,420px)}.sheet-row.no-help{grid-template-columns:minmax(0,1fr)}
.help-title{margin:12px 0 8px;font:400 17px/1.3 var(--head);color:var(--ink)}
.help p:not(.help-title){margin:0;font-size:14px;line-height:1.55;color:var(--c-2nd)}
.ask{display:flex;align-items:center;justify-content:center;gap:8px;height:46px;margin-top:16px;border:1px solid var(--primary);border-radius:5px;color:var(--primary);font:700 14px var(--body);text-decoration:none}
.ask:hover{background:color-mix(in srgb,var(--primary) 6%,transparent)}
.fits{background:var(--soft);margin-top:56px}
.fits-in{width:min(1320px,calc(100% - 96px));margin-inline:auto;padding-block:48px 52px;container-type:inline-size}
.fits-eyebrow{margin:0;font:700 12px/1.4 var(--body);letter-spacing:.14em;text-transform:uppercase;color:var(--muted)}
.fits-title{margin:6px 0 0;font:400 28px/1.2 var(--head);letter-spacing:.2px;text-transform:uppercase;color:var(--ink)}
.fits-note{max-width:720px;margin:10px 0 0;font-size:15px;line-height:1.6;color:var(--on-variant)}
.fits-list{display:grid;grid-template-columns:minmax(0,1fr);gap:12px;list-style:none;margin:24px 0 0;padding:0}
@container (min-width:720px){.fits-list{grid-template-columns:repeat(2,minmax(0,1fr))}}
@container (min-width:1140px){.fits-list{grid-template-columns:repeat(3,minmax(0,1fr))}}
.fit{display:flex;align-items:center;gap:12px;padding:12px;border-radius:var(--r);background:#fff}
.fit-card{flex:1;min-width:0;display:flex;align-items:center;gap:14px;color:var(--ink);text-decoration:none}
.fit-card:hover .fit-name{text-decoration:underline;text-underline-offset:3px}
.fit-card:focus-visible,.fit-add:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.fit-shot{flex:none;display:grid;place-items:center;width:84px;height:84px;border-radius:10px;background:var(--soft)}
.fit-shot img{width:68px;height:68px;object-fit:contain;mix-blend-mode:multiply}
.fit-text{min-width:0;display:flex;flex-direction:column;gap:4px}
.fit-name{font:600 14.5px/1.35 var(--body);display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.fit-price{font:700 16px/1.3 var(--body);font-variant-numeric:tabular-nums}
.fit-add{flex:none;min-width:96px;height:44px;padding:0 16px;border:1.5px solid var(--primary);border-radius:22px;background:#fff;color:var(--primary);font:700 14px var(--body);cursor:pointer}
.fit-add:hover{background:color-mix(in srgb,var(--primary) 6%,#fff)}
.fit-add.is-done{border-color:var(--ok);background:var(--ok);color:#fff}
@media (max-width:899.98px){.fits-in{width:calc(100% - 32px);padding-block:36px 40px}.fits-title{font-size:24px}}
.related{max-width:1320px;margin-block:80px 88px}
.related-box{container-type:inline-size;margin-top:28px}
.related-cards{--cols:2;--ratio:.66;display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));gap:28px 6px;list-style:none;margin:0;padding:0}
@container (min-width:820px){.related-cards{--cols:3;--ratio:.71}}
@container (min-width:820px){.related-cards{gap:36px 8px}}
@container (min-width:1180px){.related-cards{--cols:4;--ratio:.73;gap:40px 8px}}

/* Product cards (related products and the catalog grid): the card is
   _CatalogProductCard; the grid takes websiteCatalogGridMetrics' columns,
   ratios and gaps, read on the grid's own width (Flutter reads the window, so
   at 1000 px it squeezes four columns of 146 px beside the rail). The
   thresholds put a full desktop and a phone on Flutter's exact numbers. */
.cards-box{container-type:inline-size}
/* The tiles stand close together like one wall (Canyon's idea,
   2026-10-24): 8 px between columns, 6 on a phone. */
.cards{--cols:4;--ratio:.75;display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));gap:40px var(--cd-x,16px);list-style:none;margin:0;padding:0}
.cards.compact{--cols:5;gap:40px var(--cd-x,14px)}.cards.editorial{--cols:4;--ratio:.82}
@container (max-width:987px){.cards,.cards.compact{--cols:4;--ratio:.72;gap:36px var(--cd-x,14px)}.cards.editorial{--cols:3;--ratio:.76}}
@container (max-width:859px){.cards,.cards.compact,.cards.editorial{--cols:3;--ratio:.69;gap:30px min(var(--cd-x,12px),24px)}}
@container (max-width:567px){.cards,.cards.compact,.cards.editorial{--cols:2;--ratio:.63;gap:28px min(var(--cd-x,10px),14px)}}
@container (max-width:367px){.cards,.cards.compact,.cards.editorial{--cols:2;--ratio:.58;gap:26px min(var(--cd-x,8px),10px)}}
.card{min-width:0}
/* 2026-11-30: the rounded tile lit from above (a white supplier photo melts
   into it), then the brand, the name as written and the price in ink, as
   the editor blocks' card (`productCard`). */
.card a{display:flex;flex-direction:column;aspect-ratio:var(--ratio);color:var(--ink);text-decoration:none}
.card .shot{position:relative;flex:1;min-height:0;border-radius:12px;background:radial-gradient(130% 95% at 50% 30%,#fff 0%,color-mix(in srgb,var(--ink) 4%,#fff) 55%,color-mix(in srgb,var(--ink) 9%,#fff) 100%);overflow:hidden;isolation:isolate}
.card .shot img,.card .no-photo{position:absolute;inset:10%;width:80%;height:80%;object-fit:contain;mix-blend-mode:multiply;transition:transform .5s cubic-bezier(.2,.7,.2,1)}
/* «Agotado» as a tag in the tile's corner, not beside the price. */
.card .out{position:absolute;top:12px;left:12px;z-index:1;padding:5px 9px;border-radius:999px;background:#fff;box-shadow:0 1px 2px rgb(0 0 0/.1);font:700 10.5px/1 var(--body);letter-spacing:.09em;text-transform:uppercase;color:var(--ink)}
.card .no-photo{display:grid;place-items:center;color:#c7cfda}
.card .info{flex:none;height:100px;padding:12px 2px 0;display:flex;flex-direction:column;gap:3px}
.card .maker{min-height:15px;font:600 11px/15px var(--body);letter-spacing:.11em;text-transform:uppercase;color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.card .name{font:500 15px/1.35 var(--body);color:var(--ink);display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
/* One card per model (20261120230000): «2 colores · 3 tallas» under a name
   of one line, so the row of cards still lines up. */
.card .model-vars{font:500 12.5px/17px var(--body);color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.card.has-variants .name{-webkit-line-clamp:1}
.card .row{display:flex;align-items:baseline;justify-content:space-between;gap:8px;margin-top:auto}
.card .p{font:500 19px/1.15 var(--head);letter-spacing:.01em;font-variant-numeric:tabular-nums;color:var(--ink);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.card a:focus-visible{outline:2px solid var(--primary);outline-offset:4px;border-radius:14px}
@media (hover:hover){
.card a:hover .shot img{transform:scale(1.05)}
.card a:hover .name{text-decoration:underline;text-underline-offset:3px}
}
@media (max-width:567.98px){.card .name{font-size:14px}.card .p{font-size:18px}.card .info{height:96px}.card .out{top:8px;left:8px}}
@media (prefers-reduced-motion:reduce){.card .shot img{transition:none}}

/* Catalog: product_catalog_page.dart and catalog_collection_presentation.dart */
/* As tall as it is set, or as its words need: they are never cut. */
.hero{position:relative;display:grid;align-items:center;min-height:var(--hero,130px);color:#fff;background:linear-gradient(90deg,#0c2234,#315266);overflow:hidden}
.hero img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
.hero::after{content:"";position:absolute;inset:0;background:rgba(0,0,0,var(--shade,.35))}
.hero .wrap{position:relative;z-index:1;width:100%;max-width:1504px;padding:24px 56px}
.hero.center .wrap{text-align:center}.hero.center .hero-text{margin-inline:auto}
.hero-text{max-width:720px}
/* A text whose box a person made wider goes past the design's column. */
:is(.hero-text,.pl-hero-text):has(>[style*="max-width:none"],>[style*="max-width: none"]){max-width:100%!important}
.eyebrow{margin:0 0 12px;font:800 11px/1.2 var(--body);letter-spacing:1.8px;text-transform:uppercase}
.hero h1{margin:0;font:900 48px/.98 var(--body);letter-spacing:.8px;text-transform:uppercase;color:#fff}
.hero-intro{margin:16px 0 0;font-size:16px;line-height:1.5;color:rgba(255,255,255,.92);display:-webkit-box;-webkit-line-clamp:4;-webkit-box-orient:vertical;overflow:hidden}
.subcats{border-block:1px solid #eee}
/* Flutter pads each link 22 px on its right, the last one too, and centers the row. */
.subcats ul{display:flex;width:max-content;max-width:100%;list-style:none;margin:0 auto;padding:12px 0;overflow-x:auto;scrollbar-width:none}.subcats li{padding-right:22px}
.subcats a{display:block;padding:5px 0;font:800 11px/1.2 var(--body);letter-spacing:.7px;text-transform:uppercase;color:rgba(0,0,0,.87);text-decoration:none;white-space:nowrap}
.subcats a:hover{color:var(--primary)}
/* A category's pages for a measure or a brand (2026-10-23). */
.landings{border-bottom:1px solid #eee}
.landings .wrap{display:flex;align-items:center;gap:14px;max-width:1560px;padding:10px 28px}
.landings-label{flex:none;font:800 11px/1.2 var(--body);letter-spacing:.7px;text-transform:uppercase;color:var(--muted)}
.landings ul{display:flex;gap:8px;min-width:0;list-style:none;margin:0;padding:2px 0;overflow-x:auto;scrollbar-width:none}
.landings a{display:inline-flex;align-items:center;min-height:40px;padding:0 16px;border:1px solid var(--line);border-radius:999px;background:#fff;font:600 14px/1 var(--body);color:var(--ink);text-decoration:none;white-space:nowrap}
.landings a:hover{border-color:var(--primary);color:var(--primary)}
.landings a:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.landings a[aria-current]{border-color:var(--primary);background:var(--primary);color:#fff}
/* The category's guide and its questions, under the list. */
.guide{border-top:1px solid #eee;background:var(--soft)}
.guide-in{display:grid;grid-template-columns:minmax(0,1.1fr) minmax(0,1fr);gap:64px;align-items:start;max-width:1560px;padding:var(--gd-y,60px) 28px}
.guide-in>:only-child{grid-column:1/-1;max-width:820px}
.guide-t{margin:0 0 18px;font:800 30px/1.15 var(--body);letter-spacing:.2px;color:var(--ink);text-wrap:balance}
.guide-text p{max-width:68ch;margin:0 0 14px;font-size:16px;line-height:1.65;color:var(--on-variant)}
.guide-text .guide-link{display:flex;align-items:center;gap:2px;margin-top:20px}
.guide-link a{font:700 15px/1.4 var(--body);color:var(--primary);text-decoration:none}
.guide-link a:hover{text-decoration:underline}
.guide-link svg{color:var(--primary)}
.guide-qt{margin:0 0 6px;font:800 13px/1.2 var(--body);letter-spacing:.8px;text-transform:uppercase;color:var(--ink)}
.guide-q{border-bottom:1px solid var(--line)}
.guide-q summary{display:flex;justify-content:space-between;align-items:center;gap:16px;min-height:56px;padding-block:12px;list-style:none;cursor:pointer;font:600 16px/1.4 var(--body);color:var(--ink)}
.guide-q summary::-webkit-details-marker{display:none}
.guide-q summary:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.guide-q .plus{flex:none;color:var(--primary);transition:transform .2s}
.guide-q[open] .plus{transform:rotate(45deg)}
.guide-q p{max-width:68ch;margin:0 0 16px;font-size:15px;line-height:1.6;color:var(--on-variant)}
@media (max-width:979px){.guide-in{grid-template-columns:minmax(0,1fr);gap:36px}}
@media (prefers-reduced-motion:reduce){.guide-q .plus{transition:none}}
.top .wrap,.catalog.wrap,.subcats .wrap{max-width:1560px;padding-inline:28px}
.catalog{display:grid;grid-template-columns:var(--fl-w,236px) minmax(0,1fr);gap:40px;padding-block:30px;align-items:start}
.filters-panel,.results{min-width:0}
/* The rail's words were placed on their glyphs from 33 px down. */
.filters-panel{padding-top:3px}
.filters{display:flex;flex-direction:column}
.sheet-head .grab,.sheet-close,.sheet-dim,.sort-sheet,.sheet-check,.bar-button{display:none}
.side-title{margin:0 0 20px;font:600 16px/1.3 var(--body);letter-spacing:.2px;color:rgba(0,0,0,.87)}
.search{display:flex;margin:0 0 24px}
.search input{width:100%;height:48px;border:1px solid #d7d7d7;border-radius:4px;padding:0 16px 0 48px;font:400 14px var(--body);color:var(--ink);background:#f5f5f5 url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cpath fill='%23bdbdbd' d='M15.5 14h-.79l-.28-.27A6.47 6.47 0 0 0 16 9.5 6.5 6.5 0 1 0 9.5 16c1.61 0 3.09-.59 4.23-1.57l.27.28v.79l5 4.99L20.49 19l-4.99-5zm-6 0C7.01 14 5 11.99 5 9.5S7.01 5 9.5 5 14 7.01 14 9.5 11.99 14 9.5 14z'/%3E%3C/svg%3E") no-repeat 14px center/20px}
.search input::placeholder{color:#9e9e9e}
.search input:focus-visible{outline:none;border-color:var(--primary);box-shadow:inset 0 0 0 1px var(--primary)}
.facet+.facet{margin-top:18px;padding-top:18px;border-top:1px solid #eee}
.facet h2{display:flex;align-items:center;gap:6px;margin:0 0 11px;font:700 14px/20px var(--body);letter-spacing:.2px;text-transform:none;color:rgba(0,0,0,.87)}
.facet:has(.check) h2{margin-bottom:8px}.facet:has(.onward) h2{margin-bottom:4px}
.facet h2 .info{display:flex;color:rgba(0,0,0,.45);cursor:help}
.facet ul{list-style:none;margin:0;padding:0}
.facet-hint{margin:4px 0 0;font:400 12.5px/1.45 var(--body);color:rgba(0,0,0,.55)}
.tree .all{margin-bottom:4px}
.tree .row{display:flex;align-items:center}
.tree .chev{flex:none;display:flex;align-items:center;width:22px;height:20px;color:#757575;cursor:pointer}
.tree .chev svg{transition:transform .2s}
.branch,.more-check{position:absolute;opacity:0;pointer-events:none}
.branch:checked+.row .chev svg{transform:rotate(90deg)}
.branch:focus-visible+.row .chev{outline:3px solid var(--accent);border-radius:4px}
.branch:not(:checked)~ul{display:none}
.tree a{flex:1;min-width:0;display:flex;align-items:center;gap:10px;padding:8px 0;font:400 13px/20px var(--body);color:#616161;text-decoration:none}
.tree a:hover{color:#000}
.tree .radio{flex:none;display:grid;place-items:center;width:16px;height:16px;border:1.5px solid #bdbdbd;border-radius:50%;color:#fff}
.tree a[aria-current]{color:#000;font-weight:600}.tree a[aria-current] .radio{background:#000;border-color:#000}
.onward a{display:flex;align-items:center;min-height:48px;padding:6px 0;font:500 13px/1.3 var(--body);color:#424242;text-decoration:none}
.onward a>span:first-child{flex:1;min-width:0}
.onward a:hover{color:#000}.onward a[aria-current]{color:#000;font-weight:700;cursor:default}
.onward .n{margin-left:8px;font:600 12px var(--body);color:#757575}
.onward svg{margin-left:2px;color:#9e9e9e}.onward .go-gap{width:18px}
.check{display:flex;align-items:center;gap:6px;padding:5px 0;font:400 13px/20px var(--body);color:rgba(0,0,0,.87);cursor:pointer}
.check input{appearance:none;-webkit-appearance:none;flex:none;width:18px;height:18px;margin:7px;border:2px solid #616161;border-radius:2px;background:#fff;cursor:pointer}
.check input:checked{border-color:var(--primary);background:var(--primary) url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cpath fill='%23fff' d='M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z'/%3E%3C/svg%3E") center/14px no-repeat}
.check-text{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.check:has(:checked) .check-text{font-weight:600}
.check .n{font-size:12px;color:#9e9e9e}
.check.strong{gap:8px;padding:4px 0}.check.strong .check-text{font-weight:600;white-space:normal}
.more-check:not(:checked)~.more-rows{display:none}
.more{display:inline-flex;align-items:center;min-height:40px;padding:6px 0;font:600 14px/20px var(--body);color:var(--primary);cursor:pointer}
.more .when-open,.more-check:checked~.more .when-closed{display:none}
.more-check:checked~.more .when-open{display:inline}
.more-check:focus-visible~.more{outline:3px solid var(--accent);outline-offset:2px}
.range{margin:4px 0 0;font-size:12px;color:#757575}
.price-range{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:10px}
.field{position:relative;display:block}
.field input{width:100%;height:40px;border:1px solid #8e8e8e;border-radius:4px;padding:0 10px;font:400 14px var(--body);color:var(--ink);background:#fff;-moz-appearance:textfield}
.field input::-webkit-inner-spin-button,.field input::-webkit-outer-spin-button{-webkit-appearance:none;margin:0}
.field-label,.field-prefix{position:absolute;left:10px;top:50%;transform:translateY(-50%);font:400 14px/1 var(--body);color:#616161;pointer-events:none}
.field-label{margin-left:-4px;padding:0 4px;background:#fff;transition:top .15s,font-size .15s}
.field-prefix{opacity:0}
.field input:focus,.field input:not(:placeholder-shown){padding-left:22px}
.field input:focus~.field-label,.field input:not(:placeholder-shown)~.field-label{top:0;font-size:11px}
.field input:focus~.field-prefix,.field input:not(:placeholder-shown)~.field-prefix{opacity:1}
.field input:focus{outline:none;border:2px solid var(--primary);padding-left:21px}
.field input:focus~.field-label{color:var(--primary)}
.price-actions{display:flex;align-items:center;gap:4px;margin-top:8px}
.apply-now{flex:1;height:40px;border:1.5px solid var(--primary);border-radius:8px;background:transparent;color:var(--primary);font:600 14px var(--body);cursor:pointer}
.apply-now:hover{background:color-mix(in srgb,var(--primary) 8%,transparent)}
.price-clear{display:grid;place-items:center;width:40px;height:40px;border-radius:50%;color:var(--on-variant)}
.price-clear:hover{background:var(--soft)}
.apply{margin-top:8px;height:40px;padding:0 14px;border:1px solid var(--ink);border-radius:8px;background:#fff;color:var(--ink);font:600 13px var(--body);cursor:pointer}
.js .apply{display:none}
.results{container-type:inline-size}
.results-head{display:grid;grid-template-columns:minmax(0,1fr) auto;grid-template-areas:"h c" "n n" "s s";column-gap:24px;align-items:center}
.results-head>.trail{grid-area:h}
.controls{grid-area:c;display:flex;align-items:center}
/* Flutter's heading row is its title's 1.5 line (30 px), then 8 px, the
   count's line (19.5, which Flutter's text rounds up to 20) and 28 px to the
   grid. Laid out on those boxes the column was 2 px low (2026-10-05). */
.count{grid-area:n;margin:8px 0 0;font-size:13px;line-height:20px;color:#757575}.count .narrow{display:none}
.scope{grid-area:s;display:flex;flex-wrap:wrap;gap:4px 10px;margin:5px 0 0;font-size:12.5px;color:#475569}.scope a{font-weight:700;text-decoration:none}
@container (max-width:819px){.results-head{grid-template-columns:minmax(0,1fr);grid-template-areas:"h" "c" "n" "s"}.controls{justify-self:end;margin-top:12px}}
.trail{position:relative;display:flex;flex-wrap:wrap;align-items:center;gap:4px 8px;margin:0;padding-left:16px;font:700 20px/1.5 var(--body);letter-spacing:.5px;color:#000}
.trail::before{content:"";position:absolute;left:0;top:50%;width:4px;height:24px;margin-top:-12px;background:#000}
.trail a{padding:2px 0;color:#616161;font-weight:600;text-decoration:none}.trail a:hover{color:#000}
.trail strong{padding:2px 0;color:#000;font-weight:800}
.trail a+a::before,.trail a+strong::before{content:"/";margin-right:8px;color:#bdbdbd;font-weight:500}
.order{display:flex;flex-wrap:wrap;align-items:center;gap:12px 16px}
.order label{display:flex;align-items:center;gap:8px;font-size:13px;color:#757575}
.order select{appearance:none;-webkit-appearance:none;height:26px;border:1px solid #e0e0e0;border-radius:0;padding:0 36px 0 12px;font:400 13px var(--body);color:rgba(0,0,0,.87);background:#fff url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'%3E%3Cpath fill='%23616161' d='M7 10l5 5 5-5z'/%3E%3C/svg%3E") no-repeat right 12px center/24px;cursor:pointer}
.notice{margin:12px 0 0;padding:10px 14px;border-radius:8px;background:#fff4e5;color:#7a3e00;font-size:14px}
.cards-box,.empty{margin-top:28px}
.empty{display:grid;justify-items:center;padding:64px;text-align:center;color:#757575;font-size:13px}
.empty svg{margin-bottom:16px;color:#bdbdbd}.empty p{margin:0}
.empty-title{margin-bottom:8px!important;font:500 16px/1.4 var(--body);color:rgba(0,0,0,.54)}
.empty-clear{display:inline-flex;align-items:center;min-height:44px;margin-top:12px;padding:10px 16px;font:700 13px/1.2 var(--body);color:var(--primary);text-decoration:none;border-radius:4px}
.empty-clear:hover{background:color-mix(in srgb,var(--primary) 6%,transparent)}
.empty-clear:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.empty>p:not(.empty-title){max-width:440px;line-height:1.5}
.empty-ways{display:flex;flex-wrap:wrap;justify-content:center;align-items:center;gap:4px 12px;margin-top:8px}
.empty-ask{display:inline-flex;align-items:center;gap:8px;min-height:44px;margin-top:12px;padding:10px 18px;border:1px solid var(--primary);border-radius:5px;font:700 13px/1.2 var(--body);color:var(--primary);text-decoration:none}
.empty-ask:hover{background:color-mix(in srgb,var(--primary) 6%,transparent)}
.empty-ask:focus-visible{outline:2px solid var(--primary);outline-offset:2px}
.pager{display:flex;justify-content:center;align-items:center;flex-wrap:wrap;margin-top:32px}
.pager .step{display:inline-flex;align-items:center;min-height:40px;padding:10px 14px;border-radius:20px;color:#616161;font:600 14px/20px var(--body);text-decoration:none}
.pager .step:hover{background:color-mix(in srgb,var(--primary) 8%,transparent)}
.pager .step-gap{width:100px}
.pager>:first-child{margin-right:16px}.pager>:last-child{margin-left:16px}
.pager .num{display:grid;place-items:center;width:36px;height:36px;margin:0 2px;border-radius:4px;font:400 14px var(--body);color:#616161;text-decoration:none}
.pager a.num:hover{background:rgba(0,0,0,.05)}
.pager .num[aria-current]{background:#b71c1c;color:#fff;font-weight:600}
.pager .gap{padding:0 4px;color:#757575}

/* Oswald «bold» as Flutter draws it: the default weight with the outline
   emboldened (Skia's fake bold), so the letters keep their 400 advances. */
.buy h1,.price,.highlights dd,.section-title,.help-title,.foot-title,.foot-sec summary,.follow,.foot-name,.logo-name,.notfound h1{-webkit-text-stroke:.032em currentColor}
/* Footer: public_store_layout.dart, _buildFooter from 800 px up and
   _buildMobileFooter below. The brand glyphs are Font Awesome's, from the
   font Flutter's build already serves. */
@font-face{font-family:FaBrands;src:url(/assets/packages/font_awesome_flutter/lib/fonts/fa-brands-400.ttf) format("truetype");font-display:block}
.fab{font:normal 22px/1 FaBrands}
.foot{background:var(--foot);color:rgba(255,255,255,.7)}
.foot a{color:inherit;text-decoration:none}.foot a:hover{color:#fff}
.foot ul{list-style:none;margin:0;padding:0}
.foot-wide{max-width:calc(var(--ft-w,1200px) + 48px);margin:0 auto;padding:var(--ft-y,24px) 24px}
/* Its width (Flutter's `Wrap`, as wide as its widest run) is
   `SiteFooter.wrapCss`, computed from the columns the store has. */
.foot-grid{display:flex;flex-wrap:wrap;gap:24px var(--ft-gap,32px)}
.foot-brand{flex:none;width:var(--ft-brand,250px)}.foot-col{flex:none;width:var(--ft-col,200px)}
.foot-logo{display:flex}.foot-logo img{height:var(--ft-logo,60px);width:auto;max-width:100%;object-fit:contain;filter:brightness(0) invert(1)}
.foot-name{font:400 26px var(--head);color:#fff;text-transform:uppercase}
.foot-about{margin:16px 0 0;font-size:calc(var(--ft-tx,14px) + 2px);line-height:1.5}
.foot-social{display:flex;flex-wrap:wrap;gap:8px;margin-top:24px}
.foot-social a{display:grid;place-items:center;width:40px;height:40px;border-radius:50%}
.foot-social a:hover{background:rgba(255,255,255,.08)}
.foot-title{margin:0 0 16px;font:400 calc(var(--ft-tx,14px) + 2px)/1.5 var(--head);letter-spacing:.15px;color:#fff}
.foot-col li{padding-bottom:8px;font-size:var(--ft-tx,14px);line-height:1.5;letter-spacing:.4px}
.foot-col a[aria-current]{font-weight:700}
.foot .contact li{display:flex;align-items:flex-start;gap:8px;padding-bottom:12px}
.foot .contact svg{flex:none}
/* Flutter leaves 12 px under the address and the phone, none under the
   email: it shows when «Contacto» wraps to a row of its own. */
.foot-col .contact .mail{padding-bottom:0}
.payments{margin-top:32px;text-align:center}
/* The label's line is 16 px in Flutter (`bodySmall` at 11 px), and the
   badges sit at the top of their row, as a `Wrap` lays them out. */
.payments p{margin:0 0 16px;font-size:11px;line-height:16px;letter-spacing:.5px;color:rgba(255,255,255,.6)}
.payments ul{display:flex;justify-content:center;align-items:flex-start;flex-wrap:wrap;gap:12px}
.pay-logo{display:block;width:150px;height:60px;object-fit:contain}
.pay-chip{display:inline-flex;align-items:center;gap:7px;height:32px;padding:0 10px;border-radius:6px;border:1px solid rgba(255,255,255,.24);background:rgba(255,255,255,.1);color:rgba(255,255,255,.7);font:600 11px var(--body)}
.foot-rule{margin:0;border:0;border-top:1px solid rgba(255,255,255,.24)}
/* Without the payment methods the columns keep their air above the line. */
.foot-grid+.foot-rule{margin-top:32px}
.legal{margin:24px 0 0;font-size:14px;line-height:21px;letter-spacing:.4px;text-align:center}
.foot-narrow{display:none;padding:var(--ftn-y,32px) 16px 24px}
@media (max-width:799px){
.foot-wide{display:none}.foot-narrow{display:block}
.foot-narrow>.foot-logo{display:flex;justify-content:center;margin-bottom:32px}.foot-narrow>.foot-logo img{height:var(--ftn-logo,50px);max-width:min(100%,calc(var(--ftn-logo,50px)*5))}
.foot-sec summary{display:flex;align-items:center;justify-content:space-between;min-height:54px;padding:0 16px;font:400 calc(var(--ftn-tx,16px) - 2px)/1.4 var(--head);letter-spacing:1px;text-transform:uppercase;color:#fff;cursor:pointer;list-style:none}
.foot-sec summary::-webkit-details-marker{display:none}
.foot-sec summary svg{transition:transform .2s}.foot-sec[open] summary svg{transform:rotate(180deg)}
.foot-sec>ul{padding:0 0 16px 16px}
.foot-sec li>a,.foot-sec li>span{display:inline-block;padding:8px 0;font-size:var(--ftn-tx,16px);line-height:1.5}
.foot-sec .contact li{gap:12px;padding:0}.foot-sec .contact svg{width:18px;height:18px;margin-top:11px}
.follow{margin:32px 0 16px;padding:0 16px;font:400 14px/20px var(--head);letter-spacing:1px;text-transform:uppercase;color:#fff}
.foot-social.round{margin:0;padding:0 16px}
.foot-social.round a{width:48px;height:48px;background:rgba(255,255,255,.1);color:#fff}
.foot-narrow .legal{margin-top:32px;color:rgba(255,255,255,.54)}
}
/* Flutter's FloatingActionButton: 56 px, radius 16, black, elevation 6. */
.chat-fab{position:fixed;right:20px;bottom:20px;z-index:9;display:grid;place-items:center;width:56px;height:56px;border-radius:16px;background:#000;color:#fff;box-shadow:0 3px 5px -1px rgba(0,0,0,.2),0 6px 10px rgba(0,0,0,.14),0 1px 18px rgba(0,0,0,.12)}
.chat-fab:hover{background:#2a2a2a}
.mark-note{position:fixed;left:50%;transform:translateX(-50%);bottom:calc(16px + env(safe-area-inset-bottom,0px));z-index:30;max-width:calc(100% - 32px);padding:12px 16px;border-radius:10px;background:#1f2328;color:#fff;font:500 14px/1.4 var(--body);box-shadow:0 6px 24px rgba(0,0,0,.25);text-align:center}
/* Leaving for another page (`leaving` in the store's script): from 120 ms
   on, so a page that comes at once never shows it, a bar in the theme's
   accent runs along the window's top, over the header and the phone's
   menu, until the next page is drawn; the link clicked stays marked. */
html.leaving{cursor:progress}
html.leaving body::before{content:"";position:fixed;top:0;left:0;z-index:100;width:40%;height:3px;border-radius:0 3px 3px 0;background:var(--accent);pointer-events:none;animation:vb-going 1.1s .12s cubic-bezier(.4,0,.2,1) infinite both}
@keyframes vb-going{from{transform:translateX(-100%)}to{transform:translateX(250%)}}
.menu-sheet :is(a.pm-row,.pm-brand)[data-going]{background:color-mix(in srgb,var(--sheet-on) 8%,transparent)}
@media (prefers-reduced-motion:reduce){html.leaving body::before{width:100%;animation:vb-fade .2s .12s both}}
.holding{min-height:100vh;display:grid;place-content:center;gap:8px;padding:24px;text-align:center}
.notfound{padding-block:72px 96px;max-width:640px}.notfound h1{margin:0 0 12px;font:400 32px/1.15 var(--head);text-transform:uppercase;color:var(--ink)}.notfound p{color:var(--muted)}
.notfound a.primary-link{display:inline-block;margin-top:18px;padding:14px 22px;border-radius:12px;background:var(--primary);color:#fff;font-weight:600;text-decoration:none}

@media (max-width:1079px){
$_compactHeaderCss}
/* A desktop wide enough for the bar but not for the menu (2026-11-21): the
   header's script marks the page and the bar turns compact, as under
   1080 px, instead of the menu running under the search and the cart. */
:root.menu-compact{
$_compactHeaderCss}
@keyframes vb-sheet{from{transform:translateY(100%)}to{transform:none}}
@keyframes vb-drawer{from{transform:translateX(100%)}}
@keyframes vb-level{from{opacity:0;transform:translateX(24px)}}
@keyframes vb-fade{from{opacity:0}to{opacity:1}}
@media (max-width:359px){.top .wrap.bar{padding-inline:min(var(--hdn-x,12px),12px)}.logo img{height:calc(var(--hdn-logo,40px)*.85);max-width:calc(var(--hdn-logo,40px)*2.75)}.tools{margin-left:8px}}
@media (max-width:1099px){
.details-in,.related{width:calc(100% - 48px)}
.product{grid-template-columns:calc(var(--pd-ph,56)*1%) minmax(0,1fr)}
.photos-right{grid-template-columns:minmax(0,1fr) calc(var(--pd-ph,56)*1%)}
.buy{padding:24px 24px 40px}
}
@media (max-width:767px){
.pdp,.details-in,.related{width:calc(100% - 32px)}.pdp{margin-inline:auto;border-block:0}
.buy,.photos-right .buy{padding:0;border:0}.gallery{position:static}
.crumbs{padding:10px 16px}.crumbs [aria-current]{display:none}
.product{grid-template-columns:minmax(0,1fr);row-gap:24px}.photos-right>.gallery{order:0}
.stage{height:clamp(300px,88cqw,420px);margin-inline:-16px}
.thumbs{display:none}
.dots{display:flex;justify-content:center;gap:4px;margin:10px 0 0}
.dots button{appearance:none;display:grid;place-items:center;width:28px;height:28px;margin:0;padding:0;border:0;background:none;cursor:pointer}
.dots span{display:block;width:8px;height:8px;border-radius:4px;background:var(--outline-variant);transition:width .2s}
.dots button[aria-current] span{width:22px;background:var(--ink)}
.buy h1{font-size:30px;line-height:1.18}.buy hr{margin:20px 0}.price{font-size:38px}
.highlights{margin-top:20px}
.cart{grid-template-columns:120px minmax(0,1fr)}
.swatch-opt{width:64px;height:64px}
.pick-note{display:none}.size-list.guided{grid-template-columns:repeat(3,minmax(0,1fr))}.guided .size-opt span{font-size:12px}
.size-guide h2{font-size:15px}.size-guide :is(th,td){padding:9px 12px}.size-guide tbody>tr>*{padding-block:10px}
.trust{grid-auto-flow:row;gap:14px}.trust li{flex-direction:row;align-items:flex-start;gap:14px}
.pd-fold summary{padding:20px 0}.pd-fold summary h2{font-size:21px}
.details{margin-top:48px;padding-block:42px}
.sheet-row{grid-template-columns:minmax(0,1fr);gap:32px;margin-top:24px}.sheet{max-width:none}
.related{margin-block:56px 72px}
}
@media (max-width:699px){
.hero{min-height:calc(var(--hero,130px)*.72)}.hero .wrap{padding:16px 22px}.hero h1{font-size:32px}.hero-intro{font-size:14px;-webkit-line-clamp:3}
.subcats .wrap,.catalog.wrap{padding-inline:16px}.subcats ul{padding:9px 0}
.landings .wrap{gap:10px;padding:8px 16px}
.guide-in{padding:calc(var(--gd-y,60px)*.66) 16px}.guide-t{font-size:24px}
/* Flutter's phone heading: 18 px on its 1.5 line (27), 6 px, the count's
   20 px line, the bar 12 px below. */
.catalog{display:block;padding-block:20px 16px}.filters-panel{padding-top:0}
.results-head{grid-template-columns:minmax(0,1fr);grid-template-areas:"h" "n" "s" "c"}
.trail{font-size:18px}
.count{margin-top:6px}.count .wide{display:none}.count .narrow{display:inline}
.controls{justify-self:stretch;gap:24px;margin:12px -16px 0;padding:12px 16px;border-bottom:1px solid #eee}
.order{display:none}
.bar-button{display:inline-flex;align-items:center;gap:6px;font:400 14px/20px var(--body);letter-spacing:.2px;color:#616161;cursor:pointer}
.bar-button:last-of-type{gap:4px}
.sheet-check{display:block;position:absolute;opacity:0;pointer-events:none}
.sheet-check:focus-visible+.bar-button{outline:3px solid var(--accent);outline-offset:2px}
.cards-box,.empty{margin-top:25px}
.sheet-dim{position:fixed;inset:0;z-index:30;background:rgba(0,0,0,.54)}
.sheet-panel{position:fixed;left:0;right:0;bottom:0;z-index:31;display:none;flex-direction:column;background:#fff;border-radius:16px 16px 0 0}
.filters.sheet-panel{height:70vh;height:70dvh;max-height:90vh}
.sheet-head{display:flex;flex-wrap:wrap;align-items:center;padding:0 16px;border-bottom:1px solid var(--line)}
.sheet-head .grab{display:flex;flex:0 0 100%;justify-content:center;padding-top:12px}
.sheet-head .grab::before{content:"";width:40px;height:4px;border-radius:2px;background:#e0e0e0}
.sheet-head .side-title{flex:1;margin:16px 0;font:700 18px/48px var(--body);letter-spacing:0}
.sheet-close{display:grid;place-items:center;width:48px;height:48px;margin-right:-12px;border-radius:50%;color:var(--ink);cursor:pointer}
.sheet-close:hover{background:rgba(0,0,0,.05)}
.sheet-body{flex:1;min-height:0;overflow-y:auto;padding:16px 16px calc(16px + env(safe-area-inset-bottom,0px))}
.catalog:has(#filtros:checked) .filters,.results:has(#orden:checked) .sort-sheet{display:flex;animation:vb-sheet .25s cubic-bezier(.2,0,0,1)}
.catalog:has(#filtros:checked) .filters-panel>.sheet-dim,.results:has(#orden:checked)>.sheet-dim{display:block;animation:vb-fade .25s ease-out}
body:has(.sheet-check:checked){overflow:hidden}
.sort-sheet ul{list-style:none;margin:0;padding:0 0 calc(16px + env(safe-area-inset-bottom,0px))}
.sort-sheet a{display:flex;align-items:center;justify-content:space-between;min-height:56px;padding:0 24px 0 16px;font:400 16px/24px var(--body);color:rgba(0,0,0,.87);text-decoration:none}
.sort-sheet a[aria-current]{font-weight:600}.sort-sheet a:hover{background:rgba(0,0,0,.04)}
.pager .step span{display:none}.pager .step{padding:8px}.pager .step-gap{width:40px}
.pager>:first-child{margin-right:4px}.pager>:last-child{margin-left:4px}
}
@media (max-width:760px){
body{font-size:16px}.wrap{padding-inline:16px}
}
''';
}

/// The compact header (the phone's): the menu button and its drawer instead
/// of the menu. Under 1080 px always; wider, when the menu does not fit
/// (`_menuFitScript` in `site_layout.dart`).
const _compactHeaderCss = '''
.top .wrap.bar{padding-inline:var(--hdn-x,16px)}
.bar{min-height:var(--hdn-h,68px)}.logo{order:1;margin-right:auto;min-width:0}.logo img{height:var(--hdn-logo,40px);max-width:calc(var(--hdn-logo,40px)*3.5);object-fit:contain;object-position:left center}
.tools{order:2;gap:4px;margin-left:16px}.tools>a{width:48px;height:48px}.tools>a svg{width:23px;height:23px}.tools .login,.tools .acct{display:none}
.menu{display:none}
.menu-button{display:flex;align-items:center;justify-content:center;width:48px;height:48px;cursor:pointer;color:var(--ink);border-radius:50%}.menu-button svg{width:23px;height:23px}
.menu-toggle:focus-visible~.bar .menu-button{outline:3px solid var(--accent);outline-offset:-4px}
.sheet-scrim{position:fixed;inset:0;z-index:30;background:rgb(11 14 19 / .45)}
/* The phone's menu: a drawer from the right with the search first. An item
   with children opens its level, a pane over the drawer's first one
   (Shopify's drawer does the same); without scripts, as the link's target. */
.menu-sheet{position:fixed;top:0;right:0;bottom:0;z-index:31;width:min(420px,100%);overflow:hidden;background:#fff;color:var(--sheet-on);box-shadow:-24px 0 48px -24px rgb(15 23 42 / .35)}
.pm-pane{position:absolute;inset:0;display:flex;flex-direction:column;background:#fff}
.menu-toggle:checked~.sheet-scrim{display:block;animation:vb-fade .25s ease-out}
.menu-toggle:checked~.menu-sheet{display:block;animation:vb-drawer .25s cubic-bezier(.2,0,0,1)}
body:has(.menu-toggle:checked){overflow:hidden}
.pm-top{flex:none;display:flex;align-items:center;gap:4px;height:calc(60px + env(safe-area-inset-top,0px));padding:env(safe-area-inset-top,0px) 8px 0 20px;border-bottom:1px solid var(--sheet-line)}
.pm-title{flex:1;font:600 20px/1 var(--head)}
.pm-x{display:grid;place-items:center;flex:none;width:48px;height:48px;margin-left:auto;border-radius:50%;color:var(--sheet-on);cursor:pointer}
.pm-x:hover{background:color-mix(in srgb,var(--sheet-on) 6%,transparent)}
.pm-scroll{flex:1;min-height:0;overflow-y:auto;overscroll-behavior:contain;padding-bottom:calc(24px + env(safe-area-inset-bottom,0px))}
.pm-search{display:flex;align-items:center;gap:10px;min-height:48px;margin:16px 20px 8px;padding:0 14px;border:1px solid var(--sheet-line);border-radius:10px;color:var(--sheet-onv);font:400 16px/1.2 var(--body);text-decoration:none}
.pm-search span{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pm-row{display:flex;align-items:center;gap:14px;min-height:52px;padding:6px 20px;border-bottom:1px solid color-mix(in srgb,var(--sheet-line) 60%,transparent);color:var(--sheet-on);text-decoration:none;font:500 16px/1.25 var(--body);cursor:pointer;list-style:none}
.pm-row>span:not(.ic){flex:1;min-width:0}
.pm-row.top{font:500 17px/1.2 var(--head);letter-spacing:.05em;text-transform:uppercase}
.pm-row .ic{display:grid;place-items:center;flex:none;width:22px;height:22px;color:var(--primary)}
.pm-row .go{flex:none;color:var(--sheet-onv)}
.pm-brands{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;padding:12px 16px 8px}
.pm-brand{display:flex;align-items:center;gap:10px;min-width:0;min-height:58px;padding:6px 10px 6px 6px;border:1px solid color-mix(in srgb,var(--sheet-line) 80%,transparent);border-radius:12px;color:var(--sheet-on);text-decoration:none}
.pm-brand:active{background:color-mix(in srgb,var(--primary) 4.5%,transparent)}
.pm-brand:focus-visible{outline:2px solid var(--primary);outline-offset:-2px}
.pm-brand-logo{flex:none;position:relative;display:flex;align-items:center;justify-content:center;box-sizing:border-box;width:58px;height:44px;border-radius:8px;background:#fff var(--logo,none) 0 0/25600% 25600% no-repeat;overflow:hidden}
.pm-brand-logo::after{content:"";position:absolute;inset:0;border-radius:inherit;box-shadow:inset 0 0 0 1px rgb(15 23 42 / .08);pointer-events:none}
.pm-brand-logo img{display:block;flex:none;width:55px;height:55px;object-fit:contain}
.pm-brand-word{font:700 15px/1 var(--head);letter-spacing:.04em;color:#1e293b}
.pm-brand-name{min-width:0;font:500 14px/1.3 var(--body);color:var(--sheet-on);display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2;overflow:hidden}
.pm-row:hover,.pm-row:active{background:color-mix(in srgb,var(--primary) 4.5%,transparent)}
.pm-row[aria-current]{color:var(--primary);font-weight:600}
.pm-row:focus-visible,.pm-back:focus-visible,.pm-x:focus-visible,.pm-search:focus-visible{outline:2px solid var(--primary);outline-offset:-2px}
.sheet-all{color:var(--primary);font-weight:600}
.pm-h{margin:12px 20px 6px;font:600 28px/1.15 var(--head);color:var(--sheet-on)}
.pm-back{display:inline-flex;align-items:center;gap:2px;min-height:44px;padding:0 10px 0 2px;margin-left:-10px;border-radius:8px;color:var(--primary);font:600 15px/1 var(--body);text-decoration:none}
.pm-foot{display:flex;flex-direction:column;gap:10px;padding:24px 20px 8px}
.pm-btn{display:flex;align-items:center;justify-content:center;gap:8px;min-height:48px;border-radius:10px;background:var(--primary);color:#fff;text-decoration:none;font:600 15px/1 var(--body)}
.sheet-out{display:flex;align-items:center;justify-content:center;gap:8px;min-height:44px;border:0;background:none;color:#b42318;font:600 15px/1 var(--body);cursor:pointer}
.pm-help{display:flex;align-items:center;gap:12px;padding:14px 16px;border-radius:10px;background:var(--soft);color:var(--sheet-on);text-decoration:none;font:400 15px/1.35 var(--body)}
.pm-help svg{flex:none;color:var(--primary)}.pm-help strong{font-weight:600;color:var(--primary)}
.pm-level{display:none}
.pm-level:target,.pm-level.on{display:flex;animation:vb-level .22s ease-out}
/* What an open level covers is hidden: Chrome paints the covered pane's
   scrolling list over the level otherwise (2026-10-25). */
.pm-pane:has(~ .pm-level:is(.on,:target)){visibility:hidden}
@media (prefers-reduced-motion:reduce){.menu-toggle:checked~.menu-sheet,.pm-level{animation:none!important}}
''';
