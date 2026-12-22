import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_spec_draft.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_diagram_illustration.dart';

void main() {
  test('Sin tipo u Otra mantienen el perfil neutro en la ficha', () {
    for (final type in [null, BikeType.other]) {
      expect(
          resolveBikeDiagramVariant(
              bike: Bike(tenantId: 't', customerId: 'c', bikeType: type)),
          BikeDiagramVariant.neutral);
    }
  });
  for (final type in [BikeType.fixie, BikeType.child]) {
    test('${type.displayName} está disponible en la ficha y el lector de fotos',
        () {
      final bicycle = Bike(id: 'bike', tenantId: 'shop', customerId: 'owner');
      final draft = BikeSpecDraft.fromRecord(bike: bicycle);
      expect(draft.options('bikeType').map((o) => o.value),
          contains(type.dbValue));
      draft.set('bikeType', type.dbValue);
      final result = draft.build(confirmedAt: DateTime.utc(2026, 12, 21));
      expect(result.bike.bikeType, type);
      expect(result.profile!.technicalConfirmed['bikeType'], true);
      final reading = BikePhotoReading.parse({
        'clear': true,
        'facts': {
          'type': {
            'value': type.dbValue,
            'confidence': 'high',
            'evidence': 'Cuadro'
          }
        }
      });
      expect(reading.values.single.persistableType, type);
      expect(resolveBikeDiagramVariant(bike: result.bike).name, type.name);
    });
  }
}
