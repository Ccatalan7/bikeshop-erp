import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/service_answer_copy.dart';

void main() {
  test('cada respuesta dice de qué habla, y no repite el servicio', () {
    // Como se guardó en una mantención de cambio: sin su nombre se leía
    // «1 · 9 · trasero · duras».
    expect(
      shortServiceAnswers([
        'Platos: 1',
        'Piñones: 9',
        'Desviadores: trasero',
        'Piolas y fundas: duras',
        'Cambio de funda: no',
      ]),
      ['1×9', 'desviador trasero', 'piolas y fundas duras'],
    );
    expect(
      shortServiceAnswers([
        'Lubricante: húmedo',
        'Cadena: gastada',
        'Revisión de desviadores: sí',
      ]),
      ['lubricante húmedo', 'cadena gastada', 'revisión de desviadores'],
    );
    expect(
      shortServiceAnswers([
        'Desviadores: delantero y trasero',
        'Núcleo: Shimano HG',
        'Líquido: DOT 4',
        'Perforaciones: 36H',
        'Pistones: 4',
        'Daño del disco: leve',
      ]),
      [
        'los dos desviadores',
        'Shimano HG',
        'DOT 4',
        '36H',
        '4 pistones',
        'daño del disco: leve',
      ],
    );
  });

  test('sin los piñones, los platos se cuentan solos', () {
    expect(shortServiceAnswers(['Platos: 1']), ['1 plato']);
    expect(shortServiceAnswers(['Platos: 3']), ['3 platos']);
    expect(shortServiceAnswers(['Piñones: 8']), ['8 piñones']);
  });

  test('lo que no calza de corrido se dice como se habla', () {
    expect(
      shortServiceAnswers([
        'Aro: 29"',
        'Perforaciones: 36',
        'Eje: pasante 12 mm',
        'Rodamientos: sellados',
        'Pastillas: buen estado',
        'Estado del disco: hay que cambiarlo',
        'Suciedad de los pistones: no tienen',
        'Cubre llanta: falta',
      ], options: const {
        'bearing_system': 'rodamientos_sellados',
        'contamination_level': 'none',
        'rim_tape_condition': 'missing',
      }),
      [
        'aro 29"',
        '36 perforaciones',
        'eje pasante 12 mm',
        'rodamientos sellados',
        'pastillas en buen estado',
        'disco por cambiar',
        'pistones limpios',
        'falta el cubre llanta',
      ],
    );
  });

  // Hasta diciembre de 2026 la línea guardaba la pregunta y la opción enteras:
  // son casi todas las que hay en el taller.
  test('una línea de antes se lee igual que una de hoy', () {
    expect(
      shortServiceAnswers([
        'Platos delanteros: 3 platos',
        'Pinones traseros: 7 piñones',
        'Driver / freehub: Rueda libre roscada',
        '¿Que desviadores?: Trasero, Delantero',
        'Estado cables y fundas: Alta friccion / recorrido duro',
        '¿Incluye funda de cables?: Sí',
      ], options: const {
        'front_chainring_count': '3',
        'rear_cog_count': '7',
        'freehub_type': 'threaded_freewheel',
        'derailleurs': ['rear', 'front'],
        'cable_condition': 'high_friction',
        'include_housing': true,
      }),
      [
        '3×7',
        'piñón a rosca',
        'los dos desviadores',
        'piolas y fundas duras',
        'cambio de funda',
      ],
    );
    expect(
      shortServiceAnswers([
        'Tipo de lubricante: Húmedo (lluvia / barro)',
        'Desgaste de la cadena: Desgastada (0.5-0.75%) - reemplazar pronto',
        '¿Revisar derailleur?: No',
      ], options: const {
        'lube_type': 'wet',
        'chain_wear': 'worn',
        'derailleur_check': false,
      }),
      ['lubricante húmedo', 'cadena gastada'],
    );
    expect(
      shortServiceAnswers([
        'Síntomas observados: Ruido, Vibración, Roce constante',
        'Tipo de eje: Cierre rápido 10 mm (trasero)',
        'Interfaz del eje: square_taper',
      ], options: const {
        'symptom': ['noise', 'vibration', 'rubbing'],
        'axle_type': 'catalog_8a246b8f84c98b2fda1d402e902355a4',
        'spindle_interface': 'square_taper',
      }),
      [
        'ruido, vibración y roce constante',
        'cierre rápido 10 mm',
        'eje cuadrado',
      ],
    );
  });

  test('lo que nadie sabe no se dice', () {
    expect(
      shortServiceAnswers([
        'Interfaz del eje: unknown',
        'Eje: Desconocido / sin confirmar',
        'Cambio de pastillas: no',
      ]),
      isEmpty,
    );
  });

  test('una pregunta que nadie nombró va entera, y lo escrito a mano, igual',
      () {
    expect(
      shortServiceAnswers([
        '¿Engrasar cables?: Sí',
        '¿Color del aceite?: rojo',
        'Traer casco',
      ]),
      ['engrasar cables', 'color del aceite: rojo', 'Traer casco'],
    );
  });

  test('cada pregunta con opciones dice de qué es, o se sabe sola', () {
    final live = (jsonDecode(File(
                'test/fixtures/bike_workshop/live_service_questions_2026-09-27.json')
            .readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    // `V-Brake`, `Shimano HG`, `DOT 4`, `36H`, `juego`, `3 cruces`, `bolas
    // sueltas`. La rueda va aparte, con el lado de la línea.
    const known = {
      'brake_type', 'freehub_type', 'fluid_type', 'hole_count', 'symptom', //
      'build_pattern', 'bearing_system', 'which_wheel',
    };
    final bare = {
      for (final row in live)
        if (row['type'] != 'boolean' && !known.contains(row['key']))
          if (shortServiceAnswers([
                '${serviceAnswerName('${row['key']}', question: '¿?')}: algo',
              ], options: {
                row['key']: 'algo',
              }).single ==
              'algo')
            row['key'],
    };
    expect(bare, isEmpty);
  });
}
