import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

import 'file_download.dart';

/// Entrega un PDF como lo espera cada equipo: en el computador abre el panel de
/// guardado en Descargas; en el teléfono, la hoja de compartir; en la página
/// web, la descarga del navegador.
///
/// Estaba copiado en cuatro pantallas que preguntaban por el sistema con
/// `Platform`, que en la web no existe: bajar una factura desde la página
/// terminaba en «Error al generar PDF» (2026-12-26).
Future<FileDownloadResult> saveOrSharePdf({
  required Uint8List bytes,
  required String fileName,
}) async {
  if (_isDesktopApp) {
    return downloadFile(
      bytes: bytes,
      fileName: fileName,
      mimeType: 'application/pdf',
      promptForLocation: true,
    );
  }
  await Printing.sharePdf(bytes: bytes, filename: fileName);
  return const FileDownloadResult.handedToBrowser();
}

bool get _isDesktopApp =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };
