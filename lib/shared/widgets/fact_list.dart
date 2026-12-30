import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../themes/vinabike_theme_roles.dart';

/// Un dato de una ventana que pregunta: su nombre y cómo queda.
class Fact {
  const Fact(this.name, this.value,
      {this.isDetail = false, this.isWarning = false});

  final String name;
  final String value;

  /// De qué está hecho el de arriba.
  final bool isDetail;
  final bool isWarning;
}

/// Qué pasa si se acepta, dato por dato, y abajo por qué no se pudo.
class FactList extends StatelessWidget {
  const FactList(this.facts, {super.key, this.refused});

  final List<Fact> facts;
  final String? refused;

  static const double _width = 420;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final text = Theme.of(context).textTheme.bodyMedium;
    final quiet =
        text?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final strong = text?.copyWith(fontWeight: FontWeight.w600);
    // En un teléfono con letra grande no caben el nombre y su dato: cada uno baja de
    // línea en su lado. Sin `LayoutBuilder`: un diálogo le pregunta su ancho.
    final widest = min(_width, MediaQuery.sizeOf(context).width - 96) * .6;
    return SizedBox(
      width: _width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final fact in facts)
            Padding(
              padding: EdgeInsets.only(top: 8, left: fact.isDetail ? 12 : 0),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(fact.name, style: quiet)),
                const SizedBox(width: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widest),
                  child: Text(fact.value,
                      textAlign: TextAlign.end,
                      style: fact.isDetail
                          ? quiet
                          : fact.isWarning
                              ? strong?.copyWith(color: roles.warning.accent)
                              : strong),
                ),
              ]),
            ),
          if (refused case final refused?) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: Text(refused,
                  style: text?.copyWith(color: roles.danger.accent)),
            ),
          ],
        ],
      ),
    );
  }
}
