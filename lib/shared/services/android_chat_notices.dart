import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// El aviso de cada chat en Android: uno por conversación, con todo lo que
/// falta por leer.
///
/// Lo dibuja el teléfono (`ChatNotice.kt`), con la app abierta, detrás o
/// cerrada. Con la app al frente decide ella si se muestra, porque sabe si ese
/// chat está a la vista, y se lo pide aquí. En las demás plataformas no hace
/// nada.
abstract final class AndroidChatNotices {
  static const _phone = MethodChannel('com.vinabike.erp/chat_notices');

  static bool get areDrawnHere =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// La app se hace cargo de ese mensaje. Si no lo dice, a los dos segundos y
  /// medio el teléfono lo muestra por su cuenta.
  static Future<void> take(String messageId) => _ask('take', messageId);

  /// Lo muestra sin sonar: la app ya lo dijo arriba, con su sonido.
  static Future<void> show(Map<String, dynamic> data) => _ask('show', {
        for (final MapEntry(:key, :value) in data.entries)
          if (value != null) key: '$value',
      });

  /// Se leyó aquí.
  static Future<void> drop(String conversationId) =>
      _ask('drop', conversationId);

  /// Los que ya se leyeron, y hasta qué mensaje: sale sólo el que no trae algo
  /// más nuevo.
  static Future<void> dropRead(Map<String, int> readThrough) =>
      _ask('readAll', readThrough);

  /// Al cerrar la sesión: ni avisos ni nombres de clientes en este teléfono.
  static Future<void> forget() => _ask('forget');

  static Future<void> _ask(String what, [Object? about]) async {
    if (!areDrawnHere) return;
    try {
      await _phone.invokeMethod<void>(what, about);
    } catch (error) {
      debugPrint('ℹ️ El teléfono no respondió «$what»: $error');
    }
  }
}
