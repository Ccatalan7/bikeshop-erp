import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/service_wizard_service.dart';

// El resumen de un servicio guiado queda escrito en la línea del trabajo: se
// lee en palabras y no repite lo que nadie ha mirado (2026-12-17).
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
      'Ancho caja pedalier: 70 · Síntoma principal: Juego',
    );
  });

  test('un valor de la ficha que la pregunta ya no ofrece va en palabras', () {
    expect(
      summary({'spindle_interface': 'square_taper'}),
      'Interfaz del eje: Cuadrado (sin confirmar JIS/ISO)',
    );
    expect(
      summary({'spindle_interface': 'square_jis'}),
      'Interfaz del eje: Cuadrado JIS',
    );
  });
}
