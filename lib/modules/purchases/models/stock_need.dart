import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import 'ali_offer.dart';
import 'ali_sale.dart';
import 'purchase_plan.dart';
import 'part_grade.dart';
import 'stock_cart.dart';

/// Lo que no puede faltar, como lo leyó la base (`stock_needs_v1`).
@immutable
class StockNeeds {
  const StockNeeds(
      {required this.needs,
      this.suppliers = const [],
      this.cart = const [],
      this.tenantId,
      this.cartSuppliers = const [],
      this.forecastEnabled = false,
      this.payback = const {},
      this.tightMoney,
      this.sale,
      this.plan});

  final List<StockNeed> needs;
  final bool forecastEnabled;
  final Map<String, StockPayback> payback;

  /// La plata de una vuelta de proveedores, sólo cuando no alcanza para todo lo
  /// que vale la pena.
  final double? tightMoney;

  /// La campaña de AliExpress que está abierta, con sus códigos.
  final AliSale? sale;

  /// Cómo se decidió la compra de AliExpress de hoy.
  final PurchasePlan? plan;
  final List<StockSupplier> suppliers;
  final String? tenantId;
  final List<StockSupplier> cartSuppliers;
  final List<StockCartLine> cart;

  StockSupplier? supplier(String? id) {
    for (final supplier in suppliers.followedBy(cartSuppliers)) {
      if (supplier.id == id) return supplier;
    }
    return null;
  }

  StockNeeds withNeed(StockNeed updated) => StockNeeds(
        suppliers: suppliers,
        cart: cart,
        tenantId: tenantId,
        cartSuppliers: cartSuppliers,
        forecastEnabled: forecastEnabled,
        payback: payback,
        tightMoney: tightMoney,
        sale: sale,
        plan: plan,
        needs: [
          for (final need in needs) need.key == updated.key ? updated : need,
        ],
      );

  static StockNeeds? fromMap(Object? raw) {
    if (raw is! Map || raw['needs'] is! List) return null;
    return StockNeeds(
      forecastEnabled: raw['forecast_enabled'] == true,
      payback: {
        if (raw['payback'] case final Map orders)
          for (final entry in orders.entries)
            if (StockPayback.fromMap(entry.value) case final value?)
              entry.key as String: value,
      },
      tightMoney: _double(raw['tight_money']),
      sale: AliSale.fromMap(raw['sale']),
      plan: PurchasePlan.fromMap(raw['plan']),
      tenantId: raw['tenant_id'] as String?,
      cartSuppliers: [
        if (raw['cart_suppliers'] case final List list)
          for (final entry in list)
            if (StockSupplier.fromMap(entry) case final supplier?) supplier,
      ],
      cart: [
        if (raw['cart'] case final List list)
          for (final entry in list) StockCartLine.fromMap(entry as Map),
      ],
      needs: [
        for (final entry in raw['needs'] as List)
          if (StockNeed.fromMap(entry) case final need?) need,
      ],
      suppliers: [
        if (raw['suppliers'] case final List list)
          for (final entry in list)
            if (StockSupplier.fromMap(entry) case final supplier?) supplier,
      ],
    );
  }
}

/// Plazos desde la recepción, válidos para las cantidades cotizadas por la base.
@immutable
class StockPayback {
  const StockPayback(this.payable, this.months, this.lines);

  final int payable;
  final double? months;
  final Map<String, ({int quantity, double months})> lines;

  static StockPayback? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final payable = _int(raw['payable']);
    if (payable == null || payable <= 0) return null;
    return StockPayback(payable, _double(raw['months']), {
      if (raw['lines'] case final Map lines)
        for (final entry in lines.entries)
          if (entry.value case [int quantity, num months] when months > 0)
            entry.key as String: (
              quantity: quantity,
              months: months.toDouble()
            ),
    });
  }
}

/// A quién se le compra, y el chat donde se le pide.
@immutable
class StockSupplier {
  const StockSupplier(
      {required this.id,
      required this.name,
      this.chatId,
      this.ali = false,
      this.noTax = false});

  final String id;
  final String name;
  final String? chatId;
  final bool ali;

  /// Su última compra se registró sin IVA: el costo ya es lo que se paga.
  final bool noTax;

  static StockSupplier? fromMap(Object? raw) {
    if (raw is! Map || raw['id'] == null) return null;
    return StockSupplier(
      id: raw['id'].toString(),
      name: _oneLine(raw['name']),
      chatId: raw['chat']?.toString(),
      ali: raw['ali'] == true,
      noTax: raw['no_tax'] == true,
    );
  }
}

/// Algo que se le pidió a un proveedor por mensaje, o en un portal que no
/// manda correo. Cuenta como «viene» hasta que aparece el pedido de verdad.
@immutable
class StockAsk {
  const StockAsk({
    required this.id,
    required this.quantity,
    required this.askedAt,
    this.supplier,
  });

  final String id;
  final int quantity;
  final DateTime askedAt;
  final String? supplier;

  static StockAsk? fromMap(Object? raw) {
    if (raw is! Map || raw['id'] == null) return null;
    final askedAt = DateTime.tryParse(raw['asked_at']?.toString() ?? '');
    if (askedAt == null) return null;
    return StockAsk(
      id: raw['id'].toString(),
      quantity: _int(raw['quantity']) ?? 0,
      askedAt: askedAt,
      supplier: raw['supplier']?.toString(),
    );
  }
}

/// Un pedido que ya pasó en una semana lo más que ese proveedor ha demorado: dejó
/// de contar como que viene (`needs[].late`, 20261231193000).
@immutable
class StockLateOrder {
  const StockLateOrder({
    required this.id,
    required this.units,
    this.supplier,
    this.askedOn,
  });

  /// El de un pedido o, si se le pidió por mensaje, el de ese [StockAsk].
  final String id;
  final double units;
  final String? supplier;
  final DateTime? askedOn;

  static StockLateOrder? fromMap(Object? raw) {
    if (raw is! Map || raw['order_id'] == null) return null;
    return StockLateOrder(
      id: raw['order_id'].toString(),
      units: _double(raw['units']) ?? 0,
      supplier: raw['supplier'] == null ? null : _oneLine(raw['supplier']),
      askedOn: DateTime.tryParse(raw['asked_on']?.toString() ?? ''),
    );
  }
}

/// Una necesidad de stock: las fichas que sirven para lo mismo, sin mirar marca
/// ni proveedor (dueño, 2026-12-16: «el concepto detrás es si tenemos ejes
/// perforados… más allá de qué proveedor se compra»). Todo lo calcula la base
/// (`stock_needs_v1`, 20261216190000); aquí sólo se lee.
@immutable
class StockNeed {
  const StockNeed({
    required this.key,
    required this.label,
    required this.family,
    required this.byEye,
    required this.rhythm,
    required this.chosen,
    required this.perMonth,
    required this.usedYear,
    required this.have,
    required this.onSite,
    required this.coming,
    required this.state,
    required this.suggest,
    required this.topup,
    this.negatives = 0,
    this.worth,
    this.paybackMonths,
    this.waits = false,
    this.minUnits,
    this.note,
    this.months,
    this.lastUsedOn,
    this.seen,
    this.seenAt,
    this.buy,
    this.products = const [],
    this.asks = const [],
    this.late = const [],
  });

  final String key;
  final String label;
  final String family;

  /// Un insumo que el ERP no descuenta: manda lo que alguien vio.
  final bool byEye;
  final StockRhythm rhythm;

  /// El ritmo o el mínimo los eligió una persona.
  final bool chosen;
  final int? minUnits;
  final String? note;
  final double perMonth;
  final double usedYear;
  final DateTime? lastUsedOn;

  /// Lo que hay sin lo apartado en trabajos.
  final int have;

  /// Cuántas de sus fichas están en stock negativo: el número no es de fiar.
  final int negatives;

  /// En una caja que ya llegó y falta ingresar.
  final double onSite;
  final double coming;
  final StockSeen? seen;
  final DateTime? seenAt;

  /// Para cuántos meses alcanza con lo que viene.
  final double? months;
  final StockNeedState state;

  /// Lo que falta pedir.
  final int suggest;

  /// Lo que devuelve al mes cada peso puesto en la primera unidad: su ganancia
  /// por lo que se vende y por lo que demora. Ordena la lista.
  final double? worth;

  /// Vale la pena, y la plata de hoy alcanza sólo para lo que la devuelve antes.
  final bool waits;

  /// Las que se pedirían con más plata. Con la regla anterior, lo que conviene
  /// sumar si a ese proveedor ya se le pide algo.
  final int topup;
  final StockNeedBuy? buy;
  final List<StockNeedProduct> products;

  /// Lo pedido por mensaje que todavía no aparece en otra parte.
  final List<StockAsk> asks;

  /// Lo que ya debía haber llegado. No está en [coming].
  final List<StockLateOrder> late;

  double get incoming => onSite + coming;

  /// Falta y no va solo en el pedido de su proveedor ([StockNeedBuy.held]).
  bool get held => buy?.held ?? false;

  /// Se propone sola cuando hace falta. Un insumo, sólo si se usa seguido.
  bool get restocks =>
      byEye ? rhythm == StockRhythm.always : rhythm != StockRhythm.order;

  /// Plazo del pronóstico para [suggest] o, cuando no se pide, [topup].
  final double? paybackMonths;

  /// Qué tipo de pieza es: `camara`, `neumatico`. A él vale la nota de una
  /// marca.
  String get kind => key.split(':').first;

  bool matches(RowSearch search) =>
      search.isEmpty ||
      search.matches([
        label,
        for (final product in products) ...[
          product.name,
          product.sku,
          product.brand,
        ],
      ]);

  StockNeed copyWith(
          {StockSeen? seen, DateTime? seenAt, StockNeedState? state}) =>
      StockNeed(
        key: key,
        label: label,
        family: family,
        byEye: byEye,
        rhythm: rhythm,
        chosen: chosen,
        minUnits: minUnits,
        note: note,
        perMonth: perMonth,
        usedYear: usedYear,
        lastUsedOn: lastUsedOn,
        have: have,
        negatives: negatives,
        onSite: onSite,
        coming: coming,
        seen: seen ?? this.seen,
        seenAt: seenAt ?? this.seenAt,
        months: months,
        state: state ?? this.state,
        suggest: suggest,
        worth: worth,
        paybackMonths: paybackMonths,
        waits: waits,
        topup: topup,
        buy: buy,
        products: products,
        asks: asks,
        late: late,
      );

  static StockNeed? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString();
    final label = raw['label']?.toString();
    if (key == null || label == null) return null;
    return StockNeed(
      key: key,
      label: label,
      family: raw['family']?.toString() ?? '',
      byEye: raw['by_eye'] == true,
      rhythm: StockRhythm.fromCode(raw['rhythm']),
      chosen: raw['chosen'] == true,
      minUnits: _int(raw['min_units']),
      note: raw['note']?.toString(),
      perMonth: _double(raw['per_month']) ?? 0,
      usedYear: _double(raw['used_year']) ?? 0,
      lastUsedOn: DateTime.tryParse(raw['last_used_on']?.toString() ?? ''),
      have: _int(raw['have']) ?? 0,
      negatives: _int(raw['negatives']) ?? 0,
      onSite: _double(raw['on_site']) ?? 0,
      coming: _double(raw['coming']) ?? 0,
      seen: StockSeen.fromCode(raw['seen']),
      seenAt: DateTime.tryParse(raw['seen_at']?.toString() ?? ''),
      months: _double(raw['months']),
      state: StockNeedState.fromCode(raw['state']),
      suggest: _int(raw['suggest']) ?? 0,
      worth: _double(raw['worth']),
      paybackMonths: _double(raw['payback_months']),
      waits: raw['waits'] == true,
      topup: _int(raw['topup']) ?? 0,
      buy: StockNeedBuy.fromMap(raw['buy']),
      products: [
        if (raw['products'] case final List list)
          for (final entry in list)
            if (StockNeedProduct.fromMap(entry) case final product?) product,
      ],
      asks: [
        if (raw['asks'] case final List list)
          for (final entry in list)
            if (StockAsk.fromMap(entry) case final ask?) ask,
      ],
      late: [
        if (raw['late'] case final List list)
          for (final entry in list)
            if (StockLateOrder.fromMap(entry) case final order?) order,
      ],
    );
  }
}

/// Cada cuánto se vende: seguido, a veces, o sólo cuando un cliente lo pide.
enum StockRhythm {
  always('always'),
  sometimes('sometimes'),
  order('order');

  const StockRhythm(this.code);

  final String code;

  static StockRhythm fromCode(Object? code) => values.firstWhere(
        (value) => value.code == code,
        orElse: () => StockRhythm.order,
      );
}

/// Lo que alguien vio en el estante.
enum StockSeen {
  plenty('plenty', 'Harto'),
  low('low', 'Poco'),
  none('none', 'Nada');

  const StockSeen(this.code, this.label);

  final String code;
  final String label;

  static StockSeen? fromCode(Object? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

enum StockNeedState {
  none('none'),
  low('low'),
  ok('ok'),
  over('over'),

  /// Un insumo que nadie ha mirado en un mes.
  unseen('unseen');

  const StockNeedState(this.code);

  final String code;

  static StockNeedState fromCode(Object? code) => values.firstWhere(
        (value) => value.code == code,
        orElse: () => StockNeedState.ok,
      );
}

/// De dónde sale un precio más nuevo que el de la última compra.
enum StockCostFrom {
  /// El archivo que el proveedor manda todos los días.
  file('file'),

  /// Lo que mostró su tienda con la cuenta del taller.
  store('store'),

  /// Lo que cotizó por su chat.
  quote('quote');

  const StockCostFrom(this.code);

  final String code;
}

/// Lo que ese proveedor cobra ahora, cuando se sabe algo más nuevo que la última
/// compra (`stock_costs_internal`, 20261231193000).
@immutable
class StockCostToday {
  const StockCostToday({required this.from, this.on, this.before});

  final StockCostFrom from;
  final DateTime? on;

  /// Lo que se pagó por cada una la última vez.
  final double? before;

  static StockCostToday? fromMap(Map raw) {
    for (final from in StockCostFrom.values) {
      if (from.code != raw['cost_from']) continue;
      return StockCostToday(
        from: from,
        on: DateTime.tryParse(raw['cost_on']?.toString() ?? ''),
        before: _double(raw['paid']),
      );
    }
    return null;
  }
}

/// Un precio de hace más de un año, o sin fecha, no dice cuánto sale hoy.
bool stockCostIsFresh(DateTime? on, {required DateTime now}) =>
    on != null && now.difference(on).inDays <= 365;

/// Lo que se propone comprar para esa necesidad y a quién.
@immutable
class StockNeedBuy {
  const StockNeedBuy({
    required this.productId,
    required this.name,
    this.imageUrl,
    this.stock,
    this.sku,
    this.cost = 0,
    this.price = 0,
    this.boughtOn,
    this.supplierId,
    this.supplier,
    this.ali,
    this.other,
    this.maybe,
    this.contents = 1,
    this.today,
    this.gone = false,
    this.goneBrand,
    this.late = false,
  });

  final String productId;
  final String? imageUrl;
  final int? stock;
  final String name;
  final String? sku;

  /// Por unidad y neto: el más nuevo que se le conoce a ese proveedor o, si no
  /// se conoce ninguno, el de la ficha.
  final double cost;
  final double price;
  final DateTime? boughtOn;
  final String? supplierId;
  final String? supplier;

  /// De dónde sale [cost] cuando no es el de la última compra.
  final StockCostToday? today;

  /// Hoy no le queda: lo dice su archivo o su tienda, o dejó de traer [goneBrand].
  final bool gone;
  final String? goneBrand;

  /// Ya lo debe de un pedido atrasado.
  final bool late;

  /// Falta igual, pero no va solo en su pedido: eso lo decide una persona.
  bool get held => gone || late;

  /// De cuándo es [cost]. Nulo si nunca se le ha comprado: es el de la ficha.
  DateTime? get costOn => today?.on ?? boughtOn;

  /// Lo que AliExpress cobra hoy por lo mismo.
  final AliOffer? ali;

  /// La misma cosa en otra publicación, cuando conviene.
  final AliOtherListing? other;

  /// Una que puede ser la misma y que hay que mirar.
  final AliOtherListing? maybe;

  /// La otra donde se compra esa cantidad: en la de siempre hoy no se puede o no
  /// le quedan tantas, o nunca se supo cuál era y ésta cuenta. De una que no se
  /// alcanzó a leer no se sabe nada, y no se cambia
  /// (`aliexpress_instead_internal`).
  AliOtherListing? insteadFor(int quantity) => switch ((ali, other)) {
        (_, final other?) when quantity <= 0 || !other.enoughFor(quantity) =>
          null,
        (null, final other?) => other.counts ? other : null,
        (final ali?, final other?)
            when !ali.sells(quantity) && ali.state != AliOfferState.unread =>
          other,
        _ => null,
      };

  /// La única que se conoce, si alcanza para esa cantidad: nunca quedó en cuál
  /// se compró.
  AliOtherListing? foundFor(int quantity) =>
      ali == null ? insteadFor(quantity) : null;

  /// Si esa cantidad se puede comprar hoy en AliExpress
  /// (`aliexpress_buyable_internal`).
  bool buyableFor(int quantity) =>
      ali?.sells(quantity) == true || insteadFor(quantity) != null;

  /// De a cuántas se suma o se quita: de un paquete no se compra una parte.
  int get step => ali?.buyable == true ? ali!.units : insteadFor(1)?.units ?? 1;

  /// Cuántas trae lo que se compra: cien terminales la caja, cincuenta metros
  /// el rollo. La cantidad de un pedido son cajas.
  final int contents;

  /// Lo que costó cada una la última vez, con todo. Con el precio de hoy en
  /// [cost], lo pagado queda aparte.
  double? get paidBefore => switch ((ali, today)) {
        (final ali?, _) => ali.paid,
        (_, final today?) => today.before,
        _ => boughtOn != null && cost > 0 ? cost : null,
      };

  /// Cuánto subió cada una desde la última compra: `0.14` es 14 % más. De
  /// AliExpress depende de cuántas se lleven ([AliOffer.changeFor]).
  double? get change => switch (today?.before) {
        final before? when before > 0 && cost > 0 => cost / before - 1,
        _ => null,
      };

  /// Lo que cuesta traer esas unidades. Cero si no se sabe. De un juego se
  /// paga entero, también con el precio de la última compra. La misma cuenta de
  /// `stock_need_order_cost_internal`.
  double costFor(int quantity) =>
      insteadFor(quantity)?.totalFor(quantity) ??
      ali?.totalFor(quantity) ??
      cost * quantity / (ali?.share ?? 1);

  /// Lo mismo a su precio en la página, sin el descuento promedio de una
  /// campaña (`stock_need_order_list_internal`).
  double listFor(int quantity) =>
      insteadFor(quantity)?.listTotalFor(quantity) ??
      ali?.listTotalFor(quantity) ??
      cost * quantity / (ali?.share ?? 1);

  static StockNeedBuy? fromMap(Object? raw) {
    if (raw is! Map || raw['product_id'] == null) return null;
    return StockNeedBuy(
      productId: raw['product_id'].toString(),
      imageUrl: raw['image_url']?.toString(),
      stock: _int(raw['stock']),
      name: _oneLine(raw['name']),
      sku: raw['sku']?.toString(),
      cost: _double(raw['cost']) ?? 0,
      price: _double(raw['price']) ?? 0,
      boughtOn: DateTime.tryParse(raw['bought_on']?.toString() ?? ''),
      supplierId: raw['supplier_id']?.toString(),
      supplier: raw['supplier']?.toString(),
      ali: AliOffer.fromMap(raw['ali']),
      other: _other(raw['ali'], 'other'),
      maybe: _other(raw['ali'], 'maybe'),
      contents: math.max(_int(raw['contents']) ?? 1, 1),
      today: StockCostToday.fromMap(raw),
      gone: raw['gone'] == true,
      goneBrand: raw['gone_brand']?.toString(),
      late: raw['late'] == true,
    );
  }
}

AliOtherListing? _other(Object? ali, String key) =>
    ali is Map ? AliOtherListing.fromMap(ali[key]) : null;

/// Una ficha que sirve para esa necesidad.
@immutable
class StockNeedProduct {
  const StockNeedProduct({
    required this.id,
    required this.name,
    this.sku,
    this.stock = 0,
    this.sold = 0,
    this.price = 0,
    this.cost = 0,
    this.boughtOn,
    this.supplierId,
    this.supplier,
    this.ali,
    this.other,
    this.maybe,
    this.contents = 1,
    this.today,
    this.gone = false,
    this.goneBrand,
    this.brandId,
    this.brand,
    this.brandLogo,
    this.grade,
  });

  final String id;
  final String name;
  final String? sku;
  final int stock;
  final String? brandId;
  final String? brand;
  final String? brandLogo;

  /// La calidad de su marca en este tipo de pieza, o la suya propia.
  final PartGrade? grade;

  /// Cuántas trae la caja, el set o el rollo.
  final int contents;

  /// En un año.
  final double sold;
  final double price;
  final double cost;
  final DateTime? boughtOn;
  final String? supplierId;
  final String? supplier;
  final AliOffer? ali;
  final AliOtherListing? other, maybe;

  /// Como en [StockNeedBuy].
  final StockCostToday? today;
  final bool gone;
  final String? goneBrand;
  DateTime? get costOn => today?.on ?? boughtOn;

  /// Para pedir éste en vez del que se propone. Sin proveedor no se puede.
  StockNeedBuy? get asBuy => supplierId == null
      ? null
      : StockNeedBuy(
          productId: id,
          name: name,
          sku: sku,
          cost: cost,
          price: price,
          boughtOn: boughtOn,
          supplierId: supplierId,
          supplier: supplier,
          ali: ali,
          other: other,
          maybe: maybe,
          contents: contents,
          today: today,
          gone: gone,
          goneBrand: goneBrand,
        );

  static StockNeedProduct? fromMap(Object? raw) {
    if (raw is! Map || raw['id'] == null) return null;
    return StockNeedProduct(
      id: raw['id'].toString(),
      name: _oneLine(raw['name']),
      sku: raw['sku']?.toString(),
      stock: _int(raw['stock']) ?? 0,
      sold: _double(raw['sold']) ?? 0,
      price: _double(raw['price']) ?? 0,
      cost: _double(raw['cost']) ?? 0,
      boughtOn: DateTime.tryParse(raw['bought_on']?.toString() ?? ''),
      supplierId: raw['supplier_id']?.toString(),
      supplier: raw['supplier']?.toString(),
      ali: AliOffer.fromMap(raw['ali']),
      other: _other(raw['ali'], 'other'),
      maybe: _other(raw['ali'], 'maybe'),
      contents: math.max(_int(raw['contents']) ?? 1, 1),
      today: StockCostToday.fromMap(raw),
      gone: raw['gone'] == true,
      goneBrand: raw['gone_brand']?.toString(),
      brandId: raw['brand_id']?.toString(),
      brand: raw['brand'] == null ? null : _oneLine(raw['brand']),
      brandLogo: raw['brand_logo']?.toString(),
      grade: PartGrade.fromMap(raw['grade']),
    );
  }
}

/// Otra que sirve para lo mismo, con igual nota o mejor, por menos.
@immutable
class StockBetter {
  const StockBetter({required this.product, required this.saves});

  final StockNeedProduct product;

  /// Lo que se deja de pagar por cada una.
  final double saves;
}

/// Las que son iguales o mejores que [buy] y cuestan menos, por ficha. Las dos
/// tienen que tener nota y precio conocido de este año: un costo de hace dos
/// años no compara nada. De un insumo no se sabe cuánto trae cada caja. Dentro
/// de una marca hay líneas distintas: ahí la nota de la marca no dice cuál es
/// mejor, y cada ficha necesita la suya.
Map<String, double> stockSavings(
  StockNeed need,
  StockNeedBuy? buy, {
  required DateTime now,
}) {
  if (buy == null || buy.cost <= 0 || need.byEye) return const {};
  final picked =
      need.products.where((product) => product.id == buy.productId).firstOrNull;
  final grade = picked?.grade;
  if (picked == null || grade == null) return const {};
  final least = math.max(50, buy.cost * 0.03);
  return {
    for (final product in need.products)
      if (product.id != buy.productId &&
          product.supplierId != null &&
          product.cost > 0 &&
          product.contents == buy.contents &&
          (product.grade?.value ?? 0) >= grade.value &&
          (product.brandId != picked.brandId ||
              (product.grade!.own && grade.own)) &&
          buy.cost - product.cost >= least &&
          !product.gone &&
          (product.ali?.buyable ?? stockCostIsFresh(product.costOn, now: now)))
        product.id: buy.cost - product.cost,
  };
}

/// La que más conviene de [stockSavings]: la más barata y, a igual precio, la
/// de mejor nota.
StockBetter? stockBetter(
  StockNeed need,
  StockNeedBuy? buy, {
  required DateTime now,
}) {
  final savings = stockSavings(need, buy, now: now);
  StockBetter? best;
  for (final product in need.products) {
    final saves = savings[product.id];
    if (saves == null) continue;
    final order = best == null ? 1 : saves.compareTo(best.saves);
    if (order > 0 ||
        (order == 0 && product.grade!.value > best!.product.grade!.value)) {
      best = StockBetter(product: product, saves: saves);
    }
  }
  return best;
}

/// Varios nombres del catálogo traen un salto de línea adentro.
String _oneLine(Object? raw) =>
    (raw?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

double? _double(Object? raw) => switch (raw) {
      num() => raw.toDouble(),
      String() => double.tryParse(raw),
      _ => null,
    };

int? _int(Object? raw) => _double(raw)?.round();
