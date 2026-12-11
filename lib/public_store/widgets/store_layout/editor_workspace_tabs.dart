part of '../public_store_layout.dart';

/// The store catalog's tabs as the editor keeps them (by name, so every tab
/// of `CatalogWorkspaceTab` has its own here).
enum _EditorCatalogTab {
  products,
  resolve,
  services,
  categories,
  featured,
  searches,
}

enum _EditorConfigHubTab {
  siteSettings('Datos y contacto'),
  payments('Pagos'),
  domain('Dominio'),
  sitePages('Páginas'),
  siteNavigation('Menús'),
  siteDestinations('Enlaces'),
  seo('Buscadores'),
  integrations('Integraciones'),
  reports('Reportes'),
  ecomOrders('Pedidos'),

  /// A place of its own, not one of the settings.
  ecomCatalog('Catálogo');

  const _EditorConfigHubTab(this.title);

  final String title;
}
