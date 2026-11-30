import '../../shared/models/product.dart';
import '../../shared/utils/gtin_utils.dart';
import 'public_on_order_lead.dart';
import 'public_product_brand_names.dart';
import 'public_product_seo_copy.dart';

enum PublicCommerceAvailability {
  inStock,
  outOfStock;

  String get merchantValue =>
      this == PublicCommerceAvailability.inStock ? 'in_stock' : 'out_of_stock';

  String get schemaValue => this == PublicCommerceAvailability.inStock
      ? 'https://schema.org/InStock'
      : 'https://schema.org/OutOfStock';
}

enum PublicCommerceEligibilityIssue {
  missingIdentity('missing_identity'),
  missingTitle('missing_title'),
  missingDescription('missing_description'),
  invalidPrice('invalid_price'),
  missingImage('missing_image'),
  missingBrand('missing_brand'),
  missingProductIdentifiers('missing_product_identifiers', advisory: true);

  const PublicCommerceEligibilityIssue(this.code, {this.advisory = false});

  final String code;

  /// Google reports it as limited performance, not as a disapproval: the
  /// product still enters Merchant without identifiers (2026-10-08; until
  /// then a product without GTIN or manufacturer MPN was left out).
  final bool advisory;
}

/// One factual projection for every public commerce consumer.
///
/// The precedence is intentionally shared by the visible product page,
/// Product JSON-LD, static SEO snapshots, checkout mirrors, and Merchant:
///
/// * commerce override (`website_merchant_*`) when staff explicitly saved it;
/// * website override (`website_*`);
/// * canonical catalog value.
///
/// This projection never derives a GTIN, MPN, brand, or category from a title,
/// SKU, retailer name, or other heuristic. Category paths and linked brand
/// names must be supplied by their canonical catalog owners.
class PublicCommerceProductProjection {
  const PublicCommerceProductProjection({
    required this.id,
    required this.sku,
    required this.title,
    required this.description,
    this.descriptionText = '',
    required this.price,
    required this.currency,
    required this.availability,
    required this.imageUrls,
    required this.brand,
    required this.gtin,
    required this.mpn,
    required this.categoryId,
    required this.categoryPath,
    required this.googleProductCategory,
    required this.merchantIssues,
    this.onOrder,
    this.soldOutQuotable = false,
  });

  factory PublicCommerceProductProjection.fromProduct(
    Product product, {
    String? resolvedBrand,
    String? categoryPath,
  }) {
    final effectiveCategoryPath = product.categoryId?.trim().isNotEmpty == true
        ? _firstNonEmpty(categoryPath, product.categoryName)
        : '';
    return _build(
      id: product.id,
      sku: product.sku,
      title: _firstNonEmpty(
        product.websiteMerchantTitle,
        product.websiteName,
        product.name,
      ),
      description: _firstNonEmpty(
        product.websiteMerchantDescription,
        product.websiteDescription,
        product.description,
      ),
      price: product.websitePrice ?? product.price,
      currency: product.priceCurrency,
      available: !product.tracksInventory || product.availableStockQuantity > 0,
      imageUrls: _productImageUrls(product),
      brand: _firstPublicBrand(
        product.websiteMerchantBrand,
        resolvedBrand,
        product.brand,
      ),
      gtin: firstValidGtin([
        product.websiteMerchantGtin,
        product.gtin,
        product.barcode,
      ]),
      mpn: _firstNonEmpty(product.websiteMerchantMpn),
      categoryId: product.categoryId,
      categoryPath: effectiveCategoryPath,
      googleProductCategory:
          _firstNonEmpty(product.websiteGoogleProductCategory),
    );
  }

  factory PublicCommerceProductProjection.fromJson(
    Map<String, dynamic> product, {
    String? resolvedBrand,
    String? categoryPath,
  }) {
    final categoryId = _firstNonEmpty(product['category_id']);
    final effectiveCategoryPath =
        categoryId.isEmpty ? '' : _firstNonEmpty(categoryPath);
    final price =
        _toDouble(product['website_price']) ?? _toDouble(product['price']) ?? 0;
    final isService = product['product_type'] == 'service';
    final tracksInventory = !isService && product['track_stock'] != false;
    final availableQuantity = product['is_set'] == true
        ? _toInt(product['full_sets_available']) ??
            _toInt(product['stock_quantity']) ??
            _toInt(product['inventory_qty']) ??
            0
        : _toInt(product['stock_quantity']) ??
            _toInt(product['inventory_qty']) ??
            0;

    return _build(
      id: _firstNonEmpty(product['id']),
      sku: _firstNonEmpty(product['sku']),
      title: _firstNonEmpty(
        product['website_merchant_title'],
        product['website_name'],
        product['name'],
      ),
      description: _firstNonEmpty(
        product['website_merchant_description'],
        product['website_description'],
        product['description'],
      ),
      price: price,
      currency: _firstNonEmpty(product['price_currency'], 'CLP').toUpperCase(),
      available: !tracksInventory || availableQuantity > 0,
      imageUrls: _jsonImageUrls(product),
      brand: _firstPublicBrand(
        product['website_merchant_brand'],
        resolvedBrand,
        product['brand'],
      ),
      gtin: firstValidGtin([
        product['website_merchant_gtin'],
        product['gtin'],
        product['barcode'],
      ]),
      mpn: _firstNonEmpty(product['website_merchant_mpn']),
      categoryId: categoryId,
      categoryPath: effectiveCategoryPath,
      googleProductCategory:
          _firstNonEmpty(product['website_google_product_category']),
      onOrder: PublicOnOrderLead.fromJson(product['on_order']),
      soldOutOffer: product['sold_out_offer']?.toString(),
    );
  }

  /// Projects unsaved editor values with the exact public precedence and text
  /// normalization used by [fromProduct] and [fromJson].
  ///
  /// The editor cannot build a complete persisted [Product] while a form is
  /// being edited. This seam prevents its SEO preview from reimplementing the
  /// Merchant → website → catalog precedence independently.
  factory PublicCommerceProductProjection.fromDraft({
    String id = '',
    String sku = '',
    required String catalogTitle,
    String websiteTitle = '',
    String merchantTitle = '',
    required String catalogDescription,
    String websiteDescription = '',
    String merchantDescription = '',
    required double price,
    String currency = 'CLP',
    bool available = true,
    String brand = '',
    String categoryId = '',
    String categoryPath = '',
  }) {
    return _build(
      id: id,
      sku: sku,
      title: _firstNonEmpty(
        merchantTitle,
        websiteTitle,
        catalogTitle,
      ),
      description: _firstNonEmpty(
        merchantDescription,
        websiteDescription,
        catalogDescription,
      ),
      price: price,
      currency: currency,
      available: available,
      imageUrls: const [],
      brand: _firstPublicBrand(brand),
      gtin: '',
      mpn: '',
      categoryId: categoryId,
      categoryPath: categoryId.trim().isEmpty ? '' : categoryPath,
      googleProductCategory: '',
    );
  }

  final String id;
  final String sku;
  final String title;
  final String description;

  /// [description] with the author's line breaks kept, for the product page
  /// itself: «Peso: 570 g» written on its own line stays on its own line.
  /// Every other reader (Merchant, JSON-LD, meta) keeps the one-line
  /// [description].
  final String descriptionText;
  final double price;
  final String currency;
  final PublicCommerceAvailability availability;
  final List<String> imageUrls;
  final String brand;
  final String gtin;
  final String mpn;
  final String categoryId;
  final String categoryPath;
  final String googleProductCategory;
  final List<PublicCommerceEligibilityIssue> merchantIssues;

  /// Sold out, the store still sells it with this dispatch time and up to
  /// this many per purchase (the public reads merge
  /// `get_public_sold_out_offers_v1` into the row as `on_order`); null in
  /// stock or when the supplier cannot bring it now. [availability] stays the
  /// stock truth; [purchasable] says whether the cart takes it
  /// (20261120210000: bought straight away, never shown as «a pedido»).
  final PublicOnOrderLead? onOrder;

  /// Bought with the cart: in stock, or sold out and sold with a dispatch
  /// time the database still allows.
  bool get purchasable =>
      availability == PublicCommerceAvailability.inStock ||
      (onOrder?.buyable ?? false);

  /// Sold out, the store still offers to quote it (20261103070000): it comes
  /// on order, its ERP form says «Se cotiza», or its brand is one the shop
  /// quotes without stock (the public reads merge
  /// `get_public_sold_out_offers_v1` into the row as `sold_out_offer`). False
  /// in stock, and sold out when the shop does not offer it: the owner turns
  /// down what nobody will bring again, so the page says «Agotado» and only
  /// takes a question.
  final bool soldOutQuotable;

  /// The offer Google reads: a back order when it is sold with a dispatch
  /// time (the visitor only sees that time).
  String get schemaAvailability => onOrder != null
      ? 'https://schema.org/BackOrder'
      : availability.schemaValue;

  bool get merchantEligible => merchantIssues.every((issue) => issue.advisory);

  String get formattedPrice =>
      price % 1 == 0 ? price.toStringAsFixed(0) : price.toStringAsFixed(2);

  Map<String, dynamic> toContractJson() => {
        'id': id,
        'sku': sku,
        'title': title,
        'description': description,
        'price': price,
        'currency': currency,
        'availability': availability.merchantValue,
        'image_urls': imageUrls,
        'brand': brand,
        'gtin': gtin,
        'mpn': mpn,
        'category_id': categoryId,
        'category_path': categoryPath,
        'google_product_category': googleProductCategory,
        'merchant_eligible': merchantEligible,
        'merchant_issues':
            merchantIssues.map((issue) => issue.code).toList(growable: false),
      };

  static PublicCommerceProductProjection _build({
    required String id,
    required String sku,
    required String title,
    required String description,
    required double price,
    required String currency,
    required bool available,
    required List<String> imageUrls,
    required String brand,
    required String gtin,
    required String mpn,
    required String? categoryId,
    required String categoryPath,
    required String googleProductCategory,
    PublicOnOrderLead? onOrder,
    String? soldOutOffer,
  }) {
    final availability = available
        ? PublicCommerceAvailability.inStock
        : PublicCommerceAvailability.outOfStock;
    final hasVerifiableBrand = isPublicProductBrand(brand);
    final issues = <PublicCommerceEligibilityIssue>[
      if (id.trim().isEmpty) PublicCommerceEligibilityIssue.missingIdentity,
      if (title.trim().isEmpty) PublicCommerceEligibilityIssue.missingTitle,
      if (description.trim().isEmpty)
        PublicCommerceEligibilityIssue.missingDescription,
      if (!price.isFinite || price <= 0)
        PublicCommerceEligibilityIssue.invalidPrice,
      if (imageUrls.isEmpty) PublicCommerceEligibilityIssue.missingImage,
      if (!hasVerifiableBrand) PublicCommerceEligibilityIssue.missingBrand,
      if (gtin.isEmpty && (!hasVerifiableBrand || mpn.trim().isEmpty))
        PublicCommerceEligibilityIssue.missingProductIdentifiers,
    ];

    return PublicCommerceProductProjection(
      id: id.trim(),
      sku: sku.trim(),
      title: storefrontDisplayTitle(title),
      description: storefrontDisplayText(description),
      descriptionText: storefrontDisplayMultilineText(description),
      price: price,
      currency: currency.trim().toUpperCase(),
      availability: availability,
      imageUrls: List.unmodifiable(imageUrls),
      brand: brand.trim(),
      gtin: gtin,
      mpn: mpn.trim(),
      categoryId: categoryId?.trim() ?? '',
      categoryPath: categoryPath.trim(),
      googleProductCategory: googleProductCategory.trim(),
      merchantIssues: List.unmodifiable(issues),
      onOrder: available ? null : onOrder,
      soldOutQuotable:
          !available &&
          (onOrder != null ||
              soldOutOffer == 'quote' ||
              soldOutOffer == 'on_order'),
    );
  }
}

/// Builds a truthful, useful meta-description when the catalog owner has not
/// supplied product copy yet.
///
/// This is deliberately separate from [description]: it must not make a
/// product Merchant-eligible or pretend that generic SEO copy is authoritative
/// catalog content. Runtime and static snapshots share it only as a final
/// metadata fallback.
String buildPublicProductSeoDescription({
  required PublicCommerceProductProjection product,
  required String storeName,
}) {
  return buildPublicProductSeoFallbackDescription(
    product: PublicProductSeoProductInput(
      name: product.title,
      sku: product.sku,
      price: product.price,
      brand: product.brand,
      description: product.description,
      categoryPath: product.categoryPath,
    ),
    storeName: storeName,
  );
}

/// Collapses whitespace a catalog operator never meant to publish.
///
/// Product names are typed in the ERP, where a line break or a double space is
/// invisible. On the storefront they are not: an embedded newline splits an H1
/// across two lines mid-phrase, and a double space shows up in the middle of a
/// title. Measured on the live catalog: 25 names carry a line break or tab and
/// 18 carry a double space.
///
/// Presentation-layer only — the ERP row is untouched, and this also guards
/// every future entry rather than one round of data cleanup.
String storefrontDisplayText(String raw) {
  return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// [storefrontDisplayText] for text that is read as lines: spaces and tabs
/// collapse inside each line and runs of blank lines collapse to one, but the
/// line breaks the author typed stay. A supplier description that ends in
/// «Peso: 570 g», «Material: Aluminio», one per line, keeps that shape on the
/// product page instead of running into a single paragraph (2026-11-20).
String storefrontDisplayMultilineText(String raw) {
  final lines = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim());
  final kept = <String>[];
  var pendingBlank = false;
  for (final line in lines) {
    if (line.isEmpty) {
      pendingBlank = kept.isNotEmpty;
      continue;
    }
    if (pendingBlank) kept.add('');
    kept.add(line);
    pendingBlank = false;
  }
  return kept.join('\n');
}

/// [storefrontDisplayText] plus the ERP's unit-of-measure marker.
///
/// `C/U` ("cada uno") is a stock-keeping unit of measure, not part of a product
/// name — "CADENA ... Z8.3 DISPLAY KMC C/U" should read "... KMC". Only this
/// marker is stripped: trailing words like `PAR` or `SET` are genuine product
/// information for bike parts sold in pairs or kits, so removing them would
/// destroy meaning rather than noise.
String storefrontDisplayTitle(String raw) {
  final normalized = storefrontDisplayText(raw);
  final withoutUnit = normalized.replaceFirst(
    RegExp(r'[\s,\-–—]*\bc\s*/\s*u\.?$', caseSensitive: false),
    '',
  );
  final trimmed = withoutUnit.trim();
  // Never let normalisation empty a title that had content.
  return trimmed.isEmpty ? normalized : trimmed;
}

String _firstNonEmpty(
  dynamic first, [
  dynamic second,
  dynamic third,
  dynamic fourth,
]) {
  for (final value in [first, second, third, fourth]) {
    final text = (value ?? '').toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// The first candidate that is a public brand ([isPublicProductBrand]): a
/// «Genérico» or «Aliexpress» linked brand gives way to the next one and,
/// when none is left, the product has no public brand.
String _firstPublicBrand(dynamic first, [dynamic second, dynamic third]) {
  for (final value in [first, second, third]) {
    final text = (value ?? '').toString().trim();
    if (isPublicProductBrand(text)) return text;
  }
  return '';
}

double? _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse((value ?? '').toString());
}

int? _toInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse((value ?? '').toString());
}

/// The photo a product card shows: the first of the projection's
/// `imageUrls` (the web photo before the catalog's, each one's optimized copy
/// before its original), so every card shows the copy its smaller versions
/// were cut from.
String? publicProductPrimaryImageUrl(Product product) =>
    _productImageUrls(product).firstOrNull;

/// Every public photo of [product], its primary first: a card shows the
/// second one when the pointer rests on it (2026-11-30).
List<String> publicProductImageUrls(Product product) =>
    _productImageUrls(product);

List<String> _productImageUrls(Product product) {
  final websitePrimaryVariants = [
    product.websiteImageUrlOptimized,
    product.websiteImageUrl,
  ];
  final catalogPrimaryVariants = [
    product.imageUrlOptimized,
    product.imageUrl,
  ];
  final primaryVariants = _hasPublicImageUrl(websitePrimaryVariants)
      ? websitePrimaryVariants
      : catalogPrimaryVariants;
  final gallery = product.websiteImageUrls.isNotEmpty
      ? product.websiteImageUrls
      : product.imageUrls;

  return _collectPrimaryAndGalleryImageUrls(
    primaryVariants: primaryVariants,
    gallery: gallery,
  );
}

List<String> _jsonImageUrls(Map<String, dynamic> product) {
  final websiteGallery = product['website_image_urls'];
  final baseGallery = product['image_urls'];
  final gallery = websiteGallery is List && websiteGallery.isNotEmpty
      ? websiteGallery
      : baseGallery is List
          ? baseGallery
          : const [];
  final websitePrimaryVariants = [
    product['website_image_url_optimized'],
    product['website_image_url'],
  ];
  final catalogPrimaryVariants = [
    product['image_url_optimized'],
    product['image_url'],
  ];
  final primaryVariants = _hasPublicImageUrl(websitePrimaryVariants)
      ? websitePrimaryVariants
      : catalogPrimaryVariants;

  return _collectPrimaryAndGalleryImageUrls(
    primaryVariants: primaryVariants,
    gallery: gallery,
  );
}

List<String> _collectPrimaryAndGalleryImageUrls({
  required Iterable<dynamic> primaryVariants,
  required Iterable<dynamic> gallery,
}) {
  final normalizedPrimaryVariants =
      primaryVariants.map(_publicImageUrlOrNull).whereType<String>().toSet();
  final primary = normalizedPrimaryVariants.isEmpty
      ? null
      : normalizedPrimaryVariants.first;

  return _collectPublicImageUrls([
    primary,
    ...gallery.where((value) {
      final url = _publicImageUrlOrNull(value);
      return url == null || !normalizedPrimaryVariants.contains(url);
    }),
  ]);
}

bool _hasPublicImageUrl(Iterable<dynamic> values) {
  return values.any((value) => _publicImageUrlOrNull(value) != null);
}

String? _publicImageUrlOrNull(dynamic value) {
  final url = (value ?? '').toString().trim();
  if (!url.startsWith('https://') && !url.startsWith('http://')) {
    return null;
  }
  return url;
}

List<String> _collectPublicImageUrls(Iterable<dynamic> values) {
  final urls = <String>[];
  for (final value in values) {
    final url = _publicImageUrlOrNull(value);
    if (url == null || urls.contains(url)) {
      continue;
    }
    urls.add(url);
    if (urls.length == 10) break;
  }
  return urls;
}
