import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// La letra de los botones del asistente. Un `TextStyle` suelto en
/// `styleFrom` pierde la fuente del tema: se parte de la de los botones.
TextStyle? aiButtonText(BuildContext context, double size, FontWeight weight) =>
    Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(fontSize: size, fontWeight: weight, letterSpacing: 0);

/// El botón al final de un renglón: el paso que sigue, en «Hoy» y en las
/// tarjetas del chat.
///
/// En una lista lleva [width]: todos miden lo mismo y terminan en la misma
/// línea, diga lo que diga cada uno (dueño, 2026-12-16).
class AIRowButton extends StatelessWidget {
  const AIRowButton({
    super.key,
    required this.label,
    required this.busy,
    required this.touch,
    required this.semanticLabel,
    required this.onPressed,
    this.width,
    this.wrapLabel = false,
    this.background,
    this.foreground,
  });

  /// El ancho de la columna de botones de una lista.
  static const double columnWidth = 106;

  /// El relleno: se ve también sobre la fila con el mouse encima.
  static Color fillOf(ColorScheme scheme) => Color.lerp(
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
        0.6,
      )!;

  final String label;
  final bool busy;
  final bool touch;
  final String semanticLabel;

  /// Nulo mientras no se puede usar.
  final VoidCallback? onPressed;
  final double? width;

  /// Permite leer una referencia de documento completa en la misma columna.
  final bool wrapLabel;

  /// Sobre una superficie que no es la de la página.
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = foreground ?? scheme.onSurface;
    final fill = background ?? fillOf(scheme);
    final action = busy ? null : onPressed;
    // Con letra grande crece la columna entera, no un botón.
    final column = width == null
        ? null
        : MediaQuery.textScalerOf(context).scale(width!).clamp(width!, 168.0);
    final body = AIButtonBody(
        label: label, busy: busy, color: ink, wrapLabel: wrapLabel);
    return Semantics(
      container: true,
      button: true,
      enabled: action != null,
      label: semanticLabel,
      onTap: action,
      excludeSemantics: true,
      child: FilledButton(
        onPressed: action,
        style: FilledButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: ink,
          disabledBackgroundColor: fill,
          disabledForegroundColor: ink,
          elevation: 0,
          shadowColor: Colors.transparent,
          // Las medidas son las de aquí: la densidad del escritorio les quita 8.
          visualDensity: VisualDensity.standard,
          minimumSize: Size(column ?? 0, touch ? 40 : 30),
          maximumSize: column == null ? null : Size(column, double.infinity),
          // Con el dedo, 48 de alto aunque se vea más bajo.
          tapTargetSize: touch
              ? MaterialTapTargetSize.padded
              : MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(
            horizontal: column != null
                ? 6
                : touch
                    ? 16
                    : 13,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(touch ? 11 : 10),
          ),
          textStyle: aiButtonText(context, touch ? 13.5 : 13, FontWeight.w600),
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(
                    color: VinabikeThemeRoles.of(context).focusRing,
                    width: 2,
                  )
                : null,
          ),
        ),
        child: column == null || wrapLabel
            ? body
            : FittedBox(fit: BoxFit.scaleDown, child: body),
      ),
    );
  }
}

/// El texto se queda en su sitio mientras corre: la fila no salta.
class AIButtonBody extends StatelessWidget {
  const AIButtonBody({
    super.key,
    required this.label,
    required this.busy,
    required this.color,
    this.wrapLabel = false,
  });

  final String label;
  final bool busy;
  final Color color;
  final bool wrapLabel;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: busy ? 0 : 1,
          child: Text(label,
              textAlign: wrapLabel ? TextAlign.center : null,
              maxLines: wrapLabel ? null : 1),
        ),
        if (busy)
          SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
      ],
    );
  }
}

/// Una acción menor, como texto.
class AILink extends StatelessWidget {
  const AILink({
    super.key,
    required this.label,
    required this.touch,
    required this.onPressed,
    this.color,
  });

  /// Cuánto aire trae a los lados: quien lo alinea con un texto lo descuenta.
  static const double padding = 8;

  final String label;
  final bool touch;
  final VoidCallback? onPressed;

  /// Sobre una superficie que no es la de la página.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: Size(0, touch ? 48 : 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: padding),
        textStyle: aiButtonText(context, 13, FontWeight.w600),
      ),
      child: Text(label),
    );
  }
}
