import 'package:vinabike_public_core/modules/website/models/website_block_normalization.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/modules/website/models/website_schedule.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';
import 'package:vinabike_public_core/public_store/seo/public_page_structured_data.dart';
import 'package:vinabike_public_core/public_store/seo/storefront_seo_route.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'block_composition.dart';
import 'block_product_picks.dart';
import 'guide_page.dart';
import 'home_page_model.dart';
import 'page_heading.dart';
import 'public_reads.dart';
import 'shared_files.dart';
import 'site_layout.dart';
import 'website_blocks_view.dart';
import 'website_carousel_view.dart';
import 'website_page_css.dart';

/// A page the editor creates (`/pagina/<slug>`), as Flutter's
/// `DynamicWebsitePage` composes it: its blocks at the window's width, as
/// the home, under the header. The header floats over the home's first
/// block and over the carousels a guide opens with ([openingCount]); on
/// every other page it is painted, above the page.
class EditorPageModel {
  EditorPageModel._({
    required this.page,
    required this.draft,
    required this.meta,
    required this.heading,
    required this.title,
    required this.lead,
    required this.blocks,
    required this.theme,
    required this.products,
    required this.productLists,
    required this.prices,
    required this.sizes,
    required this.brandRows,
    required this.thumbnails,
    this.guide,
    this.openingCount = 0,
    this.scheduleChange,
  });

  /// [guides] are the published guides (`PublicReads.guides`) and
  /// [guidesIndexPage] the editor page of their index: a guide's page
  /// (`isWebsiteGuidePageRow`) draws its trail and the other guides with
  /// them.
  factory EditorPageModel.build({
    required PageContext page,
    required String slug,
    required HomePageReads reads,
    bool draft = false,
    List<Map<String, dynamic>> guides = const [],
    Map<String, dynamic>? guidesIndexPage,
  }) {
    final row = reads.page!;
    final shell = page.shell;
    final theme = WebsiteThemeRoles.resolve(shell.setting);
    final rows = normalizeWebsiteBlockRows([
      if (row['website_blocks'] case final List<Object?> blocks)
        for (final block in blocks)
          if (block is Map) Map<String, dynamic>.from(block),
    ]);
    final products = pageProducts(shell, reads.products);

    // `_scheduleSeoUpdate`: the page's SEO title, or its title (the slug's
    // words without one) and the store's name; its description, the
    // store's, or the title.
    String text(String key) => (row[key] ?? '').toString().trim();
    final storeName = shell.setting(
      'seo_business_name',
      shell.setting('store_name'),
    );
    final configuredTitle = text('meta_title');
    final pageTitle = text('title');
    final effectiveTitle = pageTitle.isNotEmpty
        ? pageTitle
        : slug
              .replaceAll(RegExp(r'[-_]+'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
    final title = configuredTitle.isNotEmpty
        ? configuredTitle
        : storeName.isEmpty
        ? effectiveTitle
        : '$effectiveTitle | $storeName';
    final configuredDescription = text('meta_description');
    final storeDescription = shell.setting(
      'seo_meta_description',
      shell.setting('meta_description', shell.storeDescription),
    );
    final description = configuredDescription.isNotEmpty
        ? configuredDescription
        : storeDescription.isNotEmpty
        ? storeDescription
        : effectiveTitle;
    final configuredImage = text('og_image_url');

    // Indexed only with something a visitor can read (the same rule as the
    // information pages), at the path Flutter names.
    final contact = PublicWebsiteContactFacts(
      phone: shell.setting(
        'seo_phone',
        shell.setting('contact_phone', shell.setting('business_phone')),
      ),
      email: shell.setting('seo_email', shell.setting('contact_email')),
      address: <String>{
        shell.setting('seo_address_street', shell.setting('contact_address')),
        shell.setting(
          'seo_address_city',
          shell.setting('seo_address_locality'),
        ),
        shell.setting('seo_address_region'),
        shell.setting('seo_address_postal'),
        shell.setting('seo_address_country'),
      }.where((part) => part.isNotEmpty).join(', '),
    );
    final isGuide = isWebsiteGuidePageRow(row);
    final heading = WebsitePageHeading.of({...row, 'slug': slug});
    final isContact = heading == WebsitePageHeading.contact;
    final route = projectStorefrontSeoRoute(
      Uri(
        path: isGuide
            ? websiteGuidePath(slug)
            : isContact
            ? '/$websiteContactSlug'
            : '/pagina/$slug',
      ),
      isErpMounted: false,
      hasEligibleContent: hasMeaningfulPublicWebsitePageContent(
        rows,
        isContactPage: isContact,
        contactFacts: contact,
      ),
    );

    final canonicalUrl = '${page.storeUrl}${route.canonicalPath}';
    final imageUrl = configuredImage.isEmpty && isContact
        ? shell.businessPhoto
        : configuredImage;
    final indexTitle = guidesIndexTitle(guidesIndexPage);
    final guide = !isGuide
        ? null
        : GuideChrome(
            indexTitle: indexTitle,
            title: effectiveTitle,
            published: websiteGuidePublishedAt(row),
            updated: websiteGuideUpdatedAt(row),
            minutes: websiteGuideReadingMinutes(
              publicWebsitePageWordCount(rows),
            ),
            related: [
              for (final other in websiteGuidesToReadNext(
                guides,
                slug: slug,
                blocks: rows,
              ).take(3))
                GuideCard.of(other),
            ],
          );

    final blocks = composeBlocks(
      rows: rows,
      bands: homeBands,
      sectionSpacing: theme.sectionSpacing,
      now: page.now,
      draft: page.showsHidden,
    );
    // A guide that starts with carousels opens with them, under the header
    // that floats where a visitor sees one.
    final openingCount = isGuide ? guideOpeningCount(blocks) : 0;
    final opening = blocks.take(openingCount).toList();
    final floating = guideOpeningBands(opening, homeBands);
    String? mediaOf(List<WidthBand> bands) => bands.length == homeBands.length
        ? null
        : bands.map((band) => band.mediaQuery).join(',');
    // The picture a visit opens on, fetched ahead where it is drawn.
    final lead = opening
        .where((composed) => composed.hidden == null)
        .firstOrNull;
    final leadImage = lead == null
        ? null
        : carouselFirstImage(lead.data, lead.viewport);

    return EditorPageModel._(
      draft: draft,
      page: page,
      heading: heading,
      title: effectiveTitle,
      lead: configuredDescription,
      guide: guide,
      openingCount: openingCount,
      meta: PageMeta(
        title: title,
        description: description,
        canonicalUrl: canonicalUrl,
        indexable: route.isIndexable,
        ogType: isGuide ? 'article' : 'website',
        imageUrl: imageUrl,
        structuredData: [
          if (guide != null)
            buildPublicGuideStructuredData(
              storeUrl: page.storeUrl,
              storeName: storeName,
              guideUrl: canonicalUrl,
              title: guide.title,
              description: description,
              indexTitle: indexTitle,
              publishedAt: guide.published,
              updatedAt: guide.updated,
              imageUrl: imageUrl.isEmpty ? shell.shareImage : imageUrl,
            )
          else if (isContact)
            buildPublicPageStructuredData(
              slug: slug,
              title: effectiveTitle,
              description: description,
              pageUrl: canonicalUrl,
              storeUrl: page.storeUrl,
              storeName: storeName,
            ),
        ],
        siteStyles: [siteStylesheet('blocks', theme)],
        styles:
            '${editorPageEmptyCss(theme)}'
            '${isGuide ? '\n${guidePageCss(theme)}\n${guideLeadCss(homeBands)}' : ''}'
            '${isContact ? pageHeaderCss : ''}',
        overlayHeader: floating.isNotEmpty,
        overlayHeaderMedia: mediaOf(floating),
        preloadImage: leadImage == null
            ? null
            : (src: leadImage, srcset: null, sizes: null),
        preloadImageMedia: lead == null
            ? null
            : mediaOf([
                for (final band in homeBands)
                  if (lead.bands?.contains(band.index) ?? true) band,
              ]),
      ),
      blocks: blocks,
      theme: theme,
      products: products,
      productLists: blockProductLists(reads.lists, products),
      prices: reads.prices,
      sizes: reads.sizes,
      brandRows: reads.brandRows,
      thumbnails: reads.thumbnails,
      scheduleChange: draft
          ? null
          : websiteBlocksNextScheduleChange(rows, page.now),
    );
  }

  final PageContext page;

  /// When the page's blocks or slides next enter or leave the site by their
  /// dates (R-42): the page built now stops being right then.
  final DateTime? scheduleChange;

  /// The heading the page draws around its blocks, with its [title] and
  /// its [lead]; null on a page of blocks alone.
  final WebsitePageHeading? heading;
  final String title;
  final String lead;

  /// What a guide's page draws around its blocks; null on any other page.
  final GuideChrome? guide;

  /// How many of [blocks], from the first, a guide draws above its title
  /// ([guideOpeningCount]); 0 on any other page.
  final int openingCount;

  /// The editor's draft ([editorDraftResponse]): each block names its id and
  /// a block the HTML does not draw yet says so in its place.
  final bool draft;
  final PageMeta meta;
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
  final List<Object?> brandRows;
  final List<Object?> thumbnails;

  /// The block types the HTML storefront does not draw yet: the page stays
  /// in Flutter while it has any.
  late final Set<String> uncoveredTypes = {
    for (final composed in blocks)
      if (!sharedBlockCovers(composed, pageCoveredBlockTypes))
        composed.block.blockType,
  };
}
