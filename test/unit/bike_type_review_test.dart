import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_type_review.dart';

void main() {
  final bike = Bike(
      id: 'one',
      tenantId: 'shop',
      customerId: 'owner',
      bikeType: BikeType.fixie,
      brand: 'Piñón',
      model: 'Uno');
  final technical =
      BikeProfile(tenantId: 'shop', bikeId: 'one', technicalProfile: const {
    'values': {'brakeType': 'rim'},
    'sources': {'brakeType': 'photo', 'bikeType': 'model'},
    'confirmed': {'brakeType': false},
    'photoObservations': {'group': 'A'}
  });
  test('La revisión corresponde sólo a las 63 fichas del taller auditado', () {
    expect(workshopTypeReview.length, 63);
    final review = BikeTypeReview({BikeTypeReview.keyFor(bike): 'Motivo'});
    expect(review.reason(bike, technical), 'Motivo');
    expect(review.reason(bike.copyWith(tenantId: 'another'), null), isNull);
    expect(
        review.reason(bike.copyWith(id: 'same-name-and-size'), null), isNull);
    expect(review.reason(bike.copyWith(isActive: false), null), isNull);
    expect(review.reason(bike, confirmTypeProfile(bike, technical)), isNull);
    expect(workshopTypeReview.reason(bike, null), isNull);
  });
  test('La confirmación sólo cambia el origen y la certeza del tipo', () {
    final saved = confirmTypeProfile(bike, technical);
    expect(saved.technicalConfirmed, {'bikeType': true, 'brakeType': false});
    expect(
        saved.technicalSources, {'brakeType': 'photo', 'bikeType': 'mechanic'});
    expect(saved.technicalValues, technical.technicalValues);
    expect(saved.technicalProfile['photoObservations'], {'group': 'A'});
    expect(technical.technicalConfirmed, {'brakeType': false});
    final created = confirmTypeProfile(bike, null);
    expect(created.technicalValues, isEmpty);
    expect(created.technicalConfirmed['bikeType'], true);
    expect(created.bikeId, bike.id);
  });
  test('Tipo por revisar combina texto, tipo y taller y se retira al confirmar',
      () {
    final rows = buildBikeDirectoryEntries(
        bikes: [bike, bike.copyWith(id: 'two')],
        customersById: {},
        jobs: [],
        jobBikesByJobId: {},
        typeReviews: {'one': 'Por verificar'});
    expect(selectDirectoryRows(rows), hasLength(2));
    expect(
        selectDirectoryRows(rows,
                reviewOnly: true, query: 'Uno', type: BikeType.fixie)
            .single
            .bike
            .id,
        'one');
    expect(selectDirectoryRows(rows, reviewOnly: true, type: BikeType.child),
        isEmpty);
    expect(
        selectDirectoryRows(rows, reviewOnly: true, workshop: true), isEmpty);
  });
}
