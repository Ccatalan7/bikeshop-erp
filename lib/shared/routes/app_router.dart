import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';

import '../access/erp_access.dart';
import '../services/program_part.dart';
import '../services/return_navigation.dart';
import '../services/workspace_manager.dart' show getRouteTitle;
import '../widgets/copyable_text_scope.dart';
import '../widgets/main_layout.dart';
import '../widgets/erp_authorization_gate.dart';
import '../widgets/erp_notice.dart';
import '../widgets/new_screen_gate.dart' show NewScreenGate;
import '../widgets/program_part_view.dart';
import '../pages/auth_callback_page.dart';
import '../pages/app_link_landing_page.dart';
import '../../modules/mail/work/mail_mode.dart';
import '../../modules/mail/work/mail_oauth_return.dart';
import '../../modules/hr/payroll/payment_workspace/payroll_payment_workspace_models.dart';
import '../../modules/purchases/models/purchase_invoice_draft_seed.dart';
import 'public_store_shell_page.dart';
import '../services/auth_service.dart';
import 'workspace_page_key.dart';
import 'route_exit_guard.dart';
import 'store_routes.dart' deferred as store
    show
        AndroidAppDownloadPage,
        CartPage,
        CheckoutPage,
        CustomerAddressesPage,
        CustomerAuthPage,
        CustomerBikesPage,
        CustomerChatHubPage,
        CustomerDashboardPage,
        CustomerOrdersPage,
        CustomerProfilePage,
        CustomerServiceHistoryPage,
        DynamicWebsitePage,
        ErpMountedStorefrontScopeBoundary,
        ErpStoreShell,
        OrderConfirmationPage,
        ProductCatalogPage,
        ProductDetailPage,
        PublicHomePage,
        PublicStoreWrapper,
        StaticPolicyPage;
import 'erp_routes_barrel.dart' deferred as entry
    show
        AcceptInvitationPage,
        LoginScreen,
        PhoneLinkAcceptPage,
        PhoneSignInPage,
        ResetPasswordScreen,
        WorkerHomePage,
        WorkerLoginPage,
        WorkerPasswordResetPage;
import 'erp_routes_barrel.dart' deferred as home
    show DashboardScreen, MyProfilePage;
import 'erp_routes_barrel.dart' deferred as workshop
    show
        BikeBrandsPage,
        BikeRecordPage,
        ChatReviewPage,
        ClientLogbookPage,
        CustomerBikeDirectoryPage,
        CustomerFormPage,
        CustomerListPage,
        JobPage,
        JobReceptionPage,
        JobStatusesPage,
        JobSubjectsPage,
        MechanicJobFormPage,
        PegasTablePage,
        PhoneIntakePage,
        QuickReviewPage,
        ShopManualPage,
        SpokeLengthCalculatorPage,
        WorkshopCalendarPage,
        WorkshopCustomerNoticesPage,
        WorkshopMetricsPage;
import 'erp_routes_barrel.dart' deferred as sales
    show
        CustomerQuoteDetailPage,
        CustomerQuotesPage,
        IncomingTransferPage,
        InvoiceFormPage,
        InvoiceListPage,
        InvoicePaymentPage,
        POSCartPage,
        POSDashboardPage,
        POSPaymentPage,
        POSReceiptPage,
        PaymentDetailPage,
        PaymentEditPage,
        PaymentsPage,
        SalesByCustomerPage,
        SalesByProductDetailPage,
        SalesByProductPage,
        SalesReportsPage;
import 'erp_routes_barrel.dart' deferred as stock
    show
        BrandFormPage,
        BrandListPage,
        BrandPage,
        CategoryFormPage,
        HierarchicalCategoryPage,
        IntelligentPurchasingWorkspacePage,
        InventoryCatalogScope,
        ProductDuplicatesPage,
        ProductFormPage,
        ProductFormSection,
        ProductImportPage,
        ProductListPage,
        ProductMergePage,
        ProductSetConversionPage,
        ProductSheetDoubtsPage,
        ProductType,
        PurchaseInvoiceFormPage,
        PurchaseInvoiceListPage,
        PurchasePage,
        PurchasePaymentDetailPage,
        PurchasePaymentEditPage,
        PurchasePaymentFormPage,
        PurchasePaymentsListPage,
        PurchaseReceiptDetailPage,
        PurchasesPage,
        ServiceListPage,
        ServicePricesPage,
        StockCartPage,
        StockCountPage,
        StockMovementsPage,
        StockNeedsPage,
        StorePhotosPage,
        SupplierBoxPage,
        SupplierDetailPage,
        SupplierFormPage,
        SupplierListPage;
import 'erp_routes_barrel.dart' deferred as money
    show
        AccountFormPage,
        AccountListPage,
        BalanceSheetPage,
        BankReconciliationPage,
        CashAheadPage,
        CashCountPage,
        CashPage,
        DayClosePage,
        EditExpensePage,
        ExpenseCategoriesPage,
        ExpenseDetailPage,
        ExpenseFormPage,
        ExpenseListPage,
        ExpenseSheetPage,
        ExpensesPage,
        F29DashboardPage,
        FinancialReportsHubPage,
        IncomeStatementPage,
        JournalEntryFormPage,
        JournalEntryListPage,
        MonthReviewPage,
        NewExpensePage;
import 'erp_routes_barrel.dart' deferred as site
    show
        CatalogWorkspaceTab,
        IntegrationsPage,
        NavigationManagementPage,
        OnlineOrdersPage,
        PageManagementPage,
        SeoSettingsPage,
        ShippingZonesPage,
        WebsiteCatalogPage,
        WebsiteDestinationManagementPage,
        WebsiteManagementPage,
        WebsitePresencePage,
        WebsiteSettingsPage;
import 'erp_routes_barrel.dart' deferred as office
    show
        AnalyticsDashboardPage,
        AppearanceSettingsPage,
        AttendancesPage,
        BackupManagementPage,
        BluetoothScannerPage,
        BusinessHoursSettingsPage,
        CompanySettingsPage,
        EmployeeChatPage,
        EmployeeDetailPage,
        EmployeeListPage,
        FactoryResetPageNew,
        GenericWebToolPage,
        GoogleSheetsModulePage,
        KeyboardScannerPage,
        KioskModePage,
        LabelPrinterPage,
        MailInboxPage,
        MailWorkPage,
        MedicalLeavesPage,
        MetaSettingsPage,
        NiimbotSettingsPage,
        NoticesHerePage,
        NotificationSettingsPage,
        NotionModulePage,
        PaymentMethodsSettingsPage,
        PaymentTerminalsSettingsPage,
        PayrollReconciliationPage,
        PayrollRedesignRoute,
        PhoneLinksPage,
        ProblemReportsPage,
        RemoteScannerPage,
        SettingsPage,
        ShiftPlanningPage,
        ShopComputersPage,
        SpreadsheetDashboardPage,
        SpreadsheetEditorExitGuard,
        SpreadsheetEditorPage,
        StoragePage,
        UserManagementPage,
        WhatsAppSettingsPage,
        WhatsAppWebModulePage,
        WorkspaceDemoPage;

import '../../public_store/public_store_runtime_config.dart';
import '../../public_store/utils/product_url.dart';
import '../../modules/shop_computer/widgets/shop_private_gate.dart';
import '../utils/mercadopago_reference.dart';
import '../utils/site_fonts.dart';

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
    // Sin esperar el pedazo de la compra: la pregunta vive aquí, y sin compra
    // abierta no hay ninguna.
    Future<bool> guardPurchaseInvoiceExit(
      BuildContext _,
      GoRouterState state,
    ) =>
        RouteExitGuard.canExit(purchaseInvoiceExitKey(state));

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
      // En la web manda la dirección del navegador. En la app, la pestaña: lo que
      // trae el sistema es el enlace con que se abrió, que lo sigue
      // `DeepLinkHandler`, y cada pestaña nueva partiría en él.
      overridePlatformDefaultLocation:
          !kIsWeb && effectiveInitialLocation != null,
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
        // Each one goes in the store's own frame (`_buildStorePage`)
        // ========================================

        // Public Store Home (clean URL)
        GoRoute(
          path: '/',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.PublicHomePage(),
          ),
        ),

        // Product Catalog (clean URL)
        GoRoute(
          path: '/productos',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ProductCatalogPage(),
          ),
        ),

        GoRoute(
          path: '/productos/categoria/:category',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ProductCatalogPage(),
          ),
        ),

        // A category's page for a measure or a brand (2026-10-23).
        GoRoute(
          path: '/productos/categoria/:category/:landing',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ProductCatalogPage(),
          ),
        ),

        GoRoute(
          path: '/servicios',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ProductCatalogPage(),
          ),
        ),

        GoRoute(
          path: '/servicios/categoria/:category',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ProductCatalogPage(),
          ),
        ),

        // Canonical product detail. The ERP redirect above mounts this same
        // route under /tienda while the standalone store keeps the clean URL.
        GoRoute(
          path: '/productos/:slug/:sku',
          pageBuilder: (context, state) {
            final sku = state.pathParameters['sku']!;
            return _buildStorePage(
              context,
              state,
              () => store.ProductDetailPage(productId: 'sku:$sku'),
            );
          },
        ),

        // UUID/legacy product detail. ProductDetailPage upgrades it to the
        // canonical readable route after resolving the product.
        GoRoute(
          path: '/productos/:id',
          pageBuilder: (context, state) {
            final productId = state.pathParameters['id']!;
            return _buildStorePage(
              context,
              state,
              () => store.ProductDetailPage(productId: productId),
            );
          },
        ),

        // Legacy product detail (clean URL)
        GoRoute(
          path: '/producto/:id',
          pageBuilder: (context, state) {
            final productId = state.pathParameters['id']!;
            return _buildStorePage(
              context,
              state,
              () => store.ProductDetailPage(productId: productId),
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

            return _buildStorePage(
              context,
              state,
              () => store.ProductDetailPage(productId: productId),
            );
          },
        ),

        // Shopping Cart (clean URL)
        GoRoute(
          path: '/carrito',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CartPage(),
          ),
        ),

        // Checkout (clean URL)
        GoRoute(
          path: '/checkout',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CheckoutPage(),
          ),
        ),

        // Order Confirmation (clean URL)
        GoRoute(
          path: '/pedido/:id',
          pageBuilder: (context, state) {
            final orderId = state.pathParameters['id']!;
            final status = state.uri.queryParameters['status'];
            return _buildStorePage(
              context,
              state,
              () => store.OrderConfirmationPage(
                orderId: orderId,
                paymentStatus: status,
              ),
            );
          },
        ),

        // Contact Page (clean URL)
        GoRoute(
          path: '/contacto',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.DynamicWebsitePage(slug: 'contacto'),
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
              return ProgramPartView(
                part: storePart,
                frame: _storeFrame,
                builder: (_) => store.ErpStoreShell(
                  navigationShell: navigationShell,
                  currentPath: state.uri.path,
                  authService: authService,
                ),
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
                      () => store.PublicHomePage(),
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
                      () => store.ProductCatalogPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'categoria/:category',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_category_${state.pathParameters['category']}',
                          () => store.ProductCatalogPage(),
                        ),
                      ),
                      GoRoute(
                        path: ':slug/:sku',
                        pageBuilder: (context, state) {
                          final sku = state.pathParameters['sku']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_product_$sku',
                            () =>
                                store.ProductDetailPage(productId: 'sku:$sku'),
                          );
                        },
                      ),
                      GoRoute(
                        path: ':id',
                        pageBuilder: (context, state) {
                          final productId = state.pathParameters['id']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_product_$productId',
                            () => store.ProductDetailPage(productId: productId),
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
                      () => store.ProductCatalogPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'categoria/:category',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_service_category_${state.pathParameters['category']}',
                          () => store.ProductCatalogPage(),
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
                      () => store.CartPage(),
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
                      () => store.DynamicWebsitePage(slug: 'contacto'),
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
                      () => store.CustomerDashboardPage(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'login',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_login',
                          () => store.CustomerAuthPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'descargas/android',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_android_download',
                          () => store.AndroidAppDownloadPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'perfil',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_perfil',
                          () => store.CustomerProfilePage(),
                        ),
                      ),
                      GoRoute(
                        path: 'direcciones',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_direcciones',
                          () => store.CustomerAddressesPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'pedidos',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_pedidos',
                          () => store.CustomerOrdersPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'bicicletas',
                        pageBuilder: (context, state) => _buildShellPage(
                          'public_store_shell_tienda_cuenta_bicicletas',
                          () => store.CustomerBikesPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'servicios',
                        pageBuilder: (context, state) {
                          final bikeId = state.uri.queryParameters['bike_id'];
                          return _buildShellPage(
                            'public_store_shell_tienda_cuenta_servicios',
                            () => store.CustomerServiceHistoryPage(
                                bikeId: bikeId),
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
                          () => store.CustomerChatHubPage(),
                        ),
                      ),
                      GoRoute(
                        path: 'chats/:id',
                        pageBuilder: (context, state) {
                          final conversationId = state.pathParameters['id']!;
                          return _buildShellPage(
                            'public_store_shell_tienda_cuenta_chats_detail',
                            () => store.CustomerChatHubPage(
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
                      () => store.StaticPolicyPage(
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
                      () => store.StaticPolicyPage(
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
                      () => store.StaticPolicyPage(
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
                      () => store.StaticPolicyPage(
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
                      () => store.StaticPolicyPage(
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
                        () => store.DynamicWebsitePage(slug: slug),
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
            pageBuilder: (context, state) => _buildStorePage(
              context,
              state,
              () => store.StaticPolicyPage(
                slug: 'nosotros',
                fallbackTitle: 'Sobre Nosotros',
              ),
            ),
          ),
          GoRoute(
            path: '/terminos',
            pageBuilder: (context, state) => _buildStorePage(
              context,
              state,
              () => store.StaticPolicyPage(
                slug: 'terminos',
                fallbackTitle: 'Términos y Condiciones',
              ),
            ),
          ),
          GoRoute(
            path: '/privacidad',
            pageBuilder: (context, state) => _buildStorePage(
              context,
              state,
              () => store.StaticPolicyPage(
                slug: 'privacidad',
                fallbackTitle: 'Política de Privacidad',
              ),
            ),
          ),
          GoRoute(
            path: '/devoluciones',
            pageBuilder: (context, state) => _buildStorePage(
              context,
              state,
              () => store.StaticPolicyPage(
                slug: 'devoluciones',
                fallbackTitle: 'Política de Devoluciones',
              ),
            ),
          ),
          GoRoute(
            path: '/envios',
            pageBuilder: (context, state) => _buildStorePage(
              context,
              state,
              () => store.StaticPolicyPage(
                slug: 'envios',
                fallbackTitle: 'Información de Envíos',
              ),
            ),
          ),
        ],

        // ========================================
        // CUSTOMER ACCOUNT ROUTES
        // ========================================
        GoRoute(
          path: '/cuenta/login',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerAuthPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/descargas/android',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.AndroidAppDownloadPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerDashboardPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/perfil',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerProfilePage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/direcciones',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerAddressesPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/pedidos',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerOrdersPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/bicicletas',
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerBikesPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/servicios',
          pageBuilder: (context, state) {
            final bikeId = state.uri.queryParameters['bike_id'];
            return _buildStorePage(
              context,
              state,
              () => store.CustomerServiceHistoryPage(bikeId: bikeId),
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
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.CustomerChatHubPage(),
          ),
        ),
        GoRoute(
          path: '/cuenta/chats/:id',
          pageBuilder: (context, state) {
            final conversationId = state.pathParameters['id']!;
            return _buildStorePage(
              context,
              state,
              () => store.CustomerChatHubPage(
                initialConversationId: conversationId,
              ),
              enablePageViewScrolling: false,
            );
          },
        ),

        // Dynamic Pages (Clean URL)
        GoRoute(
          path: '/pagina/:slug',
          pageBuilder: (context, state) {
            final slug = state.pathParameters['slug'] ?? 'home';
            return _buildStorePage(
              context,
              state,
              () => store.DynamicWebsitePage(slug: slug),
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
          pageBuilder: (context, state) => _buildStorePage(
            context,
            state,
            () => store.ErpMountedStorefrontScopeBoundary(
              authService: authService,
              child: store.CheckoutPage(),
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
            return _buildStorePage(
              context,
              state,
              () => store.OrderConfirmationPage(
                orderId: orderId,
                paymentStatus: status,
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
            entryPart,
            () => entry.WorkerLoginPage(),
          ),
        ),

        GoRoute(
          path: '/worker',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            entryPart,
            () => entry.WorkerHomePage(),
          ),
        ),

        GoRoute(
          path: '/worker/password-reset',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            entryPart,
            () => entry.WorkerPasswordResetPage(),
          ),
        ),

        GoRoute(
          path: '/login',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            entryPart,
            () => entry.LoginScreen(
              forgot: state.uri.queryParameters.containsKey('recuperar'),
            ),
          ),
        ),

        // Password Reset
        GoRoute(
          path: '/reset-password',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            entryPart,
            () => entry.ResetPasswordScreen(
              // Con otro enlace, la página parte de nuevo.
              key: ValueKey(state.uri.query),
              isSpent: state.uri.queryParameters.containsKey('error'),
            ),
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
              entryPart,
              () => entry.AcceptInvitationPage(token: token),
            );
          },
        ),

        // Dashboard
        GoRoute(
          path: '/dashboard',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            homePart,
            () => home.DashboardScreen(),
          ),
        ),

        // Workspace Demo (for testing workspace tab system)
        GoRoute(
          path: '/workspace-demo',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.WorkspaceDemoPage(),
          ),
        ),

        // Accounting Module
        GoRoute(
          path: '/accounting/accounts',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.AccountListPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/expenses',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => NewScreenGate(
              'gastos',
              title: 'Gastos',
              fresh: (_) => money.ExpensesPage(),
              usual: (_) => money.ExpenseListPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/bank-reconciliation',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.BankReconciliationPage(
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
            moneyPart,
            () => money.CashAheadPage(
              openBill: state.uri.queryParameters['bill'],
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/months',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.MonthReviewPage(
              month: state.uri.queryParameters['month'],
            ),
          ),
        ),
        GoRoute(
          path: '/accounting/cash',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.CashPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/cash/count',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.CashCountPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/cash/day-close',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.DayClosePage(day: state.uri.queryParameters['day']),
          ),
        ),
        GoRoute(
          path: '/accounting/expense-categories',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.ExpenseCategoriesPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/expenses/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => NewScreenGate(
              'gastos',
              title: 'Nuevo gasto',
              fresh: (_) => money.NewExpensePage(),
              usual: (_) => money.ExpenseFormPage(),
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
              moneyPart,
              () => NewScreenGate(
                'gastos',
                title: 'Gasto',
                fresh: (_) => money.ExpenseSheetPage(expenseId: id),
                usual: (_) => money.ExpenseDetailPage(expenseId: id),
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
              moneyPart,
              () => NewScreenGate(
                'gastos',
                title: 'Corregir gasto',
                fresh: (_) => money.EditExpensePage(expenseId: id),
                usual: (_) => money.ExpenseFormPage(expenseId: id),
              ),
            );
          },
        ),
        GoRoute(
          path: '/accounting/accounts/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.AccountFormPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/accounts/:id/edit',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              moneyPart,
              () => money.AccountFormPage(accountId: id),
            );
          },
        ),
        GoRoute(
          path: '/accounting/journal-entries',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.JournalEntryListPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/journal-entries/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.JournalEntryFormPage(),
          ),
        ),
        // Financial Reports
        GoRoute(
          path: '/accounting/reports',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.FinancialReportsHubPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/reports/income-statement',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.IncomeStatementPage(),
          ),
        ),
        GoRoute(
          path: '/accounting/reports/balance-sheet',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.BalanceSheetPage(),
          ),
        ),

        // Tax Reports (F29)
        GoRoute(
          path: '/tax-reports/f29',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            moneyPart,
            () => money.F29DashboardPage(),
          ),
        ),

        // Clientes Hub
        GoRoute(
          path: '/clientes',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.CustomerListPage(),
          ),
        ),
        GoRoute(
          path: '/clientes/nuevo',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.CustomerFormPage(),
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
              workshopPart,
              () => workshop.ClientLogbookPage(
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
            workshopPart,
            () => workshop.PegasTablePage(
              initialJobId: state.uri.queryParameters['job'],
            ),
          ),
        ),
        GoRoute(
          path: '/taller/estados',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.JobStatusesPage(),
          ),
        ),
        GoRoute(
          path: '/taller/sujetos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.JobSubjectsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/avisos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.WorkshopCustomerNoticesPage(),
          ),
        ),
        GoRoute(
          path: '/taller/metricas',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.WorkshopMetricsPage(),
          ),
        ),
        GoRoute(
          path: '/taller/manual',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.ShopManualPage(),
          ),
        ),
        GoRoute(
          path: '/taller/claude',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.ChatReviewPage(),
          ),
        ),
        GoRoute(
          path: '/taller/pegas/nueva',
          onExit: guardJobFormExit,
          pageBuilder: (context, state) {
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              workshopPart,
              () => workshop.MechanicJobFormPage(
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
            workshopPart,
            () => workshop.QuickReviewPage(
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
            workshopPart,
            () => workshop.JobReceptionPage(
                jobId: state.pathParameters['jobId']!),
          ),
        ),
        GoRoute(
          path: '/taller/pegas/:id',
          onExit: guardJobFormExit,
          pageBuilder: (context, state) {
            final jobId = state.pathParameters['id']!;
            final asked = state.uri.queryParameters;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              workshopPart,
              () {
                Widget form() => workshop.MechanicJobFormPage(
                      jobId: jobId,
                      initialTab: asked['tab'],
                      chatReviewActionId: asked['claude'],
                      exitGuardScope: jobFormExitKey(state),
                    );
                // Quien pide una parte viene a cambiarla: eso es del formulario.
                if (asked.containsKey('tab') ||
                    asked.containsKey('claude') ||
                    asked.containsKey('editar')) {
                  return form();
                }
                return NewScreenGate(
                  'trabajo',
                  title: 'Trabajo',
                  fresh: (_) => workshop.JobPage(
                    jobId: jobId,
                    exitGuardScope: jobFormExitKey(state),
                  ),
                  usual: (_) => form(),
                );
              },
            );
          },
        ),
        GoRoute(
          path: '/taller/bicicletas',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.CustomerBikeDirectoryPage(),
          ),
        ),
        GoRoute(
          path: '/taller/bicicletas/celular/:handoffId',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.PhoneIntakePage(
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
            workshopPart,
            () => workshop.BikeRecordPage(
                bikeId: state.pathParameters['bikeId']!),
          ),
        ),
        GoRoute(
          path: '/taller/calendario',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.WorkshopCalendarPage(),
          ),
        ),
        GoRoute(
          path: '/taller/marcas-modelos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.BikeBrandsPage(),
          ),
        ),

        // Las fichas de fábrica se ven en «Marcas y modelos».
        GoRoute(
          path: '/taller/bike-encyclopedia',
          redirect: (context, state) => '/taller/marcas-modelos',
        ),

        GoRoute(
          path: '/taller/spoke-calculator',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            workshopPart,
            () => workshop.SpokeLengthCalculatorPage(),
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
              stockPart,
              () => stock.ProductListPage(
                initialCategoryId: categoryId,
                initialSupplierId: supplierId,
                refreshToken: refreshToken,
                catalogScope: stock.InventoryCatalogScope.products,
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
                stockPart,
                () => stock.ProductFormPage(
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
                stockPart,
                () => stock.ProductImportPage(),
              ),
            ),
            // Lo que hay que mirar en la mano (2026-12-23).
            GoRoute(
              path: 'to-look-at',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                stockPart,
                () => stock.ProductSheetDoubtsPage(),
              ),
            ),
            // Fichas repetidas y su unión (R-72, 2026-12-11).
            GoRoute(
              path: 'duplicates',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                stockPart,
                () => stock.ProductDuplicatesPage(),
              ),
              routes: [
                GoRoute(
                  path: ':groupId',
                  pageBuilder: (context, state) =>
                      _buildDeferredPageWithNoTransition(
                    context,
                    state,
                    stockPart,
                    () => stock.ProductMergePage(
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
                  stockPart,
                  () => stock.ProductFormPage(
                    productId: id,
                    lockProductType: true,
                    initialSection: state.uri.queryParameters['tab'] == 'sheet'
                        ? stock.ProductFormSection.sheet
                        : stock.ProductFormSection.general,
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
                  stockPart,
                  () => stock.ProductSetConversionPage(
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
              stockPart,
              () => stock.ServiceListPage(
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
                stockPart,
                () => stock.ProductFormPage(
                  initialProductType: stock.ProductType.service,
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
                stockPart,
                () => stock.ServicePricesPage(),
              ),
            ),
            GoRoute(
              path: ':id/edit',
              pageBuilder: (context, state) {
                final id = state.pathParameters['id']!;
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  stockPart,
                  () => stock.ProductFormPage(
                    productId: id,
                    initialProductType: stock.ProductType.service,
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
            stockPart,
            () => stock.HierarchicalCategoryPage(),
          ),
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) {
                final parentId = state.uri.queryParameters['parent'];
                return _buildDeferredPageWithNoTransition(
                  context,
                  state,
                  stockPart,
                  () => stock.CategoryFormPage(parentCategoryId: parentId),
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
                  stockPart,
                  () => stock.HierarchicalCategoryPage(categoryId: id),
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
                      stockPart,
                      () => stock.CategoryFormPage(categoryId: id),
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
            stockPart,
            () => stock.BrandListPage(),
          ),
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                stockPart,
                () => stock.BrandFormPage(),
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
                  stockPart,
                  () => stock.BrandPage(brandId: id),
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
                      stockPart,
                      () => stock.BrandPage(brandId: id, startEditing: true),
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
            stockPart,
            () => stock.StockMovementsPage(),
          ),
        ),
        GoRoute(
          path: '/inventory/count',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => stock.StockCountPage(
              group: state.uri.queryParameters['group'],
            ),
          ),
        ),
        GoRoute(
          path: '/inventory/photos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => stock.StorePhotosPage(),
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
              salesPart,
              () => sales.InvoiceListPage(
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
          path: '/sales/transferencias/:id',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => sales.IncomingTransferPage(id: state.pathParameters['id']!),
          ),
        ),
        GoRoute(
          path: '/sales/invoices/new',
          pageBuilder: (context, state) {
            final jobId = state.uri.queryParameters['job_id'];
            final customerId = state.uri.queryParameters['customer_id'];
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              salesPart,
              () => sales.InvoiceFormPage(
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
              salesPart,
              () => sales.InvoiceFormPage(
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
              salesPart,
              () => sales.InvoicePaymentPage(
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
              salesPart,
              () => sales.InvoiceFormPage(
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
              salesPart,
              () => sales.PaymentsPage(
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
              salesPart,
              () => sales.PaymentEditPage(paymentId: id),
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
              salesPart,
              () => sales.PaymentDetailPage(paymentId: id),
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
              salesPart,
              () => sales.CustomerQuotesPage(initialQuoteId: quoteId),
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
              salesPart,
              () => sales.CustomerQuoteDetailPage(quoteId: id),
            );
          },
        ),

        // Sales Reports
        GoRoute(
          path: '/sales/reports',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => sales.SalesReportsPage(),
          ),
        ),
        GoRoute(
          path: '/sales/reports/by-product',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => sales.SalesByProductPage(),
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
              salesPart,
              () => sales.SalesByProductDetailPage(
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
            salesPart,
            () => sales.SalesByCustomerPage(),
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
              officePart,
              () => MainLayout(
                child: office.EmployeeChatPage(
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
            stockPart,
            () => stock.SupplierListPage(),
          ),
        ),
        GoRoute(
          path: '/purchases/suppliers/new',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => stock.SupplierFormPage(),
          ),
        ),
        GoRoute(
          path: '/purchases/suppliers/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              stockPart,
              () => stock.SupplierDetailPage(supplierId: id),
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
              stockPart,
              () => stock.SupplierFormPage(supplierId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => NewScreenGate(
              'compras',
              title: 'Facturas de compra',
              fresh: (_) => stock.PurchasesPage(),
              usual: (_) => stock.PurchaseInvoiceListPage(),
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
              stockPart,
              () => stock.PurchaseInvoiceFormPage(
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
              stockPart,
              () => MainLayout(
                child: stock.PurchasePaymentsListPage(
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
              stockPart,
              () => stock.PurchasePaymentEditPage(paymentId: id),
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
              stockPart,
              () => stock.PurchasePaymentDetailPage(paymentId: id),
            );
          },
        ),
        GoRoute(
          path: '/purchases/assistant',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => stock.IntelligentPurchasingWorkspacePage(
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
            stockPart,
            () => stock.StockCartPage(
                supplierId: state.pathParameters['supplierId']!),
          ),
        ),
        GoRoute(
          path: '/purchases/needs',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            stockPart,
            () => stock.StockNeedsPage(),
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
            stockPart,
            () => stock.SupplierBoxPage(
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
              stockPart,
              () => stock.PurchaseReceiptDetailPage(receiptId: receiptId),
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
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              stockPart,
              () {
                Widget form(BuildContext _) => stock.PurchaseInvoiceFormPage(
                      invoiceId: id,
                      referrer: referrer,
                      // `?edit=true`: the list's «Editar» already said what the
                      // operator wants; the form must not ask a second time.
                      startInEditMode:
                          state.uri.queryParameters['edit'] == 'true',
                      exitGuardScope: purchaseInvoiceExitKey(state),
                    );
                // Mirarla es su hoja; escribirla, el formulario.
                return NewScreenGate(
                  'compras',
                  title: 'Compra',
                  fresh: (context) =>
                      state.uri.queryParameters['edit'] == 'true'
                          ? form(context)
                          : stock.PurchasePage(purchaseId: id),
                  usual: form,
                );
              },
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
              stockPart,
              () => NewScreenGate(
                'compras',
                title: 'Compra',
                fresh: (_) => stock.PurchasePage(purchaseId: id),
                usual: (_) => stock.PurchaseInvoiceFormPage(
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
              stockPart,
              () => NewScreenGate(
                'compras',
                title: 'Compra',
                fresh: (_) => stock.PurchasePage(purchaseId: id),
                usual: (_) => stock.PurchaseInvoiceFormPage(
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
              stockPart,
              () => stock.PurchasePaymentFormPage(invoiceId: id),
            );
          },
        ),

        // POS Module
        GoRoute(
          path: '/pos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => MainLayout(
              child: sales.POSDashboardPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/pos/cart',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => MainLayout(
              child: sales.POSCartPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/pos/payment',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            salesPart,
            () => MainLayout(
              child: sales.POSPaymentPage(),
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
              salesPart,
              () => MainLayout(
                child: sales.POSReceiptPage(transaction: transaction),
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
            homePart,
            () => home.MyProfilePage(),
          ),
        ),
        GoRoute(
          path: '/settings',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.SettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/factory-reset',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.FactoryResetPageNew(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/backup',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.BackupManagementPage(),
          ),
        ),
        GoRoute(
          path: '/settings/appearance',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.AppearanceSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/company',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.CompanySettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/business-hours',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.BusinessHoursSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/users',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.UserManagementPage(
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
            officePart,
            () => MainLayout(
              child: office.WhatsAppSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/meta',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            // Deferred page classes cannot be constructed with const.
            // ignore: prefer_const_constructors
            () => MainLayout(
              child: office.MetaSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/payment-methods',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.PaymentMethodsSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/payment-terminals',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            // Deferred page classes cannot be constructed with const.
            // ignore: prefer_const_constructors
            () => MainLayout(
              child: office.PaymentTerminalsSettingsPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/bluetooth-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.BluetoothScannerPage(),
          ),
        ),
        GoRoute(
          path: '/settings/keyboard-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.KeyboardScannerPage(),
          ),
        ),
        GoRoute(
          path: '/settings/remote-scanner',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.RemoteScannerPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/phones',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(child: office.PhoneLinksPage()),
          ),
        ),
        // Los avisos en este teléfono, a pantalla completa: su flecha apunta a
        // la barra de Safari. `?llego=1` la abre el aviso de prueba.
        GoRoute(
          path: '/settings/avisos',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.NoticesHerePage(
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
            officePart,
            () => MainLayout(child: office.ShopComputersPage()),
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
            entryPart,
            () => entry.PhoneSignInPage(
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
            entryPart,
            () => MainLayout(
              child: entry.PhoneLinkAcceptPage(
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
            officePart,
            () => office.NiimbotSettingsPage(),
          ),
        ),
        GoRoute(
          path: '/label-printer',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.LabelPrinterPage(),
          ),
        ),
        GoRoute(
          path: '/settings/notifications',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => MainLayout(
              child: office.NotificationSettingsPage(),
            ),
          ),
        ),

        // HR routes
        GoRoute(
          path: '/hr/employees',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => office.EmployeeListPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/employees/:id',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => office.EmployeeDetailPage(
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
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => office.ShiftPlanningPage(),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/attendances',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => office.AttendancesPage(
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
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  MainLayout(child: office.KioskModePage(embedded: true)),
            ),
          ),
        ),
        GoRoute(
          path: '/hr/medical-leaves',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.hrManagement,
              authorizedBuilder: (_) => office.MedicalLeavesPage(),
            ),
          ),
        ),
        // Era una pantalla vacía («Próximamente»). Una pestaña guardada que
        // la recuerde abre los trabajadores.
        GoRoute(
          path: '/hr/contracts',
          redirect: (context, state) => '/hr/employees',
        ),
        GoRoute(
          path: '/hr/payroll',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.payroll,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  office.PayrollRedesignRoute(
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
            officePart,
            () => ErpAuthorizationGate(
              area: ErpAuthorizationArea.payroll,
              authorizedBuilder: (_) =>
                  // A deferred class cannot participate in a const expression.
                  // ignore: prefer_const_constructors
                  MainLayout(
                title: 'Importar cartola',
                child: office.PayrollReconciliationPage(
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
            officePart,
            () => MainLayout(child: office.ProblemReportsPage()),
          ),
        ),
        GoRoute(
          path: '/reportes/:id',
          pageBuilder: (context, state) {
            final id = state.pathParameters['id']!;
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              officePart,
              () => MainLayout(child: office.ProblemReportsPage(reportId: id)),
            );
          },
        ),

        // Website Module
        GoRoute(
          path: '/website',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            sitePart,
            () => site.WebsiteManagementPage(),
          ),
          routes: [
            // Page Management (Dec 2025)
            GoRoute(
              path: 'pages',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                sitePart,
                () => site.PageManagementPage(),
              ),
            ),
            // Navigation Management (Dec 2025)
            GoRoute(
              path: 'navigation',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                sitePart,
                () => site.NavigationManagementPage(),
              ),
            ),
            // Canonical CTA/navigation integrity view
            GoRoute(
              path: 'destinations',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                sitePart,
                () => site.WebsiteDestinationManagementPage(),
              ),
            ),
            // Integrations (Dec 2025)
            GoRoute(
              path: 'integrations',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                sitePart,
                () => site.IntegrationsPage(),
              ),
            ),
            // SEO Settings (Dec 2025)
            GoRoute(
              path: 'seo',
              pageBuilder: (context, state) =>
                  _buildDeferredPageWithNoTransition(
                context,
                state,
                sitePart,
                () => site.SeoSettingsPage(),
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
                sitePart,
                () => site.WebsitePresencePage(),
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
                sitePart,
                () => site.ShippingZonesPage(),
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
                  sitePart,
                  () => site.WebsiteCatalogPage(
                    initialTab: site.CatalogWorkspaceTab.values.firstWhere(
                      (value) => value.name == tab,
                      orElse: () => site.CatalogWorkspaceTab.products,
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
                  sitePart,
                  () => site.OnlineOrdersPage(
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
                sitePart,
                () => site.WebsiteSettingsPage(),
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
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.MailWorkPage(
              initialProviderMessageId: state.uri.queryParameters['messageId'],
              initialMessageId: state.uri.queryParameters['mail'],
            ),
            pageKeyOverride: state.pageKey,
          ),
        ),
        // La bandeja de cada proveedor (Gmail y Zoho en vivo): conectar una
        // casilla, borradores, spam y papelera.
        GoRoute(
          path: '/mail/bandeja',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.MailInboxPage(
              initialProviderId: state.uri.queryParameters['providerId'],
              initialMessageId: state.uri.queryParameters['messageId'],
              initialOpenRequestId: state.uri.queryParameters['openRequest'],
              initialConnectProviderId: state.uri.queryParameters['connect'],
            ),
            pageKeyOverride: state.pageKey,
          ),
        ),

        // Internal File Storage
        GoRoute(
          path: '/storage',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.StoragePage(
              initialFileId: state.uri.queryParameters['file'],
              initialOpenRequestId: state.uri.queryParameters['openRequest'],
            ),
            pageKeyOverride: state.pageKey,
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
            officePart,
            () => office.WhatsAppWebModulePage(),
          ),
        ),

        // ── Native Spreadsheets ──
        GoRoute(
          path: '/tools/spreadsheets',
          pageBuilder: (context, state) => _buildDeferredPageWithNoTransition(
            context,
            state,
            officePart,
            () => office.SpreadsheetDashboardPage(),
          ),
        ),
        GoRoute(
          path: '/tools/spreadsheets/:id',
          onExit: (context, state) => officePart.mayLeave(
            () => office.SpreadsheetEditorExitGuard.canExit(
              state.pathParameters['id'] ?? '',
            ),
          ),
          pageBuilder: (context, state) {
            final id = state.pathParameters['id'] ?? '';
            return _buildDeferredPageWithNoTransition(
              context,
              state,
              officePart,
              () => office.SpreadsheetEditorPage(spreadsheetId: id),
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
              officePart,
              () => office.GoogleSheetsModulePage(sheetUrl: url),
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
              officePart,
              () => office.NotionModulePage(workspaceUrl: url),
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
              officePart,
              () => office.AnalyticsDashboardPage(dashboardUrl: url),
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
              officePart,
              () => office.GenericWebToolPage(url: url, name: name),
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

  /// Los pedazos del ERP, uno por área. En la web cada uno baja la primera vez
  /// que se abre una de sus pantallas (`ProgramPart`); en el Mac y en Android ya
  /// vienen con la app.
  ///
  /// Una página dice de cuál sale, y su constructor sólo nombra cosas de ése:
  /// lo cuida `test/unit/erp_web_program_parts_test.dart`.
  static final entryPart = ProgramPart('entry', () => entry.loadLibrary());
  static final homePart = ProgramPart('home', () => home.loadLibrary());
  static final workshopPart = ProgramPart(
    'workshop',
    () => _withSiteFonts(workshop.loadLibrary()),
  );
  static final salesPart = ProgramPart('sales', () => sales.loadLibrary());
  static final stockPart = ProgramPart('stock', () => stock.loadLibrary());
  static final moneyPart = ProgramPart('money', () => money.loadLibrary());
  static final sitePart = ProgramPart(
    'site',
    () => _withSiteFonts(site.loadLibrary()),
  );
  static final officePart = ProgramPart('office', () => office.loadLibrary());
  static final storePart = ProgramPart(
    'store',
    () => _withSiteFonts(store.loadLibrary()),
  );

  /// Las letras del sitio llegan con el pedazo que las usa.
  static Future<void> _withSiteFonts(Future<dynamic> library) =>
      Future.wait([library, loadSiteFonts()]);

  static final List<ProgramPart> parts = [
    entryPart,
    homePart,
    workshopPart,
    salesPart,
    stockPart,
    moneyPart,
    sitePart,
    officePart,
    storePart,
  ];

  /// Una página suelta de la tienda, con su encabezado y su pie.
  static Page<dynamic> _buildStorePage(
    BuildContext context,
    GoRouterState state,
    Widget Function() page, {
    bool enablePageViewScrolling = true,
  }) =>
      _buildPageWithNoTransition(
        context,
        state,
        ProgramPartView(
          part: storePart,
          frame: _storeFrame,
          builder: (_) => store.PublicStoreWrapper(
            enablePageViewScrolling: enablePageViewScrolling,
            child: page(),
          ),
        ),
      );

  /// La tienda trae su propio marco: antes de bajarla, sólo el fondo.
  static Widget _storeFrame(BuildContext context, Widget body) =>
      Scaffold(body: body);

  /// Una página de la tienda montada en el ERP (`store.ErpStoreShell`).
  static Page<dynamic> _buildShellPage(String key, Widget Function() page) =>
      buildPublicStoreShellPage(
        key,
        ProgramPartView(part: storePart, builder: (_) => page()),
      );

  /// Una página del ERP. Mientras su pedazo baja, el marco queda puesto con la
  /// espera al medio, y con la vuelta si se abrió encima de otra: ahí abajo
  /// puede haber algo a medio escribir.
  static Page<void> _buildDeferredPageWithNoTransition(
    BuildContext context,
    GoRouterState state,
    ProgramPart part,
    Widget Function() widgetBuilder, {
    LocalKey? pageKeyOverride,
  }) {
    return CustomTransitionPage<void>(
      key: pageKeyOverride ?? workspacePageKey(state),
      child: ProgramPartView(
        part: part,
        // A page older than the last deploy cannot load the ERP's parts
        // (`DeferredLoadFailure`): it says so beside the sidebar instead of
        // building the route without its code.
        frame: (context, body) => identical(part, entryPart)
            // Quien está entrando todavía no tiene menú.
            ? Scaffold(body: body)
            : MainLayout(
                title: getRouteTitle(state.uri.toString()),
                onBackPressed: ReturnNavigation.canReturn(context)
                    ? () => ReturnNavigation.close(
                          context,
                          fallbackRoute: '/dashboard',
                        )
                    : null,
                body: body,
              ),
        builder: (context) {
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
        },
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _routedPageSurface(state, child),
    );
  }
}
