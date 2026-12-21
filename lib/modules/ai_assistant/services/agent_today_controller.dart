import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../accounting/bank_reconciliation/services/bank_review_client.dart';
import '../../accounting/services/cash_count_service.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/job_next_step_service.dart';
import '../../bikeshop/services/quick_review_service.dart';
import '../../bikeshop/services/shop_manual_service.dart';
import '../../inventory/services/stock_count_service.dart';
import '../../purchases/models/stock_need.dart' show StockSeen;
import '../../purchases/services/supplier_box_service.dart';
import '../models/agent_today.dart';
import 'agent_today_schedule.dart';
import 'agent_today_service.dart';

/// «Hoy», una sola vez para toda la app: el número del ícono en la barra y la
/// lista del Asistente IA salen de la misma lectura.
///
/// Al abrir, al recibir un aviso o al cruzar un umbral del taller. El reloj
/// de respaldo se detiene aunque la ventana esté a la vista si nadie la usa.
class AgentTodayController extends ChangeNotifier {
  AgentTodayController({
    AgentTodayService? service,
    ShopManualService? manual,
    this.scope,
    this.scopeChanges,
    this.changes,
    AppActivity? activity,
    Duration Function()? remoteJitter,
    DateTime Function() now = DateTime.now,
  })  : _service = service ?? AgentTodayService(),
        _manual = manual ?? ShopManualService(),
        _activity = activity ?? AppActivity.instance,
        _remoteJitter = remoteJitter ?? _randomDelay,
        _now = now;

  final AgentTodayService _service;
  final ShopManualService _manual;
  final AppActivity _activity;
  final DateTime Function() _now;
  final Duration Function() _remoteJitter;
  static final _random = Random();
  static Duration _randomDelay() =>
      Duration(milliseconds: _random.nextInt(10001));
  final ErpAuthorityScopeKey? Function()? scope;
  final Listenable? scopeChanges;
  final Stream<AgentTodaySignal> Function(ErpAuthorityScopeKey)? changes;
  final _local = Listenable.merge([
    JobNextStepService.shared,
    QuickReviewService.changes,
    CashCountService.changes,
    StockCountService.changes,
    SupplierBoxService.changes,
    ShopManualService.changes,
    BankReviewClient.changes,
  ]);

  static const _safety = Duration(minutes: 15);
  static const _iconAge = Duration(minutes: 5);
  static const _listAge = Duration(seconds: 15);
  static const _remoteList = Duration(minutes: 1);
  static const _localDelay = Duration(milliseconds: 900);

  AgentToday? _today;
  List<QuickReviewTask> _reviews = const [];
  bool _reviewsFailed = false;
  bool _readingReviews = false;
  bool _reviewsPending = false;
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
  StreamSubscription<Duration>? _returns;
  StreamSubscription<AgentTodaySignal>? _signals;
  AppLifecycleListener? _lifecycle;
  DateTime? _due;
  DateTime? _remoteReady;
  DateTime? _lastRemote;
  bool _refreshPending = false;
  int _generation = 0;
  Timer? _timer;
  Timer? _soon;
  bool _disposed = false;

  String? _welcomeName;
  DateTime? _welcomedAt;

  AgentToday? get today {
    if (scope?.call() != _owner) return null;
    return _today;
  }

  List<QuickReviewTask> get reviews =>
      scope?.call() == _owner ? _reviews : const [];
  bool get reviewsFailed => scope?.call() == _owner && _reviewsFailed;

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
    return _now().difference(at) < const Duration(hours: 1)
        ? _welcomeName
        : null;
  }

  void welcome(String name) {
    _bind();
    _welcomeName = name.trim().split(RegExp(r'\s+')).first;
    _welcomedAt = _now();
    notifyListeners();
    unawaited(refresh(quiet: true));
  }

  bool get _observed => !_disposed && (_viewers > 0 || _watchers > 0);

  bool get _active =>
      _observed &&
      !_activity.isIdle &&
      !_inBackground &&
      (scope == null || scope!() != null);

  /// La lista está a la vista.
  void attach() {
    _viewers++;
    _open(_listAge);
    // Si el número recién se leyó, abrir la lista puede no releer Hoy.
    if (_viewers == 1) {
      scheduleMicrotask(() {
        if (_active && !_readingReviews) unawaited(refreshReviews());
      });
    }
  }

  void detach() {
    _viewers--;
    if (_viewers == 0) {
      _reviews = const [];
      _reviewsFailed = false;
    }
    _schedule();
  }

  /// El ícono de la barra está a la vista.
  void watch() {
    _watchers++;
    _open(_iconAge);
  }

  void unwatch() {
    _watchers--;
    _schedule();
  }

  void _open(Duration age) {
    if (_lifecycle == null) {
      if (identical(_activity, AppActivity.instance)) _activity.attach();
      _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
      _returns = _activity.resumes.listen((_) => _resume());
      _local.addListener(refreshSoon);
      scopeChanges?.addListener(_onScope);
      _bind();
    }
    // Fuera del build que monta la lista.
    scheduleMicrotask(() => _resume(age));
  }

  void _stop() {
    _timer?.cancel();
    _soon?.cancel();
    if (_lifecycle == null) return;
    _lifecycle?.dispose();
    _lifecycle = null;
    unawaited(_returns?.cancel());
    _returns = null;
    unawaited(_signals?.cancel());
    _signals = null;
    _local.removeListener(refreshSoon);
    scopeChanges?.removeListener(_onScope);
  }

  void _onScope() {
    if (!_observed || scope?.call() == _owner) return;
    _bind();
    scheduleMicrotask(() {
      if (!_observed) return;
      notifyListeners();
      _resume();
    });
  }

  void _bind() {
    final current = scope?.call();
    if (_owner != current) {
      _generation++;
      _owner = current;
      _today = null;
      _reviews = const [];
      _reviewsFailed = false;
      _loadError = null;
      _welcomeName = null;
      _timer?.cancel();
      _due = null;
      _remoteReady = null;
      _lastRemote = null;
      _refreshPending = false;
      _soon?.cancel();
      unawaited(_signals?.cancel());
      _signals = null;
    }
    if (current != null && _observed) {
      _signals ??= changes?.call(current).listen(_remoteChanged);
    }
  }

  // El primer aviso fija el desfase. Los que siguen no corren el plazo.
  // Con tráfico continuo se conserva la separación entre equipos sin sumar
  // otros diez segundos en cada ventana.
  void _remoteChanged(AgentTodaySignal signal) {
    // El pedido recién llegado no espera el turno del resto del taller.
    // Su aviso y el del stock se agrupan en la misma lectura.
    if (signal == AgentTodaySignal.webOrder && today?.transferActive == true) {
      refreshSoon();
      return;
    }
    if (!_observed || _remoteReady != null) return;
    _remoteReady = _now().add(_localDelay + _remoteJitter());
    if (_loading == null) _schedule();
  }

  DateTime? get _remoteDue {
    final ready = _remoteReady;
    final last = _lastRemote;
    if (ready == null || last == null) return ready;
    final floor = last.add(_viewers > 0 ? _remoteList : _iconAge);
    return ready.isAfter(floor) ? ready : floor;
  }

  void _onLifecycle(AppLifecycleState state) {
    if (_inBackground) {
      _timer?.cancel();
      _soon?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _resume();
    }
  }

  bool get _inBackground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
  }

  void _resume([Duration? age]) {
    if (!_observed) return;
    _bind();
    if (!_active) return;
    final readAt = today?.readAt;
    final now = _now();
    final stale = readAt == null ||
        now.difference(readAt) >= (age ?? (_viewers > 0 ? _listAge : _iconAge));
    if (_refreshPending || stale || (_due != null && !now.isBefore(_due!))) {
      _request();
    } else {
      _schedule();
    }
  }

  // Un solo despertador. La lista visible redibuja sus rótulos al cambiar
  // el minuto (WhatsApp, visitas, «Antes de cerrar»). Eso no es una lectura.
  void _schedule() {
    _timer?.cancel();
    if (!_observed) {
      _stop();
      return;
    }
    if (!_active || _due == null) return;
    final now = _now().toUtc();
    var delay = _due!.difference(now);
    final remote = _remoteDue;
    if (remote != null && remote.isBefore(_due!)) {
      delay = remote.difference(now);
    }
    final untilIdle = AppActivity.idleAfter - _activity.idleFor;
    if (untilIdle < delay) delay = untilIdle;
    if (_viewers > 0) {
      final minute =
          DateTime.utc(now.year, now.month, now.day, now.hour, now.minute + 1);
      final tick = minute.difference(now);
      if (tick < delay) delay = tick;
    }
    _timer = Timer(delay, () {
      if (!_active) return;
      final at = _now();
      if (!at.isBefore(_due!)) {
        _request();
      } else if (remote != null && !at.isBefore(remote)) {
        if (_loading == null) {
          _lastRemote = at;
          _request();
        }
      } else {
        if (_viewers > 0) notifyListeners();
        _schedule();
      }
    });
  }

  /// Una acción de este equipo no espera el turno de los avisos remotos.
  void refreshSoon([Duration delay = _localDelay]) {
    if (!_observed) return;
    _refreshPending = true;
    _soon?.cancel();
    if (_active) _soon = Timer(delay, _request);
  }

  void _request() {
    if (!_active) return;
    if (_loading != null) {
      // Si la señal venció durante una lectura, esa lectura pudo haber
      // partido antes del cambio. Se le deja una sola sucesora.
      return;
    }
    unawaited(refresh(quiet: true));
  }

  Future<void> refresh({bool quiet = false}) {
    if (_disposed) return Future.value();
    _bind();
    if (scope != null && _owner == null) return Future.value();
    if (!quiet && _loadError != null) {
      _loadError = null;
      notifyListeners();
    }
    if (_loading != null) return _loading!;
    _timer?.cancel();
    final generation = _generation;
    unawaited(refreshReviews(afterChange: true));
    return _loading = _read().whenComplete(() {
      _loading = null;
      if (_disposed) return;
      _bind();
      if ((_refreshPending && !(_soon?.isActive ?? false)) ||
          generation != _generation) {
        _request();
      } else {
        _schedule();
      }
    });
  }

  // Una lectura independiente, sin otro reloj. No demora las urgencias, ni
  // se pide con el ícono solo. Un cambio durante la lectura deja un turno.
  Future<void> refreshReviews({bool afterChange = false}) async {
    if (_disposed ||
        _viewers == 0 ||
        (scope != null && _owner == null) ||
        scope?.call() != _owner) {
      return;
    }
    if (_readingReviews) {
      if (afterChange) _reviewsPending = true;
      return;
    }
    _readingReviews = true;
    try {
      do {
        _reviewsPending = false;
        final generation = _generation;
        bool current() =>
            !_disposed &&
            _viewers > 0 &&
            generation == _generation &&
            scope?.call() == _owner;
        try {
          final rows = await _service.quickReviews();
          if (!current() || _reviewsPending) continue;
          if (rows.isEmpty && _reviews.isEmpty && !_reviewsFailed) return;
          _reviews = rows;
          _reviewsFailed = false;
        } catch (error) {
          if (!current() || _reviewsPending) continue;
          debugPrint('[AgentToday] quick reviews failed: $error');
          _reviewsFailed = true;
        }
        notifyListeners();
      } while (_reviewsPending && _active && _viewers > 0);
    } finally {
      _readingReviews = false;
    }
  }

  void _planRead(AgentToday? data, DateTime from) {
    final safety = from.add(_safety);
    final threshold = data == null ? safety : nextAgentTodayRead(data, from);
    _due = threshold.isBefore(safety) ? threshold : safety;
  }

  Future<void> _read() async {
    final generation = _generation;
    try {
      AgentToday read;
      int revision;
      DateTime started;
      do {
        // Una repetición por una decisión reciente ya incluye los avisos
        // anteriores. Sólo lo que llegue durante ella queda pendiente.
        _soon?.cancel();
        _refreshPending = false;
        _remoteReady = null;
        started = _now();
        revision = _revision;
        read = await _service.load();
      } while (revision != _revision &&
          !_disposed &&
          generation == _generation &&
          scope?.call() == _owner);
      if (_disposed || generation != _generation || scope?.call() != _owner) {
        return;
      }
      _planRead(read, started);
      _today = read;
      _reads++;
      _loadError = null;
      notifyListeners();
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _planRead(today, _now());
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

  /// Abrir y volver sin anotar no resuelve la revisión. La hoja misma
  /// avisa los cambios del taller por [QuickReviewService.changes].
  Future<void> openReview(
      String jobBikeId, Future<void> Function() open) async {
    if (_disposed || !_busy.add(jobBikeId)) return;
    notifyListeners();
    try {
      await open();
    } finally {
      _busy.remove(jobBikeId);
      if (!_disposed) notifyListeners();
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
    _stop();
    super.dispose();
  }
}
