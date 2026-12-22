import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/bikeshop_models.dart';

part 'bike_type_review_batch.dart';

/// Inventario cerrado del 21 de diciembre. Una bici nueva nunca entra por
/// coincidencias de nombre, modelo, tipo ni aro.
class BikeTypeReview {
  const BikeTypeReview(this._reasons);
  final Map<String, String> _reasons;
  int get length => _reasons.length;
  static String keyFor(Bike bike) => sha256
      .convert(utf8.encode('bike-type-20261221/${bike.tenantId}/${bike.id}'))
      .toString();

  String? reason(Bike bike, BikeProfile? profile) {
    if (!bike.isActive ||
        bike.id == null ||
        profile?.technicalConfirmed['bikeType'] == true) {
      return null;
    }
    return _reasons[keyFor(bike)];
  }
}

/// El tipo vive en bikes. La ficha técnica sólo registra su procedencia.
/// Mantener también perfiles antiguos, que guardaban valores sin envolver.
BikeProfile confirmTypeProfile(Bike bike, BikeProfile? profile) {
  final base =
      profile ?? BikeProfile(tenantId: bike.tenantId, bikeId: bike.id!);
  return base.copyWith(technicalProfile: {
    ...base.technicalProfile,
    'values': base.technicalValues,
    'sources': {...base.technicalSources, 'bikeType': 'mechanic'},
    'confirmed': {...base.technicalConfirmed, 'bikeType': true},
  });
}
