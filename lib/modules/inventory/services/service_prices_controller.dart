import 'package:flutter/foundation.dart';

import '../models/service_price.dart';
import 'service_prices_service.dart';

/// Lo que se lleva escrito de otro taller. Vive hasta que se guarda: volver a
/// la lista no lo borra.
class ServiceMarketDraft {
  String source = '';
  String place = '';
  String url = '';
  final Map<String, double> prices = {};
}

/// Los precios de servicios y lo que se está por cambiar. Lo escrito vive en la
/// pantalla hasta que alguien lo aprueba.
class ServicePricesController extends ChangeNotifier {
  ServicePricesController({ServicePricesService? service})
      : _service = service ?? ServicePricesService();

  final ServicePricesService _service;

  ServicePrices? _prices;
  Object? _error;
  bool _disposed = false;
  bool _busy = false;
  int _reads = 0;
  Future<void>? _loading;

  /// El precio que alguien escribió; nulo si lo borró.
  final Map<String, double?> _written = {};

  /// Lo que alguien escribió en la instalación de un repuesto.
  final Map<String, double?> _fitting = {};

  /// Los que quedan fuera de esta tanda.
  final Set<String> _left = {};

  bool _asking = false;
  ServicePrice? _askingFor;
  ServiceMarketDraft _draft = ServiceMarketDraft();

  List<ServicePrice>? get services => _prices?.services;
  List<InstallPrice> get installs => _prices?.installs ?? const [];
  bool get canDecide => _prices?.canDecide ?? false;

  /// Por qué no hay nada que mostrar.
  Object? get error => _prices == null ? _error : null;

  /// La última lectura falló, y lo que se ve es lo anterior.
  bool get isStale => _prices != null && _error != null;

  /// Se está guardando.
  bool get isBusy => _busy;

  Future<void> load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  Future<void> _read() async {
    // Una lectura de antes de guardar puede llegar después: vale la última.
    final read = ++_reads;
    ServicePrices? prices;
    Object? failure;
    try {
      prices = await _service.load();
    } catch (error) {
      debugPrint('[ServicePrices] load failed: $error');
      failure = error;
    }
    if (read != _reads) return;
    if (prices != null) _prices = prices;
    _error = failure;
    _notify();
  }

  /// El precio nuevo: el que se escribió o, si nadie lo tocó, el propuesto.
  double? nextOf(ServicePrice service) => _written.containsKey(service.id)
      ? _written[service.id]
      : service.proposal?.price;

  /// Hay un precio distinto del de la lista.
  bool changes(ServicePrice service) {
    final next = nextOf(service);
    return next != null && next > 0 && next != service.price;
  }

  /// Va en la tanda.
  bool goesIn(ServicePrice service) =>
      changes(service) && !_left.contains(service.id);

  void write(ServicePrice service, double? price) {
    _written[service.id] = price;
    // Quien escribe un precio lo quiere cambiar.
    _left.remove(service.id);
    _notify();
  }

  /// Nulo mientras no diga nada: ni monto ni algo escrito.
  double? installOf(InstallPrice install) => _fitting.containsKey(install.key)
      ? _fitting[install.key]
      : install.amount == 0
          ? null
          : install.amount;

  void writeInstall(InstallPrice install, double? amount) {
    _fitting[install.key] = amount;
    _notify();
  }

  List<ServicePriceEdit> get _installEdits => [
        for (final install in installs)
          if ((installOf(install) ?? 0) != install.amount)
            ServicePriceEdit(
              id: install.key,
              price: installOf(install) ?? 0,
              seen: install.amount,
              isInstall: true,
            ),
      ];

  /// Cuántos precios cambian con el botón.
  int get changing => going.length + _installEdits.length;

  /// Se están anotando los precios de otro taller.
  bool get isAsking => _asking;

  /// El servicio desde donde se abrió: va primero.
  ServicePrice? get askingFor => _askingFor;
  ServiceMarketDraft get marketDraft => _draft;

  void startAsking([ServicePrice? service]) {
    _asking = true;
    _askingFor = service;
    _notify();
  }

  void stopAsking() {
    _asking = false;
    _askingFor = null;
    _notify();
  }

  /// Guarda lo anotado y vuelve a la lista.
  Future<Object?> saveMarketDraft() async {
    String? filled(String text) => text.trim().isEmpty ? null : text.trim();
    final error = await addMarket(
      source: _draft.source.trim(),
      prices: Map.of(_draft.prices),
      place: filled(_draft.place),
      url: filled(_draft.url),
    );
    if (error == null) {
      _draft = ServiceMarketDraft();
      stopAsking();
    }
    return error;
  }

  void toggle(ServicePrice service) {
    if (!_left.remove(service.id)) _left.add(service.id);
    _notify();
  }

  List<ServicePrice> get going => [
        for (final service in services ?? const <ServicePrice>[])
          if (goesIn(service)) service,
      ];

  double get gain =>
      going.fold(0, (sum, service) => sum + service.gainAt(nextOf(service)!));

  /// Cambia la lista. Devuelve lo que cambió, para deshacerlo.
  Future<(List<ServicePriceEdit>?, Object?)> apply() async {
    final edits = [
      for (final service in going)
        ServicePriceEdit(
          id: service.id,
          price: nextOf(service)!,
          seen: service.price,
        ),
      ..._installEdits,
    ];
    if (edits.isEmpty) return (null, null);
    final error = await _run(() => _service.apply(edits));
    if (error == null) {
      for (final edit in edits) {
        (edit.isInstall ? _fitting : _written).remove(edit.id);
      }
      _notify();
      return (edits, null);
    }
    return (null, error);
  }

  Future<Object?> undo(List<ServicePriceEdit> edits) => _run(
        () => _service.apply(
          [for (final edit in edits) edit.reversed],
          reopen: true,
        ),
      );

  /// La propuesta no se vuelve a ofrecer.
  Future<Object?> keep(ServicePrice service, {bool undo = false}) async {
    final error = await _run(() => _service.keep(service.id, undo: undo));
    if (error == null) {
      _written.remove(service.id);
      _left.remove(service.id);
      _notify();
    }
    return error;
  }

  Future<Object?> addMarket({
    required String source,
    required Map<String, double> prices,
    String? place,
    String? url,
  }) =>
      _run(() => _service.addMarket(
            source: source,
            prices: prices,
            place: place,
            url: url,
          ));

  Future<Object?> removeMarket(ServiceMarketPrice other) =>
      _run(() => _service.removeMarket(other.id));

  /// Guarda y vuelve a leer, también si falló: pudo cambiar en otro equipo.
  Future<Object?> _run(Future<void> Function() action) async {
    if (_busy) return StateError('ocupado');
    _busy = true;
    _notify();
    Object? failure;
    try {
      await action();
    } catch (error) {
      debugPrint('[ServicePrices] failed: $error');
      failure = error;
    }
    await _read();
    _busy = false;
    _notify();
    return failure;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
