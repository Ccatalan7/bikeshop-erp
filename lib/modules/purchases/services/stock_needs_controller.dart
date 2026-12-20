import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../bikeshop/models/job_parts.dart';
import '../../bikeshop/services/job_parts_service.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need.dart';
import 'stock_needs_service.dart';

@immutable
class StockOrderLine {
  const StockOrderLine({
    required this.need,
    required this.buy,
    required this.quantity,
  });

  final StockNeed need;
  final StockNeedBuy buy;
  final int quantity;

  double get net => buy.cost * quantity;
}

/// Un repuesto que espera un trabajo, en el pedido al proveedor que lo vende.
@immutable
class StockOrderJobLine {
  const StockOrderJobLine({
    required this.job,
    required this.part,
    required this.included,
  });

  final JobParts job;
  final JobPart part;

  /// Va en este pedido. Se puede sacar: quizá se compra en otra parte.
  final bool included;

  int get quantity => part.quantity.ceil();
  double get net => (part.buy?.cost ?? 0) * quantity;
}

/// Lo que se le pide a un proveedor, armado de las necesidades.
@immutable
class StockOrder {
  const StockOrder({
    required this.supplierId,
    required this.supplier,
    required this.lines,
    required this.extras,
    this.jobs = const [],
    this.chatId,
  });

  final String supplierId;
  final String supplier;
  final String? chatId;

  /// Lo que esperan los trabajos. Va primero: hay una bicicleta detenida.
  final List<StockOrderJobLine> jobs;

  /// Lo que va en el pedido para tener.
  final List<StockOrderLine> lines;

  /// Lo que conviene sumar de paso: todavía alcanza, pero el flete se paga
  /// igual.
  final List<StockOrderLine> extras;

  Iterable<StockOrderJobLine> get _included =>
      jobs.where((line) => line.included);

  bool get isEmpty => lines.isEmpty && _included.isEmpty;
  bool get isNotEmpty => !isEmpty;

  double get net =>
      lines.fold(0.0, (sum, line) => sum + line.net) +
      _included.fold(0.0, (sum, line) => sum + line.net);

  /// Cuántos de cada producto: lo de un trabajo y lo que es para tener se piden
  /// juntos.
  Map<String, int> get quantities {
    final units = <String, int>{};
    void add(String? productId, int quantity) {
      if (productId == null) return;
      units[productId] = (units[productId] ?? 0) + quantity;
    }

    for (final line in _included) {
      add(line.part.productId, line.quantity);
    }
    for (final line in lines) {
      add(line.buy.productId, line.quantity);
    }
    return units;
  }

  /// El mensaje para el proveedor. Pregunta si lo tiene y cuánto es, que es
  /// como se hace cada pedido. Cada línea lleva «8 × …»: así la base reconoce
  /// que fue el pedido lo que salió (20261216193000).
  String message({String? greeting}) {
    final buffer = StringBuffer(
      '${greeting == null ? 'Hola' : 'Hola $greeting'}, '
      '¿me puede reservar esto, por favor?\n',
    );
    final units = quantities;
    final named = <String>{};
    void add(String productId, String name, String? sku) {
      if (!named.add(productId)) return;
      buffer.write('\n• ${units[productId]} × $name'
          '${sku == null ? '' : ' ($sku)'}');
    }

    for (final line in _included) {
      if (line.part.productId case final id?) {
        add(id, line.part.name, line.part.sku);
      }
    }
    for (final line in lines) {
      add(line.buy.productId, line.buy.name, line.buy.sku);
    }
    buffer.write('\n\n¿Me confirma si lo tiene y el total? Gracias.');
    return buffer.toString();
  }
}

/// Lo que no puede faltar: la lista, lo que se decide de cada cosa y el pedido
/// que se va armando. Las cantidades viven en la pantalla: nada se compra solo.
class StockNeedsController extends ChangeNotifier {
  StockNeedsController({StockNeedsService? service, JobPartsService? parts})
      : _service = service ?? StockNeedsService(),
        _parts = parts ?? JobPartsService.shared;

  final StockNeedsService _service;
  final JobPartsService _parts;

  StockNeeds? _needs;
  Object? _error;
  bool _disposed = false;
  Future<void>? _loading;
  final Set<String> _busy = {};

  /// Cuánto pedir de cada cosa, cuando alguien lo cambió.
  final Map<String, int> _quantities = {};

  /// Qué producto pedir, cuando alguien eligió otro.
  final Map<String, StockNeedBuy> _picked = {};

  /// Los repuestos de trabajos que alguien sacó del pedido.
  final Set<String> _left = {};

  List<StockNeed>? get needs => _needs?.needs;

  bool get forecastEnabled => _needs?.forecastEnabled ?? false;

  Future<StockForecast> detail(String key) => _service.detail(key);
  Future<StockEvents> events() => _service.events();

  Future<void> saveEvent(StockEvent event) async {
    await _service.saveEvent(event);
    await _read();
  }

  Future<void> dismissEvent(String id) async {
    await _service.dismissEvent(id);
    await _read();
  }

  Future<void> saveCycle(String supplierId, int everyDays, int leadDays) async {
    await _service.saveCycle(supplierId, everyDays, leadDays);
    await _read();
  }

  /// Por qué no hay nada que mostrar.
  Object? get error => _needs == null ? _error : null;

  /// La última lectura falló, y lo que se ve es lo anterior.
  bool get isStale => _needs != null && _error != null;

  /// [key] es una necesidad o un proveedor.
  bool isBusy(String key) => _busy.contains(key);

  Future<void> load() =>
      _loading ??= _read().whenComplete(() => _loading = null);

  Future<void> _read() async {
    try {
      // Lo que esperan los trabajos se lee junto; si no llega, el pedido es el de
      // siempre.
      final parts = _parts.load();
      final needs = await _service.load();
      await parts;
      final before = {
        for (final need in _needs?.needs ?? const <StockNeed>[])
          need.key: need.asks.length,
      };
      for (final need in needs.needs) {
        // Lo que ya se pidió sale del pedido que se estaba armando.
        if (need.asks.length > (before[need.key] ?? need.asks.length)) {
          _quantities.remove(need.key);
          _picked.remove(need.key);
        }
      }
      _needs = needs;
      _error = null;
    } catch (error) {
      debugPrint('[StockNeeds] load failed: $error');
      _error = error;
    }
    _notify();
  }

  StockNeedBuy? buyOf(StockNeed need) => _picked[need.key] ?? need.buy;

  void pick(StockNeed need, StockNeedProduct product) {
    final buy = product.asBuy;
    if (buy == null) return;
    _picked[need.key] = buy;
    if (quantityOf(need) <= 0) _quantities[need.key] = _proposed(need);
    _notify();
  }

  int quantityOf(StockNeed need) => _quantities[need.key] ?? need.suggest;

  /// Cuánto conviene pedir, esté o no en el pedido.
  int _proposed(StockNeed need) => need.suggest > 0
      ? need.suggest
      : need.topup > 0
          ? need.topup
          : 1;

  void setQuantity(StockNeed need, int quantity) {
    _quantities[need.key] = quantity.clamp(0, 500);
    _notify();
  }

  /// Entra al pedido con lo que conviene, o sale.
  void toggle(StockNeed need) =>
      setQuantity(need, quantityOf(need) > 0 ? 0 : _proposed(need));

  /// Saca del pedido un repuesto de un trabajo, o lo devuelve.
  void toggleJob(StockOrderJobLine line) {
    if (!_left.remove(line.part.id)) _left.add(line.part.id);
    _notify();
  }

  /// Lo que esperan los trabajos y nadie ha pedido, por proveedor.
  Map<String, List<StockOrderJobLine>> get _jobLines {
    final bySupplier = <String, List<StockOrderJobLine>>{};
    for (final job in _parts.jobs) {
      for (final part in job.parts) {
        final buy = part.buy;
        if (part.step != JobPartStep.missing ||
            part.productId == null ||
            buy == null) {
          continue;
        }
        bySupplier.putIfAbsent(buy.supplierId, () => []).add(StockOrderJobLine(
              job: job,
              part: part,
              included: !_left.contains(part.id),
            ));
      }
    }
    for (final lines in bySupplier.values) {
      lines.sort((a, b) => a.part.since.compareTo(b.part.since));
    }
    return bySupplier;
  }

  /// Los pedidos por proveedor: primero el que espera un trabajo, después los que
  /// llevan algo y, entre ellos, el más grande. Uno que sólo tiene cosas para sumar
  /// de paso va al final.
  List<StockOrder> get orders {
    final needs = _needs;
    if (needs == null) return const [];
    final bySupplier = <String, List<StockNeed>>{};
    for (final need in needs.needs) {
      final supplierId = buyOf(need)?.supplierId;
      if (supplierId == null) continue;
      if (quantityOf(need) <= 0 && need.topup <= 0 && need.suggest <= 0) {
        continue;
      }
      bySupplier.putIfAbsent(supplierId, () => []).add(need);
    }
    StockOrderLine line(StockNeed need, int quantity) =>
        StockOrderLine(need: need, buy: buyOf(need)!, quantity: quantity);
    final jobLines = _jobLines;
    final orders = [
      for (final supplierId in {...jobLines.keys, ...bySupplier.keys})
        StockOrder(
          supplierId: supplierId,
          supplier: needs.supplier(supplierId)?.name ??
              jobLines[supplierId]?.first.part.buy?.supplier ??
              buyOf(bySupplier[supplierId]!.first)?.supplier ??
              'Proveedor',
          chatId: needs.supplier(supplierId)?.chatId,
          jobs: jobLines[supplierId] ?? const [],
          lines: [
            for (final need in bySupplier[supplierId] ?? const <StockNeed>[])
              if (quantityOf(need) > 0) line(need, quantityOf(need)),
          ],
          extras: [
            for (final need in bySupplier[supplierId] ?? const <StockNeed>[])
              if (quantityOf(need) <= 0) line(need, _proposed(need)),
          ],
        ),
    ];
    orders.sort((a, b) {
      if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
      if (a.jobs.isEmpty != b.jobs.isEmpty) return a.jobs.isEmpty ? 1 : -1;
      final byNet = b.net.compareTo(a.net);
      return byNet != 0 ? byNet : a.supplier.compareTo(b.supplier);
    });
    return orders;
  }

  /// Primera fila en que la misma cuenta del panel da «No alcanza», con IVA.
  /// Los repuestos de trabajos y lo elegido fuera de la lista ya cuentan.
  /// Sin costo conocido no hay un corte fiable.
  static String? firstOverBudget(
    List<StockOrder> orders,
    List<StockNeed> ranked,
    bool Function(int totalWithTax) isShort,
  ) {
    final costs = <String, double>{};
    var committed = 0.0;
    for (final order in orders) {
      for (final job in order._included) {
        if (job.net <= 0) return null;
        committed += job.net;
      }
      for (final line in order.lines) {
        if (line.net <= 0) return null;
        costs[line.need.key] = line.net;
      }
    }
    final keys = ranked.map((n) => n.key).toSet();
    for (final line in costs.entries) {
      if (!keys.contains(line.key)) committed += line.value;
    }
    for (final need in ranked) {
      final cost = costs[need.key];
      if (cost == null) continue;
      committed += cost;
      if (isShort(withTax(committed))) return need.key;
    }
    return null;
  }

  static int withTax(double net) => (net * 1.19).round();

  /// Siempre, a veces o a pedido, y su mínimo. Devuelve el error si no se
  /// guardó.
  Future<Object?> decide(
    StockNeed need, {
    required StockRhythm? rhythm,
    required int? minUnits,
  }) =>
      _run(need.key, () async {
        await _service.decide(
          need.key,
          rhythm: rhythm,
          minUnits: minUnits,
          note: rhythm == null && minUnits == null ? null : need.note,
        );
        await _read();
      });

  /// Lo que se vio en el estante. Se marca al tiro; si no se guardó, vuelve.
  Future<Object?> check(StockNeed need, StockSeen seen) async {
    final before = _needs;
    _needs = before?.withNeed(need.copyWith(
      seen: seen,
      seenAt: DateTime.now(),
      state: switch (seen) {
        StockSeen.plenty => StockNeedState.ok,
        StockSeen.low => StockNeedState.low,
        StockSeen.none => StockNeedState.none,
      },
    ));
    final error = await _run(need.key, () => _service.check(need.key, seen));
    if (error != null) {
      _needs = before;
      _notify();
    } else {
      await load();
    }
    return error;
  }

  /// Deja anotado lo pedido. Con [inChat], cuenta cuando el mensaje sale;
  /// si no, al tiro. Devuelve los ids para deshacerlo, o nulo si no se guardó.
  Future<List<String>?> ask(StockOrder order, {required bool inChat}) async {
    List<String>? ids;
    await _run(order.supplierId, () async {
      ids = await _service.ask(
        order.supplierId,
        order.quantities,
        conversationId: inChat ? order.chatId : null,
      );
      if (!inChat) {
        for (final line in order.lines) {
          _quantities.remove(line.need.key);
        }
        await _read();
      }
    });
    return ids;
  }

  Future<Object?> cancelAsks(String busyKey, List<String> ids) =>
      _run(busyKey, () async {
        await _service.cancelAsks(ids);
        await _read();
      });

  Future<Object?> _run(String key, Future<void> Function() action) async {
    if (!_busy.add(key)) return null;
    _notify();
    try {
      await action();
      return null;
    } catch (error) {
      debugPrint('[StockNeeds] $key failed: $error');
      return error;
    } finally {
      _busy.remove(key);
      _notify();
    }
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
