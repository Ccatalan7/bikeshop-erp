import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_content.dart';

import 'block_composition.dart';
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

    return section(
      classes: moving ? 'rb rb-move' : 'rb',
      attributes: {
        if (title.isNotEmpty) 'aria-labelledby': titleId,
        'style': '--rb-n:${photos.length}',
      },
      [
        div(classes: 'rb-in', [
          div(classes: 'rb-tx', [
            RawText(collageContoursSvg.replaceFirst('clg-cn', 'rb-cn')),
            if (eyebrow.isNotEmpty)
              p(
                classes: 'rb-eye',
                attributes: context.editText(const ['eyebrow']),
                [if (instagram) RawText(collageInstagramGlyph), .text(eyebrow)],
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
                  ),
                },
                [formattedWords(context, title, data['titleFormatting'])],
              ),
            if (lede.isNotEmpty)
              p(
                classes: 'rb-lede',
                attributes: context.editText(const ['subtitle']),
                [.text(lede)],
              ),
            if (buttonHref != null || moving)
              div(classes: 'rb-act', [
                if (showButton)
                  a(
                    classes: 'rb-btn',
                    href: buttonHref,
                    attributes: {
                      ...context.editText(const ['buttonText']),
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
                      'hidden': '',
                      'aria-pressed': 'false',
                      'aria-label': 'Pausar las fotos',
                    },
                    [RawText(_pauseIcons)],
                  ),
              ]),
            if (note.isNotEmpty)
              p(
                classes: 'rb-note',
                attributes: context.editText(const ['note']),
                [.text(note)],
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
                    _card(photo, instagram: instagram, now: now),
                  if (moving)
                    for (final photo in photos)
                      _card(photo, instagram: instagram, now: now, copy: true),
                ],
              ),
            ]),
        ]),
        if (moving) script(content: _pauseScript),
      ],
    );
  }

  Component _card(
    WebsiteCollagePhoto photo, {
    required bool instagram,
    required DateTime now,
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
      if (when.isNotEmpty)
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
  final rail =
      '--rb-h:${n(layout.height)}px;--rb-g:${n(layout.gap)}px;'
      '--rb-s:${n(layout.secondsPerPhoto)}s';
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
      '.rb-eye{font-size:${n(layout.eyebrowSize)}px;font-weight:700;letter-spacing:.12em;color:#fff}',
      '.rb-rail{$rail}',
    ].join('\n');
  }
  final x =
      'max(${n(layout.textLeft)}px,calc((100cqw - ${n(WebsiteRibbonLayout.contentWidth)}px) / 2))';
  final fade = layout.stripStart - layout.fadeFrom;
  return [
    '.rb-in{height:${n(layout.height)}px;--rb-x:$x}',
    '.rb-tx{position:absolute;z-index:1;top:0;bottom:0;left:var(--rb-x);'
        'width:${n(layout.textWidth)}px;justify-content:center}',
    '.rb-rail{position:absolute;top:0;bottom:0;right:0;height:auto;'
        'left:calc(var(--rb-x) + ${n(layout.fadeFrom - layout.textLeft)}px);'
        '-webkit-mask-image:linear-gradient(90deg,transparent 0,#000 ${n(fade)}px);'
        'mask-image:linear-gradient(90deg,transparent 0,#000 ${n(fade)}px);$rail}',
    '.rb-strip{padding-left:${n(fade)}px}',
    '.rb-eye{font-size:${n(layout.eyebrowSize)}px}',
    '.rb-title{font-size:${n(layout.titleSize)}px}',
    '.rb-lede{font-size:${n(layout.ledeSize)}px}',
    '.rb-note{font-size:${n(layout.noteSize)}px}',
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
.rb{container-type:inline-size;position:relative;isolation:isolate;overflow:hidden;--rb-ground:color-mix(in srgb,var(--primary) 58%,#000);--rb-tile:color-mix(in srgb,var(--primary) 72%,#000);--rb-kick:color-mix(in srgb,var(--primary) 30%,#bfe0ff);background:var(--rb-ground);color:#fff}
.rb-in{position:relative}
.rb-tx{position:relative;box-sizing:border-box;display:flex;flex-direction:column;gap:18px}
.rb-cn{position:absolute;inset:0;width:100%;height:100%;pointer-events:none;color:#fff}
.rb-tx>:not(.rb-cn){position:relative;margin:0}
.rb-eye{display:flex;align-items:center;gap:.7em;font-family:var(--body);font-weight:600;line-height:1;letter-spacing:.14em;text-transform:uppercase;color:var(--rb-kick)}
.rb-eye svg{width:1.35em;height:1.35em;flex:none}
.rb-title{font-family:var(--head);font-weight:600;line-height:1.02;letter-spacing:.005em;text-transform:uppercase;color:#fff;text-wrap:balance}
.rb-lede{font-family:var(--body);font-weight:400;line-height:1.5;color:rgba(255,255,255,.8)}
.rb-act{display:flex;align-items:center;gap:12px}
.rb-btn{display:inline-flex;align-items:center;justify-content:center;gap:10px;box-sizing:border-box;min-height:48px;padding:0 22px;border-radius:10px;background:#fff;color:var(--rb-ground);font-family:var(--body);font-size:16px;font-weight:700;line-height:1.1;text-decoration:none;white-space:nowrap}
.rb-btn:hover{background:color-mix(in srgb,var(--primary) 10%,#fff);color:var(--rb-ground)}
.rb-btn svg{width:18px;height:18px;flex:none}
.rb-follow,.rb-pause{display:grid;place-items:center;flex:none;box-sizing:border-box;width:48px;height:48px;padding:0;border:1px solid rgba(255,255,255,.3);border-radius:50%;background:transparent;color:#fff;cursor:pointer;text-decoration:none}
.rb-follow{display:none;width:${collageNum(WebsiteRibbonLayout.iconButton)}px;height:${collageNum(WebsiteRibbonLayout.iconButton)}px}
.rb-pause[hidden]{display:none}
.rb-follow:hover,.rb-pause:hover{border-color:#fff;color:#fff}
.rb-btn:focus-visible,.rb-follow:focus-visible,.rb-pause:focus-visible{outline:3px solid var(--accent);outline-offset:3px}
.rb-follow svg{width:19px;height:19px}
.rb-pause svg{width:18px;height:18px}
.rb-pause .rb-go,.rb-paused .rb-pause .rb-stop{display:none}
.rb-paused .rb-pause .rb-go{display:block}
.rb-note{font-family:var(--body);font-weight:500;line-height:1.4;color:rgba(255,255,255,.62)}
.rb-rail{position:relative;height:var(--rb-h);overflow:hidden}
.rb-strip{display:flex;gap:var(--rb-g);width:max-content;height:100%;margin:0;padding:0 0 0 var(--rb-x);list-style:none}
.rb-move .rb-strip{animation:rb-move calc(var(--rb-n) * var(--rb-s)) linear 2s infinite}
.rb-paused .rb-strip,.rb-rail:hover .rb-strip,.rb-rail:focus-within .rb-strip{animation-play-state:paused}
@keyframes rb-move{to{transform:translateX(calc(var(--rb-n) * (var(--rb-h) * 9 / 16 + var(--rb-g)) * -1))}}
.rb-c{height:100%}
.rb-c>a,.rb-c>.rb-f{position:relative;display:block;width:calc(var(--rb-h) * 9 / 16);height:100%;overflow:hidden;background:var(--rb-tile)}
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
.rb-tx{gap:20px}
.rb-lede{max-width:330px}
.rb-seg{left:14px;right:14px;top:14px}
.rb-when{left:14px;bottom:14px;gap:8px;padding:7px 12px;font-size:12px;letter-spacing:.12em}
}
''';
