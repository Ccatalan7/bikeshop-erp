import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui';

import 'package:mime/mime.dart';
import 'package:web/web.dart' as web;

import '../services/device_identity.dart';
import 'file_download_web.dart';
import 'file_share_types.dart';

/// El navegador de un teléfono también abre el menú Compartir del sistema: en un
/// iPhone, de ahí salen WhatsApp, «Imprimir» y «Guardar en Archivos». El de un
/// computador descarga, que es lo que se espera ahí.
bool get canShareFiles =>
    debugCanShareFilesOverride ?? (DeviceIdentity.isPhone && _takesFiles);

final bool _takesFiles = _accepts([
  web.File(<web.BlobPart>[].toJS, 'a.pdf',
      web.FilePropertyBag(type: 'application/pdf')),
]);

bool _accepts(List<web.File> files) {
  final navigator = web.window.navigator;
  if (!(navigator as JSObject).has('canShare')) return false;
  try {
    return navigator.canShare(web.ShareData(files: files.toJS));
  } catch (_) {
    return false;
  }
}

/// Entrega [files] al menú Compartir del teléfono.
///
/// El navegador sólo lo abre desde un toque reciente, y armar un PDF puede tomar
/// más que eso: ahí, o si no recibe ese tipo de archivo, se descargan. La persona
/// nunca queda sin su archivo.
Future<FileShareOutcome> shareFiles({
  required List<ShareableFile> files,
  Rect? origin,
  String? subject,
}) async {
  if (!canShareFiles || files.isEmpty) return FileShareOutcome.unavailable;
  String typeOf(ShareableFile file) =>
      file.mimeType ??
      lookupMimeType(file.fileName) ??
      'application/octet-stream';
  final sent = [
    for (final file in files)
      web.File([file.bytes.toJS].toJS, file.fileName,
          web.FilePropertyBag(type: typeOf(file))),
  ];
  if (_accepts(sent)) {
    try {
      await web.window.navigator
          .share(subject == null
              ? web.ShareData(files: sent.toJS)
              : web.ShareData(files: sent.toJS, title: subject))
          .toDart;
      return FileShareOutcome.shared;
    } catch (error) {
      if (_nameOf(error) == 'AbortError') return FileShareOutcome.dismissed;
    }
  }
  for (final file in files) {
    await downloadFile(
        bytes: file.bytes, fileName: file.fileName, mimeType: typeOf(file));
  }
  return FileShareOutcome.shared;
}

String _nameOf(Object error) {
  try {
    return (error as JSObject).getProperty<JSString?>('name'.toJS)?.toDart ??
        '';
  } catch (_) {
    return '';
  }
}
