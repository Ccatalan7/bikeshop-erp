import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/device_identity.dart';
import '../../../shared/services/new_screens.dart';
import '../../accounting/bank_reconciliation/services/bank_review_client.dart';
import '../../accounting/services/cash_count_service.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_service.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/job_glance_service.dart';
import '../../bikeshop/services/job_next_step_service.dart';
import '../../bikeshop/services/quick_review_service.dart';
import '../../bikeshop/services/shop_manual_service.dart';
import '../../inventory/services/stock_count_service.dart';
import '../../purchases/models/stock_need.dart' show StockSeen;
import '../../purchases/services/supplier_box_service.dart';
import '../../tasks/models/today_turn.dart';
import '../models/agent_today.dart';
import 'agent_today_schedule.dart';
import 'agent_today_service.dart';
import 'agent_today_sheet.dart';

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
    TransferReceiptService.changes,
  ]);

  /// La cosa abierta en su ficha. Vive aquí: el panel se desmonta al abrir un
  /// chat, y al volver se está en la misma.
  late final AgentTodaySheet sheet = AgentTodaySheet(now: _now)
    ..addListener(notifyListeners);

  /// El comprobante que se está anotando. Vive aquí por lo mismo que la ficha.
  TransferReceiptController? get proof => _proof;
  TransferReceiptController? _proof;

  void readProof(ReceiptImage image) {
    closeProof();
    unawaited(
        (_proof = TransferReceiptController(load: () async => image)).start());
    notifyListeners();
  }

  void closeProof() {
    _proof?.dispose();
    _proof = null;
  }

  static const _safety = Duration(minutes: 15);
  static const _iconAge = Duration(minutes: 5);
  static const _listAge = Duration(seconds: 15);
  static const _remoteList = Duration(minutes: 1);

  /// Lo que hizo otra persona se ve en segundos; el resto espera su minuto. Son
  /// unas trece lecturas por hora con la lista abierta, contra diez cuando todo
  /// esperaba un minuto (simulado con los avisos de cuatro días, 2026-12-29).
  static const _soonList = Duration(seconds: 5);
  static const _soonIcon = Duration(seconds: 30);

  /// Una tanda más larga que cualquier rato de trabajo (el máximo medido son
  /// dieciséis en cinco minutos) es una carga masiva: se relee cada medio
  /// minuto hasta que pase.
  static const _burstWindow = Duration(minutes: 5);
  static const _burst = 20;
  static const _burstPace = Duration(seconds: 30);
  static const _openedAgain = Duration(minutes: 10);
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
  DateTime? _soonReady;
  DateTime? _lastRemote;
  final List<DateTime> _remoteReads = [];
  final Map<String, DateTime> _openedAt = {};

  /// Cuándo toca preguntar quién tiene qué ([AgentTodaySignal.mark]).
  DateTime? _marksReady;
  bool _askingMarks = false;

  /// Lo último que se supo de quién tiene cada fila. Nulo: vale lo que trajo
  /// la lista.
  Map<String, AgentTodayDoing>? _doing;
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
  int get urgentCount {
    final today = this.today;
    if (today == null) return 0;
    // A quien lleva el negocio le suma lo suyo, igual que su lista: lo del taller
    // va en su línea.
    if (today.isOwner && NewScreens.shared.seemsOn('hoy')) {
      return today
          .of(AgentTodayGroup.first)
          .where((item) => item.forOwner)
          .length;
    }
    // Lo que tiene un compañero que está en el taller no le suma a quien mira.
    final others = {
      for (final other
          in TodayTurn.of(today, phone: DeviceIdentity.isPhone, now: _now())
              .others)
        for (final card in other.cards)
          if (card.group == AgentTodayGroup.first) card.key,
    };
    return today.urgent - others.length;
  }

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
      sheet.clear();
      closeProof();
      JobGlanceService.shared.clear();
      _timer?.cancel();
      _due = null;
      _remoteReady = null;
      _soonReady = null;
      _lastRemote = null;
      _remoteReads.clear();
      _openedAt.clear();
      _marksReady = null;
      _doing = null;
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
    if (!_observed) return;
    if (signal == AgentTodaySignal.mark) {
      _marksReady ??= _now().add(_localDelay + _remoteJitter() ~/ 5);
      if (_loading == null) _schedule();
      return;
    }
    final soon = signal != AgentTodaySignal.regular;
    if ((soon ? _soonReady : _remoteReady) != null) return;
    // Los equipos no leen todos en el mismo segundo: hasta dos de desfase en lo
    // que urge, hasta diez en lo demás.
    final jitter = _remoteJitter();
    final ready = _now().add(_localDelay + (soon ? jitter ~/ 5 : jitter));
    soon ? _soonReady = ready : _remoteReady = ready;
    if (_loading == null) _schedule();
  }

  /// Otro equipo abrió una fila o decidió algo de ella. Leer la lista entera
  /// para mostrar un nombre costaba lo mismo que un pedido nuevo, y la ficha que
  /// pasa de una cosa a la siguiente abre diez en dos minutos (20261231010000).
  Future<void> _readMarks() async {
    final current = today;
    _marksReady = null;
    if (current == null || _askingMarks) return;
    final generation = _generation;
    final reads = _reads;
    var changed = false;
    _askingMarks = true;
    try {
      final marks = await _service.marksSince(current.readAt);
      if (_disposed || generation != _generation) return;
      // Si la lista se leyó entretanto, la suya es más nueva.
      if (reads == _reads) {
        changed = marks.decided;
        if (!changed && !mapEquals(_doing, marks.doing)) {
          _doing = marks.doing;
          if (_viewers > 0) notifyListeners();
        }
      }
    } catch (error) {
      // Una base anterior no lo contesta: la lista entera también lo dice.
      debugPrint('[AgentToday] marks failed: $error');
      changed = true;
    } finally {
      _askingMarks = false;
    }
    if (_disposed || generation != _generation) return;
    if (changed) _remoteChanged(AgentTodaySignal.soon);
    if (_loading == null) _schedule();
  }

  /// Quién más tiene abierta la fila ahora. Se va sola a los quince minutos.
  AgentTodayDoing? doingOf(AgentTodayItem item) {
    final doing = switch (_doing) {
      null => item.doing,
      final latest => latest[item.key],
    };
    return doing != null && doing.isOn(_now()) ? doing : null;
  }

  DateTime? get _remoteDue {
    final last = _lastRemote;
    DateTime? after(DateTime? ready, Duration gap) {
      if (ready == null || last == null) return ready;
      final floor = last.add(gap);
      return ready.isAfter(floor) ? ready : floor;
    }

    final listed = _viewers > 0;
    final soon = after(
        _soonReady, _isBurst ? _burstPace : (listed ? _soonList : _soonIcon));
    final rest = after(_remoteReady, listed ? _remoteList : _iconAge);
    if (soon == null || rest == null) return soon ?? rest;
    return soon.isBefore(rest) ? soon : rest;
  }

  bool get _isBurst {
    final from = _now().subtract(_burstWindow);
    _remoteReads.removeWhere((at) => at.isBefore(from));
    return _remoteReads.length >= _burst;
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
    final marks = _askingMarks ? null : _marksReady;
    if (marks != null) {
      final wait = marks.difference(now);
      if (wait < delay) delay = wait;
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
          _remoteReads.add(at);
          _request();
        }
      } else if (marks != null && !at.isBefore(marks)) {
        unawaited(_readMarks());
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
        _soonReady = null;
        _marksReady = null;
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
      _doing = null;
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

  /// Alguien abrió la fila para verla o hacerla: los demás ven quién la tiene
  /// por un rato. No espera respuesta ni avisa si falla, y no se repite cada vez
  /// que se abre y se cierra la misma.
  void opened(AgentTodayItem item) {
    final now = _now();
    final last = _openedAt[item.key];
    if (last != null && now.difference(last) < _openedAgain) return;
    _openedAt[item.key] = now;
    unawaited(_service.mark(item, AgentTodayDecision.opened).catchError(
        (Object error) => debugPrint('[AgentToday] opened: $error')));
  }

  /// La acción de la fila abrió otra página: deja de estar ocupada.
  void release(AgentTodayItem item) {
    if (_busy.remove(item.key) && !_disposed) notifyListeners();
  }

  /// Quedó hecha con su propio comando: sale al tiro, y la lista que se relee lo
  /// confirma.
  void settle(AgentTodayItem item) {
    if (_disposed) return;
    _revision++;
    _today = _today?.without(item.key);
    notifyListeners();
    refreshSoon(const Duration(milliseconds: 250));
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
    String? note,
  }) {
    final actor = scope?.call();
    return _decide(
      items,
      hides: decision.hidesItem,
      rereads: decision != AgentTodayDecision.acted,
      () async {
        for (final item in items) {
          if (actor != scope?.call()) {
            throw const AuthorityScopeChangedException();
          }
          await _service.mark(item, decision, until: until, note: note);
        }
      },
    );
  }

  /// Todo lo de una tarjeta queda esperando que pase algo y vuelve solo.
  Future<Object?> waitFor(List<AgentTodayItem> items, AgentTodayWait wait) =>
      _decide(items, () => _service.waitFor(items, wait));

  /// Las saca al tiro y guarda atrás; si no se pudo, vuelven.
  Future<Object?> _decide(
    List<AgentTodayItem> items,
    Future<void> Function() save, {
    bool hides = true,
    bool rereads = true,
  }) async {
    final before = today;
    final actor = scope?.call();
    if (hides) {
      _revision++;
      for (final item in items) {
        _today = _today?.without(item.key);
      }
      notifyListeners();
    }
    try {
      await save();
      _revision++;
      if (rereads) refreshSoon(const Duration(milliseconds: 250));
      return null;
    } catch (error) {
      debugPrint('[AgentToday] mark failed: $error');
      _revision++;
      if (!_disposed && hides && actor == scope?.call()) {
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
    sheet.dispose();
    closeProof();
    super.dispose();
  }
}
