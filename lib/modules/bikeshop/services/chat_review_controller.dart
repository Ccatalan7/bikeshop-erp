import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import 'chat_review_service.dart';
import 'job_parts_service.dart';

/// Lo que Claude registró o propone en los chats, una sola vez para toda la
/// app: la pestaña del Asistente IA y la página `/taller/claude` muestran la
/// misma lista, y lo que se aplica en una se ve en la otra.
///
/// Se lee al abrir cualquiera de las dos y cada dos minutos mientras siga
/// abierta ([attach], [detach]); cerradas, no lee nada. La última lectura
/// queda guardada para que volver de un chat no parta en blanco, y nunca se
/// muestra con otra cuenta u otro taller ([scope]).
class ChatReviewController extends ChangeNotifier {
  ChatReviewController({
    ChatReviewService? service,
    this.scope,
    this.refreshEvery = const Duration(minutes: 2),
  }) : _service = service ?? ChatReviewService();

  final ChatReviewService _service;

  /// La cuenta y el taller de la sesión.
  final ErpAuthorityScopeKey? Function()? scope;
  final Duration refreshEvery;

  ChatReviewOverview? _overview;
  ErpAuthorityScopeKey? _owner;
  Object? _loadError;
  ChatReviewMode? _savingMode;
  final Map<ClaudeActType, bool> _savingActs = {};
  final Map<String, ChatReviewCommand> _running = {};
  Future<void>? _loading;
  DateTime? _readAt;

  /// Sube con cada cambio hecho desde aquí: una lectura que partió antes ya
  /// es vieja y no puede tapar lo recién aplicado.
  int _revision = 0;
  int _viewers = 0;
  Timer? _timer;
  bool _disposed = false;

  /// Lo leído, si es de esta cuenta y de este taller.
  ChatReviewOverview? get overview {
    final current = scope?.call();
    if (current != null && _owner != null && current != _owner) return null;
    return _overview;
  }

  /// Por qué no hay nada que mostrar, cuando la primera lectura falla.
  Object? get loadError => overview == null ? _loadError : null;

  /// El modo a la vista: el recién elegido mientras se guarda.
  ChatReviewMode? get mode => _savingMode ?? overview?.mode;

  /// Si Claude hace eso solo: lo recién elegido mientras se guarda.
  bool actOn(ClaudeAct act) => _savingActs[act.type] ?? act.on;

  /// Lo que espera a una persona: el número de la pestaña.
  int get pendingCount =>
      overview?.items.where((item) => item.needsReview).length ?? 0;

  /// El comando en curso de una acción, o nulo.
  ChatReviewCommand? running(String actionId) => _running[actionId];

  /// Una superficie la muestra: se lee y se mantiene al día.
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
    // Fuera del `build` que monta la superficie.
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
      ChatReviewOverview overview;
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

  void _publish(ChatReviewOverview overview, {ErpAuthorityScopeKey? owner}) {
    _overview = overview;
    _owner = owner;
    _readAt = DateTime.now();
    _loadError = null;
    notifyListeners();
  }

  /// Cambia cómo trabaja Claude. Devuelve el error, si lo hubo.
  Future<String?> setMode(ChatReviewMode next) async {
    if (_savingMode != null || overview == null || overview?.mode == next) {
      return null;
    }
    _savingMode = next;
    notifyListeners();
    try {
      final updated = await _service.setMode(next);
      _revision++;
      _savingMode = null;
      if (!_disposed) _publish(updated, owner: scope?.call());
      return null;
    } catch (error) {
      _savingMode = null;
      if (!_disposed) notifyListeners();
      return ChatReviewService.describeError(error);
    }
  }

  /// Prende o apaga una de las cosas que Claude hace solo. Devuelve el error,
  /// si lo hubo.
  Future<String?> setAct(ClaudeActType type, {required bool on}) async {
    if (_savingActs.containsKey(type) || overview == null) return null;
    _savingActs[type] = on;
    notifyListeners();
    try {
      final updated = await _service.setAct(type, on: on);
      _revision++;
      _savingActs.remove(type);
      if (!_disposed) _publish(updated, owner: scope?.call());
      return null;
    } catch (error) {
      _savingActs.remove(type);
      if (!_disposed) notifyListeners();
      return ChatReviewService.describeError(error);
    }
  }

  /// Aplica, descarta o deshace. Devuelve la acción como quedó, o el error.
  /// Mientras va un comando de una acción no sale otro, se pida desde donde
  /// se pida.
  Future<({ChatReviewItem? item, String? error})> run(
    ChatReviewItem item,
    ChatReviewCommand command,
  ) async {
    if (_running.containsKey(item.id)) return (item: null, error: null);
    _running[item.id] = command;
    notifyListeners();
    try {
      final updated = await _service.command(item.id, command);
      JobPartsService.shared.followHeard(updated);
      _revision++;
      _overview = _overview?.withItem(updated);
      return (item: updated, error: null);
    } catch (error) {
      return (item: null, error: ChatReviewService.describeError(error));
    } finally {
      _running.remove(item.id);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
