import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/modules/website/models/website_section_anchor.dart';

import '../../../shared/services/tenant_detection_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../models/website_catalog_presentation.dart';
import '../models/website_catalog_query.dart';
import '../models/website_destination.dart';
import 'website_editor_catalog.dart';

enum WebsiteDestinationHealth { ready, warning, broken }

enum WebsiteDestinationOwner {
  pages,
  catalogCategories,
  catalogProducts,
  navigation,
  advanced,
  none,
}

class WebsiteDestinationAuditItem {
  const WebsiteDestinationAuditItem({
    required this.href,
    required this.kind,
    required this.title,
    required this.health,
    required this.message,
    required this.owner,
    required this.usageCount,
    required this.pageNames,
    required this.sourceLabels,
    required this.navigationLocations,
  });

  final String href;
  final WebsiteDestinationKind kind;
  final String title;
  final WebsiteDestinationHealth health;
  final String message;
  final WebsiteDestinationOwner owner;
  final int usageCount;
  final List<String> pageNames;
  final List<String> sourceLabels;
  final List<String> navigationLocations;

  bool get needsAttention => health != WebsiteDestinationHealth.ready;
  bool get appearsInNavigation => navigationLocations.isNotEmpty;
}

class WebsiteDestinationAudit {
  const WebsiteDestinationAudit({required this.items});

  final List<WebsiteDestinationAuditItem> items;

  int get readyCount => items
      .where((item) => item.health == WebsiteDestinationHealth.ready)
      .length;
  int get warningCount => items
      .where((item) => item.health == WebsiteDestinationHealth.warning)
      .length;
  int get brokenCount => items
      .where((item) => item.health == WebsiteDestinationHealth.broken)
      .length;
}

/// How many products of each category a customer can buy now: its own, and
/// with those of the categories inside it.
///
/// The server counts them (`catalog_category_counts_v1`, what «Catálogo»
/// says too). They were counted here from the products, read whole: with
/// 1.863 of them only the first 1.000 came, so a category full of products
/// read as empty (2026-12-10).
class WebsiteCategoryProductCounts {
  WebsiteCategoryProductCounts._(this.rows);

  factory WebsiteCategoryProductCounts.fromRows(
    Iterable<Map<String, dynamic>> rows,
  ) =>
      WebsiteCategoryProductCounts._({
        for (final row in rows)
          if (_rowText(row['category_id']) case final id when id.isNotEmpty)
            id: row,
      });

  static Future<WebsiteCategoryProductCounts> read(
    SupabaseClient client,
    String tenantId,
  ) async {
    final rows = await client.rpc<dynamic>(
      'catalog_category_counts_v1',
      params: {'p_tenant_id': tenantId},
    );
    return WebsiteCategoryProductCounts.fromRows([
      for (final row in rows as List) Map<String, dynamic>.from(row as Map),
    ]);
  }

  /// The categories as the server answered them, by their id.
  final Map<String, Map<String, dynamic>> rows;

  int countFor(String categoryId, WebsiteCatalogCategoryScope scope) {
    final row = rows[categoryId];
    final count = switch (scope) {
      WebsiteCatalogCategoryScope.direct => row?['selling_direct'],
      WebsiteCatalogCategoryScope.subtree => row?['selling'],
    };
    return count is num ? count.toInt() : 0;
  }

  static String _rowText(dynamic value) => value?.toString().trim() ?? '';
}

/// Builds a read-only integrity view of every persisted CTA and navigation
/// destination. It never creates pages or menu entries implicitly.
class WebsiteDestinationAuditService {
  WebsiteDestinationAuditService({
    SupabaseClient? client,
    TenantService? tenantService,
  })  : _client = client ?? Supabase.instance.client,
        _tenantService = tenantService ?? TenantService();

  final SupabaseClient _client;
  final TenantService _tenantService;

  static const _linkKeys = {
    'ctalink',
    'buttonlink',
    'viewalllink',
    'mapurl',
    'instagram',
    'linkedin',
    'link',
    'href',
    'to',
  };

  Future<WebsiteDestinationAudit> load() async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null) {
      throw StateError('No se pudo determinar la tienda activa.');
    }

    final responses = await Future.wait<dynamic>([
      _client
          .from('website_pages')
          .select('id,slug,title,is_home,is_published,template')
          .eq('tenant_id', tenantId),
      _client
          .from('website_blocks')
          .select('id,page_id,block_type,block_data,is_visible')
          .eq('tenant_id', tenantId),
      _client
          .from('website_navigation')
          .select(
              'id,label,menu_location,link_type,link_value,is_visible,parent_id')
          .eq('tenant_id', tenantId),
      _client
          .from('website_settings')
          .select('key,value')
          .eq('tenant_id', tenantId)
          .inFilter('key', const [
        websiteCatalogPresentationsSettingKey,
        'store_url',
        'seo_canonical_url',
      ]),
      _client
          .from('tenants')
          .select('subdomain,custom_domain')
          .eq('id', tenantId)
          .limit(1),
      WebsiteCategoryProductCounts.read(_client, tenantId),
    ]);

    final pages = _maps(responses[0]);
    final blocks = _maps(responses[1]);
    final navigation = _maps(responses[2]);
    final websiteSettings = _maps(responses[3]);
    final tenantRows = _maps(responses[4]);
    final counts = responses[5] as WebsiteCategoryProductCounts;
    final categories = counts.rows.values.toList(growable: false);
    final tenant = tenantRows.firstOrNull ?? const <String, dynamic>{};
    final settingsByKey = <String, Map<String, dynamic>>{
      for (final row in websiteSettings)
        if (_text(row['key']).isNotEmpty) _text(row['key']): row,
    };
    final presentationRegistry = WebsiteCatalogPresentationRegistry.decode(
      settingsByKey[websiteCatalogPresentationsSettingKey]?['value']
          ?.toString(),
    );
    final storefrontOrigins = WebsiteDestination.resolveInternalOrigins(
      configuredUrls: [
        _text(settingsByKey['store_url']?['value']),
        _text(settingsByKey['seo_canonical_url']?['value']),
      ],
      ownedHosts: [
        _text(tenant['custom_domain']),
        if (_text(tenant['subdomain']).isNotEmpty)
          '${_text(tenant['subdomain'])}.bikeshop-erp.app',
        ...TenantDetectionService.knownHostsForTenant(tenantId),
      ],
    );

    final pageById = <String, Map<String, dynamic>>{
      for (final page in pages)
        if (_text(page['id']).isNotEmpty) _text(page['id']): page,
    };
    final pageBySlug = <String, Map<String, dynamic>>{
      for (final page in pages)
        if (_text(page['slug']).isNotEmpty) _text(page['slug']): page,
    };
    final categoryById = counts.rows;
    final categoryIdsBySlug = <String, Set<String>>{};
    for (final category in categories) {
      final categoryId = _text(category['category_id']);
      for (final slug in <String>{
        websiteCategorySlug(_text(category['name'])),
        websiteCategorySlug(_text(category['full_path'])),
      }) {
        if (slug.isEmpty) continue;
        categoryIdsBySlug.putIfAbsent(slug, () => <String>{}).add(categoryId);
      }
    }
    // What a link to a section of a page names.
    final sections = <String>{
      WebsiteSectionAnchor.top,
      for (final block in blocks)
        if (WebsiteSectionAnchor.of(block['id']) case final anchor?) anchor,
    };

    final usages = <String, _UsageBuilder>{};
    void addUsage({
      required String rawHref,
      required String source,
      String? pageName,
      String? navigationLocation,
      String? name,
    }) {
      final href = WebsiteDestination.normalizeHref(
        rawHref,
        internalOrigins: storefrontOrigins,
      );
      if (href.isEmpty) return;
      final builder = usages.putIfAbsent(href, () => _UsageBuilder(href));
      builder.usageCount += 1;
      builder.sourceLabels.add(source);
      if (pageName != null && pageName.isNotEmpty) {
        builder.pageNames.add(pageName);
      }
      if (navigationLocation != null && navigationLocation.isNotEmpty) {
        builder.navigationLocations.add(navigationLocation);
      }
      if (name != null && name.isNotEmpty) builder.name ??= name;
    }

    for (final block in blocks) {
      final page = pageById[_text(block['page_id'])];
      final pageName = page == null
          ? 'Página desconocida'
          : (_text(page['title']).isEmpty
              ? _text(page['slug'])
              : _text(page['title']));
      final blockType = _text(block['block_type']);
      final blockData = _decodeBlockData(block['block_data']);
      for (final link in extractLinks(blockData)) {
        addUsage(
          rawHref: link.href,
          source: blockType.isEmpty
              ? link.fieldPath
              : '$blockType · ${link.fieldPath}',
          pageName: pageName,
        );
      }
    }

    for (final nav in navigation) {
      if (_text(nav['link_type']) == 'action') continue;
      final href = _navigationHref(nav, pageById);
      if (href.isEmpty) continue;
      addUsage(
        rawHref: href,
        source: 'Menú · ${_text(nav['label'])}',
        navigationLocation: _menuLocationLabel(_text(nav['menu_location'])),
        name: _text(nav['label']),
      );
    }

    final destinations = <_UsageBuilder, WebsiteDestination>{
      for (final usage in usages.values)
        usage: WebsiteDestination.parse(
          usage.href,
          internalOrigins: storefrontOrigins,
        ),
    };
    // Only the products a link names: never the catalog.
    final catalog = WebsiteEditorCatalog(tenantId: tenantId, client: _client);
    final productByToken = <String, Map<String, dynamic>>{};
    await Future.wait([
      for (final token in {
        for (final destination in destinations.values)
          if (destination.kind == WebsiteDestinationKind.product)
            if (destination.reference case final token?) token,
      })
        catalog.byReference(token).then((product) {
          if (product != null) productByToken[token] = product;
        }),
    ]);
    final items = [
      for (final MapEntry(key: usage, value: destination)
          in destinations.entries)
        _resolveItem(
          destination: destination,
          usage: usage,
          pageBySlug: pageBySlug,
          categoryById: categoryById,
          categoryIdsBySlug: categoryIdsBySlug,
          presentationRegistry: presentationRegistry,
          productByToken: productByToken,
          categoryProductCounts: counts,
          sections: sections,
        ),
    ];

    items.sort((a, b) {
      final health = b.health.index.compareTo(a.health.index);
      if (health != 0) return health;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return WebsiteDestinationAudit(items: items);
  }

  static List<WebsiteExtractedLink> extractLinks(dynamic blockData) {
    final links = <WebsiteExtractedLink>[];

    void visit(dynamic value, String path) {
      if (value is Map) {
        for (final entry in value.entries) {
          final key = entry.key.toString();
          final nextPath = path.isEmpty ? key : '$path.$key';
          final nested = entry.value;
          if (_linkKeys.contains(key.toLowerCase()) && nested is String) {
            final href = nested.trim();
            if (href.isNotEmpty) {
              links.add(WebsiteExtractedLink(href: href, fieldPath: nextPath));
            }
          } else {
            visit(nested, nextPath);
          }
        }
      } else if (value is List) {
        for (var index = 0; index < value.length; index += 1) {
          visit(value[index], '$path[$index]');
        }
      }
    }

    visit(blockData, '');
    return links;
  }

  WebsiteDestinationAuditItem _resolveItem({
    required WebsiteDestination destination,
    required _UsageBuilder usage,
    required Map<String, Map<String, dynamic>> pageBySlug,
    required Map<String, Map<String, dynamic>> categoryById,
    required Map<String, Set<String>> categoryIdsBySlug,
    required WebsiteCatalogPresentationRegistry presentationRegistry,
    required Map<String, Map<String, dynamic>> productByToken,
    required WebsiteCategoryProductCounts categoryProductCounts,
    required Set<String> sections,
  }) {
    var title = destination.href;
    var health = WebsiteDestinationHealth.ready;
    var message = '';
    var owner = WebsiteDestinationOwner.none;

    switch (destination.kind) {
      case WebsiteDestinationKind.none:
        health = WebsiteDestinationHealth.broken;
        message = 'Sin destino';
        owner = WebsiteDestinationOwner.advanced;
        break;
      case WebsiteDestinationKind.system:
        title = WebsiteDestination.systemRoutes[destination.reference] ??
            destination.href;
        break;
      case WebsiteDestinationKind.page:
        owner = WebsiteDestinationOwner.pages;
        final page = pageBySlug[destination.reference];
        if (page == null) {
          health = WebsiteDestinationHealth.broken;
          message = 'La página ya no existe';
          title = destination.reference ?? destination.href;
        } else {
          title = _text(page['title']).isEmpty
              ? _text(page['slug'])
              : _text(page['title']);
          if (page['is_published'] != true) {
            health = WebsiteDestinationHealth.warning;
            message = 'Página oculta';
          }
        }
        break;
      case WebsiteDestinationKind.category:
        owner = WebsiteDestinationOwner.catalogCategories;
        var category = categoryById[destination.reference];
        if (category == null) {
          final resolution =
              presentationRegistry.resolveSlug(destination.reference ?? '');
          category = categoryById[resolution?.presentation.ownerId];
        }
        if (category == null) {
          final slug = websiteCategorySlug(destination.reference ?? '');
          final matches = categoryIdsBySlug[slug];
          if (matches != null && matches.length == 1) {
            category = categoryById[matches.single];
          }
        }
        if (category == null) {
          health = WebsiteDestinationHealth.broken;
          message = 'La categoría ya no existe';
          title = usage.name ?? destination.href;
        } else {
          title = _text(category['full_path']).isEmpty
              ? _text(category['name'])
              : _text(category['full_path']);
          final categoryId = _text(category['category_id']);
          final uri = Uri.tryParse(destination.href);
          final catalogQuery =
              uri == null ? null : WebsiteCatalogQuery.tryParse(uri);
          final scope = catalogQuery?.categoryScope;
          final count = scope == null
              ? 0
              : categoryProductCounts.countFor(categoryId, scope);
          if (catalogQuery == null) {
            health = WebsiteDestinationHealth.broken;
            message = 'Filtros que no existen';
          } else if (category['show_on_website'] != true) {
            health = WebsiteDestinationHealth.warning;
            message = 'Categoría oculta';
          } else if (count == 0 && uri?.path.startsWith('/servicios') != true) {
            health = WebsiteDestinationHealth.warning;
            message = 'Sin productos';
          }
        }
        break;
      case WebsiteDestinationKind.product:
        owner = WebsiteDestinationOwner.catalogProducts;
        final product = productByToken[destination.reference];
        if (product == null) {
          health = WebsiteDestinationHealth.broken;
          message = 'El producto ya no existe';
          title = usage.name ?? destination.href;
        } else {
          title = _text(product['name']).isEmpty
              ? _text(product['sku'])
              : _text(product['name']);
          if (!_isMarkedForWebsite(product)) {
            health = WebsiteDestinationHealth.warning;
            message = 'Producto sin publicar';
          }
        }
        break;
      case WebsiteDestinationKind.anchor:
        owner = WebsiteDestinationOwner.advanced;
        title = usage.name ?? '#${destination.reference ?? ''}';
        if (!sections.contains(destination.reference)) {
          health = WebsiteDestinationHealth.broken;
          message = 'La sección ya no existe';
        }
        break;
      case WebsiteDestinationKind.external:
        title = (destination.reference ?? destination.href)
            .replaceFirst(RegExp(r'^https?://(www\.)?'), '');
        break;
      case WebsiteDestinationKind.custom:
        title = usage.name ?? destination.href;
        final path = Uri.tryParse(destination.href)?.path;
        // The catalog with something chosen in it: a brand, some words.
        if (path != '/productos' && path != '/servicios') {
          owner = WebsiteDestinationOwner.advanced;
          health = WebsiteDestinationHealth.warning;
          message = 'Dirección desconocida';
        }
        break;
    }

    return WebsiteDestinationAuditItem(
      href: destination.href,
      kind: destination.kind,
      title: title,
      health: health,
      message: message,
      owner: owner,
      usageCount: usage.usageCount,
      pageNames: usage.pageNames.toList()..sort(),
      sourceLabels: usage.sourceLabels.toList()..sort(),
      navigationLocations: usage.navigationLocations.toList()..sort(),
    );
  }

  static dynamic _decodeBlockData(dynamic raw) {
    if (raw is Map || raw is List) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        return jsonDecode(raw);
      } catch (_) {
        return const <String, dynamic>{};
      }
    }
    return const <String, dynamic>{};
  }

  static String _navigationHref(
    Map<String, dynamic> nav,
    Map<String, Map<String, dynamic>> pageById,
  ) {
    final type = _text(nav['link_type']);
    final value = _text(nav['link_value']);
    if (value.isEmpty) return '';
    if (type == 'category' && !value.startsWith('/')) {
      return '/productos?category=$value';
    }
    if (type == 'brand') return '/productos?brand=$value';
    if (type == 'anchor') {
      return value.startsWith('#') ? value : '#$value';
    }
    if (type == 'page' && pageById.containsKey(value)) {
      final page = pageById[value]!;
      return WebsiteDestination.routeForPage(
        slug: _text(page['slug']),
        isHome: page['is_home'] == true,
        template: page['template']?.toString(),
      );
    }
    return value;
  }

  static List<Map<String, dynamic>> _maps(dynamic response) {
    return (response as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  static bool _isMarkedForWebsite(Map<String, dynamic> product) {
    return product['is_active'] == true &&
        product['is_published'] == true &&
        product['show_on_website'] == true;
  }

  static String _text(dynamic value) => value?.toString().trim() ?? '';

  static String _menuLocationLabel(String raw) {
    return switch (raw) {
      'footer' => 'Pie de página',
      _ => 'Menú',
    };
  }
}

class WebsiteExtractedLink {
  const WebsiteExtractedLink({required this.href, required this.fieldPath});

  final String href;
  final String fieldPath;
}

class _UsageBuilder {
  _UsageBuilder(this.href);

  final String href;

  /// What the menu calls it.
  String? name;
  int usageCount = 0;
  final Set<String> pageNames = {};
  final Set<String> sourceLabels = {};
  final Set<String> navigationLocations = {};
}
