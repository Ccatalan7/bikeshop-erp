import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// En el navegador de un teléfono, el complemento de impresión abre el PDF en
/// otra pestaña después de armarlo y Safari la bloquea sin avisar: «Imprimir» no
/// hacía nada (2026-12-30). `pdf_save.dart` sabe qué hacer ahí.
void main() {
  test('todo PDF sale por printPdf, sharePdf o saveOrSharePdf', () {
    const allowed = {
      'lib/shared/utils/pdf_save.dart',
      // Navegadores propios de la app de escritorio.
      'lib/shared/widgets/webview_module_page.dart',
      // La tienda: ahí lo baja un cliente.
      'lib/public_store/pages/order_confirmation_pdf.dart',
    };
    final direct = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !allowed.contains(file.path) &&
            RegExp(r'Printing\.(layoutPdf|sharePdf)\(')
                .hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(direct, isEmpty);
  });
}
