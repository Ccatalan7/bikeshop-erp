import 'package:flutter/material.dart';

import '../models/bikeshop_models.dart';
import '../services/bike_type_review.dart';

/// Qué dibujo le toca: lo dicen el tipo y el aro. Una aro 20 es de niño aunque
/// diga «MTB hardtail» (dueño, 2026-12-21: «siluetas como si fueran bicicletas
/// grandes»), y una rueda suelta no es una bici.
String bikeSilhouetteFamily(BikeType? type,
    {String? wheelSize, BikeObject? object}) {
  switch (object) {
    case BikeObject.wheel:
      return 'wheel';
    case BikeObject.wheelchair:
      return 'wheelchair';
    case BikeObject.scooter:
      return 'scooter';
    case null:
  }
  final small = smallBikeWheel(wheelSize);
  final own = switch (type) {
    BikeType.bmx => 'bmx',
    BikeType.folding => 'folding',
    BikeType.electric => 'electric',
    // Una de paseo aro 24 se dibuja casi igual a la adulta; una aro 20, no.
    BikeType.cruiser when small == null || small > 20 => 'cruiser',
    BikeType.paseo when small == null || small > 20 => 'city',
    BikeType.fixie => 'fixie',
    _ => null,
  };
  if (own != null) return own;
  if (small != null) {
    if (small > 20) return 'youth_mtb';
    return small > 16 ? 'youth' : 'child';
  }
  return switch (type) {
    BikeType.mountainHardtail => 'hardtail',
    BikeType.mountain => 'mtb',
    BikeType.road => 'road',
    BikeType.gravel => 'gravel',
    BikeType.hybrid => 'hybrid',
    BikeType.child => 'child',
    _ => 'neutral',
  };
}

/// Local, theme-tinted profile for unknown models and failed downloads.
class BikeSilhouette extends StatelessWidget {
  const BikeSilhouette(
      {super.key,
      required this.bikeType,
      this.wheelSize,
      this.object,
      this.colorText,
      this.semanticLabel});
  final BikeType? bikeType;
  final String? wheelSize;
  final BikeObject? object;
  final String? colorText;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final family =
        bikeSilhouetteFamily(bikeType, wheelSize: wheelSize, object: object);
    final color = colorText?.trim().toLowerCase();
    final label = semanticLabel == null || color == null || color.isEmpty
        ? semanticLabel
        : '$semanticLabel · Color registrado $color';
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Image.asset(
        'assets/images/bike_profile_$family.webp',
        fit: BoxFit.contain,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        excludeFromSemantics: label == null,
        semanticLabel: label,
      ),
    );
  }
}

/// A system number marks a region, never a component inferred from an image.
class BikeSystemMarkers extends StatelessWidget {
  const BikeSystemMarkers(
      {super.key, required this.markers, required this.child});
  final List<BikeSilhouetteMarker> markers;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (markers.isEmpty) return child;
    final scheme = Theme.of(context).colorScheme;
    return Stack(fit: StackFit.expand, children: [
      child,
      for (final marker in markers)
        Align(
          alignment: switch (marker.anchor) {
            BikeSilhouetteAnchor.frame => const Alignment(.04, -.55),
            BikeSilhouetteAnchor.drivetrain => const Alignment(-.76, .18),
            BikeSilhouetteAnchor.bottomBracket => const Alignment(-.15, .48),
            BikeSilhouetteAnchor.brakes => const Alignment(.64, -.18),
            BikeSilhouetteAnchor.wheels => const Alignment(.82, .56),
            BikeSilhouetteAnchor.cockpit => const Alignment(.46, -.94),
          },
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary,
                border: Border.all(color: scheme.surface, width: 2)),
            child: Text(marker.label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimary)),
          ),
        ),
    ]);
  }
}

/// Un número sobre un sistema del dibujo.
class BikeSilhouetteMarker {
  const BikeSilhouetteMarker({required this.anchor, required this.label});

  final BikeSilhouetteAnchor anchor;
  final String label;
}

/// Dónde cae cada sistema en el dibujo de cualquier tipo de bici.
enum BikeSilhouetteAnchor {
  frame,
  drivetrain,
  bottomBracket,
  brakes,
  wheels,
  cockpit
}
