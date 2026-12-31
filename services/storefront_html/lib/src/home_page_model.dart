import 'package:vinabike_public_core/modules/website/models/website_block_normalization.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_public_visibility.dart';
import 'package:vinabike_public_core/modules/website/models/website_schedule.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_on_order_lead.dart';
import 'package:vinabike_public_core/shared/models/product.dart';
import 'package:vinabike_public_core/shared/models/public_product_visibility_policy.dart';

import 'block_composition.dart';
import 'block_product_picks.dart';
import 'photo_sources.dart';
import 'public_reads.dart';
import 'shared_files.dart';
import 'site_layout.dart';
import 'storefront_shell.dart';
import 'website_blocks_view.dart';
import 'website_carousel_view.dart';

/// The home's blocks span the window (`PublicHomePage` composes at the
/// window's width), so visibility and data change at the same widths:
/// 640 and 1024.
const homeBands = <WidthBand>[
  WidthBand(
    index: 0,
    minWidth: 0,
    maxWidth: 640,
    sample: 400,
    canvasWidth: 400,
  ),
  WidthBand(
    index: 1,
    minWidth: 640,
    maxWidth: 1024,
    sample: 800,
    canvasWidth: 800,
  ),
  WidthBand(
    index: 2,
    minWidth: 1024,
    maxWidth: null,
    sample: 1440,
    canvasWidth: 1440,
  ),
];

/// Whether a page's product row is sold out but sold today with a dispatch
/// time: the read merges its offer as `on_order` ([PublicOnOrderLead]), and
/// the cart takes it only while [PublicOnOrderLead.buyable]. The site's
/// «available only» keeps it, as the catalog does (2026-11-30).
bool pageRowSoldOnOrder(Map<Object?, Object?> row) =>
    PublicOnOrderLead.fromJson(row['on_order'])?.buyable ?? false;

/// The products among [rows] that a page's blocks may show, by id: those
/// the site's policy lets a visitor see.
Map<String, Product> pageProducts(StorefrontShell shell, List<Object?> rows) {
  final policy = PublicProductVisibilityPolicy.hasAnySetting(shell.settings)
      ? PublicProductVisibilityPolicy.fromSettings(shell.settings)
      : null;
  final products = <String, Product>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final product = Product.fromJson(Map<String, dynamic>.from(row));
    if (policy != null &&
        !policy.allowsProduct(product, soldOnOrder: pageRowSoldOnOrder(row))) {
      continue;
    }
    products[product.id] = product;
  }
  return products;
}

List<Map<String, dynamic>> _rows(Map<String, dynamic>? page) =>
    normalizeWebsiteBlockRows([
      if (page?['website_blocks'] case final List<Object?> blocks)
        for (final block in blocks)
          if (block is Map) Map<String, dynamic>.from(block),
    ]);

/// The photo of the first slide when the page opens with a carousel: the
/// largest paint, fetched before the stylesheet's fonts. A block or a slide
/// out of its dates at [now] is not the one a visit opens on.
String? _firstSlideImage(List<Map<String, dynamic>> rows, DateTime now) {
  final first = rows
      .where(
        (row) =>
            row['is_visible'] != false &&
            isWebsiteBlockScheduledAt(row, now: now),
      )
      .fold<Map<String, dynamic>?>(
        null,
        (best, row) =>
            best == null ||
                ((row['order_index'] as num?) ?? 0) <
                    ((best['order_index'] as num?) ?? 0)
            ? row
            : best,
      );
  if (first == null || first['block_type'] != 'carousel') return null;
  final data = first['block_data'];
  if (data is! Map) return null;
  final slides = carouselSlides(
    websitePublicBlockData('carousel', Map<String, dynamic>.from(data), now),
  );
  if (slides.isEmpty) return null;
  final image = (slides.first['imageUrl'] ?? '').toString().trim();
  return image.isEmpty ? null : image;
}

/// The store's home, as Flutter's `PublicHomePage` composes it.
class HomePageModel {
  HomePageModel._({
    required this.page,
    required this.draft,
    required this.meta,
    required this.blocks,
    required this.theme,
    required this.products,
    required this.productLists,
    required this.prices,
    required this.sizes,
    required this.brandRows,
    required this.thumbnails,
    required this.scheduleChange,
  });

  factory HomePageModel.build({
    required PageContext page,
    required HomePageReads reads,
    bool draft = false,
  }) {
    final shell = page.shell;
    final theme = WebsiteThemeRoles.resolve(shell.setting);
    final rows = _rows(reads.page);
    final products = pageProducts(shell, reads.products);
    final storeName = shell.storeName;
    final title = shell.setting(
      'seo_meta_title',
      storeName.isEmpty ? 'Tienda' : storeName,
    );
    final description = shell.setting(
      'seo_meta_description',
      shell.setting('meta_description', shell.storeDescription),
    );
    return HomePageModel._(
      draft: draft,
      page: page,
      meta: PageMeta(
        title: title,
        description: description,
        canonicalUrl: page.storeUrl,
        indexable: true,
        imageUrl: shell.businessPhoto,
        siteStyles: [siteStylesheet('blocks', theme)],
        overlayHeader: true,
        preloadImage: switch (_firstSlideImage(rows, page.now)) {
          // The candidates its slide offers, so it is brought once.
          final src? => switch (photoSources(
            draft ? const {} : shell.photoCopies,
            src,
            carouselPhotoPlaces,
          )) {
            final copies => (
              src: src,
              srcset: copies['srcset'],
              sizes: copies['sizes'],
            ),
          },
          null => null,
        },
      ),
      blocks: composeBlocks(
        rows: rows,
        bands: homeBands,
        sectionSpacing: theme.sectionSpacing,
        now: page.now,
        draft: page.showsHidden,
      ),
      scheduleChange: draft
          ? null
          : websiteBlocksNextScheduleChange(rows, page.now),
      theme: theme,
      products: products,
      productLists: blockProductLists(reads.lists, products),
      prices: reads.prices,
      sizes: reads.sizes,
      brandRows: reads.brandRows,
      thumbnails: reads.thumbnails,
    );
  }

  final PageContext page;

  /// The editor's draft ([editorDraftResponse]): each block names its id and
  /// a block the HTML does not draw yet says so in its place.
  final bool draft;
  final PageMeta meta;
  final List<ComposedBlock> blocks;
  final WebsiteThemeRoles theme;

  /// The hand-picked products that are in stock and public, by id.
  final Map<String, Product> products;

  /// Each list a block asks for, by [BlockProductList.key].
  final Map<String, List<Product>> productLists;

  /// Today's price of each product the page's words name the price of
  /// ([BlockRenderContext.prices]).
  final Map<String, double> prices;

  /// What each product a block offers by size fits, by id
  /// ([BlockRenderContext.sizes]).
  final Map<String, WebsiteProductSizes> sizes;
  final List<Object?> brandRows;
  final List<Object?> thumbnails;

  /// When the home's blocks or slides next enter or leave the site by their
  /// dates (R-42): the page built now stops being right then.
  final DateTime? scheduleChange;

  /// The block types on the home the HTML storefront does not draw yet
  /// (`x-storefront-uncovered`): `/` opens only when there is none.
  late final Set<String> uncoveredTypes = {
    for (final composed in blocks)
      if (!sharedBlockCovers(composed, pageCoveredBlockTypes))
        composed.block.blockType,
  };
}
