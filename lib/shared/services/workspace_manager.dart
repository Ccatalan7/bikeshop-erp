import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb, listEquals;
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/web_url.dart';
import 'screen_opens.dart';

import 'package:go_router/go_router.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';

import 'navigation_service.dart' show NavigationChromeMode;

const double workspaceMinDrawerWidth = 200.0;
const double workspaceMaxDrawerWidth = 400.0;
const double workspaceDefaultDrawerWidth = 280.0;

const _browserWorkspaceSessionPrefsKey =
    'vinabike_browser_workspace_session_v1';
const _browserWorkspaceSessionVersion = 1;
const _browserWorkspacePersistDelay = Duration(milliseconds: 250);

/// Las pestañas que había al instalar una versión nueva, para la app que se
/// abre enseguida. Se usa una vez.
const _reopenAfterUpdatePrefsKey = 'vinabike_reopen_after_update_v1';
const _reopenAfterUpdateVersion = 1;
const _reopenAfterUpdateWindow = Duration(minutes: 30);

/// Quien marca su salida el sábado vuelve el lunes o el martes.
const _reopenAfterShiftWindow = Duration(days: 7);

const _browserBrandLabels = <String, String>{
  'aliexpress': 'AliExpress',
  'amazon': 'Amazon',
  'ebay': 'eBay',
  'facebook': 'Facebook',
  'google': 'Google',
  'instagram': 'Instagram',
  'linkedin': 'LinkedIn',
  'mercadolibre': 'Mercado Libre',
  'microsoft': 'Microsoft',
  'shopify': 'Shopify',
  'whatsapp': 'WhatsApp',
  'youtube': 'YouTube',
};

const _compoundPublicSuffixPrefixes = <String>{
  'ac',
  'co',
  'com',
  'edu',
  'gov',
  'net',
  'org',
};

const _initialWorkspaceRouteRoots = <String>[
  '/mail',
  '/storage',
  '/dashboard',
  '/accounting',
  '/inventory',
  '/sales',
  '/purchases',
  '/taller',
  '/clientes',
  '/hr',
  '/pos',
  '/tools',
  '/settings',
  '/website',
  '/chat',
];

/// Returns the ERP route represented by a browser URL, including its query
/// string, or `null` when the URL is not a workspace route.
///
/// Keeping this independent from the live browser location lets startup pass
/// the URL captured before the unauthenticated router redirects through login.
String? resolveInitialWorkspaceRoute(String? browserUrl) {
  if (browserUrl == null || browserUrl.trim().isEmpty) return null;

  final uri = Uri.tryParse(browserUrl);
  if (uri == null) return null;

  final path = uri.path;
  final isWorkspaceRoute = _initialWorkspaceRouteRoots.any(
    (root) => path == root || path.startsWith('$root/'),
  );
  if (!isWorkspaceRoute) return null;

  if (uri.hasScheme && uri.hasAuthority) {
    return workspaceRouteIdentity(
      uri.toString().replaceFirst(uri.origin, ''),
    );
  }
  return workspaceRouteIdentity(uri.toString());
}

String workspaceRoutePath(String route) {
  return Uri.tryParse(route)?.path ?? route.split('?').first;
}

/// Whether an authenticated workspace route composes the global application
/// navigation beside its content.
///
/// The ERP-mounted storefront/editor is deliberately full-bleed: it owns its
/// contextual command bar and canvas, but still participates in workspace
/// tabs and the right toolbar. Reserving the ordinary drawer width for it
/// creates an empty strip because no `MainLayout` exists on these routes.
bool workspaceRouteUsesAppNavigation(String route) =>
    !workspaceRouteIsStore(route);

/// Whether [route] is the store as the ERP mounts it: `/tienda` and what is
/// under it, and its information pages, which keep their own addresses
/// (`/nosotros`, `/envios`…).
bool workspaceRouteIsStore(String route) {
  final path = workspaceRoutePath(route);
  return path == '/tienda' ||
      path.startsWith('/tienda/') ||
      path.startsWith('/') && publicPolicySlugs.contains(path.substring(1));
}

/// Returns the durable identity of an ERP workspace route.
///
/// `openRequest` is a one-use UI signal: it must reach GoRouter so a page can
/// reopen an already selected record, but it must never create another tab,
/// become a pinned-tab identity, or remain in Back/Forward history.
String workspaceRouteIdentity(String route) {
  final uri = Uri.tryParse(route);
  if (uri == null || !uri.queryParameters.containsKey('openRequest')) {
    return route;
  }

  final durableParameters = <String, dynamic>{
    for (final entry in uri.queryParametersAll.entries)
      if (entry.key != 'openRequest')
        entry.key: entry.value.length == 1 ? entry.value.single : entry.value,
  };
  if (durableParameters.isEmpty) {
    return uri
        .replace(query: '')
        .toString()
        .replaceFirst(RegExp(r'\?(?=#|$)'), '');
  }
  return uri.replace(queryParameters: durableParameters).toString();
}

/// Las páginas abiertas en [router], de la de abajo a la que se ve.
///
/// La dirección de go_router (`RouteMatchList.uri`) es sólo la de abajo; las
/// abiertas encima con `push` llevan la suya.
List<String> workspaceOpenPages(GoRouter router) {
  final configuration = router.routerDelegate.currentConfiguration;
  return [
    configuration.uri.toString(),
    for (final match in configuration.matches)
      if (match is ImperativeRouteMatch) match.matches.uri.toString(),
  ];
}

String buildBrowserWorkspaceRoute({
  required String url,
  String? title,
}) {
  final cleanTitle = title?.trim();
  return Uri(
    path: '/tools/web',
    queryParameters: {
      'url': url,
      if (cleanTitle != null && cleanTitle.isNotEmpty) 'name': cleanTitle,
    },
  ).toString();
}

String _cleanBrowserIdentityText(String? value, {int maxLength = 80}) {
  final clean = value?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  if (clean.length <= maxLength) return clean;
  return '${clean.substring(0, maxLength - 3)}...';
}

/// Human-readable site owner for browser chrome.
///
/// Pages may provide `og:site_name`/`application-name`; when they do not, the
/// registrable-looking host segment supplies a stable fallback. The small
/// override table preserves brand capitalization that DNS necessarily loses.
String browserWorkspaceSiteLabel(
  String url, {
  String? declaredSiteName,
}) {
  final declared = _cleanBrowserIdentityText(declaredSiteName);
  if (declared.isNotEmpty) return declared;

  final uri = Uri.tryParse(url.trim());
  final host = uri?.host.toLowerCase() ?? '';
  if (host.isEmpty) return 'Navegador web';

  final labels = host.split('.').where((part) => part.isNotEmpty).toList();
  if (labels.isEmpty) return 'Navegador web';

  var candidateIndex = labels.length == 1 ? 0 : labels.length - 2;
  if (labels.length >= 3 &&
      labels.last.length == 2 &&
      _compoundPublicSuffixPrefixes.contains(labels[labels.length - 2])) {
    candidateIndex = labels.length - 3;
  }
  final candidate = labels[candidateIndex];
  final branded = _browserBrandLabels[candidate];
  if (branded != null) return branded;

  return candidate
      .split(RegExp(r'[-_]'))
      .where((part) => part.isNotEmpty)
      .map(
        (part) => part.length == 1
            ? part.toUpperCase()
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');
}

/// Context-rich title for a constrained browser tab.
///
/// A document title such as `Details` is meaningful only after its site owner
/// is named. Titles already carrying that identity are left untouched.
String browserWorkspaceDisplayTitle({
  required String url,
  String? pageTitle,
  String? declaredSiteName,
}) {
  final site = browserWorkspaceSiteLabel(
    url,
    declaredSiteName: declaredSiteName,
  );
  final page = _cleanBrowserIdentityText(pageTitle, maxLength: 140);
  if (page.isEmpty) return site;

  String comparable(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u00c0-\u024f]+'), '');

  final comparableSite = comparable(site);
  final comparablePage = comparable(page);
  if (comparableSite.isEmpty || comparablePage.contains(comparableSite)) {
    return page;
  }
  return '$site · $page';
}

String? sanitizeBrowserFaviconUrl(String? value) {
  final clean = value?.trim() ?? '';
  if (clean.isEmpty || clean.length > 2048) return null;
  final uri = Uri.tryParse(clean);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return null;
  }
  return uri.toString();
}

/// Whether a browser URL is safe and useful to restore as an ERP workspace.
///
/// AliExpress can expose an image-CDN URL as Android's provisional
/// `onCreateWindow` request URL. Old builds persisted that transport hint as a
/// real tab, so the broken image surface survived app updates indefinitely.
/// Keep this exclusion deliberately host-specific: ordinary image pages and
/// every other HTTP(S) workspace remain restorable.
bool isRestorableBrowserWorkspaceUri(Uri uri) {
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;
  return host != 'aliexpress-media.com' &&
      !host.endsWith('.aliexpress-media.com');
}

String inferWorkspaceModuleRoot(String route) {
  if (workspaceRouteIsStore(route)) return '/tienda';
  final path = workspaceRoutePath(route);
  const moduleRoots = [
    '/accounting',
    '/tax-reports',
    '/clientes',
    '/taller',
    '/inventory',
    '/sales',
    '/purchases',
    '/pos',
    '/hr',
    '/website',
    '/mail',
    '/storage',
    '/chat',
    '/tools',
    '/settings',
    '/reportes',
    '/dashboard',
  ];

  for (final root in moduleRoots) {
    if (path == root || path.startsWith('$root/')) {
      return root;
    }
  }

  final segments = path.split('/').where((segment) => segment.isNotEmpty);
  return segments.isEmpty ? '/dashboard' : '/${segments.first}';
}

/// Maps route paths to human-readable titles for workspace tabs
String getRouteTitle(String path) {
  // Remove query parameters and clean the path
  final uri = Uri.tryParse(path);
  final cleanPath = uri?.path ?? path.split('?').first;

  if (cleanPath == '/tools/web') {
    final webName = uri?.queryParameters['name']?.trim();
    if (webName != null && webName.isNotEmpty) return webName;

    final webUrl = uri?.queryParameters['url']?.trim();
    if (webUrl != null && webUrl.isNotEmpty) {
      final parsedWebUrl = Uri.tryParse(webUrl);
      if (parsedWebUrl?.host.isNotEmpty == true) {
        return parsedWebUrl!.host;
      }
    }

    return 'Navegador web';
  }

  // Route to title mappings
  final Map<String, String> routeTitles = {
    // Dashboard
    '/dashboard': 'Dashboard',
    '/profile': 'Mi perfil',

    // Accounting
    '/accounting/accounts': 'Plan de cuentas',
    '/accounting/accounts/new': 'Nueva cuenta',
    '/accounting/journal-entries': 'Asientos contables',
    '/accounting/journal-entries/new': 'Nuevo asiento',
    '/accounting/reports': 'Reportes financieros',
    '/accounting/reports/income-statement': 'Estado de resultados',
    '/accounting/reports/balance-sheet': 'Balance general',
    '/accounting/expenses': 'Gastos',
    '/accounting/expenses/new': 'Nuevo gasto',
    '/accounting/expense-categories': 'Categorías de gasto',
    '/accounting/bank-reconciliation': 'Conciliación bancaria',
    '/accounting/available': 'Disponible',
    '/accounting/months': 'Resultado del mes',
    '/accounting/cash': 'Caja',
    '/accounting/cash/count': 'Contar la caja',
    '/accounting/cash/day-close': 'Cierre del día',

    // Tax Reports
    '/tax-reports/f29': 'Formulario F29',

    // CRM / Clientes
    '/clientes': 'Clientes',
    '/clientes/nuevo': 'Nuevo cliente',
    '/clientes/bicicletas': 'Directorio de bicicletas',

    // Bikeshop / Taller
    '/taller': 'Taller',
    '/taller/pegas': 'Trabajos',
    '/taller/pegas/nueva': 'Nuevo trabajo',
    '/taller/calendario': 'Calendario del taller',
    '/taller/bicicletas': 'Bicicletas',
    '/taller/marcas-modelos': 'Marcas y modelos',
    '/taller/nueva-pega': 'Nuevo trabajo',
    '/taller/estados': 'Estados de trabajos',
    '/taller/sujetos': 'Catálogo de elementos',
    '/taller/avisos': 'Avisos y garantía',
    '/taller/metricas': 'Métricas del taller',
    '/taller/manual': 'Manual del taller',
    '/taller/claude': 'Claude en los chats',
    '/taller/marcas-bicicletas': 'Marcas de bicicletas',

    '/taller/spoke-calculator': 'Calcular rayos',

    // Inventory
    '/inventory/products': 'Productos',
    '/inventory/products/new': 'Nuevo producto',
    '/inventory/products/import': 'Importar productos',
    '/inventory/products/duplicates': 'Fichas repetidas',
    '/inventory/products/to-look-at': 'Mirar en la bodega',
    '/inventory/services': 'Servicios',
    '/inventory/services/new': 'Nuevo servicio',
    '/inventory/services/prices': 'Precios de servicios',
    '/inventory/categories': 'Categorías',
    '/inventory/categories/new': 'Nueva categoría',
    '/inventory/brands': 'Marcas',
    '/inventory/count': 'Contar la bodega',
    '/inventory/photos': 'Fotos para la tienda',
    '/inventory/brands/new': 'Nueva marca',
    '/inventory/movements': 'Movimientos de stock',
    '/inventory/stock-movements': 'Movimientos de stock',
    '/inventory/stock-adjustments': 'Ajustes de stock',

    // Sales
    '/sales/invoices': 'Facturas de venta',
    '/sales/invoices/new': 'Nueva factura',
    '/sales/payments': 'Pagos recibidos',
    '/sales/quotes': 'Cotizaciones',
    '/sales/payments/new': 'Nuevo pago',
    '/sales/reports': 'Informes de ventas',
    '/sales/reports/by-product': 'Ventas por artículo',
    '/sales/reports/by-customer': 'Ventas por cliente',

    // Purchases. `/purchases` is the list the menu calls «Facturas de
    // compra» (2026-11-08); without these the tabs read the path: «Purchases»,
    // «New», «RECEIPTS».
    '/purchases': 'Facturas de compra',
    '/purchases/new': 'Nuevo documento',
    '/purchases/invoices': 'Facturas de compra',
    '/purchases/invoices/new': 'Nueva compra',
    '/purchases/suppliers': 'Proveedores',
    '/purchases/suppliers/new': 'Nuevo proveedor',
    '/purchases/payments': 'Pagos a proveedores',
    '/purchases/assistant': 'Asistente de compras',
    '/purchases/needs': 'Lo que no puede faltar',
    '/purchases/smart-list': 'Lo que no puede faltar',

    // POS
    '/pos': 'Punto de venta',
    '/pos/cart': 'Carrito POS',
    '/pos/payment': 'Pago POS',
    '/pos/receipt': 'Recibo POS',

    // HR
    '/hr/employees': 'Trabajadores',
    '/hr/employees/new': 'Nuevo trabajador',
    '/hr/contracts': 'Contratos',
    '/hr/planning': 'Planificación',
    '/hr/attendance': 'Asistencia',
    '/hr/attendances': 'Asistencias',
    '/hr/kiosk': 'Modo kiosko',
    '/hr/medical-leaves': 'Licencias médicas',
    '/hr/payroll': 'Nóminas',
    '/hr/payroll/reconcile': 'Importar cartola',

    // Website
    '/website': 'Sitio web',
    '/website/pages': 'Gestión de páginas',
    '/website/navigation': 'Navegación',
    '/website/destinations': 'Destinos y enlaces',
    '/website/product-visibility': 'Catálogo de la tienda',
    '/website/orders': 'Pedidos online',
    '/website/shipping': 'Envíos',
    '/website/settings': 'Configuración del sitio',
    '/website/integrations': 'Integraciones',
    '/website/seo': 'SEO',
    '/website/reportes': 'Reportes del sitio',

    // Mail: los dos modos son el mismo Correo (2026-11-07).
    '/mail': 'Correo',
    '/mail/bandeja': 'Correo',

    // Storage
    '/storage': 'Archivos',
    '/chat': 'Mensajería',

    // Settings
    '/settings': 'Configuración',
    '/settings/appearance': 'Apariencia',
    '/settings/company': 'Datos de la empresa',
    '/settings/whatsapp': 'WhatsApp',
    '/settings/meta': 'Instagram y Messenger',
    '/settings/notifications': 'Notificaciones',
    '/settings/label-printer': 'Impresora de etiquetas',
    '/settings/business-hours': 'Horario de atención',
    '/settings/users': 'Usuarios y roles',
    '/settings/payment-methods': 'Métodos de pago',
    '/settings/payment-terminals': 'Terminales y abonos',
    '/settings/bluetooth-scanner': 'Escáner Bluetooth',
    '/settings/keyboard-scanner': 'Escáner USB',
    '/settings/remote-scanner': 'Escáner remoto',
    '/settings/phones': 'Celulares vinculados',
    '/settings/shop-computer': 'Computador del taller',
    '/settings/avisos': 'Avisos en este teléfono',
    '/settings/backup': 'Respaldos',
    '/settings/factory-reset': 'Reseteo de fábrica',

    // Tools
    '/tools/web': 'Portal Web',
    '/tools/spreadsheets': 'Planillas',
    '/tools/whatsapp-web': 'WhatsApp Web',
    '/tools/sheets': 'Google Sheets',
    '/tools/notion': 'Notion',
    '/tools/analytics': 'Analytics',

    // WebView modules
    '/webview/feria-del-disco': 'Feria del Disco',
    '/webview/google-maps': 'Google Maps',
    '/webview/custom': 'WebView',
  };

  // First check for exact match
  if (routeTitles.containsKey(cleanPath)) {
    return routeTitles[cleanPath]!;
  }

  // Check for pattern matches (routes with parameters like :id)
  if (cleanPath.startsWith('/inventory/products/duplicates/')) {
    return 'Unir fichas';
  }

  // Handle /clientes/:id/editar → "Editar Cliente"
  if (cleanPath.contains('/editar') || cleanPath.contains('/edit')) {
    if (cleanPath.startsWith('/clientes/')) return 'Editar cliente';
    if (cleanPath.startsWith('/inventory/products/')) return 'Editar producto';
    if (cleanPath.startsWith('/inventory/categories/')) {
      return 'Editar categoría';
    }
    if (cleanPath.startsWith('/inventory/brands/')) return 'Editar marca';
    if (cleanPath.startsWith('/sales/invoices/')) return 'Editar factura';
    if (cleanPath.startsWith('/sales/payments/')) return 'Editar pago';
    if (cleanPath.startsWith('/purchases/invoices/')) return 'Editar compra';
    if (cleanPath.startsWith('/purchases/payments/')) {
      return 'Editar pago a proveedor';
    }
    if (RegExp(r'^/purchases/[^/]+/edit$').hasMatch(cleanPath)) {
      return 'Editar factura de compra';
    }
    if (cleanPath.startsWith('/purchases/suppliers/')) {
      return 'Editar proveedor';
    }
    if (cleanPath.startsWith('/accounting/accounts/')) return 'Editar cuenta';
    if (cleanPath.startsWith('/accounting/expenses/')) return 'Corregir gasto';
    if (cleanPath.startsWith('/hr/employees/')) return 'Editar trabajador';
    if (cleanPath.startsWith('/taller/pegas/') ||
        cleanPath.startsWith('/taller/pega/')) {
      return 'Editar trabajo';
    }
  }

  // La página de una cosa se llama como la cosa: «Detalle» no cabe y no dice nada.
  if (RegExp(r'^/clientes/[^/]+$').hasMatch(cleanPath)) {
    return 'Cliente';
  }
  if (cleanPath.startsWith('/taller/pegas/revision/')) {
    return 'Diagnóstico rápido';
  }
  if (cleanPath.startsWith('/taller/pegas/firma/')) {
    return 'Condiciones y firma';
  }
  if (cleanPath.startsWith('/taller/bicicletas/celular/')) {
    return 'Ficha de bicicleta';
  }
  if (cleanPath.startsWith('/settings/phones/')) return 'Vincular celular';
  if (cleanPath.startsWith('/settings/entrar/')) return 'Entrar en el taller';
  // `/taller/pegas/:id` is canonical. Keep the former singular spelling in
  // this presentation helper so restored workspace history still gets a
  // useful title even though new navigation always emits the canonical route.
  if (RegExp(r'^/taller/pegas?/[^/]+$').hasMatch(cleanPath)) {
    return 'Trabajo';
  }
  if (RegExp(r'^/sales/invoices/[^/]+$').hasMatch(cleanPath)) {
    return 'Factura';
  }
  if (RegExp(r'^/sales/invoices/[^/]+/payment$').hasMatch(cleanPath)) {
    return 'Cobrar';
  }
  if (RegExp(r'^/purchases/invoices/[^/]+/payment$').hasMatch(cleanPath)) {
    return 'Pagar compra';
  }
  if (RegExp(r'^/sales/payments/[^/]+$').hasMatch(cleanPath)) {
    return 'Pago';
  }
  if (RegExp(r'^/sales/quotes/[^/]+$').hasMatch(cleanPath)) {
    return 'Cotización';
  }
  if (cleanPath.startsWith('/sales/transferencias/')) return 'Transferencia';
  if (cleanPath.startsWith('/sales/reports/by-product/')) {
    return 'Ventas por artículo';
  }
  if (cleanPath.startsWith('/taller/bicicletas/')) return 'Bicicleta';
  if (cleanPath.startsWith('/hr/employees/')) return 'Trabajador';
  if (cleanPath.startsWith('/tools/spreadsheets/')) return 'Planilla';
  if (cleanPath.startsWith('/reportes/')) return 'Reporte';
  if (cleanPath.startsWith('/purchases/cart/')) return 'Carro de compras';
  if (cleanPath.startsWith('/purchases/box/')) return 'Llegó la caja';
  if (RegExp(r'^/purchases/invoices/[^/]+$').hasMatch(cleanPath)) {
    return 'Compra';
  }
  if (RegExp(r'^/purchases/suppliers/[^/]+$').hasMatch(cleanPath)) {
    return 'Proveedor';
  }
  if (RegExp(r'^/purchases/receipts/[^/]+$').hasMatch(cleanPath)) {
    return 'Recepción';
  }
  if (RegExp(r'^/purchases/payments/[^/]+$').hasMatch(cleanPath)) {
    return 'Pago a proveedor';
  }
  if (RegExp(r'^/purchases/[^/]+(/detail)?$').hasMatch(cleanPath)) {
    return 'Factura de compra';
  }
  if (RegExp(r'^/inventory/products/[^/]+$').hasMatch(cleanPath)) {
    return 'Producto';
  }
  // La página de una marca (`/new` ya se resolvió arriba, en la tabla).
  if (RegExp(r'^/inventory/brands/[^/]+$').hasMatch(cleanPath)) {
    return 'Marca';
  }
  if (RegExp(r'^/accounting/expenses/[^/]+$').hasMatch(cleanPath)) {
    return 'Gasto';
  }

  // Fallback: Extract last segment and capitalize
  final segments = cleanPath.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.isNotEmpty) {
    final last = segments.last;
    // Skip UUIDs
    if (RegExp(r'^[0-9a-f-]{36}$').hasMatch(last) && segments.length > 1) {
      return segments[segments.length - 2].replaceAll('-', ' ').toUpperCase();
    }
    return last
        .replaceAll('-', ' ')
        .split(' ')
        .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : w)
        .join(' ');
  }

  return 'Sin título';
}

/// Represents a single workspace tab
class Workspace {
  final String id;
  String title; // Made mutable for dynamic updates
  final String initialRoute;
  String currentRoute; // Track current route for title updates
  final GlobalKey<NavigatorState> navigatorKey;
  GoRouter? router; // Track actual router instance for external navigation
  bool isDrawerVisible;
  double drawerWidth;
  bool isResizingDrawer;
  bool isPinned;

  /// Runtime chrome-density override for this workspace only. `null` means
  /// "follow the user's preferred mode". Never persisted: a workspace opens
  /// with the user's preference and may diverge only by explicit action.
  NavigationChromeMode? chromeModeOverride;
  String? pinnedRouteRoot;
  final List<String> routeHistory;
  int routeHistoryIndex;
  bool isApplyingHistoryNavigation;
  String? browserUrl;
  String? browserTitle;
  String? browserSiteName;
  String? browserFaviconUrl;

  /// El nombre con que se abrió una página («Guía de ingreso»), que la pestaña
  /// conserva mientras la muestra en vez de tomar el del sitio.
  ({Uri page, String title})? givenTitle;

  /// La pestaña desde la que se abrió ésta, y cómo volver a mostrar lo que la
  /// tapaba en el teléfono.
  ({Workspace tab, VoidCallback? coverAgain})? openedFrom;
  bool isHydrated;

  Workspace({
    required this.id,
    required this.title,
    required String initialRoute,
    this.isDrawerVisible = true,
    this.drawerWidth = workspaceDefaultDrawerWidth,
    this.isResizingDrawer = false,
    this.isPinned = false,
    this.pinnedRouteRoot,
    this.browserUrl,
    this.browserTitle,
    this.browserSiteName,
    this.browserFaviconUrl,
    this.isHydrated = true,
  })  : initialRoute = workspaceRouteIdentity(initialRoute),
        currentRoute = workspaceRouteIdentity(initialRoute),
        navigatorKey = GlobalKey<NavigatorState>(),
        routeHistory = [workspaceRouteIdentity(initialRoute)],
        routeHistoryIndex = 0,
        isApplyingHistoryNavigation = false;

  bool get canGoBack => routeHistoryIndex > 0;
  bool get canGoForward => routeHistoryIndex < routeHistory.length - 1;

  final Map<Object, ({String route, bool Function() isOnTop})> _shownRecords =
      {};

  /// [owner] shows the record of [route] inside the page of this tab, whose own
  /// route does not name it (`OpenRecordScope`). A null [route] shows none.
  void showRecord(
    Object owner,
    String? route, {
    required bool Function() isOnTop,
  }) {
    _shownRecords.remove(owner);
    if (route != null) {
      _shownRecords[owner] = (route: route, isOnTop: isOnTop);
    }
  }

  void hideRecord(Object owner) => _shownRecords.remove(owner);

  /// What this tab is showing, the innermost first: the records open inside the
  /// page (the last one shown leads) and then the page itself. A record under a
  /// page pushed on top of it does not count.
  List<String> get shownRoutes => [
        for (final record in _shownRecords.values.toList().reversed)
          if (record.isOnTop()) record.route,
        currentRoute,
      ];

  String get moduleRoot =>
      pinnedRouteRoot ?? inferWorkspaceModuleRoot(currentRoute);

  bool get isBrowserWorkspace =>
      workspaceRoutePath(currentRoute) == '/tools/web' ||
      workspaceRoutePath(initialRoute) == '/tools/web';

  String get shareRoute {
    final url = browserUrl;
    if (!isBrowserWorkspace || url == null || url.isEmpty) {
      return currentRoute;
    }
    return buildBrowserWorkspaceRoute(
      url: url,
      title: browserTitle ?? title,
    );
  }

  bool allowsRoute(String route) {
    if (!isPinned) return true;
    final root = pinnedRouteRoot ?? inferWorkspaceModuleRoot(currentRoute);
    final path = workspaceRoutePath(route);
    if (root == '/dashboard') return path == '/dashboard';
    if (root == '/tienda') return workspaceRouteIsStore(route);
    return path == root || path.startsWith('$root/');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Workspace && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

typedef WorkspaceCloseGuard = Future<bool> Function();

class _WorkspaceCloseGuardRegistration {
  const _WorkspaceCloseGuardRegistration({
    required this.owner,
    required this.guard,
  });

  final Object owner;
  final WorkspaceCloseGuard guard;
}

class _WorkspaceCloseRequestToken {
  const _WorkspaceCloseRequestToken(this.manager, this.workspaceId);

  final WorkspaceManager manager;
  final String workspaceId;
}

/// Manages multiple independent workspace tabs
/// Each workspace has its own GoRouter instance and navigation state
class WorkspaceManager extends ChangeNotifier {
  static const int maxWorkspaces = 10;
  static final Object _closeGuardZoneKey = Object();

  final List<Workspace> _workspaces = [];
  final List<String> _workspaceStackOrderIds = [];
  int _activeIndex = 0;
  bool _isInitialized = false;
  bool _isAIPanelOpen = false;
  String _sessionIdentity;
  Timer? _browserSessionPersistTimer;
  Future<void> _browserSessionPersistTail = Future.value();
  Future<void> _sessionIdentityChangeTail = Future.value();
  late Future<void> _browserSessionReady;
  bool _isRestoringBrowserSession = true;
  int _sessionGeneration = 0;
  int _workspaceIdSequence = 0;
  final Map<String, _WorkspaceCloseGuardRegistration> _workspaceCloseGuards =
      {};
  final Map<String, Future<bool>> _pendingCloseRequests = {};

  List<Workspace> get workspaces => List.unmodifiable(_workspaces);
  List<Workspace> get unpinnedBrowserWorkspaces => List.unmodifiable(
        _workspaces.where(
          (workspace) => workspace.isBrowserWorkspace && !workspace.isPinned,
        ),
      );
  List<Workspace> get workspaceStackOrder => List.unmodifiable(
        _workspaceStackOrderIds
            .map(workspaceById)
            .whereType<Workspace>()
            .toList(),
      );
  int get activeIndex => _activeIndex;
  Workspace? get activeWorkspace =>
      _workspaces.isEmpty ? null : _workspaces[_activeIndex];
  int get activeStackIndex {
    final activeId = activeWorkspace?.id;
    if (activeId == null) return 0;
    final index = _workspaceStackOrderIds.indexOf(activeId);
    return index == -1 ? 0 : index;
  }

  String get workspaceStackSignature => _workspaceStackOrderIds.join('|');
  bool get isInitialized => _isInitialized;
  bool get isAIPanelOpen => _isAIPanelOpen;
  Future<void> get browserSessionReady => _browserSessionReady;

  Workspace? workspaceById(String id) {
    final index = _workspaces.indexWhere((workspace) => workspace.id == id);
    return index == -1 ? null : _workspaces[index];
  }

  /// La página que pidió quien abrió el ERP en el navegador sin haber entrado. Se
  /// abre una vez, al entrar: leer el código de una bici con el iPhone y poner la
  /// clave terminaba en Inicio (2026-12-29).
  String? _askedSignedOut;

  WorkspaceManager({
    String? initialBrowserUrl,
    String? sessionIdentity,
    @visibleForTesting bool inBrowser = kIsWeb,
  }) : _sessionIdentity = _normalizeSessionIdentity(sessionIdentity) {
    debugPrint(
        '🏗️ [WorkspaceManager] Constructor called, checking initial URL');

    // Check if we should open a specific route based on browser URL
    String initialRoute = '/dashboard';
    String initialTitle = 'Dashboard';

    if (inBrowser) {
      final resolvedRoute = resolveInitialWorkspaceRoute(
        initialBrowserUrl ?? getInitialBrowserUrl(),
      );
      if (resolvedRoute != null) {
        if (_sessionIdentity == _signedOut) _askedSignedOut = resolvedRoute;
        initialRoute = resolvedRoute;
        initialTitle = getRouteTitle(resolvedRoute);
        debugPrint(
            '🔗 [WorkspaceManager] Using URL from browser: $initialRoute');
      }
    }

    _addWorkspaceInternal(
      title: initialTitle,
      initialRoute: initialRoute,
      activate: true,
    );
    _isInitialized = true;
    debugPrint(
        '✅ [WorkspaceManager] Initialized with ${_workspaces.length} workspace(s)');
    _browserSessionReady = _restoreBrowserSession(_sessionGeneration);
  }

  static const _signedOut = 'anonymous';

  static String _normalizeSessionIdentity(String? value) {
    final normalized = value?.trim() ?? '';
    return normalized.isEmpty ? _signedOut : normalized;
  }

  String get _browserSessionStorageKey =>
      '$_browserWorkspaceSessionPrefsKey::$_sessionIdentity';

  String _newWorkspaceId() {
    _workspaceIdSequence += 1;
    return '${DateTime.now().microsecondsSinceEpoch}-$_workspaceIdSequence';
  }

  Workspace _addWorkspaceInternal({
    required String title,
    required String initialRoute,
    required bool activate,
    bool isPinned = false,
    bool isHydrated = true,
    String? browserSiteName,
    String? browserFaviconUrl,
  }) {
    final routeUri = Uri.tryParse(initialRoute);
    final isBrowserRoute = routeUri?.path == '/tools/web';
    final routeUrl = isBrowserRoute ? routeUri?.queryParameters['url'] : null;
    final routeTitle =
        isBrowserRoute ? routeUri?.queryParameters['name']?.trim() : null;
    final browserPageTitle =
        routeTitle?.isNotEmpty == true ? routeTitle! : title;
    final workspaceTitle = isBrowserRoute && routeUrl != null
        ? browserWorkspaceDisplayTitle(
            url: routeUrl,
            pageTitle: browserPageTitle,
            declaredSiteName: browserSiteName,
          )
        : title;
    final cleanBrowserSiteName = _cleanBrowserIdentityText(browserSiteName);

    final workspace = Workspace(
      id: _newWorkspaceId(),
      title: workspaceTitle,
      initialRoute: initialRoute,
      isPinned: isPinned,
      pinnedRouteRoot: isPinned ? inferWorkspaceModuleRoot(initialRoute) : null,
      browserUrl: routeUrl,
      browserTitle: browserPageTitle,
      browserSiteName:
          cleanBrowserSiteName.isEmpty ? null : cleanBrowserSiteName,
      browserFaviconUrl: sanitizeBrowserFaviconUrl(browserFaviconUrl),
      isHydrated: isHydrated,
    );

    _workspaces.add(workspace);
    _workspaceStackOrderIds.add(workspace.id);
    if (activate) {
      _activeIndex = _workspaces.length - 1;
      workspace.isHydrated = true;
    }
    return workspace;
  }

  Future<void> _restoreBrowserSession(int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _sessionGeneration) return;

      final encoded = prefs.getString(_browserSessionStorageKey);
      if (encoded == null || encoded.isEmpty) return;

      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic> ||
          decoded['version'] != _browserWorkspaceSessionVersion) {
        return;
      }

      final storedTabs = decoded['tabs'];
      if (storedTabs is! List) return;

      final previouslyActiveId = activeWorkspace?.id;
      final hadInitialBrowserWorkspace = _workspaces.any(
        (workspace) => workspace.isBrowserWorkspace,
      );
      final canRestoreBrowserFocus = !hadInitialBrowserWorkspace &&
          activeWorkspace?.initialRoute == '/dashboard' &&
          activeWorkspace?.currentRoute == '/dashboard';
      final existingUrls = _workspaces
          .where((workspace) => workspace.isBrowserWorkspace)
          .map(_browserUrlForWorkspace)
          .whereType<String>()
          .toSet();
      final restored = <Workspace>[];
      final restoredByStoredIndex = <int, Workspace>{};
      var discardedStoredTab = false;

      for (var storedIndex = 0;
          storedIndex < storedTabs.length;
          storedIndex += 1) {
        if (_workspaces.length >= maxWorkspaces) {
          discardedStoredTab = true;
          break;
        }
        final value = storedTabs[storedIndex];
        if (value is! Map) {
          discardedStoredTab = true;
          continue;
        }

        // Ordinary browser workspaces are session-only. Older builds stored
        // every browser tab, so discard those legacy unpinned rows while
        // retaining explicitly pinned tabs as the opt-in restore contract.
        if (value['isPinned'] != true) {
          discardedStoredTab = true;
          continue;
        }

        final url = value['url']?.toString().trim() ?? '';
        final uri = Uri.tryParse(url);
        if (uri == null || !isRestorableBrowserWorkspaceUri(uri)) {
          discardedStoredTab = true;
          continue;
        }
        if (existingUrls.remove(uri.toString())) continue;

        final storedTitle = value['title']?.toString().trim() ?? '';
        final storedSiteName = value['siteName']?.toString().trim();
        final storedFaviconUrl = value['faviconUrl']?.toString().trim();
        final title = storedTitle.isNotEmpty
            ? storedTitle
            : (uri.host.isNotEmpty ? uri.host : 'Navegador web');
        final workspace = _addWorkspaceInternal(
          title: title,
          initialRoute: buildBrowserWorkspaceRoute(
            url: uri.toString(),
            title: title,
          ),
          activate: false,
          isPinned: true,
          isHydrated: false,
          browserSiteName: storedSiteName,
          browserFaviconUrl: storedFaviconUrl,
        );
        restored.add(workspace);
        restoredByStoredIndex[storedIndex] = workspace;
      }

      if (restored.isNotEmpty) {
        final pinned = _workspaces
            .where((workspace) => workspace.isPinned)
            .toList(growable: false);
        final regular = _workspaces
            .where((workspace) => !workspace.isPinned)
            .toList(growable: false);
        _workspaces
          ..clear()
          ..addAll(pinned)
          ..addAll(regular);
      }

      if (canRestoreBrowserFocus &&
          decoded['activeWasBrowser'] == true &&
          restored.isNotEmpty) {
        final storedIndex = decoded['activeBrowserIndex'];
        final activeWorkspace = storedIndex is int
            ? restoredByStoredIndex[storedIndex]
            : restored.last;
        if (activeWorkspace != null) {
          _activeIndex = _workspaces.indexOf(activeWorkspace);
          activeWorkspace.isHydrated = true;
        } else if (previouslyActiveId != null) {
          final restoredActiveIndex = _workspaces.indexWhere(
            (workspace) => workspace.id == previouslyActiveId,
          );
          if (restoredActiveIndex >= 0) _activeIndex = restoredActiveIndex;
        }
      } else if (previouslyActiveId != null) {
        final restoredActiveIndex = _workspaces.indexWhere(
          (workspace) => workspace.id == previouslyActiveId,
        );
        if (restoredActiveIndex >= 0) {
          _activeIndex = restoredActiveIndex;
        }
      }

      if (discardedStoredTab && generation == _sessionGeneration) {
        final hasRestorableTabs = _persistableBrowserWorkspaces().isNotEmpty;
        if (hasRestorableTabs) {
          await prefs.setString(
            _browserSessionStorageKey,
            _browserSessionPayload(),
          );
        } else {
          await prefs.remove(_browserSessionStorageKey);
        }
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('🌐 Browser workspace session restore skipped: $error');
      }
    } finally {
      if (generation == _sessionGeneration) {
        await _reopenAfterUpdate(generation);
      }
      if (generation == _sessionGeneration) {
        _isRestoringBrowserSession = false;
        super.notifyListeners();
      }
    }
  }

  String get _reopenAfterUpdateStorageKey =>
      '$_reopenAfterUpdatePrefsKey::$_sessionIdentity';

  /// Anota las pestañas abiertas antes de cerrarse para instalar una versión.
  ///
  /// Sin esto, actualizar costaba perder lo que se tenía abierto, y un aviso
  /// que cuesta eso se deja para después.
  Future<void> rememberForUpdate({DateTime? now}) =>
      _rememberTabs(now ?? DateTime.now(), _reopenAfterUpdateWindow);

  /// Lo mismo cuando otra persona toma el computador del taller: las pestañas de
  /// quien se va vuelven cuando entra de nuevo, hoy o el lunes.
  Future<void> rememberForShift({DateTime? now}) =>
      _rememberTabs(now ?? DateTime.now(), _reopenAfterShiftWindow);

  Future<void> _rememberTabs(DateTime now, Duration window) async {
    if (_workspaces.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _reopenAfterUpdateStorageKey,
        jsonEncode({
          'version': _reopenAfterUpdateVersion,
          'saved_at': now.toUtc().toIso8601String(),
          'minutes': window.inMinutes,
          'active': _activeIndex,
          'tabs': [
            for (final workspace in _workspaces)
              {
                'title': workspace.title,
                'route': workspace.shareRoute,
                'isPinned': workspace.isPinned,
                if (workspace.browserSiteName case final name?)
                  'siteName': name,
                if (workspace.browserFaviconUrl case final icon?)
                  'faviconUrl': icon,
              },
          ],
        }),
      );
    } catch (error) {
      debugPrint(
          '🗂️ No se anotaron las pestañas para volver a abrirlas: $error');
    }
  }

  /// Vuelve a abrir lo de [rememberForUpdate]. La nota se borra antes de
  /// usarla: si una de esas páginas no abre, la próxima vez la app parte limpia.
  Future<void> _reopenAfterUpdate(int generation) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_reopenAfterUpdateStorageKey);
      if (encoded == null) return;
      await prefs.remove(_reopenAfterUpdateStorageKey);
      if (generation != _sessionGeneration) return;

      final decoded = jsonDecode(encoded);
      if (decoded is! Map || decoded['version'] != _reopenAfterUpdateVersion) {
        return;
      }
      final savedAt = DateTime.tryParse(decoded['saved_at']?.toString() ?? '');
      final minutes = decoded['minutes'];
      final window = minutes is int
          ? Duration(minutes: minutes)
          : _reopenAfterUpdateWindow;
      if (savedAt == null ||
          DateTime.now().difference(savedAt).abs() > window) {
        return;
      }
      final tabs = decoded['tabs'];
      if (tabs is! List || tabs.isEmpty) return;

      // Alguien alcanzó a moverse antes: manda lo que está haciendo.
      final start = _workspaces
          .where((workspace) => !workspace.isBrowserWorkspace)
          .toList(growable: false);
      if (start.length != 1 || start.single.currentRoute != '/dashboard') {
        return;
      }

      final active = decoded['active'];
      Workspace? reopened;
      for (final (index, tab) in tabs.indexed) {
        if (tab is! Map) continue;
        final route = tab['route']?.toString() ?? '';
        if (!route.startsWith('/')) continue;
        // Las del navegador que estaban fijadas ya volvieron por su cuenta.
        final url = workspaceRoutePath(route) == '/tools/web'
            ? Uri.tryParse(route)?.queryParameters['url']
            : null;
        final already = url == null
            ? null
            : _workspaces
                .where((workspace) => _browserUrlForWorkspace(workspace) == url)
                .firstOrNull;
        if (already == null && _workspaces.length > maxWorkspaces) break;
        final workspace = already ??
            _addWorkspaceInternal(
              title: tab['title']?.toString() ?? getRouteTitle(route),
              initialRoute: route,
              activate: false,
              isPinned: tab['isPinned'] == true,
              isHydrated: false,
              browserSiteName: tab['siteName']?.toString(),
              browserFaviconUrl: tab['faviconUrl']?.toString(),
            );
        if (index == active || reopened == null) reopened = workspace;
      }
      if (reopened == null) return;

      _workspaceStackOrderIds.remove(start.single.id);
      _workspaces.remove(start.single);
      final ordered = [
        ..._workspaces.where((workspace) => workspace.isPinned),
        ..._workspaces.where((workspace) => !workspace.isPinned),
      ];
      _workspaces
        ..clear()
        ..addAll(ordered);
      reopened.isHydrated = true;
      _activeIndex = _workspaces.indexOf(reopened);
    } catch (error) {
      debugPrint('🗂️ No se volvieron a abrir las pestañas: $error');
    }
  }

  String? _browserUrlForWorkspace(Workspace workspace) {
    final direct = workspace.browserUrl?.trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final route = Uri.tryParse(workspace.currentRoute);
    final routeUrl = route?.path == '/tools/web'
        ? route?.queryParameters['url']?.trim()
        : null;
    return routeUrl?.isNotEmpty == true ? routeUrl : null;
  }

  String _browserSessionPayload() {
    final browserWorkspaces = _persistableBrowserWorkspaces();
    final active = activeWorkspace;
    final activeBrowserIndex = active == null
        ? -1
        : browserWorkspaces
            .indexWhere((workspace) => workspace.id == active.id);

    return jsonEncode({
      'version': _browserWorkspaceSessionVersion,
      'activeWasBrowser': activeBrowserIndex >= 0,
      'activeBrowserIndex': activeBrowserIndex,
      'tabs': [
        for (final workspace in browserWorkspaces)
          {
            'url': _browserUrlForWorkspace(workspace),
            'title': workspace.browserTitle ?? workspace.title,
            if (workspace.browserSiteName?.isNotEmpty == true)
              'siteName': workspace.browserSiteName,
            if (workspace.browserFaviconUrl?.isNotEmpty == true)
              'faviconUrl': workspace.browserFaviconUrl,
            'isPinned': workspace.isPinned,
          },
      ],
    });
  }

  List<Workspace> _persistableBrowserWorkspaces() => _workspaces
          .where((workspace) => workspace.isBrowserWorkspace)
          .where((workspace) => workspace.isPinned)
          .where((workspace) {
        final url = _browserUrlForWorkspace(workspace);
        final uri = url == null ? null : Uri.tryParse(url);
        return uri != null && isRestorableBrowserWorkspaceUri(uri);
      }).toList(growable: false);

  void _scheduleBrowserSessionPersist() {
    if (_isRestoringBrowserSession || !_isInitialized) return;
    _browserSessionPersistTimer?.cancel();
    _browserSessionPersistTimer = Timer(
      _browserWorkspacePersistDelay,
      () => unawaited(flushBrowserSession()),
    );
  }

  Future<void> flushBrowserSession() {
    _browserSessionPersistTimer?.cancel();
    _browserSessionPersistTimer = null;

    final storageKey = _browserSessionStorageKey;
    final payload = _browserSessionPayload();
    final hasBrowserWorkspaces = _persistableBrowserWorkspaces().isNotEmpty;

    _browserSessionPersistTail = _browserSessionPersistTail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (hasBrowserWorkspaces) {
          await prefs.setString(storageKey, payload);
        } else {
          await prefs.remove(storageKey);
        }
      } catch (error) {
        if (kDebugMode) {
          debugPrint('🌐 Browser workspace session save skipped: $error');
        }
      }
    });
    return _browserSessionPersistTail;
  }

  Future<void> setSessionIdentity(String? value) {
    final nextIdentity = _normalizeSessionIdentity(value);
    final transition = _sessionIdentityChangeTail.then(
      (_) => _applySessionIdentity(nextIdentity),
    );
    _sessionIdentityChangeTail = transition;
    return transition;
  }

  Future<void> _applySessionIdentity(String nextIdentity) async {
    if (nextIdentity == _sessionIdentity) {
      await _browserSessionReady;
      return;
    }

    await _browserSessionReady;
    await flushBrowserSession();

    _sessionGeneration += 1;
    _sessionIdentity = nextIdentity;
    _isRestoringBrowserSession = true;
    _clearWorkspaceCloseState();
    _workspaces.clear();
    _workspaceStackOrderIds.clear();
    _activeIndex = 0;
    final asked = _askedSignedOut;
    _askedSignedOut = null;
    _addWorkspaceInternal(
      title: asked == null ? 'Dashboard' : getRouteTitle(asked),
      initialRoute: asked ?? '/dashboard',
      activate: true,
    );
    super.notifyListeners();

    _browserSessionReady = _restoreBrowserSession(_sessionGeneration);
    await _browserSessionReady;
  }

  @override
  void notifyListeners() {
    _scheduleBrowserSessionPersist();
    super.notifyListeners();
  }

  @override
  void dispose() {
    _browserSessionPersistTimer?.cancel();
    _clearWorkspaceCloseState();
    unawaited(flushBrowserSession());
    super.dispose();
  }

  /// Add a new workspace tab
  String addWorkspace({
    required String title,
    required String initialRoute,
  }) {
    debugPrint(
        '➕ [WorkspaceManager] addWorkspace: title=$title, route=$initialRoute');

    if (_workspaces.length >= maxWorkspaces) {
      throw Exception('Maximum number of workspaces ($maxWorkspaces) reached');
    }

    final workspace = _addWorkspaceInternal(
      title: title,
      initialRoute: initialRoute,
      activate: true,
    );
    debugPrint(
        '✅ [WorkspaceManager] Workspace added. Total: ${_workspaces.length}, Active: $_activeIndex');
    notifyListeners();

    return workspace.id;
  }

  /// Opens a web page in a fresh ERP browser tab. Returns the new workspace
  /// id, or `null` when the tab limit has been reached or the URL is invalid.
  ///
  /// With [keepTitle] the tab goes on being called [title] while it shows that
  /// page, instead of taking the name of the site.
  ///
  /// The tab remembers where it was opened from: a phone has no tab bar, and
  /// going back closes it and shows that page again ([returnToOpener]). Where
  /// the ERP has no browser of its own the page goes to [openPageOutside], and
  /// the answer is the tab that stays in view.
  String? openBrowserWorkspace(
    String url, {
    String? title,
    bool keepTitle = false,
  }) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final outside = openPageOutside;
    if (outside != null) {
      outside(uri);
      return activeWorkspace?.id;
    }
    if (_workspaces.length >= maxWorkspaces) return null;
    final opener = activeWorkspace;
    final coverAgain = uncoverWorkspace?.call();

    final cleanTitle = title?.trim();
    final resolvedTitle = cleanTitle?.isNotEmpty == true
        ? cleanTitle!
        : (uri.host.isNotEmpty ? uri.host : 'Navegador web');
    final id = addWorkspace(
      title: resolvedTitle,
      initialRoute: buildBrowserWorkspaceRoute(
        url: uri.toString(),
        title: resolvedTitle,
      ),
    );
    final opened = workspaceById(id);
    if (opener != null) {
      opened?.openedFrom = (tab: opener, coverAgain: coverAgain);
    }
    if (keepTitle && opened != null) {
      opened
        ..givenTitle = (page: uri, title: resolvedTitle)
        ..title = resolvedTitle;
      notifyListeners();
    }
    return id;
  }

  /// Where a web page goes when the ERP has no browser of its own: in the web
  /// build, a tab of the person's browser. The shell sets it.
  void Function(Uri page)? openPageOutside;

  /// Whether the tab [workspace] was opened from is still there.
  bool canReturnToOpener(Workspace workspace) {
    final opener = workspace.openedFrom?.tab;
    return opener != null && _workspaces.contains(opener);
  }

  /// Closes [workspace] and shows the tab it was opened from, as it was left.
  /// Answers false when there is nowhere to go back to or its guard refuses.
  Future<bool> returnToOpener(Workspace workspace) async {
    final from = workspace.openedFrom;
    if (from == null || !canReturnToOpener(workspace)) return false;
    if (!await requestCloseWorkspaceById(workspace.id)) return false;
    switchToWorkspaceById(from.tab.id);
    from.coverAgain?.call();
    return true;
  }

  /// Records the actual page loaded inside a browser workspace without
  /// replacing its GoRouter route (which would destroy the live WebView).
  void updateBrowserWorkspaceState(
    String workspaceId, {
    required String url,
    String? title,
    String? siteName,
    String? faviconUrl,
  }) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null || !workspace.isBrowserWorkspace) return;

    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;

    final cleanTitle = _cleanBrowserIdentityText(title, maxLength: 140);
    final nextBrowserTitle = cleanTitle.isNotEmpty
        ? cleanTitle
        : (uri.host.isNotEmpty ? uri.host : workspace.browserTitle ?? '');
    final cleanSiteName = _cleanBrowserIdentityText(siteName);
    final nextSiteName = cleanSiteName.isEmpty ? null : cleanSiteName;
    final nextFaviconUrl = sanitizeBrowserFaviconUrl(faviconUrl);
    final given = workspace.givenTitle;
    final displayTitle = given != null &&
            given.page.host == uri.host &&
            given.page.path == uri.path
        ? given.title
        : browserWorkspaceDisplayTitle(
            url: uri.toString(),
            pageTitle: nextBrowserTitle,
            declaredSiteName: nextSiteName,
          );
    final boundedDisplayTitle = displayTitle.length <= 140
        ? displayTitle
        : '${displayTitle.substring(0, 137)}...';

    final changed = workspace.browserUrl != uri.toString() ||
        workspace.browserTitle != nextBrowserTitle ||
        workspace.browserSiteName != nextSiteName ||
        workspace.browserFaviconUrl != nextFaviconUrl ||
        workspace.title != boundedDisplayTitle;
    if (!changed) return;

    workspace.browserUrl = uri.toString();
    workspace.browserTitle = nextBrowserTitle;
    workspace.browserSiteName = nextSiteName;
    workspace.browserFaviconUrl = nextFaviconUrl;
    workspace.title = boundedDisplayTitle;
    notifyListeners();
  }

  /// Switch to a specific workspace by index
  void switchToWorkspace(int index) {
    if (index >= 0 && index < _workspaces.length) {
      _activeIndex = index;
      _workspaces[index].isHydrated = true;
      notifyListeners();
    }
  }

  /// Switch to a specific workspace by ID
  void switchToWorkspaceById(String id) {
    final index = _workspaces.indexWhere((w) => w.id == id);
    if (index != -1) {
      switchToWorkspace(index);
    }
  }

  void reorderWorkspace(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _workspaces.length ||
        newIndex < 0 ||
        oldIndex == newIndex) {
      return;
    }

    final activeId = activeWorkspace?.id;
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final workspace = _workspaces.removeAt(oldIndex);
    final insertIndex = _normalizeWorkspaceInsertIndex(workspace, newIndex);
    _workspaces.insert(insertIndex, workspace);

    if (activeId != null) {
      _activeIndex = _workspaces.indexWhere((w) => w.id == activeId);
      if (_activeIndex == -1) _activeIndex = 0;
    }

    notifyListeners();
  }

  void moveWorkspaceToIndex(String workspaceId, int targetIndex) {
    final oldIndex = _workspaces.indexWhere((w) => w.id == workspaceId);
    if (oldIndex == -1) return;

    final activeId = activeWorkspace?.id;
    final workspace = _workspaces.removeAt(oldIndex);
    final insertIndex = _normalizeWorkspaceInsertIndex(workspace, targetIndex);
    if (oldIndex == insertIndex) {
      _workspaces.insert(oldIndex, workspace);
      return;
    }

    _workspaces.insert(insertIndex, workspace);

    if (activeId != null) {
      _activeIndex = _workspaces.indexWhere((w) => w.id == activeId);
      if (_activeIndex == -1) _activeIndex = 0;
    }

    notifyListeners();
  }

  int _normalizeWorkspaceInsertIndex(Workspace workspace, int targetIndex) {
    final pinnedCount =
        _workspaces.where((candidate) => candidate.isPinned).length;
    final minIndex = workspace.isPinned ? 0 : pinnedCount;
    final maxIndex = workspace.isPinned ? pinnedCount : _workspaces.length;
    return targetIndex.clamp(minIndex, maxIndex).toInt();
  }

  /// Registers the current close guard for [workspaceId].
  ///
  /// [owner] is compared by identity. A later page can replace an earlier
  /// registration safely, and disposal of the earlier page cannot unregister
  /// the replacement.
  bool registerWorkspaceCloseGuard({
    required String workspaceId,
    required Object owner,
    required WorkspaceCloseGuard guard,
  }) {
    if (workspaceById(workspaceId) == null) return false;
    _workspaceCloseGuards[workspaceId] = _WorkspaceCloseGuardRegistration(
      owner: owner,
      guard: guard,
    );
    return true;
  }

  /// Removes [owner]'s guard without disturbing a newer registration.
  bool unregisterWorkspaceCloseGuard({
    required String workspaceId,
    required Object owner,
  }) {
    final registration = _workspaceCloseGuards[workspaceId];
    if (registration == null || !identical(registration.owner, owner)) {
      return false;
    }
    _workspaceCloseGuards.remove(workspaceId);
    return true;
  }

  /// Requests a user-initiated close and honors the workspace's opt-in guard.
  ///
  /// Concurrent requests for the same workspace share one in-flight decision,
  /// so a guard is never invoked twice for one close attempt.
  Future<bool> requestCloseWorkspace(int index) {
    if (index < 0 || index >= _workspaces.length) {
      return Future<bool>.value(false);
    }
    return requestCloseWorkspaceById(_workspaces[index].id);
  }

  /// Requests a user-initiated close by stable workspace ID.
  Future<bool> requestCloseWorkspaceById(String id) {
    final activeGuardRequest = Zone.current[_closeGuardZoneKey];
    if (activeGuardRequest is _WorkspaceCloseRequestToken &&
        identical(activeGuardRequest.manager, this) &&
        activeGuardRequest.workspaceId == id) {
      return Future<bool>.value(false);
    }

    if (_workspaces.length <= 1 || workspaceById(id) == null) {
      return Future<bool>.value(false);
    }

    final pending = _pendingCloseRequests[id];
    if (pending != null) return pending;

    late final Future<bool> trackedRequest;
    trackedRequest = _requestCloseWorkspaceById(id).whenComplete(() {
      if (identical(_pendingCloseRequests[id], trackedRequest)) {
        _pendingCloseRequests.remove(id);
      }
    });
    _pendingCloseRequests[id] = trackedRequest;
    return trackedRequest;
  }

  Future<bool> _requestCloseWorkspaceById(String id) async {
    while (true) {
      if (_workspaces.length <= 1 || workspaceById(id) == null) return false;

      final registration = _workspaceCloseGuards[id];
      if (registration == null) break;

      bool? allowed;
      Object? guardError;
      try {
        allowed = await runZoned(
          registration.guard,
          zoneValues: {
            _closeGuardZoneKey: _WorkspaceCloseRequestToken(this, id),
          },
        );
      } catch (error) {
        guardError = error;
      }

      if (workspaceById(id) == null) return false;

      // If route disposal or replacement changed the active guard while the
      // decision was pending, evaluate the current guard instead of using a
      // stale answer.
      if (!identical(_workspaceCloseGuards[id], registration)) {
        continue;
      }

      if (guardError != null) {
        if (kDebugMode) {
          debugPrint(
            '⚠️ [WorkspaceManager] Close guard failed for "$id": $guardError',
          );
        }
        return false;
      }
      if (allowed != true) return false;
      break;
    }

    return _closeWorkspaceByIdUnchecked(id);
  }

  /// Force-closes a workspace.
  ///
  /// This compatibility API intentionally bypasses opt-in guards for trusted
  /// internal lifecycle commands. User-facing close controls must call
  /// [requestCloseWorkspace] or [requestCloseWorkspaceById].
  void closeWorkspace(int index) {
    _closeWorkspaceAtIndexUnchecked(index);
  }

  bool _closeWorkspaceAtIndexUnchecked(int index) {
    if (_workspaces.length <= 1) {
      // Don't allow closing the last workspace
      return false;
    }

    if (index < 0 || index >= _workspaces.length) return false;

    final closedWorkspace = _workspaces.removeAt(index);
    _workspaceStackOrderIds.remove(closedWorkspace.id);
    _workspaceCloseGuards.remove(closedWorkspace.id);
    _pendingCloseRequests.remove(closedWorkspace.id);

    // Adjust active index if needed
    if (_activeIndex >= _workspaces.length) {
      _activeIndex = _workspaces.length - 1;
    } else if (_activeIndex > index) {
      _activeIndex--;
    }

    notifyListeners();
    return true;
  }

  /// Force-closes a workspace by ID; see [closeWorkspace].
  void closeWorkspaceById(String id) {
    _closeWorkspaceByIdUnchecked(id);
  }

  bool _closeWorkspaceByIdUnchecked(String id) {
    final index = _workspaces.indexWhere((w) => w.id == id);
    if (index == -1) return false;
    return _closeWorkspaceAtIndexUnchecked(index);
  }

  void _clearWorkspaceCloseState() {
    _workspaceCloseGuards.clear();
    _pendingCloseRequests.clear();
  }

  /// Update workspace title
  void updateWorkspaceTitle(int index, String newTitle) {
    if (index >= 0 && index < _workspaces.length) {
      _workspaces[index].title = newTitle;
      notifyListeners();
    }
  }

  void setWorkspaceDrawerVisible(String workspaceId, bool visible) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null || workspace.isDrawerVisible == visible) return;
    workspace.isDrawerVisible = visible;
    notifyListeners();
  }

  void showWorkspaceDrawer(String workspaceId) =>
      setWorkspaceDrawerVisible(workspaceId, true);

  void hideWorkspaceDrawer(String workspaceId) =>
      setWorkspaceDrawerVisible(workspaceId, false);

  /// Sets this workspace's chrome density. `null` returns the workspace to
  /// the user's preferred mode. Presentation-only state: it never persists
  /// and never mutates the user preference.
  void setWorkspaceChromeMode(
    String workspaceId,
    NavigationChromeMode? mode,
  ) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null || workspace.chromeModeOverride == mode) return;
    workspace.chromeModeOverride = mode;
    notifyListeners();
  }

  void startWorkspaceDrawerResize(String workspaceId) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null || workspace.isResizingDrawer) return;
    workspace.isResizingDrawer = true;
    notifyListeners();
  }

  void updateWorkspaceDrawerWidth(String workspaceId, double newWidth) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null) return;

    final clampedWidth =
        newWidth.clamp(workspaceMinDrawerWidth, workspaceMaxDrawerWidth);
    if (workspace.drawerWidth == clampedWidth) return;

    workspace.drawerWidth = clampedWidth.toDouble();
    notifyListeners();
  }

  void stopWorkspaceDrawerResize(String workspaceId) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null || !workspace.isResizingDrawer) return;
    workspace.isResizingDrawer = false;
    notifyListeners();
  }

  void toggleWorkspacePinned(int index) {
    if (index < 0 || index >= _workspaces.length) return;

    final activeId = activeWorkspace?.id;
    final workspace = _workspaces.removeAt(index);
    workspace.isPinned = !workspace.isPinned;
    workspace.pinnedRouteRoot = workspace.isPinned
        ? inferWorkspaceModuleRoot(workspace.currentRoute)
        : null;

    final pinnedInsertIndex =
        _workspaces.where((candidate) => candidate.isPinned).length;
    final insertIndex = pinnedInsertIndex.clamp(0, _workspaces.length).toInt();
    _workspaces.insert(insertIndex, workspace);

    if (activeId != null) {
      _activeIndex = _workspaces.indexWhere((w) => w.id == activeId);
      if (_activeIndex == -1) _activeIndex = 0;
    }

    notifyListeners();
  }

  /// Opens a link that is not a workspace page, and answers whether it did.
  ///
  /// The shell sets it to `RightToolbarService.openLink`: an internal chat
  /// opens in the right toolbar, never in the `/chat` module (owner,
  /// 2026-12-10; `InternalChatLink`), and so does «Hoy». Every route that reaches a workspace
  /// from outside its own router passes here first —a notification, an
  /// assistant card, a pasted link— so none of those callers can forget the
  /// rule.
  bool Function(String route)? openOutsideWorkspace;

  bool _opensOutsideWorkspace(String route) =>
      openOutsideWorkspace?.call(route) ?? false;

  /// Uncovers the workspace before a page asked from outside it is shown, and
  /// answers how to cover it again on the way back; null when nothing was
  /// covering it.
  ///
  /// The shell sets it to `RightToolbar.uncoverWorkspace`. On a phone an open
  /// tool of the right toolbar, or the messages screen, covers the whole page:
  /// a job opened from a task or from a chat stayed invisible underneath until
  /// 2026-12-10.
  VoidCallback? Function()? uncoverWorkspace;

  /// Navigate the currently active workspace to a new route
  /// This is essential for external UI elements (like global FABs)
  /// that exist outside the individual GoRouter subtrees.
  void navigateActiveWorkspace(String route) {
    if (_opensOutsideWorkspace(route) || _workspaces.isEmpty) return;
    uncoverWorkspace?.call();

    final activeWorkspace = _workspaces[_activeIndex];
    if (!activeWorkspace.allowsRoute(route)) {
      _openRouteInWorkspace(route);
      return;
    }

    if (activeWorkspace.router != null) {
      debugPrint(
          '🧭 [WorkspaceManager] External navigation triggered to: $route');
      activeWorkspace.router!.go(route);
    } else {
      debugPrint(
          '⚠️ [WorkspaceManager] Cannot navigate: active workspace router is null');
    }
  }

  /// Pushes a routed detail from global shell UI that lives outside the
  /// active workspace's GoRouter subtree (for example, the right toolbar).
  ///
  /// Unlike [navigateActiveWorkspace], this preserves the Navigator return
  /// stack required by routed details. A pinned workspace that cannot host the
  /// destination opens a compatible workspace with a durable return milestone.
  Future<T?> pushActiveWorkspace<T>(String route) async {
    if (_opensOutsideWorkspace(route) || _workspaces.isEmpty) {
      return Future<T?>.value();
    }
    final coverAgain = uncoverWorkspace?.call();

    final activeWorkspace = _workspaces[_activeIndex];
    if (!activeWorkspace.allowsRoute(route)) {
      _openRouteInWorkspace(route, returnRoute: activeWorkspace.currentRoute);
      return Future<T?>.value();
    }

    final router = activeWorkspace.router;
    if (router == null) {
      debugPrint(
          '⚠️ [WorkspaceManager] Cannot push: active workspace router is null');
      return Future<T?>.value();
    }

    debugPrint('🧭 [WorkspaceManager] External push triggered to: $route');
    final resultFuture = router.push<T>(route);

    // `WorkspacePageTracker` also tells the tab, but keeping this owner
    // self-contained prevents a shell-only caller from leaving the tab identity
    // stale while the pushed detail is visible.
    handleWorkspaceRouteChange(activeWorkspace.id, route);

    final result = await resultFuture;
    coverAgain?.call();
    if (identical(workspaceById(activeWorkspace.id)?.router, router)) {
      _returnTo(activeWorkspace, workspaceOpenPages(router).last);
    }
    return result;
  }

  /// Closing a page goes back to the one that was still open under it, which
  /// is not a new visit: Back and Forward go on from that one.
  void _returnTo(Workspace workspace, String route) {
    final below = workspaceRouteIdentity(route);
    if (workspace.currentRoute != below) {
      final index = workspace.routeHistory
          .lastIndexOf(below, workspace.routeHistoryIndex - 1);
      if (index >= 0) {
        workspace.routeHistoryIndex = index;
        workspace.isApplyingHistoryNavigation = true;
      }
    }
    updateWorkspaceRouteById(workspace.id, route);
  }

  /// Navigate from an in-app shared link while preserving a useful back
  /// milestone. If the active workspace is pinned and cannot leave its module,
  /// the destination workspace still gets a return entry back to the source.
  void navigateActiveWorkspaceFromSharedLink(String route) {
    if (_opensOutsideWorkspace(route) || _workspaces.isEmpty) return;
    uncoverWorkspace?.call();

    final sourceWorkspace = _workspaces[_activeIndex];
    final returnRoute = sourceWorkspace.currentRoute;

    if (sourceWorkspace.allowsRoute(route)) {
      navigateActiveWorkspace(route);
      return;
    }

    _openRouteInWorkspace(route, returnRoute: returnRoute);
  }

  void navigateActiveWorkspaceBack() {
    final workspace = activeWorkspace;
    if (workspace == null || !workspace.canGoBack) return;

    workspace.routeHistoryIndex -= 1;
    _navigateWorkspaceToHistoryEntry(workspace);
  }

  void navigateActiveWorkspaceForward() {
    final workspace = activeWorkspace;
    if (workspace == null || !workspace.canGoForward) return;

    workspace.routeHistoryIndex += 1;
    _navigateWorkspaceToHistoryEntry(workspace);
  }

  void _navigateWorkspaceToHistoryEntry(Workspace workspace) {
    final route = workspace.routeHistory[workspace.routeHistoryIndex];
    workspace.isApplyingHistoryNavigation = true;
    workspace.currentRoute = route;
    workspace.title = getRouteTitle(route);
    workspace.router?.go(route);
    notifyListeners();
  }

  void openRouteInWorkspace(String route, {String? returnRoute}) {
    if (_opensOutsideWorkspace(route)) return;
    uncoverWorkspace?.call();
    _openRouteInWorkspace(route, returnRoute: returnRoute);
  }

  void _openRouteInWorkspace(String route, {String? returnRoute}) {
    final targetRoute = workspaceRouteIdentity(route);
    final existingIndex = _workspaces.indexWhere(
      (workspace) =>
          workspace.currentRoute == targetRoute ||
          workspace.initialRoute == targetRoute,
    );
    if (existingIndex != -1) {
      final workspace = _workspaces[existingIndex];
      final changesWorkspaceRoute = workspace.currentRoute != targetRoute;
      final shouldNavigate = changesWorkspaceRoute || route != targetRoute;
      _activeIndex = existingIndex;

      _installReturnMilestone(
        workspace: workspace,
        returnRoute: returnRoute,
        targetRoute: targetRoute,
        includeTarget: !changesWorkspaceRoute,
      );

      if (shouldNavigate) {
        if (workspace.router != null) {
          workspace.router!.go(route);
        } else {
          updateWorkspaceRouteById(workspace.id, targetRoute);
          return;
        }
      }

      notifyListeners();
      return;
    }

    final workspaceId = addWorkspace(
        title: getRouteTitle(targetRoute), initialRoute: targetRoute);
    final workspace = workspaceById(workspaceId);
    if (workspace != null) {
      _installReturnMilestone(
        workspace: workspace,
        returnRoute: returnRoute,
        targetRoute: targetRoute,
        includeTarget: true,
      );
      notifyListeners();
    }
  }

  void _installReturnMilestone({
    required Workspace workspace,
    required String? returnRoute,
    required String targetRoute,
    required bool includeTarget,
  }) {
    final durableReturnRoute =
        returnRoute == null ? null : workspaceRouteIdentity(returnRoute);
    final durableTargetRoute = workspaceRouteIdentity(targetRoute);
    if (durableReturnRoute == null ||
        durableReturnRoute == durableTargetRoute) {
      return;
    }

    if (workspace.routeHistoryIndex < workspace.routeHistory.length - 1) {
      workspace.routeHistory.removeRange(
        workspace.routeHistoryIndex + 1,
        workspace.routeHistory.length,
      );
    }

    if (includeTarget &&
        workspace.routeHistory.length == 1 &&
        workspace.routeHistory.first == durableTargetRoute) {
      workspace.routeHistory
        ..clear()
        ..add(durableReturnRoute)
        ..add(durableTargetRoute);
      workspace.routeHistoryIndex = 1;
      return;
    }

    if (workspace.routeHistory.isEmpty ||
        workspace.routeHistory.last != durableReturnRoute) {
      workspace.routeHistory.add(durableReturnRoute);
    }

    if (includeTarget && workspace.routeHistory.last != durableTargetRoute) {
      workspace.routeHistory.add(durableTargetRoute);
    }

    workspace.routeHistoryIndex = workspace.routeHistory.length - 1;
  }

  /// Toggles the AI Assistant right panel visibility
  void toggleAIPanel() {
    _isAIPanelOpen = !_isAIPanelOpen;
    notifyListeners();
  }

  /// Update the active workspace's title based on current route
  /// Called when navigation changes within a workspace
  void updateActiveWorkspaceRoute(String newRoute) {
    if (_workspaces.isEmpty) return;

    updateWorkspaceRouteById(_workspaces[_activeIndex].id, newRoute);
  }

  /// Update a specific workspace's route and title
  void updateWorkspaceRoute(int index, String newRoute) {
    if (index >= 0 && index < _workspaces.length) {
      updateWorkspaceRouteById(_workspaces[index].id, newRoute);
    }
  }

  String? handleWorkspaceRouteChange(String workspaceId, String newRoute) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null) return null;

    if (!workspace.allowsRoute(newRoute)) {
      final fallbackRoute = workspace.allowsRoute(workspace.currentRoute)
          ? workspace.currentRoute
          : (workspace.pinnedRouteRoot ?? workspace.initialRoute);
      // The router already went there (the menu of a pinned tab): the page
      // itself was asked for, so it opens as one.
      _openRouteInWorkspace(newRoute);
      return fallbackRoute;
    }

    updateWorkspaceRouteById(workspaceId, newRoute);
    return null;
  }

  /// The router of a tab went from showing [before] to showing [now]: its open
  /// pages, the bottom one first ([workspaceOpenPages]).
  ///
  /// Answers where to send that router back when the page asked for opened in
  /// another tab, like [handleWorkspaceRouteChange].
  String? handleWorkspacePagesChange(
    String workspaceId, {
    required List<String> before,
    required List<String> now,
  }) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null) return null;
    final shown = now.last;
    if (now.length < before.length &&
        listEquals(before.sublist(0, now.length), now)) {
      _returnTo(workspace, shown);
      return null;
    }
    // Pushed over a pinned tab that cannot show it: a page with the menu asks
    // for its own tab when it appears (`AppSidebar`), and one without it stays
    // where it was opened.
    if (now.length > 1 && !workspace.allowsRoute(shown)) return null;
    return handleWorkspaceRouteChange(workspaceId, shown);
  }

  void updateWorkspaceRouteById(String workspaceId, String newRoute) {
    final workspace = workspaceById(workspaceId);
    if (workspace == null) return;
    final durableRoute = workspaceRouteIdentity(newRoute);

    if (workspace.currentRoute == durableRoute) {
      workspace.isApplyingHistoryNavigation = false;
      return;
    }

    workspace.currentRoute = durableRoute;
    workspace.title = getRouteTitle(durableRoute);
    ScreenOpens.shared.route(durableRoute);

    if (workspace.isApplyingHistoryNavigation) {
      workspace.isApplyingHistoryNavigation = false;
    } else {
      if (workspace.routeHistoryIndex < workspace.routeHistory.length - 1) {
        workspace.routeHistory.removeRange(
          workspace.routeHistoryIndex + 1,
          workspace.routeHistory.length,
        );
      }
      if (workspace.routeHistory.isEmpty ||
          workspace.routeHistory.last != durableRoute) {
        workspace.routeHistory.add(durableRoute);
      }
      workspace.routeHistoryIndex = workspace.routeHistory.length - 1;
    }

    debugPrint(
        '📍 [WorkspaceManager] Updated workspace "${workspace.id}" to route: $durableRoute → title: "${workspace.title}"');
    notifyListeners();
  }

  /// Check if a workspace with the given route already exists
  /// If it does, switch to it instead of creating a new one
  bool switchToExistingWorkspaceWithRoute(String route) {
    final targetRoute = workspaceRouteIdentity(route);
    debugPrint(
        '🔍 [WorkspaceManager] Looking for existing workspace with route: $targetRoute');
    final index = _workspaces.indexWhere(
      (workspace) => workspace.initialRoute == targetRoute,
    );
    if (index != -1) {
      debugPrint(
          '✅ [WorkspaceManager] Found existing workspace at index $index, switching...');
      switchToWorkspace(index);
      return true;
    }
    debugPrint('❌ [WorkspaceManager] No existing workspace found for $route');
    return false;
  }

  /// Clear all workspaces and reset to initial state
  void reset() {
    _clearWorkspaceCloseState();
    _workspaces.clear();
    _workspaceStackOrderIds.clear();
    _activeIndex = 0;
    addWorkspace(title: 'Dashboard', initialRoute: '/dashboard');
  }
}
