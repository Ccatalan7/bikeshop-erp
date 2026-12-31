import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'website_blocks_view.dart';

/// A product chosen by the size printed on the visitor's tyre: its card and
/// what its sheet says it fits.
typedef SizedProduct = ({Product product, WebsiteProductSizes sizes});

/// The products of [items] whose sheet says what they fit.
List<SizedProduct> sizedProducts(
  List<Product> items,
  BlockRenderContext context,
) => [
  for (final product in items)
    if (context.sizes[product.id] case final sizes?)
      (product: product, sizes: sizes),
];

/// The products block chosen by size (`WebsiteProductSizePicker`,
/// 2026-12-31): the visitor picks what their tyre says —its wheel, its
/// width— and the valve when the products have one, and reads what the shop
/// has today for it, a row each with its price and its «+». Radio buttons
/// in strips of equal cells, as the «Ruta» block's.
///
/// The server decides what fits what ([WebsiteProductSizes.fit]) and writes
/// it on each row, so the page's script only matches names; without the
/// script the whole list is there.
class SizePickerView extends StatelessComponent {
  const SizePickerView({
    required this.id,
    required this.opening,
    required this.items,
    required this.card,
    required this.listAttributes,
    required this.whatsapp,
    this.all,
    super.key,
  });

  /// The block's id: the names of its radio buttons.
  final String id;

  /// The size it opens with.
  final WebsiteTyreSize opening;
  final List<SizedProduct> items;

  /// Draws one product's card.
  final Component Function(Product product) card;

  /// How Google Analytics names the list.
  final Map<String, String> listAttributes;

  /// The shop's WhatsApp digits, to ask for a size it does not have.
  final String whatsapp;

  /// The way to the whole category, under the rows.
  final Component? all;

  @override
  Component build(BuildContext _) {
    final group = 'sz-${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '')}';
    final sheets = [for (final item in items) item.sizes];
    final valves = WebsiteSizeFinder.valves(sheets);
    final shown = items.where((item) => item.sizes.fit(opening)).length;
    // What the shop sells here, as its category says it: «cámaras».
    final what = items.first.product.categoryName?.trim().toLowerCase() ?? '';
    return div(
      classes: 'sz',
      attributes: {'data-sizes': ''},
      [
        div(classes: 'sz-pick', [
          _strip(
            group: '$group-aro',
            name: 'Aro',
            classes: 'sz-wheels',
            perRow: (
              wide: WebsiteTyreSizes.byWheel.length,
              phone: WebsiteSizeFinder.phoneWheels,
            ),
            options: [
              for (final wheel in WebsiteTyreSizes.byWheel.keys)
                (
                  value: wheel,
                  label: WebsiteSizeFinder.wheelLabel(wheel),
                  checked: wheel == opening.wheel,
                  attributes: const {},
                ),
            ],
          ),
          for (final MapEntry(key: wheel, value: sizes)
              in WebsiteTyreSizes.byWheel.entries)
            _strip(
              group: '$group-${wheel.replaceAll('.', '_')}',
              name: 'Ancho',
              classes: 'sz-widths',
              perRow: (
                wide: sizes.length,
                phone: WebsiteSizeFinder.phoneCells(sizes),
              ),
              attributes: {
                'data-wheel': wheel,
                if (wheel != opening.wheel) 'hidden': '',
              },
              options: [
                for (final size in sizes)
                  (
                    value: size.key,
                    label: size.width,
                    checked: wheel == opening.wheel
                        ? size.key == opening.key
                        : size.key ==
                              WebsiteSizeFinder.usual(sizes, sheets).key,
                    attributes: {
                      'data-size': size.label,
                      'data-rim': '${size.rim}',
                    },
                  ),
              ],
            ),
          if (valves.isNotEmpty)
            _strip(
              group: '$group-valvula',
              name: 'Válvula',
              classes: 'sz-valves',
              perRow: (wide: valves.length + 1, phone: valves.length + 1),
              options: [
                (
                  value: '',
                  label: 'Todas',
                  checked: true,
                  attributes: const {},
                ),
                for (final valve in valves)
                  (
                    value: valve.key,
                    label: valve.label,
                    checked: false,
                    attributes: const {},
                  ),
              ],
            ),
        ]),
        div(
          classes: 'sz-say',
          attributes: {'role': 'status', 'aria-live': 'polite'},
          [
            strong(classes: 'sz-size', [.text(opening.label)]),
            span(classes: 'sz-rim', [
              .text(WebsiteSizeFinder.rimNote(opening.rim)),
            ]),
            span(classes: 'sz-count', [.text(WebsiteSizeFinder.count(shown))]),
          ],
        ),
        ul(classes: 'prod-list sz-list', attributes: listAttributes, [
          for (final item in items)
            li(
              attributes: {
                'data-s': [
                  for (final size in WebsiteTyreSizes.all)
                    if (item.sizes.fit(size)) size.key,
                ].join(' '),
                'data-v': item.sizes.valve?.key ?? '',
                if (!item.sizes.fit(opening)) 'hidden': '',
              },
              [card(item.product)],
            ),
        ]),
        if (whatsapp.isNotEmpty)
          p(
            classes: 'sz-none',
            attributes: {if (shown > 0) 'hidden': ''},
            [
              a(
                href:
                    'https://wa.me/$whatsapp?text='
                    '${Uri.encodeComponent(WebsiteSizeFinder.question(what, opening.label))}',
                target: Target.blank,
                attributes: {
                  'rel': 'noopener noreferrer',
                  'data-wa': 'https://wa.me/$whatsapp?text=',
                  'data-what': what,
                },
                [.text('Preguntar por esta medida')],
              ),
            ],
          ),
        if (all case final all?) div(classes: 'sz-all', [all]),
        RawText(
          '<noscript><style>.sz-pick,.sz-say{display:none}'
          '.sz-list>li[hidden]{display:block}</style></noscript>',
        ),
      ],
    );
  }

  /// The strip of one question: a radio button and its cell for each
  /// option.
  Component _strip({
    required String group,
    required String name,
    required String classes,
    required ({int wide, int phone}) perRow,
    required List<
      ({
        String value,
        String label,
        bool checked,
        Map<String, String> attributes,
      })
    >
    options,
    Map<String, String> attributes = const {},
  }) => fieldset(
    classes: 'sz-f $classes',
    attributes: {
      ...attributes,
      'style': '--sz-n:${perRow.wide};--sz-p:${perRow.phone}',
    },
    [
      legend([.text(name)]),
      div(classes: 'sz-seg', [
        for (final (i, option) in options.indexed) ...[
          input<String>(
            type: InputType.radio,
            name: group,
            id: '$group-$i',
            value: option.value,
            checked: option.checked,
            attributes: option.attributes,
          ),
          label(htmlFor: '$group-$i', [.text(option.label)]),
        ],
      ]),
    ],
  );
}

/// The strips of [SizePickerView]; its rows are the block's list
/// ([productListCss]).
const sizePickerCss = '''
.sz{margin-top:28px;color:var(--w-on)}
.sz-pick{display:flex;flex-direction:column;gap:20px}
.sz-f{min-width:0;margin:0;padding:0;border:0}
.sz-f[hidden],.sz-list>li[hidden],.sz-none[hidden]{display:none}
.sz-f legend{padding:0 0 8px;font:600 14px/1.3 var(--body);color:var(--w-onv)}
.sz-seg{display:grid;grid-template-columns:repeat(var(--sz-n),minmax(0,1fr));border-top:1px solid var(--w-ovar);border-left:1px solid var(--w-ovar)}
.sz-seg input{position:absolute;opacity:0;width:1px;height:1px;pointer-events:none}
.sz-seg label{display:flex;align-items:center;justify-content:center;box-sizing:border-box;min-height:48px;padding:4px;border-right:1px solid var(--w-ovar);border-bottom:1px solid var(--w-ovar);background:var(--w-bg);text-align:center;font:600 16px/1.2 var(--body);font-variant-numeric:tabular-nums;cursor:pointer}
.sz-seg label:hover{background:color-mix(in srgb,var(--w-prim) 8%,var(--w-bg))}
.sz-seg input:checked+label{background:var(--w-prim);color:#fff}
.sz-seg input:focus-visible+label{outline:3px solid var(--w-accent);outline-offset:-3px}
.sz-say{display:flex;flex-wrap:wrap;align-items:baseline;gap:2px 16px;margin-top:32px;padding-bottom:12px;border-bottom:1px solid var(--w-on)}
.sz-size{font:500 26px/1.2 var(--head)}
.sz-rim{font:400 15px/1.4 var(--body);color:var(--w-onv)}
.sz-count{margin-left:auto;font:600 15px/1.4 var(--body)}
.sz .sz-list{margin:0;border-top:0}
.sz-none{margin:0;padding:20px 0;border-bottom:1px solid var(--w-ovar);font:600 16px/1.4 var(--body)}
.sz-none a{color:var(--w-prim)}
.sz-all{margin-top:12px}
@media (max-width:599.98px){
.sz{margin-inline:16px;margin-top:20px}
.sz-seg{grid-template-columns:repeat(var(--sz-p),minmax(0,1fr))}
.sz-count{margin-left:0}
.sz-rim{width:100%;order:3}
.sz-size{margin-right:auto}
}
''';

/// Plays [SizePickerView]: a wheel shows its widths, and the rows shown are
/// the ones whose sizes (`data-s`) hold the one picked and whose valve
/// (`data-v`) is the one asked for.
const sizePickerScript = r'''
(function(){document.querySelectorAll('[data-sizes]').forEach(function(b){
var wheels=b.querySelector('.sz-wheels'),widths=[].slice.call(b.querySelectorAll('.sz-widths')),valves=b.querySelector('.sz-valves');
var rows=[].slice.call(b.querySelectorAll('.sz-list>li')),none=b.querySelector('.sz-none'),ask=none&&none.querySelector('a');
function picked(f){return f&&f.querySelector('input:checked')}
function show(){var w=picked(wheels),f=null;widths.forEach(function(x){var on=!!w&&x.dataset.wheel===w.value;x.hidden=!on;if(on)f=x});
var s=picked(f);if(!s)return;var v=picked(valves),kind=v?v.value:'',n=0;
rows.forEach(function(r){var on=(' '+r.dataset.s+' ').indexOf(' '+s.value+' ')>=0&&(!kind||r.dataset.v===kind);r.hidden=!on;if(on)n++});
b.querySelector('.sz-size').textContent=s.dataset.size;b.querySelector('.sz-rim').textContent='En milímetros termina en '+s.dataset.rim;
b.querySelector('.sz-count').textContent=n?n+(n>1?' productos':' producto')+' en stock':'Sin stock';
if(none){none.hidden=n>0;ask.href=ask.dataset.wa+encodeURIComponent('Hola, busco '+(ask.dataset.what?ask.dataset.what+' ':'')+s.dataset.size+(kind?', válvula '+v.nextElementSibling.textContent.toLowerCase():'')+'.')}}
b.addEventListener('change',show);show()})})();
''';
