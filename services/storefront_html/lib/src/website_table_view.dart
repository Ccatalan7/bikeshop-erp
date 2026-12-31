import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_table_content.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import 'block_composition.dart';
import 'css_values.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';

/// `WebsiteTableBlockContent`: the «Tabla» block, a table a search engine and
/// a screen reader read as one. With photos over its columns it compares
/// things; and when its first column names each row, a phone gives that name
/// a line of its own, so what is compared stays side by side.
class TableBlockView extends StatelessComponent {
  const TableBlockView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final content = WebsiteTableContent.fromData(composed.data);
    if (content.isEmpty) {
      return div(classes: 'tb-empty', [
        if (context.draft)
          p([.text('Escribe en el panel las columnas y las filas.')]),
      ]);
    }
    final names = content.rowNames;
    return section(
      classes: ['tb', if (names) 'tb-names'].join(' '),
      attributes: {'style': '--tb-n:${content.columns.length - 1}'},
      [
        div(classes: 'tb-in', [
          if (content.title.isNotEmpty)
            h2(classes: 'tb-h', attributes: context.editText(const ['title']), [
              .text(content.title),
            ]),
          if (content.text.isNotEmpty)
            p(classes: 'tb-x', attributes: context.editText(const ['text']), [
              .text(content.text),
            ]),
          // The roles are said, not only implied: a phone lays the rows of a
          // comparison out as a grid, and some browsers then forget they are
          // a table's.
          table(
            classes: 'tb-t',
            attributes: {
              'role': 'table',
              if (content.title.isNotEmpty) 'aria-label': content.title,
            },
            [
              thead(
                attributes: const {'role': 'rowgroup'},
                [
                  tr(
                    attributes: const {'role': 'row'},
                    [
                      for (final column in content.columns)
                        th(
                          attributes: {'scope': 'col', 'role': 'columnheader'},
                          [
                            if (column.image.isNotEmpty)
                              span(
                                classes: 'tb-shot',
                                attributes: context.editImage(
                                  WebsiteImageFields.column,
                                  index: column.index,
                                ),
                                [
                                  img(
                                    src: column.image,
                                    alt: column.imageAlt,
                                    loading: MediaLoading.lazy,
                                    attributes: context
                                        .photo(column.image, const [
                                          PhotoPlace.window(.4, upTo: 599),
                                          PhotoPlace.pixels(280),
                                        ], contain: true),
                                  ),
                                ],
                              ),
                            span(
                              attributes: context.editText(
                                const ['label'],
                                collection: const ['columns'],
                                index: column.index,
                              ),
                              [.text(column.label)],
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
              tbody(
                attributes: const {'role': 'rowgroup'},
                [
                  for (final row in content.rows)
                    tr(
                      attributes: const {'role': 'row'},
                      [
                        for (final (index, cell) in row.indexed)
                          if (index == 0)
                            th(
                              attributes: const {
                                'scope': 'row',
                                'role': 'rowheader',
                              },
                              [.text(cell)],
                            )
                          else
                            td(
                              attributes: const {'role': 'cell'},
                              [.text(cell)],
                            ),
                      ],
                    ),
                ],
              ),
            ],
          ),
          if (content.caption.isNotEmpty)
            p(
              classes: 'tb-c',
              attributes: context.editText(const ['caption']),
              [.text(content.caption)],
            ),
        ]),
      ],
    );
  }
}

/// The stylesheet of the «Tabla» block: rows split by lines, no boxes. Its
/// column lines up with the page's, a guide's included.
String tableBlockCss(WebsiteThemeRoles theme) {
  final heading = cssPx(theme.headingSize);
  return '''
.tb{--tb-col:var(--m-col,var(--g-col,1136px));--tb-pad:var(--g-pad,var(--w-cp,16px));container-type:inline-size;color:var(--ink);font-family:var(--body)}
.tb-empty p{max-width:800px;margin:0 auto;padding:40px 16px;color:var(--muted);font:400 16px/1.5 var(--body);text-align:center}
.tb-in{--tb-l:var(--sp-l,var(--tb-pad));--tb-r:var(--sp-r,var(--tb-pad));box-sizing:border-box;max-width:calc(var(--tb-col) + var(--tb-l) + var(--tb-r));margin:0 auto;padding:var(--sp-t,48px) var(--tb-r) var(--sp-b,48px) var(--tb-l)}
/* A guide spaces its own sections. */
.guide-body .tb-in{padding-top:var(--sp-t,0px);padding-bottom:var(--sp-b,0px)}
.tb-h{margin:0;font:400 $heading/1.15 var(--head);color:var(--ink);text-wrap:balance}
.tb-x{margin:12px 0 0;max-width:680px;font:400 17px/1.6 var(--body);color:var(--on-variant)}
.tb-t{width:100%;margin-top:28px;border-collapse:collapse;font-size:16px;line-height:1.45}
.tb-t:first-child{margin-top:0}
.tb-t :is(th,td){padding:12px 24px 12px 0;border-bottom:1px solid var(--line);text-align:left;vertical-align:baseline}
.tb-t :is(th,td):last-child{padding-right:0}
.tb-t thead th{padding-top:0;border-bottom-color:var(--ink);font:600 14px/1.3 var(--body);color:var(--on-variant);vertical-align:bottom}
.tb-t tbody th{font:500 19px/1.3 var(--head);letter-spacing:.01em;white-space:nowrap}
.tb-t td{color:var(--on-variant)}
.tb-t td:nth-child(2){color:var(--ink);font-weight:600;font-variant-numeric:tabular-nums}
.tb-shot{display:block;margin-bottom:12px}
.tb-shot img{display:block;width:100%;max-width:240px;height:200px;object-fit:contain;object-position:left bottom;mix-blend-mode:multiply}
.tb-names .tb-t{table-layout:fixed}
.tb-names thead th:first-child{width:26%}
.tb-names thead th:not(:first-child){font:500 21px/1.2 var(--head);color:var(--ink)}
.tb-names tbody th{font:600 14px/1.4 var(--body);letter-spacing:0;color:var(--on-variant);white-space:normal}
.tb-names .tb-t td{color:var(--ink);font-weight:400}
.tb-c{margin:14px 0 0;font:400 14px/1.5 var(--body);color:var(--muted)}
@container (max-width:599.98px){
.tb-h{font-size:min($heading,30px);line-height:1.2}
.tb-t :is(th,td){padding-right:14px}
.tb-t{font-size:15px}
.tb-t tbody th{font-size:17px}
.tb-shot img{height:136px}
.tb-names :is(.tb-t,thead,tbody){display:block}
.tb-names tr{display:grid;grid-template-columns:repeat(var(--tb-n),minmax(0,1fr));column-gap:20px;border-bottom:1px solid var(--line)}
.tb-names thead tr{border-bottom-color:var(--ink)}
.tb-names .tb-t :is(th,td){padding-right:0;border-bottom:0}
.tb-names thead th:first-child{display:none}
.tb-names thead th:not(:first-child){font-size:18px}
.tb-names tbody th{grid-column:1/-1;padding-bottom:0;font-size:14px}
.tb-names tbody td{padding-top:4px}
}
''';
}
