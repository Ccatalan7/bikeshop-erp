import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/unsaved_work.dart';
import '../widgets/chat_voice_recorder.dart';

/// Escribe lo que alguien del taller dijo (`spoken-text`, 20261231600000). No
/// queda guardado ni el audio ni el texto: el texto vuelve a quien habló.
class SpokenTextService {
  SpokenTextService({SupabaseClient? client}) : _client = client;

  static SpokenTextService shared = SpokenTextService();

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Lo dicho, o vacío si no se entendió nada. Falla si no llegó: el audio sigue
  /// en el equipo y se puede mandar otra vez.
  Future<String> read(Uint8List audio, {required String place}) async {
    final response = await _supabase.functions.invoke(
      'spoken-text',
      body: audio,
      headers: const {'Content-Type': 'audio/mp4'},
      queryParameters: {'place': place},
    ).timeout(const Duration(seconds: 90));
    final data = response.data;
    if (data is! Map || data['text'] is! String) {
      throw StateError('spoken-text did not answer');
    }
    return data['text'] as String;
  }
}

enum SpokenStage {
  /// Nadie está hablando: se escribe, o se revisa lo dicho.
  quiet,
  recording,

  /// La grabación terminó y se está escribiendo.
  writing,

  /// No se pudo escribir. El audio sigue aquí.
  failed,
}

/// Una respuesta que se escribe o se dice, y espera a que la guarden.
///
/// Vive fuera de la pantalla: quien termina de hablar y pasa a otro panel
/// encuentra lo que dijo al volver. Sale con [close], al guardarla.
class SpokenDraft extends ChangeNotifier {
  SpokenDraft._(this.place, this._recorder) {
    _recorder.addListener(_heard);
    UnsavedWork.watch(this, () => _hasSomething, lostAs: () => name);
  }

  /// La de [key], o una nueva. [place] dice de qué parte de la app es; [about], a
  /// qué responde.
  static SpokenDraft of(
    String key, {
    required String place,
    required Object about,
    String? name,
  }) =>
      _open.putIfAbsent(_mine(key), () => SpokenDraft._(place, newRecorder()))
        ..about ??= about
        ..name = name ?? 'Respuesta';

  /// A qué responde la que quedó a medias en [place]: al volver es la que se
  /// muestra, aunque ya toque otra.
  static T? unfinished<T extends Object>(String place) {
    final mine = _mine('');
    for (final MapEntry(:key, value: draft) in _open.entries) {
      if (key.startsWith(mine) && draft.place == place && !draft.isEmpty) {
        if (draft.about case final T about) return about;
      }
    }
    return null;
  }

  /// Hay algo a medias en la de [key].
  static bool isUnfinished(String key) => !(_open[_mine(key)]?.isEmpty ?? true);

  static final Map<String, SpokenDraft> _open = {};

  /// Lo que alguien dejó a medias en el computador del taller es de su cuenta.
  static String _mine(String key) {
    String? account;
    try {
      account = Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      // Sin sesión todavía.
    }
    return '$account $key';
  }

  @visibleForTesting
  static ChatVoiceRecorderController Function() newRecorder =
      ChatVoiceRecorderController.new;

  @visibleForTesting
  static void reset() {
    for (final draft in _open.values.toList()) {
      draft.dispose();
    }
    _open.clear();
  }

  final String place;
  final ChatVoiceRecorderController _recorder;
  final text = TextEditingController();

  /// Cómo se llama lo que se pierde si alguien más pasa a usar el computador.
  String name = 'Respuesta';
  Object? about;

  SpokenStage _stage = SpokenStage.quiet;
  SpokenStage get stage => _stage;

  /// Por qué no se pudo hablar, o qué pasó con lo dicho.
  String? _problem;
  String? get problem => _problem;

  Duration get elapsed => _recorder.elapsed;

  Uint8List? _audio;
  bool _closed = false;

  /// Se pidió el micrófono y el equipo todavía no contesta.
  bool _starting = false;
  bool get isStarting => _starting;

  /// Vale la última grabación: descartar deja sin efecto lo que venga en camino.
  int _turn = 0;

  bool get _hasSomething =>
      _stage != SpokenStage.quiet || text.text.trim().isNotEmpty;

  /// Hay algo escrito, o en camino.
  bool get isEmpty => !_hasSomething;

  void _set(SpokenStage stage, [String? problem]) {
    _stage = stage;
    _problem = problem;
    if (!_closed) notifyListeners();
  }

  void _heard() {
    if (_closed || _stage != SpokenStage.recording) return;
    // Llegó al tope, o el equipo la cortó: lo dicho hasta ahí se escribe.
    if (!_recorder.isRecording) {
      unawaited(done());
      return;
    }
    notifyListeners();
  }

  Future<void> speak() async {
    if (_stage != SpokenStage.quiet || _starting) return;
    // Un micrófono: lo que otra respuesta estaba grabando se escribe.
    for (final other in _open.values) {
      if (other != this) unawaited(other.done());
    }
    final turn = ++_turn;
    _starting = true;
    _set(SpokenStage.quiet);
    final started = await _recorder.start();
    _starting = false;
    if (_closed || turn != _turn) {
      if (started && !_closed) await _recorder.cancel();
      return;
    }
    started
        ? _set(SpokenStage.recording)
        : _set(SpokenStage.quiet, _recorder.error ?? 'No hay micrófono');
  }

  /// Terminó de hablar: se escribe.
  Future<void> done() async {
    if (_stage != SpokenStage.recording) return;
    final turn = _turn;
    _set(SpokenStage.writing);
    final note = await _recorder.stop();
    if (_closed || turn != _turn) return;
    if (note == null) return _set(SpokenStage.quiet, 'No se oyó nada');
    _audio = note.bytes;
    await _write(turn);
  }

  Future<void> retry() async {
    if (_stage != SpokenStage.failed || _audio == null) return;
    await _write(++_turn);
  }

  Future<void> _write(int turn) async {
    _set(SpokenStage.writing);
    try {
      final said = spokenLines(
          await SpokenTextService.shared.read(_audio!, place: place));
      if (_closed || turn != _turn) return;
      _audio = null;
      if (said.isEmpty) return _set(SpokenStage.quiet, 'No se entendió');
      final before = text.text.trimRight();
      final all = before.isEmpty ? said : '$before\n$said';
      text.value = TextEditingValue(
          text: all, selection: TextSelection.collapsed(offset: all.length));
      _set(SpokenStage.quiet);
    } catch (error) {
      debugPrint('[SpokenDraft] $error');
      if (_closed || turn != _turn) return;
      _set(SpokenStage.failed, 'No se pudo escribir');
    }
  }

  /// Bota la grabación. Lo que ya estaba escrito sigue.
  void discard() {
    _turn++;
    _audio = null;
    if (_recorder.isRecording) unawaited(_recorder.cancel());
    _set(SpokenStage.quiet);
  }

  /// La pantalla se fue: lo que se estaba diciendo se escribe igual, y una vacía
  /// no se guarda.
  void leave(String key) {
    if (_closed) return;
    if (_stage == SpokenStage.recording) unawaited(done());
    if (isEmpty) close(key);
  }

  /// Ya se guardó, o no queda nada.
  static void close(String key) => _open.remove(_mine(key))?.dispose();

  @override
  void dispose() {
    _closed = true;
    UnsavedWork.release(this);
    _recorder
      ..removeListener(_heard)
      ..dispose();
    text.dispose();
    super.dispose();
  }
}

final _sentenceEnd = RegExp(r'([.!?…])\s+(?=[¿¡A-ZÁÉÍÓÚÑ0-9])');

/// Una frase por línea: así se lee un paso a paso.
String spokenLines(String said) =>
    said.trim().replaceAllMapped(_sentenceEnd, (match) => '${match[1]}\n');
