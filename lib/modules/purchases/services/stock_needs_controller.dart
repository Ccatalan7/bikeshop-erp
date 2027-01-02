import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../accounting/models/purchase_month.dart';
import '../../bikeshop/models/job_parts.dart';
import '../../bikeshop/services/job_parts_service.dart';
import '../models/purchase_card.dart';
import '../models/purchase_plan.dart';
import '../models/ali_offer.dart';
import '../models/ali_purchase_run.dart';
import '../models/ali_sale.dart';
import '../models/part_grade.dart';
import '../models/stock_cart.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need.dart';
import '../models/stock_offer.dart';
import '../models/supplier_due.dart';
import '../models/supplier_due_copy.dart';
import 'stock_needs_service.dart';

@immutable
class StockOrderLine {
  const StockOrderLine({
    required this.need,
    required this.buy,
    this.decision,
    required this.quantity,
    this.couponApart = false,
  });

  final StockNeed need;
  final StockNeedBuy buy;
  final StockCartLine? decision;
  StockCartLine get edit =>
      decision ??
      StockCartLine(
          kind: 'need',
          quantity: quantity,
          supplierId: buy.supplierId,
          needKey: need.key,
          productId: buy.productId,
          buy: buy);
  final int quantity;

  /// El cupón va aparte y esto a su precio ([StockOrder.sale]).
  final bool couponApart;

  /// Las que llegan: de un paquete de cuatro no se compran dos.
  int get units => (quantity / buy.step).ceil() * buy.step;

  double get net => couponApart ? buy.listFor(quantity) : buy.costFor(quantity);
}

/// Un repuesto que espera un trabajo, en el pedido al proveedor que lo vende.
@immutable
class StockOrderJobLine {
  const StockOrderJobLine({
    required this.job,
    required this.part,
    required this.included,
    this.decision,
    this.couponApart = false,
  });

  final JobParts job;
  final JobPart part;

  /// Va en este pedido. Se puede sacar: quizá se compra en otra parte.
  final bool included;
  final StockCartLine? decision;

  /// Como en [StockOrderLine].
  final bool couponApart;
  StockCartLine get edit =>
      decision ??
      StockCartLine(
          kind: 'job',
          quantity: quantity,
          supplierId: part.buy?.supplierId,
          jobPartId: part.id,
          productId: part.productId);

  /// A quién y a cuánto, con su publicación si es de AliExpress.
  StockNeedBuy? get buy => switch (part.buy) {
        null => null,
        final bought => StockNeedBuy.fromMap({
            'product_id': part.productId,
            'name': part.name,
            'sku': part.sku,
            'image_url': part.imageUrl,
            'supplier_id': bought.supplierId,
            'supplier': bought.supplier,
            'cost': bought.cost,
            'ali': bought.ali,
          }),
      };

  int get quantity => part.quantity.ceil();

  /// Las que llegan, como en [StockOrderLine].
  int get units => switch (buy?.step) {
        null => quantity,
        final step => (quantity / step).ceil() * step,
      };
  double get net => switch (buy) {
        null => 0,
        final buy when couponApart => buy.listFor(quantity),
        final buy => buy.costFor(quantity),
      };
}

/// Algo que se agrega para llegar a un cupón más grande.
typedef StockBoost = ({
  StockOrderLine line,
  int units,

  /// Lo que se paga de más por todo el pedido.
  double more,
  AliCoupon coupon,
});

/// Lo que se le pide a un proveedor, armado de las necesidades.
@immutable
class StockOrder {
  const StockOrder({
    required this.supplierId,
    required this.supplier,
    required this.lines,
    required this.extras,
    this.jobs = const [],
    this.added = const [],
    this.offers = const [],
    this.apart = const [],
    this.chatId,
    this.noTax = false,
    this.sale,
    StockPayback? payback,
  }) : _payback = payback;

  final StockPayback? _payback;
  StockPayback? get payback {
    final quote = _payback;
    if (quote == null || !hasTotal || quote.payable != payable.round()) {
      return null;
    }
    // Cambiar la cantidad dentro de un paquete puede conservar el mismo total.
    bool changed(StockCartLine line) {
      final old = quote.lines[line.needKey];
      return old != null && old.quantity != line.quantity;
    }

    return lines.any((l) => changed(l.edit)) || added.any(changed)
        ? null
        : quote;
  }

  final String supplierId;
  final String supplier;
  final String? chatId;

  /// Lo de AliExpress que hoy no tiene dónde comprarse: no va en la compra ni se
  /// suma.
  final List<StockCartLine> apart;

  /// La campaña de cupones abierta: sus cosas van a su precio y el cupón se resta
  /// del total, como lo cobra la página.
  final AliSale? sale;

  /// El proveedor no cobra IVA aparte: el costo ya es lo que se paga.
  final bool noTax;

  /// Lo que esperan los trabajos. Va primero: hay una bicicleta detenida.
  final List<StockOrderJobLine> jobs;

  /// Lo que va en el pedido para tener.
  final List<StockOrderLine> lines;

  /// Lo que conviene sumar de paso: todavía alcanza, pero el flete se paga
  /// igual.
  final List<StockOrderLine> extras;

  /// Una ficha añadida por su cuenta o una publicación no se funden
  /// con otra línea que cubra la misma necesidad.
  final List<StockCartLine> added;

  /// Lo que falta, va en el pedido de otro y éste también lo vende. No es parte
  /// del pedido hasta que alguien lo suma.
  final List<StockOrderOffer> offers;

  /// En AliExpress todo se compra de una vez, en una página: lo que hoy no tiene
  /// dónde queda aparte. Si nada se puede, es un pedido como cualquiera y no se
  /// esconde nada. La base hace lo mismo (`stock_orders_internal`).
  StockOrder get inOnePage {
    bool goes(StockNeedBuy? buy, int quantity) =>
        buy?.buyableFor(quantity) ?? false;
    final going = [
      for (final line in lines)
        if (goes(line.buy, line.quantity)) line,
    ];
    final working = [
      for (final line in jobs)
        if (!line.included || goes(line.buy, line.quantity)) line,
    ];
    final chosen = [
      for (final line in added)
        if (line.buyable) line,
    ];
    if (going.isEmpty &&
        chosen.isEmpty &&
        !working.any((line) => line.included)) {
      return this;
    }
    return StockOrder(
      supplierId: supplierId,
      supplier: supplier,
      chatId: chatId,
      noTax: noTax,
      sale: sale,
      payback: _payback,
      lines: going,
      jobs: working,
      added: chosen,
      extras: extras,
      offers: offers,
      apart: [
        for (final line in jobs)
          if (!working.contains(line)) line.edit.edit(from: line.buy),
        for (final line in lines)
          if (!going.contains(line)) line.edit.edit(from: line.buy),
        for (final line in added)
          if (!line.buyable) line,
      ],
    );
  }

  /// Algo se puede comprar hoy. Sin eso el pedido va entero, y sumarle una cosa
  /// dejaría aparte todas las demás.
  bool get _buys =>
      lines.any((line) => line.buy.buyableFor(line.quantity)) ||
      _included.any((line) => line.buy?.buyableFor(line.quantity) ?? false) ||
      added.any((line) => line.buyable);

  /// Lo que conviene agregar para llegar al cupón que sigue: algo que igual hace
  /// falta, y cuánto más se paga al final por eso. Sólo si sale a menos de la
  /// mitad de lo que vale.
  StockBoost? get boost {
    final sale = this.sale;
    if (sale == null || !hasTotal || !_buys) return null;
    final now = listed, paying = payable, off = coupon?.off ?? 0;
    StockBoost? best;
    void offer(StockOrderLine line, int from, int units) {
      final worth = paid(line.buy.listFor(from + units)) -
          (from == 0 ? 0 : paid(line.buy.listFor(from)));
      final next = sale.couponOn(now + worth);
      if (next == null ||
          next.off <= off ||
          !line.buy.buyableFor(from + units)) {
        return;
      }
      final more = sale.charged(now + worth) - paying;
      if (more > worth / 2 || (best != null && more >= best!.more)) return;
      best = (line: line, units: units, more: more, coupon: next);
    }

    for (final line in lines) {
      final need = line.need, step = line.buy.step;
      if (need.byEye || need.perMonth <= 0) continue;
      for (var units = step; units <= step * 3; units += step) {
        // Más de ocho meses guardado no es un ahorro.
        final lasts =
            (need.have + need.incoming + line.quantity + units) / need.perMonth;
        if (lasts > 8 && need.suggest < line.quantity + units) break;
        offer(line, line.quantity, units);
      }
    }
    for (final line in extras) {
      offer(line, 0, line.quantity);
    }
    return best;
  }

  /// Las que caben en lo que queda del mes junto con este pedido. A quien no ve
  /// el presupuesto se le ofrecen todas.
  List<StockOrderOffer> offersWithin(PurchaseMonth? month) => [
        for (final entry in offers)
          if (month?.fits((payable + paid(entry.net)).round()) ?? true) entry,
      ];

  bool get hasTotal =>
      lines.every((l) => l.net > 0) &&
      _included.every((l) => l.net > 0) &&
      added.every((l) => netOf(l) != null);
  bool get hasListings => added.any((l) => l.isListing);
  bool get canOrder =>
      lines.isNotEmpty ||
      _included.isNotEmpty ||
      added.any((l) => !l.isListing);
  Iterable<StockCartLine> get toOrder sync* {
    for (final job in _included) {
      yield job.edit;
    }
    for (final line in lines) {
      yield line.edit;
    }
    yield* added.where((l) => !l.isListing);
  }

  Iterable<StockOrderJobLine> get _included =>
      jobs.where((line) => line.included);

  int get count => lines.length + _included.length + added.length;
  int get units =>
      lines.fold<int>(0, (sum, l) => sum + l.units) +
      _included.fold<int>(0, (sum, l) => sum + l.units) +
      added.fold<int>(0, (sum, l) => sum + l.quantity);
  bool get isEmpty => lines.isEmpty && _included.isEmpty && added.isEmpty;
  bool get isNotEmpty => !isEmpty;

  double get net =>
      lines.fold(0.0, (sum, line) => sum + line.net) +
      _included.fold(0.0, (sum, line) => sum + line.net) +
      added.fold(0.0, (sum, line) => sum + (netOf(line) ?? 0));

  /// Lo que cuesta una línea puesta aparte, sin IVA.
  double? netOf(StockCartLine line) => sale == null ? line.net : line.listNet;

  /// Lo que se paga por un costo neto de este proveedor.
  double paid(double net) => noTax ? net : net * 1.19;

  /// Lo que se paga por una línea. El precio publicado ya es el final.
  double? paidFor(StockCartLine line) => switch (netOf(line)) {
        null => null,
        final net => line.isListing ? net : paid(net),
      };

  /// El código que alcanza este pedido.
  AliCoupon? get coupon => sale?.couponOn(listed);

  /// Lo que se paga por el pedido entero.
  double get payable => sale?.charged(listed) ?? listed;

  /// Lo que suman sus cosas, antes del cupón.
  double get listed =>
      lines.fold(0.0, (sum, line) => sum + paid(line.net)) +
      _included.fold(0.0, (sum, line) => sum + paid(line.net)) +
      added.fold(0.0, (sum, line) => sum + (paidFor(line) ?? 0));

  static int payableOf(List<StockOrder> orders) =>
      orders.fold(0.0, (sum, order) => sum + order.payable).round();

  /// Cuántos de cada producto: lo de un trabajo y lo que es para tener se piden
  /// juntos.
  Map<String, int> get quantities {
    final units = <String, int>{};
    void add(String? productId, int quantity) {
      if (productId == null || productId.isEmpty) return;
      units[productId] = (units[productId] ?? 0) + quantity;
    }

    for (final line in _included) {
      add(line.part.productId, line.quantity);
    }
    for (final line in lines) {
      add(line.buy.productId, line.quantity);
    }
    for (final line in added.where((l) => !l.isListing)) {
      add(line.productId, line.quantity);
    }
    return units;
  }

  /// El mensaje para el proveedor. Pregunta si lo tiene y cuánto es, que es
  /// como se hace cada pedido. Cada línea lleva «8 × …»: así la base reconoce
  /// que fue el pedido lo que salió (20261216193000). Lo que [dues] quedó
  /// debiendo de antes va al final: es cuando se puede descontar.
  String message({String? greeting, Iterable<SupplierDue> dues = const []}) {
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
      if (line.buy.productId.isEmpty) {
        buffer.write('\n• ${line.quantity} × ${line.need.label}');
      } else {
        add(line.buy.productId, line.buy.name, line.buy.sku);
      }
    }
    for (final line in added.where((l) => !l.isListing)) {
      if (line.productId case final id?) {
        add(id, line.title, line.buy?.sku);
      } else {
        buffer.write('\n• ${line.quantity} × ${line.title}');
      }
    }
    if (supplierDuesInOrder(dues) case final owed?) {
      buffer.write('\n\n$owed');
    }
    buffer.write('\n\n¿Me confirma si lo tiene y el total? Gracias.');
    return buffer.toString();
  }
}

/// Lo que no puede faltar: la lista, lo que se decide de cada cosa y el pedido
/// que se va armando. El equipo comparte sus decisiones por taller.
class StockNeedsController extends ChangeNotifier {
  StockNeedsController({StockNeedsService? service, JobPartsService? parts})
      : _service = service ?? StockNeedsService(),
        _parts = parts ?? JobPartsService.shared {
    AliPurchaseRun.registered.addListener(_purchased);
  }

  /// Una compra de AliExpress quedó en el ERP: lo que trae ya no falta.
  void _purchased() {
    if (_needs != null) unawaited(load());
  }

  final StockNeedsService _service;
  final JobPartsService _parts;

  StockNeeds? _needs;
  List<StockOffer> _offers = const [];
  Object? _error;
  bool _disposed = false;
  Future<void>? _loading;
  final Set<String> _busy = {};

  // Las propuestas se leen de la necesidad. Sólo las decisiones de equipo
  // viven en _cart. Mientras se escribe se muestra el total recién elegido.
  final Map<String, StockCartLine> _cart = {};
  final Map<String, StockCartLine> _pending = {};
  final Map<String, Future<bool>> _writing = {};
  final List<String> _notices = [];
  int _readId = 0;
  int _offersId = 0;
  int _forecastRevision = 0;
  // Una señal del carro actualiza cantidades sin volver a pedir la curva
  // de la fila abierta. El stock, la demanda o una lectura explícita sí.
  Object forecastIdentity(StockNeed n) => (
        _tenant,
        _forecastRevision,
        n.key,
        n.have,
        n.coming,
        n.onSite,
        n.perMonth,
        n.suggest,
        n.buy?.productId,
        n.buy?.supplierId,
      );
  int _localVersion = 0;
  String? _tenant;
  AsyncCallback? _stopWatching;
  bool _watching = false;
  Future<AsyncCallback>? _draftWatch;
  String? _draftTenant;
  Set<String> _pendingChats = const {};

  bool _refreshAgain = false;

  String? takeNotice() => _notices.isEmpty ? null : _notices.removeAt(0);
  bool get cartBusy => _writing.isNotEmpty;

  List<StockSupplier> get suppliers {
    final data = _needs;
    if (data == null) return const [];
    return data.cartSuppliers.isEmpty ? data.suppliers : data.cartSuppliers;
  }

  String? get aliSupplierId => suppliers.where((s) => s.ali).firstOrNull?.id;
  StockSupplier? supplier(String supplierId) =>
      suppliers.where((s) => s.id == supplierId).firstOrNull;

  /// Cómo se decidió la compra de AliExpress de hoy.
  PurchasePlan? get plan => _needs?.plan;

  StockNeed? needFor(String? key) =>
      needs?.where((n) => n.key == key).firstOrNull;
  StockCartLine? _line(String key) => _pending[key] ?? _cart[key];

  Iterable<StockCartLine> get _lines sync* {
    for (final k in _cart.keys) {
      yield _pending[k] ?? _cart[k]!;
    }
    for (final k in _pending.keys) {
      if (!_cart.containsKey(k)) yield _pending[k]!;
    }
  }

  StockCartLine? listingLine(
          String supplierId, String itemId, String variantKey) =>
      _line(StockCartLine.listingKey(supplierId, itemId, variantKey));

  StockCartLine? productLine(String supplierId, String productId) =>
      _line('product:$supplierId:$productId');

  StockCartLine? needLine(StockNeed need) => _line('need:${need.key}');

  /// Si otra persona se adelantó, primero se ve su cantidad y autor.
  /// El nuevo total se envía sólo después de una segunda acción explícita.
  Future<StockCartLine?> saveListing({
    required String supplierId,
    required Map<String, dynamic> listing,
    required int quantity,
    required int revision,
    String? needKey,
    String? productId,
  }) =>
      saveChoice(StockCartLine(
          kind: 'listing',
          supplierId: supplierId,
          quantity: quantity,
          revision: revision,
          listing: listing,
          needKey: needKey,
          productId: productId));

  Future<StockCartLine?> saveChoice(StockCartLine change) async {
    if (_writing.containsKey(change.key)) throw StateError('Edición en curso');
    final result = await _service.saveCart(change);
    final line = result.line;
    if (line == null) {
      await load();
      throw StateError('Esta línea ya cambió');
    }
    _localVersion++;
    _cart[change.key] = line;
    _notify();
    return result.ok ? null : line;
  }

  /// Una escritura a la vez por identidad. Si se pulsa + varias veces, se
  /// manda el último total con la revisión devuelta por la orden anterior.
  Future<bool> editLine(StockCartLine line, int quantity) {
    final key = line.key;
    _pending[key] =
        line.edit(units: quantity.clamp(0, line.isListing ? 100000 : 500));
    final result = _writing.putIfAbsent(key, () => _flush(key));
    _notify();
    return result;
  }

  Future<bool> _flush(String key) async {
    try {
      var version = _pending[key]!.revision;
      while (true) {
        final choice = _pending[key]!;
        final result = await _service.saveCart(choice.edit(expected: version));
        final saved = result.line;
        if (saved != null) {
          _localVersion++;
          _cart[key] = saved;
        }
        if (!result.ok || saved == null) {
          _notices.add(saved == null || saved.quantity == 0
              ? 'La línea ya cambió'
              : 'Ya está en el carro · ${saved.quantity} · ${saved.actor}');
          unawaited(load());
          return false;
        }
        if (identical(_pending[key], choice)) break;
        version = saved.revision;
      }
      return true;
    } catch (error) {
      debugPrint('[StockCart] save failed: $error');
      _notices.add('No se guardó el cambio');
      return false;
    } finally {
      _pending.remove(key);
      _writing.remove(key);
      _notify();
    }
  }

  Future<bool> removeLines(List<StockCartLine> lines) async {
    if (cartBusy || lines.isEmpty) return false;
    try {
      await _service.removeCart(lines);
      await load();
      return true;
    } catch (error) {
      debugPrint('[StockCart] remove failed: $error');
      await load();
      return false;
    }
  }

  Future<void> _watch(String tenantId) async {
    if (_watching || _stopWatching != null) return;
    _watching = true;
    try {
      final stop = await _service.watchCart(tenantId, _invalidated);
      if (_disposed || _tenant != tenantId) {
        await stop();
      } else {
        _stopWatching = stop;
      }
    } catch (error) {
      debugPrint('[StockCart] watch failed: $error');
    } finally {
      _watching = false;
    }
  }

  void _syncDrafts() {
    _pendingChats = {
      for (final l in _cart.values)
        if (l.pendingChatId != null) l.pendingChatId!
    };
    final tenant = _pendingChats.isEmpty ? null : _tenant;
    if (_draftTenant == tenant) return;
    _stopDrafts();
    if (tenant == null) return;
    _draftTenant = tenant;
    _draftWatch = _startDrafts(tenant);
  }

  Future<AsyncCallback> _startDrafts(String tenant) async {
    try {
      return await _service.watchDrafts(tenant, (chatId) {
        if (_draftTenant == tenant &&
            (chatId == null || _pendingChats.contains(chatId))) {
          _invalidated();
        }
      });
    } catch (error) {
      debugPrint('[StockCart] draft watch failed: $error');
      if (_draftTenant == tenant) _draftTenant = null;
      return () async {};
    }
  }

  void _stopDrafts() {
    _draftTenant = null;
    final watching = _draftWatch;
    _draftWatch = null;
    if (watching != null) unawaited(watching.then((stop) => stop()));
  }

  void _invalidated() {
    if (_disposed) return;
    if (_loading != null) {
      _refreshAgain = true;
    } else {
      unawaited(_load(cartSignal: true));
    }
  }

  List<StockNeed>? get needs => _needs?.needs;

  bool get forecastEnabled => _needs?.forecastEnabled ?? false;
  double? get tightMoney => _needs?.tightMoney;

  Future<StockForecast> detail(String key) => _service.detail(key);

  /// Cómo se elige una cosa que se compra en AliExpress.
  Future<PurchaseCard> card(String key) => _service.card(key);

  /// Lo que alguien decide de una opción cambia lo que se compra: se lee de nuevo
  /// sin esperar la lista.
  Future<PurchaseCard> sayOption(
      String key, PurchaseOption option, PurchaseSay say) async {
    final card = await _service.sayOption(key, option, say);
    unawaited(load());
    return card;
  }

  Future<PurchaseCard> retireLesson(String key, String id) async {
    final card = await _service.retireLesson(key, id);
    unawaited(load());
    return card;
  }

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

  Future<void> load() => _load();
  Future<void> _load({bool cartSignal = false}) =>
      _loading ??= _read(cartSignal: cartSignal).whenComplete(() {
        _loading = null;
        if (_refreshAgain && !_disposed) {
          _refreshAgain = false;
          unawaited(_load(cartSignal: true));
        }
      });

  Future<void> _read({bool cartSignal = false}) async {
    final read = ++_readId;
    final version = _localVersion;
    // Lo que alguien decide en el carro no cambia qué conviene: se filtra aquí.
    if (!cartSignal) unawaited(_readOffers());
    try {
      final parts = _parts.load();
      final data = await _service.load();
      await parts;
      if (_disposed || _readId != read) return;
      final previousTenant = _tenant;
      if (_tenant != data.tenantId) {
        final old = _stopWatching;
        _stopWatching = null;
        if (old != null) unawaited(old());
        _tenant = data.tenantId;
      }
      if (_tenant case final tenant?) unawaited(_watch(tenant));
      if (!cartSignal) _forecastRevision++;
      _needs = data;
      // No reemplazar una escritura ya confirmada con una foto más antigua.
      if (version == _localVersion || data.tenantId != previousTenant) {
        _cart
          ..clear()
          ..addEntries(data.cart.map((line) => MapEntry(line.key, line)));
      } else {
        _invalidated();
      }
      _syncDrafts();
      _error = null;
    } catch (error) {
      if (read != _readId) return;
      debugPrint('[StockNeeds] load failed: $error');
      _error = error;
    }
    _notify();
  }

  /// Es una ayuda: la lista no la espera, y si no carga el pedido sigue igual.
  Future<void> _readOffers() async {
    final read = ++_offersId;
    try {
      final offers = await _service.offers();
      if (_disposed || _offersId != read) return;
      _offers = offers;
      _notify();
    } catch (error) {
      debugPrint('[StockNeeds] offers not loaded: $error');
    }
  }

  /// Lo que se le puede sumar al pedido de ese proveedor. Lo que alguien ya
  /// decidió, o ya no falta, no se ofrece.
  List<StockOrderOffer> _offersOf(String supplierId) => [
        for (final offer in _offers)
          if (offer.buy.supplierId == supplierId)
            if (needFor(offer.needKey) case final need?
                when needLine(need) == null &&
                    _uncovered(need) > 0 &&
                    buyOf(need)?.supplierId != supplierId)
              StockOrderOffer(need: need, offer: offer),
      ];

  /// Lo que falta pasa a este pedido, con el producto y la cantidad ofrecidos, y
  /// sale del suyo.
  Future<void> take(StockOrderOffer entry) async {
    final saved =
        await _changeNeed(entry.need, entry.offer.buy, entry.offer.units);
    // Lo que el de siempre no tiene o ya debe no estaba en su pedido.
    if (_disposed || !saved || entry.need.held) return;
    if (entry.offer.usualSupplier case final name?) {
      _notices.add('Sale del pedido a $name');
      _notify();
    }
  }

  /// Agrega lo que lleva al cupón que sigue ([StockOrder.boost]).
  Future<bool> addBoost(StockOrder order, StockBoost boost) {
    final goes =
        order.lines.any((line) => line.need.key == boost.line.need.key);
    return editInOrder(
        boost.line.edit, (goes ? boost.line.quantity : 0) + boost.units);
  }

  /// Un cambio hecho desde el pedido de un proveedor. Sacar de ahí lo que era de
  /// otro lo devuelve al suyo: sigue faltando. Lo que no iba solo vuelve a estar
  /// así: un cero sería decidir que no se pide, y no volvería cuando le llegue.
  Future<bool> editInOrder(StockCartLine line, int quantity) async {
    final need =
        quantity == 0 && line.kind == 'need' ? needFor(line.needKey) : null;
    final usual = need?.buy;
    if (need == null ||
        need.suggest <= 0 ||
        usual?.supplierId == null ||
        (usual!.supplierId == line.supplierId && !usual.held)) {
      return editLine(line, quantity);
    }
    // Una cantidad que todavía se guarda va primero: después se suelta.
    await _writing[line.key];
    final saved = _cart[line.key];
    if (_disposed || saved == null || _writing.containsKey(line.key)) {
      return false;
    }
    _pending[line.key] = saved.edit(units: 0);
    final released = _writing[line.key] =
        _release(saved, usual.held ? null : usual.supplier);
    _notify();
    return released;
  }

  Future<bool> _release(StockCartLine line, String? supplier) async {
    try {
      final result = await _service.releaseCart(line);
      _localVersion++;
      if (result.ok) {
        _cart.remove(line.key);
        if (supplier != null) _notices.add('Vuelve al pedido a $supplier');
      } else {
        if (result.line case final seen?) _cart[line.key] = seen;
        _notices.add('La línea ya cambió');
      }
      unawaited(load());
      return result.ok;
    } catch (error) {
      debugPrint('[StockCart] release failed: $error');
      _notices.add('No se guardó el cambio');
      return false;
    } finally {
      _pending.remove(line.key);
      _writing.remove(line.key);
      _notify();
    }
  }

  StockNeedBuy? buyOf(StockNeed need) {
    final line = needLine(need);
    if (line == null) return need.buy;
    if (line.buy != null) return line.buy;
    if (line.supplierId == null) return need.buy;
    return StockNeedBuy(
        productId: line.productId ?? '',
        name: need.label,
        supplierId: line.supplierId,
        supplier: line.supplier ?? supplier(line.supplierId!)?.name);
  }

  void pick(StockNeed need, StockNeedProduct product) {
    final buy = product.asBuy;
    if (buy == null) return;
    final qty = quantityOf(need);
    unawaited(_changeNeed(need, buy, qty > 0 ? qty : _proposed(need)));
  }

  Future<bool> _changeNeed(StockNeed need, StockNeedBuy? buy, int quantity) {
    final change = StockCartLine(
        kind: 'need',
        quantity: quantity,
        needKey: need.key,
        supplierId: buy?.supplierId,
        productId: buy?.productId == '' ? null : buy?.productId,
        buy: buy,
        revision: needLine(need)?.revision ?? 0);
    return editLine(change, quantity);
  }

  /// Cuántas van en el pedido. Lo que su proveedor hoy no tiene, o ya debe, no
  /// va solo: pedírselo igual lo decide una persona.
  int quantityOf(StockNeed need) =>
      needLine(need)?.quantity ?? (need.held ? 0 : _uncovered(need));

  /// Lo que falta y nadie ha decidido. Si ya se eligió una publicación o una
  /// ficha aparte, su cantidad cubre la propuesta viva.
  int _uncovered(StockNeed need) {
    var proposed = need.suggest;
    if (proposed <= 0) return 0;
    for (final l in _lines) {
      if (l.kind != 'product' && !l.isListing) continue;
      if (!l.coversNeed || l.fellThrough) continue;
      if (l.needKey == need.key ||
          (l.productId != null && l.productId == need.buy?.productId)) {
        proposed -= l.quantity;
      }
    }
    return proposed.clamp(0, need.suggest);
  }

  /// Cuánto conviene pedir, esté o no en el pedido.
  int _proposed(StockNeed need) => need.suggest > 0
      ? need.suggest
      : need.topup > 0
          ? need.topup
          : 1;

  void setQuantity(StockNeed need, int quantity) {
    final line = needLine(need);
    unawaited(quantity <= 0 && need.held && line != null
        ? editInOrder(line, 0)
        : _changeNeed(need, buyOf(need), quantity));
  }

  /// Lleva lo que la compra entera había dejado fuera. Lo que decide una persona
  /// manda, y la base vuelve a decir dónde se compra.
  Future<void> takeAnyway(StockNeed need, int quantity) async {
    await _changeNeed(need, buyOf(need), quantity);
    await load();
  }

  /// Entra al pedido con lo que conviene, o sale.
  void toggle(StockNeed need) =>
      setQuantity(need, quantityOf(need) > 0 ? 0 : _proposed(need));

  /// Saca del pedido un repuesto de un trabajo, o lo devuelve.
  void toggleJob(StockOrderJobLine line) {
    unawaited(editLine(line.edit, line.included ? 0 : line.quantity));
  }

  /// Lo que esperan los trabajos y nadie ha pedido, por proveedor.
  Map<String, List<StockOrderJobLine>> _jobLines(
      AliSale? Function(String supplierId) saleOf) {
    final bySupplier = <String, List<StockOrderJobLine>>{};
    for (final job in _parts.jobs) {
      for (final part in job.parts) {
        final buy = part.buy;
        if (part.step != JobPartStep.missing ||
            part.productId == null ||
            buy == null) {
          continue;
        }
        final decision = _line('job:${part.id}');
        bySupplier.putIfAbsent(buy.supplierId, () => []).add(StockOrderJobLine(
              job: job,
              part: part,
              // El que quizás ya se pidió no va solo: se suma a mano. La base
              // hace lo mismo (`stock_orders_internal`).
              included: decision == null
                  ? part.heard == null
                  : decision.quantity != 0,
              decision: decision,
              couponApart: saleOf(buy.supplierId) != null,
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
      // No volver a ofrecer como extra algo ya cubierto por otra ficha o por
      // una publicación confirmada, ni lo que su proveedor no tiene o ya debe.
      if (quantityOf(need) <= 0 &&
          needLine(need) == null &&
          (need.suggest > 0 || need.held)) {
        continue;
      }
      if (quantityOf(need) <= 0 && need.topup <= 0 && need.suggest <= 0) {
        continue;
      }
      // Lo que espera por plata no se ofrece para sumar de paso.
      if (quantityOf(need) <= 0 && need.waits) continue;
      bySupplier.putIfAbsent(supplierId, () => []).add(need);
    }
    // Sólo AliExpress: los demás no cobran con cupón.
    final sale = needs.sale?.couponApart == true ? needs.sale : null;
    AliSale? saleOf(String supplierId) =>
        supplier(supplierId)?.ali == true ? sale : null;
    StockOrderLine line(StockNeed need, int quantity) {
      final buy = buyOf(need)!;
      return StockOrderLine(
          need: need,
          buy: buy,
          quantity: quantity,
          couponApart: saleOf(buy.supplierId!) != null,
          decision: needLine(need));
    }

    final jobLines = _jobLines(saleOf);
    final additions = <String, List<StockCartLine>>{};
    for (final l in _lines) {
      if (l.quantity == 0 || l.kind == 'job' || l.supplierId == null) continue;
      if (l.kind == 'need' &&
          bySupplier[l.supplierId]?.any((n) => n.key == l.needKey) == true) {
        continue;
      }
      additions.putIfAbsent(l.supplierId!, () => []).add(l);
    }
    final orders = [
      for (final supplierId in {
        ...jobLines.keys,
        ...bySupplier.keys,
        ...additions.keys
      })
        _whole(StockOrder(
          supplierId: supplierId,
          supplier: needs.supplier(supplierId)?.name ??
              jobLines[supplierId]?.first.part.buy?.supplier ??
              additions[supplierId]?.first.supplier ??
              (bySupplier[supplierId] == null
                  ? null
                  : buyOf(bySupplier[supplierId]!.first)?.supplier) ??
              'Proveedor',
          chatId: needs.supplier(supplierId)?.chatId,
          noTax: supplier(supplierId)?.noTax ?? false,
          sale: saleOf(supplierId),
          payback: cartBusy ? null : needs.payback[supplierId],
          jobs: jobLines[supplierId] ?? const [],
          added: additions[supplierId] ?? const [],
          offers: _offersOf(supplierId),
          lines: [
            for (final need in bySupplier[supplierId] ?? const <StockNeed>[])
              if (quantityOf(need) > 0) line(need, quantityOf(need)),
          ],
          extras: [
            for (final need in bySupplier[supplierId] ?? const <StockNeed>[])
              if (quantityOf(need) <= 0) line(need, _proposed(need)),
          ],
        )),
    ];
    orders.sort((a, b) {
      if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
      if (a.jobs.isEmpty != b.jobs.isEmpty) return a.jobs.isEmpty ? 1 : -1;
      final byNet = b.net.compareTo(a.net);
      return byNet != 0 ? byNet : a.supplier.compareTo(b.supplier);
    });
    return orders;
  }

  StockOrder _whole(StockOrder order) =>
      supplier(order.supplierId)?.ali == true ? order.inOnePage : order;

  /// Primera fila en que la misma cuenta del panel da «Se pasa», en lo que
  /// se paga: con IVA, salvo a quien no lo cobra aparte.
  /// Los repuestos de trabajos y lo elegido fuera de la lista ya cuentan.
  /// Sin costo conocido no hay un corte fiable.
  static String? firstOverBudget(
    List<StockOrder> orders,
    List<StockNeed> ranked,
    bool Function(int payable) isOver,
  ) {
    final costs = <String, double>{};
    var committed = 0.0;
    for (final order in orders) {
      if (!order.hasTotal) return null;
      for (final l in order.added) {
        committed += order.paidFor(l)!;
      }
      for (final job in order._included) {
        if (job.net <= 0) return null;
        committed += order.paid(job.net);
      }
      for (final line in order.lines) {
        if (line.net <= 0) return null;
        costs[line.need.key] = order.paid(line.net);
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
      if (isOver(committed.round())) return need.key;
    }
    return null;
  }

  /// Si se repone o se compra a pedido, y su mínimo. Devuelve el error si no
  /// se guardó.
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

  /// La nota de una marca en este tipo de pieza o, con [productId], la de esa
  /// ficha sola. Sin [value] vuelve a la propuesta.
  Future<Object?> grade(
    StockNeed need, {
    String? brandId,
    String? productId,
    double? value,
    String? reason,
  }) =>
      _run('grade:${productId ?? brandId}', () async {
        await _service.saveGrade(
          need.kind,
          brandId: productId == null ? brandId : null,
          productId: productId,
          value: value,
          reason: reason,
        );
        await _read();
      });

  /// Cómo le ha ido en el taller. Si no se pudo leer, no se dice nada: la nota
  /// se corrige igual.
  Future<PartGradeRecord?> gradeRecord(
    StockNeed need, {
    String? brandId,
    String? productId,
  }) async {
    try {
      return await _service.gradeRecord(need.kind,
          brandId: brandId, productId: productId);
    } catch (error) {
      debugPrint('[StockNeeds] grade record failed: $error');
      return null;
    }
  }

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
    final waiting = _writing.values.toList();
    if (waiting.isNotEmpty && (await Future.wait(waiting)).contains(false)) {
      return null;
    }
    final current =
        orders.where((o) => o.supplierId == order.supplierId).firstOrNull;
    if (current == null || !current.canOrder) return null;
    final shown = order.toOrder.toList();
    final lines = current.toOrder.toList();
    if (shown.length != lines.length) return null;
    final pendingKeys = {for (final l in shown) l.key: l};
    for (final l in lines) {
      final was = pendingKeys[l.key];
      if (was == null ||
          l.quantity != was.quantity ||
          l.productId != was.productId ||
          (waiting.isEmpty && was.revision != l.revision)) {
        return null;
      }
    }
    final failure = await _run(order.supplierId, () async {
      ids = await _service.ask(
        order.supplierId,
        lines,
        conversationId: inChat ? order.chatId : null,
      );
      await _read();
    });
    if (failure != null) unawaited(load());
    return ids;
  }

  /// Dice si [found] es la misma cosa que ese producto y vuelve a leer la lista:
  /// con su precio puede cambiar cuánto conviene pedir. Nulo si quedó.
  Future<Object?> decideFind(
          String productId, AliOtherListing found, bool? same) =>
      _run('find:$productId', () async {
        try {
          await _service.decideFind(productId, found.itemId, found.skuId, same);
        } finally {
          // Si ya no estaba, la lista trae la que quedó.
          await _read();
        }
      });

  Future<Object?> cancelAsks(String busyKey, List<String> ids) =>
      _run(busyKey, () async {
        await _service.cancelAsks(ids);
        await _read();
      });

  /// Un pedido atrasado que no va a llegar: lo que traía vuelve a pedirse. Con
  /// [reopen], se espera de nuevo.
  Future<Object?> closeOrder(String busyKey, String orderId,
          {bool reopen = false}) =>
      _run(busyKey, () async {
        await _service.closeOrder(orderId, reopen: reopen);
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
    AliPurchaseRun.registered.removeListener(_purchased);
    _stopDrafts();
    final stop = _stopWatching;
    if (stop != null) unawaited(stop());
    super.dispose();
  }
}
