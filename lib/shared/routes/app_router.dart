import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';

import '../access/erp_access.dart';
import '../widgets/copyable_text_scope.dart';
import '../widgets/deferred_load_notice.dart';
import '../widgets/main_layout.dart';
import '../widgets/erp_authorization_gate.dart';
import '../widgets/erp_notice.dart';
import '../pages/auth_callback_page.dart';
import '../pages/app_link_landing_page.dart';
import '../../modules/mail/pages/mail_inbox_page.dart' as mail;
import '../../modules/mail/work/mail_mode.dart';
import '../../modules/mail/work/mail_work_page.dart' as mail_work;
import '../../modules/mail/work/mail_oauth_return.dart';
import '../../modules/storage/pages/storage_page.dart' as storage;
import '../../modules/hr/payroll/payment_workspace/payroll_payment_workspace_models.dart';
import '../../modules/purchases/models/purchase_invoice_draft_seed.dart';
import '../../public_store/widgets/persistent_editor_shell.dart';
import 'public_store_shell_page.dart';
import '../services/auth_service.dart';
import '../services/deferred_load_failure.dart';
// ERP / Admin Modules (Deferred to reduce initial bundle size)
import 'workspace_page_key.dart';
import 'route_exit_guard.dart';
import 'erp_routes_barrel.dart' deferred as erp
    show
        AcceptInvitationPage,
        AccountFormPage,
        AccountListPage,
        AnalyticsDashboardPage,
        AppearanceSettingsPage,
        AttendancesPage,
        BackupManagementPage,
        BikeRecordPage,
        BalanceSheetPage,
        BankReconciliationPage,
        BikeBrandsPage,
        BluetoothScannerPage,
        BusinessHoursSettingsPage,
        BrandFormPage,
        BrandListPage,
        BrandPage,
        CashAheadPage,
        CashCountPage,
        CashPage,
        CategoryFormPage,
        ChatReviewPage,
        ClientLogbookPage,
        CompanySettingsPage,
        CustomerBikeDirectoryPage,
        CustomerFormPage,
        CustomerListPage,
        CustomerQuoteDetailPage,
        CustomerQuotesPage,
        DashboardScreen,
        DayClosePage,
        EmployeeChatPage,
        EmployeeDetailPage,
        EmployeeListPage,
        EditExpensePage,
        ExpenseCategoriesPage,
        ExpenseDetailPage,
        ExpenseFormPage,
        ExpenseListPage,
        ExpenseSheetPage,
        ExpensesPage,
        F29DashboardPage,
        FactoryResetPageNew,
        FinancialReportsHubPage,
        GenericWebToolPage,
        GoogleSheetsModulePage,
        HierarchicalCategoryPage,
        IncomeStatementPage,
        IntelligentPurchasingWorkspacePage,
        IntegrationsPage,
        InvoiceFormPage,
        InvoiceListPage,
        InvoicePaymentPage,
        JobStatusesPage,
        JobSubjectsPage,
        JournalEntryFormPage,
        JournalEntryListPage,
        KeyboardScannerPage,
        KioskModePage,
        LabelPrinterPage,
        LoginScreen,
        MechanicJobFormPage,
        PhoneIntakePage,
        QuickReviewPage,
        JobReceptionPage,
        MedicalLeavesPage,
        MonthReviewPage,
        MyProfilePage,
        NavigationManagementPage,
        NewExpensePage,
        NewScreenGate,
        NiimbotSettingsPage,
        NoticesHerePage,
        NotificationSettingsPage,
        NotionModulePage,
        OnlineOrdersPage,
        POSCartPage,
        POSDashboardPage,
        POSPaymentPage,
        POSReceiptPage,
        PageManagementPage,
        PaymentMethodsSettingsPage,
        PaymentTerminalsSettingsPage,
        PayrollRedesignRoute,
        PayrollReconciliationPage,
        MetaSettingsPage,
        ShippingZonesPage,
        WhatsAppSettingsPage,
        PaymentDetailPage,
        PaymentEditPage,
        PaymentsPage,
        PegasTablePage,
        ProductDuplicatesPage,
        ProductSheetDoubtsPage,
        ProductFormPage,
        ProductFormSection,
        ProductType,
        InventoryCatalogScope,
        WebsiteCatalogPage,
        CatalogWorkspaceTab,
        ProductImportPage,
        ProblemReportsPage,
        ProductListPage,
        ProductMergePage,
        ProductSetConversionPage,
        ServiceListPage,
        ServicePricesPage,
        PurchaseInvoiceExitGuard,
        PurchaseInvoiceFormPage,
        PurchaseInvoiceListPage,
        PurchasePage,
        PurchasesPage,
        PurchasePaymentDetailPage,
        PurchasePaymentEditPage,
        PurchasePaymentFormPage,
        PurchasePaymentsListPage,
        PurchaseReceiptDetailPage,
        PhoneLinkAcceptPage,
        PhoneSignInPage,
        ShopComputersPage,
        PhoneLinksPage,
        RemoteScannerPage,
        ResetPasswordScreen,
        SalesByCustomerPage,
        SalesByProductDetailPage,
        SalesByProductPage,
        SalesReportsPage,
        SeoSettingsPage,
        SettingsPage,
        ShiftPlanningPage,
        StockCartPage,
        StockNeedsPage,
        ShopManualPage,
        SpokeLengthCalculatorPage,
        SpreadsheetDashboardPage,
        SpreadsheetEditorExitGuard,
        SpreadsheetEditorPage,
        StockCountPage,
        StockMovementsPage,
        SupplierBoxPage,
        SupplierFormPage,
        SupplierDetailPage,
        SupplierListPage,
        UserManagementPage,
        WebsiteManagementPage,
        WebsiteDestinationManagementPage,
        WebsitePresencePage,
        WebsiteSettingsPage,
        WhatsAppWebModulePage,
        WheelBuilderWizardPage,
        WheelHubsPage,
        WheelRimsPage,
        WheelSpokesPage,
        WorkerHomePage,
        WorkerLoginPage,
        WorkerPasswordResetPage,
        WorkshopCalendarPage,
        WorkshopCustomerNoticesPage,
        WorkshopMetricsPage,
        WorkspaceDemoPage;

// WebView Modules (Deferred via barrel)
// import '../../modules/webview_modules/webview_modules.dart'; // Already in barrel

// Public Store Pages
import '../../public_store/pages/public_home_page.dart';
import '../../public_store/pages/product_catalog_page.dart';
import '../../public_store/pages/product_detail_page.dart';
import '../../public_store/pages/cart_page.dart';
import '../../public_store/pages/checkout_page.dart';
import '../../public_store/pages/order_confirmation_page.dart';
import '../../public_store/pages/customer_auth_page.dart';

import '../../public_store/pages/customer_profile_page.dart';
import '../../public_store/pages/customer_addresses_page.dart';
import '../../public_store/pages/customer_orders_page.dart';
import '../../public_store/pages/customer_bikes_page.dart';
import '../../public_store/pages/customer_service_history_page.dart';
import '../../public_store/pages/android_app_download_page.dart';
import '../../public_store/pages/dynamic_website_page.dart';
import '../../public_store/pages/static_policy_page.dart';
import '../../public_store/pages/customer_chat_hub_page.dart';
import '../../public_store/pages/customer_dashboard_page.dart';
import '../../public_store/widgets/erp_mounted_storefront_scope_boundary.dart';
import '../../public_store/widgets/public_store_layout.dart';
import '../../public_store/utils/product_url.dart';
import '../../public_store/services/public_inventory_service.dart';
import '../../public_store/services/public_store_scroll_state.dart';
import '../../modules/shop_computer/widgets/shop_private_gate.dart';
import '../../modules/website/services/website_service.dart';
import '../../modules/website/widgets/website_editor_navigation_guard.dart';
import '../utils/mercadopago_reference.dart';

String invitationTokenFromUri(Uri uri) {
  final fragment = uri.fragment;
  if (fragment.isNotEmpty) {
    try {
      final normalized =
          fragment.startsWith('?') ? fragment.substring(1) : fragment;
      final token = Uri.splitQueryString(normalized)['token']?.trim();
      if (token != null && token.isNotEmpty) {
        return token;
      }
    } on FormatException {
      return '';
    }
  }

  return '';
}

class _EnsurePublicStoreScrollState extends StatelessWidget {
  final Widget child;

  const _EnsurePublicStoreScrollState({required this.child});

  @override
  Widget build(BuildContext context) {
    PublicStoreScrollState? existing;
    try {
      existing = context.read<PublicStoreScrollState>();
    } on ProviderNotFoundException {
      existing = null;
    }

    if (existing != null) return child;

    // In the store build (`main_store.dart`) this is already provided globally.
    // In the ERP build, store routes are mounted under the ERP router, so we
    // ensure the provider exists to avoid runtime crashes.
    return Provider(
      create: (_) => PublicStoreScrollState(),
      child: child,
    );
  }
}

// Helper wrapper for public store pages
class PublicStoreWrapper extends StatelessWidget {
  final Widget child;
  final bool enablePageViewScrolling;

  const PublicStoreWrapper({
    super.key,
    required this.child,
    this.enablePageViewScrolling = true,
  });

  @override
  Widget build(BuildContext context) {
    return _EnsurePublicStoreScrollState(
      child: PublicStoreLayout(
        enablePageViewScrolling: enablePageViewScrolling,
        child: child,
      ),
    );
  }
}

/// Cada página es su propia zona de texto copiable (`CopyableTextScope`).
///
/// La tienda vista desde el ERP (`/tienda/…`, que es también el lienzo del
/// editor del sitio) queda fuera: tiene que comportarse como la tienda
/// pública, y en el editor un arrastre mueve bloques, no marca texto.
Widget _routedPageSurface(GoRouterState state, Widget child) {
  if (state.uri.path.startsWith('/tienda')) return child;
  return CopyableTextScope(child: child);
}

// Helper function to create pages without transitions
Page<dynamic> _buildPageWithNoTransition(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  // The same concrete route keeps its key, so back navigation restores the
  // previous widget state instead of rebuilding it.
  return NoTransitionPage<void>(
    key: workspacePageKey(state),
    child: _routedPageSurface(state, child),
  );
}

Page<dynamic> _buildShellPage(
  String key,
  Widget child,
) =>
    buildPublicStoreShellPage(key, child);

class _PublicStoreShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  final String currentPath;
  final AuthService authService;

  const _PublicStoreShell({
    required this.navigationShell,
    required this.currentPath,
    required this.authService,
  });

  Future<void> _loadStoreData(
    BuildContext context,
    String tenantId,
  ) async {
    final websiteService = context.read<WebsiteService>();
    final inventoryService = context.read<PublicInventoryService>();
    websiteService.preloadPublicStoreFromSynchronousCache(tenantId);
    final websiteLoad = websiteService.loadPublicStoreDataUnified(
      tenantId,
      forceRefresh: true,
    );
    unawaited(
      websiteLoad.catchError((Object error) {
        debugPrint('⚠️ [ERP Store Shell] Website load failed: $error');
      }),
    );

    // The ERP-mounted editor has no PublicStoreBootstrap. Await the same
    // publication boundary here so its first visible menu cannot appear empty
    // merely because the category cache has not been populated yet.
    await inventoryService.getCategoriesForTenant(tenantId: tenantId);
  }

  @override
  Widget build(BuildContext context) {
    final disablePageViewScrolling =
        currentPath.startsWith('/tienda/cuenta/chats/');

    return ErpMountedStorefrontScopeBoundary(
      authService: authService,
      onTenantReady: (tenantId) => _loadStoreData(context, tenantId),
      child: PersistentEditorShell(
        child: _EnsurePublicStoreScrollState(
          child: PublicStoreLayout(
            enablePageViewScrolling: !disablePageViewScrolling,
            backNavigationIntent: WebsiteEditorNavigationIntent.leaveEditor,
            child: navigationShell,
          ),
        ),
      ),
    );
  }
}

class AppRouter {
  /// Una dirección que ninguna ruta reconoce.
  static const missingPath = '/:direccion(.*)';

  static GoRouter createRouter(
    AuthService authService, {
    String? initialLocationOverride,
    bool forcePublicStoreHost = false,
  }) {
    PublicStoreRuntimeConfig.isErpMounted = !forcePublicStoreHost;

    // For public store on web: DON'T override initialLocation
    // Let GoRouter read from the browser URL (important for MercadoPago redirects)
    // For ERP: Start at /login if not overridden
    final String? effectiveInitialLocation;
    if (initialLocationOverride != null) {
      effectiveInitialLocation = initialLocationOverride;
    } else if (forcePublicStoreHost && kIsWeb) {
      // On web public store: let browser URL determine initial route
      effectiveInitialLocation = null;
    } else if (forcePublicStoreHost) {
      // On non-web public store: default to home
      effectiveInitialLocation = '/';
    } else {
      // ERP: default to login
      effectiveInitialLocation = '/login';
    }

    debugPrint(
        '🧭 [Router] Creating router with initialLocation: $effectiveInitialLocation, forcePublicStoreHost: $forcePublicStoreHost, kIsWeb: $kIsWeb');

    final purchaseInvoiceExitScope = Object();
    Object purchaseInvoiceExitKey(GoRouterState state) =>
        (purchaseInvoiceExitScope, state.pageKey);
    Future<bool> guardPurchaseInvoiceExit(
      BuildContext _,
      GoRouterState state,
    ) async {
      await erp.loadLibrary();
      return erp.PurchaseInvoiceExitGuard.canExit(
        purchaseInvoiceExitKey(state),
      );
    }

    // La pega con algo sin guardar pregunta antes de que cualquier
    // navegación la saque de su ruta (barra lateral, aviso, enlace), no sólo
    // con «atrás» (2026-11-30, `RouteExitGuard`).
    final jobFormExitScope = Object();
    Object jobFormExitKey(GoRouterState state) =>
        (jobFormExitScope, state.pageKey);
    Future<bool> guardJobFormExit(BuildContext _, GoRouterState state) =>
        RouteExitGuard.canExit(jobFormExitKey(state));

    final router = GoRouter(
      initialLocation: effectiveInitialLocation,
      debugLogDiagnostics: false,
      // Only use refreshListenable on ERP (admin) routes
      // On public store, auth changes shouldn't cause route refreshes
      // This prevents the bug where authService.notifyListeners() causes unwanted navigation to /
      refreshListenable: forcePublicStoreHost ? null : authService,
      redirect: (context, state) {
        // Debug: redirect called
        if (authService.isInitializing) {
          return null;
        }

        // --------------------------------------------------------------------
        // MercadoPago return safety net
        // --------------------------------------------------------------------
        // In some cases MercadoPago may return to the site root (/) with query
        // parameters like external_reference/payment_id instead of our expected
        // /pedido/:id route. If we can infer the order id, redirect to the
        // order confirmation page so users don't end up on the homepage.
        // NOTE: Some hosting/browser flows may put params into the URL fragment
        // (e.g. https://site/#/?external_reference=...&collection_status=approved)
        // so we fall back to parsing fragment query parameters when needed.
        final Map<String, String> qp = () {
          final direct = state.uri.queryParameters;
          if (direct.isNotEmpty) return direct;

          final fragment = state.uri.fragment;
          if (fragment.isEmpty) return const <String, String>{};

          final qIndex = fragment.indexOf('?');
          if (qIndex < 0 || qIndex == fragment.length - 1) {
            return const <String, String>{};
          }

          final queryString = fragment.substring(qIndex + 1);
          try {
            return Uri.splitQueryString(queryString);
          } catch (_) {
            return const <String, String>{};
          }
        }();
        final externalReference =
            qp['external_reference'] ?? qp['externalReference'];
        final orderIdFromQuery =
            qp['pedido'] ?? qp['order'] ?? qp['order_id'] ?? qp['orderId'];
        final inferredOrderId =
            mercadoPagoOrderIdFromExternalReference(externalReference) ??
                mercadoPagoOrderIdFromExternalReference(orderIdFromQuery);

        String normalizePaymentStatus() {
          final explicit = qp['status'];
          if (explicit != null && explicit.isNotEmpty) return explicit;

          final collectionStatus =
              (qp['collection_status'] ?? qp['collectionStatus'] ?? '')
                  .toLowerCase();
          switch (collectionStatus) {
            case 'approved':
              return 'success';
            case 'pending':
            case 'in_process':
              return 'pending';
            case 'rejected':
            case 'cancelled':
              return 'failure';
          }

          final genericStatus =
              (qp['payment_status'] ?? qp['paymentStatus'] ?? '').toLowerCase();
          switch (genericStatus) {
            case 'approved':
              return 'success';
            case 'pending':
            case 'in_process':
              return 'pending';
            case 'rejected':
            case 'cancelled':
              return 'failure';
          }

          return '';
        }

        final path = state.uri.path;
        final isAlreadyOnOrder =
            path.startsWith('/pedido/') || path.startsWith('/tienda/pedido/');
        final isHomeLike =
            path == '/' || path == '/tienda' || path == '/tienda/';
        if (!isAlreadyOnOrder && isHomeLike && inferredOrderId != null) {
          final normalizedStatus = normalizePaymentStatus();
          final nextQp = Map<String, String>.from(qp);
          if (normalizedStatus.isNotEmpty) {
            nextQp['status'] = normalizedStatus;
          }

          // Prefer clean URLs on the public store.
          final destinationPath = normalizedStatus == 'failure'
              ? '/checkout'
              : '/pedido/$inferredOrderId';

          final destination = Uri(
            path: destinationPath,
            queryParameters: nextQp.isEmpty ? null : nextQp,
          ).toString();
          debugPrint(
              '🎯 [Router] MercadoPago return detected on home. Redirecting to: $destination');
          return destination;
        }

        // Treat any customer-facing path as public (clean + legacy, with slug support)
        bool isPublicPath(String path) {
          if (path == '/' || path.isEmpty) return true;

          // Common public prefixes (clean + legacy)
          const publicPrefixes = [
            '/auth/callback',
            '/app/open',
            '/productos',
            '/servicios',
            '/producto',
            '/carrito',
            '/checkout',
            '/pedido',
            '/contacto',
            '/cuenta',
            '/pagina',
            '/tienda',
            '/shop', // Legacy Google Merchant URLs
            // Policy pages (clean URLs)
            '/nosotros',
            '/terminos',
            '/privacidad',
            '/devoluciones',
            '/envios',
          ];

          for (final prefix in publicPrefixes) {
            if (path == prefix || path.startsWith('$prefix/')) {
              return true;
            }
          }
          return false;
        }

        final isPublicRoute = isPublicPath(path);

        // --------------------------------------------------------------------
        // ERP PREVIEW MODE: Prefer legacy /tienda/* URLs
        // --------------------------------------------------------------------
        // In the ERP app (localhost/ERP domain), the public store is mounted
        // under /tienda to keep it isolated from '/' (dashboard/login) and to
        // support module-scoped keep-alive.
        // If any clean public route is hit (e.g. header links loaded from DB),
        // redirect to the /tienda/* equivalent.
        if (!forcePublicStoreHost) {
          final p = state.uri.path;
          const policyPaths = {
            '/nosotros',
            '/terminos',
            '/privacidad',
            '/devoluciones',
            '/envios',
          };

          // Keep policy pages as clean URLs (they are part of the shell).
          if (!policyPaths.contains(p)) {
            String? legacyPath;

            if (p == '/productos' ||
                p.startsWith('/productos/') ||
                p == '/servicios' ||
                p.startsWith('/servicios/')) {
              legacyPath = Uri.parse(
                normalizePublicCatalogRouteForRuntime(
                  p,
                  isErpMounted: true,
                ),
              ).path;
            }
            if (p == '/carrito') legacyPath = '/tienda/carrito';
            if (p == '/checkout') legacyPath = '/tienda/checkout';
            if (p == '/contacto') legacyPath = '/tienda/contacto';

            if (p == '/cuenta' || p.startsWith('/cuenta/')) {
              legacyPath = '/tienda$p';
            }
            if (p.startsWith('/producto/') || p.startsWith('/pedido/')) {
              legacyPath = '/tienda$p';
            }
            if (p.startsWith('/pagina/')) {
              legacyPath = '/tienda$p';
            }

            // Don't rewrite /shop/* Google Merchant legacy URLs.
            if (p.startsWith('/shop/')) {
              legacyPath = null;
            }

            if (legacyPath != null && legacyPath != p) {
              final qp2 = state.uri.queryParameters;
              final destination = Uri(
                path: legacyPath,
                queryParameters: qp2.isEmpty ? null : qp2,
              ).toString();
              debugPrint(
                  '🧭 [Router] ERP public-store rewrite: $p -> $destination');
              return destination;
            }
          }
        }

        // Public store host (vinabike-store.web.app): ONLY allow public routes
        // Customer auth on store is for orders/addresses, NOT for ERP access
        if (forcePublicStoreHost) {
          // FIX: Redirect legacy ERP paths (/tienda/*) to clean paths
          // This catches defaults like '/tienda/productos' and rewrites to '/productos'
          if (path.startsWith('/tienda/')) {
            final newPath = path.replaceFirst('/tienda', '');
            final qp = state.uri.queryParameters;
            final destination = Uri(
              path: newPath,
              queryParameters: qp.isEmpty ? null : qp,
            ).toString();
            debugPrint(
                '🔄 [Router] Redirecting legacy path: $path -> $destination');
            return destination;
          }

          // If somehow a non-public path sneaks in, send to home (should be rare)
          if (!isPublicRoute) {
            return '/';
          }
          return null;
        }

        if (authService.isPasswordRecovery &&
            state.uri.path != '/reset-password') {
          return '/reset-password';
        }

        // --------------------------------------------------------------------
        // ERP DOMAIN PROTECTION: Redirect root '/' to login/dashboard
        // --------------------------------------------------------------------
        // The ERP domain should NEVER show the public store home page at root.
        // It must always redirect to the application interface.
        if (state.uri.path == '/') {
          return authService.isAuthenticated ? '/dashboard' : '/login';
        }

        final isLoggedIn = authService.isAuthenticated;

        // Allow access to public store routes without authentication
        if (isPublicRoute) {
          return null;
        }

        final loggingIn = state.matchedLocation == '/login';
        final workerLoggingIn = state.matchedLocation == '/worker/login';
        final workerResettingPassword =
            state.matchedLocation == '/worker/password-reset';
        final workerRoute = state.uri.path == '/worker' ||
            state.uri.path.startsWith('/worker/');
        final resettingPassword = state.matchedLocation == '/reset-password';
        final acceptingInvitation =
            state.matchedLocation == '/accept-invitation';

        // Allow access to password reset and invitation acceptance without authentication
        if (resettingPassword || acceptingInvitation) {
          return null;
        }

        if (workerLoggingIn) {
          if (isLoggedIn &&
              authService.isAccessProfileLoaded &&
              authService.isWorker) {
            return authService.workerMustResetPassword
                ? '/worker/password-reset'
                : '/worker';
          }
          return null;
        }

        if (workerRoute) {
          if (!isLoggedIn) {
            return '/worker/login';
          }
          if (authService.isAccessProfileLoaded && !authService.isWorker) {
            return '/worker/login?error=access_denied';
          }
          if (authService.isAccessProfileLoaded &&
              authService.isWorker &&
              authService.workerMustResetPassword &&
              !workerResettingPassword) {
            return '/worker/password-reset';
          }
          if (authService.isAccessProfileLoaded &&
              authService.isWorker &&
              !authService.workerMustResetPassword &&
              workerResettingPassword) {
            return '/worker';
          }
          return null;
        }

        // Admin/ERP routes require authentication
        if (!isLoggedIn && !loggingIn) {
          return '/login';
        }

        // ============================================================================
        // STAFF-ONLY GUARD: Block non-staff users from ERP routes
        // ============================================================================
        // If user is logged in but NOT a staff member (no user_profiles entry),
        // they cannot access ERP routes. Redirect them to login with error.
        // IMPORTANT: Only block AFTER staff profile check completes to avoid loops.
        if (isLoggedIn &&
            authService.isStaffProfileLoaded &&
            !authService.isStaff &&
            !loggingIn) {
          debugPrint(
              '🚫 [Router] Non-staff user blocked from ERP route: ${state.uri.path}');
          return '/login?error=access_denied';
        }

        // Redirect logged-in STAFF users from login to dashboard
        // Only redirect after staff profile is confirmed loaded
        if (isLoggedIn &&
            authService.isStaffProfileLoaded &&
            authService.isStaff &&
            loggingIn) {
          return '/dashboard';
        }

        return null;
      },
      routes: [
        // ========================================
        // AUTH CALLBACK ROUTE (Public)
        // Prevents router redirects from stripping OAuth query params.
        // ========================================
        GoRoute(
          path: '/auth/callback',
          builder: (context, state) => const AuthCallbackPage(),
        ),

        GoRoute(
          path: '/app/open',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            AppLinkLandingPage(uri: state.uri),
          ),
        ),

        // ========================================
        // PUBLIC STORE ROUTES (Clean URLs)
        // Each route wraps its page with PublicStoreWrapper
        // ========================================

        // Public Store Home (clean URL)
        GoRoute(
          path: '/',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: PublicHomePage()),
          ),
        ),

        // Product Catalog (clean URL)
        GoRoute(
          path: '/productos',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: ProductCatalogPage()),
          ),
        ),

        GoRoute(
          path: '/productos/categoria/:category',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: ProductCatalogPage()),
          ),
        ),

        // A category's page for a measure or a brand (2026-10-23).
        GoRoute(
          path: '/productos/categoria/:category/:landing',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: ProductCatalogPage()),
          ),
        ),

        GoRoute(
          path: '/servicios',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: ProductCatalogPage()),
          ),
        ),

        GoRoute(
          path: '/servicios/categoria/:category',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: ProductCatalogPage()),
          ),
        ),

        // Canonical product detail. The ERP redirect above mounts this same
        // route under /tienda while the standalone store keeps the clean URL.
        GoRoute(
          path: '/productos/:slug/:sku',
          pageBuilder: (context, state) {
            final sku = state.pathParameters['sku']!;
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: ProductDetailPage(productId: 'sku:$sku'),
              ),
            );
          },
        ),

        // UUID/legacy product detail. ProductDetailPage upgrades it to the
        // canonical readable route after resolving the product.
        GoRoute(
          path: '/productos/:id',
          pageBuilder: (context, state) {
            final productId = state.pathParameters['id']!;
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: ProductDetailPage(productId: productId),
              ),
            );
          },
        ),

        // Legacy product detail (clean URL)
        GoRoute(
          path: '/producto/:id',
          pageBuilder: (context, state) {
            final productId = state.pathParameters['id']!;
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: ProductDetailPage(productId: productId),
              ),
            );
          },
        ),

        // Legacy /shop/:slug route for Google Merchant indexed URLs
        GoRoute(
          path: '/shop/:slug',
          pageBuilder: (context, state) {
            final slug = state.pathParameters['slug'] ?? '';
            debugPrint('🔗 [Router] Legacy /shop/ URL detected: $slug');

            String productId = slug;
            final skuMatch = RegExp(r'^[sS]?(\d+)').firstMatch(slug);
            if (skuMatch != null) {
              final sku = skuMatch.group(0)!.toUpperCase();
              productId = 'sku:$sku';
              debugPrint(
                  '🔗 [Router] Extracted SKU: $sku -> productId: $productId');
            } else {
              debugPrint('🔗 [Router] Could not extract SKU from slug: $slug');
            }

            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: ProductDetailPage(productId: productId),
              ),
            );
          },
        ),

        // Shopping Cart (clean URL)
        GoRoute(
          path: '/carrito',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CartPage()),
          ),
        ),

        // Checkout (clean URL)
        GoRoute(
          path: '/checkout',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CheckoutPage()),
          ),
        ),

        // Order Confirmation (clean URL)
        GoRoute(
          path: '/pedido/:id',
          pageBuilder: (context, state) {
            final orderId = state.pathParameters['id']!;
            final status = state.uri.queryParameters['status'];
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: OrderConfirmationPage(
                  orderId: orderId,
                  paymentStatus: status,
                ),
              ),
            );
          },
        ),

        // Contact Page (clean URL)
        GoRoute(
          path: '/contacto',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(
              child: DynamicWebsitePage(slug: 'contacto'),
            ),
          ),
        ),

        // ========================================
        // PUBLIC STORE SHELL (ERP ONLY)
        // Keeps the public store module alive (no rebuild/dispose) while
        // navigating between core store pages + policy pages.
        // The real deployed store uses PublicStoreRouter (main_store.dart),
        // so this is specifically for ERP preview/edit flows.
        // ========================================
        if (!forcePublicStoreHost)
          StatefulShellRoute.indexedStack(
            builder: (context, state, navigationShell) {
              return _PublicStoreShell(
                navigationShell: navigationShell,
                currentPath: state.uri.path,
                authService: authService,
              );
            },
            branches: [
              // Core store navigation (ERP uses legacy /tienda/*)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_home',
                      const PublicHomePage(),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda/productos',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_productos',
                      const ProductCatalogPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'categoria/:category',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_category_${state.pathParameters['category']}',
                          const ProductCatalogPage(),
                        ),
                      ),
                      GoRoute(
                        path: ':slug/:sku',
                        pageBuilder: (context, state) {
                          final sku = state.pathParameters['sku']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_product_$sku',
                            ProductDetailPage(productId: 'sku:$sku'),
                          );
                        },
                      ),
                      GoRoute(
                        path: ':id',
                        pageBuilder: (context, state) {
                          final productId = state.pathParameters['id']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_product_$productId',
                            ProductDetailPage(productId: productId),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda/servicios',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_servicios',
                      const ProductCatalogPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'categoria/:category',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_service_category_${state.pathParameters['category']}',
                          const ProductCatalogPage(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda/carrito',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_carrito',
                      const CartPage(),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda/contacto',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_contacto',
                      const DynamicWebsitePage(slug: 'contacto'),
                    ),
                  ),
                ],
              ),

              // Customer account (ERP legacy paths)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/tienda/cuenta',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_tienda_cuenta',
                      const CustomerDashboardPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'login',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_login',
                          const CustomerAuthPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'descargas/android',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_android_download',
                          const AndroidAppDownloadPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'perfil',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_perfil',
                          const CustomerProfilePage(),
                        ),
                      ),
                      GoRoute(
                        path: 'direcciones',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_direcciones',
                          const CustomerAddressesPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'pedidos',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_pedidos',
                          const CustomerOrdersPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'bicicletas',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_bicicletas',
                          const CustomerBikesPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'servicios',
                        pageBuilder: (context, state) {
                          final bikeId = state.uri.queryParameters['bike_id'];
                          return _buildShellPage(
                            'public_store_shell_tienda_cuenta_servicios',
                            CustomerServiceHistoryPage(bikeId: bikeId),
                          );
                        },
                      ),

                      // Enlaces viejos del chat: van al centro de chats.
                      GoRoute(
                        path: 'mensajes',
                        redirect: (context, state) => '/tienda/cuenta/chats',
                      ),
                      GoRoute(
                        path: 'mensajes/:id',
                        redirect: (context, state) =>
                            '/tienda/cuenta/chats/${state.pathParameters['id']}',
                      ),

                      // New unified chat hub
                      GoRoute(
                        path: 'chats',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_chats',
                          const CustomerChatHubPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'chats/:id',
                        pageBuilder: (context, state) {
                          final conversationId = state.pathParameters['id']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_cuenta_chats_detail',
                            CustomerChatHubPage(
                              initialConversationId: conversationId,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),

              // Policy pages (clean URLs)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/nosotros',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_policy_nosotros',
                      const StaticPolicyPage(
                        slug: 'nosotros',
                        fallbackTitle: 'Sobre Nosotros',
                      ),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/terminos',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_policy_terminos',
                      const StaticPolicyPage(
                        slug: 'terminos',
                        fallbackTitle: 'Términos y Condiciones',
                      ),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/privacidad',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_policy_privacidad',
                      const StaticPolicyPage(
                        slug: 'privacidad',
                        fallbackTitle: 'Política de Privacidad',
                      ),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/devoluciones',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_policy_devoluciones',
                      const StaticPolicyPage(
                        slug: 'devoluciones',
                        fallbackTitle: 'Política de Devoluciones',
                      ),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/envios',
                    pageBuilder: (context, state) => _buildShellPage(
                      'public_store_shell_policy_envios',
                      const StaticPolicyPage(
                        slug: 'envios',
                        fallbackTitle: 'Información de Envíos',
                      ),
                    ),
                  ),
                ],
              ),

              // Las páginas del editor (`/pagina/<slug>`: las guías, su
              // índice y cualquier página nueva) son tienda como las de
              // arriba. Fuera de este shell no hay barra, secciones,
              // inspector ni vista HTML: «Ir a página» dejaba la página sola
              // y el lienzo sin controles (dueño, 2026-11-17). Una rama no
              // puede partir en una ruta con parámetro (go_router lo afirma
              // al crear el router), así que parte en el índice de guías,
              // que siempre existe; a esta rama sólo se llega con `go`.
              StatefulShellBranch(
                initialLocation: '/tienda/pagina/$websiteGuidesIndexSlug',
                routes: [
                  GoRoute(
                    path: '/tienda/pagina/:slug',
                    pageBuilder: (context, state) {
                      final slug = state.pathParameters['slug'] ?? '';
                      return _buildShellPage(
                        'public_store_shell_tienda_pagina_$slug',
                        DynamicWebsitePage(slug: slug),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),

        // Public store host fallback: keep simple, plain policy routes.
        if (forcePublicStoreHost) ...[
          GoRoute(
            path: '/nosotros',
            pageBuilder: (context, state) => _buildPageWithNoTransition(
              context,
              state,
              const PublicStoreWrapper(
                child: StaticPolicyPage(
                  slug: 'nosotros',
                  fallbackTitle: 'Sobre Nosotros',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/terminos',
            pageBuilder: (context, state) => _buildPageWithNoTransition(
              context,
              state,
              const PublicStoreWrapper(
                child: StaticPolicyPage(
                  slug: 'terminos',
                  fallbackTitle: 'Términos y Condiciones',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/privacidad',
            pageBuilder: (context, state) => _buildPageWithNoTransition(
              context,
              state,
              const PublicStoreWrapper(
                child: StaticPolicyPage(
                  slug: 'privacidad',
                  fallbackTitle: 'Política de Privacidad',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/devoluciones',
            pageBuilder: (context, state) => _buildPageWithNoTransition(
              context,
              state,
              const PublicStoreWrapper(
                child: StaticPolicyPage(
                  slug: 'devoluciones',
                  fallbackTitle: 'Política de Devoluciones',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/envios',
            pageBuilder: (context, state) => _buildPageWithNoTransition(
              context,
              state,
              const PublicStoreWrapper(
                child: StaticPolicyPage(
                  slug: 'envios',
                  fallbackTitle: 'Información de Envíos',
                ),
              ),
            ),
          ),
        ],

        // ========================================
        // CUSTOMER ACCOUNT ROUTES
        // ========================================
        GoRoute(
          path: '/cuenta/login',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerAuthPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/descargas/android',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: AndroidAppDownloadPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerDashboardPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/perfil',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerProfilePage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/direcciones',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerAddressesPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/pedidos',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerOrdersPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/bicicletas',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerBikesPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/servicios',
          pageBuilder: (context, state) {
            final bikeId = state.uri.queryParameters['bike_id'];
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: CustomerServiceHistoryPage(bikeId: bikeId),
              ),
            );
          },
        ),

        // Enlaces viejos del chat: van al centro de chats.
        GoRoute(
          path: '/cuenta/mensajes',
          redirect: (context, state) => '/cuenta/chats',
        ),
        GoRoute(
          path: '/cuenta/mensajes/:id',
          redirect: (context, state) =>
              '/cuenta/chats/${state.pathParameters['id']}',
        ),

        // Chat / Support (New) - Unified Hub
        GoRoute(
          path: '/cuenta/chats',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            const PublicStoreWrapper(child: CustomerChatHubPage()),
          ),
        ),
        GoRoute(
          path: '/cuenta/chats/:id',
          pageBuilder: (context, state) {
            final conversationId = state.pathParameters['id']!;
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                enablePageViewScrolling: false,
                child:
                    CustomerChatHubPage(initialConversationId: conversationId),
              ),
            );
          },
        ),

        // Dynamic Pages (Clean URL)
        GoRoute(
          path: '/pagina/:slug',
          pageBuilder: (context, state) {
            final slug = state.pathParameters['slug'] ?? 'home';
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(child: DynamicWebsitePage(slug: slug)),
            );
          },
        ),

        // ========================================
        // LEGACY /tienda/* ROUTES
        // NOTE: Core /tienda pages — editor pages (`/tienda/pagina/:slug`)
        // included — are handled by the ERP-only shell above. Keep only
        // legacy detail/checkout/order routes here.
        // ========================================

        // Legacy mounted product detail.
        GoRoute(
          path: '/tienda/producto/:id',
          redirect: (context, state) {
            final query = state.uri.queryParameters;
            return Uri(
              path: '/tienda/productos/${state.pathParameters['id']!}',
              queryParameters: query.isEmpty ? null : query,
            ).toString();
          },
        ),

        // Checkout
        GoRoute(
          path: '/tienda/checkout',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            PublicStoreWrapper(
              child: ErpMountedStorefrontScopeBoundary(
                authService: authService,
                child: const CheckoutPage(),
              ),
            ),
          ),
        ),

        // Order Confirmation
        GoRoute(
          path: '/tienda/pedido/:id',
          pageBuilder: (context, state) {
            final orderId = state.pathParameters['id']!;
            final status = state.uri.queryParameters['status'];
            debugPrint('🎯 [Router] ORDER CONFIRMATION ROUTE MATCHED!');
            debugPrint('🎯 [Router] orderId: $orderId');
            debugPrint('🎯 [Router] status: $status');
            debugPrint('🎯 [Router] full URI: ${state.uri}');
            return _buildPageWithNoTransition(
              context,
              state,
              PublicStoreWrapper(
                child: OrderConfirmationPage(
                  orderId: orderId,
                  paymentStatus: status,
                ),
              ),
            );
          },
        ),

        // ========================================
        // ADMIN/ERP ROUTES (Auth Required)
        // ========================================

        // Authentication
        GoRoute(
          path: '/worker/login',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkerLoginPage(),
          ),
        ),

        GoRoute(
          path: '/worker',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkerHomePage(),
          ),
        ),

        GoRoute(
          path: '/worker/password-reset',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkerPasswordResetPage(),
          ),
        ),

        GoRoute(
          path: '/login',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.LoginScreen(),
          ),
        ),

        // Password Reset
        GoRoute(
          path: '/reset-password',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.ResetPasswordScreen(),
          ),
        ),

        // Accept Invitation
        GoRoute(
          path: '/accept-invitation',
          pageBuilder: (context, state) {
            final token = invitationTokenFromUri(state.uri);
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.AcceptInvitationPage(token: token),
            );
          },
        ),

        // Dashboard
        GoRoute(
          path: '/dashboard',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.DashboardScreen(),
          ),
        ),

        // Workspace Demo (for testing workspace tab system)
        GoRoute(
          path: '/workspace-demo',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkspaceDemoPage(),
          ),
        ),

        // Accounting Module
        GoRoute(
          path: '/accounting/accounts',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.AccountListPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/expenses',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.NewScreenGate(
              'gastos',
              title: 'Gastos',
              fresh: (_) => erp.ExpensesPage(),
              usual: (_) => erp.ExpenseListPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/bank-reconciliation',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BankReconciliationPage(
              rowId: state.uri.queryParameters['row'],
              sessionId: state.uri.queryParameters['session'],
              importId: state.uri.queryParameters['import'],
              messageId: state.uri.queryParameters['message'],
              view: state.uri.queryParameters['view'],
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/available',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CashAheadPage(
              openBill: state.uri.queryParameters['bill'],
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/months',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.MonthReviewPage(
              month: state.uri.queryParameters['month'],
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/cash',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CashPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/cash/count',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CashCountPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/cash/day-close',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.DayClosePage(day: state.uri.queryParameters['day']),
          ),
        ),
        GoRoute(
          path: '/accounting/expense-categories',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.ExpenseCategoriesPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/expenses/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.NewScreenGate(
              'gastos',
              title: 'Nuevo gasto',
              fresh: (_) => erp.NewExpensePage(),
              usual: (_) => erp.ExpenseFormPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/expenses/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.NewScreenGate(
                'gastos',
                title: 'Gasto',
                fresh: (_) => erp.ExpenseSheetPage(expenseId: id),
                usual: (_) => erp.ExpenseDetailPage(expenseId: id),
              ),
            );
          },
        ),
        GoRoute(
          path: '/accounting/expenses/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.NewScreenGate(
                'gastos',
                title: 'Corregir gasto',
                fresh: (_) => erp.EditExpensePage(expenseId: id),
                usual: (_) => erp.ExpenseFormPage(expenseId: id),
              ),
            );
          },
        ),
        GoRoute(
          path: '/accounting/accounts/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.AccountFormPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/accounts/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.AccountFormPage(accountId: id),
            );
          },
        ),
        GoRoute(
          path: '/accounting/journal-entries',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.JournalEntryListPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/journal-entries/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.JournalEntryFormPage(),
          ),
        ),
        // Financial Reports
        GoRoute(
          path: '/accounting/reports',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.FinancialReportsHubPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/reports/income-statement',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.IncomeStatementPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/reports/balance-sheet',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BalanceSheetPage(),
          ),
        ),

        // Tax Reports (F29)
        GoRoute(
          path: '/tax-reports/f29',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.F29DashboardPage(),
          ),
        ),

        // Clientes Hub
        GoRoute(
          path: '/clientes',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CustomerListPage(),
          ),
        ),
        GoRoute(
          path: '/clientes/nuevo',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CustomerFormPage(),
          ),
        ),
        // Sus datos se editan en su página desde el 2026-10-03.
        GoRoute(
          path: '/clientes/:id/editar',
          redirect: (context, state) =>
              '/clientes/${state.pathParameters['id']!}',
        ),
        GoRoute(
          path: '/clientes/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            final initialTab = state.uri.queryParameters['tab'];
            final initialBikeId = state.uri.queryParameters['bike_id'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.ClientLogbookPage(
                customerId: id,
                initialTab: initialTab,
                initialBikeId: initialBikeId,
              ),
            );
          },
        ),

        // Taller Module
        GoRoute(
          path: '/taller/pegas',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.PegasTablePage(
              initialJobId: state.uri.queryParameters['job'],
            ),
          ),
        ),
        GoRoute(
          path: '/taller/estados',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.JobStatusesPage(),
          ),
        ),
        GoRoute(
          path: '/taller/sujetos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.JobSubjectsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/avisos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkshopCustomerNoticesPage(),
          ),
        ),
        GoRoute(
          path: '/taller/metricas',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkshopMetricsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/manual',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.ShopManualPage(),
          ),
        ),
        GoRoute(
          path: '/taller/claude',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.ChatReviewPage(),
          ),
        ),
        GoRoute(
          path: '/taller/pegas/nueva',
          onExit: guardJobFormExit,
          pageBuilder: (context, state) {
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.MechanicJobFormPage(
                customerId: state.uri.queryParameters['customer_id'],
                initialBikeId: state.uri.queryParameters['bike_id'],
                initialJobType: state.uri.queryParameters['type'],
                exitGuardScope: jobFormExitKey(state),
              ),
            );
          },
        ),
        GoRoute(
          path: '/taller/pegas/revision/:jobBikeId',
          onExit: guardJobFormExit,
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.QuickReviewPage(
              jobBikeId: state.pathParameters['jobBikeId']!,
              exitGuardScope: jobFormExitKey(state),
            ),
          ),
        ),
        // Las condiciones con que el cliente deja su bici, y su firma.
        GoRoute(
          path: '/taller/pegas/firma/:jobId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.JobReceptionPage(jobId: state.pathParameters['jobId']!),
          ),
        ),
        GoRoute(
          path: '/taller/pegas/:id',
          onExit: guardJobFormExit,
          pageBuilder: (context, state) {
            final jobId = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.MechanicJobFormPage(
                jobId: jobId,
                initialTab: state.uri.queryParameters['tab'],
                chatReviewActionId: state.uri.queryParameters['claude'],
                exitGuardScope: jobFormExitKey(state),
              ),
            );
          },
        ),
        GoRoute(
          path: '/taller/bicicletas',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.CustomerBikeDirectoryPage(),
          ),
        ),
        GoRoute(
          path: '/taller/bicicletas/celular/:handoffId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.PhoneIntakePage(
              key: ValueKey(state.pathParameters['handoffId']),
              handoffId: state.pathParameters['handoffId']!,
            ),
          ),
        ),
        GoRoute(
          path: '/taller/bicicletas/:bikeId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BikeRecordPage(bikeId: state.pathParameters['bikeId']!),
          ),
        ),
        GoRoute(
          path: '/taller/calendario',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WorkshopCalendarPage(),
          ),
        ),
        GoRoute(
          path: '/taller/marcas-modelos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BikeBrandsPage(),
          ),
        ),

        // Las fichas de fábrica se ven en «Marcas y modelos».
        GoRoute(
          path: '/taller/bike-encyclopedia',
          redirect: (context, state) => '/taller/marcas-modelos',
        ),

        // Wheel Building System
        GoRoute(
          path: '/taller/wheel-builder',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WheelBuilderWizardPage(),
          ),
        ),
        GoRoute(
          path: '/taller/spoke-calculator',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SpokeLengthCalculatorPage(),
          ),
        ),
        GoRoute(
          path: '/taller/wheel-hubs',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WheelHubsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/wheel-rims',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WheelRimsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/wheel-spokes',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WheelSpokesPage(),
          ),
        ),

        // Inventory Module
        GoRoute(
          path: '/inventory/products',
          pageBuilder: (context, state) {
            final categoryId = state.uri.queryParameters['category'];
            final supplierId = state.uri.queryParameters['supplier'];
            final refreshToken = state.uri.queryParameters['refresh'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.ProductListPage(
                initialCategoryId: categoryId,
                initialSupplierId: supplierId,
                refreshToken: refreshToken,
                catalogScope: erp.InventoryCatalogScope.products,
              ),
            );
          },
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ProductFormPage(
                  lockProductType: true,
                  // «Nuevo producto» desde la página de una marca.
                  initialBrandId: state.uri.queryParameters['brand'],
                ),
              ),
            ),
            GoRoute(
              path: 'import',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ProductImportPage(),
              ),
            ),
            // Lo que hay que mirar en la mano (2026-12-23).
            GoRoute(
              path: 'to-look-at',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ProductSheetDoubtsPage(),
              ),
            ),
            // Fichas repetidas y su unión (R-72, 2026-12-11).
            GoRoute(
              path: 'duplicates',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ProductDuplicatesPage(),
              ),
              routes: [
                GoRoute(
                  path: ':groupId',
                  pageBuilder: (context, state) =>
                      _buildDeferredPageWithNoTransition(
                    context,
                    state,
                    () => erp.ProductMergePage(
                      groupId: state.pathParameters['groupId']!,
                    ),
                  ),
                ),
              ],
            ),
            GoRoute(
              path: ':id/edit',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.ProductFormPage(
                    productId: id,
                    lockProductType: true,
                    initialSection: state.uri.queryParameters['tab'] == 'sheet'
                        ? erp.ProductFormSection.sheet
                        : erp.ProductFormSection.general,
                  ),
                );
              },
            ),
            // Convertir una ficha en juego (R-76, 2026-12-12). ?set= abre
            // «Unir a un juego que ya existe» con ese juego elegido.
            GoRoute(
              path: ':id/convert-to-set',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.ProductSetConversionPage(
                    productId: id,
                    initialSetId: state.uri.queryParameters['set'],
                  ),
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: '/inventory/services',
          pageBuilder: (context, state) {
            final categoryId = state.uri.queryParameters['category'];
            final refreshToken = state.uri.queryParameters['refresh'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.ServiceListPage(
                initialCategoryId: categoryId,
                refreshToken: refreshToken,
              ),
            );
          },
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ProductFormPage(
                  initialProductType: erp.ProductType.service,
                  lockProductType: true,
                ),
              ),
            ),
            GoRoute(
              path: 'prices',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ServicePricesPage(),
              ),
            ),
            GoRoute(
              path: ':id/edit',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.ProductFormPage(
                    productId: id,
                    initialProductType: erp.ProductType.service,
                    lockProductType: true,
                  ),
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: '/inventory/categories',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.HierarchicalCategoryPage(),
          ),
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) {
                final parentId = state.uri.queryParameters['parent'];
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.CategoryFormPage(parentCategoryId: parentId),
                );
              },
            ),
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.HierarchicalCategoryPage(categoryId: id),
                );
              },
              routes: [
                GoRoute(
                  path: 'edit',
                  pageBuilder: (context, state) {
                    final id = state.pathParameters['id']!;
                    return _buildDeferredPageWithNoTransition(
                      context,
                      state,
                      () => erp.CategoryFormPage(categoryId: id),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/inventory/brands',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BrandListPage(),
          ),
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.BrandFormPage(),
              ),
            ),
            // La página de la marca (2026-11-15): productos, proveedores,
            // archivos, trabajos y sus datos, que se editan ahí mismo. `edit`
            // la abre con los datos en edición; el formulario sólo crea.
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.BrandPage(brandId: id),
                );
              },
              routes: [
                GoRoute(
                  path: 'edit',
                  pageBuilder: (context, state) {
                    final id = state.pathParameters['id']!;
                    return _buildDeferredPageWithNoTransition(
                      context,
                      state,
                      () => erp.BrandPage(brandId: id, startEditing: true),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/inventory/movements',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.StockMovementsPage(),
          ),
        ),
        GoRoute(
          path: '/inventory/count',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.StockCountPage(
              group: state.uri.queryParameters['group'],
            ),
          ),
        ),

        // Sales Module
        GoRoute(
          path: '/sales/invoices',
          pageBuilder: (context, state) {
            final initialInvoiceId =
                state.uri.queryParameters['selectedInvoiceId'] ??
                    state.uri.queryParameters['invoiceId'];
            final initialInvoiceNumber =
                state.uri.queryParameters['selectedInvoiceNumber'] ??
                    state.uri.queryParameters['invoiceNumber'];
            final forceSplitView =
                state.uri.queryParameters['view'] == 'split' ||
                    state.uri.queryParameters['preview'] == '1';
            final invoiceSelectionKey =
                initialInvoiceId ?? initialInvoiceNumber;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.InvoiceListPage(
                initialInvoiceId: initialInvoiceId,
                initialInvoiceNumber: initialInvoiceNumber,
                forceSplitView: forceSplitView,
              ),
              pageKeyOverride: invoiceSelectionKey == null
                  ? null
                  : ValueKey(
                      'sales-invoices:$invoiceSelectionKey:${forceSplitView ? 'split' : 'list'}',
                    ),
            );
          },
        ),
        GoRoute(
          path: '/sales/invoices/new',
          pageBuilder: (context, state) {
            final jobId = state.uri.queryParameters['job_id'];
            final customerId = state.uri.queryParameters['customer_id'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.InvoiceFormPage(
                preselectedJobId: jobId,
                preselectedCustomerId: customerId,
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/invoices/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            final referrer = state.uri.queryParameters['referrer'];
            final jobId = state.uri.queryParameters['jobId'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.InvoiceFormPage(
                invoiceId: id,
                referrer: referrer,
                referrerJobId: jobId,
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/invoices/:id/payment',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.InvoicePaymentPage(
                invoiceId: id,
                prefillQuery: state.uri.queryParameters,
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/invoices/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            final referrer = state.uri.queryParameters['referrer'];
            final jobId = state.uri.queryParameters['jobId'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.InvoiceFormPage(
                invoiceId: id,
                referrer: referrer,
                referrerJobId: jobId,
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/payments',
          pageBuilder: (context, state) {
            final paymentId = state.uri.queryParameters['paymentId'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PaymentsPage(
                highlightPaymentId: paymentId,
                initialOpenRequestId: state.uri.queryParameters['openRequest'],
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/payments/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PaymentEditPage(paymentId: id),
            );
          },
        ),
        GoRoute(
          path: '/sales/payments/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PaymentDetailPage(paymentId: id),
            );
          },
        ),

        // Cotizaciones de clientes (stock y a pedido)
        GoRoute(
          path: '/sales/quotes',
          pageBuilder: (context, state) {
            final quoteId = state.uri.queryParameters['quote'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.CustomerQuotesPage(initialQuoteId: quoteId),
              pageKeyOverride:
                  quoteId == null ? null : ValueKey('sales-quotes:$quoteId'),
            );
          },
        ),
        GoRoute(
          path: '/sales/quotes/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.CustomerQuoteDetailPage(quoteId: id),
            );
          },
        ),

        // Sales Reports
        GoRoute(
          path: '/sales/reports',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SalesReportsPage(),
          ),
        ),
        GoRoute(
          path: '/sales/reports/by-product',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SalesByProductPage(),
          ),
        ),
        GoRoute(
          path: '/sales/reports/by-product/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            final name = state.uri.queryParameters['name'];
            final startStr = state.uri.queryParameters['start'];
            final endStr = state.uri.queryParameters['end'];

            DateTime? start = startStr != null && startStr.isNotEmpty
                ? DateTime.tryParse(startStr)
                : null;
            DateTime? end = endStr != null && endStr.isNotEmpty
                ? DateTime.tryParse(endStr)
                : null;

            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.SalesByProductDetailPage(
                productId: id,
                productName: name,
                startDate: start,
                endDate: end,
              ),
            );
          },
        ),
        GoRoute(
          path: '/sales/reports/by-customer',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SalesByCustomerPage(),
          ),
        ),

        // Messaging Module
        GoRoute(
          path: '/chat',
          pageBuilder: (context, state) {
            final conversationId = state.uri.queryParameters['conversation'];
            final threadRootMessageId =
                state.uri.queryParameters['thread_root'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => MainLayout(
                child: erp.EmployeeChatPage(
                  initialConversationId: conversationId,
                  initialThreadRootMessageId: threadRootMessageId,
                ),
              ),
            );
          },
        ),

        // Purchases Module
        GoRoute(
          path: '/purchases/suppliers',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SupplierListPage(),
          ),
        ),
        GoRoute(
          path: '/purchases/suppliers/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SupplierFormPage(),
          ),
        ),
        GoRoute(
          path: '/purchases/suppliers/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.SupplierDetailPage(supplierId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases/suppliers/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.SupplierFormPage(supplierId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.NewScreenGate(
              'compras',
              title: 'Facturas de compra',
              fresh: (_) => erp.PurchasesPage(),
              usual: (_) => erp.PurchaseInvoiceListPage(),
            ),
          ),
        ),
        // Specific routes MUST come before dynamic :id route
        GoRoute(
          path: '/purchases/new',
          onExit: guardPurchaseInvoiceExit,
          pageBuilder: (context, state) {
            final prepaymentParam = state.uri.queryParameters['prepayment'];
            final isPrepayment = prepaymentParam == 'true';
            final documentKind = state.uri.queryParameters['documentKind'];
            final draftSeed = state.extra is PurchaseInvoiceDraftSeed
                ? state.extra! as PurchaseInvoiceDraftSeed
                : null;
            debugPrint(
                '🔍 DEBUG: prepayment param = "$prepaymentParam", isPrepayment = $isPrepayment');
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PurchaseInvoiceFormPage(
                isPrepayment: isPrepayment,
                initialSourceDocumentKind:
                    draftSeed?.sourceDocumentKind ?? documentKind,
                initialDraftSeed: draftSeed,
                exitGuardScope: purchaseInvoiceExitKey(state),
              ),
            );
          },
        ),
        GoRoute(
          path: '/purchases/payments',
          pageBuilder: (context, state) {
            final paymentId = state.uri.queryParameters['paymentId'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => MainLayout(
                child: erp.PurchasePaymentsListPage(
                  highlightPaymentId: paymentId,
                ),
              ),
            );
          },
        ),
        GoRoute(
          path: '/purchases/payments/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PurchasePaymentEditPage(paymentId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases/payments/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PurchasePaymentDetailPage(paymentId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases/assistant',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.IntelligentPurchasingWorkspacePage(
              initialNeedId: state.uri.queryParameters['need'],
              mechanicJobId: state.uri.queryParameters['job'],
              // Llegar desde «Pedidos» abre la ficha del proveedor con ese
              // pedido ya cargado: un folio que no se puede reabrir donde se
              // armó obliga a rearmarlo.
              initialSupplierId: state.uri.queryParameters['supplier'],
              initialOrderId: state.uri.queryParameters['order'],
            ),
          ),
        ),
        GoRoute(
          path: '/purchases/cart/:supplierId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.StockCartPage(
                supplierId: state.pathParameters['supplierId']!),
          ),
        ),
        GoRoute(
          path: '/purchases/needs',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.StockNeedsPage(),
          ),
        ),
        // La «Lista Inteligente» se retiró (2026-12-16). Una pestaña guardada
        // con su ruta cae en lo que la reemplazó, no en una factura «smart-list».
        GoRoute(
          path: '/purchases/smart-list',
          redirect: (context, state) => '/purchases/needs',
        ),
        // La caja de un pedido, revisada contra lo que viene.
        GoRoute(
          path: '/purchases/box/:orderId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SupplierBoxPage(
              orderId: state.pathParameters['orderId']!,
            ),
          ),
        ),
        GoRoute(
          path: '/purchases/receipts/:receiptId',
          pageBuilder: (context, state) {
            final receiptId = state.pathParameters['receiptId']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PurchaseReceiptDetailPage(receiptId: receiptId),
            );
          },
        ),
        // Dynamic route for viewing/editing invoices
        GoRoute(
          path: '/purchases/:id',
          onExit: guardPurchaseInvoiceExit,
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            final referrer = state.uri.queryParameters['referrer'];
            Widget form(BuildContext _) => erp.PurchaseInvoiceFormPage(
                  invoiceId: id,
                  referrer: referrer,
                  // `?edit=true`: the list's «Editar» already said what the
                  // operator wants; the form must not ask a second time.
                  startInEditMode: state.uri.queryParameters['edit'] == 'true',
                  exitGuardScope: purchaseInvoiceExitKey(state),
                );
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              // Mirarla es su hoja; escribirla, el formulario.
              () => erp.NewScreenGate(
                'compras',
                title: 'Compra',
                fresh: (context) => state.uri.queryParameters['edit'] == 'true'
                    ? form(context)
                    : erp.PurchasePage(purchaseId: id),
                usual: form,
              ),
            );
          },
        ),
        GoRoute(
          path: '/purchases/:id/detail',
          onExit: guardPurchaseInvoiceExit,
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            // DEPRECATED: Detail page is no longer used, redirects to form page
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.NewScreenGate(
                'compras',
                title: 'Compra',
                fresh: (_) => erp.PurchasePage(purchaseId: id),
                usual: (_) => erp.PurchaseInvoiceFormPage(
                  invoiceId: id,
                  exitGuardScope: purchaseInvoiceExitKey(state),
                ),
              ),
            );
          },
        ),
        GoRoute(
          path: '/purchases/:id/edit',
          onExit: guardPurchaseInvoiceExit,
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            // DEPRECATED: Edit route is no longer used, redirects to form page
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.NewScreenGate(
                'compras',
                title: 'Compra',
                fresh: (_) => erp.PurchasePage(purchaseId: id),
                usual: (_) => erp.PurchaseInvoiceFormPage(
                  invoiceId: id,
                  exitGuardScope: purchaseInvoiceExitKey(state),
                ),
              ),
            );
          },
        ),
        GoRoute(
          path: '/purchases/invoices/:id/payment',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.PurchasePaymentFormPage(invoiceId: id),
            );
          },
        ),

        // POS Module
        GoRoute(
          path: '/pos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.POSDashboardPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/pos/cart',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.POSCartPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/pos/payment',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.POSPaymentPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/pos/receipt',
          pageBuilder: (context, state) {
            // Note: POSTransaction type requires direct import, not deferred
            final transaction = state.extra;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => MainLayout(
                child: erp.POSReceiptPage(transaction: transaction),
              ),
            );
          },
        ),

        // Settings routes
        GoRoute(
          path: '/profile',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.MyProfilePage(),
          ),
        ),
        GoRoute(
          path: '/settings',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.SettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/factory-reset',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.FactoryResetPageNew(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/backup',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BackupManagementPage(),
          ),
        ),
        GoRoute(
          path: '/settings/appearance',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.AppearanceSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/company',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.CompanySettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/business-hours',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.BusinessHoursSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/users',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.UserManagementPage(
                initialOpenRequest: state.uri.queryParameters['openRequest'],
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/whatsapp',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.WhatsAppSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/meta',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            // Deferred page classes cannot be constructed with const.
            // ignore: prefer_const_constructors
            () => MainLayout(
              child: erp.MetaSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/payment-methods',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.PaymentMethodsSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/payment-terminals',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            // Deferred page classes cannot be constructed with const.
            // ignore: prefer_const_constructors
            () => MainLayout(
              child: erp.PaymentTerminalsSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/bluetooth-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.BluetoothScannerPage(),
          ),
        ),
        GoRoute(
          path: '/settings/keyboard-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.KeyboardScannerPage(),
          ),
        ),
        GoRoute(
          path: '/settings/remote-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.RemoteScannerPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/phones',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(child: erp.PhoneLinksPage()),
          ),
        ),
        // Los avisos en este teléfono, a pantalla completa: su flecha apunta a
        // la barra de Safari. `?llego=1` la abre el aviso de prueba.
        GoRoute(
          path: '/settings/avisos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.NoticesHerePage(
              arrived: state.uri.queryParameters['llego'] == '1',
            ),
          ),
        ),
        // Qué equipos son del taller y con qué teléfonos se entra. Quien no maneja al
        // equipo ve ahí los suyos: no pide permiso.
        GoRoute(
          path: '/settings/shop-computer',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(child: erp.ShopComputersPage()),
          ),
        ),
        // El computador del taller espera que alguien se confirme en este teléfono. Lo
        // abren el aviso, el código de la pantalla y la propia app; no pide permiso:
        // es de quien lo recibe.
        GoRoute(
          path: '/settings/entrar/:signInId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.PhoneSignInPage(
              key: ValueKey(state.pathParameters['signInId']),
              signInId: state.pathParameters['signInId']!,
            ),
          ),
        ),
        // Lo que abre el código que muestra un computador (`phone_links`).
        GoRoute(
          path: '/settings/phones/:linkId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.PhoneLinkAcceptPage(
                key: ValueKey(state.pathParameters['linkId']),
                linkId: state.pathParameters['linkId']!,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/label-printer',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.NiimbotSettingsPage(),
          ),
        ),
        GoRoute(
          path: '/label-printer',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.LabelPrinterPage(),
          ),
        ),
        GoRoute(
          path: '/settings/notifications',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(
              child: erp.NotificationSettingsPage(),
            ),
          ),
        ),

        // HR routes
        GoRoute(
          path: '/hr/employees',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => erp.EmployeeListPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/employees/:id',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => erp.EmployeeDetailPage(
                employeeId: state.pathParameters['id']!,
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/planning',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => erp.ShiftPlanningPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/attendances',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => erp.AttendancesPage(
                initialView: state.uri.queryParameters['view'],
                initialDate:
                    DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
                initialEmployeeId: state.uri.queryParameters['employeeId'],
                initialAttendanceId: state.uri.queryParameters['attendanceId'],
                initialOpenRequestId: state.uri.queryParameters['openRequest'],
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/kiosk',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  MainLayout(child: erp.KioskModePage(embedded: true)),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/medical-leaves',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => erp.MedicalLeavesPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/contracts',
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => const MainLayout(
                title: 'Contratos',
                child: Center(child: Text('Próximamente')),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/payroll',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.payroll,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  erp.PayrollRedesignRoute(
                initialVoucherId: state.uri.queryParameters['voucher'],
                // Continuidad del origen: `?scope=advances&employee=<id>`
                // deja al operador en la persona exacta desde la que salió,
                // en vez de aterrizar en Semanas y hacerle buscar de nuevo.
                initialScope: state.uri.queryParameters['scope'],
                initialAdvanceEmployeeId: state.uri.queryParameters['employee'],
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/payroll/reconcile',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.payroll,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  MainLayout(
                title: 'Importar cartola',
                child: erp.PayrollReconciliationPage(
                  onPaymentHandoff:
                      state.extra is PayrollPaymentWorkspaceHandoff
                          ? state.extra as PayrollPaymentWorkspaceHandoff
                          : null,
                ),
              ),
            ),
          ),
        ),

        // Reportes de problemas (20261205003000). `/debug` era el formulario
        // de bugs que reemplazan: una pestaña guardada con esa ruta llega acá.
        GoRoute(
          path: '/debug',
          redirect: (context, state) => '/reportes',
        ),
        GoRoute(
          path: '/reportes',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => MainLayout(child: erp.ProblemReportsPage()),
          ),
        ),
        GoRoute(
          path: '/reportes/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => MainLayout(child: erp.ProblemReportsPage(reportId: id)),
            );
          },
        ),

        // Website Module
        GoRoute(
          path: '/website',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WebsiteManagementPage(),
          ),
          routes: [
            // Page Management (Dec 2025)
            GoRoute(
              path: 'pages',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.PageManagementPage(),
              ),
            ),
            // Navigation Management (Dec 2025)
            GoRoute(
              path: 'navigation',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.NavigationManagementPage(),
              ),
            ),
            // Canonical CTA/navigation integrity view
            GoRoute(
              path: 'destinations',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.WebsiteDestinationManagementPage(),
              ),
            ),
            // Integrations (Dec 2025)
            GoRoute(
              path: 'integrations',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.IntegrationsPage(),
              ),
            ),
            // SEO Settings (Dec 2025)
            GoRoute(
              path: 'seo',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.SeoSettingsPage(),
              ),
            ),
            // «Reportes» (Sitio Web › Reportes, 2026-12-05): what Google,
            // Analytics and Merchant say of the store, day by day.
            GoRoute(
              path: 'reportes',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.WebsitePresencePage(),
              ),
            ),
            // Its address until 2026-12-05 («Presencia en internet»).
            GoRoute(
              path: 'presence',
              redirect: (context, state) => '/website/reportes',
            ),
            // Shipping by destination zone (2026-10-14).
            GoRoute(
              path: 'shipping',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.ShippingZonesPage(),
              ),
            ),
            // Featured products live in the store catalog since 2026-10-10.
            GoRoute(
              path: 'featured',
              redirect: (context, state) =>
                  '/website/product-visibility?tab=featured',
            ),
            // The store catalog: products, «Por resolver», services,
            // categories and featured (`?tab=`; `?section=categories` is
            // the older link to the categories tab).
            GoRoute(
              path: 'product-visibility',
              pageBuilder: (context, state) {
                final query = state.uri.queryParameters;
                final tab = query['tab'] ??
                    (query['section'] == 'categories' ? 'categories' : null);
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.WebsiteCatalogPage(
                    initialTab: erp.CatalogWorkspaceTab.values.firstWhere(
                      (value) => value.name == tab,
                      orElse: () => erp.CatalogWorkspaceTab.products,
                    ),
                  ),
                );
              },
            ),
            // Legacy content records are not consumed by the storefront.
            // Keep old bookmarks working, but land on the canonical view.
            GoRoute(
              path: 'content',
              redirect: (context, state) => '/website/destinations',
            ),
            // Online Orders
            GoRoute(
              path: 'orders',
              pageBuilder: (context, state) {
                final initialOrderId = state.uri.queryParameters['order'];
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  () => erp.OnlineOrdersPage(
                    initialOrderId: initialOrderId,
                    initialOpenRequestId:
                        state.uri.queryParameters['openRequest'],
                  ),
                );
              },
            ),
            // Website Settings
            GoRoute(
              path: 'settings',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                () => erp.WebsiteSettingsPage(),
              ),
            ),
          ],
        ),

        // Correo que trabaja (2026-11-06): el correo de las casillas de la
        // empresa, guardado en el servidor y ligado a sus registros.
        GoRoute(
          path: '/mail',
          // El regreso de conectar Gmail o Zoho llega a `#/mail` (web) o por
          // el enlace `vinabike://mail/oauth` (app); quien lo canjea es la
          // bandeja del proveedor, incluso si la persona usa Inteligente.
          redirect: (context, state) {
            if (mailOAuthCallbackPending()) return '/mail/bandeja';
            return mailModeRedirect(state.uri);
          },
          pageBuilder: (context, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            child: mail_work.MailWorkPage(
              initialProviderMessageId: state.uri.queryParameters['messageId'],
              initialMessageId: state.uri.queryParameters['mail'],
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) =>
                    _routedPageSurface(state, child),
          ),
        ),
        // La bandeja de cada proveedor (Gmail y Zoho en vivo): conectar una
        // casilla, borradores, spam y papelera.
        GoRoute(
          path: '/mail/bandeja',
          pageBuilder: (context, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            child: mail.MailInboxPage(
              initialProviderId: state.uri.queryParameters['providerId'],
              initialMessageId: state.uri.queryParameters['messageId'],
              initialOpenRequestId: state.uri.queryParameters['openRequest'],
              initialConnectProviderId: state.uri.queryParameters['connect'],
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) =>
                    _routedPageSurface(state, child),
          ),
        ),

        // Internal File Storage
        GoRoute(
          path: '/storage',
          pageBuilder: (context, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            child: storage.StoragePage(
              initialFileId: state.uri.queryParameters['file'],
              initialOpenRequestId: state.uri.queryParameters['openRequest'],
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) =>
                    _routedPageSurface(state, child),
          ),
        ),

        // ========================================
        // TOOLS MODULE (WebView Embedded Websites)
        // ========================================

        // WhatsApp Web
        GoRoute(
          path: '/tools/whatsapp-web',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.WhatsAppWebModulePage(),
          ),
        ),

        // ── Native Spreadsheets ──
        GoRoute(
          path: '/tools/spreadsheets',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            () => erp.SpreadsheetDashboardPage(),
          ),
        ),
        GoRoute(
          path: '/tools/spreadsheets/:id',
          onExit: (context, state) async {
            await erp.loadLibrary();
            return erp.SpreadsheetEditorExitGuard.canExit(
              state.pathParameters['id'] ?? '',
            );
          },
          pageBuilder: (context, state) {
            final id = state.pathParameters['id'] ?? '';
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.SpreadsheetEditorPage(spreadsheetId: id),
            );
          },
        ),

        // Google Sheets
        GoRoute(
          path: '/tools/sheets',
          pageBuilder: (context, state) {
            final url = state.uri.queryParameters['url'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.GoogleSheetsModulePage(sheetUrl: url),
            );
          },
        ),

        // Notion Workspace
        GoRoute(
          path: '/tools/notion',
          pageBuilder: (context, state) {
            final url = state.uri.queryParameters['url'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.NotionModulePage(workspaceUrl: url),
            );
          },
        ),

        // Analytics Dashboard
        GoRoute(
          path: '/tools/analytics',
          pageBuilder: (context, state) {
            final url = state.uri.queryParameters['url'] ??
                'https://analytics.google.com';
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.AnalyticsDashboardPage(dashboardUrl: url),
            );
          },
        ),

        // Generic Web Tool
        GoRoute(
          path: '/tools/web',
          pageBuilder: (context, state) {
            final url =
                state.uri.queryParameters['url'] ?? 'https://www.google.com';
            final name = state.uri.queryParameters['name'] ?? 'Navegador web';
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              () => erp.GenericWebToolPage(url: url, name: name),
            );
          },
        ),

        // Va última: recibe lo que ninguna ruta anterior reconoce.
        GoRoute(
          path: missingPath,
          pageBuilder: (context, state) => _buildPageWithNoTransition(
            context,
            state,
            MainLayout(
              title: 'Viñabike ERP',
              child: ErpNotice.missing(state.uri),
            ),
          ),
        ),
      ],
    );

    return router;
  }

  // Helper for deferred routes (Code Splitting)
  // Shows MainLayout with loading indicator while the library chunk loads
  // This preserves the sidebar during navigation
  /// **El `Future` de la biblioteca diferida, memoizado — y no es un detalle.**
  ///
  /// `loadLibrary()` devuelve un `Future` **nuevo en cada llamada**, aunque la
  /// biblioteca ya esté cargada. Pasárselo al `FutureBuilder` de abajo hacía
  /// que, en cada reconstrucción de la página, el builder volviera a
  /// `ConnectionState.waiting` y dibujara el esqueleto —un `MainLayout` pelado—
  /// en lugar del árbol real, que es `ErpAuthorizationGate → MainLayout →
  /// página`. Como el tipo del hijo cambia, Flutter **destruye el subárbol** y
  /// con él el `State` de la ruta.
  ///
  /// Eso borraba trabajo del operador: medido en la app viva el 2026-08-01, al
  /// cruzar los 900 px la conciliación de cartolas perdía la extracción OCR y
  /// las decisiones ya tomadas, y volvía al paso 1. Afectaba a **toda ruta
  /// diferida con estado en memoria**, no sólo a ésa.
  ///
  /// Con un único `Future` estable el builder queda en `done` para siempre y el
  /// subárbol se conserva. Es `static final`, así que Dart lo inicializa de
  /// forma perezosa: la carga diferida sigue siendo diferida.
  static final Future<dynamic> _erpLibraryOnce = erp.loadLibrary();

  static Page<void> _buildDeferredPageWithNoTransition(
    BuildContext context,
    GoRouterState state,
    Widget Function() widgetBuilder, {
    LocalKey? pageKeyOverride,
  }) {
    return CustomTransitionPage<void>(
      key: pageKeyOverride ?? workspacePageKey(state),
      child: FutureBuilder(
        future: _erpLibraryOnce,
        builder: (context, snapshot) {
          // A page older than the last deploy cannot load the ERP's part
          // (`DeferredLoadFailure`): it says so beside the sidebar instead
          // of building the route without its code.
          if (snapshot.hasError) {
            return MainLayout(
              title: '...',
              body: DeferredLoadNotice(
                failure: DeferredLoadFailure.of(snapshot.error) ??
                    DeferredLoadFailure.unavailable,
              ),
            );
          }
          if (snapshot.connectionState == ConnectionState.done) {
            // Una zona con permiso pregunta antes de construir su pantalla.
            final path = state.uri.path;
            final access = erpAccessOf(path);
            if (access == null) return widgetBuilder();
            final page = ErpRouteGate(
              access: access,
              builder: (_) => widgetBuilder(),
            );
            // Y en el computador del taller, lo delicado lo abre su dueño.
            return erpIsPrivate(path)
                ? ShopPrivateGate(location: path, builder: (_) => page)
                : page;
          }
          // Use MainLayout as skeleton to preserve sidebar during load
          return const MainLayout(
            title: '...',
            body: Center(
              child: SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(),
              ),
            ),
          );
        },
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _routedPageSurface(state, child),
    );
  }
}
