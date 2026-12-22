import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_type_review.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_silhouette.dart';

/// El dueño miró «aro 20» el 2026-12-21: «hay varias que aún están con mtb
/// hardtail con siluetas como si fueran bicicletas grandes… el problema debe
/// ir más allá». El tipo venía puesto y 528 de 590 decían hardtail.
void main() {
  Bike bike(String model, BikeType? type,
          {String? brand = 'Marca', String? wheel, bool active = true}) =>
      Bike(
          id: 'one',
          tenantId: 'shop',
          customerId: 'owner',
          brand: brand,
          model: model,
          bikeType: type,
          wheelSize: wheel,
          isActive: active);
  const hardtail = BikeType.mountainHardtail;

  group('una ficha que se contradice', () {
    test('el aro chico es de niño, diga lo que diga el tipo', () {
      for (final wheel in ['20"', "20''", '20', '16', '12"', "24''"]) {
        final doubt = bikeTypeDoubt(bike('System', hardtail, wheel: wheel))!;
        expect(doubt.suggested, BikeType.child, reason: wheel);
      }
      expect(bikeTypeDoubt(bike('System', hardtail, wheel: '20"'))!.reason,
          'Aro 20');
      expect(
          bikeTypeDoubt(bike('System', BikeType.child, wheel: '20')), isNull);
    });

    test('una BMX, una plegable o una eléctrica también llevan aro 20', () {
      for (final type in [
        BikeType.bmx, BikeType.folding, BikeType.electric, BikeType.paseo, //
      ]) {
        expect(bikeTypeDoubt(bike('Uno', type, wheel: '20"')), isNull,
            reason: '$type');
      }
    });

    test('el nombre dice otra cosa', () {
      expect(bikeTypeDoubt(bike('Rutera', hardtail))!.suggested, BikeType.road);
      expect(bikeTypeDoubt(bike('Rutera', hardtail))!.reason, 'Dice «Rutera»');
      expect(bikeTypeDoubt(bike('Fixie', BikeType.hybrid))!.suggested,
          BikeType.fixie);
      expect(bikeTypeDoubt(bike('Bici Niño', BikeType.other))!.suggested,
          BikeType.child);
      expect(bikeTypeDoubt(bike('Paseo Infantil', BikeType.child)), isNull);
      expect(bikeTypeDoubt(bike('Gravel 5', BikeType.gravel)), isNull);
    });

    test('un nombre propio no es un tipo', () {
      expect(
          bikeTypeDoubt(
              bike('E-Falcon', BikeType.electric, brand: 'Mountain Gear')),
          isNull);
      expect(bikeTypeDoubt(bike('Doble parrilla con motor', BikeType.electric)),
          isNull);
      expect(bikeTypeDoubt(bike('Stone Mountain 29sx', hardtail, wheel: '29"')),
          isNull);
    });

    test('una rueda o una silla de ruedas no son una bici', () {
      final wheel = bike('RUEDA', hardtail, brand: '----------', wheel: '29');
      expect(bikeTypeDoubt(wheel)!.suggested, BikeType.other);
      expect(bikeTypeDoubt(wheel)!.reason, 'No es una bicicleta');
      expect(bikeTypeDoubt(wheel.copyWith(bikeType: BikeType.other)), isNull);
      expect(bikeObjectOf(wheel), BikeObject.wheel);
      expect(
          bikeObjectOf(bike('Silla de Ruedas', null)), BikeObject.wheelchair);
      expect(bikeObjectOf(bike('Scooter', null)), BikeObject.scooter);
      expect(bikeObjectOf(bike('Marlin 5', null)), isNull);
    });

    test('un aro 700 no es de MTB; 29 sí', () {
      for (final wheel in ['700c', '700', '28']) {
        expect(bikeTypeDoubt(bike('Misceo', hardtail, wheel: wheel))!.suggested,
            BikeType.hybrid,
            reason: wheel);
      }
      expect(bikeTypeDoubt(bike('Marlin', hardtail, wheel: '29"')), isNull);
      expect(
          bikeTypeDoubt(bike('Spectral', BikeType.mountain, wheel: '29-27.5')),
          isNull);
      expect(bikeTypeDoubt(bike('Vía', BikeType.road, wheel: '700c')), isNull);
    });

    test('sin tipo se pide, y se propone si la ficha lo dice', () {
      expect(bikeTypeDoubt(bike('Merak', null))!.reason, 'Sin tipo');
      expect(bikeTypeDoubt(bike('Merak', null))!.suggested, isNull);
      expect(bikeTypeDoubt(bike('Merak', null, wheel: '16'))!.suggested,
          BikeType.child);
    });

    test('una archivada no se revisa', () {
      expect(bikeTypeDoubt(bike('Rutera', hardtail, active: false)), isNull);
    });
  });

  test('un aro 26 o 29 no dice el tipo: lo elige la persona', () {
    expect(bikeTypeHint(brand: 'Trek', model: '820', wheelSize: '26"'), isNull);
    expect(bikeTypeHint(model: 'Venezia', wheelSize: '700c'), isNull);
    expect(bikeTypeHint(model: 'Plegable', wheelSize: '20')!.type,
        BikeType.folding,
        reason: 'el nombre manda sobre el aro');
  });

  group('confirmar', () {
    final technical =
        BikeProfile(tenantId: 'shop', bikeId: 'one', technicalProfile: const {
      'values': {'brakeType': 'rim', 'suspensionLayout': 'front_suspension'},
      'sources': {
        'brakeType': 'photo',
        'bikeType': 'model',
        'suspensionLayout': 'bike_type'
      },
      'confirmed': {'brakeType': false, 'suspensionLayout': false},
      'photoObservations': {'group': 'A'}
    });

    test('dejar el tipo sólo cambia su origen y su certeza', () {
      final kept = confirmTypeProfile(bike('Uno', hardtail), technical,
          chosen: hardtail);
      expect(kept.technicalConfirmed,
          {'bikeType': true, 'brakeType': false, 'suspensionLayout': false});
      expect(kept.technicalSources['bikeType'], 'mechanic');
      expect(kept.technicalValues, technical.technicalValues);
      expect(kept.technicalProfile['photoObservations'], {'group': 'A'});
      expect(technical.technicalConfirmed['bikeType'], isNull);
      final created = confirmTypeProfile(bike('Uno', hardtail), null);
      expect(created.technicalValues, isEmpty);
      expect(created.technicalConfirmed['bikeType'], true);
      expect(created.bikeId, 'one');
    });

    test('con otro tipo se va lo que se supuso desde el anterior', () {
      final road = confirmTypeProfile(bike('Rutera', hardtail), technical,
          chosen: BikeType.road);
      expect(road.technicalValues, {'brakeType': 'rim'},
          reason: 'una rutera no tiene la suspensión de una hardtail');
      expect(road.technicalSources.containsKey('suspensionLayout'), isFalse);

      final measured = technical.copyWith(technicalProfile: {
        ...technical.technicalProfile,
        'confirmed': {'suspensionLayout': true},
      });
      expect(
          confirmTypeProfile(bike('Rutera', hardtail), measured,
                  chosen: BikeType.road)
              .technicalValues['suspensionLayout'],
          'front_suspension',
          reason: 'lo que alguien confirmó no se toca');
    });
  });

  test('se lee lo que es: «Rueda», no «Otra»', () {
    expect(bikeTypeLabel(bike('RUEDA', BikeType.other)), 'Rueda');
    expect(bikeTypeLabel(bike('Silla de ruedas', BikeType.other)),
        'Silla de ruedas');
    expect(bikeTypeLabel(bike('Tándem', BikeType.other)), 'Otra');
    // Mientras se contradice se ve el tipo guardado, que es el que se corrige.
    expect(bikeTypeLabel(bike('RUEDA', hardtail)), hardtail.displayName);
    expect(bikeTypeLabel(bike('Uno', null)), isNull);
  });

  test('un relleno no es una marca ni un modelo', () {
    expect(bike('RUEDA', null, brand: '----------').displayName, 'RUEDA');
    expect(bike('xxxxxx', null, brand: 'Oxford').displayName, 'Oxford');
    expect(bike('.........', null, brand: '-').displayName,
        'Bicicleta sin nombre');
    expect(bike('XC 100', null, brand: 'B-Twin').displayName, 'B-Twin XC 100');
  });

  test('la silueta mira el tipo y el aro', () {
    String of(BikeType? type, [String? wheel]) =>
        bikeSilhouetteFamily(type, wheelSize: wheel);
    expect(of(hardtail, '29"'), 'hardtail');
    expect(of(hardtail), 'hardtail');
    expect(of(hardtail, '20"'), 'youth');
    expect(of(BikeType.mountain, "24''"), 'youth_mtb');
    expect(of(BikeType.child, '24'), 'youth_mtb');
    expect(of(BikeType.child, '20'), 'youth');
    expect(of(BikeType.child, '16'), 'child');
    expect(of(BikeType.child), 'child');
    expect(of(BikeType.bmx, '20"'), 'bmx');
    expect(of(BikeType.folding, '20"'), 'folding');
    expect(of(BikeType.paseo, '20"'), 'youth');
    expect(of(BikeType.paseo, '24"'), 'city');
    expect(of(BikeType.paseo), 'city');
    expect(of(null), 'neutral');
    expect(
        bikeSilhouetteFamily(BikeType.other,
            wheelSize: '29', object: BikeObject.wheel),
        'wheel');
  });

  test('Tipo por revisar combina texto, tipo y taller y se retira al confirmar',
      () {
    final fixie = bike('Uno', BikeType.fixie);
    final rows = buildBikeDirectoryEntries(
        bikes: [fixie, fixie.copyWith(id: 'two')],
        customersById: {},
        jobs: [],
        jobBikesByJobId: {},
        typeDoubts: {'one': const BikeTypeDoubt('Aro 20')});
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
