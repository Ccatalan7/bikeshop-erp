import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

/// El texto de cada página de un PDF que trae letras, no una foto de ellas.
///
/// El lector pesa 0,9 MB de programa y sólo hace falta al leer una factura. En
/// la web se baja recién ahí (`pdf_text_web.dart`): antes lo bajaba quien abría
/// cualquier área del ERP (2026-12-30). En lo demás viene con la app
/// (`pdf_text_bundled.dart`), porque una descarga no termina en el reloj falso
/// de `testWidgets`.
List<String> pdfPageTexts(Uint8List bytes) {
  final document = PdfDocument(inputBytes: bytes);
  try {
    final reader = PdfTextExtractor(document);
    return [
      for (var page = 0; page < document.pages.count; page++)
        reader.extractText(startPageIndex: page, endPageIndex: page),
    ];
  } finally {
    document.dispose();
  }
}

int pdfPageCount(Uint8List bytes) {
  final document = PdfDocument(inputBytes: bytes);
  try {
    return document.pages.count;
  } finally {
    document.dispose();
  }
}
