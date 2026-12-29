import 'dart:convert';

import '../models/public_commerce_product_projection.dart';
import '../models/public_product_model.dart';
import '../models/public_product_spec_sheet.dart';
import '../models/public_size_guide.dart';
import '../models/storefront_logo_source.dart';

/// One step of the trail a product page shows above its title.
class PublicStructuredDataCrumb {
  const PublicStructuredDataCrumb(this.name, this.url);

  final String name;

  /// Absolute URL on the store's own origin.
  final String url;
}

/// The Product structured data of a public product page.
///
/// One builder for the two places that declare it: the deploy-time snapshot
/// (`scripts/generate_product_seo_snapshots.dart`) and the page itself once
/// Flutter runs, which replaces the snapshot's script by its id. Until
/// 2026-10-04 each kept its own map: the page dropped the snapshot's
/// breadcrumbs when it took over, and neither declared the technical sheet
/// the customer reads next to the price.
///
/// Everything comes from [commerce] (the shared public projection) and from
/// the published sheet; nothing is derived from a title or a SKU. Returns
/// null without an image, as Google requires one for a product result.
Map<String, dynamic>? buildPublicProductStructuredData({
  required PublicCommerceProductProjection commerce,
  required String productUrl,
  required String storeUrl,
  required String storeName,
  List<PublicStructuredDataCrumb> categoryTrail = const [],
  PublicProductSpecSheet? specSheet,
  String model = '',
}) {
  if (commerce.imageUrls.isEmpty) return null;

  final title = _clean(commerce.title);
  final description = _clean(commerce.description);
  final cleanModel = _clean(model);
  final properties = <Map<String, dynamic>>[
    for (final group in specSheet?.groups ?? const <PublicSpecGroup>[])
      if (group.title != PublicProductSpecSheet.identityTitle)
        for (final item in group.items)
          if (_clean(item.label).isNotEmpty && _clean(item.value).isNotEmpty)
            {
              '@type': 'PropertyValue',
              'name': _clean(item.label),
              'value': _clean(item.value),
            },
  ];

  final product = <String, dynamic>{
    '@type': 'Product',
    'name': title,
    if (description.isNotEmpty) 'description': description,
    'url': productUrl,
    'image': commerce.imageUrls,
    if (commerce.sku.isNotEmpty) 'sku': commerce.sku,
    if (commerce.gtin.isNotEmpty) 'gtin': commerce.gtin,
    if (commerce.mpn.isNotEmpty) 'mpn': commerce.mpn,
    if (cleanModel.isNotEmpty) 'model': cleanModel,
    if (commerce.brand.isNotEmpty)
      'brand': {'@type': 'Brand', 'name': commerce.brand},
    if (commerce.categoryPath.isNotEmpty) 'category': commerce.categoryPath,
    if (properties.isNotEmpty) 'additionalProperty': properties,
    'offers': {
      '@type': 'Offer',
      'url': productUrl,
      'priceCurrency': commerce.currency,
      if (commerce.price > 0) 'price': commerce.formattedPrice,
      // Sold on order, a back order rather than out of stock (2026-11-03).
      'availability': commerce.schemaAvailability,
      'itemCondition': 'https://schema.org/NewCondition',
      'seller': {'@type': 'Organization', 'name': storeName},
    },
  };

  final crumbs = <PublicStructuredDataCrumb>[
    PublicStructuredDataCrumb('Inicio', storeUrl),
    PublicStructuredDataCrumb('Productos', '$storeUrl/productos'),
    ...categoryTrail.where((crumb) => _clean(crumb.name).isNotEmpty),
    PublicStructuredDataCrumb(title, productUrl),
  ];

  return {
    '@context': 'https://schema.org',
    '@graph': [
      product,
      {
        '@type': 'BreadcrumbList',
        'itemListElement': [
          for (var i = 0; i < crumbs.length; i++)
            {
              '@type': 'ListItem',
              'position': i + 1,
              'name': _clean(crumbs[i].name),
              'item': crumbs[i].url,
            },
        ],
      },
    ],
  };
}

/// The Service structured data of a workshop service's page.
///
/// A service is done in the workshop, not shipped: until 2026-10-08 its page
/// declared a `Product` with a stock offer, as if «Mantención Básica» were an
/// item to send. The node names the store's business (`#negocio`, which
/// every page declares) as the provider, and the trail goes through
/// `/servicios`, where the service is listed.
///
/// Its image is a photo: its own, or [businessPhoto] when all it has is the
/// store's logo ([isStorefrontLogoFile]).
Map<String, dynamic> buildPublicServiceStructuredData({
  required PublicCommerceProductProjection commerce,
  required String serviceUrl,
  required String storeUrl,
  String serviceType = '',
  String priceMode = 'exact',
  String businessPhoto = '',
}) {
  final photos = [
    for (final url in commerce.imageUrls)
      if (!isStorefrontLogoFile(url)) url,
  ];
  if (photos.isEmpty && businessPhoto.isNotEmpty) photos.add(businessPhoto);
  final title = _clean(commerce.title);
  final description = _clean(commerce.description);
  final type = _clean(serviceType);
  final crumbs = <PublicStructuredDataCrumb>[
    PublicStructuredDataCrumb('Inicio', storeUrl),
    PublicStructuredDataCrumb('Servicios', '$storeUrl/servicios'),
    PublicStructuredDataCrumb(title, serviceUrl),
  ];
  return {
    '@context': 'https://schema.org',
    '@graph': [
      {
        '@type': 'Service',
        'name': title,
        if (description.isNotEmpty) 'description': description,
        'url': serviceUrl,
        if (photos.isNotEmpty) 'image': photos,
        if (type.isNotEmpty) 'serviceType': type,
        'provider': {'@id': '$storeUrl/#negocio'},
        // «A cotizar» has no price to offer; «Desde $X» is the lowest one
        // (2026-10-10).
        if (commerce.price > 0 && priceMode == 'from')
          'offers': {
            '@type': 'AggregateOffer',
            'url': serviceUrl,
            'priceCurrency': commerce.currency,
            'lowPrice': commerce.formattedPrice,
          }
        else if (commerce.price > 0 && priceMode != 'quote')
          'offers': {
            '@type': 'Offer',
            'url': serviceUrl,
            'priceCurrency': commerce.currency,
            'price': commerce.formattedPrice,
          },
      },
      {
        '@type': 'BreadcrumbList',
        'itemListElement': [
          for (var i = 0; i < crumbs.length; i++)
            {
              '@type': 'ListItem',
              'position': i + 1,
              'name': _clean(crumbs[i].name),
              'item': crumbs[i].url,
            },
        ],
      },
    ],
  };
}

/// JSON for an inline `<script type="application/ld+json">`: a value that
/// carries `</script>` or `<!--` cannot close the element early.
String encodeStructuredDataForHtml(Object data) => jsonEncode(data)
    .replaceAll('<', r'\u003c')
    .replaceAll('>', r'\u003e')
    .replaceAll('&', r'\u0026');

String _clean(String text) => text
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// One variant of a model, as the page of any of them declares it.
typedef PublicProductGroupVariant = ({
  PublicCommerceProductProjection commerce,
  String url,
  Map<String, String> options,

  /// Who its size is for, when its sheet says so (the page's size guide).
  PublicSizeFit? fit,
});

/// The page of a product that is a size or color of a model
/// (20261120230000): Google reads the model as a `ProductGroup` with every
/// variant in `hasVariant` (its own URL, price, availability, color and
/// size) and what they vary by in `variesBy`, so a search result can say
/// «3 tallas» and take the visitor to the right one. Each variant page
/// declares the whole group; the page's own variant keeps its full node
/// (technical sheet, model, category).
///
/// The size stays the plain text Google reads for a variant («S2»), and what
/// the page's size guide says of it goes beside it as `additionalProperty`,
/// where the technical sheet already is: the height it is for and its reach.
/// What Google reads of a `SizeSpecification` (name, group and system of a
/// garment's size) has no place for them.
///
/// [data] is what [buildPublicProductStructuredData] returned for the page's
/// own product; without it, or with fewer than two variants, it is returned
/// unchanged.
Map<String, dynamic>? withPublicProductGroup(
  Map<String, dynamic>? data, {
  required String groupId,
  required String groupName,
  required List<String> axes,
  required List<PublicProductGroupVariant> variants,
  required String currentUrl,
  required String storeName,
}) {
  if (data == null || variants.length < 2) return data;
  final graph = [...(data['@graph'] as List? ?? const [])];
  final index = graph.indexWhere(
    (node) => node is Map && node['@type'] == 'Product',
  );
  if (index < 0) return data;
  final own = Map<String, dynamic>.from(graph[index] as Map);

  // What each axis is to Google: color and size are the ones it reads; an
  // axis it does not know stays out of `variesBy`.
  String? propertyOf(String axis) {
    if (isPublicColorAxis(axis)) return 'color';
    if (RegExp(
      r'talla|size|medida|largo|tamaño|diámetro|diametro',
    ).hasMatch(axis.toLowerCase())) {
      return 'size';
    }
    return null;
  }

  final properties = <String, String>{};
  for (final axis in axes) {
    final property = propertyOf(axis);
    if (property != null && !properties.containsValue(property)) {
      properties[axis] = property;
    }
  }

  Map<String, dynamic> variantNode(PublicProductGroupVariant variant) {
    final commerce = variant.commerce;
    final node = variant.url == currentUrl
        ? own
        : <String, dynamic>{
            '@type': 'Product',
            'name': _clean(commerce.title),
            'url': variant.url,
            if (commerce.imageUrls.isNotEmpty) 'image': commerce.imageUrls,
            if (commerce.sku.isNotEmpty) 'sku': commerce.sku,
            if (commerce.gtin.isNotEmpty) 'gtin': commerce.gtin,
            'offers': {
              '@type': 'Offer',
              'url': variant.url,
              'priceCurrency': commerce.currency,
              if (commerce.price > 0) 'price': commerce.formattedPrice,
              'availability': commerce.schemaAvailability,
              'itemCondition': 'https://schema.org/NewCondition',
              'seller': {'@type': 'Organization', 'name': storeName},
            },
          };
    final fit = _sizeFitProperties(variant.fit);
    return {
      ...node,
      for (final entry in properties.entries)
        if (_clean(variant.options[entry.key] ?? '').isNotEmpty)
          entry.value: _clean(variant.options[entry.key]!),
      if (fit.isNotEmpty)
        'additionalProperty': [
          ...node['additionalProperty'] as List? ?? const [],
          ...fit,
        ],
    };
  }

  final description = own['description'];
  final brand = own['brand'];
  graph[index] = {
    '@type': 'ProductGroup',
    'name': _clean(groupName).isEmpty ? own['name'] : _clean(groupName),
    'productGroupID': groupId,
    'url': currentUrl,
    'description': ?description,
    // The photos of the variant the page shows: the group's own ones on it.
    'image': ?own['image'],
    'brand': ?brand,
    if (own['category'] != null) 'category': own['category'],
    if (properties.isNotEmpty)
      'variesBy': [
        for (final property in properties.values)
          'https://schema.org/$property',
      ],
    'hasVariant': [for (final variant in variants) variantNode(variant)],
  };
  return {...data, '@graph': graph};
}

/// What the size guide says of a variant, as properties of its product.
List<Map<String, dynamic>> _sizeFitProperties(PublicSizeFit? fit) => [
  if (fit != null && fit.hasHeight)
    {
      '@type': 'PropertyValue',
      'name': 'Estatura recomendada',
      'value': fit.heightLabel,
      'minValue': ?fit.toJson()['height_min_cm'],
      'maxValue': ?fit.toJson()['height_max_cm'],
      'unitCode': 'CMT',
    },
  if (fit != null && fit.reachMm != null)
    {'@type': 'PropertyValue', 'name': 'Reach', 'value': fit.reachLabel},
];
