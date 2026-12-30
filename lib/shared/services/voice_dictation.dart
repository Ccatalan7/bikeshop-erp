import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// El dictado por voz de un campo: escribe mientras oye y avisa al terminar.
///
/// El reconocedor es uno para toda la app y le avisa a quien lo pidió la última
/// vez, así que cada campo vuelve a anotarse antes de escuchar.
class VoiceDictation extends ChangeNotifier {
  VoiceDictation({
    required this.controller,
    required this.focus,
    required this.onDone,
    required this.onProblem,
    SpeechToText? speech,
  }) : _speech = speech ?? SpeechToText() {
    focus.addListener(_onFocus);
  }

  /// En el navegador de un iPhone o un iPad dicta su teclado, que trae micrófono.
  ///
  /// Safari no deja dictar en la página agregada a la pantalla de inicio, que es
  /// la única que recibe avisos (bugs.webkit.org/show_bug.cgi?id=225298), y desde
  /// iOS 26.6 el reconocedor puede quedar escuchando sin decir nada, ni texto ni
  /// error (id=321436).
  static bool get byKeyboard =>
      debugByKeyboard ??
      (kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
  @visibleForTesting
  static bool? debugByKeyboard;

  /// Lo que dice el campo vacío mientras dicta el teclado.
  static const keyboardHint = 'Dicta con el micrófono del teclado';

  final TextEditingController controller;
  final FocusNode focus;

  /// Terminó de oír y algo quedó escrito.
  final VoidCallback onDone;
  final ValueChanged<String> onProblem;
  final SpeechToText _speech;

  bool _ready = false;
  bool _listening = false;
  bool _dictating = false;
  bool _closed = false;
  String _before = '';
  String _heard = '';
  String? _locale;

  bool get listening => _listening;

  /// Se pidió dictar y lo hace el teclado, mientras el campo siga abierto.
  bool get onKeyboard => _onKeyboard;
  bool _onKeyboard = false;

  /// La app Debug se abrió con `open` y pide sus propios permisos de macOS
  /// (`--dart-define=VINABIKE_OWN_PERMISSIONS=true`, 2026-12-04).
  static const _ownsItsPermissions =
      bool.fromEnvironment('VINABIKE_OWN_PERMISSIONS');

  /// Por qué no se puede dictar en este equipo. Nulo si se puede.
  static String? get blockedReason {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      return 'El dictado por voz no está soportado en Linux con este plugin.';
    }

    // Una app Debug lanzada por `flutter run` (VS Code, un terminal) es hija
    // de quien la lanzó, y macOS le pide los permisos a ese proceso: sin sus
    // textos de permiso, cierra la app al pedir el micrófono. La sesión de
    // prueba canónica la abre con `open` (scripts/dev/native_session.sh), así
    // la app pide sus propios permisos, y la compila con esta marca.
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        kDebugMode &&
        !_ownsItsPermissions) {
      return 'En macOS, una sesión Debug lanzada por VS Code o un terminal '
          'no puede pedir permisos de voz. Ábrela con '
          'scripts/dev/native_session.sh start.';
    }

    return null;
  }

  /// El español de Chile, o el que haya.
  static String? pickLocale(List<LocaleName> locales) {
    const preferred = [
      'es_CL',
      'es-CL',
      'es_ES',
      'es-ES',
      'es_MX',
      'es-MX',
      'es_US',
      'es-US',
      'es',
      'en_US',
      'en-US',
    ];
    for (final id in preferred) {
      if (locales.any((locale) => locale.localeId == id)) return id;
    }
    // Un navegador no dice cuáles tiene.
    return locales.firstOrNull?.localeId ?? (kIsWeb ? 'es-CL' : null);
  }

  /// Por qué no se oyó. Los de guion son los del navegador, que los marca todos
  /// como pasajeros aunque falte el permiso.
  static String problemOf(SpeechRecognitionError error) =>
      switch (error.errorMsg) {
        'not-allowed' ||
        'service-not-allowed' ||
        'error_permission' =>
          'Sin permiso para usar el micrófono',
        'audio-capture' => 'No hay micrófono',
        'no-speech' ||
        'error_no_match' ||
        'error_speech_timeout' =>
          'No se oyó nada',
        'network' ||
        'error_network' ||
        'error_network_timeout' =>
          'Sin conexión para dictar',
        _ => error.permanent
            ? 'El reconocimiento de voz fue bloqueado o no está disponible.'
            : 'Hubo un problema al escuchar. Intenta de nuevo.',
      };

  Future<void> toggle() async {
    if (byKeyboard) {
      // Sin esperar nada antes: Safari sólo abre el teclado desde el toque.
      focus.requestFocus();
      _onKeyboard = true;
      return notifyListeners();
    }
    if (blockedReason case final reason?) return onProblem(reason);
    if (_listening) return _speech.stop();
    _speech
      ..statusListener = _onStatus
      ..errorListener = _onError;
    if (!_ready) {
      _ready = await _speech.initialize(onStatus: _onStatus, onError: _onError);
      if (_ready) _locale = pickLocale(await _speech.locales());
    }
    if (_closed) return;
    if (!_ready) {
      return onProblem(
          'No pude habilitar el dictado por voz en este dispositivo.');
    }
    final written = controller.text.trimRight();
    _before = written.isEmpty ? '' : '$written ';
    _heard = '';
    _dictating = true;
    try {
      await _speech.listen(
        onResult: _onResult,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(minutes: 1),
        localeId: _locale,
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (_) {
      // El navegador tira su propio error, no un [ListenFailedException].
      _dictating = false;
      if (!_closed) onProblem('No pude iniciar la grabación por voz.');
      return;
    }
    if (!_dictating) unawaited(_speech.cancel());
  }

  /// Corta sin avisar: lo que llegue tarde ya no cuenta.
  void drop() {
    if (!_dictating && !_listening) return;
    _dictating = false;
    unawaited(_speech.cancel());
    _setListening(false);
  }

  void _onFocus() {
    if (focus.hasFocus || !_onKeyboard) return;
    _onKeyboard = false;
    notifyListeners();
  }

  void _setListening(bool value) {
    if (_closed || _listening == value) return;
    _listening = value;
    notifyListeners();
  }

  void _onStatus(String status) {
    final now = status.toLowerCase() == 'listening';
    _setListening(now);
    if (now || !_dictating) return;
    // El último texto puede llegar después de que deja de oír.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 350), _finish));
  }

  void _onResult(SpeechRecognitionResult result) {
    final words = result.recognizedWords.trim();
    if (!_dictating || words.isEmpty) return;
    _heard = words;
    final text = '$_before$words';
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (result.finalResult) _finish();
  }

  void _finish() {
    if (_closed || !_dictating) return;
    _dictating = false;
    if (_heard.isNotEmpty) onDone();
  }

  void _onError(SpeechRecognitionError error) {
    final wasDictating = _dictating;
    _dictating = false;
    _setListening(false);
    if (_closed || !wasDictating) return;
    onProblem(problemOf(error));
  }

  @override
  void dispose() {
    _closed = true;
    focus.removeListener(_onFocus);
    if (_dictating || _listening) unawaited(_speech.cancel());
    super.dispose();
  }
}
