import 'dart:async';

import 'package:flutter/foundation.dart';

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

/// Lo que se le pide a un proveedor, armado de las necesidades.
@immutable
class StockOrder {
  const StockOrder({
    required this.supplierId,
    required this.supplier,
    required this.lines,
    required this.extras,
    this.chatId,
  });

  final String supplierId;
  final String supplier;
  final String? chatId;

  /// Lo que va en el pedido.
  final List<StockOrderLine> lines;

  /// Lo que conviene sumar de paso: todavía alcanza, pero el flete se paga
  /// igual.
  final List<StockOrderLine> extras;

  double get net => lines.fold(0, (sum, line) => sum + line.net);

  /// El mensaje para el proveedor. Pregunta si lo tiene y cuánto es, que es
  /// como se hace cada pedido. Cada línea lleva «8 × …»: así la base reconoce
  /// que fue el pedido lo que salió (20261216193000).
  String message({String? greeting}) {
    final buffer = StringBuffer(
      '${greeting == null ? 'Hola' : 'Hola $greeting'}, '
      '¿me puede reservar esto, por favor?\n',
    );
    for (final line in lines) {
      final sku = line.buy.sku;
      buffer.write('\n• ${line.quantity} × ${line.buy.name}'
          '${sku == null ? '' : ' ($sku)'}');
    }
    buffer.write('\n\n¿Me confirma si lo tiene y el total? Gracias.');
    return buffer.toString();
  }
}

/// Lo que no puede faltar: la lista, lo que se decide de cada cosa y el pedido
/// que se va armando. Las cantidades viven en la pantalla: nada se compra solo.
class StockNeedsController extends ChangeNotifier {
  StockNeedsController({StockNeedsService? service})
      : _service = service ?? StockNeedsService();

  final StockNeedsService _service;

  StockNeeds? _needs;
  Object? _error;
  bool _disposed = false;
  Future<void>? _loading;
  final Set<String> _busy = {};

  /// Cuánto pedir de cada cosa, cuando alguien lo cambió.
  final Map<String, int> _quantities = {};

  /// Qué producto pedir, cuando alguien eligió otro.
  final Map<String, StockNeedBuy> _picked = {};

  List<StockNeed>? get needs => _needs?.needs;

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
      final needs = await _service.load();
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

  /// Los pedidos por proveedor: primero los que llevan algo y, entre ellos, el
  /// más grande. Uno que sólo tiene cosas para sumar de paso va al final.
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
    final orders = [
      for (final MapEntry(key: supplierId, value: members)
          in bySupplier.entries)
        StockOrder(
          supplierId: supplierId,
          supplier: needs.supplier(supplierId)?.name ??
              buyOf(members.first)?.supplier ??
              'Proveedor',
          chatId: needs.supplier(supplierId)?.chatId,
          lines: [
            for (final need in members)
              if (quantityOf(need) > 0) line(need, quantityOf(need)),
          ],
          extras: [
            for (final need in members)
              if (quantityOf(need) <= 0) line(need, _proposed(need)),
          ],
        ),
    ];
    orders.sort((a, b) {
      if (a.lines.isEmpty != b.lines.isEmpty) return a.lines.isEmpty ? 1 : -1;
      final byNet = b.net.compareTo(a.net);
      return byNet != 0 ? byNet : a.supplier.compareTo(b.supplier);
    });
    return orders;
  }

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
        {for (final line in order.lines) line.buy.productId: line.quantity},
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
