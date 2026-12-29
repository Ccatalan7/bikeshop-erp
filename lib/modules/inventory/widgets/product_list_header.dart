import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;

/// Una cosa de «⋯».
class ProductListAction {
  const ProductListAction(this.label, this.onTap,
      {this.icon, this.isOn, this.startsGroup = false});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// `null`: hace algo. Con valor, está encendida o apagada y lo dice.
  final bool? isOn;
  final bool startsGroup;
}

/// El encabezado de Productos y de Servicios en el computador (dueño,
/// 2026-12-29: «que esté a la vista lo que precisamente tiene que estar»): qué
/// es, buscar, filtrar y crear uno. Antes había diecisiete cosas para apretar
/// antes del primer producto; las que se usan a veces van en «⋯».
///
/// Con un panel abierto al lado va en dos líneas; nada se corta.
class ProductListHeader extends StatelessWidget {
  const ProductListHeader({
    super.key,
    required this.title,
    required this.count,
    required this.search,
    required this.filters,
    required this.showsFilters,
    required this.onFilters,
    required this.newLabel,
    required this.onNew,
    required this.more,
  });

  final String title;

  /// «1.734 · $4.577.154 en bodega».
  final String count;
  final Widget search;

  /// Cuántos filtros están puestos.
  final int filters;
  final bool showsFilters;

  /// `null`: hay filtros puestos, y su línea no se esconde.
  final VoidCallback? onFilters;
  final String newLabel;
  final VoidCallback onNew;
  final List<ProductListAction> more;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800)),
        if (count.isNotEmpty)
          Text(count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final filter = VbButton(
      key: const ValueKey('product-list-filters'),
      label: filters == 0 ? 'Filtros' : 'Filtros · $filters',
      variant: VbButtonVariant.secondary,
      density: VbDensity.comfortable,
      trailingIcon:
          showsFilters ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
      onPressed: onFilters,
    );
    final create = VbButton(
      key: const ValueKey('product-list-new'),
      label: newLabel,
      icon: Icons.add,
      density: VbDensity.comfortable,
      onPressed: onNew,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 760) {
          return Column(children: [
            Row(children: [Expanded(child: name), create, _more(context)]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: search),
              const SizedBox(width: 10),
              filter,
              const SizedBox(width: 8),
            ]),
          ]);
        }
        return Row(children: [
          ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .32),
              child: name),
          const SizedBox(width: 24),
          Expanded(child: search),
          const SizedBox(width: 10),
          filter,
          const SizedBox(width: 10),
          create,
          const SizedBox(width: 2),
          _more(context),
        ]);
      }),
    );
  }

  Widget _more(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (more.isEmpty) return const SizedBox(width: 8);
    return PopupMenuButton<ProductListAction>(
      key: const ValueKey('product-list-more'),
      tooltip: 'Más opciones',
      icon: const Icon(Icons.more_horiz),
      position: PopupMenuPosition.under,
      onSelected: (action) => action.onTap(),
      itemBuilder: (context) => [
        for (final action in more) ...[
          if (action.startsGroup) const PopupMenuDivider(height: 9),
          PopupMenuItem(
            value: action,
            child: Row(children: [
              SizedBox(
                width: 30,
                child: switch (action.isOn) {
                  true => Icon(Icons.check, size: 20, color: scheme.primary),
                  false => null,
                  null =>
                    Icon(action.icon, size: 20, color: scheme.onSurfaceVariant),
                },
              ),
              Expanded(
                  child: Text(action.label, style: theme.textTheme.bodyMedium)),
            ]),
          ),
        ],
      ],
    );
  }
}
