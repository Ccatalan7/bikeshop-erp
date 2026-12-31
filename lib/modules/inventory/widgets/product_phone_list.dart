import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_more_menu.dart';

/// Un producto en el celular: qué es, cuánto vale y cuántos quedan. Tocarlo lo
/// abre; lo demás va en «⋯».
class ProductPhoneRow extends StatelessWidget {
  const ProductPhoneRow({
    super.key,
    required this.name,
    required this.photo,
    required this.price,
    required this.onOpen,
    required this.more,
    this.about = '',
    this.stock,
    this.stockInk,
    this.cost,
    this.isActive = true,
  });

  final String name;
  final Widget photo;
  final String price;
  final VoidCallback onOpen;
  final List<VbMoreAction> more;

  /// Código, marca y categoría.
  final String about;

  /// `null`: no lleva stock.
  final String? stock;
  final Color? stockInk;
  final String? cost;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall
        ?.copyWith(fontSize: 13, color: scheme.onSurfaceVariant);
    return Material(
      color: scheme.surface,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          decoration: BoxDecoration(
            border: Border(
                bottom:
                    BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox.square(dimension: 52, child: photo),
            const SizedBox(width: 12),
            Expanded(
              child: Column(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: isActive
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant),
                        ),
                        if (about.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(about,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: quiet),
                        ],
                      ],
                    ),
                  ),
                  VbMoreMenu(actions: more, tooltip: 'Más de $name'),
                ]),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(price,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                          if (stock case final stock?)
                            Text(stock,
                                style: quiet?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: stockInk)),
                          if (!isActive) Text('Inactivo', style: quiet),
                        ],
                      ),
                    ),
                    if (cost case final cost?)
                      Text('Costo $cost', style: quiet),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Algo por revisar en la bodega, en una línea con los demás: qué es y cuántos.
/// En franjas, una debajo de la otra, el primer producto quedaba a media
/// pantalla (2026-12-30).
class ProductNoticeLink extends StatelessWidget {
  const ProductNoticeLink({
    super.key,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(fontSize: 13);
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12)),
      child: Text.rich(TextSpan(children: [
        TextSpan(
            text: '$label ',
            style: style?.copyWith(
                color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        TextSpan(
            text: '$count ›',
            style: style?.copyWith(
                color: scheme.primary, fontWeight: FontWeight.w800)),
      ])),
    );
  }
}
