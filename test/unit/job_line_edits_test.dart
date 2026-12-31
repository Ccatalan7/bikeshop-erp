import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/part_bike_fact_change.dart';
import 'package:vinabike_erp/modules/bikeshop/services/service_wizard_service.dart';

import '../support/fake_job_lines_gateway.dart';

/// Un disco va en cualquiera de las dos ruedas y un cassette sólo atrás; una
/// tija no tiene rueda.
final links = [
  for (final (spec, position, fact, template) in const [
    ('rotor_diameter_mm_value', 'front', 'frontRotorSizeMm', null),
    ('rotor_diameter_mm_value', 'rear', 'rearRotorSizeMm', null),
    ('cassette_speeds', 'rear', 'rearCogs', 'cassette'),
    ('seatpost_diameter_mm', 'none', 'seatpostDiameterMm', 'seatpost'),
  ])
    BikeFactSpecLink.fromJson({
      'spec_key': spec,
      'position': position,
      'bike_fact_key': fact,
      'component_label': fact,
      'template_key': template,
      'requires_fact_values': const <String>[],
    })!,
];

JobLineProducts knowing(
  Map<String, Map<String, dynamic>> specs, {
  Map<String, String> modes = const {},
  Set<String> askWheel = const {},
}) =>
    JobLineProducts(
      links: links,
      specs: specs,
      services: {
        for (final MapEntry(key: id, value: mode) in modes.entries)
          id: ServiceWizardProfile(
            id: 'p-$id',
            name: id,
            serviceFamily: 'brakes',
            targetPositionMode: mode,
            questions: [
              if (askWheel.contains(id))
                ServiceProfileQuestion(
                  id: 'q-$id',
                  key: 'which_wheel',
                  label: '¿Qué rueda?',
                  questionType: 'single_choice',
                  isRequired: true,
                  isAdvanced: false,
                  sortOrder: 0,
                  options: const [],
                ),
            ],
          ),
      },
    );

void main() {
  group('de qué lado va', () {
    const none = JobLineProducts();
    List<JobLineSide> sides(MechanicJobItem line,
            [JobLineProducts known = none]) =>
        jobLineSides(line, known);

    test('un servicio, según su perfil', () {
      final brake = jobLine('a', name: 'Purga', isService: true);
      expect(sides(brake, knowing(const {}, modes: {'s-a': 'front_rear'})),
          JobLineSide.values);
      expect(sides(brake, knowing(const {}, modes: {'s-a': 'none'})), isEmpty);
    });

    test('sin perfil, si es algo que viene de a dos o ya lo dijo', () {
      expect(sides(jobLine('a', name: 'Cambio de cámara', isService: true)),
          JobLineSide.values);
      expect(sides(jobLine('b', name: 'Lavado', isService: true)), isEmpty);
      expect(
          sides(jobLine('c',
              name: 'Lavado', isService: true, side: BikeMemoryLocation.front)),
          JobLineSide.values);
      expect(sides(jobLine('d', name: 'Centrar rueda')), JobLineSide.values);
      expect(sides(jobLine('e', name: 'Centrar rueda trasera')), isEmpty,
          reason: 'el nombre ya lo dice');
    });

    test('un repuesto, donde dice su ficha técnica, y nunca en las dos', () {
      final known = knowing(const {
        'disco': {'rotor_diameter_mm_value': 160},
        'cassette': {'__template_key': 'cassette', 'cassette_speeds': 11},
        'cadena': {},
      });
      expect(sides(jobLine('a', productId: 'disco'), known),
          [JobLineSide.front, JobLineSide.rear]);
      expect(sides(jobLine('b', productId: 'cassette'), known), isEmpty);
      expect(sides(jobLine('c', productId: 'cadena'), known), isEmpty);
      expect(sides(jobLine('d', productId: 'sin leer'), known), isEmpty);
    });

    test('izquierda y derecha no se tocan aquí', () {
      expect(
          sides(jobLine('a',
              name: 'Freno', isService: true, side: BikeMemoryLocation.left)),
          isEmpty);
    });
  });

  group('ponerla de un lado', () {
    test('un servicio cambia también el freno que se anota en la bici', () {
      final line = jobLine('a',
          name: 'Purga',
          isService: true,
          side: BikeMemoryLocation.front,
          system: 'front_brake');
      final rear =
          jobLineOnSide(line, JobLineSide.rear, const JobLineProducts());
      expect((
        rear.location,
        rear.systemKey
      ), (
        BikeMemoryLocation.rear,
        'rear_brake',
      ));
      expect(rear.serviceConfigurationData, isNull);
      final both =
          jobLineOnSide(rear, JobLineSide.both, const JobLineProducts());
      expect((
        both.location,
        both.systemKey
      ), (
        BikeMemoryLocation.none,
        'brakes',
      ));
      expect(jobLineSide(both), JobLineSide.both);
      final back =
          jobLineOnSide(both, JobLineSide.front, const JobLineProducts());
      expect(back.systemKey, 'front_brake');
      expect(back.serviceConfigurationData, {'which_wheel': 'front'},
          reason: 'lo contestado no puede seguir diciendo las dos');
    });

    test('nadie lo dijo: no se inventa', () {
      expect(jobLineSide(jobLine('a', isService: true)), isNull);
    });

    test('si el servicio pregunta la rueda, queda contestada', () {
      final known =
          knowing(const {}, modes: {'s-a': 'front_rear'}, askWheel: {'s-a'});
      final line = jobLineOnSide(
          jobLine('a', isService: true, answers: {'fluid': 'dot_4'}),
          JobLineSide.rear,
          known);
      expect(line.serviceConfigurationData,
          {'fluid': 'dot_4', 'which_wheel': 'rear'});
    });

    test('un repuesto lleva lo que esa rueda le cambia a la ficha', () {
      final known = knowing(const {
        'disco': {'rotor_diameter_mm_value': 160},
      });
      final front = jobLineOnSide(
          jobLine('a', productId: 'disco'), JobLineSide.front, known);
      expect(front.serviceConfigurationData, {
        'part_change': {'key': 'frontRotorSizeMm', 'value': 160},
      });
      final rear = jobLineOnSide(front, JobLineSide.rear, known);
      expect(rear.serviceConfigurationData, {
        'part_change': {'key': 'rearRotorSizeMm', 'value': 160},
      });
    });
  });

  group('lo recién agregado', () {
    final known = knowing(const {
      'cassette': {'__template_key': 'cassette', 'cassette_speeds': 11},
      'tija': {'__template_key': 'seatpost', 'seatpost_diameter_mm': 30},
      'disco': {'rotor_diameter_mm_value': 160},
    });

    test('va en la única rueda en que puede ir', () {
      final line = jobLineSettled(jobLine('a', productId: 'cassette'), known);
      expect(line.location, BikeMemoryLocation.rear);
      expect(line.serviceConfigurationData!['part_change'],
          {'key': 'rearCogs', 'value': 11});
    });

    test('uno de toda la bici queda anotado sin preguntar', () {
      final line = jobLineSettled(jobLine('a', productId: 'tija'), known);
      expect(line.location, BikeMemoryLocation.none);
      expect(line.serviceConfigurationData!['part_change'],
          {'key': 'seatpostDiameterMm', 'value': 30});
    });

    test('sin bici no le cambia la ficha a nadie', () {
      for (final id in ['cassette', 'tija']) {
        final line =
            jobLineSettled(jobLine('a', productId: id, bikeId: null), known);
        expect(line.serviceConfigurationData, isNull, reason: id);
      }
    });

    test('el que va en las dos espera que le digan', () {
      final line = jobLine('a', productId: 'disco');
      expect(jobLineSettled(line, known), same(line));
    });
  });

  group('la indicación', () {
    final line = jobLine('a',
        isService: true,
        notes: 'Tamaño de rueda: 26" · Perforaciones: 32H\nCon maza nueva',
        answers: {'wheel_size': '26', '_notes': 'Con maza nueva'});

    test('no toca lo que se contestó al configurar', () {
      final now = jobLineWithNote(line, 'Con maza nueva\nAvisar si no cierra');
      expect(now.notes,
          'Tamaño de rueda: 26" · Perforaciones: 32H\nCon maza nueva\nAvisar si no cierra');
      expect(now.serviceConfigurationData, {
        'wheel_size': '26',
        '_notes': 'Con maza nueva\nAvisar si no cierra',
      });
    });

    test('al borrarla queda lo contestado', () {
      final now = jobLineWithNote(line, '  ');
      expect(now.notes, 'Tamaño de rueda: 26" · Perforaciones: 32H');
      expect(now.serviceConfigurationData, {'wheel_size': '26'});
    });

    test('en un repuesto es todo lo escrito, dos puntos incluidos', () {
      final now = jobLineWithNote(
          jobLine('a', productId: 'p', notes: 'viejo'), 'Color: el negro');
      expect(now.notes, 'Color: el negro');
      expect(jobLineWithNote(now, '').notes, isNull);
    });
  });

  group('lo que cambió otra persona', () {
    final base = [
      jobLine('a', price: 1000, notes: 'uno'),
      jobLine('b', price: 2000),
      jobLine('c', price: 3000),
    ];
    MechanicJobItem priced(MechanicJobItem line, double price) =>
        jobLineWith(line, unitPrice: price);

    test('se junta por cosa: su lado y mi precio', () {
      final theirs = [
        jobLineOnSide(base[0], JobLineSide.rear, const JobLineProducts()),
        base[1],
        base[2],
      ];
      final (:lines, :lost) = mergeJobLines(
        base: base,
        mine: [priced(base[0], 1500), base[1], base[2]],
        theirs: theirs,
      );
      expect(lines.first.unitPrice, 1500);
      expect(lines.first.totalPrice, 1500);
      expect(lines.first.location, BikeMemoryLocation.rear);
      expect(lost, isEmpty);
    });

    test('sobre lo mismo queda lo suyo, y se dice', () {
      final (:lines, :lost) = mergeJobLines(
        base: base,
        mine: [priced(base[0], 1500), base[1], base[2]],
        theirs: [priced(base[0], 1200), base[1], base[2]],
      );
      expect(lines.first.unitPrice, 1200);
      expect(lost, ['a']);
    });

    test('los dos pusieron lo mismo: nada que decir', () {
      final (:lines, :lost) = mergeJobLines(
        base: base,
        mine: [priced(base[0], 1500), base[1], base[2]],
        theirs: [priced(base[0], 1500), base[1], base[2]],
      );
      expect(lines.first.unitPrice, 1500);
      expect(lost, isEmpty);
    });

    test('lo que agregó se queda, lo que quitó se va y lo mío nuevo sigue', () {
      final added = jobLine('suya');
      final mine = jobLine('mia');
      final (:lines, :lost) = mergeJobLines(
        base: base,
        mine: [...base, mine],
        theirs: [base[0], base[2], added],
      );
      expect([for (final line in lines) line.id], ['a', 'c', 'suya', 'mia']);
      expect(lost, isEmpty);
    });

    test('la que quité vuelve sólo si otra persona la cambió', () {
      List<String?> after(List<MechanicJobItem> theirs) => [
            for (final line in mergeJobLines(
              base: base,
              mine: [base[0], base[2]],
              theirs: theirs,
            ).lines)
              line.id,
          ];
      expect(after(base), ['a', 'c']);
      expect(after([base[0], priced(base[1], 2500), base[2]]), ['a', 'b', 'c']);
      expect(
          after([
            base[0],
            base[1].copyWith(productId: 'otro', productName: 'otro'),
            base[2],
          ]),
          ['a', 'b', 'c']);
    });

    test('quitó la que yo estaba cambiando: se dice', () {
      final (:lines, :lost) = mergeJobLines(
        base: base,
        mine: [priced(base[0], 1500), base[1], base[2]],
        theirs: [base[1], base[2]],
      );
      expect([for (final line in lines) line.id], ['b', 'c']);
      expect(lost, ['a']);
    });
  });
}
