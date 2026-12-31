import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:vinabike_erp/shared/services/voice_dictation.dart';

/// El dictado cuando el equipo no lo da: un iPhone en su navegador, o un
/// navegador sin permiso.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => VoiceDictation.debugByKeyboard = null);

  late TextEditingController text;
  late FocusNode focus;
  late _Browser speech;
  late List<String> problems;
  late VoiceDictation voice;

  setUp(() {
    text = TextEditingController();
    focus = FocusNode();
    speech = _Browser();
    problems = [];
    voice = VoiceDictation(
      controller: text,
      focus: focus,
      onDone: () {},
      onProblem: problems.add,
      speech: speech,
    );
  });

  test('en el navegador de un iPhone dicta el teclado', () async {
    VoiceDictation.debugByKeyboard = true;
    binding.rootElement; // El foco se pide igual sin un campo en pantalla.
    await voice.toggle();
    expect(voice.onKeyboard, isTrue);
    expect(speech.asked, isEmpty, reason: 'Safari puede quedar oyendo mudo');
    expect(problems, isEmpty);
  });

  test('sin permiso lo dice, aunque el navegador lo marque pasajero', () async {
    await voice.toggle();
    speech.fails('service-not-allowed');
    expect(problems, ['Sin permiso para usar el micrófono']);
    expect(voice.listening, isFalse);
  });

  test('un silencio no es un bloqueo', () {
    for (final code in ['no-speech', 'error_no_match']) {
      expect(VoiceDictation.problemOf(SpeechRecognitionError(code, true)),
          'No se oyó nada');
    }
  });

  test('si el navegador no parte, lo dice y se puede volver a tocar', () async {
    speech.breaks = true;
    await voice.toggle();
    expect(problems, ['No pude iniciar la grabación por voz.']);
    speech.breaks = false;
    await voice.toggle();
    speech.fails('no-speech');
    expect(problems.last, 'No se oyó nada');
  });

  test('en Android la app puede ver el reconocedor del teléfono', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final queries = RegExp(r'<queries>(.*?)</queries>', dotAll: true)
        .firstMatch(manifest)!
        .group(1)!;
    expect(
      queries,
      contains('<action android:name="android.speech.RecognitionService"/>'),
      reason: 'Desde Android 11 un teléfono sólo le muestra a la app lo que '
          'declara; sin esto speech_to_text dice recognizerNotAvailable.',
    );
  });
}

/// El reconocedor como lo da un navegador: sin idiomas, y con sus errores.
class _Browser extends SpeechToText {
  _Browser() : super.withMethodChannel();

  final asked = <String>[];
  bool breaks = false;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    asked.add('initialize');
    return true;
  }

  @override
  Future<List<LocaleName>> locales() async => const [];

  @override
  Future listen({
    SpeechResultListener? onResult,
    Duration? listenFor,
    Duration? pauseFor,
    String? localeId,
    SpeechSoundLevelChange? onSoundLevelChange,
    dynamic cancelOnError = false,
    dynamic partialResults = true,
    dynamic onDevice = false,
    ListenMode listenMode = ListenMode.confirmation,
    dynamic sampleRate = 0,
    SpeechListenOptions? listenOptions,
  }) async {
    asked.add('listen');
    if (breaks) throw StateError('InvalidStateError');
  }

  void fails(String code) =>
      errorListener?.call(SpeechRecognitionError(code, false));
}
