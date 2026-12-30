/// Runtime routing mode for the public store shell.
///
/// The same store UI is embedded in two different apps:
/// - Standalone public store (`main_store.dart`)
/// - ERP/admin app preview/editor (`main.dart`)
///
/// Route normalization must behave differently between those modes,
/// especially on native platforms where we cannot infer it from the host.
///
/// It lives alone because the ERP router declares it before the store's code
/// is there: on the web that code comes in its own part (`store_routes.dart`).
class PublicStoreRuntimeConfig {
  static bool isErpMounted = false;

  /// The single truth for which route space this runtime owns.
  ///
  /// Both entrypoints already declare it: the dedicated store bundle sets
  /// `isErpMounted = false` in `PublicStoreRouter.createRouter`, and the ERP
  /// bundle sets `isErpMounted = !forcePublicStoreHost` in
  /// `AppRouter.createRouter`. Nothing else may re-derive it — a host
  /// allowlist previously duplicated this decision and silently excluded every
  /// custom domain, so a tenant on its own domain received `/tienda/...`
  /// hrefs on a clean storefront.
  static bool get isStandaloneStoreRuntime => !isErpMounted;
}
