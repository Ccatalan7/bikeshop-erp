import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Con la letra del tema: la de un botón no se hereda sola.
TextStyle _words(BuildContext context, double size, FontWeight weight) =>
    (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
        .copyWith(fontSize: size, letterSpacing: 0, fontWeight: weight);

/// El botón que resuelve la pantalla: todo el ancho, para leerlo de pie frente al mesón.
class ShopButton extends StatelessWidget {
  const ShopButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.quiet = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Gris: no es lo que se hace casi siempre.
  final bool quiet, busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        backgroundColor: quiet ? scheme.surfaceContainerHigh : scheme.primary,
        foregroundColor: quiet ? scheme.onSurface : scheme.onPrimary,
        disabledBackgroundColor:
            busy ? scheme.primary : scheme.surfaceContainerHigh,
        disabledForegroundColor:
            busy ? scheme.onPrimary : roles.disabledForeground,
        textStyle: _words(context, 17, FontWeight.w700),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy) ...[
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2.4, color: scheme.onPrimary),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}

/// Un botón gris del ancho de su fila: el mismo en toda la columna.
class ShopQuietButton extends StatelessWidget {
  const ShopQuietButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.main = false,
    this.width,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool main, busy;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          backgroundColor: main ? scheme.primary : scheme.surfaceContainerHigh,
          foregroundColor: main ? scheme.onPrimary : scheme.onSurface,
          textStyle: _words(context, 14.5, FontWeight.w700),
        ),
        child: busy
            ? const SizedBox.square(
                dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(label, maxLines: 1, softWrap: false),
      ),
    );
  }
}

/// Lo que se hace de vez en cuando: sólo su nombre.
class ShopLink extends StatelessWidget {
  const ShopLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          foregroundColor:
              color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          textStyle: _words(context, 15, FontWeight.w600),
        ),
        child: Text(label),
      );
}
