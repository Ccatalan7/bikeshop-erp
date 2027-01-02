import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/bike_fit_facts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_spec_draft.dart';

Bike _bike() => Bike(id: 'b1', tenantId: 't1', customerId: 'c1');

BikeSpecDraft _draft([Map<String, dynamic> values = const {}]) =>
    BikeSpecDraft.fromRecord(
      bike: _bike(),
      profile: BikeProfile(
        id: 'p1',
        tenantId: 't1',
        bikeId: 'b1',
        technicalProfile: {
          'values': values,
          'sources': <String, dynamic>{},
          'confirmed': <String, dynamic>{},
        },
      ),
    );

Map<String, dynamic> _saved(BikeSpecDraft draft) =>
    draft.build(confirmedAt: DateTime.utc(2027)).profile!.technicalValues;

void main() {
  test('la base acepta cada opción que ofrece la ficha', () {
    // La última definición manda: una opción que la base rechaza se guardaría
    // en la ficha y el motor nunca la leería.
    final source = (Directory('supabase/migrations')
            .listSync()
            .whereType<File>()
            .where((file) => file.readAsStringSync().contains(
                'create or replace function public.bike_fact_valid_internal'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path)))
        .last
        .readAsStringSync();
    final body = source.substring(source
        .indexOf('create or replace function public.bike_fact_valid_internal'));
    for (final fact in kBikeFitFacts.entries) {
      final line = body
          .split('\n')
          .where((line) => line.contains("'${fact.key}'"))
          .first;
      for (final value in fact.value.options.keys) {
        final accepted = switch (fact.value.kind) {
          BikeFitFactKind.number => "'$value'",
          BikeFitFactKind.text => '"$value"',
          BikeFitFactKind.yesNo => "jsonb_typeof(p_value) = 'boolean'",
        };
        expect(line, contains(accepted), reason: '${fact.key} = $value');
      }
    }
  });

  test('cada medida se guarda con su tipo y se vuelve a leer igual', () {
    final draft = _draft({'brakeType': 'mechanical_disc'});
    for (final (key, value) in [
      ('spindleLengthMm', '122.5'),
      ('rearTireWidthMm', '54'),
      ('frontBrakePadShape', 'B01S'),
      ('steererThreaded', 'true'),
      ('quillDiameterMm', '22.2'),
    ]) {
      expect(draft.options(key).map((option) => option.value), contains(value));
      draft.set(key, value);
    }
    final values = _saved(draft);
    expect(values['spindleLengthMm'], 122.5);
    expect(values['rearTireWidthMm'], 54);
    expect(values['frontBrakePadShape'], 'B01S');
    expect(values['steererThreaded'], isTrue);
    expect(values['quillDiameterMm'], 22.2);

    final again = _draft({...values, 'rearTireWidthMm': 54.0});
    expect(again.value('rearTireWidthMm'), '54');
    expect(again.labelFor('rearTireWidthMm', '54'), '54 mm · 2,1″');
    expect(again.value('steererThreaded'), 'true');
    expect(again.labelFor('spindleLengthMm', '122.5'), '122,5 mm');
  });

  test('sólo se piden las medidas que esa bici puede tener', () {
    Iterable<String> shown(BikeSpecDraft draft) => BikeSpecDraft.sections
        .expand(draft.visibleFields)
        .map((field) => field.key);

    final disc = shown(
        _draft({'brakeType': 'hydraulic_disc', 'drivetrainConfig': '1x12'}));
    expect(disc, contains('frontBrakePadShape'));
    expect(disc, isNot(contains('frontRimPadStudType')));
    expect(disc, isNot(contains('frontBrakeCablePull')));
    expect(disc, isNot(contains('frontDerailleurTubeMm')));
    expect(disc, isNot(contains('quillDiameterMm')));

    final rim = shown(_draft({
      'brakeType': 'rim',
      'drivetrainConfig': '3x7',
      'steererThreaded': true,
      'spindleInterface': 'hollowtech_24',
    }));
    expect(rim, contains('frontRimPadStudType'));
    expect(rim, contains('frontDerailleurTubeMm'));
    expect(rim, contains('quillDiameterMm'));
    expect(rim, isNot(contains('frontBrakePadShape')));
    expect(rim, isNot(contains('spindleLengthMm')));
  });

  test('un dato anotado se muestra aunque la bici ya no lo pida', () {
    final draft =
        _draft({'brakeType': 'rim', 'frontBrakePadShape': 'Avid BB5'});
    expect(draft.isVisible('frontBrakePadShape'), isTrue);
  });
}
