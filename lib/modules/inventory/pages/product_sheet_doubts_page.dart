import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../services/product_sheet_service.dart';
import '../widgets/product_phone_list.dart';

const String productSheetDoubtsRoute = '/inventory/products/to-look-at';

typedef ProductsToLookAtReader = Future<List<ProductToLookAt>> Function();
typedef ProductDoubtsMarker = Future<void> Function(String productId,
    {bool seen});

Future<void> _push(BuildContext context, String route) async {
  WorkspaceManager? workspace;
  try {
    workspace = context.read<WorkspaceManager>();
  } on ProviderNotFoundException {
    workspace = null;
  }
  await (workspace != null
      ? workspace.pushActiveWorkspace<void>(route)
      : context.push<void>(route));
}

String _howMany(int count) => count == 1 ? '1 producto' : '$count productos';

/// La franja de la lista de productos: cuántos hay que mirar en la mano. No
/// ocupa lugar si no hay ninguno.
class ProductSheetDoubtsStrip extends StatefulWidget {
  const ProductSheetDoubtsStrip({
    super.key,
    this.read = readProductsToLookAt,
    this.isShort = false,
  });

  static const Key openKey = Key('products-to-look-at-open');

  final ProductsToLookAtReader read;

  /// En el celular, en la misma línea que lo demás por revisar.
  final bool isShort;

  @override
  State<ProductSheetDoubtsStrip> createState() =>
      _ProductSheetDoubtsStripState();
}

class _ProductSheetDoubtsStripState extends State<ProductSheetDoubtsStrip> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final products = await widget.read();
      if (mounted) setState(() => _count = products.length);
    } catch (error) {
      debugPrint('products to look at: $error');
    }
  }

  Future<void> _open() async {
    await _push(context, productSheetDoubtsRoute);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    if (widget.isShort) {
      return ProductNoticeLink(
        key: ProductSheetDoubtsStrip.openKey,
        label: 'Mirar en la bodega',
        count: _count,
        onTap: _open,
      );
    }
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
                color: roles.warning.accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Text('Mirar en la bodega',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _howMany(_count),
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          TextButton(
            key: ProductSheetDoubtsStrip.openKey,
            onPressed: _open,
            style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
            child: const Text('Revisar'),
          ),
        ],
      ),
    );
  }
}

/// «Mirar en la bodega»: lo que no calza entre la ficha, la foto y el nombre de
/// un producto con stock, por lugar, para verlo de una pasada.
class ProductSheetDoubtsPage extends StatefulWidget {
  const ProductSheetDoubtsPage({
    super.key,
    this.read = readProductsToLookAt,
    this.mark = markProductSheetDoubtsSeen,
    this.open,
    this.includeWorkspaceShell = true,
  });

  static const Key backKey = Key('products-to-look-at-back');
  static Key doneKey(String id) => ValueKey('product-looked-at-$id');

  final ProductsToLookAtReader read;
  final ProductDoubtsMarker mark;
  final void Function(BuildContext context, String productId)? open;

  /// false sólo en las pruebas: la página sin el cromo del ERP.
  final bool includeWorkspaceShell;

  @override
  State<ProductSheetDoubtsPage> createState() => _ProductSheetDoubtsPageState();
}

class _ProductSheetDoubtsPageState extends State<ProductSheetDoubtsPage> {
  List<ProductToLookAt>? _products;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final products = await widget.read();
      if (mounted) setState(() => _products = products);
    } catch (error) {
      debugPrint('products to look at: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(ProductToLookAt product) async {
    final open = widget.open;
    if (open != null) return open(context, product.id);
    await _push(context, '/inventory/products/${product.id}/edit?tab=sheet');
    if (mounted) await _load();
  }

  Future<void> _done(ProductToLookAt product) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    void notSaved() => messenger?.showSnackBar(
        const SnackBar(content: Text('No se guardó. Intenta de nuevo.')));
    final before = _products ?? const <ProductToLookAt>[];
    setState(() => _products = [
          for (final each in before)
            if (each.id != product.id) each
        ]);
    try {
      await widget.mark(product.id);
    } catch (error) {
      debugPrint('product looked at: $error');
      if (!mounted) return;
      setState(() => _products = before);
      notSaved();
      return;
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content:
            Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () async {
            try {
              await widget.mark(product.id, seen: false);
            } catch (error) {
              debugPrint('product looked at, undo: $error');
              return notSaved();
            }
            if (mounted) await _load();
          },
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final body = _body(context);
    return widget.includeWorkspaceShell ? MainLayout(child: body) : body;
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final products = _products;
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Material(
      color: theme.colorScheme.surface,
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final side = wide ? 28.0 : 16.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side - 8, 14, side, 6),
              child: Row(
                children: [
                  IconButton(
                    key: ProductSheetDoubtsPage.backKey,
                    tooltip: 'Volver',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => ReturnNavigation.close(context,
                        fallbackRoute: '/inventory/products'),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text('Mirar en la bodega',
                        style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                  ),
                  if (products != null && products.isNotEmpty)
                    Text(_howMany(products.length), style: muted),
                ],
              ),
            ),
            Expanded(
              child: products == null
                  ? Center(
                      child: _failed
                          ? VbButton(
                              label: 'Reintentar',
                              variant: VbButtonVariant.secondary,
                              onPressed: _load)
                          : const CircularProgressIndicator())
                  : products.isEmpty
                      ? Center(child: Text('Todo calza', style: muted))
                      : ListView(
                          padding: EdgeInsets.fromLTRB(side, 4, side, 32),
                          children: _rows(theme, products, wide),
                        ),
            ),
          ],
        );
      }),
    );
  }

  List<Widget> _rows(
      ThemeData theme, List<ProductToLookAt> products, bool wide) {
    final rows = <Widget>[];
    String? place;
    for (final product in products) {
      if (product.place != place) {
        place = product.place;
        rows.add(Padding(
          padding: EdgeInsets.only(top: rows.isEmpty ? 8 : 24, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(product.place,
                style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant)),
          ),
        ));
      }
      rows.add(_ProductRow(
        product: product,
        wide: wide,
        onOpen: () => _open(product),
        onDone: () => _done(product),
      ));
    }
    return rows;
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.wide,
    required this.onOpen,
    required this.onDone,
  });

  final ProductToLookAt product;
  final bool wide;
  final VoidCallback onOpen;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700, height: 1.25)),
        const SizedBox(height: 2),
        Text(
          [
            if ((product.sku ?? '').isNotEmpty) product.sku!,
            '${product.stock} en stock',
          ].join(' · '),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    final doubts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, doubt) in product.doubts.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
            child: Text(doubt,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.3)),
          ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: roles.hairline))),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                _Photo(url: product.image, size: wide ? 72 : 64),
                const SizedBox(width: 14),
                if (wide) ...[
                  Expanded(flex: 4, child: name),
                  const SizedBox(width: 24),
                  Expanded(flex: 6, child: doubts),
                ] else
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, const SizedBox(height: 6), doubts],
                    ),
                  ),
                const SizedBox(width: 12),
                VbButton(
                  key: ProductSheetDoubtsPage.doneKey(product.id),
                  label: 'Listo',
                  semanticLabel: 'Listo, ${product.name}',
                  variant: VbButtonVariant.secondary,
                  onPressed: onDone,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final empty = Icon(Icons.image_not_supported_outlined,
        size: size * 0.4, color: roles.faintForeground);
    final value = (url ?? '').trim();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        // La foto de un producto viene sobre blanco, también en oscuro.
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: roles.hairline),
      ),
      child: value.isEmpty
          ? empty
          : Image.network(
              value,
              fit: BoxFit.contain,
              cacheWidth:
                  (size * 2 * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, __, ___) => empty,
            ),
    );
  }
}
