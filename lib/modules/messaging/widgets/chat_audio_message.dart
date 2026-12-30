import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/message.dart';
import '../services/chat_media_cache.dart';
import '../services/voice_note_player.dart';

/// A voice note or audio file in the timeline: play/pause, a scrubber, the
/// elapsed and total time, and underneath what it says. The bytes come from
/// the device cache — once per device, then instantly — through the same path
/// as images.
///
/// One player per bubble is fine: a bubble that scrolls out of view is
/// disposed and stops; two notes never play at once because starting one
/// stops the one that was playing.
class ChatAudioMessage extends StatefulWidget {
  const ChatAudioMessage({
    super.key,
    required this.message,
    required this.resolveUrl,
    required this.isMe,
    this.ensurePlayback,
    this.width = 240,
  });

  final Message message;
  final Future<String?> Function() resolveUrl;
  final bool isMe;
  final double width;

  /// Asks the server for the WAV twin of a voice note stored without one and
  /// returns the twin's storage path and a signed URL; `null` when it cannot
  /// be made, and the original plays where the platform can decode it.
  final Future<({String path, String url})?> Function()? ensurePlayback;

  static const Key playKey = Key('chat-audio-play');

  @override
  State<ChatAudioMessage> createState() => _ChatAudioMessageState();
}

class _ChatAudioMessageState extends State<ChatAudioMessage> {
  static _ChatAudioMessageState? _playing;

  final VoiceNotePlayer _player = VoiceNotePlayer();
  final ChatMediaCache _cache = ChatMediaCache.instance;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<bool>? _stateSub;

  Duration _position = Duration.zero;
  Duration? _duration;
  bool _isPlaying = false;
  bool _loading = false;
  bool _failed = false;
  bool _sourceReady = false;

  @override
  void initState() {
    super.initState();
    _durationSub = _player.onDuration.listen((value) {
      if (mounted && value > Duration.zero) setState(() => _duration = value);
    });
    _positionSub = _player.onPosition.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _completeSub = _player.onComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _position = Duration.zero;
      });
    });
    _stateSub = _player.onPlaying.listen((playing) {
      if (mounted) setState(() => _isPlaying = playing);
    });
    final seconds = _declaredSeconds();
    if (seconds != null) _duration = Duration(seconds: seconds);
  }

  int? _declaredSeconds() {
    final raw = widget.message.metadata['duration_seconds'] ??
        widget.message.metadata['durationSeconds'];
    if (raw is num) return raw.round();
    return int.tryParse(raw?.toString() ?? '');
  }

  @override
  void dispose() {
    if (identical(_playing, this)) _playing = null;
    _positionSub?.cancel();
    _durationSub?.cancel();
    _completeSub?.cancel();
    _stateSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  String? get _key => ChatMediaCache.keyFor(widget.message);

  String? _extension() {
    final value = widget.message.metadata['extension']?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<bool> _prepareSource() async {
    if (_sourceReady) return true;
    final key = _key;
    if (key == null) return false;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Voice notes from WhatsApp arrive as OGG/Opus, which Apple players
      // cannot decode; the server stores a WAV twin next to them and points
      // to it here. A note stored without one (before 2026-11-09, or when
      // making it failed) asks for it once; from then on every device finds
      // it in the message.
      var twinKey = _playbackKey();
      var resolveUrl = widget.resolveUrl;
      final ensurePlayback = widget.ensurePlayback;
      if (twinKey == null && _isVoiceNote() && ensurePlayback != null) {
        final twin = await ensurePlayback();
        if (twin != null) {
          twinKey = 'path:${twin.path}';
          resolveUrl = () async => twin.url;
        }
      }
      final playbackKey = twinKey ?? key;
      Uint8List? bytes = await _cache.read(playbackKey);
      bytes ??= await _cache.fetch(
        playbackKey,
        resolveUrl: resolveUrl,
        fileExtension: playbackKey == key ? _extension() : 'wav',
      );
      if (bytes == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _failed = true;
          });
        }
        return false;
      }
      await _player.setSource(
        path: kIsWeb ? null : await _cache.filePath(playbackKey),
        bytes: bytes,
        mimeType: playbackKey == key ? _mimeType() : 'audio/wav',
      );
      _sourceReady = true;
      if (mounted) setState(() => _loading = false);
      return true;
    } catch (error) {
      debugPrint('ChatAudioMessage: no se pudo preparar el audio: $error');
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return false;
    }
  }

  String? _playbackKey() {
    final path = widget.message.metadata['playback_storage_path']?.toString();
    if (path == null || path.trim().isEmpty) return null;
    return 'path:${path.trim()}';
  }

  String? _declaredType() {
    final metadata = widget.message.metadata;
    return (metadata['content_type'] ?? metadata['contentType'])
        ?.toString()
        .split(';')
        .first
        .trim()
        .toLowerCase();
  }

  /// Un navegador no adivina el tipo de lo que se le entrega.
  String _mimeType() {
    final declared = _declaredType();
    if (declared != null && declared.startsWith('audio/')) return declared;
    return switch (_extension()?.toLowerCase()) {
      'm4a' || 'mp4' || 'aac' => 'audio/mp4',
      'ogg' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      _ => 'audio/mpeg',
    };
  }

  /// An OGG/Opus note: the kind that gets a WAV twin.
  bool _isVoiceNote() =>
      _declaredType() == 'audio/ogg' || _extension()?.toLowerCase() == 'ogg';

  Future<void> _toggle() async {
    if (_isPlaying) {
      await _player.pause();
      return;
    }
    _player.allow();
    final ready = await _prepareSource();
    if (!ready || !mounted) return;
    final other = _playing;
    if (other != null && !identical(other, this) && other.mounted) {
      await other._player.pause();
    }
    _playing = this;
    try {
      await _player.resume();
    } catch (error) {
      // Queda lista: el próximo toque parte al tiro.
      debugPrint('ChatAudioMessage: no partió: $error');
    }
  }

  Future<void> _seek(double fraction) async {
    final total = _duration;
    if (total == null || !_sourceReady) return;
    final target = Duration(
      milliseconds: (total.inMilliseconds * fraction).round(),
    );
    await _player.seek(target);
    if (mounted) setState(() => _position = target);
  }

  static String _clock(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = widget.isMe ? scheme.onPrimary : scheme.onSurface;
    final muted = foreground.withValues(alpha: 0.72);
    final total = _duration;
    final progress = total == null || total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final shown = _isPlaying || _position > Duration.zero ? _position : total;
    final words = widget.message.transcript;

    final player = Row(
      children: [
        SizedBox(
          width: 40,
          height: 40,
          child: _loading
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foreground,
                  ),
                )
              : IconButton(
                  key: ChatAudioMessage.playKey,
                  padding: EdgeInsets.zero,
                  tooltip: _failed
                      ? 'No se pudo cargar. Toca para reintentar.'
                      : _isPlaying
                          ? 'Pausar'
                          : 'Reproducir',
                  onPressed: _toggle,
                  icon: Icon(
                    _failed
                        ? Icons.refresh_rounded
                        : _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                    color: foreground,
                    size: 30,
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: foreground,
                  inactiveTrackColor: foreground.withValues(alpha: 0.3),
                  thumbColor: foreground,
                ),
                child: Slider(
                  value: progress,
                  onChanged: _sourceReady ? _seek : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 6, right: 6),
                child: Text(
                  shown == null ? 'Nota de voz' : _clock(shown),
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return SizedBox(
      // Lo que dice necesita más línea que el reproductor.
      width: (words?.length ?? 0) > 48
          ? math.max(widget.width, 300)
          : widget.width,
      child: words == null
          ? player
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                player,
                const SizedBox(height: 4),
                _AudioWords(
                  text: words,
                  doubtful: widget.message.transcriptDoubtful,
                  color: foreground,
                  muted: muted,
                ),
              ],
            ),
    );
  }
}

/// Lo que dice la nota, escrito: en el mesón se lee de un vistazo, sin
/// ponerla a sonar delante de la gente. Una larga muestra el comienzo.
class _AudioWords extends StatefulWidget {
  const _AudioWords({
    required this.text,
    required this.doubtful,
    required this.color,
    required this.muted,
  });

  final String text;
  final bool doubtful;
  final Color color;
  final Color muted;

  @override
  State<_AudioWords> createState() => _AudioWordsState();
}

class _AudioWordsState extends State<_AudioWords> {
  static const int _long = 420;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final long = widget.text.length > _long;
    final touch = switch (theme.platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            maxLines: long && !_open ? 8 : null,
            overflow: long && !_open ? TextOverflow.ellipsis : null,
            style: TextStyle(color: widget.color, fontSize: 14, height: 1.35),
          ),
          if (widget.doubtful)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Puede tener errores',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: widget.muted,
                ),
              ),
            ),
          if (long)
            InkWell(
              onTap: () => setState(() => _open = !_open),
              borderRadius: BorderRadius.circular(6),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: touch ? 48 : 28),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text(
                    _open ? 'Ver menos' : 'Ver todo',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: widget.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
