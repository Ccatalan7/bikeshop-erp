import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:vinabike_erp/shared/services/deferred_load_failure.dart';
import 'package:vinabike_erp/shared/services/pdf_parser_service.dart';

/// El lector de PDF se carga recién al leer una factura (`pdf_text.dart`).
void main() {
  Future<PDFExtractionResult> read(pw.Document document) async {
    final folder = Directory.systemTemp.createTempSync('pdf_parser');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/x.pdf')
      ..writeAsBytesSync(await document.save());
    return PDFParserService().extractTextFromPDF(file.path);
  }

  test('lee las letras de un PDF, página por página', () async {
    final document = pw.Document();
    for (final line in ['Factura 1234 de repuestos', 'Total 119.000 con IVA']) {
      document.addPage(pw.Page(
        build: (_) => pw.Column(children: [pw.Text(line), pw.Text(line)]),
      ));
    }
    final result = await read(document);
    expect(result.isDirect, isTrue);
    expect(result.pageCount, 2);
    final text = result.text.split(RegExp(r'\s+')).join(' ');
    expect(text, contains('Factura 1234 de repuestos'));
    expect(text.indexOf('Factura'), lessThan(text.indexOf('Total 119.000')));
  });

  test('uno sin letras queda como escaneado', () async {
    final document = pw.Document()..addPage(pw.Page(build: (_) => pw.Text('')));
    final result = await read(document);
    expect(result.isScanned, isTrue);
    expect(result.pageCount, 1);
  });

  // Con el lector sin bajar decía «Este PDF parece ser escaneado» de una factura
  // que se lee bien, y el gasto rápido la mandaba a leer pagando (2026-12-30).
  test('en la web, sin el lector no dice que es un escaneo', () async {
    final document = pw.Document()
      ..addPage(pw.Page(build: (_) => pw.Text('Factura 1234')));
    final reader = PDFParserService(
      loadReader: () => Future.error(
        const _NotLoaded('main.dart.js_9.part.js failed: [object Event]'),
      ),
    );
    await expectLater(
      reader.parseInvoiceFromBytes(await document.save()),
      throwsA(isA<DeferredPartMissing>().having(
        (error) => '$error',
        'lo que se lee',
        'Esta parte del ERP no se cargó: revisa la conexión',
      )),
    );
  });
}

/// Lo que lanza dart2js cuando un pedazo no baja.
class _NotLoaded implements Exception {
  const _NotLoaded(this.message);

  final String message;

  @override
  String toString() => "DeferredLoadException: 'Loading $message'";
}
