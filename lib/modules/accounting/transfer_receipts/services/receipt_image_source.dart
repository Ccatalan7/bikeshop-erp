import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';

import 'transfer_receipt_service.dart';

// De dónde sale la imagen de un comprobante en el computador: elegida o soltada
// encima. Lo que se comparte desde el teléfono llega por su propio menú.

const _extensions = ['jpg', 'jpeg', 'png', 'webp', 'pdf'];

/// Una foto o un PDF del equipo.
Future<ReceiptImage?> pickReceiptImage() async {
  final result = await FilePicker.platform.pickFiles(
    withData: true,
    type: FileType.custom,
    allowedExtensions: _extensions,
  );
  final file = result?.files.firstOrNull;
  final bytes = file?.bytes;
  return file == null || bytes == null
      ? null
      : (
          bytes: bytes,
          name: file.name,
          mimeType: lookupMimeType(file.name, headerBytes: bytes) ?? '',
        );
}

/// El primero de los archivos soltados que puede ser un comprobante.
Future<ReceiptImage?> droppedReceiptImage(List<XFile> files) async {
  for (final file in files) {
    final dot = file.name.lastIndexOf('.');
    if (dot < 0 ||
        !_extensions.contains(file.name.substring(dot + 1).toLowerCase())) {
      continue;
    }
    final bytes = await file.readAsBytes();
    return (
      bytes: bytes,
      name: file.name,
      mimeType: lookupMimeType(file.name, headerBytes: bytes) ?? '',
    );
  }
  return null;
}
