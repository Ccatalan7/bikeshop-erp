import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../../widgets/vb_money_text.dart';

/// Las piezas comunes del Inicio: la tarjeta, la etiqueta, la cifra, la
/// muestra de color y el formato de la plata. El aspecto sale del lienzo que
/// aprobó el dueño el 2026-12-18; los colores, de los roles del tema.

/// «$1.304.931», «−$757».
String homeMoney(num amount) => VbMoneyText.formatClp(amount);

/// «+$41.020», «−$757», «$0».
String homeSigned(num amount) =>
    amount.round() > 0 ? '+${homeMoney(amount)}' : homeMoney(amount);

/// «41,4 %».
String homePercent(double share, {int decimals = 1}) {
  if (share.isNaN || share.isInfinite) return '—';
  final text = (share * 100).toStringAsFixed(decimals).replaceAll('.', ',');
  return '$text %';
}

/// Un número con coma decimal: «0,77», «3,6».
String homeDecimal(double value, {int decimals = 1}) =>
    value.toStringAsFixed(decimals).replaceAll('.', ',');

/// Las cifras del eje: «$3 M», «$2,25 M», «$750k», «$0».
String homeAxisMoney(double value) {
  if (value == 0) return r'$0';
  if (value >= 1e6) return '\$${_trim(value / 1e6)} M';
  if (value >= 1000) return '\$${_trim(value / 1000)}k';
  return homeMoney(value);
}

String _trim(double value) {
  final fixed = value.toStringAsFixed(2);
  final trimmed = fixed.contains('.')
      ? fixed.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : fixed;
  return trimmed.replaceAll('.', ',');
}

/// El techo redondo del eje para [max]: 1; 1,2; 1,6; 2; 2,4; 3; 4; 5; 6; 8 o
/// 10 veces una potencia de diez.
double homeNiceTop(double max) {
  final value = math.max(1000.0, max);
  final order = math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
  const steps = [1.0, 1.2, 1.6, 2.0, 2.4, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0];
  for (final step in steps) {
    if (step * order >= value) return step * order;
  }
  return 10 * order;
}

const homeTabular = [FontFeature.tabularFigures()];

/// La superficie de un bloque del Inicio: plana, con su borde fino. Las
/// medidas salen del lienzo de Claude que el dueño prefirió por orden
/// (2026-12-18); los colores, del tema.
class HomeCard extends StatelessWidget {
  const HomeCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 14),
    this.semanticsLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dark = roles.brightness == Brightness.dark;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dark ? roles.hairline : scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (semanticsLabel == null) return card;
    return Semantics(container: true, label: semanticsLabel, child: card);
  }
}

/// El título de un bloque, su bajada en gris y lo suyo a la derecha, arriba.
class HomeCardHead extends StatelessWidget {
  const HomeCardHead({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final heading = Semantics(
      header: true,
      container: true,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          fontSize: 16,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: compact ? 48 : 32),
      child: Row(
        crossAxisAlignment:
            subtitle == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Expanded(
            child: subtitle == null
                ? heading
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      heading,
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: roles.faintForeground,
                          fontFeatures: homeTabular,
                        ),
                      ),
                    ],
                  ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

/// Un enlace corto del acento: «Ver ›», «Ver detalle ›».
class HomeLink extends StatelessWidget {
  const HomeLink({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              widthFactor: 1,
              child: Text(
                '$label ›',
                maxLines: 1,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dos o tres opciones juntas en una cápsula gris; la elegida, en blanco.
class HomeSegmented<T> extends StatelessWidget {
  const HomeSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
    this.touch = false,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelect;

  /// Para el dedo: la cápsula crece un poco y cada opción se toca en 48 px.
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final capsule = BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: scheme.outlineVariant),
    );
    final options = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in this.options.entries)
          Semantics(
            button: true,
            selected: entry.key == selected,
            label: entry.value,
            excludeSemantics: true,
            onTap: () => onSelect(entry.key),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: touch ? () => onSelect(entry.key) : null,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: touch ? 7 : 0),
                child: Material(
                  color: entry.key == selected
                      ? scheme.surface
                      : Colors.transparent,
                  elevation: entry.key == selected ? 0.6 : 0,
                  shadowColor: roles.shadow,
                  borderRadius: BorderRadius.circular(7),
                  child: InkWell(
                    onTap: () => onSelect(entry.key),
                    borderRadius: BorderRadius.circular(7),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: touch ? 34 : 28,
                        minWidth: touch ? 48 : 0,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            entry.value,
                            maxLines: 1,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: entry.key == selected
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (!touch) {
      return DecoratedBox(
        decoration: capsule,
        child: Padding(padding: const EdgeInsets.all(3), child: options),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          top: 4,
          bottom: 4,
          child: DecoratedBox(decoration: capsule),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: options,
        ),
      ],
    );
  }
}

/// Una etiqueta corta del color del acento: «6 en el taller», «Semana en
/// curso».
class HomeTag extends StatelessWidget {
  const HomeTag(this.text, {super.key, this.flat = false});

  final String text;

  /// Gris, para un estado sin acento («Sin registro»).
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: flat ? scheme.surfaceContainerHigh : roles.selectionContainer,
        borderRadius: BorderRadius.circular(8),
        border: flat ? null : Border.all(color: roles.accentBorder, width: 0.8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          text,
          maxLines: 1,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: flat ? scheme.onSurfaceVariant : scheme.primary,
            fontFeatures: homeTabular,
          ),
        ),
      ),
    );
  }
}

/// La muestra de color de una serie o una categoría. Ventas va en círculo y
/// gastos en cuadrado: se distinguen también sin color.
class HomeSwatch extends StatelessWidget {
  const HomeSwatch({
    super.key,
    required this.color,
    this.round = false,
    this.size = 10,
  });

  final Color color;
  final bool round;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: round ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: round ? null : BorderRadius.circular(size * 0.2),
        ),
      ),
    );
  }
}

/// Una cifra con su nombre encima.
class HomeFigure extends StatelessWidget {
  const HomeFigure({
    super.key,
    required this.label,
    required this.value,
    this.swatch,
    this.valueColor,
    this.caption,
    this.valueSize = 26,
  });

  final String label;
  final String value;
  final Widget? swatch;
  final Color? valueColor;
  final String? caption;
  final double valueSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (swatch != null) ...[swatch!, const SizedBox(width: 7)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: valueSize,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                height: 1.15,
                color: valueColor ?? scheme.onSurface,
                fontFeatures: homeTabular,
              ),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 3),
            Text(
              caption!,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: VinabikeThemeRoles.of(context).faintForeground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una fila de nombre y cifra, con una línea fina debajo.
class HomeDataRow extends StatelessWidget {
  const HomeDataRow({
    super.key,
    required this.label,
    required this.value,
    this.prominent = false,
    this.valueColor,
    this.last = false,
  });

  final Widget label;
  final Widget value;
  final bool prominent;
  final Color? valueColor;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Container(
        constraints: BoxConstraints(minHeight: prominent ? 46 : 40),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: roles.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: prominent ? 15 : 13.4,
                  fontWeight: prominent ? FontWeight.w600 : FontWeight.w500,
                  color: prominent ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
                child: label,
              ),
            ),
            const SizedBox(width: 10),
            DefaultTextStyle.merge(
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: prominent ? 16 : 13.4,
                fontWeight: FontWeight.w700,
                color: valueColor ?? scheme.onSurface,
                fontFeatures: homeTabular,
              ),
              child: value,
            ),
          ],
        ),
      ),
    );
  }
}

/// Una barra horizontal de proporción sobre su riel.
class HomeTrack extends StatelessWidget {
  const HomeTrack({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 11,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(color: scheme.surfaceContainerHigh),
              ),
              FractionallySizedBox(
                widthFactor: fraction.isNaN ? 0 : fraction.clamp(0.0, 1.0),
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Las rayas de lo que sigue en curso (el mes, la semana, el tramo de hoy).
class HomeHatchPainter extends CustomPainter {
  const HomeHatchPainter({this.color = const Color(0x4AFFFFFF)});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (double x = -size.height; x < size.width + size.height; x += 6) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HomeHatchPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Una barra de plata con su degradé: el tono hondo donde nace.
class HomeBar extends StatelessWidget {
  const HomeBar({
    super.key,
    required this.top,
    required this.deep,
    required this.running,
    required this.radius,
    this.grows = Axis.vertical,
    this.downward = false,
  });

  final Color top;
  final Color deep;
  final bool running;
  final BorderRadius radius;
  final Axis grows;

  /// Crece hacia abajo (los gastos del gráfico espejado).
  final bool downward;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: downward ? Alignment.bottomCenter : Alignment.topCenter,
            end: downward ? Alignment.topCenter : Alignment.bottomCenter,
            colors: [top, deep],
          ),
        ),
        child: running
            ? const CustomPaint(painter: HomeHatchPainter())
            : const SizedBox.expand(),
      ),
    );
  }
}
