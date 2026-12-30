import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'voice_note_player.dart';

/// El `<audio>` del navegador, sin nada entremedio.
///
/// El complemento lo pasa por un `AudioContext` que arma después de bajar la
/// nota. Safari lo deja suspendido si no nació en un toque, y la nota corre sin
/// que se oiga; además le decía `audio/mpeg` a un WAV.
class PlatformVoiceNotePlayer implements VoiceNotePlayer {
  PlatformVoiceNotePlayer() {
    void on(String event, void Function() act) => _audio.addEventListener(
        event,
        ((web.Event _) {
          if (_url != null) act();
        }).toJS);
    void length() {
      final seconds = _audio.duration;
      // Lo que todavía no se sabe llega como infinito o sin número.
      if (seconds.isFinite) _duration.add(_time(seconds));
    }

    on('loadedmetadata', length);
    on('durationchange', length);
    on('timeupdate', () => _position.add(_time(_audio.currentTime)));
    on('playing', () => _playing.add(true));
    on('pause', () => _playing.add(false));
    on('ended', () {
      _playing.add(false);
      _complete.add(null);
    });
  }

  /// Un WAV de dos muestras en cero.
  static const _silence = 'data:audio/wav;base64,'
      'UklGRigAAABXQVZFZm10IBAAAAABAAEARKwAAIhYAQACABAAZGF0YQQAAAAAAAAA';

  final _audio = web.HTMLAudioElement()..preload = 'auto';
  final _duration = StreamController<Duration>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _complete = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast();

  /// La nota cargada. Nulo: lo que suena es el silencio, y no se cuenta.
  String? _url;
  bool _allowed = false;

  static Duration _time(double seconds) =>
      Duration(milliseconds: (seconds * 1000).round());

  @override
  Stream<Duration> get onDuration => _duration.stream;
  @override
  Stream<Duration> get onPosition => _position.stream;
  @override
  Stream<void> get onComplete => _complete.stream;
  @override
  Stream<bool> get onPlaying => _playing.stream;

  /// Un `<audio>` que sonó una vez en un toque puede sonar después sin otro,
  /// también con otra cosa cargada: por eso el silencio.
  @override
  void allow() {
    if (_allowed) return;
    _allowed = true;
    if (_url != null) return;
    _audio.src = _silence;
    unawaited(_audio.play().toDart.then<void>((_) {}, onError: (_) {
      _allowed = false;
    }));
  }

  @override
  Future<void> setSource({
    String? path,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    _forget();
    final url = web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType)));
    _audio
      ..src = url
      ..load();
    _url = url;
  }

  @override
  Future<void> resume() async {
    await _audio.play().toDart;
  }

  @override
  Future<void> pause() async => _audio.pause();

  @override
  Future<void> seek(Duration position) async =>
      _audio.currentTime = position.inMilliseconds / 1000;

  void _forget() {
    final url = _url;
    _url = null;
    if (url != null) web.URL.revokeObjectURL(url);
  }

  @override
  Future<void> dispose() async {
    _audio.pause();
    _forget();
    _audio.removeAttribute('src');
    await Future.wait([
      _duration.close(),
      _position.close(),
      _complete.close(),
      _playing.close(),
    ]);
  }
}
