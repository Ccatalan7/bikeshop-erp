import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/layer_rect.dart';

void main() {
  testWidgets('el lugar sale en las medidas de la capa, no de la ventana',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final layer = GlobalKey();
    final button = GlobalKey();

    // La ventana de 800 con el ERP al 80 %: por dentro mide 1000.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FittedBox(
          child: SizedBox(
            key: layer,
            width: 1000,
            height: 600,
            child: Stack(
              children: [
                Positioned(
                  left: 500,
                  top: 300,
                  child: SizedBox(key: button, width: 120, height: 40),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    RenderBox box(GlobalKey key) =>
        key.currentContext!.findRenderObject()! as RenderBox;
    expect(
      rectInLayer(box(button), box(layer)),
      const Rect.fromLTWH(500, 300, 120, 40),
    );
    // Lo que salía antes: el origen achicado y el tamaño no.
    expect(
      box(button).localToGlobal(Offset.zero) & box(button).size,
      const Rect.fromLTWH(400, 240, 120, 40),
    );
  });

  test('nadie mide para abrir algo sin decir en qué capa', () {
    // Aquí sí va la ventana: el menú Compartir del sistema, una vista nativa,
    // el mouse, y la tienda, que no cambia de escala.
    const window = {
      'lib/shared/utils/file_share_types.dart',
      'lib/shared/widgets/scroll_selection.dart',
      'lib/shared/widgets/webview_module_page.dart',
      'lib/shared/widgets/workspace_tab_bar.dart',
      'lib/dev/agent_input.dart',
    };
    final bare = RegExp(r'localToGlobal\(\s*Offset\.zero\s*,?\s*\)');
    final wrong = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File ||
          !file.path.endsWith('.dart') ||
          file.path.startsWith('lib/public_store/') ||
          window.contains(file.path)) {
        continue;
      }
      final source = file.readAsStringSync();
      for (final match in bare.allMatches(source)) {
        final before = source.substring(
          (match.start - 60).clamp(0, match.start),
          match.start,
        );
        if (before.contains('globalToLocal(')) continue;
        wrong.add('${file.path}:'
            '${'\n'.allMatches(source.substring(0, match.start)).length + 1}');
      }
    }
    expect(wrong, isEmpty, reason: 'usar rectInLayer: ${wrong.join('\n')}');
  });
}
