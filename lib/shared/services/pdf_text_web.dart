import 'dart:typed_data';

import 'pdf_text.dart' deferred as pdf;

/// Aquí hay que bajarlo: [load].
Future<void> load() => pdf.loadLibrary();

List<String> pdfPageTexts(Uint8List bytes) => pdf.pdfPageTexts(bytes);

int pdfPageCount(Uint8List bytes) => pdf.pdfPageCount(bytes);
