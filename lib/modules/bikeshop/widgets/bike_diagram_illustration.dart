import 'package:flutter/material.dart';

import '../models/bikeshop_models.dart';

enum BikeDiagramVariant {
  mountainFullSuspension,
  mountainHardtail,
  road,
  gravel,
  commuter,
  paseo,
  fixie,
  child,
  neutral,
  bmx,
  electric,
}

extension BikeDiagramVariantX on BikeDiagramVariant {
  String get displayName {
    switch (this) {
      case BikeDiagramVariant.mountainFullSuspension:
        return 'MTB doble suspensión';
      case BikeDiagramVariant.mountainHardtail:
        return 'MTB hardtail';
      case BikeDiagramVariant.road:
        return 'Ruta';
      case BikeDiagramVariant.gravel:
        return 'Gravel / all-road';
      case BikeDiagramVariant.commuter:
        return 'Commuter / touring';
      case BikeDiagramVariant.paseo:
        return 'Paseo / urbana';
      case BikeDiagramVariant.fixie:
        return 'Fixie / track';
      case BikeDiagramVariant.neutral:
        return 'Sin tipo específico';
      case BikeDiagramVariant.child:
        return 'Infantil';
      case BikeDiagramVariant.bmx:
        return 'BMX';
      case BikeDiagramVariant.electric:
        return 'Eléctrica';
    }
  }
}

class BikeDiagramPinPlacement {
  final Offset position;
  final bool labelRight;

  const BikeDiagramPinPlacement({
    required this.position,
    required this.labelRight,
  });
}

class _BikeDiagramAssetSpec {
  final String assetPath;
  final bool flipX;
  final EdgeInsets padding;

  const _BikeDiagramAssetSpec({
    required this.assetPath,
    this.flipX = false,
    this.padding = EdgeInsets.zero,
  });
}

BikeDiagramVariant resolveBikeDiagramVariant({
  required Bike? bike,
}) {
  switch (bike?.bikeType) {
    case BikeType.mountain:
      return BikeDiagramVariant.mountainFullSuspension;
    case BikeType.mountainHardtail:
      return BikeDiagramVariant.mountainHardtail;
    case BikeType.road:
      return BikeDiagramVariant.road;
    case BikeType.gravel:
      return BikeDiagramVariant.gravel;
    case BikeType.bmx:
      return BikeDiagramVariant.bmx;
    case BikeType.electric:
      return BikeDiagramVariant.electric;
    case BikeType.hybrid:
    case BikeType.folding:
    case BikeType.cruiser:
      return BikeDiagramVariant.commuter;
    case BikeType.paseo:
      return BikeDiagramVariant.paseo;
    case BikeType.child:
      return BikeDiagramVariant.child;
    case BikeType.fixie:
      return BikeDiagramVariant.fixie;
    case BikeType.other:
    case null:
      return BikeDiagramVariant.neutral;
  }
}

BikeDiagramPinPlacement? resolveBikeDiagramPinPlacement({
  required BikeDiagramVariant variant,
  required String systemKey,
}) {
  final placements = switch (variant) {
    BikeDiagramVariant.mountainFullSuspension => _fullSuspensionPlacements,
    BikeDiagramVariant.mountainHardtail => _hardtailPlacements,
    BikeDiagramVariant.road => _roadPlacements,
    BikeDiagramVariant.gravel => _roadPlacements,
    BikeDiagramVariant.fixie => _roadPlacements,
    BikeDiagramVariant.neutral ||
    BikeDiagramVariant.commuter =>
      _commuterPlacements,
    BikeDiagramVariant.paseo => _commuterPlacements,
    BikeDiagramVariant.electric => _commuterPlacements,
    BikeDiagramVariant.child || BikeDiagramVariant.bmx => _bmxPlacements,
  };
  return placements[systemKey];
}

const Map<BikeDiagramVariant, _BikeDiagramAssetSpec> _variantAssets = {
  BikeDiagramVariant.mountainFullSuspension: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/mtb_diagnostic_bg.png',
    padding: EdgeInsets.fromLTRB(12, 12, 12, 18),
  ),
  BikeDiagramVariant.mountainHardtail: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/hardtail_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.road: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/road_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.gravel: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/gravel_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.commuter: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/commuter_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.paseo: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/paseo_diagnostic_bg.png',
    flipX: true,
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.fixie: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/fixie_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.neutral: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/bike_profile_neutral.webp',
    padding: EdgeInsets.all(14),
  ),
  BikeDiagramVariant.child: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/bike_profile_child.webp',
    padding: EdgeInsets.all(14),
  ),
  BikeDiagramVariant.bmx: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/bmx_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
  BikeDiagramVariant.electric: _BikeDiagramAssetSpec(
    assetPath: 'assets/images/electric_diagnostic_bg.png',
    padding: EdgeInsets.all(20),
  ),
};

const Map<String, BikeDiagramPinPlacement> _fullSuspensionPlacements = {
  'cockpit': BikeDiagramPinPlacement(
    position: Offset(0.65, 0.22),
    labelRight: true,
  ),
  'suspension': BikeDiagramPinPlacement(
    position: Offset(0.72, 0.38),
    labelRight: true,
  ),
  'front_brake': BikeDiagramPinPlacement(
    position: Offset(0.81, 0.55),
    labelRight: true,
  ),
  'front_wheel': BikeDiagramPinPlacement(
    position: Offset(0.82, 0.80),
    labelRight: true,
  ),
  'wheels': BikeDiagramPinPlacement(
    position: Offset(0.73, 0.68),
    labelRight: true,
  ),
  'drivetrain': BikeDiagramPinPlacement(
    position: Offset(0.39, 0.56),
    labelRight: false,
  ),
  'bottom_bracket': BikeDiagramPinPlacement(
    position: Offset(0.56, 0.70),
    labelRight: true,
  ),
  'rear_wheel': BikeDiagramPinPlacement(
    position: Offset(0.18, 0.77),
    labelRight: false,
  ),
  'rear_brake': BikeDiagramPinPlacement(
    position: Offset(0.22, 0.62),
    labelRight: false,
  ),
};

const Map<String, BikeDiagramPinPlacement> _hardtailPlacements = {
  'cockpit': BikeDiagramPinPlacement(
    position: Offset(0.69, 0.25),
    labelRight: true,
  ),
  'suspension': BikeDiagramPinPlacement(
    position: Offset(0.65, 0.40),
    labelRight: true,
  ),
  'front_brake': BikeDiagramPinPlacement(
    position: Offset(0.79, 0.58),
    labelRight: true,
  ),
  'front_wheel': BikeDiagramPinPlacement(
    position: Offset(0.81, 0.81),
    labelRight: true,
  ),
  'wheels': BikeDiagramPinPlacement(
    position: Offset(0.71, 0.72),
    labelRight: true,
  ),
  'drivetrain': BikeDiagramPinPlacement(
    position: Offset(0.47, 0.57),
    labelRight: false,
  ),
  'bottom_bracket': BikeDiagramPinPlacement(
    position: Offset(0.57, 0.70),
    labelRight: true,
  ),
  'rear_wheel': BikeDiagramPinPlacement(
    position: Offset(0.18, 0.79),
    labelRight: false,
  ),
  'rear_brake': BikeDiagramPinPlacement(
    position: Offset(0.24, 0.63),
    labelRight: false,
  ),
};

const Map<String, BikeDiagramPinPlacement> _roadPlacements = {
  'cockpit': BikeDiagramPinPlacement(
    position: Offset(0.75, 0.25),
    labelRight: true,
  ),
  'suspension': BikeDiagramPinPlacement(
    position: Offset(0.70, 0.45),
    labelRight: true,
  ),
  'front_brake': BikeDiagramPinPlacement(
    position: Offset(0.80, 0.55),
    labelRight: true,
  ),
  'front_wheel': BikeDiagramPinPlacement(
    position: Offset(0.84, 0.81),
    labelRight: true,
  ),
  'wheels': BikeDiagramPinPlacement(
    position: Offset(0.80, 0.75),
    labelRight: true,
  ),
  'drivetrain': BikeDiagramPinPlacement(
    position: Offset(0.40, 0.70),
    labelRight: false,
  ),
  'bottom_bracket': BikeDiagramPinPlacement(
    position: Offset(0.52, 0.78),
    labelRight: true,
  ),
  'rear_wheel': BikeDiagramPinPlacement(
    position: Offset(0.16, 0.81),
    labelRight: false,
  ),
  'rear_brake': BikeDiagramPinPlacement(
    position: Offset(0.25, 0.65),
    labelRight: false,
  ),
};

const Map<String, BikeDiagramPinPlacement> _commuterPlacements = {
  'cockpit': BikeDiagramPinPlacement(
    position: Offset(0.75, 0.25),
    labelRight: true,
  ),
  'suspension': BikeDiagramPinPlacement(
    position: Offset(0.70, 0.45),
    labelRight: true,
  ),
  'front_brake': BikeDiagramPinPlacement(
    position: Offset(0.80, 0.60),
    labelRight: true,
  ),
  'front_wheel': BikeDiagramPinPlacement(
    position: Offset(0.84, 0.82),
    labelRight: true,
  ),
  'wheels': BikeDiagramPinPlacement(
    position: Offset(0.80, 0.75),
    labelRight: true,
  ),
  'drivetrain': BikeDiagramPinPlacement(
    position: Offset(0.40, 0.70),
    labelRight: false,
  ),
  'bottom_bracket': BikeDiagramPinPlacement(
    position: Offset(0.52, 0.79),
    labelRight: true,
  ),
  'rear_wheel': BikeDiagramPinPlacement(
    position: Offset(0.18, 0.82),
    labelRight: false,
  ),
  'rear_brake': BikeDiagramPinPlacement(
    position: Offset(0.25, 0.65),
    labelRight: false,
  ),
};

const Map<String, BikeDiagramPinPlacement> _bmxPlacements = {
  'cockpit': BikeDiagramPinPlacement(
    position: Offset(0.70, 0.25),
    labelRight: true,
  ),
  'suspension': BikeDiagramPinPlacement(
    position: Offset(0.65, 0.45),
    labelRight: true,
  ),
  'front_brake': BikeDiagramPinPlacement(
    position: Offset(0.80, 0.60),
    labelRight: true,
  ),
  'front_wheel': BikeDiagramPinPlacement(
    position: Offset(0.81, 0.79),
    labelRight: true,
  ),
  'wheels': BikeDiagramPinPlacement(
    position: Offset(0.75, 0.75),
    labelRight: true,
  ),
  'drivetrain': BikeDiagramPinPlacement(
    position: Offset(0.45, 0.70),
    labelRight: false,
  ),
  'bottom_bracket': BikeDiagramPinPlacement(
    position: Offset(0.54, 0.77),
    labelRight: true,
  ),
  'rear_wheel': BikeDiagramPinPlacement(
    position: Offset(0.18, 0.79),
    labelRight: false,
  ),
  'rear_brake': BikeDiagramPinPlacement(
    position: Offset(0.25, 0.60),
    labelRight: false,
  ),
};

class BikeDiagramIllustration extends StatelessWidget {
  final BikeDiagramVariant variant;

  const BikeDiagramIllustration({
    super.key,
    required this.variant,
  });

  @override
  Widget build(BuildContext context) {
    final spec = _variantAssets[variant]!;

    Widget child = Padding(
      padding: spec.padding,
      child: Image.asset(
        spec.assetPath,
        color: variant == BikeDiagramVariant.child ||
                variant == BikeDiagramVariant.neutral
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : null,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );

    if (spec.flipX) {
      child = Transform.flip(
        flipX: true,
        child: child,
      );
    }

    return SizedBox.expand(child: child);
  }
}
