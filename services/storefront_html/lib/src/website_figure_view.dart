import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_figure_content.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import 'block_composition.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';

/// `WebsiteFigureBlockContent`: the «Imagen» block. The picture runs from
/// edge to edge or keeps to its column; the names sit on a line over (or
/// under) its parts, each with its line down to the one it names, and what
/// each part is reads under it, in cells split by rules. A phone shows a
/// wide picture closer, around its focal point. Where everything goes comes
/// from [WebsiteFigureContent], as on the canvas.
class FigureBlockView extends StatelessComponent {
  const FigureBlockView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final content = WebsiteFigureContent.fromData(composed.data);
    if (content.isEmpty) {
      // Nothing to draw for a visitor; the editor's draft says what is
      // missing in its place.
      return div(classes: 'fg-empty', [
        if (context.draft)
          p(attributes: context.editImage(WebsiteImageFields.figure), [
            .text('Elige la imagen en el panel.'),
          ]),
      ]);
    }
    final wide = {
      for (final place in content.places(phone: false)) place.mark.index: place,
    };
    final phone = {
      for (final place in content.places(phone: true)) place.mark.index: place,
    };
    final window = content.phoneWindow;
    final explained = content.explained;
    final leads = context.leadBlock == composed.block.id;
    final perRow = explained.length <= 4
        ? explained.length
        : (explained.length / 2).ceil();
    return figure(
      classes: [
        'fg',
        content.edgeToEdge ? 'fg-full' : 'fg-col',
        if (content.namesBelow) 'fg-low',
      ].join(' '),
      attributes: {
        'style': [
          '--fg-ar:${_n(content.aspect)}',
          '--fg-ap:${_n(content.aspect / content.phoneZoom)}',
          '--fg-k:${_n(content.phoneZoom)}',
          '--fg-s:${_n(window.start)}',
          '--fg-n:$perRow',
        ].join(';'),
      },
      [
        div(classes: 'fg-pic', [
          div(
            classes: 'fg-in',
            attributes: context.editImage(WebsiteImageFields.figure),
            [
              img(
                src: content.image,
                alt: content.imageAlt,
                loading: leads ? null : MediaLoading.lazy,
                attributes: {
                  if (leads) 'fetchpriority': 'high',
                  ...context.photo(content.image, [
                    PhotoPlace.window(content.phoneZoom, upTo: 599),
                    content.edgeToEdge
                        ? const PhotoPlace.window(1)
                        : const PhotoPlace.pixels(1136),
                  ]),
                  'style':
                      'object-position:${_n(content.focalX * 100)}% '
                      '${_n(content.focalY * 100)}%',
                  'decoding': 'async',
                },
              ),
              for (final mark in content.marks)
                if (wide.containsKey(mark.index) ||
                    phone.containsKey(mark.index))
                  span(
                    classes: [
                      'fg-m',
                      if (!wide.containsKey(mark.index)) 'fg-off',
                      if (!phone.containsKey(mark.index)) 'fg-poff',
                    ].join(' '),
                    attributes: {
                      'aria-hidden': 'true',
                      'style': [
                        '--x:${_n(mark.x)}%',
                        '--y:${_n(mark.y)}%',
                        if (wide[mark.index] case final place?)
                          '--w:${_n(place.room * 100)}cqw',
                        if (phone[mark.index] case final place?)
                          '--p:${_n(place.room * 100)}cqw',
                      ].join(';'),
                    },
                    [
                      span(classes: 'fg-name', [.text(mark.label)]),
                      span(classes: 'fg-line', const []),
                    ],
                  ),
            ],
          ),
        ]),
        if (explained.isNotEmpty)
          dl(
            classes: 'fg-key',
            attributes: {'data-n': '$perRow'},
            [
              for (final mark in explained)
                div(
                  attributes: context.editItem(
                    const ['marks'],
                    mark.index,
                    name: mark.label,
                  ),
                  [
                    dt(
                      attributes: context.editText(
                        const ['label'],
                        collection: const ['marks'],
                        index: mark.index,
                      ),
                      [.text(mark.label)],
                    ),
                    dd(
                      attributes: context.editText(
                        const ['text'],
                        collection: const ['marks'],
                        index: mark.index,
                      ),
                      [.text(mark.text)],
                    ),
                  ],
                ),
            ],
          ),
        if (content.caption.isNotEmpty)
          figcaption(
            classes: 'fg-cap',
            attributes: context.editText(const ['caption']),
            [.text(content.caption)],
          ),
      ],
    );
  }
}

String _n(double value) {
  final text = value.toStringAsFixed(3);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}

/// The stylesheet of the «Imagen» block. Inside a guide its columns line up
/// with the guide's (`--g-col`), and one that opens a guide goes against its
/// header, whose grey it shares (`guideLeadCss`).
String figureBlockCss(WebsiteThemeRoles theme) =>
    '''
.fg{--fg-col:var(--m-col,var(--g-col,1136px));--fg-pad:var(--g-pad,var(--w-cp,16px));--fg-e:${WebsiteFigureContent.namesInset}%;margin:0;container-type:inline-size;color:var(--ink);font-family:var(--body)}
.fg-empty p{max-width:800px;margin:0 auto;padding:40px 16px;color:var(--muted);font:400 16px/1.5 var(--body);text-align:center}
.fg-pic{position:relative;overflow:hidden;aspect-ratio:var(--fg-ar);background:var(--soft);container-type:inline-size}
.fg-full .fg-pic{border-bottom:1px solid var(--line)}
.fg-col .fg-pic{max-width:var(--fg-col);margin:0 auto}
.fg-in{position:absolute;top:0;bottom:0;left:0;width:100%}
.fg-in img{display:block;width:100%;height:100%;object-fit:cover}
.fg-name,.fg-line{position:absolute;left:var(--x)}
.fg-name{bottom:calc(100% - var(--fg-e));width:var(--w);transform:translateX(-50%);padding:0 4px 6px;box-sizing:border-box;text-align:center;text-wrap:balance;font:600 17px/1.25 var(--body);color:var(--ink)}
.fg-line{top:var(--fg-e);height:calc(var(--y) - var(--fg-e));width:0;border-left:2px solid color-mix(in srgb,var(--accent) 88%,#000);margin-left:-1px}
.fg-low .fg-name{bottom:auto;top:calc(100% - var(--fg-e));padding:6px 4px 0}
.fg-low .fg-line{top:var(--y);height:calc(100% - var(--fg-e) - var(--y))}
.fg-off{display:none}
.fg-key{box-sizing:border-box;display:grid;grid-template-columns:repeat(var(--fg-n),minmax(0,1fr));max-width:calc(var(--fg-col) + 2 * var(--fg-pad));margin:0 auto;padding:0 var(--fg-pad)}
.fg-key>div{min-width:0;padding:24px 20px 20px;border-left:1px solid var(--line)}
.fg-key dt{margin:0;font:500 20px/1.2 var(--head);color:var(--ink)}
.fg-key dd{margin:8px 0 0;font:400 16px/1.5 var(--body);color:var(--on-variant)}
.fg-cap{box-sizing:border-box;max-width:calc(var(--fg-col) + 2 * var(--fg-pad));margin:0 auto;padding:16px var(--fg-pad) 0;font:400 14px/1.5 var(--body);color:var(--muted)}
@container (min-width:600px){
${[for (var n = 1; n <= 4; n++) '.fg-key[data-n="$n"]>div:nth-child(${n}n+1){padding-left:0;border-left:0}.fg-key[data-n="$n"]>div:nth-child(${n}n){padding-right:0}'].join('\n')}
}
@container (max-width:599.98px){
.fg-pic{aspect-ratio:var(--fg-ap)}
.fg-in{width:calc(100% * var(--fg-k));left:calc(-100% * var(--fg-k) * var(--fg-s))}
.fg-name{width:var(--p);font-size:13px;line-height:1.2;padding:0 1px 5px}
.fg-low .fg-name{padding:5px 1px 0}
.fg-off{display:inline}
.fg-poff{display:none}
.fg-key{display:block;padding:0}
.fg-key>div{display:grid;grid-template-columns:104px minmax(0,1fr);column-gap:16px;align-items:baseline;padding:14px var(--fg-pad);border-left:0;border-bottom:1px solid var(--line)}
.fg-key dt{font-size:17px}
.fg-key dd{margin:0}
.fg-key+.fg-cap{padding-top:14px}
}
''';
