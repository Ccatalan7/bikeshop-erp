import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Lee los códigos que una pistola teclea en la ficha de producto.
///
/// La pistola escribe como un teclado muy rápido y la ficha la escucha
/// siempre, también con el cursor dentro de un campo. Una persona que teclea
/// rápido da ráfagas iguales: así quedaron «man», «REN», «USB» y «ámara» de
/// código de barras en seis productos (2026-12-15), pedazos del nombre que
/// alguien escribía. Con el cursor en un campo sólo cuenta lo que parece un
/// código de fábrica: ocho o más letras y números de corrido, cuatro de ellos
/// números. Todos los códigos buenos que había ese día lo cumplen.
class ProductCodeScanReader {
  ProductCodeScanReader(this.onCode);

  final void Function(String code) onCode;

  static const Duration _gap = Duration(milliseconds: 100);
  static final RegExp _digit = RegExp('[0-9]');
  static final RegExp _factoryCode = RegExp(r'^[A-Za-z0-9]{8,}$');
  static final RegExp _control = RegExp(r'[\x00-\x1F\x7F]');

  final StringBuffer _burst = StringBuffer();
  bool _inField = false;
  Timer? _end;

  /// Si la ráfaga [text] es un código. [inField] es con el cursor en un campo.
  static bool isCode(String text, {required bool inField}) => inField
      ? _factoryCode.hasMatch(text) && _digit.allMatches(text).length >= 4
      : text.length >= 3;

  void handle(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    _end?.cancel();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _finish();
      return;
    }
    final inField = _fieldHasFocus;
    final keyboard = HardwareKeyboard.instance;
    final character = event.character ?? '';
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        _control.hasMatch(character) ||
        (inField && character == ' ')) {
      // Borrar, un atajo o un espacio entre palabras: es una persona.
      _forget();
      return;
    }
    if (character.trim().isNotEmpty) {
      _burst.write(character.trim());
      _inField = _inField || inField;
    }
    if (_burst.isNotEmpty) _end = Timer(_gap, _finish);
  }

  void dispose() => _forget();

  void _finish() {
    final text = _burst.toString();
    final inField = _inField;
    _forget();
    if (isCode(text, inField: inField)) onCode(text);
  }

  void _forget() {
    _end?.cancel();
    _burst.clear();
    _inField = false;
  }

  static bool get _fieldHasFocus {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !focused.mounted) return false;
    return focused.widget is EditableText ||
        focused.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}
