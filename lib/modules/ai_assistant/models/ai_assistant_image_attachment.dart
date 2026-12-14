import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../../shared/utils/readable_image_bytes.dart';

/// Un pantallazo adjunto a un mensaje del asistente (lienzo aprobado por el
/// dueño el 2026-12-12; base 20261213010000).
///
/// Siempre llega ya reducido por [AIAssistantImageAttachment.fromRaw]: JPEG,
/// lado mayor de hasta [maxEdge] px y menos de [maxBytes]. Así se lee bien un
/// texto de pantalla, pesa unos cientos de KB por la conexión del taller y
/// cabe en lo que acepta el servidor.
@immutable
class AIAssistantImageAttachment {
  const AIAssistantImageAttachment._({
    required this.bytes,
    required this.mediaType,
    required this.width,
    required this.height,
    required this.sha256,
  });

  /// Hasta cuatro por mensaje: lo que muestra el lienzo («2 de 4») y lo que
  /// acepta la base.
  static const int maxPerMessage = 4;

  /// El lado mayor que Claude lee sin volver a reducir.
  static const int maxEdge = 1568;

  /// El tope del servidor y de la base.
  static const int maxBytes = 1024 * 1024;

  final Uint8List bytes;
  final String mediaType;
  final int width;
  final int height;

  /// Hex de los bytes: distingue dos turnos con el mismo texto y otras
  /// imágenes, y es el mismo que calcula el servidor.
  final String sha256;

  /// Lo que viaja al gateway: el tipo y los bytes en base64. El tamaño lo lee
  /// el servidor de la cabecera.
  Map<String, Object?> toWireJson() => <String, Object?>{
        'mediaType': mediaType,
        'data': base64Encode(bytes),
      };

  /// Reduce cualquier imagen que sepa leer `package:image` (PNG, JPEG, WebP,
  /// GIF, BMP…) en un isolate aparte, para que el panel no se trabe. Null si
  /// no es una imagen o no queda bajo el tope.
  static Future<AIAssistantImageAttachment?> fromRaw(Uint8List raw) async {
    if (raw.isEmpty || raw.length > 40 * 1024 * 1024) return null;
    final reduced = await compute(_reduce, await readableImageBytes(raw));
    if (reduced == null) return null;
    return AIAssistantImageAttachment._(
      bytes: reduced.bytes,
      mediaType: 'image/jpeg',
      width: reduced.width,
      height: reduced.height,
      sha256: _hex(reduced.bytes),
    );
  }

  /// Para pruebas: una imagen ya reducida, sin pasar por el isolate.
  @visibleForTesting
  factory AIAssistantImageAttachment.forTest(
    Uint8List bytes, {
    int width = 1568,
    int height = 882,
    String mediaType = 'image/jpeg',
  }) =>
      AIAssistantImageAttachment._(
        bytes: bytes,
        mediaType: mediaType,
        width: width,
        height: height,
        sha256: _hex(bytes),
      );

  static String _hex(Uint8List bytes) => sha256Of(bytes);
}

/// sha256 en hex (expuesto para las pruebas del contrato).
String sha256Of(Uint8List bytes) => sha256.convert(bytes).toString();

class _Reduced {
  const _Reduced(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;
}

_Reduced? _reduce(Uint8List raw) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(raw);
  } catch (_) {
    return null;
  }
  if (decoded == null || decoded.width < 1 || decoded.height < 1) return null;
  // La foto del teléfono trae su giro en el EXIF: se aplica antes de reducir.
  var image = img.bakeOrientation(decoded);
  final longEdge = image.width > image.height ? image.width : image.height;
  if (longEdge > AIAssistantImageAttachment.maxEdge) {
    image = image.width >= image.height
        ? img.copyResize(image,
            width: AIAssistantImageAttachment.maxEdge,
            interpolation: img.Interpolation.average)
        : img.copyResize(image,
            height: AIAssistantImageAttachment.maxEdge,
            interpolation: img.Interpolation.average);
  }
  // JPEG no tiene transparencia: lo transparente queda blanco, no negro.
  if (image.hasAlpha) {
    final flat = img.Image(width: image.width, height: image.height);
    img.fill(flat, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flat, image);
    image = flat;
  }
  for (final quality in const <int>[85, 75, 65, 55]) {
    final encoded = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if (encoded.length <= AIAssistantImageAttachment.maxBytes) {
      return _Reduced(encoded, image.width, image.height);
    }
  }
  return null;
}
