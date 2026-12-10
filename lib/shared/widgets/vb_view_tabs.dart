import 'package:flutter/material.dart';

import 'vb_segmented.dart' show VbDensity;

/// Una vista de una lista, con su conteo.
@immutable
class VbViewTab<T> {
  const VbViewTab({required this.value, required this.label, this.count});

  final T value;
  final String label;

  /// Cuántas cosas hay en la vista. Nulo, o cero, no se muestra.
  final int? count;
}

/// Cómo se marca la vista elegida.
enum VbViewTabsStyle {
  /// Subrayada, en la línea del encabezado.
  underline,

  /// Con un fondo neutro y más chica: el filtro de una lista que ya está
  /// dentro de una pestaña subrayada (el panel del Asistente IA). Dos filas
  /// subrayadas seguidas se leen como las mismas pestañas.
  filter,
}

/// Las vistas de una lista en la línea del encabezado: texto con su conteo y
/// la elegida subrayada, sin cápsulas ni fondos.
///
/// Nació en el encabezado de Correo (2026-11-06, «Para hoy 7 · Esperando 4»)
/// y pasó acá cuando Marcas lo necesitó (2026-11-15): un conteo vive junto a su
/// pestaña, no en un bloque de cifras sobre la lista (lo pidió el dueño,
/// 2026-11-06).
class VbViewTabs<T> extends StatelessWidget {
  const VbViewTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    this.style = VbViewTabsStyle.underline,
    this.spacing,
  });

  final List<VbViewTab<T>> tabs;
  final T value;
  final ValueChanged<T> onChanged;
  final VbViewTabsStyle style;

  /// Entre una vista y otra; sin él, el de su [style].
  final double? spacing;

  @visibleForTesting
  static Key tabKey(Object? value) => Key('vb-view-tab-$value');

  @override
  Widget build(BuildContext context) {
    final gap = spacing ?? (style == VbViewTabsStyle.filter ? 2.0 : 22.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < tabs.length; index++) ...[
          if (index > 0) SizedBox(width: gap),
          _VbViewTab<T>(
            tab: tabs[index],
            style: style,
            selected: tabs[index].value == value,
            onTap: () => onChanged(tabs[index].value),
          ),
        ],
      ],
    );
  }
}

class _VbViewTab<T> extends StatelessWidget {
  const _VbViewTab({
    required this.tab,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final VbViewTab<T> tab;
  final VbViewTabsStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    final count = tab.count;
    final filter = style == VbViewTabsStyle.filter;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          tab.label,
          style: TextStyle(
            fontSize: filter ? 12.5 : 14,
            fontWeight: selected
                ? FontWeight.w600
                : filter
                    ? FontWeight.w500
                    : FontWeight.w400,
            color: color,
          ),
        ),
        if (count != null && count > 0) ...[
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: filter ? 12.5 : 12,
              fontWeight: FontWeight.w600,
              color: filter ? scheme.onSurfaceVariant : color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: VbViewTabs.tabKey(tab.value),
        onTap: onTap,
        borderRadius: filter ? BorderRadius.circular(8) : null,
        child: filter
            ? _filterBody(context, content)
            : Container(
                padding: const EdgeInsets.fromLTRB(2, 15, 2, 13),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected ? scheme.onSurface : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: content,
              ),
      ),
    );
  }

  /// Se pinta de 28 (36 en pantalla táctil) y ahí se toca a 48.
  Widget _filterBody(BuildContext context, Widget content) {
    final scheme = Theme.of(context).colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final painted = touch ? 36.0 : 28.0;
    return SizedBox(
      height: touch ? VbDensity.touch.controlHeight : painted,
      child: Center(
        widthFactor: 1,
        child: Container(
          height: painted,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: selected ? scheme.surfaceContainerHighest : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(widthFactor: 1, child: content),
        ),
      ),
    );
  }
}
