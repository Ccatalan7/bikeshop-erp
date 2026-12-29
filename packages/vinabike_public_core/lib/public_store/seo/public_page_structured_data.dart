/// The schema.org node of one of the store's own pages: `AboutPage` for
/// `/nosotros`, `ContactPage` for `/contacto` and `WebPage` for the rest,
/// part of the store's `WebSite`.
Map<String, dynamic> buildPublicPageStructuredData({
  required String slug,
  required String title,
  required String description,
  required String pageUrl,
  required String storeUrl,
  required String storeName,
}) {
  return {
    '@context': 'https://schema.org',
    '@type': switch (slug) {
      'contacto' => 'ContactPage',
      'nosotros' => 'AboutPage',
      _ => 'WebPage',
    },
    'name': title,
    'description': description,
    'url': pageUrl,
    'isPartOf': {'@type': 'WebSite', 'name': storeName, 'url': storeUrl},
  };
}

/// [nodes], the structured data of the page at [pageUrl], naming the photo
/// that stands for it: `primaryImageOfPage`, the one Google asks a page to
/// prefer for its result (Google Search Central, «Google Images SEO best
/// practices», read on 2026-12-28).
///
/// The page's own node says it when it has one (`CollectionPage`,
/// `ContactPage`…); a page without it, a product's, gets a `WebPage` that
/// does. [photoUrl] is a photo of what the page is about, never the logo:
/// without one nothing is said and Google chooses among the page's.
List<Map<String, dynamic>> withPublicPagePhoto(
  List<Map<String, dynamic>> nodes, {
  required String pageUrl,
  required String pageName,
  required String photoUrl,
}) {
  final photo = photoUrl.trim();
  if (photo.isEmpty) return nodes;

  var said = false;
  Map<String, dynamic> saying(Map<String, dynamic> node) {
    final type = node['@type'];
    if (said ||
        type is! String ||
        !type.endsWith('Page') ||
        node['url'] != pageUrl) {
      return node;
    }
    said = true;
    return {...node, 'primaryImageOfPage': photo};
  }

  final page = [
    for (final node in nodes)
      if (node['@graph'] case final List<Object?> graph)
        {
          ...node,
          '@graph': [
            for (final item in graph)
              item is Map<String, dynamic> ? saying(item) : item,
          ],
        }
      else
        saying(node),
  ];
  if (said) return page;
  return [
    ...nodes,
    {
      '@context': 'https://schema.org',
      '@type': 'WebPage',
      'url': pageUrl,
      'name': pageName,
      'primaryImageOfPage': photo,
    },
  ];
}
