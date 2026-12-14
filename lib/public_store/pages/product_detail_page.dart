import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/public_store_theme.dart';
import '../models/product_purchase_authority.dart';
import '../utils/category_trail.dart';
import '../theme/public_store_surface_theme.dart';
import '../models/public_commerce_product_projection.dart';
import '../models/public_product_spec_sheet.dart';
import '../models/public_product_seo_copy.dart';
import '../seo/public_product_structured_data.dart';
import '../providers/cart_provider.dart';
import '../providers/public_store_tenant_provider.dart';
import '../services/catalog_page_prefetch_cache.dart';
import '../services/public_inventory_service.dart';
import '../utils/public_store_tenant_resolver.dart';
import '../widgets/catalog_product_card.dart';
import '../widgets/customer_chat_widget.dart';
import '../widgets/full_page_loading.dart';
import '../widgets/public_link_semantics.dart';
import '../widgets/product_spec_sheet_view.dart';
import '../widgets/public_store_layout.dart';
import '../../shared/models/product.dart';
import '../../shared/models/public_product_visibility_policy.dart';
import '../../shared/utils/chilean_utils.dart';
import '../../shared/utils/seo_helper.dart';
import '../../modules/inventory/models/category_models.dart';
import 'package:vinabike_erp/modules/website/models/website_seo_settings_aliases.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_erp/modules/website/models/website_product_canvas.dart';
import 'package:vinabike_erp/modules/website/widgets/inline_editable_text_v2.dart';
import 'package:vinabike_erp/modules/website/widgets/text_formatting_toolbar.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_selectable_surface.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price_list.dart';
import 'package:vinabike_public_core/public_store/models/public_product_question.dart';
import 'package:vinabike_public_core/modules/website/models/website_product_page_template.dart';
import 'package:vinabike_public_core/public_store/models/public_shipping_promise.dart';
import 'package:vinabike_public_core/public_store/models/public_related_fit.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/public_store/utils/product_url.dart';
import 'package:vinabike_erp/public_store/utils/structured_data.dart';
import 'package:vinabike_erp/shared/widgets/safe_layout_builder.dart';
import 'package:vinabike_erp/public_store/services/ga4_commerce_events.dart';
import 'package:vinabike_erp/public_store/services/meta_pixel_service.dart';
import '../utils/whatsapp_link.dart';
import '../utils/instant_page_release.dart';

void _productDetailDebugLog(String message) {
  if (kDebugMode || const bool.fromEnvironment('STORE_PERF_LOGS')) {
    debugPrint(message);
  }
}

class ProductDetailPage extends StatefulWidget {
  final String productId;

  const ProductDetailPage({super.key, required this.productId});

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage>
    with AutomaticKeepAliveClientMixin {
  // Static product snapshots use the same ID. A hydrated product replaces that
  // snapshot instead of leaving Google two conflicting Product entities.
  static const _structuredDataScriptId = 'seo-product-jsonld';
  static const _originTrustWindow = Duration(seconds: 8);
  static final CatalogPagePrefetchCache<PublicProductPage> _relatedPageCache =
      CatalogPagePrefetchCache<PublicProductPage>(
    maxAge: const Duration(seconds: 20),
    retainFor: const Duration(minutes: 10),
    maxEntries: 32,
  );

  PublicStoreSurfaceTheme get _storeTheme =>
      PublicStoreSurfaceTheme.of(context);
  Product? _product;
  List<Category> _categoryTrail = const [];
  List<Product> _relatedProducts = [];

  /// What goes with the product (`get_public_product_fits_v1`): the tubes
  /// that fit a tyre, the tyres a tube fits, for [_fitsProductId].
  List<Product> _fits = const [];
  String _fitsKind = '';
  String? _fitsProductId;
  bool _isLoading = true;
  bool _isProductValidated = false;
  bool _productValidationFailed = false;

  /// When the origin last confirmed this product. Purchase authority after a
  /// failed refresh is bounded by [productPurchaseAuthorityWindow] from here.
  DateTime? _lastValidatedAt;
  bool _isLoadingRelated = false;
  bool _isLoadingTechnicalSpecs = false;

  /// The product whose sheet was requested: one request per product, not per
  /// load, since the freshness pulse reloads the product every ~30 s.
  String? _technicalSpecsProductId;
  String? _validatedTenantId;
  int _quantity = 1;
  int _selectedImageIndex = 0;
  int _loadToken = 0;
  int _relatedRequestGeneration = 0;
  List<PublicProductSpecRow> _technicalSpecs = const [];
  final GlobalKey _specSheetKey = GlobalKey();

  /// The delivery zones the checkout would charge, read once per store:
  /// «Despacho a domicilio» says them when the site has no delivery promise
  /// of its own, as the HTML storefront does.
  static final Map<String, Future<PublicShippingPromise?>>
      _cheapestShippingByTenant = {};
  PublicShippingPromise? _cheapestShipping;
  String? _cheapestShippingTenantId;

  /// The product page template this build draws: the editor's draft while
  /// Edit or Preview shows the page, else the site's saved one.
  WebsiteProductPageTemplate _template = const WebsiteProductPageTemplate();

  /// The editor while Edit shows this page on the canvas (its sections are
  /// selectable and its titles written on the page); null anywhere else.
  WebsiteEditModeProvider? _canvasEditor;

  /// The editor while Edit or Preview has this page in front: it is told
  /// which product page is on the canvas.
  WebsiteEditModeProvider? _authoringEditor;

  /// The editor this page last described itself to, so it can take it back.
  WebsiteEditModeProvider? _publishedCanvasEditor;
  OverlayEntry? _productFeedbackOverlay;
  Timer? _productFeedbackTimer;
  Timer? _productFeedbackRemovalTimer;

  /// The phone's buy bar (2026-10-24), as the HTML page's `.buybar`: the
  /// cart button's place and whether the store's scroll took it out of
  /// sight; the bar is drawn over the page while it is.
  final GlobalKey _cartActionKey = GlobalKey();
  final OverlayPortalController _buyBar = OverlayPortalController();
  ScrollPosition? _watchedScroll;
  bool _cartActionOutOfSight = false;
  bool _buyBarApplies = false;

  /// Transient "done" state on the add-to-cart control itself.
  bool _justAddedToCart = false;
  Timer? _justAddedResetTimer;
  ValueNotifier<bool>? _productFeedbackVisible;
  PublicInventoryService? _observedInventoryService;
  String? _seededRouteKey;
  String? _trackedProductIdForRoute;
  bool _inventoryRevalidationPending = false;

  // DISABLED: AutomaticKeepAliveClientMixin causes element activation conflicts
  // during edit/preview mode switches. The performance cost of reloading is acceptable.
  @override
  // Kept alive: the storefront shell keeps ONE stable content anchor
  // across Public|Preview|Edit, so the old element-activation conflicts
  // that forced this off no longer exist. Scroll and local state survive
  // mode toggles; route changes still remount legitimately.
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadProduct());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Register an inherited dependency. A tenant switch can keep this State
    // and product route alive, so a one-off `read` is not enough to revoke the
    // previous tenant's purchase/SEO authority.
    final tenantId =
        context.watch<PublicStoreTenantProvider>().tenantId?.trim() ?? '';
    final inventoryService = context.read<PublicInventoryService>();
    if (!identical(_observedInventoryService, inventoryService)) {
      _observedInventoryService
          ?.removeListener(_handlePublicInventoryInvalidated);
      _observedInventoryService = inventoryService
        ..addListener(_handlePublicInventoryInvalidated);
    }
    _seedProductFromSessionSnapshot(tenantId);
    if (_inventoryRevalidationPending && TickerMode.of(context)) {
      _inventoryRevalidationPending = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handlePublicInventoryInvalidated();
      });
    }
  }

  @override
  void didUpdateWidget(ProductDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.productId != oldWidget.productId) {
      _resetRouteLocalUiState();
      removeStructuredDataScript(_structuredDataScriptId);
      _product = null;
      _categoryTrail = const [];
      _relatedProducts = const [];
      _isLoadingRelated = false;
      _relatedRequestGeneration++;
      _technicalSpecs = const [];
      _isProductValidated = false;
      _productValidationFailed = false;
      _lastValidatedAt = null;
      _isLoadingTechnicalSpecs = false;
      _technicalSpecsProductId = null;
      _validatedTenantId = null;
      _seededRouteKey = null;
      _seedProductFromSessionSnapshot(
        context.read<PublicStoreTenantProvider>().tenantId?.trim() ?? '',
      );
      unawaited(_loadProduct());
    }
  }

  @override
  void dispose() {
    _watchedScroll?.removeListener(_checkCartActionSight);
    if (_buyBarApplies) CustomerChatWidget.bottomInset.value = 0;
    _publishedCanvasEditor?.releaseProductCanvas(this);
    _observedInventoryService
        ?.removeListener(_handlePublicInventoryInvalidated);
    _hideProductFeedbackBanner(animated: false);
    _justAddedResetTimer?.cancel();
    removeStructuredDataScript(_structuredDataScriptId);
    super.dispose();
  }

  /// Clears interaction state that belongs to one product route and tenant.
  ///
  /// A host/editor tenant switch can keep this State alive. Carrying image
  /// selection, quantity, "added" feedback or analytics identity across that
  /// boundary is both misleading and unsafe (an image index valid for tenant A
  /// can be out of range for tenant B).
  void _resetRouteLocalUiState() {
    _justAddedResetTimer?.cancel();
    _justAddedResetTimer = null;
    _justAddedToCart = false;
    _hideProductFeedbackBanner(animated: false);
    _quantity = 1;
    _selectedImageIndex = 0;
    _trackedProductIdForRoute = null;
  }

  void _handlePublicInventoryInvalidated() {
    if (!mounted) return;
    if (!TickerMode.of(context)) {
      _inventoryRevalidationPending = true;
      return;
    }
    _relatedPageCache.markStale();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Stale-while-revalidate. The freshness monitor invalidates inventory
      // roughly every 30 seconds, so this is a steady pulse, not an event.
      // Tearing validation down here put the visible page through a 1–2 s
      // "Actualizando precio y disponibilidad…" cycle on every pulse — buy
      // button disabled, breadcrumb collapsed, SEO title flapping — for data
      // that almost never changed. A product the origin already validated
      // stays interactive; _loadProduct refreshes it in the background and
      // the UI only moves if the authoritative row actually differs.
      setState(() {
        _productValidationFailed = false;
      });
      unawaited(_loadProduct());
    });
  }

  void _seedProductFromSessionSnapshot(String tenantId) {
    final routeKey =
        '${tenantId.isEmpty ? '<unresolved>' : tenantId}:${widget.productId}';
    if (_seededRouteKey == routeKey) return;
    final tenantRouteChanged =
        _seededRouteKey != null && _seededRouteKey != routeKey;
    _seededRouteKey = routeKey;

    if (tenantRouteChanged) {
      // The same widget can survive a host/editor tenant switch. A snapshot
      // validated for tenant A is never purchase authority for tenant B, even
      // when the product identifier happens to be the same.
      _resetRouteLocalUiState();
      _loadToken++;
      _relatedRequestGeneration++;
      removeStructuredDataScript(_structuredDataScriptId);
      _product = null;
      _categoryTrail = const [];
      _relatedProducts = const [];
      _technicalSpecs = const [];
      _isLoading = true;
      _isProductValidated = false;
      _productValidationFailed = false;
      _lastValidatedAt = null;
      _validatedTenantId = null;
      _isLoadingRelated = false;
      _isLoadingTechnicalSpecs = false;
      _technicalSpecsProductId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadProduct());
      });
    }

    // The shipping rate is the store's: bound to this tenant before anything
    // of it is painted, and a reply for another one is dropped.
    if (tenantId.isNotEmpty) {
      _loadCheapestShipping(tenantId);
    } else if (tenantRouteChanged) {
      _cheapestShippingTenantId = null;
      _cheapestShipping = null;
    }

    if (tenantId.isEmpty) return;
    final snapshot = context
        .read<PublicInventoryService>()
        .getCachedProductSnapshotForIdentifier(
          tenantId: tenantId,
          productIdentifier: widget.productId,
        );
    if (snapshot == null) return;

    _product = snapshot.value;
    _isLoading = false;
    _isProductValidated = snapshot.isOriginFresh(_originTrustWindow);
    _productValidationFailed = false;
    _lastValidatedAt = _isProductValidated ? snapshot.originValidatedAt : null;
    _validatedTenantId = _isProductValidated ? tenantId : null;

    // The visitor almost always arrives from the catalog, so the category
    // list is already in memory. Derive the full breadcrumb before the first
    // build instead of painting a short crumb and morphing when the
    // authoritative load finishes.
    final cachedTrail = categoryTrailFromCategories(
      context
          .read<PublicInventoryService>()
          .cachedCategoriesForTenant(tenantId: tenantId)
          ?.categories,
      snapshot.value.categoryId,
    );
    if (cachedTrail != null) {
      _categoryTrail = cachedTrail;
    }
  }

  Future<void> _loadProduct() async {
    final token = ++_loadToken;
    String? resolvedTenantId;
    final hadVisibleProduct = _product != null;
    final hadRecentValidation = _isProductValidated;
    setState(() {
      // A product card, related card, home block, search result or cart item
      // may already have given us a complete public projection. Keep it on
      // screen while origin data is revalidated instead of flashing a
      // full-page spinner between every storefront route.
      _isLoading = !hadVisibleProduct;
      _isProductValidated = hadRecentValidation;
      _productValidationFailed = false;
      if (!hadVisibleProduct) {
        _isLoadingRelated = false;
        _isLoadingTechnicalSpecs = false;
        _technicalSpecsProductId = null;
        _relatedProducts = [];
        _technicalSpecs = const [];
      }
    });
    // Product detail is the canonical SEO owner for every product route.
    // Install a restrictive state immediately so a slow, missing or rejected
    // product can never inherit indexable metadata from the previous page.
    // Session snapshots are a paint optimization only. Until the origin
    // confirms the current publication/visibility policy, do not emit Product
    // JSON-LD or indexable metadata for the cached projection.
    //
    // A background revalidation of an already-validated product is the
    // exception: its metadata was legitimately confirmed and stays in place
    // while the fresh row loads. (_updateUnavailableSeo also self-guards on
    // _isProductValidated, which this reload preserves.)
    if (!hadRecentValidation) {
      removeStructuredDataScript(_structuredDataScriptId);
    }
    _updatePendingSeo(token);

    try {
      final inventoryService = context.read<PublicInventoryService>();
      final tenantId = await resolvePublicStoreTenantId(context);
      resolvedTenantId = tenantId;
      if (!mounted || token != _loadToken) return;

      if (tenantId == null) {
        debugPrint('❌ [ProductDetail] No tenant ID available');
        removeStructuredDataScript(_structuredDataScriptId);
        setState(() {
          _product = null;
          _categoryTrail = const [];
          _relatedProducts = const [];
          _technicalSpecs = const [];
          _isLoading = false;
          _isProductValidated = false;
          _productValidationFailed = true;
          _lastValidatedAt = null;
          _validatedTenantId = null;
        });
        _updateUnavailableSeo(token, force: true);
        return;
      }
      final visibilityPolicy = _readVisibilityPolicy();

      // A catalog/related card already carries the category projection. Start
      // warming suggestions and their navigation snapshots in parallel with
      // the authoritative product lookup instead of serializing both calls.
      final seededProduct = _product;
      if (seededProduct != null) {
        unawaited(
          _loadRelatedProducts(
            token: token,
            inventoryService: inventoryService,
            tenantId: tenantId,
            product: seededProduct,
            visibilityPolicy: visibilityPolicy,
          ),
        );
      }

      // Load the product - support both UUID and SKU-based lookups
      // SKU format: "sku:S56467" (from legacy /shop/ URLs)
      Product? loadedProduct;
      if (widget.productId.startsWith('sku:')) {
        final sku = widget.productId.substring(4); // Remove "sku:" prefix
        _productDetailDebugLog(
            '🔍 [ProductDetail] Looking up product by SKU: $sku');
        loadedProduct = await inventoryService.getProductBySku(
          sku: sku,
          tenantId: tenantId,
          policy: visibilityPolicy,
          rethrowErrors: true,
        );
      } else {
        loadedProduct = await inventoryService.getProductById(
          productId: widget.productId,
          tenantId: tenantId,
          policy: visibilityPolicy,
          rethrowErrors: true,
        );
      }

      // A previously published SKU or slug may no longer identify the current
      // product directly. Resolve the full historical path from durable URL
      // aliases so old links continue working even before the next hosting
      // deployment generates a server-side redirect.
      if (loadedProduct == null) {
        final aliasProductId = await _resolveProductAlias(tenantId);
        if (aliasProductId != null) {
          loadedProduct = await inventoryService.getProductById(
            productId: aliasProductId,
            tenantId: tenantId,
            policy: visibilityPolicy,
            rethrowErrors: true,
          );
        }
      }

      if (!mounted || token != _loadToken) return;

      final previousProduct = _product;
      _product = previousProduct != null &&
              loadedProduct != null &&
              _sameProductSnapshot(previousProduct, loadedProduct)
          ? previousProduct
          : loadedProduct;
      // The trail belongs to the product's category, not to this load. On a
      // background revalidation of the same product, clearing it collapsed
      // the breadcrumb to its short form for a second on every freshness
      // pulse. It only resets when the product identity actually changed.
      if (previousProduct?.id != _product?.id ||
          previousProduct?.categoryId != _product?.categoryId) {
        _categoryTrail = const [];
        _relatedProducts = const [];
        _isLoadingRelated = false;
        _relatedRequestGeneration++;
      }

      if (_product != null) {
        final imageCount = _commerceProjection(_product!).imageUrls.length;
        if (_selectedImageIndex < 0 ||
            (imageCount > 0 && _selectedImageIndex >= imageCount)) {
          _selectedImageIndex = 0;
        }
        _isProductValidated = true;
        _productValidationFailed = false;
        _lastValidatedAt = DateTime.now();
        _validatedTenantId = tenantId;
        _loadCheapestShipping(tenantId);
        if (_trackedProductIdForRoute != _product!.id) {
          _trackedProductIdForRoute = _product!.id;
          MetaPixelService.instance.trackViewContent(
            contentId: MetaPixelService.catalogContentId(
              sku: _product!.sku,
              productId: _product!.id,
            ),
            contentName: _commerceProjection(_product!).title,
            value: _commerceProjection(_product!).price,
          );
          Ga4CommerceEvents.instance.viewItem(
            Ga4Item(
              id: MetaPixelService.catalogContentId(
                sku: _product!.sku,
                productId: _product!.id,
              ),
              name: _commerceProjection(_product!).title,
              price: _commerceProjection(_product!).price,
              quantity: 1,
            ),
          );
        }
        _productDetailDebugLog(
            '✅ [ProductDetail] Found product: ${_product!.name}');
        // Paint the authoritative product immediately. Breadcrumb metadata,
        // technical specs and suggestions are independent and must never
        // extend the route's critical path.
        setState(() => _isLoading = false);
        _updateSeo(token);
        _updateStructuredData();
        unawaited(
          _loadTechnicalSpecs(tenantId: tenantId, productId: _product!.id),
        );
        unawaited(
          _loadCategoryTrail(
            token: token,
            inventoryService: inventoryService,
            tenantId: tenantId,
            product: _product!,
          ),
        );
        _loadRelatedProducts(
          token: token,
          inventoryService: inventoryService,
          tenantId: tenantId,
          product: _product!,
          visibilityPolicy: visibilityPolicy,
        );
        _scheduleCanonicalProductUrlReplacement(_product!, token);
      } else {
        _isProductValidated = false;
        debugPrint('❌ [ProductDetail] Product not found: ${widget.productId}');
        removeStructuredDataScript(_structuredDataScriptId);
        setState(() => _isLoading = false);
        _updateUnavailableSeo(token);
      }
    } catch (e) {
      debugPrint('[ProductDetailPage] Error loading product: $e');
      if (mounted && token == _loadToken && _product == null) {
        removeStructuredDataScript(_structuredDataScriptId);
        setState(() {
          _isLoading = false;
          _isProductValidated = false;
          _productValidationFailed = true;
          _lastValidatedAt = null;
          _validatedTenantId = null;
        });
        _updateUnavailableSeo(token, force: true);
      } else if (mounted && token == _loadToken) {
        // A transport failure is not proof that the cached product vanished.
        // Keep the useful last-known-good state visible — but only inside the
        // bounded authority window. Past it, the page stops selling against
        // data it can no longer confirm and says so.
        final retainsAuthority = resolvedTenantId != null &&
            resolvedTenantId == _validatedTenantId &&
            purchaseAuthoritySurvivesRefreshFailure(
              lastValidatedAt: _lastValidatedAt,
              now: DateTime.now(),
            );
        setState(() {
          _isLoading = false;
          _productValidationFailed = true;
          if (!retainsAuthority) {
            _isProductValidated = false;
            _validatedTenantId = null;
          }
        });
        if (!retainsAuthority) {
          removeStructuredDataScript(_structuredDataScriptId);
          _updateUnavailableSeo(token, force: true);
        }
      }
    }
  }

  bool _sameProductSnapshot(Product current, Product next) {
    return current.id == next.id &&
        current.updatedAt == next.updatedAt &&
        current.name == next.name &&
        current.sku == next.sku &&
        current.price == next.price &&
        current.stockQuantity == next.stockQuantity &&
        current.imageUrl == next.imageUrl &&
        current.imageUrlOptimized == next.imageUrlOptimized &&
        _sameStrings(current.imageUrls, next.imageUrls) &&
        current.websiteName == next.websiteName &&
        current.websitePrice == next.websitePrice &&
        current.websiteDescription == next.websiteDescription &&
        current.description == next.description &&
        current.brand == next.brand &&
        current.categoryId == next.categoryId &&
        current.categoryName == next.categoryName;
  }

  bool _sameStrings(List<String> current, List<String> next) {
    if (current.length != next.length) return false;
    for (var index = 0; index < current.length; index++) {
      if (current[index] != next[index]) return false;
    }
    return true;
  }

  Future<void> _loadCategoryTrail({
    required int token,
    required PublicInventoryService inventoryService,
    required String tenantId,
    required Product product,
  }) async {
    // Paint the retained trail immediately when the category list is in
    // memory — for a visitor coming from the catalog it always is. Without
    // this the breadcrumb painted short (Inicio / Productos / <name>) and
    // morphed into the full path a beat later.
    //
    // Retained is not confirmed: a stale snapshot is painted AND the origin
    // revalidation continues, so a renamed or moved category reconciles on
    // the next answer instead of staying wrong until the page is rebuilt.
    final snapshot =
        inventoryService.cachedCategoriesForTenant(tenantId: tenantId);
    final cached =
        categoryTrailFromCategories(snapshot?.categories, product.categoryId);
    if (cached != null && mounted && _product?.id == product.id) {
      if (!sameCategoryTrail(_categoryTrail, cached)) {
        setState(() => _categoryTrail = cached);
        _updateStructuredData();
      }
      if (snapshot!.isFresh) return;
    }

    final categoryTrail = await _resolveCategoryTrail(
      inventoryService: inventoryService,
      tenantId: tenantId,
      product: product,
    );
    if (!mounted || token != _loadToken || _product?.id != product.id) return;
    if (sameCategoryTrail(_categoryTrail, categoryTrail)) return;
    setState(() => _categoryTrail = categoryTrail);
    _updateStructuredData();
  }

  Future<List<Category>> _resolveCategoryTrail({
    required PublicInventoryService inventoryService,
    required String tenantId,
    required Product product,
  }) async {
    final categoryId = product.categoryId?.trim() ?? '';
    if (categoryId.isEmpty) return const [];

    final categories = await inventoryService.getCategoriesForTenant(
      tenantId: tenantId,
    );
    return categoryTrailFromCategories(categories, categoryId) ?? const [];
  }

  Future<String?> _resolveProductAlias(String tenantId) async {
    try {
      final aliasPath = normalizePublicProductRouteForRuntime(
        GoRouterState.of(context).uri.path,
        isErpMounted: false,
      );
      final result = await Supabase.instance.client.rpc(
        'resolve_public_product_url_alias',
        params: {
          'p_tenant_id': tenantId,
          'p_alias_path': aliasPath,
        },
      );
      final productId = result?.toString().trim() ?? '';
      return productId.isEmpty ? null : productId;
    } catch (error) {
      debugPrint('[ProductDetailPage] Alias lookup failed: $error');
      // Transport failure is not proof that no alias exists. Let the page's
      // retryable unavailable state distinguish it from a confirmed miss.
      rethrow;
    }
  }

  void _scheduleCanonicalProductUrlReplacement(Product product, int token) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _loadToken) return;

      final currentUri = GoRouterState.of(context).uri;
      final canonicalPath = normalizePublicProductRouteForRuntime(
        publicProductPath(product),
        isErpMounted: currentUri.path == '/tienda' ||
            currentUri.path.startsWith('/tienda/'),
      );
      if (currentUri.path == canonicalPath) return;

      final canonicalUri = currentUri.replace(path: canonicalPath);
      GoRouter.of(context).replace(canonicalUri.toString());
    });
  }

  /// The sheet loads with the product, not behind a tab: what decides the
  /// purchase is shown next to the price (2026-10-01).
  Future<void> _loadTechnicalSpecs({
    required String tenantId,
    required String productId,
  }) async {
    if (productId.isEmpty || _technicalSpecsProductId == productId) return;
    _technicalSpecsProductId = productId;
    setState(() => _isLoadingTechnicalSpecs = true);
    bool current() =>
        mounted &&
        _technicalSpecsProductId == productId &&
        _product?.id == productId;
    try {
      final response = await Supabase.instance.client.rpc(
        'get_public_product_technical_specs',
        params: {
          'p_tenant_id': tenantId,
          'p_product_id': productId,
        },
      );
      if (!current()) return;
      final specs = (response as List)
          .map((row) => PublicProductSpecRow.fromJson(
                Map<String, dynamic>.from(row as Map),
              ))
          .where((spec) => spec.value.isNotEmpty)
          .toList(growable: false);
      setState(() {
        _technicalSpecs = specs;
        _isLoadingTechnicalSpecs = false;
      });
      _updateStructuredData();
    } catch (e) {
      debugPrint('[ProductDetailPage] Error loading technical specs: $e');
      if (!current()) return;
      setState(() {
        _technicalSpecs = const [];
        _isLoadingTechnicalSpecs = false;
        // A transport failure is retried by the next freshness pulse.
        _technicalSpecsProductId = null;
      });
    }
  }

  PublicProductSpecSheet _specSheet() {
    final product = _product!;
    return PublicProductSpecSheet.build(
      rows: _technicalSpecs,
      identity: PublicSpecIdentity(
        brand: product.brand,
        model: product.model,
        manufacturerSku: product.manufacturerSku,
        gtin: product.gtin,
        color: product.color,
        size: product.size,
        material: product.material,
        weightKg: product.weight,
      ),
    );
  }

  void _scrollToSpecSheet() {
    final target = _specSheetKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  /// A WhatsApp chat about this product when the owner configured the number
  /// in the website editor; otherwise the contact page.
  VoidCallback? _askAboutProductAction() {
    final product = _product;
    if (product == null) return null;
    final websiteService = context.read<WebsiteService>();
    final title = _commerceProjection(product).title;
    final sku = product.sku.trim();
    final chat = whatsappChatUri(
      websiteService.getSetting('whatsapp', ''),
      text: 'Hola, quiero saber si este producto le sirve a mi bicicleta: '
          '$title${sku.isEmpty ? '' : ' (SKU $sku)'}.',
    );
    if (chat == null) {
      return () => PublicStoreLayout.navigateToHref(context, '/contacto');
    }
    return () {
      Ga4CommerceEvents.instance.contactFromUrl(chat.toString());
      unawaited(launchUrl(chat, mode: LaunchMode.externalApplication));
    };
  }

  Future<void> _loadRelatedProducts({
    required int token,
    required PublicInventoryService inventoryService,
    required String tenantId,
    required Product product,
    required PublicProductVisibilityPolicy? visibilityPolicy,
  }) async {
    final requestGeneration = ++_relatedRequestGeneration;
    unawaited(_loadFits(
      token: token,
      requestGeneration: requestGeneration,
      inventoryService: inventoryService,
      tenantId: tenantId,
      product: product,
    ));
    final categoryId = product.categoryId?.trim() ?? '';
    if (categoryId.isEmpty) {
      if (_relatedRequestOwnsPage(
        requestGeneration: requestGeneration,
        routeToken: token,
        productId: product.id,
      )) {
        setState(() {
          _relatedProducts = const [];
          _isLoadingRelated = false;
        });
      }
      return;
    }

    final signature = _relatedPageSignature(
      tenantId: tenantId,
      categoryId: categoryId,
      visibilityPolicy: visibilityPolicy,
    );
    final cachedPage = _relatedPageCache.peek(
      signature: signature,
      pageNumber: 1,
    );
    if (cachedPage != null) {
      _applyRelatedPage(
        page: cachedPage,
        product: product,
        token: token,
        requestGeneration: requestGeneration,
        tenantId: tenantId,
        inventoryService: inventoryService,
        isRefreshing: !_relatedPageCache.isFresh(
          signature: signature,
          pageNumber: 1,
        ),
      );
    } else if (!_isLoadingRelated) {
      setState(() => _isLoadingRelated = true);
    }

    try {
      final page = await _relatedPageCache.load(
        signature: signature,
        pageNumber: 1,
        loader: () => inventoryService.getProductPageForTenant(
          tenantId: tenantId,
          categoryIds: [categoryId],
          policy: visibilityPolicy,
          onlyInStock: true,
          // Candidates for the fit ranking, as the HTML product page reads
          // up to 48 of the category (20261024010000).
          limit: 48,
        ),
      );

      _applyRelatedPage(
        page: page,
        product: product,
        token: token,
        requestGeneration: requestGeneration,
        tenantId: tenantId,
        inventoryService: inventoryService,
        isRefreshing: false,
      );
    } catch (_) {
      if (!_relatedRequestOwnsPage(
        requestGeneration: requestGeneration,
        routeToken: token,
        productId: product.id,
      )) {
        return;
      }
      setState(() => _isLoadingRelated = false);
    }
  }

  Future<void> _loadFits({
    required int token,
    required int requestGeneration,
    required PublicInventoryService inventoryService,
    required String tenantId,
    required Product product,
  }) async {
    try {
      final rows = await Supabase.instance.client.rpc(
        'get_public_product_fits_v1',
        params: {
          'p_tenant_id': tenantId,
          'p_product_id': product.id,
          'p_limit': 6,
        },
      );
      final order = <String, int>{};
      var kind = '';
      for (final row in (rows as List? ?? const []).whereType<Map>()) {
        order['${row['product_id']}'] =
            (row['fit_position'] as num?)?.toInt() ?? order.length;
        kind = '${row['kind'] ?? kind}';
      }
      final fits = order.isEmpty
          ? const <Product>[]
          : ((await inventoryService.getProductPageForTenant(
              tenantId: tenantId,
              productIds: order.keys.toList(),
              onlyInStock: true,
              limit: order.length,
            ))
              .products
              .where((fit) => fit.id != product.id && fit.price > 0)
              .toList()
            ..sort((a, b) => (order[a.id] ?? 0).compareTo(order[b.id] ?? 0)));
      if (!_relatedRequestOwnsPage(
        requestGeneration: requestGeneration,
        routeToken: token,
        productId: product.id,
      )) {
        return;
      }
      setState(() {
        _fits = fits;
        _fitsKind = kind;
        _fitsProductId = product.id;
      });
    } catch (error) {
      debugPrint('[ProductDetailPage] Fits failed: $error');
    }
  }

  void _addFitToCart(Product fit) {
    // On the editor's canvas the page is drawn, not used.
    if (_canvasEditor != null) return;
    context.read<CartProvider>().addProduct(fit, quantity: 1);
    _showProductFeedbackBanner(
      message: '${_commerceProjection(fit).title} agregado al carrito',
      backgroundColor: _storeTheme.commerceAccent,
      foregroundColor: _storeTheme.onCommerceAccent,
      actionLabel: 'Ver carrito',
      onActionPressed: () =>
          PublicStoreLayout.navigateToHref(context, '/carrito'),
    );
  }

  /// «Lo que va con esto» (2026-10-23), as the HTML page draws it: a band
  /// with why they fit and each one added from its own button.
  Widget _buildFits({
    required bool isMobile,
    required double horizontalMargin,
  }) {
    final title = _template.resolvedFitsTitle(_fitsKind);
    return Container(
      width: double.infinity,
      color: _storeTheme.softSurface,
      padding: EdgeInsets.symmetric(vertical: isMobile ? 36 : 48),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1320),
          margin: EdgeInsets.symmetric(horizontal: horizontalMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                WebsiteProductPageTemplate.fitsEyebrow(_fitsKind).toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                  color: _storeTheme.commerceTextMuted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title.toUpperCase(),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: _storeTheme.commerceTextPrimary,
                      fontSize: isMobile ? 24 : 28,
                    ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Text(
                  WebsiteProductPageTemplate.fitsNote(_fitsKind),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.6,
                    color: _storeTheme.commerceTextSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 1140
                      ? 3
                      : constraints.maxWidth >= 720
                          ? 2
                          : 1;
                  final width =
                      (constraints.maxWidth - 12 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final fit in _fits)
                        SizedBox(width: width, child: _buildFitRow(fit)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFitRow(Product fit) {
    final commerce = _commerceProjection(fit);
    final image = commerce.imageUrls.isEmpty ? null : commerce.imageUrls.first;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _storeTheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: _storeTheme.softSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.all(8),
            child: image == null
                ? Icon(Icons.pedal_bike_outlined,
                    color: _storeTheme.commerceTextMuted)
                : Image.network(image, fit: BoxFit.contain),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: () => PublicStoreLayout.navigateToHref(
                context,
                publicProductPath(fit),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    commerce.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: _storeTheme.commerceTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ChileanUtils.formatCurrency(commerce.price),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: _storeTheme.commerceTextPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: () => _addFitToCart(fit),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(96, 44),
              foregroundColor: _storeTheme.commerceAccent,
              side: BorderSide(color: _storeTheme.commerceAccent, width: 1.5),
              shape: const StadiumBorder(),
            ),
            child: Text(
              'Agregar',
              semanticsLabel: 'Agregar ${commerce.title} al carrito',
            ),
          ),
        ],
      ),
    );
  }

  String _relatedPageSignature({
    required String tenantId,
    required String categoryId,
    required PublicProductVisibilityPolicy? visibilityPolicy,
  }) {
    final settings = visibilityPolicy?.toSettings();
    final policy = settings == null
        ? 'server'
        : (settings.entries.toList()
              ..sort((left, right) => left.key.compareTo(right.key)))
            .map((entry) => '${entry.key}=${entry.value}')
            .join('&');
    return '$tenantId\u0000$categoryId\u0000$policy\u0000in-stock\u000048';
  }

  void _applyRelatedPage({
    required PublicProductPage page,
    required Product product,
    required int token,
    required int requestGeneration,
    required String tenantId,
    required PublicInventoryService inventoryService,
    required bool isRefreshing,
  }) {
    if (!_relatedRequestOwnsPage(
      requestGeneration: requestGeneration,
      routeToken: token,
      productId: product.id,
    )) {
      return;
    }
    final candidates = page.products
        .where((candidate) => candidate.id != product.id)
        .toList(growable: false);
    // The ones that fit like the product first, as the HTML page ranks them.
    unawaited(_relatedFit(tenantId, product.id, candidates).then((shared) {
      if (!_relatedRequestOwnsPage(
        requestGeneration: requestGeneration,
        routeToken: token,
        productId: product.id,
      )) {
        return;
      }
      final nextProducts = rankRelatedByFit(
        candidates,
        idOf: (candidate) => candidate.id,
        sharedById: shared,
      ).take(4).toList(growable: false);
      if (!_sameRelatedProducts(_relatedProducts, nextProducts) ||
          _isLoadingRelated != isRefreshing) {
        setState(() {
          _relatedProducts = nextProducts;
          _isLoadingRelated = isRefreshing;
        });
      }
      _warmRelatedProductNavigation(
        tenantId: tenantId,
        inventoryService: inventoryService,
        products: nextProducts,
      );
    }));
  }

  /// How many filterable spec values each candidate shares with the product
  /// (`get_public_related_fit_v1`), read once per product and candidates.
  /// A failed read ranks nothing: the category keeps its order.
  static final Map<String, Future<Map<String, int>>> _relatedFitByKey = {};

  static Future<Map<String, int>> _relatedFit(
    String tenantId,
    String productId,
    List<Product> candidates,
  ) {
    if (candidates.isEmpty) return Future.value(const {});
    final ids = [for (final candidate in candidates) candidate.id];
    final key = '$tenantId\u0000$productId\u0000${ids.join(',')}';
    if (_relatedFitByKey.length > 64) _relatedFitByKey.clear();
    return _relatedFitByKey.putIfAbsent(key, () async {
      try {
        final rows = await Supabase.instance.client.rpc(
          'get_public_related_fit_v1',
          params: {
            'p_tenant_id': tenantId,
            'p_product_id': productId,
            'p_candidate_ids': ids,
          },
        );
        return {
          for (final row in (rows as List? ?? const []).whereType<Map>())
            '${row['product_id']}': (row['shared'] as num?)?.toInt() ?? 0,
        };
      } catch (error) {
        _relatedFitByKey.remove(key);
        debugPrint('[ProductDetailPage] Related fit failed: $error');
        return const <String, int>{};
      }
    });
  }

  bool _relatedRequestOwnsPage({
    required int requestGeneration,
    required int routeToken,
    required String productId,
  }) {
    return mounted &&
        relatedProductsRequestStillOwnsPage(
          requestGeneration: requestGeneration,
          activeGeneration: _relatedRequestGeneration,
          routeToken: routeToken,
          activeRouteToken: _loadToken,
          requestedProductId: productId,
          visibleProductId: _product?.id,
        );
  }

  void _warmRelatedProductNavigation({
    required String tenantId,
    required PublicInventoryService inventoryService,
    required List<Product> products,
  }) {
    for (final product in products) {
      inventoryService.primeProductSnapshotForNavigation(
        tenantId: tenantId,
        product: product,
      );
    }

    final imageUrls = products
        .map((product) => product.imageUrlOptimized ?? product.imageUrl)
        .whereType<String>()
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty)
        .toSet();
    unawaited(
      Future.wait<void>(
        imageUrls.map(
          (url) => precacheImage(NetworkImage(url), context).catchError((_) {}),
        ),
      ),
    );
  }

  bool _sameRelatedProducts(List<Product> current, List<Product> next) {
    if (current.length != next.length) return false;
    for (var index = 0; index < current.length; index++) {
      if (!_sameProductSnapshot(current[index], next[index])) return false;
    }
    return true;
  }

  PublicProductVisibilityPolicy? _readVisibilityPolicy() {
    try {
      final service = context.read<WebsiteService>();
      if (!PublicProductVisibilityPolicy.hasAnySetting(service.settings)) {
        return null;
      }
      return PublicProductVisibilityPolicy.fromSettings(service.settings);
    } catch (_) {
      return null;
    }
  }

  void _updateStructuredData() {
    final product = _product;
    if (product == null || !_isProductValidated) {
      removeStructuredDataScript(_structuredDataScriptId);
      return;
    }

    final websiteService = context.read<WebsiteService>();
    final storeName = websiteService.getSetting('store_name', '').trim();
    final normalizedStoreUrl = _publicStoreOrigin(websiteService);
    if (normalizedStoreUrl.isEmpty) {
      // Without a trustworthy origin the only honest options are omitting the
      // structured data or asserting a URL on someone else's domain. Omit.
      removeStructuredDataScript(_structuredDataScriptId);
      return;
    }
    // A service is booked in the workshop, as the HTML store declares it.
    if (product.productType == ProductType.service) {
      final trail = _breadcrumbCategoryLinks();
      setStructuredDataScript(
        _structuredDataScriptId,
        buildPublicServiceStructuredData(
          commerce: _commerceProjection(product),
          serviceUrl: '$normalizedStoreUrl${publicProductPath(product)}',
          storeUrl: normalizedStoreUrl,
          serviceType: trail.isEmpty ? '' : trail.last.name,
          priceMode: product.websitePriceMode,
        ),
      );
      return;
    }
    final structuredData = buildPublicProductStructuredData(
      commerce: _commerceProjection(product),
      productUrl: '$normalizedStoreUrl${publicProductPath(product)}',
      storeUrl: normalizedStoreUrl,
      storeName: storeName,
      categoryTrail: [
        for (final link in _breadcrumbCategoryLinks())
          if (link.href != null)
            PublicStructuredDataCrumb(
              link.name,
              '$normalizedStoreUrl${link.href}',
            ),
      ],
      // The page always shows the sheet, even with only color or material;
      // it is rewritten when the technical rows arrive.
      specSheet: _specSheet(),
      model: product.model ?? '',
    );
    if (structuredData == null) {
      removeStructuredDataScript(_structuredDataScriptId);
      return;
    }
    setStructuredDataScript(_structuredDataScriptId, structuredData);
  }

  PublicCommerceProductProjection _commerceProjection(Product product) {
    return PublicCommerceProductProjection.fromProduct(
      product,
      categoryPath: _categoryTrail.isNotEmpty
          ? _categoryTrail.last.fullPath
          : product.categoryName,
    );
  }

  /// The origin this store may legitimately claim, or `''`.
  ///
  /// Prefers the configured `store_url` (validated as one clean HTTPS origin
  /// by the same normalizer the editor and the static generator use). On web,
  /// falls back to the origin actually serving the page, which is by
  /// definition this store's own domain. It never falls back to a literal
  /// domain: doing so published another tenant's canonical and JSON-LD URLs.
  String _publicStoreOrigin(WebsiteService websiteService) {
    final configured = WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      websiteService.getSetting('store_url', ''),
    );
    if (configured.isNotEmpty) {
      return configured.replaceAll(RegExp(r'/+$'), '');
    }
    if (kIsWeb) {
      final base = Uri.base;
      if (base.isScheme('https') && base.host.isNotEmpty) {
        return base.replace(path: '', query: null, fragment: null).toString();
      }
    }
    return '';
  }

  void _updateSeo(int token) {
    final product = _product;
    if (product == null) return;
    final productId = product.id;
    final tenantId = _validatedTenantId;

    final websiteService = context.read<WebsiteService>();
    final storeName = websiteService.getSetting('store_name', '').trim();
    final origin = _publicStoreOrigin(websiteService);
    // A canonical pointing at another tenant's domain is worse than none: it
    // would ask Google to consolidate this store's pages onto that domain.
    final canonicalUrl =
        origin.isEmpty ? null : '$origin${publicProductPath(product)}';
    final commerce = _commerceProjection(product);
    final routeProjection = _productSeoRouteProjection(
      hasEligibleContent: true,
    );

    // Templates are configurable via website_settings (and later via SEO editor UI).
    final titleTemplate = websiteService.getSetting(
      'seo_product_title_template',
      '{product_name} | {store_name}',
    );
    final descriptionTemplate = websiteService.getSetting(
      'seo_product_description_template',
      '{product_description}',
    );
    final storeLocality = websiteService
        .getSetting(
          'seo_address_city',
          websiteService.getSetting('seo_address_locality', ''),
        )
        .trim();

    // The typed resolver owns the factual fallback that
    // buildPublicProductSeoDescription(...) also delegates to. Keeping the
    // resolution here as one operation prevents hydrated metadata from
    // diverging from the editor preview or static snapshot.
    final seoCopy = resolvePublicProductSeoCopyFromInput(
      PublicProductSeoCopyInput(
        seoTitleOverride: product.websiteSeoTitle ?? '',
        seoDescriptionOverride: product.websiteSeoDescription ?? '',
        titleTemplate: titleTemplate,
        descriptionTemplate: descriptionTemplate,
        storeName: storeName,
        locality: storeLocality,
        searchTerms: product.websiteSearchTerms,
        product: PublicProductSeoProductInput(
          name: commerce.title,
          sku: commerce.sku,
          price: commerce.price,
          brand: commerce.brand,
          description: commerce.description,
          categoryPath: commerce.categoryPath,
        ),
      ),
    );

    final image =
        commerce.imageUrls.isNotEmpty ? commerce.imageUrls.first : null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          token != _loadToken ||
          !_isProductValidated ||
          _product?.id != productId ||
          _validatedTenantId != tenantId) {
        return;
      }
      SeoHelper.updateSeo(
        title: seoCopy.title.isNotEmpty ? seoCopy.title : storeName,
        description: seoCopy.description,
        imageUrl: image,
        canonicalUrl: canonicalUrl,
        robots: routeProjection.robots,
        ogType: 'product',
      );
    });
  }

  void _updateUnavailableSeo(int token, {bool force = false}) {
    _updateRestrictedSeo(
      token,
      titlePrefix: 'Producto no disponible',
      force: force,
    );
  }

  void _updatePendingSeo(int token) {
    _updateRestrictedSeo(
      token,
      titlePrefix: 'Producto',
      force: true,
    );
  }

  void _updateRestrictedSeo(
    int token, {
    required String titlePrefix,
    required bool force,
  }) {
    final websiteService = context.read<WebsiteService>();
    final storeName =
        websiteService.getSetting('store_name', 'Vinabike').trim();
    final routeProjection = _productSeoRouteProjection(
      hasEligibleContent: false,
    );
    final configuredStoreUrl =
        websiteService.getSetting('store_url', '').trim();
    final baseUri = configuredStoreUrl.isNotEmpty
        ? Uri.tryParse(configuredStoreUrl)
        : Uri.base.host.isEmpty
            ? null
            : Uri(
                scheme: Uri.base.scheme,
                host: Uri.base.host,
                port: Uri.base.hasPort ? Uri.base.port : null,
              );
    final canonicalUrl = baseUri
        ?.resolve(routeProjection.canonicalPath)
        .replace(query: null, fragment: null)
        .toString();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          token != _loadToken ||
          _isProductValidated ||
          (!force && _product != null)) {
        return;
      }
      SeoHelper.updateSeo(
        title: '$titlePrefix | ${storeName.isEmpty ? 'Tienda' : storeName}',
        canonicalUrl: canonicalUrl,
        robots: routeProjection.robots,
      );
    });
  }

  StorefrontSeoRouteProjection _productSeoRouteProjection({
    required bool hasEligibleContent,
  }) {
    final currentUri = GoRouterState.of(context).uri;
    var editorIsPrivate = false;
    try {
      final editProvider = context.read<WebsiteEditModeProvider>();
      editorIsPrivate = editProvider.isEditMode || editProvider.isPreviewMode;
    } catch (_) {
      // Standalone public storefronts do not need an editor provider.
    }
    final isErpMounted =
        currentUri.path == '/tienda' || currentUri.path.startsWith('/tienda/');
    return projectStorefrontSeoRoute(
      currentUri,
      isErpMounted: isErpMounted || editorIsPrivate,
      ownerAllowsIndexing: true,
      ownerIsPublished: hasEligibleContent,
      hasEligibleContent: hasEligibleContent,
    );
  }

  void _addToCart() {
    // On the editor's canvas the page is drawn, not used; a service is
    // booked, never put in a cart.
    if (_product == null ||
        !_isProductValidated ||
        _canvasEditor != null ||
        _product!.productType == ProductType.service) {
      return;
    }

    final isStockTracked =
        _product!.productType != ProductType.service && _product!.trackStock;
    if (isStockTracked && _product!.availableStockQuantity < _quantity) {
      _showProductFeedbackBanner(
        message: 'Stock insuficiente',
        backgroundColor: _storeTheme.error,
        foregroundColor: _storeTheme.onError,
      );
      return;
    }

    final cart = context.read<CartProvider>();
    cart.addProduct(_product!, quantity: _quantity);

    _showProductFeedbackBanner(
      message: '${_commerceProjection(_product!).title} agregado al carrito',
      backgroundColor: _storeTheme.commerceAccent,
      foregroundColor: _storeTheme.onCommerceAccent,
      actionLabel: 'Ver carrito',
      onActionPressed: () =>
          PublicStoreLayout.navigateToHref(context, '/carrito'),
    );

    _justAddedResetTimer?.cancel();
    _justAddedResetTimer = Timer(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      setState(() => _justAddedToCart = false);
    });

    setState(() {
      _quantity = 1;
      _justAddedToCart = true;
    });
  }

  void _buyNow() {
    if (_product == null || !_isProductValidated || _canvasEditor != null) {
      return;
    }

    final isStockTracked =
        _product!.productType != ProductType.service && _product!.trackStock;
    if (isStockTracked && _product!.availableStockQuantity < _quantity) {
      _showProductFeedbackBanner(
        message: 'Stock insuficiente',
        backgroundColor: _storeTheme.error,
        foregroundColor: _storeTheme.onError,
      );
      return;
    }

    context.read<CartProvider>().addProduct(_product!, quantity: _quantity);
    setState(() => _quantity = 1);
    PublicStoreLayout.navigateToHref(context, '/checkout');
  }

  void _showProductFeedbackBanner({
    required String message,
    required Color backgroundColor,
    required Color foregroundColor,
    String? actionLabel,
    VoidCallback? onActionPressed,
  }) {
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    const bannerMaxWidth = 560.0;
    final horizontalMargin = screenWidth > bannerMaxWidth + 32
        ? (screenWidth - bannerMaxWidth) / 2
        : 16.0;
    final overlayState = Overlay.maybeOf(context, rootOverlay: true);

    if (overlayState == null) return;

    _hideProductFeedbackBanner(animated: false);

    final visible = ValueNotifier<bool>(false);

    final overlay = OverlayEntry(
      builder: (overlayContext) => Positioned(
        left: horizontalMargin,
        right: horizontalMargin,
        bottom: 20 + mediaQuery.padding.bottom,
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (context, isVisible, child) {
                return AnimatedSlide(
                  offset: isVisible ? Offset.zero : const Offset(0, 0.18),
                  duration: const Duration(milliseconds: 280),
                  curve: isVisible ? Curves.easeOutCubic : Curves.easeInCubic,
                  child: AnimatedOpacity(
                    opacity: isVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    curve: isVisible ? Curves.easeOutCubic : Curves.easeInCubic,
                    child: child,
                  ),
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: bannerMaxWidth),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: backgroundColor,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Expanded(
                          child: Text(
                            message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _storeTheme.text.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: foregroundColor,
                            ),
                          ),
                        ),
                        if (actionLabel != null && onActionPressed != null) ...[
                          const SizedBox(width: 12),
                          TextButton(
                            onPressed: () {
                              _hideProductFeedbackBanner(animated: false);
                              onActionPressed();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: foregroundColor,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 0),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              textStyle: _storeTheme.text.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            child: Text(actionLabel),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    overlayState.insert(overlay);
    _productFeedbackOverlay = overlay;
    _productFeedbackVisible = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_productFeedbackVisible == visible) {
        visible.value = true;
      }
    });
    _productFeedbackTimer = Timer(
      const Duration(milliseconds: 2600),
      () => _hideProductFeedbackBanner(),
    );
  }

  void _hideProductFeedbackBanner({bool animated = true}) {
    _productFeedbackTimer?.cancel();
    _productFeedbackTimer = null;
    _productFeedbackRemovalTimer?.cancel();
    _productFeedbackRemovalTimer = null;

    final overlay = _productFeedbackOverlay;
    final visible = _productFeedbackVisible;

    if (overlay == null) {
      visible?.dispose();
      _productFeedbackVisible = null;
      return;
    }

    if (!animated || visible == null) {
      overlay.remove();
      if (identical(_productFeedbackOverlay, overlay)) {
        _productFeedbackOverlay = null;
        _productFeedbackVisible = null;
      }
      visible?.dispose();
      return;
    }

    visible.value = false;
    _productFeedbackRemovalTimer = Timer(
      const Duration(milliseconds: 280),
      () {
        overlay.remove();
        if (identical(_productFeedbackOverlay, overlay)) {
          _productFeedbackOverlay = null;
          _productFeedbackVisible = null;
        }
        visible.dispose();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin
    _followTemplate();
    if (_isLoading || _product == null) _describeCanvas(null);
    if (_isLoading) {
      return const FullPageLoading();
    }
    releaseInstantPageWhenReady(
      context,
      _product == null ? 'product-missing' : 'product',
      imageUrl: _product == null
          ? null
          : _commerceProjection(_product!).imageUrls.firstOrNull,
    );

    if (_product == null) {
      final loadFailed = _productValidationFailed;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                loadFailed ? Icons.cloud_off_outlined : Icons.error_outline,
                size: 64,
                color: _storeTheme.commerceTextMuted,
              ),
              const SizedBox(height: 16),
              Text(
                loadFailed
                    ? 'No se pudo cargar el producto'
                    : 'Producto no encontrado',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              if (loadFailed) ...[
                const SizedBox(height: 8),
                Text(
                  'Revisa tu conexión e inténtalo nuevamente.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: _storeTheme.commerceTextMuted,
                      ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 24),
              if (loadFailed) ...[
                FilledButton.icon(
                  key: const ValueKey('product-detail-retry'),
                  onPressed: () => unawaited(_loadProduct()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
                const SizedBox(height: 8),
              ],
              TextButton(
                onPressed: () =>
                    PublicStoreLayout.navigateToHref(context, '/productos'),
                child: const Text('Volver a productos'),
              ),
            ],
          ),
        ),
      );
    }

    _describeCanvas(
      _canvasEditor == null
          ? null
          : WebsiteProductCanvasContext(
              productName: _commerceProjection(_product!).title,
              technical: _specSheet().hasTechnicalData,
              highlightCount: _specSheet().highlights.length,
              relatedCount: _relatedProducts.length,
              fitsCount: _fitsProductId == _product?.id ? _fits.length : 0,
              fitsKind: _fitsKind,
              hasPromises: _fulfilmentPromises().isNotEmpty,
              service: _product!.productType == ProductType.service,
            ),
    );

    return MediaQueryLayoutBuilder(
      key: const ValueKey('product_detail_layout'),
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;
        final isTablet = constraints.maxWidth < 1100;
        final horizontalMargin = isMobile ? 16.0 : (isTablet ? 24.0 : 48.0);

        _followBuyBar(isMobile: isMobile);

        // PublicStoreLayout owns the single vertical scroll viewport. A nested
        // scroll view adds a second layout/paint pass and causes route-size
        // jumps while product data is revalidated.
        final page = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: isMobile
                  ? const EdgeInsets.fromLTRB(16, 10, 16, 10)
                  : const EdgeInsets.fromLTRB(24, 13, 24, 12),
              child: _buildBreadcrumb(withCurrent: !isMobile),
            ),
            if (isMobile)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalMargin),
                child: _canvasSection(
                  WebsiteProductPageSection.buy,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildImageGallery(
                        isMobile: true,
                        bleed: horizontalMargin,
                      ),
                      const SizedBox(height: 24),
                      _buildProductInfo(isMobile: true),
                    ],
                  ),
                ),
              )
            else
              // As Specialized and Canyon (measured 2026-10-24) and the HTML
              // page: the photo's grey to the window's edge under the
              // breadcrumb, a line above and below, and another one dividing
              // it from the buy column.
              _canvasSection(
                WebsiteProductPageSection.buy,
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.symmetric(
                      horizontal: BorderSide(color: _storeTheme.commerceLine),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, rowConstraints) {
                      final rowWidth = rowConstraints.maxWidth.isFinite
                          ? rowConstraints.maxWidth
                          : constraints.maxWidth;
                      final galleryWidth = rowWidth * (isTablet ? 0.56 : 0.62);
                      final photosRight =
                          _template.photoSide == WebsiteProductPhotoSide.right;
                      final side = isTablet
                          ? 24.0
                          : (rowWidth * 0.034).clamp(24.0, 48.0).toDouble();
                      final line = BorderSide(color: _storeTheme.commerceLine);
                      final gallery = SizedBox(
                        width: galleryWidth,
                        child: _buildImageGallery(),
                      );
                      final info = Container(
                        width: rowWidth - galleryWidth,
                        decoration: BoxDecoration(
                          border: photosRight
                              ? Border(right: line)
                              : Border(left: line),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          side,
                          isTablet ? 24 : 28,
                          side,
                          isTablet ? 40 : 48,
                        ),
                        child: _buildProductInfo(),
                      );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children:
                            photosRight ? [info, gallery] : [gallery, info],
                      );
                    },
                  ),
                ),
              ),
            if (_template.showFits &&
                _fitsProductId == _product?.id &&
                _fits.isNotEmpty &&
                _product?.productType != ProductType.service) ...[
              SizedBox(height: isMobile ? 40 : 56),
              _canvasSection(
                WebsiteProductPageSection.fits,
                _buildFits(
                  isMobile: isMobile,
                  horizontalMargin: horizontalMargin,
                ),
              ),
            ],
            SizedBox(height: isMobile ? 48 : 64),
            _canvasSection(
              WebsiteProductPageSection.sheet,
              _buildProductDetails(
                isMobile: isMobile,
                horizontalMargin: horizontalMargin,
              ),
            ),
            SizedBox(height: isMobile ? 56 : 80),
            if (_template.showRelated &&
                (_isLoadingRelated || _relatedProducts.isNotEmpty))
              _canvasSection(
                WebsiteProductPageSection.related,
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 1320),
                    margin: EdgeInsets.symmetric(horizontal: horizontalMargin),
                    child: _isLoadingRelated && _relatedProducts.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              if (_isLoadingRelated)
                                const SizedBox(
                                  height: 2,
                                  child: LinearProgressIndicator(minHeight: 2),
                                ),
                              _buildRelatedProducts(),
                            ],
                          ),
                  ),
                ),
              ),
            SizedBox(height: isMobile ? 72 : 88),
          ],
        );
        return OverlayPortal(
          controller: _buyBar,
          overlayChildBuilder: (context) => Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBuyBar(),
          ),
          child: page,
        );
      },
    );
  }

  /// Whether this page draws the phone's buy bar: a product a visitor can
  /// put in the cart now, on a phone, in the store itself (never under the
  /// editor's Edit or Preview, where the overlay would cover the ERP), with
  /// the template's «Barra de compra fija en el teléfono».
  void _followBuyBar({required bool isMobile}) {
    final product = _product;
    final applies = isMobile &&
        _canvasEditor == null &&
        _authoringEditor == null &&
        _template.showStickyBuyBar &&
        product != null &&
        product.productType != ProductType.service &&
        product.price > 0 &&
        _commerceProjection(product).availability ==
            PublicCommerceAvailability.inStock;
    if (applies == _buyBarApplies) return;
    _buyBarApplies = applies;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_buyBarApplies) {
        _watchStoreScroll();
        if (!_buyBar.isShowing) _buyBar.show();
        _checkCartActionSight();
      } else {
        if (_buyBar.isShowing) _buyBar.hide();
        CustomerChatWidget.bottomInset.value = 0;
      }
    });
  }

  void _watchStoreScroll() {
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _watchedScroll)) return;
    _watchedScroll?.removeListener(_checkCartActionSight);
    _watchedScroll = position;
    position?.addListener(_checkCartActionSight);
  }

  void _checkCartActionSight() {
    if (!mounted || !_buyBarApplies) return;
    final box = _cartActionKey.currentContext?.findRenderObject();
    var out = false;
    if (box is RenderBox && box.attached && box.hasSize) {
      final top = box.localToGlobal(Offset.zero).dy;
      out = top + box.size.height <= 0 ||
          top >= MediaQuery.sizeOf(context).height;
    }
    if (out == _cartActionOutOfSight) return;
    setState(() => _cartActionOutOfSight = out);
    CustomerChatWidget.bottomInset.value =
        out ? 72 + MediaQuery.paddingOf(context).bottom : 0;
  }

  Widget _buildBuyBar() {
    final product = _product;
    final show = _buyBarApplies && _cartActionOutOfSight && product != null;
    final commerce = product == null ? null : _commerceProjection(product);
    final justAdded = _justAddedToCart;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return IgnorePointer(
      key: const ValueKey('product-buy-bar'),
      ignoring: !show,
      child: AnimatedSlide(
        offset: show ? Offset.zero : const Offset(0, 1.2),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: Material(
          color: _storeTheme.surface,
          elevation: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + bottom),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: _storeTheme.line)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.18),
                  blurRadius: 28,
                  spreadRadius: -14,
                  offset: const Offset(0, -10),
                ),
              ],
            ),
            child: commerce == null
                ? const SizedBox.shrink()
                : Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              commerce.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _storeTheme.text.bodySmall?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: _storeTheme.commerceTextSecondary,
                              ),
                            ),
                            Text(
                              catalogHeroPriceLabel(
                                commerce.price,
                                mode: product!.websitePriceMode,
                              ),
                              style: _storeTheme.text.titleMedium?.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: _storeTheme.commerceTextPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: _isProductValidated ? _addToCart : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: justAdded
                              ? _storeTheme.success
                              : _storeTheme.commerceAccent,
                          foregroundColor: justAdded
                              ? _storeTheme.onSuccess
                              : _storeTheme.onCommerceAccent,
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: Icon(
                          justAdded
                              ? Icons.check_circle_outline_rounded
                              : Icons.shopping_cart_outlined,
                          size: 17,
                        ),
                        label: Text(
                          justAdded
                              ? 'Agregado'
                              : _template.resolvedAddToCartLabel,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// The categories of the visible trail, each with its public path when it
  /// is a destination. The breadcrumb and the structured data read the same
  /// list, so what Google is told is what the customer sees.
  List<({String name, String? href})> _breadcrumbCategoryLinks() {
    final isService = _product?.productType == ProductType.service;
    final categoryId = _product?.categoryId?.trim() ?? '';
    final categoryName = _product?.categoryName?.trim() ?? '';
    final breadcrumbCategories = productBreadcrumbCategories(
      authoritativeTrail: _categoryTrail,
      fallbackCategoryId: categoryId,
      fallbackCategoryName: categoryName,
    );
    WebsiteCatalogPresentationRegistry? registry;
    try {
      registry = context.read<WebsiteService>().catalogPresentationRegistry;
    } catch (_) {
      registry = null;
    }
    return [
      for (final category in breadcrumbCategories)
        (
          name: category.name,
          href: !category.isActive || !category.showOnWebsite
              ? null
              : publicCategoryPath(
                  presentation: registry?.forCategory(category.id) ??
                      WebsiteCatalogPresentation.fallback(
                        categoryId: category.id!,
                        categoryName: category.name,
                      ),
                  services: isService,
                ),
        ),
    ];
  }

  /// The breadcrumb in its own row above the photo (owner, 2026-10-24), as
  /// the HTML page's `.crumbs`: one line of quiet links that scrolls when it
  /// does not fit, chevrons between them and the product last ([withCurrent]
  /// is false on a phone, where the title follows the photo). The HTML one
  /// also fades the side that has more; this one does not.
  Widget _buildBreadcrumb({bool withCurrent = true}) {
    final isService = _product?.productType == ProductType.service;
    final catalogLabel = isService ? 'Servicios' : 'Productos';
    final catalogHref = isService ? '/servicios' : '/productos';
    final plain = _storeTheme.text.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 1.5,
      color: _storeTheme.commerceTextSecondary,
    );
    final items = <Widget>[
      _buildBreadcrumbLink('Inicio', '/'),
      _buildBreadcrumbLink(catalogLabel, catalogHref),
      for (final link in _breadcrumbCategoryLinks())
        link.href == null
            ? Text(link.name, style: plain)
            : _buildBreadcrumbLink(link.name, link.href!),
      if (withCurrent)
        Text(
          _commerceProjection(_product!).title,
          style: plain?.copyWith(
            fontWeight: FontWeight.w600,
            color: _storeTheme.commerceTextPrimary,
          ),
        ),
    ];
    // Wider than the screen, it shows its end (the most precise category),
    // as the HTML page's script scrolls it; narrower, it starts at the left
    // (a reversed scroll alone would push it to the right).
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) _buildBreadcrumbSeparator(),
                items[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImageGallery({bool isMobile = false, double bleed = 0}) {
    final images = _commerceProjection(_product!).imageUrls;

    return LayoutBuilder(
      builder: (context, constraints) {
        final galleryWidth =
            constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final imageHeight = _productImageStageHeight(
          galleryWidth,
          isMobile: isMobile,
        );

        if (images.isEmpty) {
          return _buildProductImageStage(
            height: imageHeight,
            isMobile: isMobile,
            bleed: bleed,
            child: Center(
              child: Icon(
                Icons.pedal_bike_outlined,
                size: isMobile ? 60 : 100,
                color: _storeTheme.commerceTextMuted,
              ),
            ),
          );
        }

        final selectedImageIndex =
            _selectedImageIndex >= 0 && _selectedImageIndex < images.length
                ? _selectedImageIndex
                : 0;
        final mainStage = _buildProductImageStage(
          height: imageHeight,
          isMobile: isMobile,
          bleed: bleed,
          child: Image.network(
            images[selectedImageIndex],
            alignment: Alignment.center,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) {
              return Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  size: 64,
                  color: _storeTheme.commerceTextMuted,
                ),
              );
            },
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            mainStage,
            if (images.length > 1) ...[
              const SizedBox(height: 16),
              Align(
                alignment: isMobile ? Alignment.centerLeft : Alignment.center,
                child: SizedBox(
                  height: isMobile ? 72 : 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    // Centred under the photo on a wide screen, as the HTML
                    // page's `justify-content: safe center`.
                    shrinkWrap: !isMobile,
                    padding:
                        EdgeInsets.symmetric(horizontal: isMobile ? 0 : 24),
                    itemCount: images.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final isSelected = index == selectedImageIndex;
                      return _buildThumbnail(
                        imageUrl: images[index],
                        isSelected: isSelected,
                        size: isMobile ? 72 : 92,
                        onTap: () =>
                            setState(() => _selectedImageIndex = index),
                      );
                    },
                  ),
                ),
              ),
              if (!isMobile) const SizedBox(height: 24),
            ],
          ],
        );
      },
    );
  }

  double _productImageStageHeight(
    double galleryWidth, {
    required bool isMobile,
  }) {
    final rawHeight = galleryWidth * (isMobile ? 0.88 : 0.68);
    return rawHeight
        .clamp(isMobile ? 300.0 : 460.0, isMobile ? 420.0 : 760.0)
        .toDouble();
  }

  /// The photo as Specialized and Canyon show it (measured 2026-10-24) and as
  /// the HTML page's `.stage`: a flat light grey, square, that a white
  /// supplier photo is multiplied into; on a phone it runs to the screen's
  /// edges, past the page margin [bleed].
  Widget _buildProductImageStage({
    required double height,
    required bool isMobile,
    required Widget child,
    double bleed = 0,
  }) {
    final tile = _storeTheme.commerceStage;
    final stage = ColoredBox(
      color: tile,
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.88,
          heightFactor: 0.88,
          child: ColorFiltered(
            colorFilter: ColorFilter.mode(tile, BlendMode.multiply),
            child: SizedBox.expand(child: child),
          ),
        ),
      ),
    );
    return SizedBox(
      height: height,
      width: double.infinity,
      child: bleed <= 0
          ? stage
          : LayoutBuilder(
              builder: (context, constraints) => OverflowBox(
                minWidth: constraints.maxWidth + 2 * bleed,
                maxWidth: constraints.maxWidth + 2 * bleed,
                child: stage,
              ),
            ),
    );
  }

  Widget _buildProductInfo({bool isMobile = false}) {
    final cart = context.watch<CartProvider>();
    final inCart = cart.hasProduct(_product!.id);
    final commerce = _commerceProjection(_product!);
    final isStockTracked = _product!.tracksInventory;
    final inStock = commerce.availability == PublicCommerceAvailability.inStock;
    final canIncrease =
        !isStockTracked || _quantity < _product!.availableStockQuantity;
    final highlights = _template.showHighlights
        ? _specSheet().highlights
        : const <PublicSpecItem>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // As the catalog writes it, as Specialized and Canyon (2026-10-24).
        Text(
          commerce.title,
          style: _storeTheme.text.headlineMedium?.copyWith(
            fontSize: isMobile ? 30 : 34,
            fontWeight: FontWeight.w700,
            color: _storeTheme.commerceTextPrimary,
            height: isMobile ? 1.18 : 1.2,
            letterSpacing: 0.2,
          ),
        ),
        SizedBox(height: isMobile ? 20 : 24),
        Divider(height: 1, color: _storeTheme.commerceLine),
        SizedBox(height: isMobile ? 20 : 24),
        Text(
          catalogHeroPriceLabel(
            commerce.price,
            mode: _product?.websitePriceMode ?? 'exact',
          ),
          style: _storeTheme.text.displaySmall?.copyWith(
            fontSize: isMobile ? 38 : 40,
            fontWeight: FontWeight.w700,
            color: _storeTheme.commerceAccent,
            height: 0.95,
          ),
        ),
        if (_template.taxNote.trim().isNotEmpty || _canvasEditor != null) ...[
          const SizedBox(height: 6),
          _pageText(
            field: 'tax_note',
            text: _template.taxNote.trim(),
            placeholder: 'Nota bajo el precio (vacía, no se muestra)',
            style: _storeTheme.text.bodySmall?.copyWith(
              fontSize: 13,
              color: _storeTheme.commerceTextSecondary,
            ),
            section: WebsiteProductPageSection.buy,
            stage: (current, value) => current.copyWith(taxNote: value),
          ),
        ],
        if (highlights.isNotEmpty) ...[
          SizedBox(height: isMobile ? 20 : 24),
          ProductSpecHighlights(
            items: highlights,
            onSeeAll: _scrollToSpecSheet,
          ),
          const SizedBox(height: 6),
        ] else
          SizedBox(height: isMobile ? 20 : 24),
        Divider(height: 1, color: _storeTheme.commerceLine),
        SizedBox(height: isMobile ? 18 : 22),
        // A service has no stock to tell («En stock» was a product's word).
        if (_product?.productType != ProductType.service) ...[
          _buildStockSkuRow(inStock: inStock),
          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: _buildAvailabilityStatusRow(),
          ),
          SizedBox(height: isMobile ? 18 : 22),
        ],
        if (_product?.productType == ProductType.service)
          _InertWhileEditing(
            editing: _canvasEditor != null,
            child: _buildServiceBooking(),
          )
        else if (inStock)
          // Drawn as the customer sees it, but on the canvas a tap selects
          // the section: nothing is added to a cart while editing.
          _InertWhileEditing(
            editing: _canvasEditor != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMobile) ...[
                  _buildQuantitySelector(
                    canIncrease: _isProductValidated && canIncrease,
                    expand: true,
                  ),
                  const SizedBox(height: 14),
                  _buildCartAction(
                    inCart: inCart,
                    width: double.infinity,
                  ),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildQuantitySelector(
                        canIncrease: _isProductValidated && canIncrease,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildCartAction(
                          inCart: inCart,
                          width: double.infinity,
                        ),
                      ),
                    ],
                  ),
                if (_template.showBuyNow) ...[
                  const SizedBox(height: 14),
                  _buildBuyNowAction(isMobile: isMobile),
                ],
                if (inCart) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(
                        Icons.shopping_bag_outlined,
                        size: 16,
                        color: _storeTheme.commerceAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Ya tienes este producto en el carrito.',
                          style: _storeTheme.text.bodySmall?.copyWith(
                            fontSize: 13,
                            color: _storeTheme.commerceTextSecondary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => PublicStoreLayout.navigateToHref(
                            context, '/carrito'),
                        style: TextButton.styleFrom(
                          foregroundColor: _storeTheme.commerceAccent,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 0),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Ver carrito',
                          style: TextStyle(
                            fontFamily: null,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'NO DISPONIBLE',
              style: _storeTheme.text.labelMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: _storeTheme.commerceTextSecondary,
              ),
            ),
          ),
        if (_template.showAsk &&
            _product?.productType != ProductType.service) ...[
          const SizedBox(height: 22),
          _buildQuestionBox(inStock: inStock),
        ],
        if (_template.showPromises) ...[
          const SizedBox(height: 28),
          _buildFulfilmentPromises(),
        ],
      ],
    );
  }

  /// «Pregunta por este producto» (2026-10-24), as the HTML store's box
  /// draws it: WhatsApp with the product in the message
  /// ([PublicProductQuestion.message]), or the portal's chat. The HTML
  /// store's sheet adds the questions to tap; here the box leads straight
  /// to each channel.
  Widget _buildQuestionBox({required bool inStock}) {
    final product = _product!;
    final websiteService = context.read<WebsiteService>();
    final commerce = _commerceProjection(product);
    final origin = _publicStoreOrigin(websiteService);
    final chat = whatsappChatUri(
      websiteService.getSetting('whatsapp', ''),
      text: PublicProductQuestion.message(
        title: commerce.title,
        sku: product.sku,
        price: commerce.price > 0
            ? catalogPriceLabel(commerce.price, mode: product.websitePriceMode)
            : '',
        url: origin.isEmpty ? '' : '$origin${publicProductPath(product)}',
      ),
    );
    final theme = _storeTheme;
    final accent = theme.commerceAccent;
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: theme.commerceTextPrimary,
      backgroundColor: theme.surface,
      side: BorderSide(color: theme.commerceLine),
      minimumSize: const Size(0, 46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );
    final whatsApp = chat == null
        ? null
        : OutlinedButton.icon(
            key: const ValueKey('product-ask-whatsapp'),
            onPressed: () {
              Ga4CommerceEvents.instance.contactFromUrl(chat.toString());
              unawaited(launchUrl(chat, mode: LaunchMode.externalApplication));
            },
            style: buttonStyle,
            icon: const Icon(Icons.chat_rounded,
                size: 18, color: Color(0xFF25D366)),
            label: const Text(PublicProductQuestion.whatsAppLabel),
          );
    final portal = OutlinedButton.icon(
      key: const ValueKey('product-ask-chat'),
      onPressed: () =>
          PublicStoreLayout.navigateToHref(context, '/cuenta/chats'),
      style: buttonStyle,
      icon: Icon(Icons.forum_outlined, size: 18, color: accent),
      label: const Text(PublicProductQuestion.chatLabel),
    );
    return Container(
      key: const ValueKey('product-ask-box'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: inStock
            ? theme.softSurface
            : Color.alphaBlend(accent.withValues(alpha: 0.05), theme.surface),
        border: Border.all(
          color: inStock
              ? theme.commerceLine
              : Color.alphaBlend(
                  accent.withValues(alpha: 0.35), theme.commerceLine),
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(Icons.chat_bubble_outline_rounded,
                    size: 20, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _pageText(
                      field: 'ask_title',
                      text: _template.resolvedAskTitle(inStock: inStock),
                      automatic:
                          PublicProductQuestion.defaultTitle(inStock: inStock),
                      placeholder:
                          PublicProductQuestion.defaultTitle(inStock: inStock),
                      style: theme.text.titleSmall?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: theme.commerceTextPrimary,
                        height: 1.35,
                      ),
                      section: WebsiteProductPageSection.buy,
                      stage: (current, value) =>
                          current.copyWith(askTitle: value),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      PublicProductQuestion.lead(inStock: inStock),
                      style: theme.text.bodySmall?.copyWith(
                        fontSize: 13,
                        color: theme.commerceTextSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _InertWhileEditing(
            editing: _canvasEditor != null,
            child: whatsApp == null
                ? portal
                : Row(
                    children: [
                      Expanded(child: whatsApp),
                      const SizedBox(width: 10),
                      Expanded(child: portal),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// Delivery and pickup promises, shown only when the owner configured them.
  ///
  /// These were hardcoded as "Despacho a Chile continental / 3 a 12 días
  /// hábiles" and a literal street address. Both are commercial commitments:
  /// stating them for a store that never agreed to them misleads the customer,
  /// and the address belonged to a different tenant entirely.
  Widget _buildFulfilmentPromises() {
    final promises = _fulfilmentPromises();
    if (promises.isEmpty) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: _storeTheme.commerceLine)),
      ),
      child: Column(
        children: [
          for (var i = 0; i < promises.length; i++)
            _buildInfoTile(
              icon: promises[i].icon,
              title: promises[i].title,
              subtitle: promises[i].subtitle,
              isLast: i == promises.length - 1,
            ),
        ],
      ),
    );
  }

  void _loadCheapestShipping(String tenantId) {
    // Another store's rate is never shown, not even while this one's loads.
    if (_cheapestShippingTenantId != tenantId) {
      _cheapestShippingTenantId = tenantId;
      _cheapestShipping = null;
    }
    final future = _cheapestShippingByTenant.putIfAbsent(
      tenantId,
      () => _fetchCheapestShipping(tenantId),
    );
    unawaited(future.then((value) {
      if (mounted &&
          _cheapestShippingTenantId == tenantId &&
          value != _cheapestShipping) {
        setState(() => _cheapestShipping = value);
      }
    }));
  }

  static Future<PublicShippingPromise?> _fetchCheapestShipping(
    String tenantId,
  ) async {
    try {
      final rows = await Supabase.instance.client.rpc(
        'get_public_online_shipping_tiers',
        params: {'p_tenant_id': tenantId},
      );
      return PublicShippingPromise.fromTiers(rows as List? ?? const []);
    } catch (error) {
      // Read again on the next product page; no promise until then.
      _cheapestShippingByTenant.remove(tenantId);
      debugPrint('[ProductDetailPage] Shipping tiers failed: $error');
      return null;
    }
  }

  List<({IconData icon, String title, String subtitle})> _fulfilmentPromises() {
    final websiteService = context.read<WebsiteService>();
    // While the editor draws the page, its drafts of these texts (a blank
    // one included) are what the page says.
    final editor = _authoringEditor;
    String setting(List<String> keys) {
      for (final key in keys) {
        final saved = websiteService.getSetting(key, '');
        final value = (editor == null
                ? saved
                : editor.getEffectiveSiteSetting(key, saved))
            .trim();
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    final shippingTitle = setting(const ['shipping_promise_title']);
    final shippingDetail = setting(const ['shipping_promise_detail']);
    final pickupDetail = setting(
      const ['pickup_promise_detail', 'contact_address'],
    );

    final promises = <({IconData icon, String title, String subtitle})>[
      if (shippingTitle.isNotEmpty || shippingDetail.isNotEmpty)
        (
          icon: Icons.local_shipping_outlined,
          title: shippingTitle.isEmpty ? 'Despacho' : shippingTitle,
          subtitle: shippingDetail,
        )
      else if (_cheapestShipping case final shipping?)
        (
          icon: Icons.local_shipping_outlined,
          title: 'Despacho a domicilio',
          subtitle: shipping.buyBoxDetailFor(
            switch (_product) {
              final product? => _commerceProjection(product).price,
              null => null,
            },
          ),
        ),
      if (pickupDetail.isNotEmpty)
        (
          icon: Icons.storefront_outlined,
          title: 'Retiro en tienda',
          subtitle: pickupDetail.replaceAll('\n', ', '),
        ),
    ];
    return promises;
  }

  Widget _buildProductDetails({
    required bool isMobile,
    required double horizontalMargin,
  }) {
    // The page keeps the author's line breaks; SEO copy keeps one line.
    final description = storefrontDisplayMultilineText(
      _commerceProjection(_product!)
          .descriptionText
          .replaceAll(RegExp(r'<[^>]+>'), ' '),
    );
    final hasWhatsApp = whatsappDigits(
      context.read<WebsiteService>().getSetting('whatsapp', ''),
    ).isNotEmpty;
    final sheet = _specSheet();

    return Container(
      width: double.infinity,
      color: _storeTheme.surface,
      padding: EdgeInsets.symmetric(vertical: isMobile ? 42 : 54),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1320),
          margin: EdgeInsets.symmetric(horizontal: horizontalMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // «Ver ficha técnica completa» lands here. The store header
              // floats over the page, so the anchor sits above the heading by
              // the header's height plus air; on a phone the heading was left
              // under the header.
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _buildSectionHeading(
                    // A product with nothing technical to say (food, a
                    // souvenir) is not announced as a technical sheet.
                    _template.resolvedSheetTitle(
                      technical:
                          _isLoadingTechnicalSpecs || sheet.hasTechnicalData,
                    ),
                    foreground: _storeTheme.commerceAccent,
                    lineColor: _storeTheme.commerceAccent,
                    editable: (
                      field: 'sheet_title',
                      automatic:
                          _template.copyWith(sheetTitle: '').resolvedSheetTitle(
                                technical: _isLoadingTechnicalSpecs ||
                                    sheet.hasTechnicalData,
                              ),
                      section: WebsiteProductPageSection.sheet,
                      stage: (current, value) =>
                          current.copyWith(sheetTitle: value),
                    ),
                  ),
                  Positioned(
                    top: -96,
                    left: 0,
                    child: SizedBox(key: _specSheetKey, width: 1, height: 1),
                  ),
                ],
              ),
              SizedBox(height: isMobile ? 24 : 32),
              _InertWhileEditing(
                editing: _canvasEditor != null,
                child: ProductSpecSheetView(
                  sheet: sheet,
                  isLoading: _isLoadingTechnicalSpecs,
                  isMobile: isMobile,
                  description: description,
                  onAsk: _askAboutProductAction(),
                  askLabel:
                      hasWhatsApp ? 'Preguntar por WhatsApp' : 'Escríbenos',
                  showOriginNote: _template.showOriginNote,
                  showHelp: _template.showHelp,
                  helpTitle: _template.resolvedHelpTitle(
                    technical: sheet.hasTechnicalData,
                  ),
                  helpText: _template.resolvedHelpText(
                    technical: sheet.hasTechnicalData,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRelatedProducts() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 1180
            ? 4
            : constraints.maxWidth >= 820
                ? 3
                : 2;
        // The tiles stand close together like one wall, as the HTML page's
        // `.related-cards` (2026-10-24).
        final spacing = constraints.maxWidth >= 820 ? 8.0 : 6.0;
        final rowGap = constraints.maxWidth >= 1180
            ? 40.0
            : constraints.maxWidth >= 820
                ? 36.0
                : 28.0;
        final aspectRatio = constraints.maxWidth >= 1180
            ? 0.73
            : constraints.maxWidth >= 820
                ? 0.71
                : 0.66;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeading(
              _template.resolvedRelatedTitle,
              editable: (
                field: 'related_title',
                automatic: WebsiteProductPageTemplate.defaultRelatedTitle,
                section: WebsiteProductPageSection.related,
                stage: (current, value) =>
                    current.copyWith(relatedTitle: value),
              ),
            ),
            const SizedBox(height: 28),
            _InertWhileEditing(
              editing: _canvasEditor != null,
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  childAspectRatio: aspectRatio,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: rowGap,
                ),
                itemCount: _relatedProducts.length,
                itemBuilder: (context, index) {
                  return _buildRelatedProductCard(_relatedProducts[index]);
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// The catalog's card ([CatalogProductCard]), as the HTML page's related
  /// grid draws `ProductCard`.
  Widget _buildRelatedProductCard(Product product) =>
      CatalogProductCard(product: product);

  Widget _buildBreadcrumbLink(String label, String href) {
    return PublicLinkSemantics(
      href: href,
      child: InkWell(
        onTap: () => PublicStoreLayout.navigateToHref(context, href),
        child: Text(
          label,
          style: _storeTheme.text.bodyMedium?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            height: 1.5,
            color: _storeTheme.commerceTextSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildBreadcrumbSeparator() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Icon(
        Icons.chevron_right_rounded,
        size: 16,
        color: _storeTheme.commerceTextMuted,
      ),
    );
  }

  Widget _buildThumbnail({
    required String imageUrl,
    required bool isSelected,
    required double size,
    required VoidCallback onTap,
  }) {
    final tile = _storeTheme.commerceStage;
    return InkWell(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: tile,
          border: Border.all(
            color: isSelected
                ? _storeTheme.commerceTextPrimary
                : Colors.transparent,
            width: isSelected ? 2 : 1,
          ),
        ),
        padding: EdgeInsets.all(isSelected ? 7 : 8),
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(tile, BlendMode.multiply),
          child: Image.network(
            imageUrl,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) {
              return Icon(
                Icons.broken_image_outlined,
                size: 20,
                color: _storeTheme.commerceTextMuted,
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildStockSkuRow({required bool inStock}) {
    final sku = _product!.sku.trim();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: inStock
                ? PublicStoreTheme.success
                : _storeTheme.commerceTextMuted,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Text(
          inStock ? 'En stock' : 'Agotado',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: inStock
                ? PublicStoreTheme.success
                : _storeTheme.commerceTextSecondary,
          ),
        ),
        if (sku.isNotEmpty) ...[
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              'SKU: $sku',
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: _storeTheme.text.labelSmall?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _storeTheme.commerceTextSecondary,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildQuantitySelector({
    required bool canIncrease,
    bool expand = false,
  }) {
    return Container(
      width: expand ? double.infinity : 152,
      constraints: const BoxConstraints(minWidth: 152),
      height: 50,
      decoration: BoxDecoration(
        color: _storeTheme.surface,
        border: Border.all(color: _storeTheme.commerceLine),
      ),
      child: Row(
        children: [
          _buildQuantityButton(
            icon: Icons.remove,
            enabled: _isProductValidated && _quantity > 1,
            onTap: () => setState(() => _quantity--),
          ),
          Expanded(
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.symmetric(
                  vertical: BorderSide(color: _storeTheme.commerceLine),
                ),
              ),
              child: Text(
                '$_quantity',
                style: _storeTheme.text.labelLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _storeTheme.commerceTextPrimary,
                ),
              ),
            ),
          ),
          _buildQuantityButton(
            icon: Icons.add,
            enabled: canIncrease,
            onTap: () => setState(() => _quantity++),
          ),
        ],
      ),
    );
  }

  Widget _buildQuantityButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: SizedBox(
        width: 44,
        height: 50,
        child: Icon(
          icon,
          size: 16,
          color: enabled
              ? _storeTheme.commerceTextPrimary
              : _storeTheme.commerceTextMuted,
        ),
      ),
    );
  }

  Widget _buildBuyNowAction({required bool isMobile}) {
    return SizedBox(
      width: double.infinity,
      height: isMobile ? 52 : 50,
      child: MouseRegion(
        onEnter: _isProductValidated
            ? (_) => PublicStoreLayout.prepareHref(context, '/checkout')
            : null,
        child: OutlinedButton(
          onPressed: _isProductValidated ? _buyNow : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: _storeTheme.commerceAccent,
            backgroundColor: _storeTheme.surface,
            side: BorderSide(color: _storeTheme.commerceLine),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: Text(
            _template.resolvedBuyNowLabel,
            style: const TextStyle(
              fontFamily: null,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  /// The availability/status row, honest about both facts it reports:
  /// purchase authority (last-known-good origin confirmation, bounded) and
  /// the outcome of the most recent refresh. The old single-boolean ternary
  /// showed a green "actualizados" check beside a Reintentar button when a
  /// refresh failed on a still-authorized page.
  Widget _buildAvailabilityStatusRow() {
    final rowState = productAvailabilityRowState(
      validated: _isProductValidated,
      refreshFailed: _productValidationFailed,
    );

    final Widget leading;
    final String message;
    switch (rowState) {
      case ProductAvailabilityRowState.confirmed:
        leading = Icon(
          Icons.check_circle_outline,
          size: 15,
          color: _storeTheme.commerceAccent,
        );
        message = 'Precio y disponibilidad actualizados.';
      case ProductAvailabilityRowState.staleConfirmed:
        leading = Icon(
          Icons.history_toggle_off_rounded,
          size: 15,
          color: _storeTheme.warning,
        );
        message = 'Mostrando la última información confirmada.';
      case ProductAvailabilityRowState.refreshing:
        leading = SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: _storeTheme.commerceTextSecondary,
          ),
        );
        message = 'Actualizando precio y disponibilidad…';
      case ProductAvailabilityRowState.unavailable:
        leading = Icon(
          Icons.cloud_off_outlined,
          size: 15,
          color: _storeTheme.commerceTextSecondary,
        );
        message = 'No pudimos confirmar precio y disponibilidad.';
    }

    return Row(
      children: [
        leading,
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: _storeTheme.text.bodySmall?.copyWith(
              fontSize: 12,
              color: _storeTheme.commerceTextSecondary,
            ),
          ),
        ),
        if (_productValidationFailed)
          TextButton(
            onPressed: () => unawaited(_loadProduct()),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Reintentar'),
          ),
      ],
    );
  }

  /// A service's buy column: the services page's booking button, with a
  /// message that names the service and its price as the store says it
  /// (`_ServiceBooking` of the HTML store).
  Widget _buildServiceBooking() {
    final product = _product!;
    final websiteService = context.read<WebsiteService>();
    final commerce = _commerceProjection(product);
    final action = websiteService.catalogPresentationRegistry
        .forCatalogRoot(WebsiteCatalogRoot.services)
        ?.heroAction;
    final label = (action?.label.trim().isNotEmpty ?? false)
        ? action!.label.trim()
        : WebsiteProductPageTemplate.serviceBookLabel;
    final origin = _publicStoreOrigin(websiteService);
    final chat = whatsappChatUri(
      websiteService.getSetting('whatsapp', ''),
      text: 'Hola, quiero agendar ${commerce.title} '
          '(${catalogPriceLabel(commerce.price, mode: product.websitePriceMode)})'
          '${origin.isEmpty ? '' : ': $origin${publicProductPath(product)}'}',
    );
    final href = action?.href.trim() ?? '';
    final VoidCallback? onPressed = chat != null
        ? () {
            Ga4CommerceEvents.instance.contactFromUrl(chat.toString());
            unawaited(launchUrl(chat, mode: LaunchMode.externalApplication));
          }
        : href.isNotEmpty
            ? () => PublicStoreLayout.navigateToHref(context, href)
            : null;
    if (onPressed == null) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _storeTheme.commerceAccent,
          foregroundColor: _storeTheme.onCommerceAccent,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
        label: Text(label),
      ),
    );
  }

  Widget _buildCartAction({
    required bool inCart,
    required double width,
  }) {
    // The confirmation banner sits at the bottom of the viewport, which on a
    // tall product page is nowhere near the button the visitor just pressed —
    // easy to miss entirely, and then they press again. The control itself
    // also acknowledges the click, right where the eye already is.
    final justAdded = _justAddedToCart;
    return SizedBox(
      key: _cartActionKey,
      width: width,
      height: 50,
      child: FilledButton.icon(
        onPressed: _isProductValidated ? _addToCart : null,
        style: FilledButton.styleFrom(
          backgroundColor:
              justAdded ? _storeTheme.success : _storeTheme.commerceAccent,
          foregroundColor:
              justAdded ? _storeTheme.onSuccess : _storeTheme.onCommerceAccent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        icon: Icon(
          justAdded
              ? Icons.check_circle_outline_rounded
              : Icons.shopping_cart_outlined,
          size: 17,
        ),
        label: Text(
          justAdded
              ? 'Agregado al carrito'
              : inCart
                  ? 'Añadir otra unidad'
                  : _template.resolvedAddToCartLabel,
          style: const TextStyle(
            fontFamily: null,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildInfoTile({
    required IconData icon,
    required String title,
    required String subtitle,
    bool isLast = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isLast ? Colors.transparent : _storeTheme.commerceLine,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.circle,
              size: 8,
              color: _storeTheme.commerceAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: _storeTheme.text.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _storeTheme.commerceTextPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: _storeTheme.text.bodySmall?.copyWith(
                    fontSize: 13,
                    color: _storeTheme.commerceTextSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            icon,
            size: 18,
            color: _storeTheme.commerceTextSecondary,
          ),
        ],
      ),
    );
  }

  /// Reads the template this build draws and whether Edit shows this page:
  /// the editor's draft while Edit or Preview has the page in front, else the
  /// site's saved template.
  void _followTemplate() {
    ({bool edit, bool authoring, String raw, String promises})? editor;
    try {
      editor = context.select<WebsiteEditModeProvider,
          ({bool edit, bool authoring, String raw, String promises})>(
        (provider) => (
          edit: provider.isEditMode,
          authoring: provider.isEditMode || provider.isPreviewMode,
          raw: provider.getEffectiveSiteSetting(
            websiteProductPageTemplateSettingKey,
            '',
          ),
          // The site texts the buy column shows, so their drafts redraw it.
          promises: [
            for (final key in _promiseSettingKeys)
              provider.getEffectiveSiteSetting(key, '\u0000'),
          ].join('\u0001'),
        ),
      );
    } catch (_) {
      // A standalone public storefront has no editor.
      editor = null;
    }
    // A route pushed over this page keeps it mounted with its tickers off:
    // it is not the page on the canvas then.
    final inFront = TickerMode.of(context);
    if (editor != null && editor.authoring) {
      _template = WebsiteProductPageTemplate.decode(editor.raw);
      final provider = context.read<WebsiteEditModeProvider>();
      _authoringEditor = inFront ? provider : null;
      _canvasEditor = editor.edit && inFront ? provider : null;
      return;
    }
    _authoringEditor = null;
    _canvasEditor = null;
    var raw = '';
    try {
      raw = context
          .read<WebsiteService>()
          .getSetting(websiteProductPageTemplateSettingKey);
    } catch (_) {}
    _template = WebsiteProductPageTemplate.decode(raw);
  }

  /// Tells the editor this product page is on the canvas (Edit or Preview),
  /// or that it no longer is, after the frame.
  void _describeCanvas(WebsiteProductCanvasContext? canvas) {
    final editor = canvas == null ? null : _authoringEditor;
    if (editor == null && _publishedCanvasEditor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final previous = _publishedCanvasEditor;
      if (previous != null && !identical(previous, editor)) {
        previous.releaseProductCanvas(this);
      }
      _publishedCanvasEditor = editor;
      editor?.publishProductCanvas(canvas!, publisher: this);
    });
  }

  /// [child] as a section of the product page on the canvas: selected on a
  /// tap, with its name, like a block. As is anywhere else.
  Widget _canvasSection(WebsiteProductPageSection section, Widget child) {
    if (_canvasEditor == null) return child;
    final target = WebsiteProductSectionTarget(section);
    return WebsiteEditorSelectableSurface(
      key: ValueKey('product-section-${target.selectionId}'),
      selectionId: target.selectionId,
      label: section.label,
      semanticsLabel: '${section.label} de la ficha de producto',
      child: child,
    );
  }

  /// A text of the template written on the page in Edit (staged into the
  /// editor's draft, saved by its «Guardar»); plain text anywhere else.
  Widget _pageText({
    required String field,
    required String text,
    required String placeholder,
    required TextStyle? style,
    required WebsiteProductPageSection section,
    required _TemplateEdit stage,
    bool uppercase = false,
    String? automatic,
  }) {
    final editor = _canvasEditor;
    if (editor == null) {
      return Text(uppercase ? text.toUpperCase() : text, style: style);
    }
    final target = WebsiteProductSectionTarget(section);
    return InlineEditableTextV2(
      key: ValueKey('product-inline-$field'),
      text: text,
      baseStyle: style,
      isEditMode: true,
      placeholder: placeholder,
      fieldKey: 'product-page-$field',
      toolbarPreset: TextToolbarPreset.textOnly,
      allowWidthResize: false,
      editorPadding: EdgeInsets.zero,
      displayTransform: uppercase ? (value) => value.toUpperCase() : null,
      maxLines: 2,
      onSessionStart: () {
        if (editor.selectedBlockId != target.selectionId) {
          editor.selectBlock(target.selectionId);
        }
        return target;
      },
      onSessionCommit: (session, commit) {
        if (commit.text == text) return true;
        final value = commit.text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
        editor.stageProductPageTemplate(
          stage(
            editor.effectiveProductPageTemplate,
            automatic != null && value == automatic ? '' : value,
          ),
        );
        return true;
      },
      onSessionCancel: (_) {},
    );
  }

  Widget _buildSectionHeading(
    String title, {
    Color? foreground,
    Color? lineColor,
    ({
      String field,
      String automatic,
      WebsiteProductPageSection section,
      _TemplateEdit stage,
    })? editable,
  }) {
    final effectiveForeground = foreground ?? _storeTheme.commerceTextPrimary;
    final effectiveLineColor = lineColor ?? _storeTheme.commerceAccent;
    final style = _storeTheme.text.headlineMedium?.copyWith(
      fontSize: 28,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
      color: effectiveForeground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (editable != null && _canvasEditor != null)
          _pageText(
            field: editable.field,
            text: title,
            placeholder: editable.automatic,
            style: style,
            uppercase: true,
            section: editable.section,
            stage: editable.stage,
            // Written back as the page's own words, it stays automatic.
            automatic: editable.automatic,
          )
        else
          Text(title.toUpperCase(), style: style),
        const SizedBox(height: 10),
        Container(
          width: 72,
          height: 2,
          color: effectiveLineColor,
        ),
      ],
    );
  }
}

/// The site settings the buy column's delivery and pickup promises read.
const _promiseSettingKeys = [
  'shipping_promise_title',
  'shipping_promise_detail',
  'pickup_promise_detail',
  'contact_address',
];

/// [child] drawn as the customer sees it but not usable on the editor's
/// canvas: no pointer and no keyboard focus reach it, so a tap selects the
/// section and nothing is bought or opened while editing. The same widgets in
/// both states, so nothing inside is rebuilt from scratch when Edit ends.
class _InertWhileEditing extends StatelessWidget {
  const _InertWhileEditing({required this.editing, required this.child});

  final bool editing;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
        excluding: editing,
        child: IgnorePointer(ignoring: editing, child: child),
      );
}

/// A change to the product page template from a text written on the page:
/// the template as it is now, with [value] in its place.
typedef _TemplateEdit = WebsiteProductPageTemplate Function(
  WebsiteProductPageTemplate current,
  String value,
);
