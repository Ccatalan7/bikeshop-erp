import 'dart:math' as math;

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';

import 'block_composition.dart';
import 'css_values.dart';
import 'storefront_shell.dart';
import 'material_icons.dart';
import 'photo_sources.dart';
import 'website_blocks_view.dart';

/// Where a card the author drew is stored in the block's `categories`: a
/// key no card has, set on the cards the grid shows.
const storedCardKey = '\u0000stored';

/// The cards of a category grid the author drew by hand.
List<Map<String, dynamic>> categoryGridCards(Map<String, dynamic> data) => [
  if (data['categories'] case final List<Object?> cards)
    for (final card in cards)
      if (card is Map) Map<String, dynamic>.from(card),
];

/// The cards the grid shows, as `_AutoCategoryGrid._loadCategories`: the
/// author's cards whose category is published, when one of them has a
/// photo; otherwise every published category of the catalog by its order
/// and name, the first two large, each to its products.
List<Map<String, dynamic>> categoryGridShownCards(
  Map<String, dynamic> data,
  StorefrontShell shell,
) {
  final manual = categoryGridCards(data);
  if (manual.any(
    (card) => (card['imageUrl']?.toString().trim() ?? '').isNotEmpty,
  )) {
    // Each keeps where it is stored (`storedCardKey`), so the editor's
    // draft names its photo by that place and not by where it shows.
    return [
      if (data['categories'] case final List<Object?> cards)
        for (final (index, card) in cards.indexed)
          if (card is Map &&
              shell.publication.allowsHref(
                categoryCardHref(Map<String, dynamic>.from(card)),
              ))
            {...Map<String, dynamic>.from(card), storedCardKey: index},
    ];
  }
  int order(Map<String, dynamic> row) =>
      (row['sort_order'] as num?)?.toInt() ?? 0;
  final published =
      [
        for (final row in shell.categories.values)
          if (shell.publication.isPublished(row['id']?.toString())) row,
      ]..sort((one, other) {
        final byOrder = order(one).compareTo(order(other));
        return byOrder != 0
            ? byOrder
            : (one['name'] ?? '').toString().compareTo(
                (other['name'] ?? '').toString(),
              );
      });
  return [
    for (final (index, row) in published.indexed)
      {
        'title': (row['name'] ?? '').toString(),
        'subtitle': (row['description'] ?? '').toString(),
        'imageUrl': (row['image_url'] ?? '').toString(),
        'ctaText': 'Ver productos',
        'ctaLink': '/productos?category=${row['id']}',
        'size': index < 2 ? 'large' : 'medium',
      },
  ];
}

/// `_CategoryCard.resolveHref`: `ctaLink` or `link`, the specific one when
/// one of them is the whole catalog, `link` when both are specific.
String categoryCardHref(Map<String, dynamic> card) {
  final cta = (card['ctaLink'] ?? '').toString().trim();
  final link = (card['link'] ?? '').toString().trim();
  if (cta.isEmpty && link.isEmpty) return '/productos';
  if (cta.isEmpty) return link;
  if (link.isEmpty) return cta;
  if (cta == link) return link;
  bool generic(String href) =>
      href == '/productos' || href == '/tienda/productos';
  if (generic(link) && !generic(cta)) return cta;
  if (generic(cta) && !generic(link)) return link;
  return link;
}

/// `_AutoCategoryGrid` ([categoryGridShownCards]): the large ones two to a row
/// (380 px) and the rest four to a row (220 px) with 4 px between them, edge
/// to edge; on a window under 600 px the large ones stacked (300 px) and the
/// rest two to a row. A desktop shows the first two large and first four
/// others, as Flutter.
class CategoryGridView extends StatelessComponent {
  const CategoryGridView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final cards = categoryGridShownCards(data, context.shell);
    if (cards.isEmpty) return div(const []);
    final large = [
      for (final card in cards)
        if (card['size'] == 'large') card,
    ];
    final others = [
      for (final card in cards)
        if (card['size'] != 'large') card,
    ];
    final title = (data['title'] ?? '').toString().trim();
    final subtitle = (data['subtitle'] ?? '').toString().trim();
    final shownLarge = large.take(2).length;
    final shownOthers = others.take(4).length;
    return section(classes: 'cat-blk', [
      if (title.isNotEmpty) ...[
        h2(
          classes: 'cat-t',
          attributes: {
            ...context.editText(const ['title']),
            ...formattedStyle(
              data['titleFormatting'],
              context: context,
              family: context.theme.headingFont,
              weight: 700,
              fallback: 'var(--head)',
              fontSize: 32,
              lineHeight: 40 / 32,
            ),
          },
          [formattedWords(context, title, data['titleFormatting'])],
        ),
        if (subtitle.isNotEmpty) p(classes: 'cat-s', [.text(subtitle)]),
      ],
      div(
        classes: [
          'cat-grid',
          if (large.isEmpty) 'no-lg',
          if (others.isEmpty) 'only-lg',
        ].join(' '),
        [
          for (var index = 0; index < large.length; index++)
            _card(
              large[index],
              large: true,
              columns: 12 ~/ shownLarge,
              desktop: index < 2,
              firstOthers: false,
            ),
          for (var index = 0; index < others.length; index++)
            _card(
              others[index],
              large: false,
              columns: 12 ~/ shownOthers,
              desktop: index < 4,
              firstOthers: large.isNotEmpty && index < 2,
            ),
        ],
      ),
    ]);
  }

  Component _card(
    Map<String, dynamic> card, {
    required bool large,
    required int columns,
    required bool desktop,
    required bool firstOthers,
  }) {
    final title = (card['title'] ?? 'Categoría').toString();
    final subtitle = (card['subtitle'] ?? '').toString();
    final cta = (card['ctaText'] ?? 'Ver colección').toString();
    final href = context.publicHref(categoryCardHref(card)) ?? '/productos';
    final image = card['imageUrl']?.toString().trim() ?? '';
    final contain = image.isNotEmpty && card['imageFit'] == 'contain';
    final altText = (card['altText'] ?? '').toString().trim();
    final alt = altText.isEmpty ? title : altText;
    final fx = (numberValue(card['focalPointX']) ?? 0.5).clamp(0.0, 1.0);
    final fy = (numberValue(card['focalPointY']) ?? 0.5).clamp(0.0, 1.0);
    // Only a card the author drew has a photo of its own to work, and a
    // place of its own to move, copy or take away.
    final stored = card[storedCardKey];
    final photo = stored is int
        ? context.editImage(WebsiteImageFields.category, index: stored)
        : const <String, String>{};
    // Large cards are drawn first and the rest after them, whatever their
    // stored order: each moves among its own size, and a new card (medium,
    // the list's default) lands after a medium one.
    final item = stored is int
        ? context.editItem(
            const ['categories'],
            stored,
            name: title,
            group: large ? 'large' : 'medium',
            room: large ? 2 : 4,
            adds: !large,
          )
        : const <String, String>{};
    final classes = [
      'cat',
      large ? 'lg' : 'sm',
      contain ? 'light' : 'dark',
      if (!desktop) 'xd',
      if (firstOthers) 'fo',
    ].join(' ');
    final style = '--span:$columns';
    // Its height is the design's or the operator's (`--m-large`,
    // `--m-small`); on a light card the words go under the photo.
    final size = numberValue(
      composed.data[large ? 'largeHeight' : 'smallHeight'],
    );
    final words = !contain
        ? 0.0
        : large
        ? 146.0
        : 80.0;
    double tall(double design) => math.max(40, (size ?? design) - words);
    final copies = context.photo(image, contain: contain, [
      PhotoPlace.window(
        large ? 1 : 0.5,
        height: tall(large ? 300 : 220),
        upTo: 599,
      ),
      PhotoPlace.window(columns / 12, height: tall(large ? 380 : 220)),
    ]);
    if (contain) {
      return a(
        classes: classes,
        href: href,
        attributes: {'style': style, ...item},
        [
          span(classes: 'cat-shot', [
            img(
              src: image,
              alt: alt,
              loading: MediaLoading.lazy,
              attributes: {'decoding': 'async', ...copies, ...photo},
            ),
          ]),
          span(classes: 'cat-info', [
            span(classes: 'cat-name', [.text(title.toUpperCase())]),
            if (subtitle.isNotEmpty)
              span(classes: 'cat-sub', [.text(subtitle)]),
            span(classes: 'cat-cta', [
              span([.text(cta.toUpperCase())]),
              RawText(materialIcon(mdArrowForward, size: 14)),
            ]),
          ]),
        ],
      );
    }
    return a(
      classes: classes,
      href: href,
      attributes: {'style': style, ...item},
      [
        if (image.isNotEmpty)
          img(
            classes: 'cat-bg',
            src: image,
            alt: alt,
            loading: MediaLoading.lazy,
            attributes: {
              'decoding': 'async',
              'style':
                  'object-position:${cssNum(fx * 100)}% ${cssNum(fy * 100)}%',
              ...copies,
              ...photo,
            },
          ),
        span(classes: 'cat-in', [
          span(classes: 'cat-name', [.text(title.toUpperCase())]),
          if (subtitle.isNotEmpty) span(classes: 'cat-sub', [.text(subtitle)]),
          span(classes: 'cat-btn', [.text(cta.toUpperCase())]),
        ]),
      ],
    );
  }
}
