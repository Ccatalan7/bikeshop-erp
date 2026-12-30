import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../services/device_identity.dart';
import 'file_download.dart';
import 'file_share.dart';

/// Entrega un PDF como lo espera cada equipo: en el computador abre el panel de
/// guardado en Descargas; en el teléfono, la hoja de compartir; en la página
/// web, la descarga del navegador, o la hoja de compartir si es un teléfono.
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
  await sharePdf(bytes: bytes, filename: fileName);
  return const FileDownloadResult.handedToBrowser();
}

/// El menú Compartir del sistema con un PDF. El complemento, en un navegador,
/// sólo lo descarga; el de un teléfono sí tiene el menú.
Future<void> sharePdf({
  required Uint8List bytes,
  required String filename,
}) async {
  if (DeviceIdentity.isPhoneBrowser && canShareFiles) {
    await shareFiles(files: [
      ShareableFile(
          bytes: bytes, fileName: filename, mimeType: 'application/pdf'),
    ]);
    return;
  }
  await Printing.sharePdf(bytes: bytes, filename: filename);
}

/// Manda un PDF a imprimir. Falso si no llegó a la impresora desde aquí.
///
/// En el navegador de un teléfono el complemento abre el PDF en otra pestaña
/// después de armarlo, y Safari bloquea esa pestaña sin avisar: «Imprimir» no
/// hacía nada (2026-12-30). Ahí va al menú Compartir, que trae «Imprimir».
Future<bool> printPdf({
  required FutureOr<Uint8List> Function(PdfPageFormat format) onLayout,
  String name = 'documento',
  PdfPageFormat format = PdfPageFormat.standard,
  bool dynamicLayout = true,
  bool usePrinterSettings = false,
}) async {
  if (!DeviceIdentity.isPhoneBrowser) {
    return Printing.layoutPdf(
      onLayout: onLayout,
      name: name,
      format: format,
      dynamicLayout: dynamicLayout,
      usePrinterSettings: usePrinterSettings,
    );
  }
  await sharePdf(
    bytes: await onLayout(format),
    filename: name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf',
  );
  return false;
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
