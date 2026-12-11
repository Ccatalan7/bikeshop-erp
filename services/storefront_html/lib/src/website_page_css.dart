import 'package:vinabike_public_core/modules/website/models/website_block_surface_spec.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';

import 'block_composition.dart';
import 'block_surface.dart';
import 'css_values.dart';
import 'home_page_model.dart';
import 'website_brand_logos_view.dart';
import 'website_reviews_view.dart';
import 'website_route_view.dart';
import 'website_section_blocks_view.dart';
import 'website_video_banner_view.dart';
import 'policy_page_model.dart';

/// A Flutter text box: each line is the font size times the height, rounded
/// to a whole pixel (SkParagraph's rounding), so a page of paragraphs lands
/// on the same pixels.
String _lh(double fontSize, double height) =>
    '${(fontSize * height).round()}px';

String _n(double value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

/// The theme's text styles (`WebsiteTextStyle`) as the page's `--ts-*`
/// variables, a size and a line height each, by the window's band: what a
/// text whose formatting names one is drawn at ([textFormattingCss]).
String websiteTextStyleVars(WebsiteThemeRoles theme) {
  String band(WebsiteTextBand band) => [
    for (final style in WebsiteTextStyle.values) ...[
      '${style.cssVariable}:${_n(style.size(band, headingSize: theme.headingSize, bodySize: theme.bodySize))}px',
      '${style.cssVariable}-lh:${_n(style.lineHeightPx(band, headingSize: theme.headingSize, bodySize: theme.bodySize))}px',
    ],
  ].join(';');
  return ':root{${band(WebsiteTextBand.desktop)}}\n'
      '@media (max-width:1023.98px){:root{${band(WebsiteTextBand.tablet)}}}\n'
      '@media (max-width:599.98px){:root{${band(WebsiteTextBand.phone)}}}';
}

/// The editor theme as CSS variables (`WebsiteThemeRoles`, the roles
/// `WebsiteThemeBuilder` derives) and the rules every editor block shares
/// (composition, hero, buttons, contact), for any page that draws blocks.
String websiteBlocksCss(WebsiteThemeRoles theme) {
  final heroSize = theme.headingSize;
  final heroPhone = heroSize * 0.8;
  final body = theme.bodySize;
  final heading = theme.headingSize;
  final caption = body * 0.9;
  final (buttonHeight, buttonPadding) = switch (theme.buttonSize) {
    // The theme's minimum and padding less 4 (`VisualDensity(-1, -1)`).
    'small' => (32, 14),
    'large' => (48, 28),
    _ => (40, 20),
  };
  final buttonRadius = switch (theme.buttonStyle) {
    'sharp' => '0',
    'pill' => '999px',
    _ => '8px',
  };
  return '''
:root{--w-bg:${theme.background.css};--w-on:${theme.onSurface.css};--w-onv:${theme.onSurfaceVariant.css};--w-low:${theme.surfaceContainerLow.css};--w-cont:${theme.surfaceContainer.css};--w-onacc:${theme.onAccent.css};--w-ovar:${theme.outlineVariant.css};--w-prim:${theme.primary.css};--w-out:${theme.outline.css};--w-prim10:${theme.primary.withAlpha(0.1).css};--w-accent:${theme.accent.css};--w-cp:${_n(theme.containerPadding)}px;--w-btn-h:${buttonHeight}px;--w-btn-px:${buttonPadding}px;--w-btn-r:$buttonRadius}
${websiteTextStyleVars(theme)}
/* A text the editor links (`formattedWords`) keeps its own look. */
.ft-a{color:inherit;text-decoration:inherit}
.ft-a:hover{text-decoration:underline}
/* PageComposition: one column, each block centered and as wide as its
   content (a widget that expands takes the whole width), the theme's side
   padding unless full-bleed, and the space after it. */
.blocks{display:flex;flex-direction:column;align-items:center}
.blk{max-width:100%;width:fit-content;padding-inline:var(--w-cp);margin-bottom:var(--gap,0px);scroll-margin-top:var(--top-h,56px)}
.blk.fill{width:100%;container-type:inline-size}
.blk.bleed{padding-inline:0}
/* A carousel as tall as its composition: its saved height at the design
   width of the viewport on screen (`--chw`), proportionally less under it,
   and never taller than its slides are designed (`--chx`, where they say
   it): their layers could not fill a taller one. */
.blk.car-fit{--chw:var(--chd);--chx:var(--cxd,99999);height:min(calc(var(--chh) * 1px),calc(var(--chx) * 1px),calc(var(--chh) * 100vw / var(--chw)),calc(var(--chx) * 100vw / var(--chw)))}
@media (max-width:899.98px){.blk.car-fit{--chw:var(--cht);--chx:var(--cxt,99999)}}
@media (max-width:599.98px){.blk.car-fit{--chw:var(--chm);--chx:var(--cxm,99999)}}
.blk.minh{display:flex;flex-direction:column}.blk.minh>*{flex:1 0 auto}
$blockSurfaceCss
/* Hero (website_hero_block_content.dart). Oswald bold is the 400 outline
   emboldened, as Flutter draws it. */
.hero-blk{position:relative;overflow:hidden;height:100%;background:#1a1a1a}
.hero-blk.auto{height:520px}.hero-blk.screen{height:100vh}
.hero-fallback{position:absolute;inset:0;background:linear-gradient(to bottom right,#1a1a1a,${WebsiteRgba.lerp(WebsiteRgba.fromArgb(0xFF1A1A1A), const WebsiteRgba(1, 0, 0, 0), 0.2).css})}
.hero-img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
.hero-ov{position:absolute;inset:0;pointer-events:none}
.hero-in{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;${surfacePadding(0, 24, 0, 24)};text-align:center}
/* The size of its words (`--cs`, `WebsiteBlockContentScale`), which goes
   with the block's height; on a phone, half of what it grows. */
.hero-in,.vb-in{zoom:var(--cs,1)}
/* A text at a side of its own (its letters, in the editor) takes the width
   of the column it is in: as narrow as its words it would not move. */
:is(.hero-in,.car-col,.ab-tx,.ft-card)>[style*="text-align:"]{align-self:stretch}
.car-col:has(>[style*="text-align:"]),.ab-blk .ab-tx:has(>[style*="text-align:"]){width:100%}
.prod-ht:has(>[style*="text-align:"]){flex:1 1 auto}
.hero-in[data-align=start]{align-items:flex-start;text-align:left}
.hero-in[data-align=end]{align-items:flex-end;text-align:right}
${_heroPositionCss()}
.hero-t{margin:0;max-width:100%;font:400 ${_n(heroSize)}px/${_lh(heroSize, 1.12)} var(--head);letter-spacing:3px;text-transform:uppercase;color:#fff;-webkit-text-stroke:.032em currentColor;overflow-wrap:anywhere}
.hero-s{margin:20px 0 0;font:600 ${_n(body)}px/${_lh(body, 1.33)} var(--body);color:rgb(255 255 255 / .702)}
.hero-in .w-btn{margin-top:40px;text-transform:uppercase}
@container (max-width:599.98px){
.hero-blk.auto{height:420px}
.hero-t{font-size:${_n(heroPhone)}px;line-height:${_lh(heroPhone, 1.12)}}
}

/* WebsiteActionButton with the theme's button size and shape. Flutter draws
   the outline inside the padding; here the border takes 1 px of it. */
.w-btn{display:inline-flex;align-items:center;justify-content:center;min-width:64px;min-height:var(--w-btn-h);padding:0 calc(var(--w-btn-px) - 1px);border:1px solid transparent;border-radius:var(--w-btn-r);font:600 14px/20px var(--body);letter-spacing:1.5px;text-decoration:none;white-space:nowrap;transition:background-color .2s}
/* A button's own size (`WebsiteActionSize`): the theme's three. */
.w-btn.sz-s{--w-btn-h:32px;--w-btn-px:14px}
.w-btn.sz-m{--w-btn-h:40px;--w-btn-px:20px}
.w-btn.sz-l{--w-btn-h:48px;--w-btn-px:28px}
/* Its own colors, where the operator chose them (`WebsiteButtonLook`):
   `--bk` what it is filled with, `--bt` its letters and its edge. */
.w-btn.on-dark{color:var(--bt,#fff)}
.w-btn.on-dark.outline{border-color:var(--bt,#fff)}
.w-btn.on-dark.outline:hover,.w-btn.on-dark.text:hover{background:rgb(255 255 255 / .08)}
.w-btn.on-dark.filled{background:var(--bk,var(--w-accent));border-color:var(--bk,var(--w-accent))}
.w-btn.plain{border-color:var(--w-ovar);color:var(--w-prim);letter-spacing:0}

/* Text (WebsiteTextBlockContent): the theme's styles for each preset, with
   Material 3's letter spacing, in a column at most maxWidth wide. Its line
   breaks and spaces are kept, as Flutter's Text keeps them; an empty text
   is still a line, as in Flutter, and so is a last line break. The weight
   of the heading and subheading is written on each, by its font. */
/* A Flutter Text (flutterText): its own spaces and breaks; an empty one is
   a line, and so is a last break. */
.ft{white-space:pre-wrap;overflow-wrap:break-word}
.ft:empty::before,.ft[data-break]::after{content:"\\200b"}
.txt{margin:0 auto;color:var(--w-on)}
.txt.heading{font:400 ${_n(heading)}px/${_lh(heading, 36 / 28)} var(--head)}
/* On a phone a heading is a section title's size at most
   (`websiteTextHeadingPhoneMax`, 2026-10-09). */
@media (max-width:599.98px){.txt.heading{font-size:min(${_n(heading)}px,30px);line-height:1.2}}
.txt.subheading{font:400 18px/${_lh(18, 28 / 22)} var(--head)}
.txt.paragraph{font:400 ${_n(body)}px/${_lh(body, 1.5)} var(--body);letter-spacing:.5px}
.txt.caption{font:400 ${_n(caption)}px/${_lh(caption, 1.5)} var(--body);letter-spacing:.4px}

/* Button block: the theme's button, as wide as its label and centered
   (2026-10-09; it stretched across the block), its label in the body font
   at the body size (labelLarge's height and spacing); HoverScale grows it
   3 % under the pointer and presses it to 98 %. */
.w-btn.b-blk{display:flex;width:fit-content;max-width:100%;margin-inline:auto;box-sizing:border-box;font-size:${_n(body)}px;line-height:${_lh(body, 20 / 14)};letter-spacing:.1px;white-space:normal;text-align:center;transition:background-color .2s,box-shadow .2s,transform .14s cubic-bezier(.215,.61,.355,1)}
/* ElevatedButton: elevation 1 at rest and 3 under the pointer, measured
   against Flutter's shadow. */
.w-btn.b-blk.filled{background:var(--bk,var(--w-accent));border-color:var(--bk,var(--w-accent));color:var(--bt,var(--w-onacc));box-shadow:0 .7px 1px rgb(0 0 0 / .18),0 0 1px rgb(0 0 0 / .04)}
.w-btn.b-blk.filled:hover{box-shadow:0 2px 3px rgb(0 0 0 / .18),0 1px 5px rgb(0 0 0 / .08)}
/* Its label reads on the white page: the primary color, not the accent
   (the store's orange gave 2.9:1). */
.w-btn.b-blk.outline{border-color:var(--bt,var(--w-prim));color:var(--bt,var(--w-prim))}
.w-btn.b-blk.text{color:var(--bt,var(--w-prim))}
.w-btn.b-blk.filled:hover{background:color-mix(in srgb,#fff 8%,var(--bk,var(--w-accent)))}
.w-btn.b-blk.outline:hover,.w-btn.b-blk.text:hover{background:color-mix(in srgb,var(--bt,var(--w-prim)) 8%,transparent)}
.w-btn.b-blk:hover{transform:scale(1.03)}
.w-btn.b-blk:active{transform:scale(.98)}

/* Divider: a centered line. */
.dv{margin:0 auto}

/* Contact (website_contact_block_content.dart): laid out by the width the
   block has, as its LayoutBuilder (1088 and 552). */
.contact-blk{${surfacePadding(64, 24, 64, 24)}}
/* 16 on a phone: a canvas under 640, which is the block less its padding. */
@container (max-width:${_n(640 - 2 * theme.containerPadding - 0.02)}px){.contact-blk{${surfacePaddingInline(16)}}}
.contact-in{max-width:${blockColumn(1100)};margin:0 auto;container-type:inline-size}
.contact-t{margin:0;text-align:center;--bx:auto;font:400 26px/${_lh(26, 1.12)} var(--head);color:var(--w-on);-webkit-text-stroke:.032em currentColor}
.contact-s{margin:12px 0 0;text-align:center;--bx:auto;font:400 17px/${_lh(17, 1.45)} var(--body);letter-spacing:.5px;color:var(--w-onv)}
.contact-cards{display:flex;flex-direction:column;gap:var(--m-gap,24px);margin-top:36px}
.contact-cards[data-count="1"]{align-items:center}
.contact-cards[data-count="1"]>*{width:min(520px,100%)}
@container (min-width:552px){
.contact-t{font-size:34px;line-height:${_lh(34, 1.12)}}
.contact-cards[data-count="2"],.contact-cards[data-count="3"]{display:grid;grid-template-columns:1fr 1fr;align-items:start}
.contact-cards[data-count="3"]>:last-child{grid-column:1/-1}
}
@container (min-width:1088px){
.contact-t{font-size:40px;line-height:${_lh(40, 1.12)}}
.contact-cards[data-count="2"],.contact-cards[data-count="3"]{display:flex;flex-direction:row;justify-content:center;align-items:flex-start}
.contact-cards:not([data-count="1"])>.info{width:calc(var(--m-col,1100px) * .2909)}
.contact-cards:not([data-count="1"])>.form,.contact-cards:not([data-count="1"])>.map{width:calc(var(--m-col,1100px) * .3273)}
}
.c-card{padding:24px;border-radius:20px;background:var(--w-low);box-shadow:0 1px 2px rgb(0 0 0 / .18),0 2px 6px rgb(0 0 0 / .1)}
.c-card h3{margin:0 0 16px;font:400 16px/24px var(--head);letter-spacing:.15px;color:var(--w-on);-webkit-text-stroke:.032em currentColor}
.c-detail{display:flex;align-items:flex-start;gap:12px;padding-bottom:12px}
.c-detail svg{flex:none;color:var(--w-prim)}
.c-label{margin:0;font:700 12px/16px var(--body);letter-spacing:.5px;color:var(--w-on)}
.c-value{margin:2px 0 0;font:400 ${_n(body)}px/${_lh(body, 1.5)} var(--body);letter-spacing:.25px;color:var(--w-on);overflow-wrap:anywhere}
.c-value a{color:inherit;text-decoration:none}.c-value a:hover{text-decoration:underline}
.c-field{display:block;margin-bottom:12px}
.c-field span{display:block;margin-bottom:4px;font:400 12px/16px var(--body);color:var(--w-onv)}
.c-field input,.c-field textarea{width:100%;padding:12px;border:1px solid var(--w-ovar);border-radius:4px;background:transparent;font:inherit;resize:none}
.c-send{width:100%;margin-top:8px;padding:10px;border:0;border-radius:8px;background:var(--w-ovar);color:var(--w-onv);font:600 14px/20px var(--body)}
.c-map{display:grid;place-items:center;height:200px;border-radius:16px;background:var(--w-ovar);color:var(--w-onv)}
.c-map-link{display:inline-flex;align-items:center;gap:8px;margin-top:16px;padding:10px 12px;color:var(--w-accent);font:600 14px/20px var(--body);text-decoration:none}
''';
}

/// An information page: [websiteBlocksCss], its frame and its sections.
String policyPageCss(WebsiteThemeRoles theme) =>
    '''
${websiteBlocksCss(theme)}
.pol-page{background:var(--w-bg)}
.pol{max-width:1120px;margin:0 auto;padding:64px 24px}
.pol-icon{display:grid;place-items:center;width:48px;height:48px;border-radius:12px;background:var(--w-prim10);color:var(--w-prim)}
.pol-side h1{margin:24px 0 0;font:800 32px/${_lh(32, 1.1)} var(--body);letter-spacing:-.5px;color:var(--w-on)}
.pol-sum{margin:12px 0 0;font:400 16px/24px var(--body);letter-spacing:.25px;color:var(--w-onv)}
.pol-nav{margin-top:32px}
.pol-nav ul{display:flex;gap:8px;list-style:none;margin:0;padding:0;overflow-x:auto;scrollbar-width:none}
.pol-nav ul::-webkit-scrollbar{display:none}
.pol-nav li{display:flex;align-items:center;flex:none;min-height:48px}
.pol-nav a{display:inline-flex;align-items:center;gap:9.5px;height:35px;padding:0 22px 0 14px;letter-spacing:.1px;border:1px solid var(--w-ovar);border-radius:24px;background:var(--w-bg);color:var(--w-onv);font:500 14px/20px var(--body);text-decoration:none;white-space:nowrap}
.pol-nav a svg{width:16px;height:16px;flex:none}
.pol-nav a[aria-current]{border-color:transparent;background:var(--w-low);color:var(--w-on);font-weight:700}
.pol-main{margin-top:32px}
@media (min-width:816px){
.pol{display:grid;grid-template-columns:240px minmax(0,1fr);column-gap:64px;align-items:start}
.pol-main{margin-top:0}
.pol-nav ul{flex-direction:column;gap:0;overflow:visible}
.pol-nav li{display:block;min-height:0;padding-bottom:8px}
.pol-nav a{display:flex;gap:12px;height:auto;min-height:48px;padding:12px 16px;border:0;border-radius:8px;background:transparent;font:500 15px/${_lh(15, 1.5)} var(--body);letter-spacing:.25px;white-space:normal;transition:background-color .15s}
.pol-nav a svg{width:18px;height:18px}
.pol-nav a:hover,.pol-nav a[aria-current]{background:var(--w-low)}
}
.pol-missing{max-width:720px;margin:0 auto;padding:72px 24px;text-align:center;color:var(--w-onv)}
.pol-missing h1{margin:20px 0 0;font:800 30px/${_lh(30, 1.15)} var(--body);color:var(--w-on)}
.pol-missing p{margin:12px 0 28px;font:400 16px/24px var(--body);letter-spacing:.25px}

/* _PolicyContent: a block read as a title, paragraphs and item cards. The
   column is at most 720 wide, so Flutter's Wrap never puts two cards in a
   row. A text whose style names no letter spacing inherits Material 3's
   (bodyMedium .25, bodyLarge and labelMedium .5, titleMedium .15, chips .1):
   without it a paragraph breaks into fewer lines than Flutter's. */
.psec h2{margin:0 0 16px;font:800 24px/${_lh(24, 1.5)} var(--body);letter-spacing:-.3px;color:var(--w-on)}
.psec p{margin:0 0 16px;font:400 16px/${_lh(16, 1.65)} var(--body);letter-spacing:.25px;color:var(--w-onv)}
.psec-items{display:flex;flex-direction:column;gap:16px;padding-top:8px}
.pitem{width:500px;max-width:100%;padding:20px;border-radius:12px;background:var(--w-low)}
.pitem h3{margin:0;font:800 16px/${_lh(16, 1.5)} var(--body);letter-spacing:.25px;color:var(--w-on)}
.pitem h3+p{margin-top:8px}
.pitem p{margin:0;font:400 15px/${_lh(15, 1.5)} var(--body);letter-spacing:.25px;color:var(--w-onv)}

${bandVisibilityCss(policyBands)}
''';

/// The home: [websiteBlocksCss] and the blocks only the home has so far.
String homePageCss(WebsiteThemeRoles theme) =>
    '''
${websiteBlocksCss(theme)}
${carouselCss(theme)}
$productsBlockCss
${categoryGridCss(theme)}
$brandLogosCss
$videoBannerCss
$googleReviewsCss
${contentBlocksCss(theme)}
${sectionBlocksCss(theme)}
${routeBlockCss(theme)}
${bandVisibilityCss(homeBands)}
''';

/// The content blocks (website_content_blocks_view.dart): features and
/// «about us». Their titles change size by the width of their column, as
/// their LayoutBuilders read it.
String contentBlocksCss(WebsiteThemeRoles theme) {
  final body = theme.bodySize;
  // A phone is a canvas under 640 (the block less the theme's side
  // padding): the side padding of these blocks is 16 there, 24 otherwise.
  final phone = _n(640 - 2 * theme.containerPadding - 0.02);
  final highest = WebsiteRgba.lerp(theme.background, theme.onSurface, 0.13);
  return '''
/* A Material 3 card at elevation 1 with the theme's 14 % shadow, as
   measured against Flutter's. */
:root{--card-shadow:0 2px 3.5px -1px rgb(0 0 0 / .05),0 0 1px rgb(0 0 0 / .01)}
.ft-blk,.ab-blk{${surfacePadding(64, 24, 64, 24)}}
@container (max-width:${phone}px){.ft-blk,.ab-blk{${surfacePaddingInline(16)}}}
@supports (interpolate-size:allow-keywords){:root{interpolate-size:allow-keywords}}
.ft-t{margin:0;text-align:center;--bx:auto;font:400 26px/${_lh(26, 1.15)} var(--head);letter-spacing:.25px;color:var(--w-on)}

/* Features: cards of 320 in a centered wrap (the whole column on a phone),
   or a list with the icon in a circle of the primary at 10 %. */
.ft-in{max-width:${blockColumn(1100)};margin:0 auto;container-type:inline-size}
@container (min-width:600px){.ft-t{font-size:34px;line-height:${_lh(34, 1.15)}}}
@container (min-width:1100px){.ft-t{font-size:40px;line-height:${_lh(40, 1.15)}}}
.ft-grid{display:flex;flex-wrap:wrap;justify-content:center;align-items:flex-start;gap:var(--m-gap,24px);margin-top:48px}
.ft-card{box-sizing:border-box;width:100%;display:flex;flex-direction:column;align-items:center;padding:24px;border-radius:12px;background:var(--w-low);box-shadow:var(--card-shadow);text-align:center}
@container (min-width:600px){.ft-card{width:min(var(--m-item,320px),100%)}}
.ft-ic{color:var(--w-prim)}
.ft-ct{margin:16px 0 0;font:400 18px/${_lh(18, 28 / 22)} var(--head);color:var(--w-on)}
.ft-cd{margin:8px 0 0;font:400 ${_n(body)}px/${_lh(body, 1.5)} var(--body);letter-spacing:.25px;color:var(--w-onv)}
.ft-list{display:flex;flex-direction:column;gap:var(--m-gap,32px);margin-top:48px}
.ft-row{display:flex;align-items:flex-start;gap:20px}
.ft-dot{flex:none;display:grid;place-items:center;width:52px;height:52px;border-radius:50%;background:var(--w-prim10);color:var(--w-prim)}
.ft-rtx{flex:1;min-width:0}
.ft-rt{margin:0;font:400 18px/27px var(--head);letter-spacing:.25px;color:var(--w-on)}
.ft-rd{margin:8px 0 0;font:400 15px/${_lh(15, 1.5)} var(--body);letter-spacing:.25px;color:var(--w-onv)}

/* About: the text beside the photo (4:3) from a block of 900, the photo
   above it (16:9, 3:2 on a phone) below that, a column of 700 without one. */
.ab-in{max-width:${blockColumn(1200)};margin:0 auto}
.ab-blk:not([data-media]) .ab-tx{width:fit-content;max-width:700px;margin:0 auto}
.ab-tx{display:flex;flex-direction:column;align-items:flex-start}
.ab-t{margin:0;font:400 26px/${_lh(26, 1.15)} var(--head);letter-spacing:.25px;color:var(--w-on)}
.ab-c{margin:24px 0 0;font:400 16px/${_lh(16, 1.6)} var(--body);letter-spacing:.25px;color:var(--w-onv)}
.ab-media{aspect-ratio:1/calc(var(--m-shape,66.667) / 100 * var(--cz,1));border-radius:16px;overflow:hidden;background:${highest.css}}
.ab-media img{display:block;width:100%;height:100%;object-fit:cover}
.ab-blk[data-media] .ab-in{display:flex;flex-direction:column;gap:24px}
@container (min-width:600px){
.ab-t{font-size:34px;line-height:${_lh(34, 1.15)}}
.ab-c{font-size:16.5px;line-height:${_lh(16.5, 1.6)}}
.ab-media{aspect-ratio:1/calc(var(--m-shape,56.25) / 100 * var(--cz,1))}
.ab-blk[data-media] .ab-in{gap:32px}
}
@container (min-width:900px){
.ab-t{font-size:40px;line-height:${_lh(40, 1.15)}}
.ab-c{font-size:17px;line-height:${_lh(17, 1.6)}}
.ab-media{aspect-ratio:1/calc(var(--m-shape,75) / 100 * var(--cz,1))}
.ab-blk[data-media] .ab-in{display:grid;grid-template-columns:var(--m-side,1fr) 1fr;align-items:center;gap:var(--m-apart,48px)}
.ab-blk[data-media=right] .ab-in{grid-template-columns:1fr var(--m-side,1fr)}
.ab-blk[data-media=right] .ab-media{order:2}
}
''';
}

/// An editor page without blocks (`DynamicWebsitePage._buildEmptyState`).
String editorPageEmptyCss(WebsiteThemeRoles theme) {
  final heading = theme.headingSize * 0.5;
  final body = theme.bodySize;
  return '''
.pg-empty{display:flex;flex-direction:column;align-items:center;justify-content:center;padding:${_n(theme.containerPadding)}px;text-align:center}
.pg-empty svg{color:${theme.onSurface.withAlpha(theme.onSurface.a * .3).css}}
.pg-empty-t{margin:16px 0 0;font:400 ${_n(heading)}px/${_lh(heading, 1.5)} var(--head);letter-spacing:.25px;color:${theme.onSurface.withAlpha(theme.onSurface.a * .6).css}}
.pg-empty-s{margin:8px 0 0;font:400 ${_n(body)}px/${_lh(body, 1.5)} var(--body);letter-spacing:.25px;color:${theme.onSurface.withAlpha(theme.onSurface.a * .4).css}}
''';
}

/// The counter and its bars (`indicatorStyle: bars`) in the slides' design
/// space: `--dw` is the design width of the composition in each viewport and
/// `--dh` its design height, where the slides say it, so they stay at the
/// foot of the text column of a wide composition (80 in, 34 up) and centered
/// on a narrow one (`cm-*`, `--cb` up), at any scale: the scale the slides'
/// layers take, by the carousel's width and by its height. They
/// keep their own size: a bar is a 24 px target at least. A slide says its
/// ink (`l` light, `d` dark) and whether they sit on a plate (`p`); on a
/// narrow composition they always do.
final String _carouselCounterCss = [
  '.car-nav.bars{inset:0;display:block}',
  '.car-ctl{position:absolute;left:calc(80 * var(--s) + var(--ox));bottom:calc(34 * var(--s));display:flex;align-items:center;gap:16px;margin:0;color:#fff;font:500 16px/1 var(--body);font-variant-numeric:tabular-nums;white-space:nowrap;--dw:var(--dwd);--dh:var(--dhd);--s:min(100cqw / var(--dw),100cqh / var(--dh,.001),1px);--ox:max(0px,(100cqw - var(--dw) * var(--s)) / 2);transition:color .3s,background-color .3s}',
  '.car-ctl.flat{--s:1px;--ox:0px;left:max(24px,5.5cqw)}',
  '.car-cnt b{font-weight:inherit}',
  '.car-bars{display:flex;gap:6px}',
  '.car-ctl .car-dot{display:flex;align-items:center;width:28px;height:24px;color:inherit;transition:width .3s}',
  '.car-ctl .car-dot span{width:100%;height:3px;border-radius:2px;background:currentColor;opacity:.32;transition:opacity .3s}',
  '.car-ctl .car-dot[aria-pressed=true]{width:44px}',
  '.car-ctl .car-dot[aria-pressed=true] span{background:currentColor;opacity:1}',
  '.car-ctl .car-dot:focus-visible{outline-color:currentColor}',
  '@container car (max-width:639.98px){.car-nav.bars .car-arrow{display:none}}',
  for (final (letter, query) in const [
    ('d', '(min-width:900px)'),
    ('t', '(min-width:600px) and (max-width:899.98px)'),
    ('m', '(max-width:599.98px)'),
  ])
    '@container car $query{'
        '${letter == 'd' ? '' : '.car-ctl{--dw:var(--dw$letter);--dh:var(--dh$letter)}'}'
        '.car-ctl[data-t$letter^=d]{color:#17211b}'
        '.car-ctl[data-t$letter\$=p]{margin:-8px -14px;padding:8px 14px;border-radius:999px;background:rgb(0 0 0 / .42)}'
        '.car-ctl[data-t$letter=dp]{background:rgb(255 255 255 / .82)}'
        '.car-ctl.cm-$letter{left:50%;bottom:calc(var(--cb) * var(--s));translate:-50% 0;gap:10px;margin:0;padding:7px 12px;border-radius:999px;background:rgb(0 0 0 / .42);font-size:14px}'
        '.car-ctl.cm-$letter[data-t$letter^=d]{background:rgb(255 255 255 / .82)}'
        '.car-ctl.cm-$letter .car-bars{gap:0}'
        '.car-ctl.cm-$letter .car-dot{width:24px;padding:0 4px}'
        '.car-ctl.cm-$letter .car-dot[aria-pressed=true]{width:34px}'
        '}',
].join('\n');

/// Carousel (`WebsiteCarouselBlockContent`) and the layers of a composed
/// slide (`CanvasBlock`).
String carouselCss(WebsiteThemeRoles theme) {
  final title = theme.headingSize;
  final subtitle = theme.bodySize * 1.2;
  // Curves.easeOutCubic. The slide coming in and the one going out share it:
  // Flutter's switcher plays the outgoing one in reverse with the switch-out
  // curve, which over time is this same curve.
  const ease = 'cubic-bezier(.215,.61,.355,1)';
  return '''
/* Every slide stacked; the current one on top. A fade cross-fades, a slide
   comes in from 15 % to the right, a zoom from 95 %. */
.car{position:relative;height:100%;overflow:hidden;container:car/size}
.car.auto{height:520px}
.car-slide{position:absolute;inset:0;overflow:hidden;visibility:hidden;transition:opacity var(--car-dur) $ease,translate var(--car-dur) $ease,scale var(--car-dur) $ease,visibility 0s var(--car-dur)}
.car-slide.on{z-index:1;visibility:visible;transition:opacity var(--car-dur) $ease,translate var(--car-dur) $ease,scale var(--car-dur) $ease}
[data-anim=fade]>.car-slide:not(.on){opacity:0}
[data-anim=slide]>.car-slide:not(.on){translate:15% 0}
[data-anim=zoom]>.car-slide:not(.on){scale:.95}
.car-img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
.car-media{position:absolute;inset:0;overflow:hidden;pointer-events:none}
.car-media iframe{position:absolute;top:50%;left:50%;width:100%;height:100%;min-width:177.78vh;min-height:56.25vw;border:0;translate:-50% -50%}
.car-media video{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
.car-ov{position:absolute;inset:0;pointer-events:none}
.car-in{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;padding:0 32px}
.car-col{display:flex;flex-direction:column;align-items:center;max-width:min(900px,100%);text-align:center}
.car-t{margin:0;max-width:100%;font:400 ${_n(title)}px/${_lh(title, 1.12)} var(--head);letter-spacing:3px;text-transform:uppercase;color:#fff;-webkit-text-stroke:.032em currentColor;overflow-wrap:break-word}
.car-s{margin:20px 0 0;max-width:100%;font:600 ${_n(subtitle)}px/${_lh(subtitle, 32 / 24)} var(--body);color:rgb(255 255 255 / .702)}
:is(.car-col,.ab-tx):has(>[style*="max-width:none"],>[style*="max-width: none"]){max-width:100%!important}
.car-col .w-btn{margin-top:40px;font-size:13px;text-transform:uppercase}

/* Arrows at the sides and dots 32 px from the bottom; on a phone one row 16
   px from the bottom. An arrow is a 28 px glyph in 8 px of padding and a
   1 px ring (6 and 24 on a phone); a dot is a 12 px circle in a 28 px
   target. */
.car-nav{position:absolute;inset:0;z-index:2;pointer-events:none}
.car-nav>*{pointer-events:auto}
.car-arrow{position:absolute;top:50%;margin-top:-23px;display:grid;place-items:center;width:46px;height:46px;padding:0;border:1px solid rgb(255 255 255 / .4);border-radius:50%;background:rgb(0 0 0 / .451);color:#fff;cursor:pointer}
.car-arrow svg{width:28px;height:28px}
.car-arrow.prev{left:24px}.car-arrow.next{right:24px}
.car-arrow:focus-visible,.car-dot:focus-visible{outline:2px solid #fff;outline-offset:2px}
.car-dots{position:absolute;left:0;right:0;bottom:32px;display:flex;justify-content:center;pointer-events:none}
.car-dot{display:grid;place-items:center;width:28px;height:28px;padding:0;border:0;background:none;cursor:pointer;pointer-events:auto}
.car-dot span{width:12px;height:12px;border-radius:50%;background:rgb(255 255 255 / .4);transition:background-color .25s}
.car-dot[aria-pressed=true] span{background:#fff}
@container car (max-width:639.98px){
.ph640 .car-nav{inset:auto 0 16px;display:flex;justify-content:center;align-items:center}
.ph640 .car-arrow{position:static;margin:0;width:38px;height:38px}
.ph640 .car-arrow svg{width:24px;height:24px}
.ph640 .car-arrow.prev{margin-right:12px}.ph640 .car-arrow.next{margin-left:12px}
.ph640 .car-dots{position:static}
}
@container car (max-width:599.98px){
.ph600 .car-nav{inset:auto 0 16px;display:flex;justify-content:center;align-items:center}
.ph600 .car-arrow{position:static;margin:0;width:38px;height:38px}
.ph600 .car-arrow svg{width:24px;height:24px}
.ph600 .car-arrow.prev{margin-right:12px}.ph600 .car-arrow.next{margin-left:12px}
.ph600 .car-dots{position:static}
}
$_carouselCounterCss

/* Canvas layers: placed in the design width (--dw), scaled down to the
   canvas and never up (--s, px per design unit), centered when the canvas
   is wider (--ox). Text keeps its size, as in Flutter, unless the document
   sizes it in design units too (`scaleText`). A slide that says the height
   it is designed in (`fit`, --dh) is scaled down to the canvas's height
   too: a shorter carousel shows the whole composition, smaller. Its ground
   (`cl-g`) keeps going by the width alone (--sw), so it still covers the
   carousel, centered on what the height leaves of it. */
.cnv{position:absolute;inset:0;container:cnv/size;overflow:hidden}
.cnv-set{display:none;position:absolute;inset:0;--sw:min(100cqw / var(--dw),1px);--s:var(--sw);--ox:max(0px,(100cqw - var(--dw) * var(--s)) / 2)}
.cnv-set.fit{--s:min(var(--sw),100cqh / var(--dh))}
.cnv-set.fit>.cl-g{--s:var(--sw);--ox:max(0px,(100cqw - var(--dw) * var(--sw)) / 2);top:calc(var(--y) * var(--s) + min(0px,(100cqh - var(--dh) * var(--s)) / 2))}
@container cnv (max-width:599.98px){.cnv-set[data-vp~=mobile]{display:block}}
@container cnv (min-width:600px) and (max-width:899.98px){.cnv-set[data-vp~=tablet]{display:block}}
@container cnv (min-width:900px){.cnv-set[data-vp~=desktop]{display:block}}
.cl{position:absolute;left:calc(var(--x) * var(--s) + var(--ox));top:calc(var(--y) * var(--s));width:calc(var(--w) * var(--s));height:calc(var(--h) * var(--s));margin:0}
.cl-text{display:flex;align-items:safe center}
.cl-text.al-center{justify-content:center}.cl-text.al-right{justify-content:flex-end}
.cl-text>*{margin:0;max-width:100%;overflow-wrap:break-word}
.cl-img{display:block;overflow:hidden}
.cl-img.empty{background:rgb(0 0 0 / .04)}
.cl-prod{display:block}.cl-prod>.pcard,.cl-gal-row .pcard{height:100%}
.cl-prod .pcard-shot,.cl-gal-row .pcard-shot{aspect-ratio:auto;flex:1 1 0;min-height:0}
.cl-prod.empty,.cl-gal.empty{background:rgb(0 0 0 / .03)}
.cl-gal{overflow:hidden}
.cl-gal-grid{display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));gap:calc(20 * var(--s));margin:0;padding:0;list-style:none}
.cl-gal-grid>li{min-width:0}
.cl-gal-row{display:flex;gap:20px;box-sizing:border-box;height:100%;margin:0;padding:4px;list-style:none;overflow-x:auto;scrollbar-width:thin}
.cl-gal-row.still{overflow:hidden}
.cl-gal-row>li{flex:0 0 var(--cw)}
.cl-btn{display:flex;align-items:center;justify-content:center;border:1px solid transparent;font-family:var(--body);font-weight:600;line-height:1.2;text-decoration:none;white-space:nowrap;overflow:hidden}
.cl-btn:hover{box-shadow:inset 0 0 0 999px rgb(255 255 255 / .08)}
/* A button's glyph takes its label's size; an underlined one reads as a link. */
.cl-btn.ico,.cl-tbtn.ico{gap:.5em}
.cl-ico{flex:0 0 auto;width:1.25em;height:1.25em}
.cl-btn.ul,.cl-tbtn.ul{text-decoration:underline;text-decoration-thickness:1px;text-underline-offset:.3em}
@keyframes cl-fade{from{opacity:0}}
@keyframes cl-fadeup{from{opacity:0;translate:0 8%}}
.car-slide.on .cl-a-fade,.cv .cl-a-fade{animation:cl-fade var(--ad) $ease both}
.car-slide.on .cl-a-fadeUp,.cv .cl-a-fadeUp{animation:cl-fadeup var(--ad) $ease both}
/* A layer button in the theme's look: Material's button with the site
   theme's colors (surfaceContainerLow and primary, elevation 1 then 3) and
   labelLarge, filling its box. */
.cl.cl-tbtn{min-width:0;min-height:0;padding:0 8px;font:600 14px/20px var(--body);letter-spacing:.1px;color:var(--w-prim);overflow:hidden;transition:background-color .2s,box-shadow .2s}
.cl.cl-tbtn.filled{background:var(--w-low);box-shadow:0 .7px 1px rgb(0 0 0 / .18),0 0 1px rgb(0 0 0 / .04)}
.cl.cl-tbtn.filled:hover{background:color-mix(in srgb,var(--w-prim) 8%,var(--w-low));box-shadow:0 2px 3px rgb(0 0 0 / .18),0 1px 5px rgb(0 0 0 / .08)}
.cl.cl-tbtn.outline{border-color:var(--w-out)}
.cl.cl-tbtn.outline:hover,.cl.cl-tbtn.text:hover{background:color-mix(in srgb,var(--w-prim) 8%,transparent)}

/* The canvas block (CanvasBlock): one stage per viewport it draws
   differently, by the block's own width, under the layers. */
.cv{position:relative;container:cv/inline-size}
.cv.exact{height:100%}
.cv-st{display:none}
.cv.exact .cv-st{height:100%}
@container cv (max-width:599.98px){.cv-st[data-vp~=mobile]{display:block}}
@container cv (min-width:600px) and (max-width:899.98px){.cv-st[data-vp~=tablet]{display:block}}
@container cv (min-width:900px){.cv-st[data-vp~=desktop]{display:block}}
.cv-bg{position:relative;height:100%;overflow:hidden}
.cv-bg img,.cv-veil{position:absolute;inset:0;width:100%;height:100%}
.cv-media{position:absolute;inset:0;overflow:hidden;pointer-events:none}
.cv-media iframe{position:absolute;top:50%;left:50%;width:100%;height:100%;min-width:177.78vh;min-height:56.25vw;border:0;translate:-50% -50%}
.cv-media video{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
@media (prefers-reduced-motion:reduce){.car-slide,.car-slide.on,.car-ctl,.car-ctl *{transition:none}.cl{animation:none!important}}
''';
}

/// Products (`_ProductsBlockWidget` and `PremiumProductCard`). The phone and
/// tablet bands are the window's: 640 and 1024 for a legacy document (`lg`),
/// 600 and 900 for a canonical one (`cn`).
final productsBlockCss =
    '''
.prod-blk{background:#fff;${surfacePadding(48, 24, 48, 24)}}
.prod-in{max-width:${blockColumn(1200)};margin:0 auto}
/* The header (2026-10-24): the title as written in the heading font, the
   subtitle under it and «Ver todos» at the right. */
.prod-head{display:flex;align-items:flex-end;justify-content:space-between;gap:12px 24px;flex-wrap:wrap}
.prod-ht{display:flex;flex-direction:column;gap:8px;min-width:0}
.prod-head h2{margin:0;font:600 36px/1.1 var(--head);letter-spacing:-.005em;color:var(--w-on);text-wrap:balance}
.prod-sub{margin:0;font:400 16px/1.5 var(--body);color:var(--w-onv)}
.prod-all{display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:44px;font:700 15px/1.2 var(--body);color:var(--bt,var(--w-prim));text-decoration:none}
.prod-all svg{fill:currentColor;transition:transform .2s}
.prod-all:hover svg{transform:translateX(3px)}
.prod-all:focus-visible{outline:2px solid var(--w-prim);outline-offset:2px}
.prod-tools{display:flex;align-items:center;gap:16px;margin-left:auto}
.prod-nav{display:flex;align-items:center;gap:8px}
.prod-nav button{display:grid;place-items:center;width:44px;height:44px;padding:0;border:1px solid var(--w-ovar);border-radius:50%;background:var(--w-bg);color:var(--w-on);cursor:pointer;transition:background-color .2s,color .2s,border-color .2s,opacity .2s}
.prod-nav button svg{fill:currentColor}
.prod-nav button:hover:not(:disabled){background:var(--w-prim);border-color:var(--w-prim);color:#fff}
.prod-nav button:disabled{opacity:.35;cursor:default}
.prod-nav button:focus-visible{outline:2px solid var(--w-prim);outline-offset:2px}
.prod-play .i-play,.prod-blk.paused .prod-play .i-pause{display:none}
.prod-blk.paused .prod-play .i-play{display:block}
/* The tabs (2026-11-30): the lists of one row, in the heading font's
   capitals, the one shown underlined in the brand's orange. */
.prod-tabs{display:flex;gap:4px 28px;margin:20px 0 0;border-bottom:1px solid var(--w-ovar);overflow-x:auto;scrollbar-width:none}
.prod-tabs::-webkit-scrollbar{display:none}
.prod-tab{flex:none;min-height:44px;margin:0 0 -1px;padding:10px 0;border:0;border-bottom:2px solid transparent;background:none;font:500 15px/1.2 var(--head);letter-spacing:.07em;text-transform:uppercase;color:var(--w-onv);cursor:pointer;transition:color .2s,border-color .2s}
.prod-tab:hover{color:var(--w-on)}
.prod-tab[aria-selected=true]{color:var(--w-on);border-bottom-color:var(--w-accent)}
.prod-tab:focus-visible{outline:2px solid var(--w-prim);outline-offset:-2px}
.prod-pane[hidden]{display:none}
.prod-grid{display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));gap:calc(var(--m-gap,16px) * 2.25) var(--m-gap,16px);list-style:none;margin:28px 0 0;padding:0}
/* PremiumProductCard (2026-11-30, «no son tan elegantes… se ven un poco
   todos con lo mismo»; Specialized's and Apple's tiles in Viñabike's voice):
   the photo on a rounded tile lit from above, where a white supplier photo
   melts in (multiply), «Nuevo» in the brand's orange, the second photo when
   the pointer rests on the card, and a round «+» that rises on hover (always
   there on a touch screen). Under it the brand in small capitals, the name
   as written and the price in the heading font, calm in ink. The name's link
   covers the whole card. */
.pcard{position:relative;display:flex;flex-direction:column;gap:14px;height:100%;color:var(--w-on)}
.pcard-shot{position:relative;display:grid;place-items:center;aspect-ratio:1/1;border-radius:12px;background:radial-gradient(130% 95% at 50% 30%,#fff 0%,color-mix(in srgb,var(--w-on) 4%,#fff) 55%,color-mix(in srgb,var(--w-on) 9%,#fff) 100%);color:#bdbdbd;overflow:hidden;isolation:isolate}
.pcard-shot img{position:absolute;inset:10%;display:block;width:80%;height:80%;object-fit:contain;mix-blend-mode:multiply;transition:transform .5s cubic-bezier(.2,.7,.2,1),opacity .35s ease}
.pcard-alt{opacity:0}
.pcard:hover .pcard-shot img{transform:scale(1.05)}
.pcard.alt-ready:hover .pcard-alt{opacity:1}
.pcard.alt-ready:hover .pcard-img{opacity:0}
.pcard-tag{position:absolute;top:12px;left:12px;z-index:2;padding:5px 9px;border-radius:999px;background:var(--w-accent);font:700 10.5px/1 var(--body);letter-spacing:.09em;text-transform:uppercase;color:var(--w-onacc)}
.pcard-add{position:absolute;right:12px;bottom:12px;z-index:2;display:grid;place-items:center;width:42px;height:42px;padding:0;border:0;border-radius:50%;background:#fff;color:var(--w-prim);box-shadow:0 1px 2px rgb(0 0 0/.08),0 4px 14px rgb(0 0 0/.1);cursor:pointer;opacity:0;transform:translateY(6px);transition:opacity .2s,transform .2s,background-color .2s,color .2s}
.pcard:hover .pcard-add,.pcard-add:focus-visible,.pcard-add.is-done{opacity:1;transform:none}
@media (hover:none){.pcard-add{opacity:1;transform:none}}
.pcard-add svg{fill:currentColor}
.pcard-add:hover{background:var(--w-prim);color:#fff}
.pcard-add:focus-visible{outline:2px solid var(--w-prim);outline-offset:2px}
.pcard-add .pcard-ok,.pcard-add.is-done .pcard-plus{display:none}
.pcard-add.is-done .pcard-ok{display:block}
.pcard-add.is-done{background:#1F7A46;color:#fff}
.pcard-add:disabled{cursor:default}
.pcard-info{display:flex;flex-direction:column;gap:4px;padding:0 2px}
.pcard-brand{min-height:1.3em;font:600 11px/1.3 var(--body);letter-spacing:.11em;text-transform:uppercase;color:var(--w-onv);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pcard-name{min-height:2.7em;font:500 15px/1.35 var(--body);color:var(--w-on);text-decoration:none;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.pcard-name::after{content:"";position:absolute;inset:0;z-index:1}
.pcard:hover .pcard-name{text-decoration:underline;text-underline-offset:3px}
.pcard-name:focus-visible{outline:none}
.pcard-name:focus-visible::after{outline:2px solid var(--w-prim);outline-offset:4px;border-radius:14px}
.pcard-sku{font:500 12px/1.4 var(--body);color:var(--w-onv)}
.pcard-row{display:flex;align-items:baseline;justify-content:space-between;gap:8px;margin-top:6px}
.pcard-price{font:500 19px/1.15 var(--head);letter-spacing:.01em;font-variant-numeric:tabular-nums;color:var(--w-on)}
.pcard-stock{display:inline-flex;align-items:center;gap:6px;font:600 13px/1.3 var(--body);color:#1F7A46;white-space:nowrap}
.pcard-stock::before{content:"";width:7px;height:7px;border-radius:50%;background:currentColor}
@media (prefers-reduced-motion:reduce){.pcard-shot img,.pcard-add{transition:none}.pcard:hover .pcard-shot img{transform:none}}
/* The row that slides (2026-11-30): its cards start at the page's column
   and run out past the window's right edge, the next one peeking; a thin
   bar under it says where it is. It scrolls by touch and trackpad, by the
   arrows, and by itself when the block asks. */
.prod-blk.is-rail{overflow-x:clip}
.prod-grid .pcard-shot{aspect-ratio:1/calc(var(--m-shape,100) / 100 * var(--cz,1))}
.prod-row .pcard-shot{aspect-ratio:1/calc(var(--m-shape,100) / 100)}
.prod-car{--gap:var(--m-gap,20px);--W:${unscaled('min(var(--m-col,1200px),100vw - 48px)')};--ne:calc(var(--n) / var(--cz,1));margin:28px ${unscaled('(50% * var(--cz,1) - 50vw)')} 0 0}
.prod-row{display:flex;gap:var(--gap);margin:0;padding:0 24px 4px 0;list-style:none;overflow-x:auto;overscroll-behavior-x:contain;scroll-snap-type:x mandatory;scrollbar-width:none}
.prod-row::-webkit-scrollbar{display:none}
.prod-row>li{flex:0 0 calc((var(--W) - (var(--ne) - 1) * var(--gap)) / var(--ne));min-width:0;scroll-snap-align:start}
.prod-bar{position:relative;max-width:var(--W);height:2px;margin-top:22px;background:var(--w-ovar);border-radius:2px;overflow:hidden}
.prod-bar span{position:absolute;left:0;top:0;bottom:0;width:30%;background:var(--w-on);border-radius:2px;transition:transform .15s linear}
.prod-car.fits .prod-bar{visibility:hidden}
.prod-rows{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:40px;margin:28px 0 0;padding:0;list-style:none;border-top:1px solid #000}
.prod-rows.one{grid-template-columns:minmax(0,1fr)}
.prod-rows li{border-bottom:1px solid #e0e0e0}
.prod-rows a{display:flex;justify-content:space-between;align-items:baseline;gap:16px;min-height:52px;padding:14px 0;box-sizing:border-box;color:#000;text-decoration:none}
.prod-rows a:hover .prod-rname{text-decoration:underline;text-underline-offset:3px}
.prod-rows a:focus-visible{outline:2px solid var(--w-prim);outline-offset:2px}
.prod-rname{font:500 17px/1.35 var(--body);color:rgb(0 0 0 / .87)}
.prod-rprice{flex:none;font:600 18px/1.35 var(--body);font-variant-numeric:tabular-nums}
.w-btn.ink{border-color:#000;color:#000;letter-spacing:1px}
.w-btn.ink:hover{background:rgb(0 0 0 / .08)}
.prod-blk.empty{display:flex;flex-direction:column;align-items:center;${surfacePadding(24, 24, 24, 24)};color:#bdbdbd}
.prod-blk.empty .prod-head{justify-content:center;text-align:center}
.prod-blk.empty h2{font-size:24px}
.prod-blk.empty svg{margin-top:24px}
.prod-none{margin:12px 0 0;font:400 16px/24px var(--body);letter-spacing:.25px;color:#757575}
@media (max-width:1023.98px){.prod-blk.lg .prod-grid{--cols:2!important}}
@media (max-width:899.98px){.prod-blk.cn .prod-grid{--cols:2!important}}
@media (max-width:639.98px){.prod-blk.lg .prod-rows{grid-template-columns:minmax(0,1fr)}}
@media (max-width:599.98px){.prod-blk.cn .prod-rows{grid-template-columns:minmax(0,1fr)}}
@media (max-width:1023.98px){.prod-blk.lg .prod-car{--W:${unscaled('(100vw - 48px)')};--n:2.4!important}}
@media (max-width:899.98px){.prod-blk.cn .prod-car{--W:${unscaled('(100vw - 48px)')};--n:2.4!important}}
@media (max-width:639.98px){.prod-blk.lg{${surfacePaddingInline(0)}}.prod-blk.lg .prod-head,.prod-blk.lg .prod-tabs{margin-inline:16px}.prod-blk.lg .prod-grid{--cols:2!important;gap:calc(var(--m-gap,10px) * 2.8) var(--m-gap,10px);padding:0 12px}.prod-blk.lg .pcard-add{width:40px;height:40px;right:8px;bottom:8px}.prod-blk.lg .pcard-tag{top:8px;left:8px}.prod-blk.lg .pcard-name{font-size:14px}.prod-blk.lg .pcard-price{font-size:18px}.prod-blk.lg .prod-head h2{font-size:28px}.prod-blk.lg .prod-tools{width:100%;margin-left:0;justify-content:space-between}.prod-blk.lg .prod-nav .prod-prev,.prod-blk.lg .prod-nav .prod-next{display:none}.prod-blk.lg .prod-car{--gap:var(--m-gap,12px);--W:${unscaled('(100vw - 32px)')};--n:1.55!important;margin:20px 0 0}.prod-blk.lg .prod-row{padding:0 16px 4px;scroll-padding-inline:16px}.prod-blk.lg .prod-bar{margin-inline:16px}.prod-blk.lg .prod-tabs{gap:4px 22px}.prod-blk.lg .prod-tab{font-size:14px}}
@media (max-width:599.98px){.prod-blk.cn{${surfacePaddingInline(0)}}.prod-blk.cn .prod-head,.prod-blk.cn .prod-tabs{margin-inline:16px}.prod-blk.cn .prod-grid{--cols:2!important;gap:calc(var(--m-gap,10px) * 2.8) var(--m-gap,10px);padding:0 12px}.prod-blk.cn .pcard-add{width:40px;height:40px;right:8px;bottom:8px}.prod-blk.cn .pcard-tag{top:8px;left:8px}.prod-blk.cn .pcard-name{font-size:14px}.prod-blk.cn .pcard-price{font-size:18px}.prod-blk.cn .prod-head h2{font-size:28px}.prod-blk.cn .prod-tools{width:100%;margin-left:0;justify-content:space-between}.prod-blk.cn .prod-nav .prod-prev,.prod-blk.cn .prod-nav .prod-next{display:none}.prod-blk.cn .prod-car{--gap:var(--m-gap,12px);--W:${unscaled('(100vw - 32px)')};--n:1.55!important;margin:20px 0 0}.prod-blk.cn .prod-row{padding:0 16px 4px;scroll-padding-inline:16px}.prod-blk.cn .prod-bar{margin-inline:16px}.prod-blk.cn .prod-tabs{gap:4px 22px}.prod-blk.cn .prod-tab{font-size:14px}}
''';

/// Category grid (`_AutoCategoryGrid`, `_CategoryGridLayout` and
/// `_CategoryCard`): a 12-column grid so a row of one, two, three or four
/// cards shares the width as Flutter's `Expanded`s do. Texts take the
/// store's 1.5 line (`bodyMedium`), unrounded, as Flutter lays them out.
String categoryGridCss(WebsiteThemeRoles theme) {
  final subtitle = (theme.bodySize + 2).clamp(10, 40).toDouble();
  return '''
.cat-blk{background:#fff;${surfacePadding(48, 0, 48, 0)}}
.cat-t{margin:0;padding:0 var(--sp-rx,24px) 0 var(--sp-lx,24px);font:400 32px/40px var(--head);color:rgb(0 0 0 / .87);-webkit-text-stroke:.032em currentColor}
.cat-s{margin:8px 0 0;padding:0 var(--sp-rx,24px) 0 var(--sp-lx,24px);font:400 ${_n(subtitle)}px/1.5 var(--body);letter-spacing:.5px;color:rgb(0 0 0 / .54)}
.cat-t~.cat-grid{margin-top:32px}
.cat-grid{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:var(--m-gap,4px)}
.cat-grid.no-lg{padding-top:var(--m-gap,4px)}
.cat{grid-column:span var(--span);position:relative;display:flex;flex-direction:column;overflow:hidden;text-decoration:none}
.cat.lg{height:var(--m-large,380px)}.cat.sm{height:var(--m-small,220px)}
.cat:focus-visible{outline:2px solid var(--w-prim);outline-offset:-2px}
.cat.light{background:#f1f0ed;color:#141414;transition:background-color .2s}
.cat.light:hover{background:#e7e6e4}
.cat-shot{position:relative;flex:1 1 0;min-height:0}
.cat-shot img{position:absolute;top:32px;left:32px;width:calc(100% - 64px);height:calc(100% - 44px);object-fit:contain;mix-blend-mode:multiply}
.cat-info{display:flex;flex-direction:column;padding:0 24px 22px}
.cat-name{font:700 26px/1.5 var(--body);letter-spacing:1px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.cat-sub{margin-top:4px;font:400 13px/1.5 var(--body);letter-spacing:.25px;color:#55544f;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.cat-cta{display:flex;align-items:center;gap:6px;margin-top:10px;font:700 11px/1.5 var(--body);letter-spacing:1.5px;white-space:nowrap}
.cat-cta span{min-width:0;overflow:hidden;text-overflow:ellipsis}
.cat-cta svg{flex:none;width:14px;height:14px}
.cat.light.sm .cat-shot img{top:16px;left:16px;width:calc(100% - 32px);height:calc(100% - 20px)}
.cat.light.sm .cat-info{padding:0 16px 14px}
.cat.light.sm .cat-name{font-size:17px}
.cat.light.sm .cat-sub{display:none}
.cat.light.sm .cat-cta{margin-top:4px}
.cat.dark{justify-content:flex-end;padding:24px;background:linear-gradient(to bottom right,#3a3a3a,#1a1a1a);color:#fff}
.cat.dark:has(.cat-bg){background:#2a2a2a}
.cat.dark::after{content:"";position:absolute;inset:0;background:rgb(0 0 0 / .2);opacity:0;transition:opacity .2s;pointer-events:none}
.cat.dark:hover::after{opacity:1}
.cat-bg{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;filter:brightness(.62)}
.cat-in{position:relative;z-index:1;display:flex;flex-direction:column;align-items:flex-start}
.cat.dark .cat-name{max-width:100%;font-size:28px;text-shadow:0 0 10px rgb(0 0 0 / .5)}
.cat.dark.sm .cat-name{font-size:20px}
.cat.dark .cat-sub{margin-top:6px;color:rgb(255 255 255 / .702)}
.cat-btn{margin-top:16px;padding:10px 20px;border:1px solid rgb(255 255 255 / .3);background:#000;font:600 11px/1.5 var(--body);letter-spacing:1.5px}
@media (min-width:600px){.cat.xd{display:none}}
@media (max-width:599.98px){
.cat-grid{grid-template-columns:1fr 1fr}
.cat-grid.no-lg{padding-top:0}
.cat-grid.only-lg{padding-bottom:var(--m-gap,4px)}
.cat.lg{grid-column:1/-1;height:var(--m-large,300px)}
.cat.sm{grid-column:auto}
.cat.fo{margin-top:var(--m-gap,4px)}
.cat.light.lg .cat-name,.cat.dark.lg .cat-name{font-size:20px}
}
''';
}

/// The hero's words at the top or the bottom of its photo
/// (`verticalAlignment`): the inset `websiteBlockSurfaceDefaultPadding` gives
/// that side at each width, under a padding the operator set (`--sp-t`,
/// `--sp-b`, also while a padding handle is dragged).
String _heroPositionCss() {
  double inset(WebsiteViewport viewport, String position) {
    final insets = websiteBlockSurfaceDefaultPadding(
      blockType: WebsiteBlockType.hero,
      viewport: viewport,
      data: {'verticalAlignment': position},
    );
    return position == 'top' ? insets.top : insets.bottom;
  }

  // Under the header that floats over the home's first block, the words at
  // the top clear it too (`--top-h`, its measured height), as Flutter's
  // `WebsiteBlockHeaderInset`.
  String rules(WebsiteViewport viewport) =>
      '.hero-in[data-valign=start]{padding-top:var(--sp-t,${cssPx(inset(viewport, 'top'))})}'
      'header.top.over~main .blocks>.blk:first-child .hero-in[data-valign=start]'
      '{padding-top:calc(var(--sp-t,${cssPx(inset(viewport, 'top'))}) + var(--top-h,56px))}'
      '.hero-in[data-valign=end]{padding-bottom:var(--sp-b,${cssPx(inset(viewport, 'bottom'))})}';

  return '.hero-in[data-valign=start]{justify-content:flex-start}'
      '.hero-in[data-valign=end]{justify-content:flex-end}'
      '${rules(WebsiteViewport.desktop)}'
      '@container (max-width:1023.98px){${rules(WebsiteViewport.tablet)}}'
      '@container (max-width:599.98px){${rules(WebsiteViewport.mobile)}'
      '.hero-in,.vb-in{zoom:calc(1 + (var(--cs,1) - 1) / 2)}}';
}
