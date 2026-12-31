import 'package:vinabike_public_core/modules/website/models/website_block_normalization.dart';
import 'package:vinabike_public_core/modules/website/models/website_schedule.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/seo/public_page_structured_data.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'block_composition.dart';
import 'block_product_picks.dart';
import 'home_page_model.dart';
import 'public_reads.dart';
import 'shared_files.dart';
import 'site_layout.dart';
import 'website_blocks_view.dart';
import 'website_page_css.dart';

/// One of the store's information pages (`/nosotros`, `/envios`…): the
/// editor page's blocks, drawn as on any page, its title and summary beside
/// them, and the navigation to the other information pages that have
/// something to read.
class PolicyPageModel {
  PolicyPageModel._({
    required this.page,
    required this.meta,
    required this.slug,
    required this.available,
    required this.title,
    required this.summary,
    required this.navigation,
    required this.blocks,
    required this.theme,
    required this.products,
    required this.productLists,
    required this.prices,
    required this.sizes,
    required this.thumbnails,
    this.scheduleChange,
  });

  /// The page [slug] among the ones read, published.
  static Map<String, dynamic>? rowOf(PolicyPagesReads reads, String slug) =>
      _rowsBySlug(reads)[slug];

  static Map<String, Map<String, dynamic>> _rowsBySlug(
    PolicyPagesReads reads,
  ) => {
    for (final row in reads.pages)
      if (row is Map && row['slug'] is String)
        row['slug'] as String: Map<String, dynamic>.from(row),
  };

  /// [catalog] is what its blocks show of the catalog; null when they show
  /// nothing of it.
  factory PolicyPageModel.build({
    required PageContext page,
    required String slug,
    required PolicyPagesReads reads,
    HomePageReads? catalog,
  }) {
    final shell = page.shell;
    final theme = WebsiteThemeRoles.resolve(shell.setting);
    final rowsBySlug = _rowsBySlug(reads);
    final products = pageProducts(shell, catalog?.products ?? const []);
    // Read as the Flutter store reads them on load (`WebsiteService`): the
    // type's defaults under the saved values, legacy keys synchronized.
    List<Map<String, dynamic>> blocksOf(Map<String, dynamic>? row) =>
        normalizeWebsiteBlockRows([
          if (row?['website_blocks'] case final List<Object?> blocks)
            for (final block in blocks)
              if (block is Map) Map<String, dynamic>.from(block),
        ]);

    // A page links the others that a visitor can read: published (the read
    // returns no other) and with something to read.
    final navigation = [
      for (final candidate in publicPolicySlugs)
        if (hasMeaningfulPublicPolicyContent(blocksOf(rowsBySlug[candidate])))
          candidate,
    ];
    final row = rowsBySlug[slug];
    final rows = blocksOf(row);
    final words = PublicPolicyMeta.forSlug(slug, slug);
    final configuredTitle = (row?['title'] ?? '').toString().trim();
    final title = configuredTitle.isNotEmpty ? configuredTitle : words.title;
    final available = navigation.contains(slug);

    // Under the title, what the page's description says: none, nothing.
    final summary = (row?['meta_description'] ?? '').toString().trim();

    final storeName = shell.setting(
      'seo_business_name',
      shell.setting('store_name'),
    );
    final configuredSeoTitle = (row?['meta_title'] ?? '').toString().trim();
    final seoTitle = configuredSeoTitle.isNotEmpty
        ? configuredSeoTitle
        : storeName.isEmpty
        ? title
        : '$title | $storeName';
    // Flutter describes the page with all its blocks (static_policy_page
    // `_scheduleSeoUpdate`), visible or not on the current screen.
    final allWords = publicPolicyContentSummary(rows);
    final description = summary.isNotEmpty
        ? summary
        : allWords.isNotEmpty
        ? allWords
        : 'Esta página no tiene contenido público disponible en este momento.';
    final configuredImage = (row?['og_image_url'] ?? '').toString().trim();
    final canonicalUrl = '${page.storeUrl}/$slug';

    return PolicyPageModel._(
      page: page,
      meta: PageMeta(
        title: available
            ? seoTitle
            : '${words.title}${storeName.isEmpty ? '' : ' | $storeName'}',
        description: available
            ? description
            : 'Esta página no tiene contenido público disponible en este '
                  'momento.',
        canonicalUrl: canonicalUrl,
        indexable: available,
        imageUrl: configuredImage.isEmpty && slug == 'nosotros'
            ? shell.businessPhoto
            : configuredImage,
        structuredData: [
          if (available)
            buildPublicPageStructuredData(
              slug: slug,
              title: title,
              description: description,
              pageUrl: canonicalUrl,
              storeUrl: page.storeUrl,
              storeName: storeName,
            ),
        ],
        siteStyles: [siteStylesheet('blocks', theme)],
        styles: policyPageCss,
      ),
      slug: slug,
      available: available,
      title: title,
      summary: summary,
      navigation: navigation,
      blocks: available
          ? composeBlocks(
              rows: rows,
              bands: homeBands,
              sectionSpacing: theme.sectionSpacing,
              now: page.now,
              draft: page.showsHidden,
            )
          : const [],
      theme: theme,
      products: products,
      productLists: blockProductLists(catalog?.lists ?? const {}, products),
      prices: catalog?.prices ?? const {},
      sizes: catalog?.sizes ?? const {},
      thumbnails: PublicImageThumbnail.byUrl(catalog?.thumbnails ?? const []),
      scheduleChange: page.draft
          ? null
          : websiteBlocksNextScheduleChange(rows, page.now),
    );
  }

  /// When the page's blocks or slides next enter or leave the site by their
  /// dates (R-42): the page built now stops being right then.
  final DateTime? scheduleChange;

  final PageContext page;
  final PageMeta meta;
  final String slug;

  /// Published and with something to read; otherwise the page says it has
  /// no public content and answers 404.
  final bool available;
  final String title;
  final String summary;

  /// The information pages a visitor can read, in [publicPolicySlugs] order.
  final List<String> navigation;
  final List<ComposedBlock> blocks;
  final WebsiteThemeRoles theme;
  final Map<String, Product> products;

  /// Each list a block asks for, by [BlockProductList.key].
  final Map<String, List<Product>> productLists;

  /// Today's price of each product the page's words name the price of
  /// ([BlockRenderContext.prices]).
  final Map<String, double> prices;

  /// What each product a block offers by size fits, by id
  /// ([BlockRenderContext.sizes]).
  final Map<String, WebsiteProductSizes> sizes;
  final Map<String, PublicImageThumbnail> thumbnails;

  /// The block types this page has that the HTML storefront does not draw
  /// yet (`x-storefront-uncovered`).
  late final Set<String> uncoveredTypes = {
    for (final composed in blocks)
      if (!sharedBlockCovers(composed, pageCoveredBlockTypes))
        composed.block.blockType,
  };
}
