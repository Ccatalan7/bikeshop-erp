import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_sub_tabs.dart';
import '../models/product_duplicate_group.dart';
import '../services/product_merge_service.dart';
import '../widgets/product_phone_list.dart';

const String productDuplicatesRoute = '/inventory/products/duplicates';

String productMergeRoute(String groupId) =>
    '$productDuplicatesRoute/${Uri.encodeComponent(groupId)}';

/// Empuja una ruta en el espacio activo (vuelve a quien la abrió).
Future<T?> _pushRoute<T>(BuildContext context, String route) async {
  WorkspaceManager? workspace;
  try {
    workspace = context.read<WorkspaceManager>();
  } on ProviderNotFoundException {
    workspace = null;
  }
  if (workspace != null) {
    return workspace.pushActiveWorkspace<T>(route);
  }
  return context.push<T>(route);
}

enum _DuplicatesTab { sure, review, merged }

/// «Fichas repetidas»: el mismo producto creado una vez por proveedor
/// (R-72). Los seguros se unen; los que tienen una duda dicen qué falta.
class ProductDuplicatesPage extends StatefulWidget {
  const ProductDuplicatesPage({
    super.key,
    this.service,
    this.includeWorkspaceShell = true,
  });

  final ProductMergeService? service;

  /// false sólo en las pruebas: la página sin el cromo del ERP.
  final bool includeWorkspaceShell;

  static const Key backKey = Key('product-duplicates-back');

  @override
  State<ProductDuplicatesPage> createState() => _ProductDuplicatesPageState();
}

class _ProductDuplicatesPageState extends State<ProductDuplicatesPage> {
  late final ProductMergeService _service =
      widget.service ?? ProductMergeService();
  ProductDuplicateGroups? _data;
  String? _error;
  bool _loading = true;
  _DuplicatesTab _tab = _DuplicatesTab.sure;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    ProductMergeService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ProductMergeService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.loadDuplicateGroups();
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = data;
        _loading = false;
        if (_tab == _DuplicatesTab.sure && data.sure == 0 && data.review > 0) {
          _tab = _DuplicatesTab.review;
        }
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = 'No se pudieron leer las fichas repetidas.';
        _loading = false;
      });
    }
  }

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/inventory/products');

  Future<void> _openGroup(ProductDuplicateGroup group) async {
    await _pushRoute<bool>(context, productMergeRoute(group.id));
    if (mounted) await _load();
  }

  Future<void> _separate(ProductDuplicateGroup group) async {
    final mergeId = group.mergeId;
    if (mergeId == null || !group.canSeparate) return;
    final choice = await showDialog<_SeparateChoice>(
      context: context,
      builder: (context) => _SeparateDialog(group: group),
    );
    if (choice == null || !mounted) return;
    try {
      final result = await _service.unmerge(
        mergeId: mergeId,
        memberIds: choice.memberIds,
        dismiss: choice.dismiss,
        missing: choice.missing,
        operationKey: 'erp_unmerge:${const Uuid().v4()}',
      );
      if (!mounted) return;
      final fichas = result.memberCount == 1 ? 'ficha' : 'fichas';
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text([
            'Separada${result.memberCount == 1 ? '' : 's'} ${result.memberCount} $fichas',
            if (result.unitsBack != 0)
              '${_units(result.unitsBack)} un. de vuelta',
            result.dismissed ? 'no son el mismo producto' : 'a «Por revisar»',
          ].join(' · ')),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(_ProductMergePageState._readableError(error))),
      );
    }
    // La lista se recarga sola: separar avisa en ProductMergeService.changes.
  }

  List<ProductDuplicateGroup> _groupsFor(_DuplicatesTab tab) {
    final groups = _data?.groups ?? const <ProductDuplicateGroup>[];
    return switch (tab) {
      _DuplicatesTab.sure => groups
          .where((g) => g.status == ProductDuplicateStatus.pending && g.sure)
          .toList(),
      _DuplicatesTab.review => groups
          .where((g) => g.status == ProductDuplicateStatus.pending && !g.sure)
          .toList(),
      _DuplicatesTab.merged => groups
          .where((g) => g.status != ProductDuplicateStatus.pending)
          .toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    return widget.includeWorkspaceShell ? MainLayout(child: body) : body;
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final type = _ListType.of(context);
    final data = _data;
    return Material(
      color: theme.colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 760;
          final horizontal = compact ? 16.0 : 28.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 0),
                child: _PageHeader(
                  backKey: ProductDuplicatesPage.backKey,
                  onBack: _close,
                  crumbs: 'Inventario · Fichas repetidas',
                  title: 'Fichas repetidas',
                  subtitle: data == null ? null : _subtitle(data),
                  type: type,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: VbSubTabs<_DuplicatesTab>(
                    tabs: [
                      VbSubTab(
                        value: _DuplicatesTab.sure,
                        label: 'Seguros ${data?.sure ?? 0}',
                      ),
                      VbSubTab(
                        value: _DuplicatesTab.review,
                        label: 'Por revisar ${data?.review ?? 0}',
                      ),
                      VbSubTab(
                        value: _DuplicatesTab.merged,
                        label: 'Unidos ${data?.merged ?? 0}',
                      ),
                    ],
                    value: _tab,
                    onChanged: (tab) => setState(() => _tab = tab),
                  ),
                ),
              ),
              Expanded(
                  child: _buildContent(context, type, compact, horizontal)),
            ],
          );
        },
      ),
    );
  }

  String _subtitle(ProductDuplicateGroups data) {
    final brands = <String, int>{};
    for (final group in data.groups) {
      if (group.status != ProductDuplicateStatus.pending) continue;
      final brand = (group.proposedSurvivor?.brand ?? '').trim();
      if (brand.isEmpty) continue;
      brands[brand] = (brands[brand] ?? 0) + 1;
    }
    final top = brands.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    const base = 'Mismo producto creado por cada proveedor';
    if (top.length >= 2 && top[0].value + top[1].value >= data.pending / 2) {
      return '$base · ${top[0].key} y ${top[1].key} son la mayoría';
    }
    return base;
  }

  Widget _buildContent(
    BuildContext context,
    _ListType type,
    bool compact,
    double horizontal,
  ) {
    if (_loading && _data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _data == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: type.strong),
            const SizedBox(height: 12),
            AppButton(
              text: 'Reintentar',
              type: ButtonType.outline,
              onPressed: _load,
            ),
          ],
        ),
      );
    }
    final groups = _groupsFor(_tab);
    if (groups.isEmpty) {
      return Center(
        child: Text(
          switch (_tab) {
            _DuplicatesTab.sure => 'Sin fichas seguras para unir.',
            _DuplicatesTab.review => 'Nada por revisar.',
            _DuplicatesTab.merged => 'Todavía no se ha unido ninguna.',
          },
          style: type.muted,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 32),
        children: [
          if (_tab == _DuplicatesTab.review)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'El nombre no alcanza para decidir: falta un dato.',
                style: type.muted,
              ),
            ),
          if (!compact) _TableHeader(type: type, tab: _tab),
          for (final group in groups)
            compact
                ? _GroupCard(
                    group: group,
                    type: type,
                    onOpen: group.status == ProductDuplicateStatus.pending
                        ? () => _openGroup(group)
                        : null,
                    onSeparate:
                        group.canSeparate ? () => _separate(group) : null,
                  )
                : _GroupRow(
                    group: group,
                    type: type,
                    onOpen: group.status == ProductDuplicateStatus.pending
                        ? () => _openGroup(group)
                        : null,
                    onSeparate:
                        group.canSeparate ? () => _separate(group) : null,
                  ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _ListType {
  _ListType._({
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.strong,
    required this.muted,
    required this.faint,
    required this.ink,
    required this.mutedInk,
    required this.faintInk,
    required this.hairline,
    required this.divider,
    required this.warning,
    required this.warningContainer,
    required this.danger,
  });

  final TextStyle eyebrow;
  final TextStyle title;
  final TextStyle body;
  final TextStyle strong;
  final TextStyle muted;
  final TextStyle faint;
  final Color ink;
  final Color mutedInk;
  final Color faintInk;
  final Color hairline;
  final Color divider;
  final Color warning;
  final Color warningContainer;
  final Color danger;

  static _ListType of(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    const tabular = [FontFeature.tabularFigures()];
    TextStyle style(double size, FontWeight weight, Color color,
            {double? spacing}) =>
        base.copyWith(
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          fontFeatures: tabular,
        );
    return _ListType._(
      eyebrow: style(11, FontWeight.w800, roles.faintForeground, spacing: 0.9),
      title: style(26, FontWeight.w800, scheme.onSurface, spacing: -0.4),
      body: style(13, FontWeight.w600, scheme.onSurface),
      strong: style(13, FontWeight.w800, scheme.onSurface),
      muted: style(13, FontWeight.w600, scheme.onSurfaceVariant),
      faint: style(11.5, FontWeight.w700, roles.faintForeground),
      ink: scheme.onSurface,
      mutedInk: scheme.onSurfaceVariant,
      faintInk: roles.faintForeground,
      hairline: scheme.outlineVariant,
      divider: roles.hairline,
      warning: roles.warning.onContainer,
      warningContainer: roles.warning.container,
      danger: roles.danger.accent,
    );
  }
}

String _money(num value) => VbMoneyText.formatClp(value);

String _units(int value) => value < 0 ? '−${value.abs()}' : '$value';

String _priceRange(ProductDuplicateGroup group) {
  final range = group.priceRange;
  if (range == null) return '—';
  if ((range.max - range.min).abs() < 1) return _money(range.min);
  return '${_money(range.min)} – ${_money(range.max)}';
}

/// «una en −1», «3 y −4»: sólo cuando alguna ficha está en negativo.
String? _stockDetail(ProductDuplicateGroup group) {
  final stocks = [
    for (final product in group.products)
      if (product.stock != 0) product.stock,
  ];
  if (!stocks.any((s) => s < 0)) return null;
  if (stocks.length == 1) return 'una en ${_units(stocks.first)}';
  if (stocks.length == 2) return '${_units(stocks[0])} y ${_units(stocks[1])}';
  final negatives = stocks.where((s) => s < 0).length;
  return '$negatives en negativo';
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.backKey,
    required this.onBack,
    required this.crumbs,
    required this.title,
    required this.type,
    this.subtitle,
  });

  final Key backKey;
  final VoidCallback onBack;
  final String crumbs;
  final String title;
  final String? subtitle;
  final _ListType type;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            key: backKey,
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back),
            onPressed: onBack,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(crumbs.toUpperCase(), style: type.eyebrow),
              const SizedBox(height: 4),
              Text(
                title,
                style: MediaQuery.sizeOf(context).width < 600
                    ? type.title.copyWith(fontSize: 21)
                    : type.title,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: type.muted),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.type, this.size = 40});

  final String? url;
  final _ListType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final value = (url ?? '').trim();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: type.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: value.isEmpty
          ? Icon(Icons.image_not_supported_outlined,
              size: size * 0.45, color: type.faintInk)
          : Image.network(
              value,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Icon(
                Icons.image_not_supported_outlined,
                size: size * 0.45,
                color: type.faintInk,
              ),
            ),
    );
  }
}

class _MissingChip extends StatelessWidget {
  const _MissingChip({required this.text, required this.type});

  final String text;
  final _ListType type;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: type.warningContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'Falta: $text',
        style: type.faint.copyWith(color: type.warning),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({required this.type, required this.tab});

  final _ListType type;
  final _DuplicatesTab tab;

  @override
  Widget build(BuildContext context) {
    final style = type.eyebrow;
    return Container(
      height: 34,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: type.hairline)),
      ),
      child: Row(
        children: [
          Expanded(flex: 34, child: Text('PRODUCTO', style: style)),
          Expanded(flex: 22, child: Text('PROVEEDORES', style: style)),
          Expanded(
            flex: 10,
            child: Text('STOCK', style: style, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 16,
            child: Text('PRECIOS', style: style, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 9,
            child: Text('VENDIDAS', style: style, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 11,
            child: Text('', style: style, textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }
}

/// «N fichas», y en un grupo unido cuál quedó.
String _groupCountLine(ProductDuplicateGroup group) {
  final count = '${group.products.length} fichas';
  if (group.status != ProductDuplicateStatus.merged) return count;
  final kept = group.keptProduct?.sku ?? '';
  return kept.isEmpty ? count : '$count · quedó $kept';
}

Key _separateKey(String groupId) => Key('product-duplicates-separate-$groupId');

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.type,
    this.onOpen,
    this.onSeparate,
  });

  final ProductDuplicateGroup group;
  final _ListType type;
  final VoidCallback? onOpen;
  final VoidCallback? onSeparate;

  @override
  Widget build(BuildContext context) {
    final survivor = group.proposedSurvivor;
    final detail = _stockDetail(group);
    final missing = (group.missing ?? '').trim();
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: type.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 34,
            child: Row(
              children: [
                _Thumb(url: survivor?.imageUrl, type: type),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.title,
                        style: type.strong,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(_groupCountLine(group), style: type.faint),
                          if (missing.isNotEmpty &&
                              group.status == ProductDuplicateStatus.pending)
                            _MissingChip(text: missing, type: type),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 22,
            child: Text(
              group.suppliers.join(' · '),
              style: type.muted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 10,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_units(group.stock), style: type.body),
                if (detail != null)
                  Text(detail, style: type.faint.copyWith(color: type.danger)),
              ],
            ),
          ),
          Expanded(
            flex: 16,
            child: Text(
              _priceRange(group),
              style: type.body,
              textAlign: TextAlign.right,
            ),
          ),
          Expanded(
            flex: 9,
            child: Text(
              '${group.soldUnits}',
              style: type.body,
              textAlign: TextAlign.right,
            ),
          ),
          Expanded(
            flex: 11,
            child: Align(
              alignment: Alignment.centerRight,
              child: onOpen == null
                  ? (onSeparate != null
                      ? TextButton(
                          key: _separateKey(group.id),
                          onPressed: onSeparate,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(88, 48),
                          ),
                          child: const Text('Separar'),
                        )
                      : Text(
                          group.status == ProductDuplicateStatus.dismissed
                              ? 'No eran el mismo'
                              : (survivor?.sku ?? ''),
                          style: type.faint,
                        ))
                  : AppButton(
                      text: group.sure ? 'Unir' : 'Revisar',
                      type:
                          group.sure ? ButtonType.primary : ButtonType.outline,
                      onPressed: onOpen,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.type,
    this.onOpen,
    this.onSeparate,
  });

  final ProductDuplicateGroup group;
  final _ListType type;
  final VoidCallback? onOpen;
  final VoidCallback? onSeparate;

  @override
  Widget build(BuildContext context) {
    final survivor = group.proposedSurvivor;
    final missing = (group.missing ?? '').trim();
    final detail = _stockDetail(group);
    return InkWell(
      onTap: onOpen,
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: type.divider)),
        ),
        child: Row(
          children: [
            _Thumb(url: survivor?.imageUrl, type: type, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.title, style: type.strong, maxLines: 2),
                  const SizedBox(height: 3),
                  Text(
                    '${_groupCountLine(group)} · ${group.suppliers.join(' · ')}',
                    style: type.faint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Stock ${_units(group.stock)}${detail == null ? '' : ' ($detail)'} · ${_priceRange(group)}',
                    style: type.muted.copyWith(fontSize: 12.5),
                  ),
                  if (missing.isNotEmpty &&
                      group.status == ProductDuplicateStatus.pending) ...[
                    const SizedBox(height: 6),
                    _MissingChip(text: missing, type: type),
                  ],
                ],
              ),
            ),
            if (onOpen != null) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: type.faintInk),
            ] else if (onSeparate != null) ...[
              const SizedBox(width: 8),
              TextButton(
                key: _separateKey(group.id),
                onPressed: onSeparate,
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: const Text('Separar'),
              ),
            ] else if (group.status == ProductDuplicateStatus.dismissed) ...[
              const SizedBox(width: 8),
              Text('No eran el mismo', style: type.faint),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// «Unir»: elegir la que queda, el precio y confirmar.

class ProductMergePage extends StatefulWidget {
  const ProductMergePage({
    super.key,
    required this.groupId,
    this.service,
    this.includeWorkspaceShell = true,
  });

  final String groupId;
  final ProductMergeService? service;

  /// false sólo en las pruebas: la página sin el cromo del ERP.
  final bool includeWorkspaceShell;

  static const Key backKey = Key('product-merge-back');
  static const Key confirmKey = Key('product-merge-confirm');
  static const Key dismissKey = Key('product-merge-dismiss');
  static Key survivorKey(String productId) =>
      Key('product-merge-survivor-$productId');

  @override
  State<ProductMergePage> createState() => _ProductMergePageState();
}

class _ProductMergePageState extends State<ProductMergePage> {
  late final ProductMergeService _service =
      widget.service ?? ProductMergeService();
  final String _operationKey = 'erp_merge:${const Uuid().v4()}';
  final TextEditingController _onlinePrice = TextEditingController();

  ProductDuplicateGroup? _group;
  ProductMergePreview? _preview;
  String? _survivorId;

  /// Fichas que se dejan fuera de esta unión (no son el mismo producto).
  final Set<String> _excluded = {};
  double? _price;
  bool _onlineSameAsStore = true;
  bool _loading = true;
  bool _previewing = false;
  bool _merging = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadGroup();
  }

  @override
  void dispose() {
    _onlinePrice.dispose();
    super.dispose();
  }

  void _close([bool? result]) => ReturnNavigation.close(
        context,
        fallbackRoute: productDuplicatesRoute,
        result: result,
      );

  Future<void> _loadGroup() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.loadDuplicateGroups();
      final group =
          data.groups.where((g) => g.id == widget.groupId).firstOrNull;
      if (!mounted) return;
      if (group == null) {
        setState(() {
          _loading = false;
          _error = 'Este grupo ya no existe.';
        });
        return;
      }
      final live = group.live;
      final survivor = live.isEmpty ? group.proposedSurvivor : live.first;
      setState(() {
        _group = group;
        _survivorId = survivor?.id;
        // Falta un dato: ninguna se archiva hasta que la persona la incluya.
        _excluded
          ..clear()
          ..addAll([
            if (!group.sure)
              for (final product in live)
                if (product.id != survivor?.id) product.id,
          ]);
        _price = survivor?.price;
        _onlineSameAsStore = survivor?.websitePrice == null;
        if (survivor?.websitePrice != null) {
          _onlinePrice.text = survivor!.websitePrice!.round().toString();
        }
        _loading = false;
      });
      await _loadPreview();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo leer el grupo.';
      });
    }
  }

  List<String> get _memberIds {
    final group = _group;
    if (group == null) return const [];
    return [
      for (final product in group.live)
        if (product.id != _survivorId && !_excluded.contains(product.id))
          product.id,
    ];
  }

  void _toggleExcluded(ProductDuplicateMember product) {
    if (_merging || product.id == _survivorId) return;
    setState(() {
      if (!_excluded.remove(product.id)) _excluded.add(product.id);
      _error = null;
    });
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    final survivorId = _survivorId;
    if (survivorId == null) return;
    final generation = ++_generation;
    setState(() => _previewing = true);
    try {
      final preview = await _service.preview(
        survivorId: survivorId,
        memberIds: _memberIds,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _preview = preview;
        _previewing = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _previewing = false;
        _error = 'No se pudo calcular el resultado.';
      });
    }
  }

  void _chooseSurvivor(ProductDuplicateMember product) {
    if (_merging || product.id == _survivorId) return;
    final previous = _survivorId;
    setState(() {
      // En «Por revisar» la que deja de quedar no pasa a archivarse sola.
      if (_group?.sure == false && previous != null) _excluded.add(previous);
      _survivorId = product.id;
      _excluded.remove(product.id);
      _price = product.price;
      _error = null;
    });
    _loadPreview();
  }

  double? get _onlinePriceValue {
    if (_onlineSameAsStore) return null;
    final digits = _onlinePrice.text.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? null : double.parse(digits);
  }

  Future<void> _merge() async {
    final survivorId = _survivorId;
    final preview = _preview;
    if (survivorId == null || preview == null || _merging) return;
    if (preview.blocker != null || _memberIds.isEmpty) return;
    if (!_onlineSameAsStore && _onlinePriceValue == null) {
      setState(() => _error = 'Falta el precio online, o «Igual a tienda».');
      return;
    }
    setState(() {
      _merging = true;
      _error = null;
    });
    try {
      final result = await _service.merge(
        survivorId: survivorId,
        memberIds: _memberIds,
        price: _price,
        websitePrice: _onlinePriceValue,
        operationKey: _operationKey,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Unidas ${result.memberCount + 1} fichas · ${result.stock} un. · costo promedio ${_money(result.costAfter ?? 0)}',
          ),
        ),
      );
      _close(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _merging = false;
        _error = _readableError(error);
      });
    }
  }

  Future<void> _dismiss() async {
    final group = _group;
    if (group == null || _merging) return;
    setState(() => _merging = true);
    try {
      await _service.dismissGroup(group.id, note: 'No son el mismo producto');
      if (!mounted) return;
      _close(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _merging = false;
        _error = _readableError(error);
      });
    }
  }

  static String _readableError(Object error) {
    final text = error.toString();
    final match = RegExp(r'message: ([^,]+)').firstMatch(text);
    return match?.group(1)?.trim() ?? 'No se pudo completar.';
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    return widget.includeWorkspaceShell ? MainLayout(child: body) : body;
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final type = _ListType.of(context);
    final group = _group;
    if (_loading) {
      return const Material(child: Center(child: CircularProgressIndicator()));
    }
    if (group == null) {
      return Material(
        color: theme.colorScheme.surface,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error ?? 'Sin grupo', style: type.strong),
              const SizedBox(height: 12),
              AppButton(
                text: 'Volver',
                type: ButtonType.outline,
                onPressed: _close,
              ),
            ],
          ),
        ),
      );
    }
    final survivor = group.live.where((p) => p.id == _survivorId).firstOrNull;
    final prices = <double>{
      for (final product in group.live)
        if (!_excluded.contains(product.id) &&
            product.price != null &&
            product.price! > 0)
          product.price!,
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    final summary = [
      '${group.live.length} fichas',
      '${group.suppliers.length} ${group.suppliers.length == 1 ? 'proveedor' : 'proveedores'}',
      '${_units(_preview?.stock ?? group.stock)} un. en bodega',
      if (prices.length > 1) '${prices.length} precios distintos',
    ].join(' · ');

    return Material(
      color: theme.colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 1000;
          final horizontal = compact ? 16.0 : 28.0;
          final members = _MembersBlock(
            group: group,
            survivorId: _survivorId,
            excluded: _excluded,
            type: type,
            compact: compact,
            enabled: !_merging,
            onChoose: _chooseSurvivor,
            onToggleExcluded: _toggleExcluded,
          );
          final reasons = _ReasonsBlock(group: group, type: type);
          final result = _ResultPanel(
            group: group,
            survivor: survivor,
            preview: _preview,
            previewing: _previewing,
            prices: prices,
            price: _price,
            onPrice:
                _merging ? null : (value) => setState(() => _price = value),
            onlineSameAsStore: _onlineSameAsStore,
            onOnlineMode: _merging
                ? null
                : (same) => setState(() => _onlineSameAsStore = same),
            onlinePrice: _onlinePrice,
            merging: _merging,
            error: _error,
            memberCount: _memberIds.length,
            onCancel: _close,
            onMerge: _merge,
            onDismiss: _dismiss,
            type: type,
          );
          final header = _PageHeader(
            backKey: ProductMergePage.backKey,
            onBack: _close,
            crumbs: 'Inventario · Fichas repetidas · Unir',
            title: survivor?.name ?? group.title,
            subtitle: summary,
            type: type,
          );
          if (compact) {
            return ListView(
              padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 32),
              children: [
                header,
                const SizedBox(height: 16),
                members,
                const SizedBox(height: 16),
                reasons,
                const SizedBox(height: 20),
                result,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(horizontal, 16, 24, 32),
                  children: [
                    header,
                    const SizedBox(height: 20),
                    members,
                    const SizedBox(height: 22),
                    reasons,
                  ],
                ),
              ),
              Container(
                width: 420,
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: type.hairline)),
                ),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
                  children: [result],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MembersBlock extends StatelessWidget {
  const _MembersBlock({
    required this.group,
    required this.survivorId,
    required this.excluded,
    required this.type,
    required this.compact,
    required this.enabled,
    required this.onChoose,
    required this.onToggleExcluded,
  });

  final ProductDuplicateGroup group;
  final String? survivorId;
  final Set<String> excluded;
  final _ListType type;
  final bool compact;
  final bool enabled;
  final ValueChanged<ProductDuplicateMember> onChoose;
  final ValueChanged<ProductDuplicateMember> onToggleExcluded;

  static Key excludeKey(String productId) =>
      Key('product-merge-exclude-$productId');

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    if (!compact) {
      final style = type.eyebrow;
      rows.add(Container(
        height: 36,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: type.hairline)),
        ),
        child: Row(
          children: [
            SizedBox(width: 112, child: Text('QUEDA', style: style)),
            Expanded(flex: 36, child: Text('FICHA', style: style)),
            Expanded(flex: 18, child: Text('PROVEEDOR', style: style)),
            Expanded(
                flex: 8,
                child: Text('STOCK', style: style, textAlign: TextAlign.right)),
            Expanded(
                flex: 11,
                child: Text('COSTO', style: style, textAlign: TextAlign.right)),
            Expanded(
                flex: 11,
                child:
                    Text('PRECIO', style: style, textAlign: TextAlign.right)),
            Expanded(
                flex: 10,
                child: Text('VENDIDAS',
                    style: style,
                    textAlign: TextAlign.right,
                    softWrap: false,
                    overflow: TextOverflow.visible)),
            const SizedBox(width: 48),
          ],
        ),
      ));
    }
    for (final product in group.live) {
      final stays = product.id == survivorId;
      final out = !stays && excluded.contains(product.id);
      final codeNote = (product.imageUrl ?? '').isEmpty ? ' · sin foto' : '';
      final exclude = stays
          ? const SizedBox(width: 48)
          : IconButton(
              key: excludeKey(product.id),
              tooltip: out ? 'Volver a incluir' : 'Dejar fuera de la unión',
              onPressed: enabled ? () => onToggleExcluded(product) : null,
              icon: Icon(
                out ? Icons.add_circle_outline : Icons.remove_circle_outline,
                color: type.faintInk,
              ),
            );
      final choose = Semantics(
        inMutuallyExclusiveGroup: true,
        checked: stays,
        label: stays
            ? 'Queda ${product.sku}'
            : out
                ? 'Fuera ${product.sku}'
                : 'Archivar ${product.sku}',
        child: InkWell(
          key: ProductMergePage.survivorKey(product.id),
          onTap: enabled ? () => onChoose(product) : null,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 48,
            width: 104,
            child: Row(
              children: [
                Icon(
                  stays
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: stays
                      ? Theme.of(context).colorScheme.primary
                      : type.faintInk,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    stays ? 'Queda' : (out ? 'Fuera' : 'Archivar'),
                    style: stays ? type.strong : type.muted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final ficha = Row(
        children: [
          _Thumb(url: product.imageUrl, type: type),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name,
                    style: type.strong,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${product.sku}$codeNote', style: type.faint),
              ],
            ),
          ),
        ],
      );
      if (compact) {
        rows.add(Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.divider)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ficha,
              const SizedBox(height: 6),
              Text(
                [
                  (product.supplierName ?? '').trim(),
                  'stock ${_units(product.stock)}',
                  if (product.cost != null) 'costo ${_money(product.cost!)}',
                  if (product.price != null) 'precio ${_money(product.price!)}',
                  '${product.soldUnits} vendidas',
                ].where((s) => s.isNotEmpty).join(' · '),
                style: type.muted.copyWith(fontSize: 12.5),
              ),
              Row(children: [choose, const Spacer(), exclude]),
            ],
          ),
        ));
        if (out) {
          rows[rows.length - 1] = Opacity(opacity: 0.5, child: rows.last);
        }
      } else {
        rows.add(Container(
          constraints: const BoxConstraints(minHeight: 72),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.divider)),
          ),
          child: Row(
            children: [
              SizedBox(width: 112, child: choose),
              Expanded(flex: 36, child: ficha),
              Expanded(
                flex: 18,
                child: Text(product.supplierName ?? '—',
                    style: type.muted, maxLines: 2),
              ),
              Expanded(
                flex: 8,
                child: Text(_units(product.stock),
                    style: type.body, textAlign: TextAlign.right),
              ),
              Expanded(
                flex: 11,
                child: Text(product.cost == null ? '—' : _money(product.cost!),
                    style: type.body, textAlign: TextAlign.right),
              ),
              Expanded(
                flex: 11,
                child: Text(
                    product.price == null ? '—' : _money(product.price!),
                    style: type.body,
                    textAlign: TextAlign.right),
              ),
              Expanded(
                flex: 10,
                child: Text('${product.soldUnits}',
                    style: type.body, textAlign: TextAlign.right),
              ),
              exclude,
            ],
          ),
        ));
        if (out) {
          rows[rows.length - 1] = Opacity(opacity: 0.5, child: rows.last);
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// «Por qué es el mismo»: lo que comparten todas las fichas, leído de sus
/// nombres y su marca; si falta un dato, cuál.
class _ReasonsBlock extends StatelessWidget {
  const _ReasonsBlock({required this.group, required this.type});

  final ProductDuplicateGroup group;
  final _ListType type;

  static final RegExp _token = RegExp(r'[A-Za-z0-9][A-Za-z0-9\-/.,]*');

  List<String> _shared() {
    final names = [
      for (final product in group.live) product.name.toUpperCase(),
    ];
    if (names.length < 2) return const [];
    final first = _token
        .allMatches(names.first)
        .map((m) => m.group(0)!)
        .where((t) => t.length >= 2 && RegExp(r'\d').hasMatch(t))
        .toSet();
    final shared = first
        .where((token) => names.skip(1).every((name) => name.contains(token)))
        .toList();
    return shared.take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final brands = {
      for (final product in group.live)
        if ((product.brand ?? '').trim().isNotEmpty) product.brand!.trim(),
    };
    final chips = <String>[
      if (brands.length == 1) 'Marca ${brands.first}',
      for (final token in _shared()) token,
    ];
    final missing = (group.missing ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('POR QUÉ ES EL MISMO', style: type.eyebrow),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final chip in chips)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: type.hairline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(chip, style: type.body),
              ),
            if (missing.isNotEmpty) _MissingChip(text: missing, type: type),
            if (chips.isEmpty && missing.isEmpty)
              Text('Revisadas una a una en el catálogo.', style: type.muted),
          ],
        ),
      ],
    );
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.group,
    required this.survivor,
    required this.preview,
    required this.previewing,
    required this.prices,
    required this.price,
    required this.onPrice,
    required this.onlineSameAsStore,
    required this.onOnlineMode,
    required this.onlinePrice,
    required this.merging,
    required this.error,
    required this.memberCount,
    required this.onCancel,
    required this.onMerge,
    required this.onDismiss,
    required this.type,
  });

  final ProductDuplicateGroup group;
  final ProductDuplicateMember? survivor;
  final ProductMergePreview? preview;
  final bool previewing;
  final List<double> prices;
  final double? price;
  final ValueChanged<double>? onPrice;
  final bool onlineSameAsStore;
  final ValueChanged<bool>? onOnlineMode;
  final TextEditingController onlinePrice;
  final bool merging;
  final String? error;
  final int memberCount;
  final VoidCallback onCancel;
  final VoidCallback onMerge;
  final VoidCallback onDismiss;
  final _ListType type;

  String? _marginFor(double value) {
    final cost = preview?.averageCost;
    if (cost == null) return null;
    final vat = 1 + ((survivor?.taxRate ?? 19) / 100);
    final net = value / vat;
    if (net <= 0) return null;
    return 'margen ${((net - cost) / net * 100).round()} %';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = preview;
    final stockBreakdown = [
      for (final product in p?.products ?? group.live)
        if (product.stock != 0)
          product.id == survivor?.id
              ? _units(product.stock)
              : '${_units(product.stock)} de ${product.sku}',
    ].join(' + ');
    final blocker = p?.blocker;
    final canMerge = p != null &&
        blocker == null &&
        !previewing &&
        !merging &&
        memberCount > 0;

    Widget fact(String label, String value) => Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.divider)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 150, child: Text(label, style: type.muted)),
              Expanded(child: Text(value, style: type.body)),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('RESULTADO', style: type.eyebrow),
        const SizedBox(height: 12),
        Row(
          children: [
            _Thumb(url: survivor?.imageUrl, type: type, size: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(survivor?.name ?? '', style: type.strong, maxLines: 2),
                  const SizedBox(height: 2),
                  Text(survivor?.sku ?? '', style: type.faint),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _BigFact(
                label: 'Stock',
                value: '${_units(p?.stock ?? group.stock)} un.',
                sub: stockBreakdown.contains('+') ? stockBreakdown : null,
                type: type,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _BigFact(
                label: 'Costo promedio',
                value: p?.averageCost == null ? '—' : _money(p!.averageCost!),
                sub: 'de toda la historia unida',
                type: type,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('PRECIO TIENDA', style: type.eyebrow),
        const SizedBox(height: 4),
        for (final value in prices)
          Semantics(
            inMutuallyExclusiveGroup: true,
            checked: price == value,
            label: 'Precio tienda ${_money(value)}',
            child: InkWell(
              onTap: onPrice == null ? null : () => onPrice!(value),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    Icon(
                      price == value
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: price == value ? scheme.primary : type.faintInk,
                    ),
                    const SizedBox(width: 10),
                    Text(_money(value), style: type.strong),
                    const Spacer(),
                    if (_marginFor(value) != null)
                      Text(_marginFor(value)!, style: type.faint),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),
        Text('PRECIO ONLINE', style: type.eyebrow),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Igual a tienda')),
            ButtonSegment(value: false, label: Text('Otro precio')),
          ],
          selected: {onlineSameAsStore},
          showSelectedIcon: false,
          onSelectionChanged: onOnlineMode == null
              ? null
              : (values) => onOnlineMode!(values.first),
        ),
        if (!onlineSameAsStore) ...[
          const SizedBox(height: 10),
          TextField(
            controller: onlinePrice,
            enabled: !merging,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Precio online',
              prefixText: '\$',
            ),
          ),
        ],
        const SizedBox(height: 16),
        fact('Se archivan',
            '$memberCount ${memberCount == 1 ? 'ficha' : 'fichas'}'),
        fact('Páginas web que redirigen', '${p?.urlAliases ?? memberCount}'),
        fact('Códigos de proveedor',
            '${p?.supplierAliases ?? 0} quedan en esta ficha'),
        fact(
          'Historial',
          p == null
              ? '—'
              : '${p.sales} ventas · ${p.purchases} compras · ${p.counts} conteos',
        ),
        fact('Contabilidad', 'traspaso a costo · sin asiento'),
        if (blocker != null) ...[
          const SizedBox(height: 12),
          Text(blocker, style: type.strong.copyWith(color: type.danger)),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: type.strong.copyWith(color: type.danger)),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: AppButton(
                text: 'Cancelar',
                type: ButtonType.outline,
                onPressed: merging ? null : onCancel,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                key: ProductMergePage.confirmKey,
                text: merging
                    ? 'Uniendo…'
                    : memberCount == 0
                        ? 'Unir'
                        : 'Unir ${memberCount + 1} fichas',
                onPressed: canMerge ? onMerge : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: ProductMergePage.dismissKey,
            onPressed: merging ? null : onDismiss,
            child: const Text('No son el mismo producto'),
          ),
        ),
      ],
    );
  }
}

class _SeparateChoice {
  const _SeparateChoice({
    required this.memberIds,
    required this.dismiss,
    this.missing,
  });

  /// null = todas las que siguen unidas.
  final List<String>? memberIds;
  final bool dismiss;
  final String? missing;
}

/// «Separar»: qué fichas vuelven a ser propias y por qué.
class _SeparateDialog extends StatefulWidget {
  const _SeparateDialog({required this.group});

  final ProductDuplicateGroup group;

  static const Key dismissKey = Key('product-separate-dismiss');
  static const Key reviewKey = Key('product-separate-review');
  static const Key missingKey = Key('product-separate-missing');

  @override
  State<_SeparateDialog> createState() => _SeparateDialogState();
}

class _SeparateDialogState extends State<_SeparateDialog> {
  late final Set<String> _selected = {
    for (final product in widget.group.merged) product.id,
  };
  final TextEditingController _missing = TextEditingController();

  @override
  void dispose() {
    _missing.dispose();
    super.dispose();
  }

  void _finish(bool dismiss) {
    if (_selected.isEmpty) return;
    final all = _selected.length == widget.group.merged.length;
    final missing = _missing.text.trim();
    Navigator.of(context).pop(_SeparateChoice(
      memberIds: all ? null : _selected.toList(),
      dismiss: dismiss,
      missing: dismiss || missing.isEmpty ? null : missing,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final type = _ListType.of(context);
    final group = widget.group;
    final kept = group.keptProduct;
    final merged = group.merged;
    return AlertDialog(
      title: const Text('Separar fichas'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('QUEDÓ', style: type.eyebrow),
              const SizedBox(height: 4),
              Text(kept?.name ?? '', style: type.strong, maxLines: 2),
              Text(kept?.sku ?? '', style: type.faint),
              const SizedBox(height: 14),
              Text('VUELVEN A SER PROPIAS', style: type.eyebrow),
              const SizedBox(height: 2),
              if (merged.length == 1)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(merged.first.name, style: type.strong, maxLines: 2),
                      Text(merged.first.sku, style: type.faint),
                    ],
                  ),
                )
              else
                for (final product in merged)
                  CheckboxListTile(
                    value: _selected.contains(product.id),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        _selected.add(product.id);
                      } else {
                        _selected.remove(product.id);
                      }
                    }),
                    title: Text(product.name, style: type.body, maxLines: 2),
                    subtitle: Text(product.sku, style: type.faint),
                  ),
              const SizedBox(height: 8),
              TextField(
                key: _SeparateDialog.missingKey,
                controller: _missing,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Falta saber (para «Por revisar»)',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        TextButton(
          key: _SeparateDialog.reviewKey,
          onPressed: _selected.isEmpty ? null : () => _finish(false),
          child: const Text('A revisar'),
        ),
        FilledButton(
          key: _SeparateDialog.dismissKey,
          onPressed: _selected.isEmpty ? null : () => _finish(true),
          child: const Text('No son el mismo'),
        ),
      ],
    );
  }
}

class _BigFact extends StatelessWidget {
  const _BigFact({
    required this.label,
    required this.value,
    required this.type,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;
  final _ListType type;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: type.eyebrow),
        const SizedBox(height: 3),
        Text(value, style: type.title.copyWith(fontSize: 22)),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(sub!, style: type.faint),
        ],
      ],
    );
  }
}

/// La franja de la lista de productos: cuántas fichas repetidas quedan.
/// No ocupa lugar si no hay ninguna.
class ProductDuplicatesStrip extends StatefulWidget {
  const ProductDuplicatesStrip({super.key, this.service, this.isShort = false});

  final ProductMergeService? service;

  /// En el celular, en la misma línea que lo demás por revisar.
  final bool isShort;

  static const Key openKey = Key('product-duplicates-strip-open');

  @override
  State<ProductDuplicatesStrip> createState() => _ProductDuplicatesStripState();
}

class _ProductDuplicatesStripState extends State<ProductDuplicatesStrip> {
  late final ProductMergeService _service =
      widget.service ?? ProductMergeService();
  ProductDuplicateGroups? _data;

  @override
  void initState() {
    super.initState();
    ProductMergeService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ProductMergeService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await _service.loadDuplicateGroups();
      if (mounted) setState(() => _data = data);
    } catch (_) {
      // Una franja que no se pudo leer no ocupa lugar.
    }
  }

  Future<void> _open() async {
    await _pushRoute<void>(context, productDuplicatesRoute);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null || data.pending == 0) return const SizedBox.shrink();
    if (widget.isShort) {
      return ProductNoticeLink(
        key: ProductDuplicatesStrip.openKey,
        label: 'Fichas repetidas',
        count: data.pending,
        onTap: _open,
      );
    }
    final type = _ListType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final counts = [
      if (data.sure > 0)
        '${data.sure} ${data.sure == 1 ? 'segura' : 'seguras'}',
      if (data.review > 0) '${data.review} por revisar',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        border: Border.all(color: type.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Text('Fichas repetidas', style: type.strong),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              counts,
              style: type.muted,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            key: ProductDuplicatesStrip.openKey,
            onPressed: _open,
            style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
            child: const Text('Revisar'),
          ),
        ],
      ),
    );
  }
}
