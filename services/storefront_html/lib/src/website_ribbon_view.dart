import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_content.dart';

import 'block_composition.dart';
import 'block_surface.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';
import 'website_collage_view.dart';

/// `WebsiteGalleryBlockContent` as a ribbon (`layout: ribbon`, «Cinta»,
/// 2026-12-02): the text on the left and the photos passing beside it, each
/// as tall as the block, with its date inside (`website_ribbon.dart`). On
/// the phone the block is one line, the eyebrow and two round icon buttons
/// (follow, pause), over the ribbon; the title stays for screen readers.
///
/// The photos pass as a CSS animation over two copies of the list: the
/// second is hidden from screen readers and the keyboard, and the ribbon
/// moves by exactly one list ([ribbonCss]). Pointing at it, being in it or
/// «Pausar» stops it; a visitor who asks for less motion gets a still
/// ribbon to scroll.
class RibbonSectionView extends StatelessComponent {
  const RibbonSectionView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final instagram = websiteGalleryUsesInstagram(data);
    final photos = websiteCollagePhotos(
      data: data,
      setting: context.shell.setting,
      includeEmpty: context.draft && !instagram,
    ).take(WebsiteRibbonLayout.maxPhotos).toList();
    final moving = photos.length >= WebsiteRibbonLayout.minMoving;
    final now = DateTime.now();
    final eyebrow = websiteSectionText(data, const ['eyebrow']).trim();
    final title = websiteSectionText(data, const ['title']).trim();
    final lede = websiteSectionText(data, const ['subtitle']).trim();
    final note = websiteSectionText(data, const ['note']).trim();
    final buttonText = websiteSectionText(data, const ['buttonText']).trim();
    final profile = websiteCollageSafeLink(context.shell.setting('instagram'));
    final buttonLink = websiteCollageSafeLink(
      (data['buttonLink'] ?? '').toString(),
    );
    final buttonHref = context.publicHref(
      buttonLink.isNotEmpty ? buttonLink : profile,
    );
    final handle = collageInstagramHandle(profile);
    final titleId = 'rb-${composed.block.id}';
    final showButton = buttonText.isNotEmpty && buttonHref != null;

    // The operator edits it still, as the canvas draws it: its photos are
    // where they were left, with their handles.
    final runs = moving && !context.draft;
    // A photo is drawn as tall as the ribbon and as wide as the operator's
    // shape, in each layout.
    final scale = composed.block.geometry.contentScale;
    final places = [
      for (final design in WebsiteRibbonLayout.all)
        if (design.scaled(scale).withSizes(data) case final layout)
          PhotoPlace.pixels(
            layout.photoWidth,
            height: layout.height,
            upTo: switch (design.band) {
              WebsiteRibbonBand.phone => WebsiteRibbonLayout.tabletFrom - 1,
              WebsiteRibbonBand.tablet => WebsiteRibbonLayout.desktopFrom - 1,
              WebsiteRibbonBand.desktop => null,
            },
          ),
    ];
    // The operator's background, with words that read on it.
    final ground = websiteBlockGround(data, context.theme);
    return section(
      classes: [
        'rb',
        if (runs) 'rb-move',
        if (ground != null) ground.isDark ? 'rb-own' : 'rb-own rb-lt',
      ].join(' '),
      attributes: {
        if (title.isNotEmpty) 'aria-labelledby': titleId,
        'style': [
          '--rb-n:${photos.length}',
          if (ground != null) '--rb-ground:${ground.css}',
        ].join(';'),
      },
      [
        div(classes: 'rb-in', [
          if (data['ribbonLines'] != false)
            RawText(collageContoursSvg.replaceFirst('clg-cn', 'rb-cn')),
          div(classes: 'rb-tx', [
            if (eyebrow.isNotEmpty)
              p(
                classes: 'rb-eye',
                attributes: writtenText(
                  context,
                  const ['eyebrow'],
                  data['eyebrowFormatting'],
                  weight: 600,
                  fontSize: WebsiteRibbonLayout.desktop.eyebrowSize,
                  lineHeight: 1,
                  scaledSize: true,
                  responsiveSize: true,
                ),
                [
                  if (instagram) RawText(collageInstagramGlyph),
                  formattedWords(context, eyebrow, data['eyebrowFormatting']),
                ],
              ),
            if (title.isNotEmpty)
              h2(
                classes: 'rb-title',
                attributes: {
                  'id': titleId,
                  ...context.editText(const ['title']),
                  ...formattedStyle(
                    data['titleFormatting'],
                    context: context,
                    family: context.theme.headingFont,
                    weight: 600,
                    fallback: 'var(--head)',
                    fontSize: WebsiteRibbonLayout.desktop.titleSize,
                    lineHeight: 1.02,
                    responsiveSize: true,
                    scaledSize: true,
                  ),
                },
                [formattedWords(context, title, data['titleFormatting'])],
              ),
            if (lede.isNotEmpty)
              p(
                classes: 'rb-lede',
                attributes: writtenText(
                  context,
                  const ['subtitle'],
                  data['subtitleFormatting'],
                  weight: 400,
                  fontSize: WebsiteRibbonLayout.desktop.ledeSize,
                  lineHeight: 1.5,
                  scaledSize: true,
                  responsiveSize: true,
                ),
                [formattedWords(context, lede, data['subtitleFormatting'])],
              ),
            if (buttonHref != null || moving)
              div(classes: 'rb-act', [
                if (showButton)
                  a(
                    classes: 'rb-btn',
                    href: buttonHref,
                    attributes: {
                      ...writtenText(
                        context,
                        const ['buttonText'],
                        data['buttonTextFormatting'],
                        weight: 700,
                        fontSize: 16,
                        lineHeight: 1.1,
                        scaledSize: true,
                      ),
                      if (buttonHref.startsWith('https://')) ...{
                        'target': '_blank',
                        'rel': 'noopener',
                      },
                    },
                    [.text(buttonText), RawText(collageArrowSvg)],
                  ),
                if (buttonHref != null)
                  a(
                    classes: 'rb-follow',
                    href: buttonHref,
                    attributes: {
                      'aria-label': buttonText.isNotEmpty
                          ? buttonText
                          : 'Síguenos en Instagram',
                      if (buttonHref.startsWith('https://')) ...{
                        'target': '_blank',
                        'rel': 'noopener',
                      },
                    },
                    [RawText(_followIcon)],
                  ),
                if (moving)
                  button(
                    classes: 'rb-pause',
                    attributes: {
                      'type': 'button',
                      // Where it moves, the page shows it; the editor
                      // draws it still, with everything it has.
                      if (runs) 'hidden': '',
                      'aria-pressed': 'false',
                      'aria-label': 'Pausar las fotos',
                    },
                    [RawText(_pauseIcons)],
                  ),
              ]),
            if (note.isNotEmpty)
              p(
                classes: 'rb-note',
                attributes: writtenText(
                  context,
                  const ['note'],
                  data['noteFormatting'],
                  weight: 500,
                  fontSize: WebsiteRibbonLayout.desktop.noteSize,
                  lineHeight: 1.4,
                  scaledSize: true,
                  responsiveSize: true,
                ),
                [formattedWords(context, note, data['noteFormatting'])],
              ),
          ]),
          if (photos.isNotEmpty)
            div(classes: 'rb-rail', [
              ul(
                classes: 'rb-strip',
                attributes: {
                  'aria-label': instagram && handle.isNotEmpty
                      ? 'Lo último de @$handle'
                      : 'Fotos',
                },
                [
                  for (final photo in photos)
                    _card(
                      photo,
                      places: places,
                      instagram: instagram,
                      now: now,
                      dates: data['ribbonDates'] != false,
                    ),
                  if (runs)
                    for (final photo in photos)
                      _card(
                        photo,
                        places: places,
                        instagram: instagram,
                        now: now,
                        dates: data['ribbonDates'] != false,
                        copy: true,
                      ),
                ],
              ),
            ]),
        ]),
        if (runs) script(content: _pauseScript),
      ],
    );
  }

  Component _card(
    WebsiteCollagePhoto photo, {
    required List<PhotoPlace> places,
    required bool instagram,
    required DateTime now,
    required bool dates,
    bool copy = false,
  }) {
    final focal =
        '${collageNum(photo.focalX * 100)}% ${collageNum(photo.focalY * 100)}%';
    final takenAt = photo.takenAt;
    final when = takenAt == null ? '' : websiteCollageWhen(takenAt, now);
    final recent = takenAt != null && now.difference(takenAt).inDays < 7;
    final picture = [
      if (photo.imageUrl.isNotEmpty)
        img(
          src: photo.imageUrl,
          alt: copy ? '' : photo.altText,
          attributes: {
            ...context.photo(photo.imageUrl, places),
            'loading': 'lazy',
            'decoding': 'async',
            if (focal != '50% 50%') 'style': 'object-position:$focal',
            if (!copy && !instagram && photo.sourceIndex != null)
              ...context.editImage(
                WebsiteImageFields.gallery,
                index: photo.sourceIndex!,
              ),
          },
        ),
      if (photo.kind == WebsiteInstagramKind.story && takenAt != null)
        span(classes: 'rb-seg', attributes: {'aria-hidden': 'true'}, const []),
      if (dates && when.isNotEmpty)
        span(classes: recent ? 'rb-when rb-on' : 'rb-when', [.text(when)]),
    ];
    final link = photo.link;
    final href = link.isEmpty ? null : context.publicHref(link);
    return li(
      classes: copy ? 'rb-c rb-copy' : 'rb-c',
      attributes: {if (copy) 'aria-hidden': 'true'},
      [
        if (href != null)
          a(
            href: href,
            attributes: {
              if (copy)
                'tabindex': '-1'
              else
                'aria-label': collagePhotoLabel(photo, when, link),
              if (link.startsWith('https://')) ...{
                'target': '_blank',
                'rel': 'noopener',
              },
            },
            picture,
          )
        else
          span(classes: 'rb-f', picture),
      ],
    );
  }
}

const _followIcon =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" '
    'aria-hidden="true" focusable="false"><circle cx="9.5" cy="8" r="3.5"/>'
    '<path d="M3 20c0-3.6 2.9-6 6.5-6s6.5 2.4 6.5 6"/><path d="M19 8v6M16 11h6"/></svg>';

const _pauseIcons =
    '<svg class="rb-stop" viewBox="0 0 24 24" fill="currentColor" '
    'aria-hidden="true" focusable="false"><path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z"/></svg>'
    '<svg class="rb-go" viewBox="0 0 24 24" fill="currentColor" '
    'aria-hidden="true" focusable="false"><path d="M8 5v14l11-7z"/></svg>';

/// «Pausar»: shown only where the ribbon moves (not for a visitor who asks
/// for less motion), it stops and resumes it for the visit.
const _pauseScript =
    '(function(s){var r=s.parentElement,b=r&&r.querySelector(".rb-pause");'
    'if(!b||matchMedia("(prefers-reduced-motion: reduce)").matches)return;'
    'b.hidden=false;b.addEventListener("click",function(){'
    'var p=r.classList.toggle("rb-paused");'
    'b.setAttribute("aria-pressed",p?"true":"false");'
    'b.setAttribute("aria-label",p?"Reanudar las fotos":"Pausar las fotos")})'
    '})(document.currentScript)';

String _bandRules(WebsiteRibbonLayout layout) {
  final n = collageNum;
  // The photos' height is the layout's times the block's size (`--cs`,
  // `WebsiteBlockContentScale`): their width and the ribbon's step follow.
  final height = 'calc(${n(layout.height)}px * var(--cs,1))';
  // The sizes the operator changes (`--m-*`, the block's own fields) over
  // the design's: no size here is one only this file knows.
  final rail =
      '--rb-h:$height;--rb-g:var(--m-gap,${n(layout.gap)}px);'
      '--rb-pw:calc(var(--rb-h) * var(--m-shape,${n(layout.photoShape)}) / 100);'
      '--rb-s:var(--m-speed,${n(layout.secondsPerPhoto)}s)';
  if (layout.stacked) {
    return [
      '.rb-in{--rb-x:${n(layout.textLeft)}px}',
      '.rb-tx{flex-direction:row;align-items:center;justify-content:space-between;'
          'gap:12px;min-height:${n(WebsiteRibbonLayout.phoneHeaderHeight)}px;'
          'padding:0 ${n(layout.textLeft)}px}',
      '.rb-title{position:absolute;width:1px;height:1px;margin:-1px;padding:0;'
          'overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap;border:0}',
      '.rb-lede,.rb-note,.rb-btn,.rb-cn{display:none}',
      '.rb-follow{display:grid}',
      '.rb-act{gap:8px}',
      '.rb-pause{width:${n(WebsiteRibbonLayout.iconButton)}px;height:${n(WebsiteRibbonLayout.iconButton)}px}',
      // The phone's only heading: white and bold («Instagram en blanco y
      // bold», the owner on the canvas).
      '.rb-eye{font-size:${n(layout.eyebrowSize)}px;font-weight:700;letter-spacing:.12em;color:var(--rb-ink)}',
      '.rb-rail{$rail}',
    ].join('\n');
  }
  const fade = WebsiteRibbonLayout.fade;
  return [
    // The text's side is its column and the same space at each side of it
    // (`--rb-m`), so the text is in the middle of it, and the photos take
    // the rest (`--rb-p`). The column goes with the photos' height as its
    // letters do (`--ct`): a shorter block is the same composition, smaller
    // (owner, 2026-12-10: «debería también ajustar el ancho del bloque azul
    // para darle más espacio a las imágenes»). A width set by hand rules.
    '.rb-in{height:$height;'
        '--rb-m:var(--m-inset,clamp(32px,5cqw * min(1,var(--cs,1)),80px));'
        '--rb-w:var(--m-text,max(${n(WebsiteRibbonLayout.minTextWidth)}px,calc(${n(layout.textWidth)}px * var(--cs,1))));'
        '--rb-p:calc(var(--rb-w) + var(--rb-m) * 2)}',
    '.rb-tx{position:absolute;z-index:1;top:0;bottom:0;left:var(--rb-m);width:var(--rb-w);'
        '--ct:var(--cs,1);gap:calc(18px * var(--ct));justify-content:center}',
    '.rb-cn{width:var(--rb-p)}',
    '.rb-rail{position:absolute;top:0;bottom:0;right:0;height:auto;'
        'left:calc(var(--rb-p) - ${n(fade)}px);'
        '-webkit-mask-image:linear-gradient(90deg,transparent 0,#000 ${n(fade)}px);'
        'mask-image:linear-gradient(90deg,transparent 0,#000 ${n(fade)}px);$rail}',
    '.rb-strip{padding-left:${n(fade)}px}',
    '.rb-eye{font-size:max(10px,calc(${n(layout.eyebrowSize)}px * var(--ct,1)))}',
    '.rb-title{font-size:calc(${n(layout.titleSize)}px * var(--ct,1))}',
    '.rb-lede{font-size:max(12px,calc(${n(layout.ledeSize)}px * var(--ct,1)))}',
    '.rb-note{font-size:max(11px,calc(${n(layout.noteSize)}px * var(--ct,1)))}',
    '.rb-btn{min-height:max(36px,calc(48px * var(--ct,1)));padding:0 max(14px,calc(22px * var(--ct,1)));'
        'font-size:max(13px,calc(16px * var(--ct,1)))}',
    '.rb-pause{width:max(36px,calc(48px * var(--ct,1)));height:max(36px,calc(48px * var(--ct,1)))}',
  ].join('\n');
}

/// The ribbon's stylesheet: the ground and the tiles come from the theme's
/// primary, the date's dot from its accent, the sizes from the three
/// layouts, picked by the block's own width (the phone below 600, the
/// tablet below 1200, the desktop from it).
String ribbonCss() =>
    '''
/* Ribbon: the text, and the photos passing beside it as tall as the block.
   Its own stacking context, under the sticky header (.top, z-index 10). */
.rb{container-type:inline-size;position:relative;isolation:isolate;overflow:hidden;--rb-ground:color-mix(in srgb,var(--primary) 58%,#000);--rb-tile:color-mix(in srgb,var(--primary) 72%,#000);--rb-kick:color-mix(in srgb,var(--primary) 30%,#bfe0ff);--rb-ink:#fff;--rb-on:var(--rb-ground);background:var(--rb-ground);color:var(--rb-ink)}
.rb.rb-lt{--rb-ink:color-mix(in srgb,var(--primary) 58%,#000);--rb-on:#fff}
.rb.rb-own{--rb-kick:color-mix(in srgb,var(--rb-ink) 78%,transparent);background:transparent}
.rb-in{position:relative}
.rb-tx{position:relative;box-sizing:border-box;display:flex;flex-direction:column;gap:18px}
.rb-cn{position:absolute;top:0;left:0;width:100%;height:100%;pointer-events:none;color:var(--rb-ink)}
.rb-tx>*{position:relative;margin:0}
.rb-eye{display:flex;align-items:center;gap:.7em;font-family:var(--body);font-weight:600;line-height:1;letter-spacing:.14em;text-transform:uppercase;color:var(--rb-kick)}
.rb-eye svg{width:1.35em;height:1.35em;flex:none}
.rb-eye:is([style*="text-align:center"],[style*="text-align: center"]){justify-content:center}
.rb-eye:is([style*="text-align:right"],[style*="text-align: right"]){justify-content:flex-end}
.rb-title{font-family:var(--head);font-weight:600;line-height:1.02;letter-spacing:.005em;text-transform:uppercase;color:var(--rb-ink);text-wrap:balance}
.rb-lede{font-family:var(--body);font-weight:400;line-height:1.5;color:color-mix(in srgb,var(--rb-ink) 80%,transparent)}
.rb-act{display:flex;flex-wrap:wrap;align-items:center;gap:12px}
.rb-btn{display:inline-flex;align-items:center;justify-content:center;gap:10px;box-sizing:border-box;min-height:48px;padding:0 22px;border-radius:10px;background:var(--rb-ink);color:var(--rb-on);font-family:var(--body);font-size:16px;font-weight:700;line-height:1.1;text-decoration:none;max-width:100%}
.rb-btn:hover{background:color-mix(in srgb,var(--primary) 10%,var(--rb-ink));color:var(--rb-on)}
.rb-btn svg{width:18px;height:18px;flex:none}
.rb-follow,.rb-pause{display:grid;place-items:center;flex:none;box-sizing:border-box;width:48px;height:48px;padding:0;border:1px solid color-mix(in srgb,var(--rb-ink) 30%,transparent);border-radius:50%;background:transparent;color:var(--rb-ink);cursor:pointer;text-decoration:none}
.rb-follow{display:none;width:${collageNum(WebsiteRibbonLayout.iconButton)}px;height:${collageNum(WebsiteRibbonLayout.iconButton)}px}
.rb-pause[hidden]{display:none}
.rb-follow:hover,.rb-pause:hover{border-color:var(--rb-ink);color:var(--rb-ink)}
.rb-btn:focus-visible,.rb-follow:focus-visible,.rb-pause:focus-visible{outline:3px solid var(--accent);outline-offset:3px}
.rb-follow svg{width:19px;height:19px}
.rb-pause svg{width:18px;height:18px}
.rb-pause .rb-go,.rb-paused .rb-pause .rb-stop{display:none}
.rb-paused .rb-pause .rb-go{display:block}
.rb-note{font-family:var(--body);font-weight:500;line-height:1.4;color:color-mix(in srgb,var(--rb-ink) 62%,transparent)}
.rb-rail{position:relative;height:var(--rb-h);overflow:hidden}
.rb-strip{display:flex;gap:var(--rb-g);width:max-content;height:100%;margin:0;padding:0 0 0 var(--rb-x);list-style:none}
.rb-move .rb-strip{animation:rb-move calc(var(--rb-n) * var(--rb-s)) linear 2s infinite}
.rb-paused .rb-strip,.rb-rail:hover .rb-strip,.rb-rail:focus-within .rb-strip{animation-play-state:paused}
@keyframes rb-move{to{transform:translateX(calc(var(--rb-n) * (var(--rb-pw) + var(--rb-g)) * -1))}}
.rb-c{height:100%}
.rb-c>a,.rb-c>.rb-f{position:relative;display:block;width:var(--rb-pw);height:100%;overflow:hidden;background:var(--rb-tile)}
.rb-c img{display:block;width:100%;height:100%;object-fit:cover;transition:transform .6s cubic-bezier(.2,.7,.2,1)}
.rb-c a:hover img{transform:scale(1.04)}
.rb-c a:focus-visible{outline:3px solid var(--accent);outline-offset:-3px}
.rb-seg{position:absolute;left:10px;right:10px;top:10px;height:2px;border-radius:2px;background:linear-gradient(90deg,#fff 0 34%,rgba(255,255,255,.42) 34% 100%)}
.rb-when{position:absolute;left:10px;bottom:10px;display:inline-flex;align-items:center;gap:7px;padding:6px 10px;border-radius:999px;background:rgba(14,35,55,.78);font:600 11px/1 var(--body);letter-spacing:.11em;text-transform:uppercase;color:#fff}
.rb-when.rb-on::before{content:'';width:7px;height:7px;border-radius:50%;background:var(--accent)}
@media (prefers-reduced-motion:reduce){.rb-move .rb-strip{animation:none}.rb-rail{overflow-x:auto}.rb-copy{display:none}.rb-c img{transition:none}.rb-c a:hover img{transform:none}}
@container (max-width:${collageNum(WebsiteRibbonLayout.tabletFrom - 0.02)}px){
${_bandRules(WebsiteRibbonLayout.phone)}
}
@container (min-width:${collageNum(WebsiteRibbonLayout.tabletFrom)}px){
${_bandRules(WebsiteRibbonLayout.tablet)}
}
@container (min-width:${collageNum(WebsiteRibbonLayout.desktopFrom)}px){
${_bandRules(WebsiteRibbonLayout.desktop)}
.rb-tx{gap:calc(20px * var(--cs,1))}
.rb-seg{left:14px;right:14px;top:14px}
.rb-when{left:14px;bottom:14px;gap:8px;padding:7px 12px;font-size:12px;letter-spacing:.12em}
}
''';
