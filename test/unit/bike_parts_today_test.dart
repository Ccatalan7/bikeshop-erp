// Las piezas que tiene la bici del cliente, no las del modelo: lo de fábrica, lo de la foto,
// lo que confirmó una persona y lo que el taller puso después (dueño, 2026-12-22: «si el cliente
// le cambió los neumáticos… las especificaciones de lo que tiene el cliente»).
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bike_memory.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_parts_today.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';

BikeProfile _profile(Map<String, dynamic> technical) =>
    BikeProfile(tenantId: 't', bikeId: 'b', technicalProfile: technical);

BikeMemory _fitted(
        List<(String slot, String system, String name, num units, String since)>
            parts) =>
    BikeMemory.fromJson({
      'parts': [
        for (final (slot, system, name, units, since) in parts)
          {
            'slot': slot,
            'system': system,
            'name': name,
            'quantity': units,
            'since': since
          }
      ],
    });

void main() {
  final seen = _profile({
    'photoObservations': {
      'tires': 'WTB Trail Boss 29x2.25',
      'fork': 'SR Suntour XCT',
      'fork_travel_mm': '100',
      'crankset': 'Prowheel',
      'cassette': 'Shimano HG200',
    },
    'sheetObservations': ['fork', 'fork_travel_mm', 'tires'],
    'confirmedObservations': ['cassette'],
    'observedAt': {
      for (final code in [
        'tires',
        'fork',
        'fork_travel_mm',
        'crankset',
        'cassette'
      ])
        code: '2026-12-01T15:00:00Z'
    },
  });
  List<String> said(BikeMemory memory) => [
        for (final part in bikePartsToday(seen, memory))
          '${part.label}: ${part.value}'
      ];

  test('lo que nadie ha mirado dice de dónde salió', () {
    expect(said(const BikeMemory()), [
      'Horquilla · De fábrica: SR Suntour XCT',
      'Recorrido · De fábrica: 100\u00a0mm',
      'Bielas · Foto: Prowheel',
      'Piñón: Shimano HG200',
      'Neumáticos · De fábrica: WTB Trail Boss 29x2.25',
    ]);
  });

  test('lo que el taller puso después ocupa su lugar', () {
    expect(
        said(_fitted([
          ('fork', 'suspension', 'RockShox Judy', 1, '2026-12-10T15:00:00Z'),
          (
            'cassette',
            'drivetrain',
            'SunRace CSM55',
            1,
            '2026-12-10T15:00:00Z'
          ),
          ('tire', 'wheels', 'Maxxis Ardent', 2, '2026-12-10T15:00:00Z'),
        ])),
        [
          'Horquilla: RockShox Judy',
          'Bielas · Foto: Prowheel',
          'Piñón: SunRace CSM55',
          'Neumáticos: Maxxis Ardent × 2',
        ],
        reason: 'una horquilla nueva trae otro recorrido');
  });

  test(
      'un neumático cambia un lado, y lo puesto antes de la foto ya se vio en ella',
      () {
    expect(
        said(_fitted([
          ('tire', 'rear_wheel', 'Maxxis Ardent', 1, '2026-12-10T15:00:00Z'),
          (
            'crankset',
            'drivetrain',
            'Volante antiguo',
            1,
            '2026-03-10T15:00:00Z'
          ),
        ])),
        containsAll([
          'Neumáticos · De fábrica: WTB Trail Boss 29x2.25',
          'Neumático trasero: Maxxis Ardent',
          'Bielas · Foto: Prowheel',
        ]));
  });

  test('al editar manda lo del taller, si nadie la vio o la puso después', () {
    final memory = _fitted([
      ('tire', 'rear_wheel', 'CST AT', 1, '2026-12-10T15:00:00Z'),
      ('fork', 'suspension', 'RockShox Judy', 1, '2026-12-10T15:00:00Z'),
    ]);
    final before = DateTime.utc(2026, 12), after = DateTime.utc(2026, 12, 20);
    String? shop(PhotoField field, {bool seen = true, DateTime? at}) =>
        partFromTheShop(field, memory, seen: seen, at: at);
    expect(shop(PhotoField.tires, seen: false), 'CST AT (trasero)');
    expect(shop(PhotoField.tires, at: before), isNull,
        reason: 'el de adelante sigue siendo el que se vio');
    expect(shop(PhotoField.fork, at: before), 'RockShox Judy');
    expect(shop(PhotoField.fork, at: after), isNull);
    expect(shop(PhotoField.cassette, seen: false), isNull);
  });

  test('una persona confirma, corrige o quita, y la foto no lo vuelve a tocar',
      () {
    final session = BikeIntakeSession();
    addTearDown(session.dispose);
    for (final (field, value) in [
      (PhotoField.tires, 'WTB Trail Boss 29x2.25'),
      (PhotoField.fork, 'SR Suntour XCT'),
      (PhotoField.speeds, '8'),
    ]) {
      session.observe(BikePhotoFact(field, value, false, '', fromSheet: true));
    }
    session
      ..say(PhotoField.tires, 'Maxxis Ardent 29x2.25')
      ..say(PhotoField.speeds, '8')
      ..say(PhotoField.fork, '');
    expect(session.observations,
        {'tires': 'Maxxis Ardent 29x2.25', 'speeds': '8'});
    expect(session.fromSheet, isEmpty);
    expect(
        session.canFill(
            const BikePhotoFact(PhotoField.fork, 'SR Suntour XCT', true, ''),
            const {}),
        isFalse);

    final now = DateTime.utc(2026, 12, 22);
    final stored = _profile(storedObservations(seen,
        seen: session.observations,
        fromSheet: session.fromSheet,
        confirmed: {for (final field in session.confirmed) field.code},
        without: {'fork'},
        now: now));
    expect(photoObservations(stored).containsKey('fork'), isFalse);
    expect(sheetObservations(stored), {'fork_travel_mm'});
    expect(confirmedObservations(stored), {'cassette', 'speeds', 'tires'});
    expect(observedAt(stored)['tires'], now);
    expect(observedAt(stored)['cassette'], DateTime.utc(2026, 12, 1, 15));

    // Una foto nueva que ve otra cosa deja de darla por confirmada.
    final again = _profile(storedObservations(stored,
        seen: {'tires': 'Schwalbe Smart Sam'}, fromSheet: const {}));
    expect(confirmedObservations(again), {'cassette', 'speeds'});
  });
}
