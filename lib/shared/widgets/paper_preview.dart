import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

/// Un documento del cliente a la vista, con imprimir y compartir abajo.
///
/// Los colores salen del tema: la barra que trae el paquete deja íconos oscuros
/// sobre el color de la marca, y en el teléfono no se distinguen.
class PaperPreview extends StatelessWidget {
  const PaperPreview({super.key, required this.draw, required this.fileName});

  final Future<Uint8List> Function() draw;
  final String fileName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PdfPreview(
      build: (_) => draw(),
      pdfFileName: fileName,
      canChangeOrientation: false,
      canChangePageFormat: false,
      canDebug: false,
      scrollViewDecoration:
          BoxDecoration(color: scheme.surfaceContainerHighest),
      actionBarTheme: PdfActionBarTheme(
        backgroundColor: scheme.surface,
        iconColor: scheme.primary,
        elevation: 0,
        actionSpacing: 24,
        alignment: WrapAlignment.center,
      ),
    );
  }
}
