import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// La superficie del Asistente IA: las partes de «Hoy», los ajustes y lo que
/// trae una respuesta van sobre el fondo del panel con este mismo recuadro.
class AISurface extends StatelessWidget {
  const AISurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  /// El margen de los lados: todo parte y termina en la misma línea.
  static const double inset = 16;

  /// Varias filas, una debajo de la otra.
  AISurface.rows({super.key, required List<Widget> children})
      : child = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
        padding = EdgeInsets.zero;

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.brightness == Brightness.dark
              ? VinabikeThemeRoles.maybeOf(context)?.hairline ??
                  scheme.outlineVariant
              : scheme.outlineVariant,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// La línea entre dos filas de una superficie.
class AISurfaceRule extends StatelessWidget {
  /// De borde a borde: separa cosas distintas.
  const AISurfaceRule({super.key}) : indent = null;

  /// Dentro del margen, desde [indent]: separa partes de lo mismo.
  const AISurfaceRule.inner({super.key, double this.indent = 0});

  final double? indent;

  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: switch (indent) {
          final indent? => EdgeInsets.only(
              left: AISurface.inset + indent,
              right: AISurface.inset,
            ),
          null => null,
        },
        color: VinabikeThemeRoles.of(context).hairline,
      );
}

/// El nombre de una superficie, arriba de ella, y a la derecha su cuenta.
class AISurfaceTitle extends StatelessWidget {
  const AISurfaceTitle({super.key, required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          if (trailing case final text?)
            Text(
              text,
              style: TextStyle(
                fontSize: 12.8,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}
