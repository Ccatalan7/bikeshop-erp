import 'dart:convert';

import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_destination.dart';
import 'package:vinabike_public_core/modules/website/models/website_font_registry.dart';
import 'package:vinabike_public_core/modules/website/models/website_menu_brands.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_models.dart';
import 'package:vinabike_public_core/modules/website/models/website_seo_settings_aliases.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_color_value.dart';
import 'package:vinabike_public_core/public_store/models/public_category_route.dart';
import 'package:vinabike_public_core/public_store/models/public_checkout_capabilities.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_payment_claims.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';
import 'package:vinabike_public_core/public_store/services/public_category_publication.dart';
import 'package:vinabike_public_core/public_store/services/public_page_publication.dart';

/// What every page shares, read by `get_public_storefront_shell_v1` and
/// `get_public_checkout_capabilities`: public settings, menus, published
/// pages, active categories, shipping tiers and the payment methods the store
/// can confirm.
class StorefrontShell {
  StorefrontShell._({
    required this.settings,
    required this.navigation,
    required this.pagesById,
    required this.categories,
    required this.shippingTiers,
    required this.paymentClaims,
    required this.menuBrands,
    required this.photoCopies,
  });

  factory StorefrontShell.fromJson(
    Map<String, dynamic> json, {
    Object? checkoutCapabilities,
  }) {
    final rawSettings = json['settings'];
    return StorefrontShell._(
      settings: {
        if (rawSettings is Map)
          for (final entry in rawSettings.entries)
            entry.key.toString(): switch (entry.value) {
              null => '',
              final String text => text,
              final other => jsonEncode(other),
            },
      },
      navigation: [
        for (final row in rowsOf(json['navigation']))
          WebsiteNavigation.fromJson(row),
      ]..sort((a, b) => a.orderIndex.compareTo(b.orderIndex)),
      pagesById: {
        for (final row in rowsOf(json['pages']))
          // The read returns only published pages, without the column.
          row['id'].toString(): WebsitePage.fromJson({
            ...row,
            'is_published': true,
          }),
      },
      categories: {
        for (final row in rowsOf(json['categories'])) row['id'].toString(): row,
      },
      shippingTiers: rowsOf(json['shipping_tiers']),
      paymentClaims: _paymentClaims(checkoutCapabilities),
      menuBrands: WebsiteMenuBrand.mapOf(json['brands']),
      photoCopies: {
        for (final MapEntry(:key, :value) in PublicImageThumbnail.byUrl(
          rowsOf(json[photoCopiesKey]),
        ).entries)
          if (value.faithful) key: value,
      },
    );
  }

  /// Where the reads leave the records of [photoCopies] in the shell's JSON.
  static const photoCopiesKey = 'photo_copies';

  final Map<String, String> settings;
  final List<WebsiteNavigation> navigation;
  final Map<String, WebsitePage> pagesById;
  final Map<String, Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> shippingTiers;

  /// The brands the menus name, with their logos (20261121230000), by id.
  final Map<String, WebsiteMenuBrand> menuBrands;

  /// The smaller copies of the photos the site itself shows (its blocks',
  /// its menus', the shop's Instagram), by photo: `photoSources` gives an
  /// image the one it needs. Only those that look the same on any ground
  /// ([PublicImageThumbnail.faithful]).
  final Map<String, PublicImageThumbnail> photoCopies;

  /// The methods the footer may name, from the server's own confirmation,
  /// as the Flutter footer decides them (`resolvePublicPaymentClaims`).
  final List<PublicCheckoutPaymentCode> paymentClaims;

  /// Whether the footer names them: the footer panel's «Mostrar los medios
  /// de pago».
  bool get footerPaymentMethods =>
      footerShowsPaymentMethods(settings[kFooterPaymentMethodsSettingKey]);

  late final WebsiteCatalogPresentationRegistry presentations =
      WebsiteCatalogPresentationRegistry.decode(
        settings[websiteCatalogPresentationsSettingKey],
      );

  /// Which categories are public destinations: the flag, as the Flutter
  /// store's menus and catalog decide it.
  late final PublicCategoryPublication publication =
      PublicCategoryPublication.resolve(
        categories: [
          for (final row in categories.values)
            PublicCategoryDescriptor(
              id: row['id'].toString(),
              name: (row['name'] ?? '').toString(),
              fullPath: (row['full_path'] ?? '').toString(),
              showOnWebsite: row['show_on_website'] == true,
            ),
        ],
        navigation: navigation,
        presentationRegistry: presentations,
      );

  /// Which editor pages a link may lead to: a link to an unpublished policy
  /// or CMS page is hidden, as in the Flutter menus and footer.
  late final PublicPagePublication pagePublication =
      PublicPagePublication.resolve(
        pages: pagesById.values,
        isAuthoritative: true,
      );

  String setting(String key, [String fallback = '']) {
    final value = settings[key]?.trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  /// The store's name as the Flutter layout shows it.
  String get storeName =>
      setting('seo_business_name', setting('store_name', 'Tienda'));

  String get storeDescription => setting('store_description');

  /// The photo of the business («Foto al compartir» in the editor's
  /// settings): the one of the pages about it (the home, contact, the
  /// workshop's services, «Nosotros»). Empty while that setting holds the
  /// logo, which stands for no page.
  String get businessPhoto {
    final photo = setting('seo_og_image');
    return isStorefrontLogoFile(photo) ? '' : photo;
  }

  /// What a shared link shows of a page without a photo of its own: the
  /// business's, or its logo.
  String get shareImage => setting('seo_og_image', setting('logo_url'));

  /// `site_published` = false shows a holding page to visitors, as Flutter.
  bool get sitePublished => setting('site_published', 'true') == 'true';

  String get headingFont =>
      WebsiteFontRegistry.resolveHeadingFont(settings['theme_heading_font']);
  String get bodyFont =>
      WebsiteFontRegistry.resolveBodyFont(settings['theme_body_font']);

  String get primaryColor => _hex(settings['theme_primary_color'], '#123f68');
  String get accentColor => _hex(settings['theme_accent_color'], '#ff7000');

  /// The Google Analytics tag configured in the editor, when valid.
  String? get googleAnalyticsId {
    final id = setting('seo_ga_id');
    return RegExp(r'^G-[A-Z0-9]+$').hasMatch(id) ? id : null;
  }

  /// WhatsApp digits for `wa.me`, from the editor's contact number.
  String get whatsappDigits =>
      setting('whatsapp').replaceAll(RegExp(r'[^0-9]'), '');

  /// The shop's address as a customer reads it to come: the street, the
  /// local and the city, without the country they are already in («Alvarez
  /// 32, Local 17, Viña del Mar, Chile» reads «Alvarez 32, Local 17, Viña
  /// del Mar»). Without a contact address, the pickup promise's detail.
  String get localAddress {
    final parts = setting('contact_address', setting('pickup_promise_detail'))
        .split(RegExp(r'[\n,]'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    while (parts.isNotEmpty && parts.last.toLowerCase() == 'chile') {
      parts.removeLast();
    }
    return parts.join(', ');
  }

  /// The shop on Google Maps: the link the editor keeps, or a search for
  /// the store's name and address when there is something real to search
  /// for. The contact page and the product page's «Tienda física» open the
  /// same place.
  String get mapsUrl {
    final configured = const [
      'seo_google_maps_url',
      'business_google_maps_url',
      'google_maps_url',
    ].map(setting).firstWhere((url) => url.isNotEmpty, orElse: () => '');
    if (configured.isNotEmpty) return configured;
    final query = [
      setting('store_name'),
      setting('contact_address').replaceAll('\n', ' '),
    ].map((value) => value.trim()).where((value) => value.isNotEmpty).join(' ');
    return query.isEmpty
        ? ''
        : 'https://www.google.com/maps/search/?api=1&query='
              '${Uri.encodeComponent(query)}';
  }

  /// The store's own origin for canonical URLs and structured data: the
  /// editor's `store_url`, normalized like the Flutter page and the snapshot
  /// generator do, or the service's configured origin when it is not set.
  String storeOrigin(String fallback) {
    final configured = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      settings['store_url'] ?? '',
    );
    return (configured.isNotEmpty ? configured : fallback).replaceAll(
      RegExp(r'/+$'),
      '',
    );
  }

  /// The host GA4 measures: the store origin's, without `www.`.
  String canonicalHost(String fallbackOrigin) {
    final host = Uri.tryParse(storeOrigin(fallbackOrigin))?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// The presentation the editor's «Catálogo web» gives a category, or the
  /// shared design with the slug of its name.
  WebsiteCatalogPresentation presentationFor(String id) =>
      presentations.forCategory(id) ??
      WebsiteCatalogPresentation.fallback(
        categoryId: id,
        categoryName: (categories[id]?['name'] ?? '').toString(),
      );

  /// The public path of a category.
  String categoryPath(String id, {bool services = false}) =>
      publicCategoryPath(presentation: presentationFor(id), services: services);

  bool isPublishedCategory(String id) => publication.isPublished(id);

  String categoryName(String id) => (categories[id]?['name'] ?? '').toString();

  String? parentOf(String id) {
    final parent = (categories[id]?['parent_id'] ?? '').toString();
    return parent.isEmpty ? null : parent;
  }

  /// Direct children in the Flutter catalog's order: `sort_order`, then name.
  List<String> childrenOfCategory(String? id) {
    final children = [
      for (final row in categories.values)
        if ((row['parent_id'] ?? '').toString() == (id ?? ''))
          row['id'].toString(),
    ]..sort(compareCategories);
    return children;
  }

  int compareCategories(String a, String b) {
    final byOrder = _sortOrder(a).compareTo(_sortOrder(b));
    return byOrder != 0 ? byOrder : categoryName(a).compareTo(categoryName(b));
  }

  int _sortOrder(String id) {
    final value = categories[id]?['sort_order'];
    return value is num ? value.toInt() : 0;
  }

  /// The category and every category below it: the catalog's default scope.
  List<String> subtreeOf(String id) {
    final result = <String>[];
    final pending = [id];
    final seen = <String>{};
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!seen.add(current)) continue;
      result.add(current);
      pending.addAll(childrenOfCategory(current));
    }
    return result;
  }

  /// The published category `/productos/categoria/<value>` (or an old
  /// `?category=<value>`) opens, with the Flutter catalog's rule
  /// (`resolvePublishedCategoryRouteValue`); [alias] when the value is an old
  /// slug the category kept.
  ({String id, bool alias})? resolveCategorySlug(String value) {
    final id = resolvePublishedCategoryRouteValue(
      value,
      presentations: presentations,
      categories: [
        for (final entry in categories.entries)
          (
            id: entry.key,
            name: (entry.value['name'] ?? '').toString(),
            fullPath: (entry.value['full_path'] ?? '').toString(),
            isPublished: isPublishedCategory(entry.key),
          ),
      ],
    );
    if (id == null) return null;
    return (
      id: id,
      alias: presentations.resolveSlug(value)?.matchedAlias == true,
    );
  }

  /// Menu items as the Flutter store draws them: a phone shows only
  /// `show_on_mobile`, a desktop only `show_on_desktop`, so an item hidden on
  /// both is never drawn. The view turns the rest into responsive classes.
  List<WebsiteNavigation> topLevel(MenuLocation location) => [
    for (final item in navigation)
      if (item.menuLocation == location &&
          item.parentId == null &&
          _shownSomewhere(item))
        item,
  ];

  /// The menu as Flutter's header gets it for phones or desktops: the
  /// authored rows nested by parent in their order, unpublished editor pages
  /// dropped (`PublicPagePublication.forAllAudiences`), then the shared
  /// category projection (`PublicCategoryNavigationProjection`), which keeps
  /// a published category, strips an unpublished one to a group of the first
  /// two levels and promotes the public children of a deeper one.
  List<WebsiteNavigation> menuFor(
    MenuLocation location, {
    required bool mobile,
    required String storeUrl,
  }) {
    List<WebsiteNavigation> level(String? parent) {
      final rows = [
        for (final item in navigation)
          if (item.menuLocation == location && item.parentId == parent) item,
      ]..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
      return [
        for (final item in rows)
          item.copyWith(
            children: level(item.id),
            // A page link carries its page, as Flutter's tree does; without
            // it the page projection takes it for an unresolved link.
            linkedPage: item.linkType == NavLinkType.page
                ? pagesById[item.linkValue?.trim() ?? '']
                : null,
          ),
      ];
    }

    final origin = Uri.tryParse(storeUrl);
    final projection = PublicCategoryNavigationProjection(
      publication,
      internalOrigins: [if (origin != null && origin.hasScheme) origin],
    );
    final tree = pagePublication.forAllAudiences(level(null));
    return mobile ? projection.forMobile(tree) : projection.forDesktop(tree);
  }

  List<WebsiteNavigation> childrenOf(WebsiteNavigation parent) => [
    for (final item in navigation)
      if (item.parentId == parent.id && _shownSomewhere(item)) item,
  ];

  static bool _shownSomewhere(WebsiteNavigation item) =>
      item.isVisible && (item.showOnDesktop || item.showOnMobile);

  /// Where a menu item leads, through the same models the Flutter store uses
  /// (`WebsiteNavigation.href`, `WebsitePage.fullPath`,
  /// `WebsiteDestination.parse`). A category link becomes its clean public
  /// path; any other filter in the link is kept. `null` hides the item: an
  /// action, a page that is not published, or a category that is not.
  String? hrefFor(WebsiteNavigation item) {
    var resolved = item;
    if (item.linkType == NavLinkType.page) {
      final value = item.linkValue?.trim() ?? '';
      final page = pagesById[value];
      if (page != null) {
        resolved = item.copyWith(linkedPage: page);
      } else if (_uuid.hasMatch(value)) {
        return null;
      }
    }
    if (!publication.allowsNavigationDestination(resolved) ||
        !pagePublication.canNavigate(resolved)) {
      return null;
    }
    final raw = resolved.href;
    if (raw == null) return null;
    final destination = WebsiteDestination.parse(raw);
    switch (destination.kind) {
      case WebsiteDestinationKind.none:
        return null;
      case WebsiteDestinationKind.category:
        return categoryHref(destination) ?? destination.href;
      default:
        return publicPath(destination.href);
    }
  }

  /// A link to a published category by id (`/productos?category=<id>`) as
  /// the category's clean path, with any other filter kept, so the visitor
  /// and Google follow no redirect; `null` when [destination] is not one.
  String? categoryHref(WebsiteDestination destination) {
    if (destination.kind != WebsiteDestinationKind.category) return null;
    final id = destination.reference ?? '';
    if (!categories.containsKey(id)) return null;
    final uri = Uri.parse(destination.href);
    final rest = Map<String, String>.of(uri.queryParameters)
      ..remove('category');
    final path = categoryPath(id, services: uri.path.startsWith('/servicios'));
    return rest.isEmpty
        ? path
        : Uri(path: path, queryParameters: rest).toString();
  }

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Whether a block's link may be shown to a visitor: not to an editor
  /// page or a category that is not public, as `PublicStoreLayout
  /// .isHrefPubliclyEligible` decides for Flutter's blocks.
  bool allowsHref(String href, {required String storeUrl}) {
    final origin = Uri.tryParse(storeUrl);
    return pagePublication.allowsHref(href) &&
        publication.allowsHref(
          href,
          internalOrigins: [if (origin != null && origin.hasScheme) origin],
        );
  }

  /// `/tienda/...` is the ERP's mounted copy of the store; a public link
  /// never leads there.
  static String publicPath(String href) {
    if (href == '/tienda') return '/';
    if (href.startsWith('/tienda/') || href.startsWith('/tienda?')) {
      return href.substring('/tienda'.length);
    }
    return href;
  }

  static List<PublicCheckoutPaymentCode> _paymentClaims(Object? raw) {
    if (raw == null) return const [];
    try {
      return resolvePublicPaymentClaims(
        PublicCheckoutCapabilities.fromRpc(raw),
      );
    } on FormatException {
      // Unknown is not an answer: the footer names no method.
      return const [];
    }
  }
}

List<Map<String, dynamic>> rowsOf(Object? value) => [
  if (value is List)
    for (final row in value)
      if (row is Map) Map<String, dynamic>.from(row),
];

String? textOf(Object? value) {
  final text = (value ?? '').toString().trim();
  return text.isEmpty ? null : text;
}

String _hex(String? raw, String fallback) {
  final argb = parseWebsiteThemeColorValue(raw ?? '');
  if (argb == null) return fallback;
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}
