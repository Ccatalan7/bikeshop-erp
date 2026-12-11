import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_product_brand_names.dart';
import 'package:vinabike_public_core/public_store/models/public_product_model.dart';
import 'package:vinabike_public_core/public_store/utils/product_url.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'product_card.dart';
import 'product_page_model.dart' show RelatedProduct;
import 'public_reads.dart';
import 'site_layout.dart';
import 'storefront_shell.dart';

/// The page of a product the store does not show (20261211201500).
///
/// Hidden on purpose, it answers 410 («ya no está a la venta en la web»):
/// Google drops the address in days instead of trying it again for weeks,
/// and whoever arrives from a search finds like products that can be bought
/// today and the way to their category. A product that exists but fails
/// another step of the rule (a photo, a price) answers the old 404 with the
/// same like products: it may come back.
class RetiredProductPageModel {
  RetiredProductPageModel._({
    required this.page,
    required this.hidden,
    required this.related,
    required this.way,
    required this.photoCopies,
  });

  factory RetiredProductPageModel.build({
    required PageContext page,
    required RetiredProductReads read,
  }) {
    final shell = page.shell;
    final rows = rowsOf(read.related);
    final brandNames = canonicalPublicProductBrandNames(
      rows: rowsOf(read.brandRows),
      tenantId: page.tenantId,
      requestedBrandIds: [
        for (final row in rows)
          if ((row['brand_id'] ?? '').toString().isNotEmpty)
            row['brand_id'].toString(),
      ],
    );
    final category = read.categoryId;
    return RetiredProductPageModel._(
      page: page,
      hidden: read.hidden,
      related:
          [
                for (final row in rows)
                  (
                    commerce: PublicCommerceProductProjection.fromJson(
                      row,
                      resolvedBrand:
                          brandNames[(row['brand_id'] ?? '').toString()],
                    ),
                    path: publicProductPath(Product.fromJson(row)),
                    model: PublicProductModelSummary.fromRow(row),
                  ),
              ]
              // What the cart takes today: on the shelf, or bought to order with
              // its dispatch time (a sold-out one the shop only quotes or does
              // not offer is left out), and with a photo for its card.
              .where(
                (item) =>
                    item.commerce.purchasable &&
                    item.commerce.imageUrls.isNotEmpty,
              )
              .take(maxRelated)
              .toList(),
      way: category != null && shell.isPublishedCategory(category)
          ? (
              label: 'Ver ${shell.categoryName(category)}',
              path: shell.categoryPath(category),
            )
          : (label: 'Ver todos los productos', path: '/productos'),
      photoCopies: PublicImageThumbnail.byUrl(rowsOf(read.thumbnails)),
    );
  }

  /// As many as the product page's «Relacionados» shows.
  static const maxRelated = 8;

  final PageContext page;

  /// Hidden on purpose (410), or failing another step of the rule (404).
  final bool hidden;
  final List<RelatedProduct> related;

  /// The link under the title: the nearest category with something for sale,
  /// or the whole catalog.
  final ({String label, String path}) way;
  final Map<String, PublicImageThumbnail> photoCopies;

  int get status => hidden ? 410 : 404;

  String get title => hidden
      ? 'Este producto ya no está a la venta en la web'
      : 'Producto no encontrado';

  String get text => hidden
      ? 'Lo retiramos de la tienda en línea.'
      : 'Puede que ya no esté a la venta o que el enlace haya cambiado.';

  static const relatedTitle = 'Parecidos disponibles';
}

/// [RetiredProductPageModel] as a page: the message and its way out, then
/// the like products as the product page's related cards, on one left edge.
/// Never indexed.
Component retiredProductDocument(RetiredProductPageModel model) => sitePage(
  context: model.page,
  meta: PageMeta(
    title: '${model.title} · ${model.page.shell.storeName}',
    description: model.text,
    canonicalUrl: '${model.page.storeUrl}/productos',
    indexable: false,
    styles: retiredProductCss,
  ),
  content: [
    section(classes: 'related retired', [
      div(classes: 'notfound', [
        h1([.text(model.title)]),
        p([.text(model.text)]),
        a(classes: 'primary-link', href: model.way.path, [
          .text(model.way.label),
        ]),
      ]),
      if (model.related.isNotEmpty) ...[
        h2(classes: 'section-title', [
          .text(RetiredProductPageModel.relatedTitle),
        ]),
        div(classes: 'related-box', [
          ul(
            classes: 'related-cards',
            attributes: measuredList(
              'ficha-retirada',
              RetiredProductPageModel.relatedTitle,
            ),
            [
              for (final item in model.related)
                ProductCard(
                  commerce: item.commerce,
                  path: item.path,
                  thumbnail: model.photoCopies[item.commerce.imageUrls.first],
                  // As on the product page (`.related-cards`).
                  sizes:
                      '(max-width: 867px) calc(40vw - 15px), '
                      '(max-width: 1227px) calc(27vw - 14px), 259px',
                  model: item.model,
                ),
            ],
          ),
        ]),
      ],
    ]),
  ],
);

/// The message takes the cards' width and left edge (`.related`), with the
/// message's own spacing instead of the section's.
const retiredProductCss =
    '.retired{margin-block:0 88px}'
    '.retired .notfound{padding-block:64px 48px}';
