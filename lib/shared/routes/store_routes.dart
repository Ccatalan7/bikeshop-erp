/// La tienda y el editor del sitio dentro del ERP: todo lo que el enrutador del
/// ERP necesita de ellos, en un archivo que sólo él importa y siempre
/// `deferred` (`AppRouter.storePart`).
///
/// En la web viaja aparte: hasta el 2026-12-30 venía con el programa y lo bajaba
/// también quien nunca abre el sitio, como un mecánico en su teléfono.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../modules/website/services/website_service.dart';
import '../../modules/website/widgets/website_editor_navigation_guard.dart';
import '../../public_store/services/public_inventory_service.dart';
import '../../public_store/services/public_store_scroll_state.dart';
import '../../public_store/widgets/erp_mounted_storefront_scope_boundary.dart';
import '../../public_store/widgets/persistent_editor_shell.dart';
import '../../public_store/widgets/public_store_layout.dart';
import '../services/auth_service.dart';

export '../../public_store/pages/android_app_download_page.dart';
export '../../public_store/pages/cart_page.dart';
export '../../public_store/pages/checkout_page.dart';
export '../../public_store/pages/customer_addresses_page.dart';
export '../../public_store/pages/customer_auth_page.dart';
export '../../public_store/pages/customer_bikes_page.dart';
export '../../public_store/pages/customer_chat_hub_page.dart';
export '../../public_store/pages/customer_dashboard_page.dart';
export '../../public_store/pages/customer_orders_page.dart';
export '../../public_store/pages/customer_profile_page.dart';
export '../../public_store/pages/customer_service_history_page.dart';
export '../../public_store/pages/dynamic_website_page.dart';
export '../../public_store/pages/order_confirmation_page.dart';
export '../../public_store/pages/product_catalog_page.dart';
export '../../public_store/pages/product_detail_page.dart';
export '../../public_store/pages/public_home_page.dart';
export '../../public_store/pages/static_policy_page.dart';
export '../../public_store/widgets/erp_mounted_storefront_scope_boundary.dart'
    show ErpMountedStorefrontScopeBoundary;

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

/// Una página suelta de la tienda, con su encabezado y su pie.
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

/// El marco de la tienda montada en el ERP, que es también el lienzo del editor
/// del sitio: una sola instancia mientras se navega entre sus páginas.
class ErpStoreShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;
  final String currentPath;
  final AuthService authService;

  const ErpStoreShell({
    super.key,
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
