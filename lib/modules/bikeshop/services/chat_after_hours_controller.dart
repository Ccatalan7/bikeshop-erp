import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import 'chat_after_hours_service.dart';

/// Lo que Claude respondió o habría respondido, una sola vez para toda la app:
/// la pestaña del Asistente IA y la página `/taller/claude` muestran la misma
/// lista.
///
/// Se lee al abrir «Respuestas» y cada dos minutos mientras siga a la
/// vista ([attach], [detach]); oculta, no lee nada. La última lectura queda
/// para que volver de un chat no parta en blanco, y nunca se muestra con otra
/// cuenta u otro taller ([scope]).
class ChatAfterHoursController extends ChangeNotifier {
  ChatAfterHoursController({
    ChatAfterHoursService? service,
    this.scope,
    this.refreshEvery = const Duration(minutes: 2),
  }) : _service = service ?? ChatAfterHoursService();

  final ChatAfterHoursService _service;

  /// La cuenta y el taller de la sesión.
  final ErpAuthorityScopeKey? Function()? scope;
  final Duration refreshEvery;

  ChatAfterHoursOverview? _overview;
  ErpAuthorityScopeKey? _owner;
  Object? _loadError;
  ChatAfterHoursMode? _savingMode;
  ChatAfterHoursMode? _savingCover;
  Future<void>? _loading;
  DateTime? _readAt;

  /// Sube con cada cambio de modo: una lectura que partió antes ya es vieja.
  int _revision = 0;
  int _viewers = 0;
  Timer? _timer;
  bool _disposed = false;

  /// Lo leído, si es de esta cuenta y de este taller.
  ChatAfterHoursOverview? get overview {
    final current = scope?.call();
    if (current != null && _owner != null && current != _owner) return null;
    return _overview;
  }

  /// Por qué no hay nada que mostrar, cuando la primera lectura falla.
  Object? get loadError => overview == null ? _loadError : null;

  /// El modo a la vista: el recién elegido mientras se guarda.
  ChatAfterHoursMode? get mode => _savingMode ?? overview?.mode;

  /// Lo mismo, con el taller abierto.
  ChatAfterHoursMode? get coverMode => _savingCover ?? overview?.coverMode;

  bool get savingMode => _savingMode != null || _savingCover != null;

  void attach() {
    _viewers++;
    _timer ??= Timer.periodic(
      refreshEvery,
      (_) => unawaited(refresh(quiet: true)),
    );
    final readAt = _readAt;
    final fresh = overview != null &&
        readAt != null &&
        DateTime.now().difference(readAt) < const Duration(seconds: 20);
    // Fuera del `build` que monta la vista.
    if (!fresh) scheduleMicrotask(() => unawaited(refresh(quiet: true)));
  }

  void detach() {
    _viewers--;
    if (_viewers > 0) return;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh({bool quiet = false}) {
    if (_disposed) return Future.value();
    if (!quiet && _loadError != null) {
      _loadError = null;
      notifyListeners();
    }
    return _loading ??= _read().whenComplete(() => _loading = null);
  }

  Future<void> _read() async {
    final before = scope?.call();
    try {
      ChatAfterHoursOverview overview;
      int revision;
      do {
        revision = _revision;
        overview = await _service.load();
      } while (revision != _revision && !_disposed);
      final after = scope?.call();
      if (_disposed || (before != null && after != before)) return;
      _publish(overview, owner: after);
    } catch (error) {
      if (_disposed || overview != null) return;
      _loadError = error;
      notifyListeners();
    }
  }

  void _publish(ChatAfterHoursOverview overview,
      {ErpAuthorityScopeKey? owner}) {
    _overview = overview;
    _owner = owner;
    _readAt = DateTime.now();
    _loadError = null;
    notifyListeners();
  }

  /// Cambia cómo responde Claude con el taller cerrado. Devuelve el error, si
  /// lo hubo.
  Future<String?> setMode(ChatAfterHoursMode next) => _save(
        next,
        current: overview?.mode,
        hold: (mode) => _savingMode = mode,
        send: _service.setMode,
      );

  /// Con el taller abierto, si nadie contesta.
  Future<String?> setCoverMode(ChatAfterHoursMode next) => _save(
        next,
        current: overview?.coverMode,
        hold: (mode) => _savingCover = mode,
        send: _service.setCoverMode,
      );

  Future<String?> _save(
    ChatAfterHoursMode next, {
    required ChatAfterHoursMode? current,
    required void Function(ChatAfterHoursMode?) hold,
    required Future<ChatAfterHoursOverview> Function(ChatAfterHoursMode) send,
  }) async {
    if (savingMode || current == null || current == next) return null;
    hold(next);
    notifyListeners();
    try {
      final updated = await send(next);
      _revision++;
      hold(null);
      if (!_disposed) _publish(updated, owner: scope?.call());
      return null;
    } catch (error) {
      hold(null);
      if (!_disposed) notifyListeners();
      return ChatAfterHoursService.describeError(error);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
