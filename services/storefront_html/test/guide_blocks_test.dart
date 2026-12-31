import 'dart:convert';
import 'dart:io';

import 'package:jaspr/server.dart';
import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_storefront_html/src/block_product_picks.dart';
import 'package:vinabike_storefront_html/src/editor_page_model.dart';
import 'package:vinabike_storefront_html/src/editor_page_view.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// What the guide «Medidas de neumáticos» needed the editor to have
/// (2026-12-31): the blocks «Imagen» and «Tabla», and the products block as a
/// list or chosen by the size on the visitor's tyre. The pages are the
/// store's own; `support/size_finder.js` picks sizes in them, in Node.
void main() {
  setUpAll(Jaspr.initializeApp);

  group('«Imagen»', () {
    Map<String, dynamic> figure({
      Map<String, Object?> more = const {},
      Object? visibility,
    }) => _block('figure', {
      'image': 'https://cdn.example/neumatico.webp',
      'image_alt': 'El costado de un neumático',
      'aspect': 'panorama',
      'marks': [
        {'label': 'Aro', 'x': 40, 'y': 60, 'text': 'El diámetro.'},
        {'label': 'Orilla', 'x': 4, 'y': 60, 'text': 'Lo de más afuera.'},
        {'label': 'Ancho', 'x': 60, 'y': 60},
      ],
      'visibility': ?visibility,
      ...more,
    });

    test('draws the picture, a name on each part and what it is under it, '
        'closer on a phone', () async {
      final html = await _guide([figure()]);
      expect(html, contains('alt="El costado de un neumático"'));
      expect(html, contains('--fg-ar:3;--fg-ap:1.4;--fg-k:2.143;--fg-s:0.267'));
      // Every name is in the picture; the one at its edge, which a phone
      // leaves out, says so and is still explained under it.
      final names = RegExp(
        r'<span class="(fg-m[^"]*)" aria-hidden="true" style="([^"]*)">'
        r'<span class="fg-name">([^<]*)</span>',
      ).allMatches(html).map((m) => (m[1], m[3], m[2])).toList();
      expect(names.map((name) => (name.$1, name.$2)), [
        ('fg-m', 'Aro'),
        ('fg-m fg-poff', 'Orilla'),
        ('fg-m', 'Ancho'),
      ]);
      expect(names.first.$3, startsWith('--x:40%;--y:60%;--w:20cqw;--p:'));
      expect(RegExp('<dt>([^<]*)</dt>').allMatches(html).map((m) => m[1]), [
        'Aro',
        'Orilla',
      ]);
      expect(html, contains('<dl class="fg-key" data-n="2">'));
    });

    test('is fetched first when it opens the page, and as it nears the screen '
        'when it does not', () async {
      String picture(String html) => RegExp(
        r'<img [^>]*neumatico\.webp[^>]*>',
      ).firstMatch(html)!.group(0)!;
      final first = picture(await _guide([figure()]));
      expect(first, contains('fetchpriority="high"'));
      expect(first, isNot(contains('loading=')));
      final later = picture(
        await _guide([
          {
            ..._block('text', {'text': 'Antes.'}),
            'order_index': -1,
          },
          figure(),
        ]),
      );
      expect(later, contains('loading="lazy"'));
      expect(later, isNot(contains('fetchpriority')));
    });

    test('opening a guide it goes against the header at the widths that draw '
        'it, with no rule between the two', () async {
      final html = await _guide([figure()]);
      for (final band in [0, 1, 2]) {
        final first =
            '.blk:nth-child(1 of '
            ':not([data-bands]:not([data-bands~="$band"])))';
        expect(
          html,
          contains(
            '.guide-head+.blocks:has(>$first>.fg-full,>$first>.zw>.fg-full)'
            '{padding-top:0}',
          ),
        );
        expect(html, contains('.guide-head:has(+.blocks>$first>.fg-full'));
      }
      // In its column it is one more block.
      final column = await _guide([
        figure(more: {'placement': 'column'}),
      ]);
      expect(column, contains('class="fg fg-col"'));
      expect(column, isNot(contains('class="fg fg-full"')));
    });

    test('without a picture a visitor sees nothing, and the editor what it '
        'needs', () async {
      final empty = _block('figure', {'image': ''});
      expect(await _guide([empty]), isNot(contains('Elige la imagen')));
      expect(
        await _guide([empty], draft: true),
        contains('Elige la imagen en el panel.'),
      );
    });
  });

  group('«Tabla»', () {
    test('is a table, its headings and its rows named', () async {
      final html = await _guide([
        _block('table', {
          'title': 'Equivalencias',
          'columns': [
            {'label': 'Dice'},
            {'label': 'En mm'},
          ],
          'rows': '29 x 2.25 | 57-622\n700 x 35C | 37-622',
          'caption': 'Según el fabricante.',
        }),
      ]);
      expect(html, contains('<h2 class="tb-h">Equivalencias</h2>'));
      expect(html, contains('role="table" aria-label="Equivalencias"'));
      expect('scope="col"'.allMatches(html).length, 2);
      expect(
        html,
        contains(
          '<th scope="row" role="rowheader">700 x 35C</th>'
          '<td role="cell">37-622</td>',
        ),
      );
      expect(html, contains('<p class="tb-c">Según el fabricante.</p>'));
      expect(html, isNot(contains('class="tb tb-names"')));
    });

    test(
      'compares things with a photo over each, side by side on a phone',
      () async {
        final html = await _guide([
          _block('table', {
            'first_column': 'names',
            'columns': [
              {'label': ''},
              {
                'label': 'De auto',
                'image': 'https://cdn.example/auto.webp',
                'image_alt': 'Válvula de auto',
              },
              {'label': 'Francesa', 'image': 'https://cdn.example/fr.webp'},
            ],
            'rows': 'Agujero | 8,5 mm | 6,5 mm',
          }),
        ]);
        expect(html, contains('class="tb tb-names" style="--tb-n:2"'));
        expect('class="tb-shot"'.allMatches(html).length, 2);
        expect(html, contains('alt="Válvula de auto"'));
        expect(html, contains('role="rowheader">Agujero</th>'));
      },
    );
  });

  group('«Productos»', () {
    test('as a list is a row each, split by lines', () async {
      final html = await _guide([
        _block('products', {
          'title': 'Bombines',
          'productSource': 'manual',
          'productIds': [_id(1), _id(2)],
          'layout': 'list',
          'showViewAll': false,
        }),
      ]);
      expect(html, contains('<ul class="prod-list"'));
      expect(html, isNot(contains('class="prod-grid"')));
      final list = _between(html, '<ul class="prod-list"', '</ul>');
      expect('<li>'.allMatches(list).length, 2);
      expect(html, isNot(contains('data-sizes')));
    });

    final finder = _block('products', {
      'title': 'Cámaras',
      'productSource': 'category',
      'categoryId': _category,
      'bySize': true,
      'sizeShown': '26 x 2.10',
      'maxProducts': 4,
      'viewAllText': 'Todas las cámaras',
      'viewAllLink': '/productos/categoria/camaras',
    });

    test('chosen by size reads the whole category and what each one fits, and '
        'opens with the size of the block', () async {
      final picks = pagePicks({
        'website_blocks': [finder],
      });
      expect(picks.sizeCategories, [_category]);
      expect(picks.lists.single.limit, 100);

      final html = await _guide([finder]);
      final rows = _rows(html);
      // Five of the six say what they fit; the block shows more than its
      // most, since any of them may be the one.
      expect(rows, hasLength(5));
      expect(
        [
          for (final row in rows)
            if (!row.hidden) row.name,
        ],
        ['Cámara 26 ancha', 'Cámara 26 ancha francesa'],
      );
      expect(html, contains('<strong class="sz-size">26 x 2.10</strong>'));
      expect(html, contains('En milímetros termina en 559'));
      expect(html, contains('<span class="sz-count">2 productos en stock</span>'));
      // Without the script the whole list is there.
      expect(html, contains('.sz-list>li[hidden]{display:block}'));
      // The way to the whole category is under the rows.
      expect(
        html.indexOf('Todas las cámaras'),
        greaterThan(html.indexOf('class="prod-list sz-list"')),
      );
      expect(
        "document.querySelectorAll('[data-sizes]')".allMatches(html).length,
        1,
      );
    });

    test('a 26 of another rim does not count, whatever its width', () async {
      final html = await _guide([
        {
          ...finder,
          'block_data': {
            ...finder['block_data'] as Map,
            'sizeShown': '26 x 1 3/8',
          },
        },
      ]);
      expect(
        [
          for (final row in _rows(html))
            if (!row.hidden) row.name,
        ],
        ['Cámara 26 x 1 3/8'],
      );
      expect(html, contains('En milímetros termina en 590'));
    });

    test(
      'without what each one fits, it lists its category as any other',
      () async {
        final html = await _guide([finder], sizes: const {});
        expect(html, isNot(contains('class="sz"')));
        final grid = _between(html, 'class="prod-grid"', '</section>');
        expect('class="pcard-name"'.allMatches(grid).length, 4);
        expect(html, contains('Todas las cámaras'));
      },
    );

    test(
      'on a phone every section of a guide starts at the same edge',
      () async {
        final css = await _guide([finder]);
        expect(
          css,
          contains(
            '.guide-body .prod-blk :is(.prod-head,.prod-tabs,.prod-list,.sz)'
            '{margin-inline:0}',
          ),
        );
      },
    );

    group('a visitor', () {
      late File page;
      setUpAll(() async {
        final dir = await Directory.systemTemp.createTemp('size-finder');
        addTearDown(() => dir.delete(recursive: true));
        final html = await _guide([finder]);
        page = File('${dir.path}/page.json')
          ..writeAsStringSync(
            jsonEncode({
              'html': html,
              'script': RegExp(
                r'<script>(?=[^<]*\[data-sizes\])(.*?)</script>',
                dotAll: true,
              ).firstMatch(html)!.group(1),
              // What the page says of every size, to compare with what the
              // script shows.
              'sizes': {
                for (final size in WebsiteTyreSizes.all)
                  size.key: {
                    'wheel': size.wheel,
                    'label': size.label,
                    'rim': '${size.rim}',
                    'names': [
                      for (final product in _products)
                        if (_sizes[product['id']]?.fit(size) ?? false)
                          product['name'],
                    ],
                  },
              },
            }),
          );
      });

      for (final walk in const [
        'every size shows what fits it',
        'a wheel opens with the width more products fit',
        'the valve leaves only its own',
        'what is not in stock is asked for by its name',
      ]) {
        test(walk, () async {
          final result = await Process.run('node', [
            'test/support/size_finder.js',
            page.path,
            walk,
          ]);
          expect(result.exitCode, 0, reason: '${result.stderr}');
        });
      }
    }, skip: _hasNode ? false : 'node is not installed');
  });
}

/// CI sets Node up before `dart test`: there a missing Node fails instead of
/// skipping.
final _hasNode =
    Platform.environment['CI'] == 'true' ||
    Process.runSync('which', ['node']).exitCode == 0;

const _tenant = '5443b130-cc28-45af-a420-cd500b288890';
const _category = 'c0000000-0000-4000-8000-000000000007';

String _id(int number) => '6f1d2a3e-0000-4000-8000-00000000000$number';

/// Tubes of a category, one of them without a word on what it fits.
final _products = [
  for (final (index, name) in const [
    'Cámara 26 ancha',
    'Cámara 26 ancha francesa',
    'Cámara 26 x 1 3/8',
    'Cámara 29',
    'Cámara 700',
    'Cámara sin medida',
  ].indexed)
    <String, dynamic>{
      'id': _id(index + 1),
      'tenant_id': _tenant,
      'name': name,
      'sku': 'C${index + 1}',
      'price': 4990 + index * 1000,
      'stock_quantity': 3,
      'inventory_qty': 3,
      'track_stock': true,
      'is_active': true,
      'is_published': true,
      'show_on_website': true,
      'image_urls': ['https://cdn.example/c${index + 1}.jpg'],
      'category_id': _category,
      'category_name': 'Cámaras',
    },
];

final _sizes = WebsiteProductSizes.byProduct([
  for (final (number, rim, min, max, valve) in const [
    (1, 559, 47, 57, 'Auto (Schrader / americana)'),
    (2, 559, 50, 60, 'Francesa (Presta)'),
    (3, 590, 35, 40, 'Auto (Schrader / americana)'),
    (4, 622, 47, 57, 'Francesa (Presta)'),
    (5, 622, 28, 45, 'Francesa (Presta)'),
  ])
    {
      'product_id': _id(number),
      'rim_mm': rim,
      'width_min_mm': min,
      'width_max_mm': max,
      'valve': valve,
    },
]);

Map<String, dynamic> _block(String type, Map<String, dynamic> data) => {
  'id': 'b-$type',
  'block_type': type,
  'order_index': 0,
  'is_visible': true,
  'block_data': data,
};

/// The guide that holds [blocks], as the store sends it.
Future<String> _guide(
  List<Map<String, dynamic>> blocks, {
  Map<String, WebsiteProductSizes>? sizes,
  bool draft = false,
}) async {
  final row = {
    'id': 'g',
    'slug': 'medidas',
    'title': 'Medidas de neumáticos',
    'template': 'blog',
    'is_published': true,
    'published_at': '2026-12-31T15:00:00Z',
    'updated_at': '2026-12-31T15:00:00Z',
    'website_blocks': blocks,
  };
  final picks = pagePicks(row);
  final HomePageReads reads = (
    shell: const {
      'settings': {'store_name': 'Tienda', 'whatsapp': '+56 9 1234 5678'},
      'categories': [
        {
          'id': _category,
          'name': 'Cámaras',
          'parent_id': null,
          'full_path': 'Cámaras',
          'show_on_website': true,
        },
      ],
    },
    payments: null,
    page: row,
    products: _products,
    brandRows: const [],
    thumbnails: const [],
    lists: {
      for (final list in picks.lists)
        list.key: [
          for (final product in _products.take(list.limit))
            product['id'] as String,
        ],
    },
    prices: const {},
    sizes: sizes ?? _sizes,
  );
  final model = EditorPageModel.build(
    page: PageContext(
      shell: StorefrontShell.fromJson(reads.shell),
      tenantId: _tenant,
      fallbackOrigin: 'https://tienda.example',
      path: '/guias/medidas',
      hidden: false,
      supabaseUrl: 'https://base.example',
      publishableKey: 'llave',
      now: DateTime.utc(2026, 12, 31),
    ),
    slug: 'medidas',
    reads: reads,
    draft: draft,
  );
  return utf8.decode((await renderComponent(editorPageDocument(model))).body);
}

String _between(String html, String from, String to) {
  final start = html.indexOf(from);
  expect(start, greaterThanOrEqualTo(0), reason: from);
  return html.substring(start, html.indexOf(to, start));
}

/// The rows of the finder: each product's name and whether it is hidden.
List<({String name, bool hidden})> _rows(String html) => [
  for (final row in RegExp(
    r'<li data-s="[^"]*" data-v="[^"]*"( hidden(?:="")?)?>(.*?)</li>',
    dotAll: true,
  ).allMatches(_between(html, 'class="prod-list sz-list"', '</ul>')))
    (
      name: RegExp(
        r'class="pcard-name"[^>]*>([^<]*)<',
      ).firstMatch(row.group(2)!)!.group(1)!.trim(),
      hidden: row.group(1) != null,
    ),
];
