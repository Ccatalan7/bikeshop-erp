import 'package:flutter/material.dart';

import '../services/bike_model_link.dart';

/// Con qué versión de fábrica coincide la bici: «Gen 3 · 2026». La que prueba la
/// foto viene marcada; las demás se eligen, y la marcada se suelta. Si el catálogo
/// no conoce ninguna, no ocupa lugar.
class BikeModelVersions extends StatelessWidget {
  const BikeModelVersions({
    super.key,
    required this.link,
    this.enabled = true,
    this.padding = const EdgeInsets.only(top: 4, bottom: 12),
  });

  final BikeModelLink link;
  final bool enabled;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: link,
        builder: (context, _) {
          link.look();
          final versions = link.versions;
          if (versions.isEmpty) return const SizedBox.shrink();
          final theme = Theme.of(context);
          return Padding(
            key: const ValueKey('bike-model-versions'),
            padding: padding,
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text('Versión de fábrica',
                      style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                ),
                for (final version in versions)
                  FilterChip(
                    label: Text(link.label(version)),
                    selected: version.id == link.id,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: enabled
                        ? (on) => link.choose(on ? version : null)
                        : null,
                  ),
              ],
            ),
          );
        },
      );
}
