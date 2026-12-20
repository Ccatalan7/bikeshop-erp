import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/shop_manual_service.dart';
import '../../purchases/models/stock_need.dart' show StockSeen;
import '../models/agent_today.dart';
import 'agent_today_service.dart';

/// «Hoy», una sola vez para toda la app: el número del ícono en la barra y la
/// lista del Asistente IA salen de la misma lectura.
///
/// Se lee cada minuto mientras la lista está a la vista ([attach], [detach]) y
/// cada cinco mientras sólo se ve el número ([watch], [unwatch]); con la app
/// en segundo plano no lee. Nunca muestra lo de otra cuenta u otro taller
/// ([scope]). Calcular la lista no gasta un solo token: son reglas en la base.
class AgentTodayController extends ChangeNotifier {
  AgentTodayController({
    AgentTodayService? service,
    ShopManualService? manual,
    this.scope,
    this.visibleEvery = const Duration(minutes: 1),
    this.idleEvery = const Duration(minutes: 5),
  })  : _service = service ?? AgentTodayService(),
        _manual = manual ?? ShopManualService() {
    // Lo que se decide en la pantalla del manual también cambia lo de hoy.
    ShopManualService.changes.addListener(refreshSoon);
  }

  final AgentTodayService _service;
  final ShopManualService _manual;

  /// La cuenta y el taller de la sesión.
  final ErpAuthorityScopeKey? Function()? scope;
  final Duration visibleEvery;
  final Duration idleEvery;

  AgentToday? _today;
  ErpAuthorityScopeKey? _owner;
  Object? _loadError;
  final Set<String> _busy = {};
  Future<void>? _loading;

  /// Sube con cada marca: una lectura que partió antes ya es vieja y no puede
  /// devolver lo que se acaba de sacar.
  int _revision = 0;
  int _reads = 0;

  /// Una recarga real permite volver a preguntar después de un dato obsoleto.
  int get reads => _reads;
  int _viewers = 0;
  int _watchers = 0;
  Timer? _timer;
  Timer? _soon;
  bool _disposed = false;

  String? _welcomeName;
  DateTime? _welcomedAt;

  AgentToday? get today {
    final current = scope?.call();
    if (current != null && _owner != null && current != _owner) return null;
    return _today;
  }

  /// Por qué no hay nada que mostrar, cuando la primera lectura falla.
  Object? get loadError => today == null ? _loadError : null;

  /// Lo que no espera: el número del ícono.
  int get urgentCount => today?.urgent ?? 0;

  bool isBusy(String key) => _busy.contains(key);

  /// Quién acaba de marcar su entrada en este equipo: la lista lo saluda por
  /// su nombre durante la primera hora.
  String? get welcomeName {
    final at = _welcomedAt;
    if (at == null) return null;
    return DateTime.now().difference(at) < const Duration(hours: 1)
        ? _welcomeName
        : null;
  }

  void welcome(String name) {
    _welcomeName = name.trim().split(RegExp(r'\s+')).first;
    _welcomedAt = DateTime.now();
    notifyListeners();
    unawaited(refresh(quiet: true));
  }

  /// La lista está a la vista.
  void attach() {
    _viewers++;
    _schedule();
    if (!_fresh(const Duration(seconds: 15))) {
      // Fuera del `build` que monta la lista.
      scheduleMicrotask(() => unawaited(refresh(quiet: true)));
    }
  }

  void detach() {
    _viewers--;
    _schedule();
  }

  /// El ícono de la barra está a la vista.
  void watch() {
    _watchers++;
    _schedule();
    if (!_fresh(idleEvery)) {
      scheduleMicrotask(() => unawaited(refresh(quiet: true)));
    }
  }

  void unwatch() {
    _watchers--;
    _schedule();
  }

  bool _fresh(Duration age) {
    final readAt = today?.readAt;
    return readAt != null && DateTime.now().difference(readAt) < age;
  }

  Duration? _period;

  void _schedule() {
    final period = _viewers > 0
        ? visibleEvery
        : _watchers > 0
            ? idleEvery
            : null;
    if (period == _period) return;
    _period = period;
    _timer?.cancel();
    // Ya no mira nadie: la lectura que quedó pedida tampoco corre. Al volver
    // a mirar se lee de nuevo si hace falta.
    if (period == null) _soon?.cancel();
    _timer = period == null
        ? null
        : Timer.periodic(period, (_) {
            if (_inBackground) return;
            unawaited(refresh(quiet: true));
          });
  }

  static bool get _inBackground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
  }

  /// Algo cambió en otra pantalla (se terminó un trabajo, salió un mensaje):
  /// se lee en un momento, una sola vez aunque cambien varias cosas.
  void refreshSoon([Duration delay = const Duration(milliseconds: 900)]) {
    if (_disposed || (_viewers <= 0 && _watchers <= 0)) return;
    _soon?.cancel();
    _soon = Timer(delay, () => unawaited(refresh(quiet: true)));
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
      AgentToday read;
      int revision;
      do {
        revision = _revision;
        read = await _service.load();
      } while (revision != _revision && !_disposed);
      final after = scope?.call();
      if (_disposed || (before != null && after != before)) return;
      _today = read;
      _reads++;
      _owner = after;
      _loadError = null;
      notifyListeners();
    } catch (error) {
      if (_disposed) return;
      // Con algo a la vista, una lectura que falla no lo borra: la próxima lo
      // pone al día.
      debugPrint('[AgentToday] read failed: $error');
      if (today != null) return;
      _loadError = error;
      notifyListeners();
    }
  }

  /// El comando de banco ya dejó el comprobante. No se anota una segunda
  /// decisión en Hoy ni se quita otra versión que llegó mientras se respondía.
  Future<void> bankAnswered(
      AgentTodayItem item, Map<String, dynamic> receipt) async {
    final current = today;
    if (_disposed ||
        current == null ||
        !current.items.any((i) => i.key == item.key)) {
      return;
    }
    _revision++;
    _today = current.without(item.key,
        reconciledImport: item.kind == AgentTodayKind.bankQuestion &&
                receipt['until'] == null &&
                item.bank['reason'] != 'target_changed'
            ? item.bank['import_id']?.toString()
            : null);
    notifyListeners();
    refreshSoon();
  }

  /// Si había una lectura en curso, su resultado también debe ser posterior
  /// al reverso del banco.
  Future<void> bankUndone() {
    _revision++;
    return refresh(quiet: true);
  }

  /// Corre lo que hace un botón, uno a la vez por fila, y lee de nuevo.
  Future<T?> run<T>(AgentTodayItem item, Future<T> Function() action) async {
    if (!_busy.add(item.key)) return null;
    notifyListeners();
    try {
      return await action();
    } finally {
      _busy.remove(item.key);
      if (!_disposed) {
        notifyListeners();
        refreshSoon(const Duration(milliseconds: 250));
      }
    }
  }

  /// La acción de la fila abrió otra página: deja de estar ocupada.
  void release(AgentTodayItem item) {
    if (_busy.remove(item.key) && !_disposed) notifyListeners();
  }

  /// Anota la decisión y saca la fila al tiro. Si no se pudo guardar, la fila
  /// vuelve y se devuelve el error.
  Future<Object?> mark(AgentTodayItem item, AgentTodayDecision decision) =>
      markAll([item], decision);

  /// La misma decisión para todo lo de una tarjeta.
  Future<Object?> markAll(
    List<AgentTodayItem> items,
    AgentTodayDecision decision, {
    DateTime? until,
  }) async {
    final before = today;
    final actor = scope?.call();
    if (decision.hidesItem) {
      _revision++;
      for (final item in items) {
        _today = _today?.without(item.key);
      }
      notifyListeners();
    }
    try {
      for (final item in items) {
        if (actor != scope?.call()) {
          throw const AuthorityScopeChangedException();
        }
        await _service.mark(item, decision, until: until);
      }
      _revision++;
      if (decision != AgentTodayDecision.acted) {
        refreshSoon(const Duration(milliseconds: 250));
      }
      return null;
    } catch (error) {
      debugPrint('[AgentToday] mark failed: $error');
      _revision++;
      if (!_disposed && decision.hidesItem && actor == scope?.call()) {
        _today = before;
        notifyListeners();
        refreshSoon();
      }
      return error;
    }
  }

  /// «Volver a abrir»: sale de lo hecho y vuelve a la lista. Devuelve el error.
  Future<Object?> reopen(AgentTodayDone done) async {
    final id = done.reopenId;
    if (id == null || !_busy.add(done.key)) return null;
    notifyListeners();
    try {
      await _service.reopen(id);
      _revision++;
      await refresh(quiet: true);
      return null;
    } catch (error) {
      debugPrint('[AgentToday] reopen failed: $error');
      return error;
    } finally {
      _busy.remove(done.key);
      if (!_disposed) notifyListeners();
    }
  }

  static const String _manualKey = 'manual';

  /// Se está guardando una decisión del manual.
  bool get isDecidingManual => _busy.contains(_manualKey);

  /// «Así es».
  Future<Object?> confirmManual(ShopManualAsk ask) =>
      _decideManual(() => _manual.confirm(ask.id));

  /// Corrige la regla, o contesta la pregunta. [operationKey] es la misma en
  /// cada intento de guardar el mismo texto. Si otro equipo la decidió primero,
  /// devuelve ese error: lo escrito no se pierde callado.
  Future<Object?> writeManual(
    ShopManualAsk ask,
    String text, {
    required String operationKey,
  }) =>
      _decideManual(
        () => ask.isQuestion
            ? _manual.answer(ask.id, text)
            : _manual.save(
                operationKey: operationKey,
                replaces: ask.id,
                body: text,
              ),
        goneIsDone: false,
      );

  /// «Otra».
  Future<Object?> skipManual(ShopManualAsk ask) =>
      _decideManual(() => _manual.skip(ask.id));

  /// Guarda y espera la que sigue: la parte pasa de una a otra sin quedar a
  /// medias. Devuelve el error. Si ya la decidieron en otro equipo, se lee y
  /// no es una falla.
  Future<Object?> _decideManual(
    Future<void> Function() decide, {
    bool goneIsDone = true,
  }) async {
    if (!_busy.add(_manualKey)) return null;
    notifyListeners();
    Object? failure;
    try {
      await decide();
    } catch (error) {
      debugPrint('[AgentToday] manual failed: $error');
      if (!goneIsDone || !ShopManualService.isGone(error)) failure = error;
    }
    if (failure == null && !_disposed) {
      _revision++;
      await refresh(quiet: true);
    }
    _busy.remove(_manualKey);
    if (!_disposed) notifyListeners();
    return failure;
  }

  Future<void> checkShelf(String needKey, StockSeen seen) async {
    await _service.checkShelf(needKey, seen);
    refreshSoon();
  }

  @override
  void dispose() {
    _disposed = true;
    ShopManualService.changes.removeListener(refreshSoon);
    _timer?.cancel();
    _soon?.cancel();
    super.dispose();
  }
}
