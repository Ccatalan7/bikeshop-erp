import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// La tienda compila el editor del sitio, y el editor abre páginas del ERP.
/// Si una de ellas importa `MainLayout`, la tienda se lleva el menú, las
/// bandejas y el chat aunque no los muestre nunca. El 2026-12-15 eso dejó una
/// de sus partes sobre su tope con un cambio en la tabla de trabajos, y la
/// tienda no se publicó. El marco se pide con `ErpFrame`.
void main() {
  final directive = RegExp(
    r"^\s*(?:import|export|part)\s+'([^']+)'([^;]*);",
    multiLine: true,
  );
  const frame = 'lib/shared/widgets/main_layout.dart';
  const barrel = 'lib/shared/routes/erp_routes_barrel.dart';

  List<String> importsOf(String path) {
    final source = File(path).readAsStringSync();
    final folder = Uri.parse(path);
    return [
      for (final match in directive.allMatches(source))
        if (match[1]!.startsWith('package:vinabike_erp/'))
          'lib/${match[1]!.substring('package:vinabike_erp/'.length)}'
        else if (!match[1]!.contains(':'))
          folder.resolve(match[1]!).path,
    ];
  }

  /// Del barril del ERP la tienda sólo usa lo que nombra su `show`; el resto
  /// lo descarta el compilador.
  List<String> editorPages() {
    final layout = File('lib/public_store/widgets/public_store_layout.dart')
        .readAsStringSync();
    final shown =
        RegExp(r"erp_routes_barrel\.dart' deferred as erp\s+show([^;]+);")
            .firstMatch(layout)![1]!
            .split(',')
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toList();
    expect(shown, isNotEmpty);
    final exported = importsOf(barrel);
    return [
      for (final name in shown)
        exported.firstWhere(
          (path) => RegExp('(?:class|enum) $name\\b')
              .hasMatch(File(path).readAsStringSync()),
          orElse: () => fail('$name no está en el barril del ERP'),
        ),
    ];
  }

  test('nada de lo que la tienda compila importa el marco del ERP', () {
    final pending = ['lib/main_store.dart', ...editorPages()];
    final seen = <String>{};
    final importers = <String>[];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      if (path == barrel || !seen.add(path)) continue;
      if (!File(path).existsSync()) continue;
      final imports = importsOf(path);
      if (imports.contains(frame)) importers.add(path);
      pending.addAll(imports);
    }
    expect(seen.length, greaterThan(200), reason: 'el recorrido se cortó');
    expect(importers, isEmpty, reason: 'usar ErpFrame en vez de MainLayout');
    expect(seen, isNot(contains(frame)));
    // El chat del ERP tampoco: la tienda no tiene barra donde abrirlo, y el
    // chat del cliente es otro (`customer_chat_hub_page.dart`).
    expect(
      seen,
      isNot(contains('lib/modules/messaging/widgets/chat_window.dart')),
    );
  });

  test('el ERP instala su marco antes de partir', () {
    final main = File('lib/main.dart').readAsStringSync();
    final install = main.indexOf('ErpFrame.install(');
    expect(install, greaterThan(0));
    expect(install, lessThan(main.indexOf('runApp(const VinabikeApp())')));
    expect(
      File('lib/main_store.dart').readAsStringSync(),
      isNot(contains('ErpFrame.install')),
    );
  });
}
