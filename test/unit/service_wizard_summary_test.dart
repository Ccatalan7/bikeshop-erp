import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/service_answer_copy.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/services/service_wizard_service.dart';

// El resumen de un servicio guiado queda escrito en la línea del trabajo, y de
// ahí pasa al presupuesto y a la factura del cliente: se lee en palabras, como
// un dato y no como la pregunta, y no repite lo que nadie ha mirado.
void main() {
  ServiceProfileQuestion question(
    String key,
    String label, [
    Map<String, String> options = const {},
  ]) =>
      ServiceProfileQuestion(
        id: key,
        key: key,
        label: label,
        questionType: 'single_select',
        isRequired: false,
        isAdvanced: false,
        options: [
          for (final option in options.entries)
            ServiceQuestionOption(value: option.key, label: option.value),
        ],
        sortOrder: 0,
      );

  final questions = [
    question('bb_shell_width_mm', 'Ancho caja pedalier'),
    question('spindle_interface', 'Interfaz del eje',
        const {'square_jis': 'Cuadrado JIS'}),
    question('symptom', 'Síntoma principal', const {'play': 'Juego'}),
  ];

  String summary(Map<String, dynamic> answers) =>
      ServiceWizardService.buildSummary(answers, questions);

  test('lo que la ficha no sabe no se escribe', () {
    expect(
      summary({
        'bb_shell_width_mm': '70',
        'spindle_interface': 'unknown',
        'symptom': 'play',
      }),
      'Ancho de la caja: 70 mm · Síntoma: juego',
    );
  });

  test('un valor de la ficha que la pregunta ya no ofrece va en palabras', () {
    expect(
      summary({'spindle_interface': 'square_taper'}),
      'Eje del motor: Cuadrado (sin confirmar JIS/ISO)',
    );
    expect(
      summary({'spindle_interface': 'square_jis'}),
      'Eje del motor: Cuadrado JIS',
    );
  });

  test('va como dato, sin la pregunta ni lo que no se hace', () {
    final drivetrain = [
      question('front_chainring_count', 'Platos delanteros', {'3': '3 platos'}),
      question('rear_cog_count', 'Piñones traseros', {'9': '9 piñones'}),
      question('freehub_type', 'Núcleo', {'shimano_hg': 'Shimano HG'}),
      question('derailleurs', '¿Qué desviadores?',
          {'rear': 'Trasero', 'front': 'Delantero'}),
      question('cable_condition', 'Estado de piolas y fundas',
          {'high_friction': 'Alta fricción / recorrido duro'}),
      question('include_housing', '¿Incluye funda de cables?'),
      question('derailleur_check', '¿Revisar derailleur?'),
    ];
    expect(
      ServiceWizardService.buildSummary({
        'front_chainring_count': '3',
        'rear_cog_count': '9',
        'freehub_type': 'shimano_hg',
        'derailleurs': ['rear', 'front'],
        'cable_condition': 'high_friction',
        'include_housing': true,
        'derailleur_check': false,
      }, drivetrain),
      'Platos: 3 · Piñones: 9 · Núcleo: Shimano HG · '
      'Desviadores: delantero y trasero · Piolas y fundas: duras · '
      'Cambio de funda: sí',
    );
  });

  test('el nombre no se repite en la respuesta', () {
    expect(
      ServiceWizardService.buildSummary({
        'axle_type': 'thru_axle_12',
        'symptom': ['rubbing', 'low_power', 'noise'],
        'fluid_type': 'aceite_mineral',
      }, [
        question('axle_type', 'Tipo de eje', {
          'thru_axle_12': 'Eje pasante 12 mm',
        }),
        question('symptom', 'Síntomas observados', {
          'noise': 'Ruido',
          'rubbing': 'Roce constante',
          'low_power': 'Poca potencia',
        }),
        question('fluid_type', 'Líquido de freno'),
      ]),
      'Eje: pasante 12 mm · Síntoma: roce constante, poca potencia y ruido · '
      'Líquido: aceite mineral',
    );
  });

  test('una pregunta nueva pierde los signos aunque nadie la haya nombrado',
      () {
    expect(
      ServiceWizardService.buildSummary(
          {'algo_nuevo': true}, [question('algo_nuevo', '¿Engrasar cables?')]),
      'Engrasar cables: sí',
    );
  });

  test('cada pregunta que hace el taller tiene su nombre', () {
    final live = (jsonDecode(File(
                'test/fixtures/bike_workshop/live_service_questions_2026-09-27.json')
            .readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final unnamed = {
      for (final row in live)
        if (serviceAnswerText('${row['key']}', 'algo',
                question: 'sin nombre', labelOf: (raw) => raw)!
            .startsWith('sin nombre'))
          row['key'],
    };
    expect(unnamed, isEmpty);
  });

  test('la mirada rápida del trabajo la sigue separando de lo que se escribió',
      () {
    final line = ServiceWizardService.buildSummary({
      'derailleurs': ['rear'],
      'include_housing': true,
    }, [
      question('derailleurs', '¿Qué desviadores?', {'rear': 'Trasero'}),
      question('include_housing', '¿Incluye funda de cables?'),
    ]);
    final (:note, :given) = jobLineNote('$line\nEngrasar el eje',
        answers: const {'include_housing': true});
    expect(given, ['Desviadores: trasero', 'Cambio de funda: sí']);
    expect(note, 'Engrasar el eje');
  });
}
