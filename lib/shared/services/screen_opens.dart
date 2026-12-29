import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Cuenta qué pantallas y paneles se abren, para decidir con eso qué va a la
/// vista y qué se guarda (dueño, 2026-12-29; `docs/architecture/que-se-usa.md`).
///
/// Sólo la dirección sin números ni consulta («/taller/pegas/:id») y cuántas
/// veces: ni qué había en ella ni de quién era. Va cada cinco minutos junto; si
/// no llega, se pierde, y nadie se entera. La app de prueba no cuenta: ahí
/// abrimos pantallas nosotros.
class ScreenOpens {
  ScreenOpens(
      {Future<void> Function(Map<String, int> opens)? send, bool? counts})
      : _send = send ?? _sendToBase,
        _counts = counts ?? !kDebugMode;

  static final shared = ScreenOpens();

  static const every = Duration(minutes: 5);

  final Future<void> Function(Map<String, int> opens) _send;
  final bool _counts;
  final Map<String, int> _pending = {};
  Timer? _timer;

  void route(String route) => _note(screenOf(route));

  void panel(String name) => _note('panel:${name.toLowerCase()}');

  void _note(String? screen) {
    if (!_counts || screen == null) return;
    _pending.update(screen, (n) => n + 1, ifAbsent: () => 1);
    _timer ??= Timer(every, _flush);
  }

  Future<void> _flush() async {
    _timer = null;
    final opens = Map.of(_pending);
    _pending.clear();
    try {
      await _send(opens);
    } catch (error) {
      debugPrint('screen opens not counted: $error');
    }
  }

  static Future<void> _sendToBase(Map<String, int> opens) async {
    if (Supabase.instance.client.auth.currentUser == null) return;
    await Supabase.instance.client
        .rpc('note_screen_opens_v1', params: {'p_opens': opens});
  }

  /// «/taller/pegas/3f1c…/edit?tab=2» → «/taller/pegas/:id/edit». `null`: no es
  /// una pantalla que se pueda contar.
  @visibleForTesting
  static String? screenOf(String route) {
    final path = Uri.tryParse(route)?.path ?? '';
    final parts = [
      for (final part in path.split('/'))
        if (part.isNotEmpty)
          // Una palabra es parte de la pantalla; con números o mayúsculas es de
          // quién o de qué.
          RegExp(r'^[a-z]+([_-][a-z]+)*$').hasMatch(part) ? part : ':id',
    ];
    if (parts.isEmpty) return null;
    final screen = '/${parts.join('/')}';
    return screen.length > 80 ? null : screen;
  }
}
