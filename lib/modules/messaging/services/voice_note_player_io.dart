import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import 'voice_note_player.dart';

class PlatformVoiceNotePlayer implements VoiceNotePlayer {
  final AudioPlayer _player = AudioPlayer();

  @override
  Stream<Duration> get onDuration => _player.onDurationChanged;
  @override
  Stream<Duration> get onPosition => _player.onPositionChanged;
  @override
  Stream<void> get onComplete => _player.onPlayerComplete;
  @override
  Stream<bool> get onPlaying =>
      _player.onPlayerStateChanged.map((state) => state == PlayerState.playing);

  @override
  void allow() {}

  @override
  Future<void> setSource({
    String? path,
    required Uint8List bytes,
    required String mimeType,
  }) =>
      _player.setSource(path == null
          ? BytesSource(bytes, mimeType: mimeType)
          : DeviceFileSource(path));

  @override
  Future<void> resume() => _player.resume();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> dispose() => _player.dispose();
}
