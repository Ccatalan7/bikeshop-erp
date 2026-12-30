import 'dart:typed_data';

import 'voice_note_player_io.dart'
    if (dart.library.js_interop) 'voice_note_player_web.dart' as platform;

/// Lo que hace sonar una nota de voz: el complemento de audio en la app, y el
/// reproductor del navegador en la web.
abstract class VoiceNotePlayer {
  factory VoiceNotePlayer() = platform.PlatformVoiceNotePlayer;

  Stream<Duration> get onDuration;
  Stream<Duration> get onPosition;
  Stream<void> get onComplete;
  Stream<bool> get onPlaying;

  /// Se llama desde el toque, antes de esperar nada: Safari sólo deja sonar lo
  /// que partió en un toque, y bajar la nota toma más que eso.
  void allow();

  /// La nota: su archivo en este equipo, o sus [bytes] con su tipo.
  Future<void> setSource({
    String? path,
    required Uint8List bytes,
    required String mimeType,
  });
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> dispose();
}
