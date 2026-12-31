import 'dart:async';
import 'dart:typed_data';

import 'package:vinabike_erp/modules/messaging/services/spoken_draft.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_voice_recorder.dart';

/// Un micrófono que no oye nada: graba lo que la prueba le diga.
class FakeVoiceRecorder extends ChatVoiceRecorderController {
  bool _on = false;
  Duration _time = Duration.zero;
  String? _why;

  /// Por qué no parte. Nulo: parte.
  String? refuses;

  /// Mientras el equipo pide el permiso.
  Completer<void>? asking;

  /// Lo que queda grabado. Nulo: demasiado corto.
  Uint8List? hears = Uint8List.fromList([1, 2, 3]);
  int starts = 0, cancels = 0;

  @override
  bool get isRecording => _on;
  @override
  Duration get elapsed => _time;
  @override
  String? get error => _why;

  @override
  Future<bool> start() async {
    starts++;
    await asking?.future;
    _why = refuses;
    _on = refuses == null;
    _time = Duration.zero;
    notifyListeners();
    return _on;
  }

  /// Pasa el tiempo.
  void runs(Duration time) {
    _time = time;
    notifyListeners();
  }

  /// Llega al tope y se detiene sola.
  void ends() {
    _on = false;
    notifyListeners();
  }

  @override
  Future<ChatVoiceNote?> stop() async {
    _on = false;
    notifyListeners();
    final bytes = hears;
    return bytes == null
        ? null
        : ChatVoiceNote(bytes: bytes, fileName: 'nota.m4a', duration: _time);
  }

  @override
  Future<void> cancel() async {
    cancels++;
    _on = false;
    notifyListeners();
  }
}

/// Escribe lo que la prueba diga que se dijo.
class FakeSpokenTextService extends SpokenTextService {
  FakeSpokenTextService(this.says);

  String says;
  Object? error;

  /// Mientras se escribe.
  Completer<void>? writing;
  final asked = <(String, int)>[];

  @override
  Future<String> read(Uint8List audio, {required String place}) async {
    asked.add((place, audio.length));
    await writing?.future;
    if (error case final error?) throw error;
    return says;
  }
}

/// El micrófono y quien escribe, puestos para una prueba.
({List<FakeVoiceRecorder> recorders, FakeSpokenTextService service})
    installFakeVoice(String says) {
  final recorders = <FakeVoiceRecorder>[];
  final service = FakeSpokenTextService(says);
  SpokenDraft.reset();
  SpokenDraft.newRecorder = () {
    final recorder = FakeVoiceRecorder();
    recorders.add(recorder);
    return recorder;
  };
  SpokenTextService.shared = service;
  return (recorders: recorders, service: service);
}
