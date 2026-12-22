import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_search.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';

/// Lo que el dueño probó el 2026-12-21: «escribí "aro 20" y no encontró nada».
void main() {
  Bike bike(
    String id,
    String brand,
    String model, {
    BikeType? type,
    String? wheel,
    String? color,
    int? year,
    String? serial,
    String? notes,
    String? size,
  }) =>
      Bike(
        id: id,
        tenantId: 't',
        customerId: 'c-$id',
        brand: brand,
        model: model,
        bikeType: type,
        wheelSize: wheel,
        color: color,
        year: year,
        serialNumber: serial,
        notes: notes,
        frameSize: size,
      );

  MechanicJob job(String number, String bikeId, DateTime arrival,
          {String? request, JobStatus status = JobStatus.entregado}) =>
      MechanicJob(
        id: number,
        tenantId: 't',
        jobNumber: number,
        customerId: 'c-$bikeId',
        bikeId: bikeId,
        intakeKind: JobIntakeKind.bike,
        status: status,
        arrivalDate: arrival,
        clientRequest: request,
      );

  final rows = buildBikeDirectoryEntries(
    bikes: [
      bike('dahon', 'Dahon', 'Vitesse',
          type: BikeType.folding, wheel: '20"', color: 'Negra', year: 2017),
      // Nada de esto es un aro 20: el modelo, el año, la nota y la serie.
      bike('trek820', 'Trek', '820',
          type: BikeType.mountainHardtail,
          wheel: "26''",
          color: 'Negro',
          year: 2020,
          serial: 'WTU-20-118',
          notes: 'cambiar a aro 20'),
      bike('merida', 'Oxford', 'Mérida',
          type: BikeType.mountainHardtail, wheel: '29"', color: 'Negro y rojo'),
      bike('sx', 'Bianchi', 'Stone Mountain 29sx',
          type: BikeType.mountainHardtail, color: 'Roja', size: 'M'),
      bike('tour', 'Pista', 'Tour',
          type: BikeType.road, wheel: '700c', color: 'Roja'),
      bike('via', 'Pista', 'Vía',
          type: BikeType.road, wheel: '28', color: 'Blanca'),
      // Mal ingresada: el nombre lo dice, el tipo no.
      bike('rutera', 'Genérica', 'Rutera',
          type: BikeType.mountainHardtail, wheel: "700''"),
      bike('mullet', 'Canyon', 'Spectral',
          type: BikeType.mountain, wheel: '29" - 27.5"', color: 'Verde'),
      bike('b650', 'Marin', 'Four Corners',
          type: BikeType.gravel, wheel: '650b'),
      bike('sinaro', 'Kona', 'Lava Dome', type: BikeType.mountainHardtail),
    ],
    customersById: {
      'c-dahon': Customer(
          id: 'c-dahon',
          tenantId: 't',
          name: 'Ángela Troncoso',
          rut: '12.345.678-5',
          phone: '+56 9 8765 4320',
          email: 'angela@example.invalid'),
      'c-tour': Customer(
          id: 'c-tour', tenantId: 't', name: 'Rita Semana', rut: '9.876.543-2'),
    },
    jobs: [
      job('PG-00412', 'dahon', DateTime(2025, 3, 1),
          request: 'Centrado de rueda trasera'),
      job('PG-00752', 'dahon', DateTime(2026, 12, 1),
          request: 'Limpieza completa'),
      job('PG-00700', 'tour', DateTime(2026, 11, 1),
          request: 'Cambio de cadena 10 velocidades'),
      job('PG-CANCELADO', 'sinaro', DateTime(2026, 10, 1),
          status: JobStatus.cancelado),
    ],
    jobBikesByJobId: const {},
    factsByBikeId: joinBikeSearchFacts({
      'dahon': bikeSearchFacts({
        'brakeType': 'rim',
        'rimBrakeFamily': 'v_brake',
        'drivetrainSpeeds': '7',
        'drivetrainConfig': '1x7'
      }, null),
      'merida': bikeSearchFacts({
        'brakeType': 'hydraulic_disc',
        'drivetrainSpeeds': '21',
        'drivetrainConfig': '3x7',
        'suspensionLayout': 'front_suspension'
      }, {
        'material': 'Aluminio',
        'brakes': 'rim'
      }),
    }, {
      'dahon': {
        'PG-00412': [
          'Cadena 6/7/8 velocidades',
          'Asiento Mountain Paseo Rojo'
        ],
      },
      'tour': {
        'PG-00700': [
          'PIÑON FW-71 FOR 7 SPEED 14-28T, COLOR:BR+ED',
          'Disco freno Shimano Deore RT56 160MM',
          'CAMARA 700 X 28/38C V/FRANCESA 48MM',
          'HERRADURA FRENO V-BRAKE ALUMINIO',
        ],
      },
      'sinaro': {
        'PG-CANCELADO': ['Horquilla Suntour 100mm'],
      },
    }),
  );

  List<String> find(String query) => [
        for (final row in selectDirectoryRows(rows, query: query)) row.bike.id!,
      ];
  BikeSearchHit hit(String query, String id) => BikeSearch(query)
      .match(rows.firstWhere((row) => row.bike.id == id).search)!;

  group('lo que el taller le puso', () {
    test('se encuentra por un repuesto, y dice en qué trabajo', () {
      expect(find('rotor deore'), isEmpty, reason: 'se escribió «Disco freno»');
      expect(find('disco deore'), ['tour']);
      expect(hit('disco deore', 'tour').evidence,
          ['PG-00700 · Disco freno Shimano Deore RT56 160MM']);
      expect(find('francesa'), ['tour']);
      expect(find('v-brake'), ['dahon', 'tour'],
          reason: 'primero la que lo tiene en su ficha');
    });

    test('un piñón dice las velocidades; una cadena de 6 a 8, no', () {
      expect(find('7 velocidades'), ['dahon', 'merida', 'tour']);
      expect(hit('7v', 'tour').evidence,
          ['PG-00700 · PIÑON FW-71 FOR 7 SPEED 14-28T, COLOR:BR+ED']);
      expect(find('8 velocidades'), isEmpty);
    });

    test('un repuesto no describe la bici: ni su color ni su tipo', () {
      expect(find('dahon roja'), isEmpty);
      expect(find('dahon paseo'), isEmpty);
      expect(find('dahon mtb'), isEmpty);
    });

    test('ni lo de un trabajo cancelado, ni un nombre parecido', () {
      expect(find('suntour'), isEmpty);
      expect(find('dioer'), isEmpty, reason: 'sin perdonar letras aquí');
    });
  });

  group('medidas de aro', () {
    test('«aro 20» trae las aro 20 y nada más', () {
      for (final query in [
        'aro 20', 'Aro 20', 'aro20', 'rodado 20', '20"', "20''",
        '20 pulgadas', //
      ]) {
        expect(find(query), ['dahon'], reason: query);
      }
    });

    test('29er, 27.5, 650b y 700 se entienden como se dicen', () {
      expect(find('29er').toSet(), {'merida', 'mullet', 'sx'},
          reason: '«29sx» lo dice aunque nadie anotó el aro');
      expect(find('aro 27,5').toSet(), {'mullet', 'b650'});
      expect(find('650b').toSet(), {'mullet', 'b650'});
      for (final query in ['700', '700c', 'aro 700', 'aro 28']) {
        expect(find(query).toSet(), {'tour', 'via', 'rutera'}, reason: query);
      }
    });

    test('un número suelto es el aro, o el modelo si lo dice', () {
      expect(find('29').toSet(), {'merida', 'mullet', 'sx'});
      expect(find('20'), ['dahon'], reason: 'ni el año 2020 ni un teléfono');
      expect(find('trek 820'), ['trek820']);
    });

    test('mientras se escribe no queda en blanco', () {
      expect(find('aro'), hasLength(rows.length - 1),
          reason: 'las que tienen el aro');
      expect(find('aro 2').toSet(),
          {'dahon', 'trek820', 'merida', 'mullet', 'b650', 'sx'});
      expect(find('aro 27').toSet(), {'mullet', 'b650'});
    });
  });

  group('tipo de bici', () {
    test('se busca con las palabras del taller', () {
      expect(find('plegable'), ['dahon']);
      expect(find('folding'), ['dahon']);
      expect(find('doble suspensión'), ['mullet']);
      expect(find('mtb').toSet(),
          {'trek820', 'merida', 'sx', 'rutera', 'mullet', 'sinaro'});
      expect(find('gravel'), ['b650']);
    });

    test('una mal ingresada aparece igual si su nombre lo dice, y al final',
        () {
      expect(find('rutera').toSet(), {'tour', 'via', 'rutera'});
      expect(find('ruta'), isNot(contains('rutera')));
      expect(find('ruta'), isNot(contains('dahon')));
    });

    test('un error de tipeo se tolera sólo si nada calza tal cual', () {
      expect(find('Dhaon'), ['dahon']);
      expect(find('pista'), hasLength(2),
          reason: 'sin sumar parecidas cuando hay exactas');
    });

    test('«ruta» no es la clienta Rita por un error de tipeo', () {
      final others = buildBikeDirectoryEntries(
        bikes: [bike('x', 'Trek', 'Marlin', type: BikeType.bmx)],
        customersById: {
          'c-x':
              Customer(id: 'c-x', tenantId: 't', name: 'Rita Soto', rut: '1-9'),
        },
        jobs: const [],
        jobBikesByJobId: const {},
      );
      expect(selectDirectoryRows(others, query: 'ruta'), isEmpty);
      expect(selectDirectoryRows(others, query: 'rita'), hasLength(1));
    });
  });

  group('todo junto', () {
    test('cada palabra tiene que calzar', () {
      expect(find('hardtail negra aro 29'), ['merida']);
      expect(find('hardtail negros aro 29'), ['merida']);
      expect(find('la bici plegable de Ángela'), ['dahon']);
      expect(find('aro 29 plegable'), isEmpty);
      expect(find('aro 20 verde'), isEmpty);
    });

    test('frenos, velocidades y material salen de la ficha', () {
      expect(find('disco hidráulico'), ['merida']);
      expect(find('frenos hidraulicos'), ['merida']);
      expect(find('v-brake').first, 'dahon');
      expect(find('21 velocidades'), ['merida']);
      expect(find('21v'), ['merida']);
      expect(find('7 velocidades').take(2).toSet(), {'merida', 'dahon'},
          reason: '3x7 también se busca por su piñón');
      expect(find('10 velocidades'), ['tour'], reason: 'lo dice su trabajo');
      expect(find('aluminio'), ['merida']);
    });

    test('las medidas no se confunden con números del nombre', () {
      final named = buildBikeDirectoryEntries(
        bikes: [
          bike('classic', 'Bianchi', 'Classic 24', type: BikeType.child),
          bike('u', 'P3', 'Cycles', type: BikeType.fixie, wheel: '700c'),
          bike('honor', 'Raleigh', 'Honor 29', type: BikeType.mountainHardtail),
          bike('trek3700', 'Trek', '3700',
              type: BikeType.mountainHardtail, wheel: '26"', size: 'S'),
          bike('ruta', 'Kona', 'Rondabout', type: BikeType.paseo),
        ],
        customersById: const {},
        jobs: const [],
        jobBikesByJobId: const {},
        factsByBikeId: joinBikeSearchFacts({
          'classic': {'drivetrainSpeeds': '18', 'drivetrainConfig': '3x6'},
          'u': {
            'rimBrakeFamily': 'u_brake',
            'drivetrainSpeeds': '1',
            'drivetrainConfig': 'singlespeed',
            'valveType': 'presta'
          },
          'ruta': {'rimBrakeFamily': 'road_caliper_short_reach'},
        }, null),
      );
      List<String> ids(String query) => [
            for (final row in selectDirectoryRows(named, query: query))
              row.bike.id!,
          ];
      expect(ids('24v'), isEmpty, reason: '«Classic 24» no es 24 velocidades');
      expect(ids('v-brake'), isEmpty, reason: 'ni un U-Brake ni una válvula');
      expect(ids('u brake'), ['u']);
      expect(ids('una velocidad'), ['u']);
      expect(ids('aro 29'), ['honor'], reason: 'lo dice el nombre');
      expect(ids('700'), ['u'], reason: 'una Trek 3700 no es aro 700');
      expect(ids('talla m'), isEmpty);
      expect(ids('talla s'), ['trek3700']);
      expect(ids('ruta'), isEmpty, reason: 'un caliper de ruta no la hace');
    });

    test('lo que ya se encontraba se sigue encontrando', () {
      expect(find('angela dahon 4320'), ['dahon']);
      expect(find('+56 9 8765 4320'), ['dahon']);
      expect(find('12345678-5'), ['dahon']);
      expect(find('Dhaon'), ['dahon'], reason: 'un error de tipeo');
      expect(find('WTU20118'), ['trek820']);
      expect(find('PG-00752'), ['dahon']);
      expect(find('2017'), ['dahon']);
      expect(find('talla M'), ['sx']);
      expect(find('%%%'), hasLength(rows.length),
          reason: 'sólo signos: es como no haber escrito nada');
    });

    test('un trabajo antiguo también encuentra su bici', () {
      expect(find('PG-00412'), ['dahon']);
      expect(find('centrado'), ['dahon']);
    });

    test('un pedazo dentro de otra palabra de un texto largo no cuenta', () {
      expect(find('mpieza'), isEmpty, reason: '«Limpieza completa»');
    });
  });

  group('por qué apareció', () {
    test('lo que se ve en la fila se destaca, lo que no, se dice', () {
      final wheel = hit('hardtail negra aro 29', 'merida');
      expect((wheel.type, wheel.color, wheel.wheel), (true, true, true));
      expect(wheel.evidence, isEmpty);

      expect(
          hit('hidraulico', 'merida').evidence, ['Freno de disco hidráulico']);
      expect(
          hit('21 velocidades', 'merida').evidence, ['21 velocidades · 3x7']);
      expect(hit('WTU', 'trek820').evidence, ['Serie WTU-20-118']);
      expect(hit('PG-00412', 'dahon').evidence,
          ['PG-00412 · Centrado de rueda trasera']);
      expect(hit('PG-00752', 'dahon').evidence, isEmpty,
          reason: 'es el último trabajo, la fila ya lo muestra');
      expect(hit('angela', 'dahon').evidence, isEmpty);
    });

    test('la foto completa la ficha, sin tapar lo que anotó el taller', () {
      final facts = bikeSearchFacts(
          {'brakeType': 'hydraulic_disc'}, {'brakes': 'rim', 'material': 'x'});
      expect(facts, {'brakeType': 'hydraulic_disc', 'material': 'x'});
    });
  });
}
