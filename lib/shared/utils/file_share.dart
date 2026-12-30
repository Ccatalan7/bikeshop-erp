// Menú «Compartir» del sistema para archivos del ERP.
// En Android, iOS y macOS, y en el navegador de un teléfono.

export 'file_share_types.dart';
export 'file_share_io.dart' if (dart.library.js_interop) 'file_share_web.dart';
