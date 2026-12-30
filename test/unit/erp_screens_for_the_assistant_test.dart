import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/navigation/settings_destinations.dart';
import 'package:vinabike_erp/shared/widgets/toolbar_tool_presentation.dart';

/// El asistente sabe dónde está cada pantalla porque el menú se lo dice.
///
/// El 2026-12-25 contestó «no pude confirmar en qué menú está la pantalla»
/// sobre una de Configuración: leía la base, y el menú vive en la app. Su mapa
/// sale de los mismos títulos que ve la persona, y si uno cambia esta prueba
/// falla hasta rehacerlo:
///
///   ERP_SCREENS=update flutter test test/unit/erp_screens_for_the_assistant_test.dart
void main() {
  final file = File('supabase/functions/_shared/ai_agent/erp_screens.ts');

  test('el mapa del asistente es el menú de hoy', () {
    final expected = _fileFor(_screens());
    if (Platform.environment['ERP_SCREENS'] == 'update') {
      file.writeAsStringSync(expected);
    }
    expect(
      file.existsSync() ? file.readAsStringSync() : '',
      expected,
      reason: 'Cambió el menú: ERP_SCREENS=update flutter test '
          'test/unit/erp_screens_for_the_assistant_test.dart',
    );
  });

  test('trae todos los módulos, Configuración y la barra derecha', () {
    final screens = _screens();
    for (final part in [
      'Taller: ',
      'Inventario: ',
      'RR.HH.: ',
      'Sitio web: ',
      'Configuración: ',
      'Barra derecha: ',
      'Horario de atención (Semana, días cerrados y dónde se muestra)',
      'Conciliación bancaria',
      'Nóminas',
    ]) {
      expect(screens, contains(part));
    }
  });
}

String _fileFor(String screens) => '''
// Las pantallas del ERP con el nombre que ve la persona, para que el asistente
// diga dónde está cada cosa. Sale del menú de la app y no se edita a mano:
//   ERP_SCREENS=update flutter test test/unit/erp_screens_for_the_assistant_test.dart
export const ERP_SCREENS = `$screens`;
''';

String _screens() {
  final source = File('lib/shared/widgets/main_layout.dart').readAsStringSync();
  final item = RegExp(r"MenuSubItem\(([^()]*)title:\s*'([^']+)'([^()]*)\)");

  List<String> titlesOf(String list) {
    final body = RegExp(
      'const List<MenuSubItem> $list = \\[(.*?)\\n\\];',
      dotAll: true,
    ).firstMatch(source)!.group(1)!;
    return [
      for (final match in item.allMatches(body))
        if (!match.group(0)!.contains('isHeader: true')) match.group(2)!,
    ];
  }

  final lines = <String>[];
  for (final module in RegExp(
    r"AppDestinationModule\(\s*key:[^,]+,\s*title:\s*'([^']+)',.*?items:\s*(?:const )?(\w+|\[)",
    dotAll: true,
  ).allMatches(source)) {
    final title = module.group(1)!;
    final titles = switch (module.group(2)!) {
      '[' => <String>[title],
      'visibleHrItems' => <String>[
          ...titlesOf('_hrManagementMenuItems'),
          'Nóminas',
        ],
      final list => titlesOf(list),
    };
    lines.add(
      titles.length == 1 && titles.single == title
          ? title
          : '$title: ${titles.join(' · ')}',
    );
  }

  String withDescription(String title, String description) =>
      '$title ($description)';

  lines
    ..add(
      'Configuración: ${[
        for (final section in kSettingsSections)
          for (final page in section.pages)
            withDescription(page.title, page.description),
      ].join(' · ')}',
    )
    ..add(
      'Barra derecha: ${[
        for (final tool in toolbarToolPresentationCatalog.values)
          if (!tool.isBeingTried)
            tool.description == null
                ? tool.title
                : withDescription(tool.title, tool.description!),
      ].join(' · ')}',
    );
  return lines.join('\n');
}
