import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Las piezas de «Recibir» (flujo del trabajo, bloque 3): una sección con su
/// rótulo, los chips, las pestañas de «Deja» y el campo que se toca. Sin
/// estado ni datos: la pantalla es el modo de alta de
/// `mechanic_job_form_page.dart`.

/// Una sección de la ficha de recepción: el rótulo en versalitas arriba, una
/// línea fina que la separa de la anterior y su contenido.
class JobIntakeSection extends StatelessWidget {
  const JobIntakeSection({
    super.key,
    required this.label,
    required this.children,
    this.trailing,
    this.first = false,
  });

  final String label;
  final List<Widget> children;

  /// Lo que va a la derecha del rótulo: el total del presupuesto.
  final Widget? trailing;

  /// La primera sección no lleva la línea de arriba.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final rotulo = Text(
      label.toUpperCase(),
      style: jobIntakeLabelStyle(context),
    );
    return Container(
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: roles.hairline)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: trailing == null
                ? rotulo
                : Row(
                    children: [
                      Expanded(child: rotulo),
                      trailing!,
                    ],
                  ),
          ),
          for (final child in children) ...[
            const SizedBox(height: 10),
            child,
          ],
        ],
      ),
    );
  }
}

/// El rótulo de una sección: pequeño, grueso y espaciado.
TextStyle? jobIntakeLabelStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.labelSmall?.copyWith(
    fontSize: 11.5,
    fontWeight: FontWeight.w800,
    letterSpacing: 1.3,
    color: theme.colorScheme.onSurfaceVariant,
  );
}

/// Un chip que se elige: la bici del cliente, la fecha de entrega, el
/// componente, el estado del presupuesto. Elegido, va lleno con la tinta del
/// texto; si no, con borde. En pantalla táctil mide 48.
class JobIntakeChip extends StatelessWidget {
  const JobIntakeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.touch = false,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool touch;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final height = touch ? 48.0 : 38.0;
    final background = selected ? scheme.inverseSurface : scheme.surface;
    final foreground = selected
        ? scheme.onInverseSurface
        : onTap == null
            ? roles.disabledForeground
            : scheme.onSurface;
    final border = selected ? scheme.inverseSurface : scheme.outlineVariant;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: semanticLabel ?? label,
      // El nodo reemplaza al del InkWell: la acción va aquí para que un
      // lector de pantalla también pueda tocarlo.
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: StadiumBorder(side: BorderSide(color: border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las pestañas de «Deja»: Bicicleta, Componente, Sólo cotiza, Garantía. La
/// elegida va con el texto lleno y una raya abajo. Si no caben, se corren de
/// lado.
class JobIntakeTabs<T> extends StatelessWidget {
  const JobIntakeTabs({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    this.touch = false,
    this.keyOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T>? onSelected;
  final bool touch;
  final Key Function(T value)? keyOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: SizedBox(
        height: touch ? 48 : 44,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, value) in values.indexed) ...[
                if (index > 0) const SizedBox(width: 22),
                _tab(context, theme, scheme, value),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    T value,
  ) {
    final isSelected = value == selected;
    final label = labelOf(value);
    final onTap = onSelected == null ? null : () => onSelected!(value);
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: keyOf?.call(value),
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? scheme.onSurface : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: isSelected ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Un campo que se toca para elegir (el cliente) o que muestra un dato con
/// su acción. Mide 48 de alto, con borde fino.
class JobIntakeField extends StatelessWidget {
  const JobIntakeField({
    super.key,
    required this.child,
    this.onTap,
    this.error = false,
    this.semanticLabel,
    this.trailing,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool error;
  final String? semanticLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final border = error ? roles.danger.accent : scheme.outlineVariant;
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border, width: error ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Expanded(child: child),
                  if (trailing != null) ...[
                    const SizedBox(width: 10),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
