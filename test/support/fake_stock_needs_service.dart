import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/purchases/models/part_grade.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_card.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_forecast.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_offer.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_service.dart';

/// Responde como `stock_needs_v1` y sus comandos (20261216190000 y
/// 20261216193000) sin una base. Todo producto, proveedor y cifra es inventado.
class FakeStockNeedsService implements StockNeedsService {
  FakeStockNeedsService({List<Map<String, Object?>>? needs})
      : needs = needs ?? defaultNeeds();

  List<Map<String, Object?>> needs;
  bool forecastEnabled = false;

  /// Con cuánta plata se contó cuando no alcanza para todo.
  double? tightMoney;

  /// La campaña de AliExpress que está abierta, con sus códigos.
  Map<String, Object?>? sale;
  int detailLoads = 0;
  Map<String, Object?> forecast = const {};
  Map<String, Object?> calendar = const {'events': []};

  /// Lo que contesta `stock_order_offers_v1`.
  List<Map<String, Object?>> orderOffers = const [];
  Object? offersError;
  int offerLoads = 0;

  @override
  Future<List<StockOffer>> offers() async {
    offerLoads++;
    if (offersError case final error?) throw error;
    return [
      for (final entry in orderOffers)
        if (StockOffer.fromMap(entry) case final offer?) offer,
    ];
  }

  @override
  Future<StockForecast> detail(String key) async {
    detailLoads++;
    if (loadError case final error?) throw error;
    return StockForecast.fromMap({'key': key, ...forecast});
  }

  /// Cómo se elige cada cosa, como lo contesta `purchase_card_v1`.
  Map<String, Map<String, Object?>> cards = {};
  final said = <(String, String, PurchaseSay)>[];
  final retired = <String>[];

  /// Cómo se decidió la compra entera (`stock_needs_v1.plan`).
  Map<String, Object?>? plan;
  Map<String, Object?>? payback;

  @override
  Future<PurchaseCard> card(String key) async {
    if (loadError case final error?) throw error;
    return PurchaseCard.fromMap({'key': key, ...?cards[key]})!;
  }

  @override
  Future<PurchaseCard> sayOption(
      String key, PurchaseOption option, PurchaseSay say) async {
    if (writeError case final error?) throw error;
    said.add((key, option.itemId, say));
    return card(key);
  }

  @override
  Future<PurchaseCard> retireLesson(String key, String id) async {
    if (writeError case final error?) throw error;
    retired.add(id);
    final lessons = cards[key]?['lessons'] as List?;
    cards[key] = {
      ...?cards[key],
      'lessons': [
        for (final entry in lessons ?? const [])
          if ((entry as Map)['id'] != id) entry,
      ],
    };
    return card(key);
  }

  @override
  Future<StockEvents> events() async => StockEvents.fromMap(calendar);

  @override
  Future<void> saveEvent(StockEvent event) async =>
      _write('save ${event.params}');

  @override
  Future<void> dismissEvent(String id) async => _write('dismiss $id');

  @override
  Future<void> saveCycle(
          String supplierId, int everyDays, int leadDays) async =>
      _write('cycle $supplierId $everyDays $leadDays');

  Object? loadError;
  Object? writeError;
  int loads = 0;

  String actor = 'Leo';
  String tenant = 'taller';
  final cart = <String, StockCartLine>{};
  final subscribers = <VoidCallback>{};
  final saves = <StockCartLine>[];

  @override
  Future<AsyncCallback> watchCart(String tenantId, VoidCallback refresh) async {
    if (tenantId != tenant) throw StateError('Otro taller');
    subscribers.add(refresh);
    return () async {
      subscribers.remove(refresh);
    };
  }

  final chats = <ValueChanged<String?>>{};
  @override
  Future<AsyncCallback> watchDrafts(
      String tenantId, ValueChanged<String?> sent) async {
    if (tenantId != tenant) throw StateError('Otro taller');
    chats.add(sent);
    return () async {
      chats.remove(sent);
    };
  }

  void notifyCart() {
    for (final fn in subscribers.toList()) {
      fn();
    }
  }

  /// Con qué vuelve una línea guardada: la base lee de nuevo dónde se compra.
  StockNeedBuy? Function(StockCartLine line)? rebuy;

  @override
  Future<StockCartSave> saveCart(StockCartLine line) async {
    if (writeError case final error?) throw error;
    final previous = cart[line.key];
    if (line.revision != (previous?.revision ?? 0)) {
      return (ok: false, line: previous);
    }
    final saved = StockCartLine(
        kind: line.kind,
        quantity: line.quantity,
        buy: rebuy?.call(line) ?? line.buy,
        jobPartId: line.jobPartId,
        actor: actor,
        actorId: actor,
        revision: line.revision + 1,
        supplierId: line.supplierId,
        supplier: line.supplier,
        productId: line.productId,
        needKey: line.needKey,
        listing: line.listing,
        id: line.key,
        updatedAt: DateTime.utc(2026, 12, 20, 15));
    cart[line.key] = saved;
    saves.add(saved);
    // La que calza ocupa el lugar de la de siempre (20261229090000).
    final fixed = cart['need:${line.needKey}'];
    if (line.isListing &&
        line.quantity > 0 &&
        line.coversNeed &&
        fixed != null &&
        fixed.supplierId == line.supplierId &&
        fixed.quantity > 0) {
      cart[fixed.key] = fixed.edit(units: 0, expected: fixed.revision + 1);
    }
    notifyCart();
    return (ok: true, line: saved);
  }

  /// Lo que se dijo de cada publicación encontrada, y lo que cambia con eso.
  final finds = <(String, String, bool?)>[];
  void Function(String itemId, bool? same)? onFind;

  @override
  Future<void> decideFind(
      String productId, String itemId, String skuId, bool? same) async {
    if (writeError case final error?) throw error;
    finds.add((productId, itemId, same));
    onFind?.call(itemId, same);
  }

  /// Las decisiones que se soltaron.
  final released = <String>[];

  @override
  Future<StockCartSave> releaseCart(StockCartLine line) async {
    if (writeError case final error?) throw error;
    final previous = cart[line.key];
    if (previous != null && previous.revision != line.revision) {
      return (ok: false, line: previous);
    }
    cart.remove(line.key);
    released.add(line.key);
    notifyCart();
    return (ok: true, line: null);
  }

  @override
  Future<void> removeCart(List<StockCartLine> lines) async {
    for (final l in lines) {
      if (l.revision != (cart[l.key]?.revision ?? 0)) {
        throw StateError('Cambió');
      }
    }
    for (final l in lines) {
      await saveCart(l.edit(units: 0));
    }
  }

  /// Cada comando, en orden: `decide clave ritmo mínimo`, `check clave visto`,
  /// `ask proveedor producto×cantidad chat`, `cancel id`, `close id`, `reopen
  /// id`.
  final commands = <String>[];

  static const suppliers = [
    {'id': 'norte', 'name': 'Distribuidora Norte', 'chat': 'chat-norte'},
    {'id': 'afuera', 'name': 'Tienda de afuera'},
  ];

  static Map<String, Object?> need(
    String key,
    String label, {
    String family = 'Cámaras',
    String rhythm = 'always',
    String state = 'ok',
    double perMonth = 3,
    int have = 5,
    double coming = 0,
    double onSite = 0,
    int suggest = 0,
    int topup = 0,
    bool byEye = false,
    String? seen,
    String? seenAt,
    String supplier = 'norte',
    double cost = 2500,
    String? product,
    List<Map<String, Object?>> others = const [],
    List<Map<String, Object?>> asks = const [],
    int? minUnits,
    String? note,
    Map<String, Object?> costs = const {},
    List<Map<String, Object?>> late = const [],
  }) {
    final name = product ?? 'Producto de $label';
    final supplierName =
        suppliers.firstWhere((entry) => entry['id'] == supplier)['name'];
    return {
      'key': key,
      'label': label,
      'family': family,
      'by_eye': byEye,
      'rhythm': rhythm,
      'chosen': minUnits != null,
      'min_units': minUnits,
      'note': note,
      'per_month': perMonth,
      'used_year': perMonth * 12,
      'have': have,
      'coming': coming,
      'on_site': onSite,
      'seen': seen,
      'seen_at': seenAt,
      'months': byEye ? null : (have + coming + onSite) / perMonth,
      'state': state,
      'suggest': suggest,
      'topup': topup,
      'buy': {
        'product_id': 'p-$key',
        'name': name,
        'sku': 'SKU-$key',
        'cost': cost,
        'price': cost * 2.5,
        'bought_on': '2026-10-27',
        'supplier_id': supplier,
        'supplier': supplierName,
        ...costs,
        // Ya lo debe de un pedido atrasado.
        if (late.any((order) => order['supplier'] == supplierName))
          'late': true,
      },
      'products': [
        {
          'id': 'p-$key',
          'name': name,
          'sku': 'SKU-$key',
          'stock': have,
          'sold': perMonth * 8,
          'price': cost * 2.5,
          'cost': cost,
          'bought_on': '2026-10-27',
          'supplier_id': supplier,
          'supplier': supplierName,
          ...costs,
        },
        ...others,
      ],
      'asks': asks,
      'late': late,
    };
  }

  /// Una fila de `stock_order_offers_v1`: [supplier] también vende lo que en
  /// [key] es de otro.
  static Map<String, Object?> offer(
    String key,
    String product, {
    String supplier = 'norte',
    double cost = 350,
    int units = 5,
    int sooner = 12,
    bool due = true,
    String? usual = 'Tienda de afuera',
    double? usualCost = 300,
    double? usualGrade = 3,
    String? costOn = '2026-11-03',
    String? brand = 'Andina',
    double? grade = 3.5,
  }) =>
      {
        'key': key,
        'units': units,
        'sooner': sooner,
        'due': due,
        'usual_supplier': usual,
        'usual_cost': usualCost,
        'usual_grade': usualGrade,
        'cost_on': costOn,
        'buy': {
          'product_id': 'p-$supplier-$key',
          'name': product,
          'cost': cost,
          'price': cost * 2.5,
          'bought_on': costOn,
          'supplier_id': supplier,
          'supplier':
              suppliers.firstWhere((entry) => entry['id'] == supplier)['name'],
        },
        'brand': brand == null ? null : {'name': brand},
        'grade': grade == null ? null : {'value': grade},
      };

  static List<Map<String, Object?>> defaultNeeds() => [
        need('camara:27.5:auto', 'Cámara 27.5, válvula auto',
            state: 'none',
            perMonth: 3.7,
            have: 0,
            suggest: 8,
            product: 'CAMARA UNO 27.5X1.75/2.4 AV 48MM',
            others: [
              {
                'id': 'otra',
                'name': 'Cámara Dos 27.5 × 1.95/2.25',
                'stock': 0,
                'sold': 9,
                'cost': 2100,
                'bought_on': '2025-06-03',
                'supplier_id': 'afuera',
                'supplier': 'Tienda de afuera',
              },
              {
                'id': 'vieja',
                'name': 'Cámara Tres 27.5 auto',
                'stock': 0,
                'sold': 2,
                'cost': 2400,
              },
            ]),
        need('camara:29:francesa', 'Cámara 29, válvula francesa',
            state: 'low', perMonth: 2.2, have: 2, suggest: 3),
        need('adaptador-valvula', 'Adaptador de válvula',
            family: 'Accesorios',
            state: 'none',
            perMonth: 2.4,
            have: 0,
            suggest: 5,
            supplier: 'afuera',
            cost: 300),
        need('cadena:6-8', 'Cadena de 6 a 8 v',
            family: 'Transmisión',
            perMonth: 8.2,
            have: 11,
            topup: 6,
            cost: 3200),
        need('camara:29:auto', 'Cámara 29, válvula auto',
            perMonth: 10, have: 9, coming: 14),
        need('disco:160', 'Disco de 160 mm',
            family: 'Frenos', perMonth: 2, have: 4, onSite: 2),
        need('eje:trasero:perforado', 'Eje trasero perforado',
            family: 'Ruedas', state: 'over', perMonth: 1.1, have: 46),
        need('piola:freno', 'Piola de freno',
            family: 'Insumos',
            byEye: true,
            state: 'unseen',
            perMonth: 6,
            have: 40),
        need('parche', 'Parche',
            family: 'Insumos',
            byEye: true,
            state: 'ok',
            perMonth: 9,
            have: 60,
            seen: 'plenty',
            seenAt: '2026-12-13T15:00:00Z'),
        need('neumatico:26:mtb:economico', 'Neumático 26 MTB económico',
            family: 'Neumáticos',
            perMonth: 0.3,
            have: 0,
            coming: 2,
            minUnits: 2,
            note: 'Para salir del apuro',
            cost: 4000,
            asks: [
              {
                'id': 'ask-1',
                'quantity': 2,
                'asked_at': '2026-12-15T14:00:00Z',
                'supplier': 'Distribuidora Norte',
              },
            ]),
        need('cassette:9', 'Cassette de 9 v',
            family: 'Transmisión', rhythm: 'sometimes', perMonth: 0.4, have: 2),
        need('cadena:12', 'Cadena de 12 v',
            family: 'Transmisión',
            rhythm: 'order',
            state: 'none',
            perMonth: 0.1,
            have: 0),
      ];

  @override
  Future<StockNeeds> load() async {
    loads++;
    if (loadError case final error?) throw error;
    final response = StockNeeds.fromMap({
      'needs': needs,
      'suppliers': suppliers,
      'forecast_enabled': forecastEnabled,
      'tight_money': tightMoney,
      'sale': sale,
      'plan': plan,
      'payback': payback,
    })!;
    return StockNeeds(
        needs: response.needs,
        suppliers: response.suppliers,
        forecastEnabled: forecastEnabled,
        tightMoney: tightMoney,
        sale: response.sale,
        plan: response.plan,
        payback: response.payback,
        tenantId: tenant,
        cart: cart.values.toList(),
        cartSuppliers: [
          ...response.suppliers,
          const StockSupplier(
              id: 'ali', name: 'AliExpress', ali: true, noTax: true)
        ]);
  }

  Map<String, Object?> _need(String key) =>
      needs.firstWhere((need) => need['key'] == key);

  void _write(String command) {
    if (writeError case final error?) throw error;
    commands.add(command);
  }

  @override
  Future<void> decide(
    String key, {
    StockRhythm? rhythm,
    int? minUnits,
    String? note,
  }) async {
    _write('decide $key ${rhythm?.code} $minUnits');
    _need(key)
      ..['rhythm'] = rhythm?.code ?? 'always'
      ..['min_units'] = minUnits
      ..['chosen'] = rhythm != null || minUnits != null;
  }

  /// Como la base: la nota de la marca vale para todas sus fichas de ese tipo;
  /// la de una ficha sola, para ella; sin nota vuelve a la propuesta.
  @override
  Future<void> saveGrade(
    String kind, {
    String? brandId,
    String? productId,
    double? value,
    String? reason,
  }) async {
    if (gradeWait case final wait?) await wait;
    _write('grade $kind ${productId ?? brandId} $value'
        '${reason == null ? '' : ' «$reason»'}');
    for (final need in needs) {
      if ((need['key']! as String).split(':').first != kind) continue;
      for (final product in need['products']! as List) {
        final map = product as Map<String, Object?>;
        final before = map['grade'] as Map<String, Object?>?;
        final own = before?['own'] == true;
        if (productId != null ? map['id'] != productId : own) continue;
        if (productId == null && map['brand_id'] != brandId) continue;
        map['grade'] = value == null
            ? {
                'value': before!['proposed'],
                'proposed': before['proposed'],
                'reason': 'Propuesta de siempre.',
              }
            : {
                'value': value,
                'team': true,
                'at': '2026-12-16T13:32:00Z',
                'proposed': before?['proposed'],
                if (productId != null) 'own': true,
                if (reason != null && reason.isNotEmpty)
                  'reason': reason
                else if (before?['team'] == true)
                  'reason': before!['reason'],
              };
      }
    }
  }

  /// Lo puesto en trabajos y lo que hubo que cambiar de nuevo, por marca o
  /// ficha. Sin nada, no se puso ninguna.
  Map<String, (int, int)> records = const {};
  final recordsRead = <String>[];

  @override
  Future<PartGradeRecord?> gradeRecord(
    String kind, {
    String? brandId,
    String? productId,
  }) async {
    recordsRead.add('$kind ${productId ?? brandId}');
    final (put, again) = records[productId ?? brandId] ?? (0, 0);
    return PartGradeRecord(put: put, again: again);
  }

  /// Para dejar un guardado a medias.
  Future<void>? gradeWait;

  @override
  Future<void> check(String key, StockSeen seen) async {
    _write('check $key ${seen.code}');
    _need(key)
      ..['seen'] = seen.code
      ..['seen_at'] = '2026-12-16T13:32:00Z'
      ..['state'] = seen == StockSeen.plenty ? 'ok' : seen.code
      ..['suggest'] = seen == StockSeen.plenty ? 0 : 18;
  }

  @override
  Future<List<String>> ask(
    String supplierId,
    List<StockCartLine> cartLines, {
    String? conversationId,
  }) async {
    final quantities = <String, int>{};
    for (final l in cartLines) {
      final id = l.productId ?? l.needKey!;
      quantities[id] = (quantities[id] ?? 0) + l.quantity;
    }
    final lines = [
      for (final MapEntry(:key, :value) in quantities.entries) '$key×$value',
    ].join(' ');
    _write('ask $supplierId $lines ${conversationId ?? 'sin chat'}');
    if (conversationId == null) arrive(quantities);
    return [for (final product in quantities.keys) 'nuevo-$product'];
  }

  /// Cómo estaba cada cosa antes de pedirla: anular el pedido la devuelve.
  final _before = <String, Map<String, Object?>>{};

  /// Lo pedido ya cuenta como «viene».
  void arrive(Map<String, int> quantities) {
    cart.removeWhere((_, line) => quantities.containsKey(line.productId));
    for (final need in needs) {
      final buy = need['buy']! as Map;
      final quantity = quantities[buy['product_id']];
      if (quantity == null) continue;
      _before['nuevo-${buy['product_id']}'] = {
        for (final field in const ['coming', 'suggest', 'topup'])
          field: need[field],
      };
      need
        ..['coming'] = quantity
        ..['suggest'] = 0
        ..['topup'] = 0
        ..['asks'] = [
          {
            'id': 'nuevo-${buy['product_id']}',
            'quantity': quantity,
            'asked_at': '2026-12-16T13:32:00Z',
            'supplier': buy['supplier'],
          },
        ];
    }
  }

  @override
  Future<void> cancelAsks(List<String> ids) async {
    _write('cancel ${ids.join(' ')}');
    for (final need in needs) {
      for (final ask in need['asks']! as List) {
        final id = (ask as Map)['id'];
        if (ids.contains(id)) need.addAll(_before.remove(id) ?? const {});
      }
      need['asks'] = [
        for (final ask in need['asks']! as List)
          if (!ids.contains((ask as Map)['id'])) ask,
      ];
    }
  }

  /// Los pedidos cerrados, para volver a esperarlos.
  final _closed = <String, (Map<String, Object?>, Map<String, Object?>)>{};

  @override
  Future<void> closeOrder(String orderId, {bool reopen = false}) async {
    _write('${reopen ? 'reopen' : 'close'} $orderId');
    if (reopen) {
      final (need, order) = _closed.remove(orderId)!;
      need['late'] = [order];
      (need['buy']! as Map)['late'] = true;
      return;
    }
    for (final need in needs) {
      final late = (need['late']! as List).cast<Map<String, Object?>>();
      for (final order in late.where((o) => o['order_id'] == orderId)) {
        _closed[orderId] = (need, order);
        need['late'] = [
          for (final other in late)
            if (other != order) other,
        ];
        (need['buy']! as Map).remove('late');
      }
    }
  }
}
