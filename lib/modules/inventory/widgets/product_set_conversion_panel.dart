import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../models/product_set_conversion.dart';
import '../services/product_set_conversion_service.dart';

/// La sección «Juego» de una ficha que ya existe y no es juego: cuántas
/// unidades y qué valor tiene, y el camino a «Convertir en juego». Si ya
/// existe un juego que parece el mismo producto (el TX50 del 2026-12-12), lo
/// muestra con «Unir con N un.».
class ProductSetConversionPanel extends StatefulWidget {
  const ProductSetConversionPanel({
    super.key,
    required this.productId,
    required this.onConvert,
    this.service,
  });

  final String productId;

  /// Abre «Convertir en juego»; con setId, «Unir a un juego que ya existe»
  /// con ese juego elegido.
  final void Function({String? setId}) onConvert;
  final ProductSetConversionService? service;

  static const Key convertKey = Key('product-set-conversion-panel-convert');
  static const Key joinKey = Key('product-set-conversion-panel-join');
  static const Key buildOtherKey =
      Key('product-set-conversion-panel-build-other');

  @override
  State<ProductSetConversionPanel> createState() =>
      _ProductSetConversionPanelState();
}

class _ProductSetConversionPanelState extends State<ProductSetConversionPanel> {
  late final ProductSetConversionService _service =
      widget.service ?? ProductSetConversionService();
  ProductSetConversionPreview? _preview;
  bool _loading = true;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    ProductSetConversionService.changes.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductSetConversionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) _load();
  }

  @override
  void dispose() {
    ProductSetConversionService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _loading = _preview == null;
      _failed = false;
    });
    try {
      final preview = await _service.preview(productId: widget.productId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    const tabular = [FontFeature.tabularFigures()];
    final eyebrow = base.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.9,
      color: roles.faintForeground,
      fontFeatures: tabular,
    );
    final big = base.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.w800,
      color: scheme.onSurface,
      fontFeatures: tabular,
    );
    final strong = base.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w800,
      color: scheme.onSurface,
    );
    final faint = base.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
      fontFeatures: tabular,
    );

    final preview = _preview;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (preview == null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              _failed ? 'No se pudo leer el juego de esta ficha.' : '',
              style: faint,
            ),
          ),
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        ],
      );
    }

    final product = preview.product;
    final same = preview.sameSet;
    final blocker = preview.blocker;

    Widget statusChip(String text, Color dot, Color background, Color ink) {
      return Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Text(text.toUpperCase(),
                style: eyebrow.copyWith(color: ink, letterSpacing: 0.6)),
          ],
        ),
      );
    }

    final stockFacts = Wrap(
      spacing: 22,
      runSpacing: 8,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('EN BODEGA', style: eyebrow),
            const SizedBox(height: 2),
            Text('${product.stock} un.', style: big),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('VALOR', style: eyebrow),
            const SizedBox(height: 2),
            Text(VbMoneyText.formatClp(preview.value), style: big),
          ],
        ),
      ],
    );

    if (same != null && blocker == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          statusChip('Ya existe el juego', roles.warning.accent,
              roles.warning.container, roles.warning.onContainer),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 460;
                final info = Row(
                  children: [
                    _Thumb(url: same.imageUrl, color: roles.hairline),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${same.name} · ${same.sku}',
                              style: strong,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '${same.fullSets} ${same.fullSets == 1 ? 'juego completo' : 'juegos completos'}',
                              if (same.pieces.isNotEmpty)
                                'piezas ${same.pieces.map((p) => p.sku).join(' y ')}',
                            ].join(' · '),
                            style: faint,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final join = FilledButton(
                  key: ProductSetConversionPanel.joinKey,
                  onPressed: () => widget.onConvert(setId: same.id),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(product.stock == 0
                      ? 'Unir al juego'
                      : 'Unir con ${product.stock} un.'),
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [info, const SizedBox(height: 12), join],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: 12),
                    join,
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            key: ProductSetConversionPanel.buildOtherKey,
            onPressed: () => widget.onConvert(),
            child: const Text('Armar otro juego en esta ficha'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        statusChip('No es juego', roles.neutral.accent, roles.neutral.container,
            roles.neutral.onContainer),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final convert = OutlinedButton.icon(
              key: ProductSetConversionPanel.convertKey,
              onPressed: blocker == null ? () => widget.onConvert() : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Convertir en juego'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            );
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [stockFacts, const SizedBox(height: 12), convert],
              );
            }
            return Row(
              children: [
                Expanded(child: stockFacts),
                const SizedBox(width: 12),
                convert,
              ],
            );
          },
        ),
        if (blocker != null) ...[
          const SizedBox(height: 10),
          Text(blocker, style: faint.copyWith(color: roles.danger.onContainer)),
        ],
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.color});

  final String? url;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final value = (url ?? '').trim();
    final fallback = Icon(Icons.image_not_supported_outlined,
        size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        // Las fotos del catálogo vienen sobre blanco.
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color),
      ),
      clipBehavior: Clip.antiAlias,
      child: value.isEmpty
          ? fallback
          : Image.network(value,
              fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback),
    );
  }
}
