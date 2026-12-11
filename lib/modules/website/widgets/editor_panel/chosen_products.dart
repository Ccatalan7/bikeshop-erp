part of '../website_editor_panel.dart';

/// What the controls that choose products share: the chosen ones are read by
/// their id and the rest are searched on the server, always under the exact
/// document the control edits.
mixin _ChoosesProducts<T extends StatefulWidget> on State<T> {
  /// The field whose document the reading belongs to.
  WebsiteAsyncFieldBinding get productsBinding;

  /// The products the control points at now.
  Iterable<String> get chosenProductIds;

  final Map<String, Map<String, dynamic>> _products =
      <String, Map<String, dynamic>>{};
  final Set<String> _asked = <String>{};
  Object? _productsOwner;

  int _readings = 0;

  /// Whether some of the chosen ones are still being read.
  bool get readingProducts => _readings > 0;

  /// What is known of the product, or null: not read yet, or no longer in
  /// the catalog.
  Map<String, dynamic>? productRow(String id) => _products[id];

  /// The shop's catalog, for one reading asked by the document in hand. It
  /// throws when the document is no longer the one that asked.
  WebsiteEditorCatalog openCatalog() {
    final binding = productsBinding;
    final authority = websiteRemoteAuthorityResolver(
      openingBinding: binding,
      remoteArm: binding.capture(),
      liveBinding: () => productsBinding,
      isMounted: () => mounted,
      operation: 'leer el catálogo',
    )?.call();
    if (authority == null) {
      throw const WebsiteEditorWriteSupersededException(
        'El bloque cambió antes de leer el catálogo.',
      );
    }
    return WebsiteEditorCatalog(
      tenantId: authority.tenantId,
      guard: authority.claimForWrite(),
    );
  }

  /// Whether the document is another since the last time it was asked: what
  /// was read for the one before is forgotten.
  bool productsOwnerChanged() {
    final owner = productsBinding.readOwnerIdentity;
    if (_productsOwner == owner) return false;
    _productsOwner = owner;
    _products.clear();
    _asked.clear();
    _readings = 0;
    return true;
  }

  /// Reads the chosen ones that are not here yet. From `initState` and
  /// `didUpdateWidget`: each is asked for once, and again only when the
  /// document is another.
  Future<void> readChosenProducts() async {
    final missing = <String>[
      for (final id in chosenProductIds)
        if (!_products.containsKey(id) && _asked.add(id)) id,
    ];
    if (missing.isEmpty) return;
    final owner = _productsOwner;
    _readings++;
    try {
      final found = await openCatalog().byIds(missing);
      if (!mounted || _productsOwner != owner) return;
      _keep(found);
    } on WebsiteEditorWriteSupersededException {
      // Another document took its place: it reads its own.
    } catch (error) {
      debugPrint('No se pudieron leer los productos elegidos: $error');
      if (mounted && _productsOwner == owner) _asked.removeAll(missing);
    } finally {
      if (mounted && _productsOwner == owner) {
        setState(() => _readings--);
      }
    }
  }

  void _keep(Iterable<Map<String, dynamic>> rows) {
    for (final row in rows) {
      _products[row['id'].toString()] = row;
    }
  }

  /// The list to choose from, with the chosen ones marked; null when nothing
  /// was chosen.
  Future<List<String>?> pickProducts({
    required List<String> selectedIds,
    bool single = false,
  }) =>
      showWebsiteProductPicker(
        context: context,
        search: ({required query, required inStock, required offset}) async {
          final page = await openCatalog().search(
            query: query,
            inStock: inStock,
            offset: offset,
          );
          // What is chosen from here is known as soon as it is.
          _keep(page.products);
          return page;
        },
        selectedIds: selectedIds,
        selected: <Map<String, dynamic>>[
          for (final id in selectedIds)
            if (_products[id] case final row?) row,
        ],
        single: single,
      );
}
