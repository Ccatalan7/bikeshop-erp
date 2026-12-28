import 'package:flutter/foundation.dart';

import 'supplier_due.dart';

// La caja de un pedido a proveedor (`supplier_order_box_v1`, 20261218020000):
// lo que se pidió, con el producto de cada línea, lista para revisar contra lo
// que viene.

/// Un producto del catálogo, para una línea de la caja.
@immutable
class SupplierBoxProduct {
  const SupplierBoxProduct({
    required this.id,
    required this.name,
    this.sku,
    this.imageUrl,
    this.stock = 0,
    this.cost,
    this.isSupply = false,
  });

  final String id;
  final String name;
  final String? sku;
  final String? imageUrl;
  final int stock;
  final int? cost;

  /// Se gasta en el taller: entra como consumible y no lleva stock.
  final bool isSupply;

  static SupplierBoxProduct? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) return null;
    return SupplierBoxProduct(
      id: id,
      name: name.replaceAll(RegExp(r'\s+'), ' '),
      sku: _text(raw['sku']),
      imageUrl: _text(raw['image']),
      stock: _whole(raw['stock']) ?? 0,
      cost: _whole(raw['cost']),
      isSupply: raw['supply'] == true,
    );
  }

  static List<SupplierBoxProduct> listFrom(Object? raw) => [
        if (raw is List)
          for (final product in raw)
            if (fromMap(product) case final product?) product,
      ];
}

/// Una línea del pedido.
@immutable
class SupplierBoxLine {
  const SupplierBoxLine({
    required this.id,
    required this.description,
    required this.quantity,
    required this.unit,
    this.code,
    this.product,
    this.candidates = const [],
    this.photoUrl,
    this.variant,
    this.packs,
    this.units,
    this.pack,
    this.link,
    this.isComing = false,
    this.isGuess = false,
    this.name,
  });

  final String id;

  /// Como la escribe el proveedor, con su código.
  final String description;
  final String? code;
  final int quantity;

  /// Precio neto de cada una, antes del descuento del pedido.
  final double unit;

  /// Nulo si nadie ha dicho cuál es.
  final SupplierBoxProduct? product;

  /// Los que se le parecen, para elegir.
  final List<SupplierBoxProduct> candidates;

  /// Lo comprado en una publicación (20261228220000): su foto, la variante que se
  /// eligió, cuántos paquetes y cuántas trae cada uno.
  final String? photoUrl;
  final String? variant;
  final int? packs;
  final int? units;

  /// De qué paquete sale: las líneas del mismo se cambian juntas. Nulo si el
  /// proveedor vende por unidad.
  final String? pack;
  final Uri? link;

  /// Su bulto todavía viaja.
  final bool isComing;

  /// El producto lo reconoció Claude por la foto (20261228230000): marcar la
  /// línea es confirmarlo.
  final bool isGuess;

  /// Cómo se llamaría en el catálogo lo que todavía no tiene producto.
  final String? name;

  static SupplierBoxLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final quantity = _whole(raw['quantity']);
    if (id == null || quantity == null || quantity < 1) return null;
    return SupplierBoxLine(
      id: id,
      description: (_text(raw['description']) ?? 'Producto')
          .replaceAll(RegExp(r'\s+'), ' '),
      code: _text(raw['code']),
      quantity: quantity,
      unit: _number(raw['unit']) ?? 0,
      product: SupplierBoxProduct.fromMap(raw['product']),
      candidates: SupplierBoxProduct.listFrom(raw['candidates']),
      photoUrl: _text(raw['photo']),
      variant: _text(raw['variant']),
      packs: _whole(raw['packs']),
      units: _whole(raw['units']),
      pack: _text(raw['pack']),
      link: switch (_text(raw['link'])) {
        final link? => Uri.tryParse(link),
        null => null,
      },
      isComing: raw['coming'] == true,
      isGuess: raw['guess'] == true,
      name: _text(raw['name']),
    );
  }
}

/// Lo que trae cada paquete de una publicación: un producto y cuántos.
@immutable
class SupplierPackPart {
  const SupplierPackPart({required this.product, this.units = 1});

  final SupplierBoxProduct product;
  final int units;

  SupplierPackPart withUnits(int units) =>
      SupplierPackPart(product: product, units: units);

  Map<String, Object?> toMap() => {'product': product.id, 'units': units};
}

/// Una caja que está en el taller y nadie ha ingresado
/// (`supplier_orders_in_transit_v1`).
@immutable
class SupplierBoxArrived {
  const SupplierBoxArrived({
    required this.id,
    required this.supplier,
    this.ref,
    this.arrivedAt,
    this.total,
    this.lines = 0,
  });

  final String id;
  final String supplier;

  /// Cómo lo nombra el proveedor, o el taller si se compró en línea.
  final String? ref;
  final DateTime? arrivedAt;
  final int? total;
  final int lines;

  /// Las que llegaron, la última primero. La que ya tiene su compra se recibe
  /// desde ahí.
  static List<SupplierBoxArrived> listFrom(Object? raw) {
    final orders = raw is Map ? raw['orders'] : null;
    return [
      if (orders is List)
        for (final order in orders)
          if (order is Map &&
              order['state'] == 'arrived' &&
              order['registered_at'] == null)
            if ((_text(order['id']), _text(order['supplier_name']))
                case (final id?, final supplier?))
              SupplierBoxArrived(
                id: id,
                supplier: supplier,
                ref: _text(order['ref']),
                arrivedAt: _instant(order['delivered_at']),
                total: _whole(order['total']),
                lines: order['lines'] is List
                    ? (order['lines'] as List).length
                    : 0,
              ),
    ]..sort((a, b) => (b.arrivedAt?.millisecondsSinceEpoch ?? 0)
        .compareTo(a.arrivedAt?.millisecondsSinceEpoch ?? 0));
  }
}

/// Un pedido que todavía no llega (`supplier_orders_in_transit_v1`).
@immutable
class SupplierBoxComing {
  const SupplierBoxComing({
    required this.id,
    required this.supplier,
    required this.orderedAt,
    this.ref,
    this.arrivesOn,
    this.lateDays = 0,
    this.total,
    this.lines = 0,
    this.isOnline = false,
  });

  final String id;
  final String supplier;
  final DateTime orderedAt;

  /// Cómo lo nombra el proveedor, o el taller si se compró en línea.
  final String? ref;

  /// El día en que se espera, y cuántos lleva de atraso.
  final DateTime? arrivesOn;
  final int lateDays;
  final int? total;
  final int lines;

  /// Se compró en AliExpress con la cuenta conectada: ya está pagado y entra a
  /// Compras cuando se ingresa su caja.
  final bool isOnline;

  /// Los que vienen, primero el que llega antes. El que lleva un mes sin señales
  /// puede que no venga: no se promete.
  static List<SupplierBoxComing> listFrom(Object? raw) {
    final orders = raw is Map ? raw['orders'] : null;
    return [
      if (orders is List)
        for (final order in orders)
          if (order is Map &&
              const {'ordered', 'ready', 'invoiced', 'shipping'}
                  .contains(order['state']) &&
              order['registered_at'] == null &&
              order['stale'] != true)
            if ((
              _text(order['id']),
              _text(order['supplier_name']),
              _instant(order['ordered_at'])
            )
                case (final id?, final supplier?, final orderedAt?))
              SupplierBoxComing(
                id: id,
                supplier: supplier,
                orderedAt: orderedAt,
                ref: _text(order['ref']),
                arrivesOn: order['arrival'] is Map
                    ? _day((order['arrival'] as Map)['on'])
                    : null,
                lateDays: order['arrival'] is Map
                    ? _whole((order['arrival'] as Map)['late_days']) ?? 0
                    : 0,
                total: _whole(order['total']),
                lines: order['lines'] is List
                    ? (order['lines'] as List).length
                    : 0,
                isOnline: _onlineRef.hasMatch(_text(order['ref']) ?? '') &&
                    order['origin'] == 'portal',
              ),
    ]..sort((a, b) =>
        (a.arrivesOn ?? a.orderedAt).compareTo(b.arrivesOn ?? b.orderedAt));
  }

  /// `AE131226`, y `AE131226-2` la segunda del día.
  static final RegExp _onlineRef = RegExp(r'^AE\d{6}(-\d+)?$');
}

/// Lo que un proveedor ya mandó o va a mandar.
typedef SupplierBoxes = ({
  List<SupplierBoxArrived> here,
  List<SupplierBoxComing> coming,
});

/// Otra caja que espera en el taller.
@immutable
class SupplierBoxWaiting {
  const SupplierBoxWaiting({required this.id, required this.supplier});

  final String id;
  final String supplier;

  static List<SupplierBoxWaiting> listFrom(Object? raw) => [
        if (raw is List)
          for (final box in raw)
            if (box is Map)
              if ((_text(box['id']), _text(box['supplier']))
                  case (final id?, final supplier?))
                SupplierBoxWaiting(id: id, supplier: supplier),
      ];
}

/// El pago que está en el banco.
typedef SupplierBoxPaid = ({DateTime on, int amount});

/// Algo que se pidió y el proveedor no facturó (20261229010000).
typedef SupplierBoxUnbilled = ({String name, int quantity});

@immutable
class SupplierBox {
  const SupplierBox({
    required this.id,
    required this.supplier,
    required this.orderedAt,
    this.supplierId,
    this.ref,
    this.arrivedAt,
    this.arrivesOn,
    this.lateDays = 0,
    this.net,
    this.total,
    this.noTax = false,
    this.isReady = false,
    this.isClosed = false,
    this.purchaseId,
    this.chatId,
    this.paid,
    this.documentNumber,
    this.documentOn,
    this.lines = const [],
    this.unbilled = const [],
    this.dues = const [],
    this.waiting = const [],
  });

  final String id;
  final String? supplierId;
  final String supplier;

  /// El número del pedido, como lo llama el proveedor.
  final String? ref;
  final DateTime orderedAt;
  final DateTime? arrivedAt;

  /// El día en que se espera, si todavía no llega, y cuántos lleva de atraso.
  final DateTime? arrivesOn;
  final int lateDays;
  final int? net;
  final int? total;

  /// El proveedor no cobra IVA aparte: el neto es todo lo que se paga.
  final bool noTax;

  /// Trae sus líneas: se puede revisar e ingresar aquí.
  final bool isReady;
  final bool isClosed;

  /// La compra, si ya entró.
  final String? purchaseId;

  /// Donde se le escribe a ese proveedor.
  final String? chatId;
  final SupplierBoxPaid? paid;

  /// El número y el día de la factura, si llegaron por correo.
  final String? documentNumber;
  final DateTime? documentOn;
  final List<SupplierBoxLine> lines;

  /// Lo que se pidió y la factura no trae: no viene en la caja.
  final List<SupplierBoxUnbilled> unbilled;

  /// Lo que ese proveedor debía de antes (20261229020000).
  final List<SupplierDue> dues;
  final List<SupplierBoxWaiting> waiting;

  static SupplierBox fromMap(Object? raw) {
    final id = raw is Map ? _text(raw['id']) : null;
    final ordered = raw is Map ? _instant(raw['ordered_at']) : null;
    if (raw is! Map || id == null || ordered == null) {
      throw const FormatException('supplier_order_box_v1 sin caja');
    }
    final paid = raw['paid'];
    final arrival = raw['arrival'];
    final document = raw['document'];
    final lines = [
      if (raw['lines'] case final List<Object?> lines)
        for (final line in lines)
          if (SupplierBoxLine.fromMap(line) case final line?) line,
    ];
    return SupplierBox(
      id: id,
      supplierId: _text(raw['supplier_id']),
      supplier: _text(raw['supplier']) ?? 'un proveedor',
      ref: _text(raw['ref']),
      orderedAt: ordered,
      arrivedAt: _instant(raw['arrived_at']),
      arrivesOn: arrival is Map ? _day(arrival['on']) : null,
      lateDays: arrival is Map ? _whole(arrival['late_days']) ?? 0 : 0,
      net: _whole(raw['net']),
      total: _whole(raw['total']),
      noTax: raw['no_tax'] == true,
      isReady: raw['ready'] == true && lines.isNotEmpty,
      isClosed: raw['closed'] == true,
      purchaseId: _text(raw['purchase_id']),
      chatId: _text(raw['chat']),
      paid: paid is Map
          ? switch ((_day(paid['on']), _whole(paid['amount']))) {
              (final on?, final amount?) => (on: on, amount: amount),
              _ => null,
            }
          : null,
      documentNumber: document is Map ? _text(document['number']) : null,
      documentOn: document is Map ? _day(document['on']) : null,
      lines: lines,
      unbilled: [
        if (raw['unbilled'] case final List<Object?> items)
          for (final item in items)
            if (item is Map)
              if ((_text(item['description']), _whole(item['quantity']))
                  case (final name?, final quantity?) when quantity > 0)
                (name: name, quantity: quantity),
      ],
      dues: SupplierDue.listFrom(raw['dues']),
      waiting: SupplierBoxWaiting.listFrom(raw['waiting']),
    );
  }

  /// La plata que debía: al ingresar la caja se descuenta sola si calza.
  int get credit => dues
      .where((due) => due.isMoney && !due.isClaimed)
      .fold(0, (sum, due) => sum + (due.amount ?? 0));

  /// Las piezas que debía: pueden venir en esta caja.
  List<SupplierDue> get owedPieces => [
        for (final due in dues)
          if (!due.isMoney) due,
      ];

  /// Lo pagado cuadra con [total]: justo, o con lo que tenían a favor.
  bool settles(int total) => switch (paid) {
        final paid? => (total - paid.amount).abs() <= 1 ||
            credit > 0 && (total - paid.amount - credit).abs() <= 1,
        null => false,
      };

  /// Se compró en una publicación: no trae papel, y su número y su fecha son los
  /// de la compra.
  bool get isOnline => lines.any((line) => line.pack != null);

  /// Lo que trae el paquete de una línea, con sus demás productos.
  List<SupplierBoxLine> packOf(SupplierBoxLine line) => line.pack == null
      ? [line]
      : [
          for (final other in lines)
            if (other.pack == line.pack) other,
        ];

  /// Lo que suman las líneas antes del descuento del proveedor.
  double get gross =>
      lines.fold(0, (sum, line) => sum + line.quantity * line.unit);

  /// Lo que queda de cada peso después del descuento.
  double get factor => (net ?? 0) > 0 && gross > 0 ? net! / gross : 1;

  /// Lo que de verdad cuesta cada una, neto.
  int unitCostOf(SupplierBoxLine line) => (line.unit * factor).round();
}

/// Lo que se manda de una línea.
@immutable
class SupplierBoxCheck {
  const SupplierBoxCheck({
    required this.line,
    required this.charged,
    required this.arrived,
    this.productId,
  });

  final SupplierBoxLine line;
  final int charged;
  final int arrived;

  /// Nulo si entra sin ficha, como insumo del taller.
  final String? productId;

  Map<String, Object?> toMap() => {
        'line': line.id,
        'charged': charged,
        'arrived': arrived,
        'product': productId,
        if (productId == null && charged > 0) 'supply': true,
      };
}

/// Un trabajo en curso que esperaba algo de la caja (`supplier_box_jobs_v1`,
/// 20261218021000).
@immutable
class SupplierBoxJob {
  const SupplierBoxJob({
    required this.id,
    required this.number,
    this.who,
    this.products = const [],
  });

  final String id;
  final String number;

  /// El nombre de pila del cliente.
  final String? who;

  /// Lo que le faltaba.
  final List<String> products;

  static List<SupplierBoxJob> listFrom(Object? raw) => [
        if (raw is List)
          for (final job in raw)
            if (job is Map)
              if ((_text(job['id']), _text(job['number']))
                  case (final id?, final number?))
                SupplierBoxJob(
                  id: id,
                  number: number,
                  who: _text(job['who']),
                  products: [
                    if (job['products'] case final List<Object?> products)
                      for (final name in products)
                        if (_text(name) case final name?)
                          name.replaceAll(RegExp(r'\s+'), ' '),
                  ],
                ),
      ];
}

/// Cuánto hay ahora de un producto.
@immutable
class SupplierBoxStock {
  const SupplierBoxStock({
    required this.id,
    required this.name,
    required this.before,
    required this.after,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String? imageUrl;
  final int before;
  final int after;

  static SupplierBoxStock? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final after = _whole(raw['after']);
    if (id == null || after == null) return null;
    return SupplierBoxStock(
      id: id,
      name: (_text(raw['name']) ?? 'Producto').replaceAll(RegExp(r'\s+'), ' '),
      imageUrl: _text(raw['image']),
      before: _whole(raw['before']) ?? 0,
      after: after,
    );
  }
}

/// Lo que dejó ingresarla (`supplier_order_receive_v1`).
@immutable
class SupplierBoxEntered {
  const SupplierBoxEntered({
    required this.purchaseId,
    this.number,
    this.total = 0,
    this.balance = 0,
    this.already = false,
    this.units = 0,
    this.missing = 0,
    this.products = const [],
    this.waiting = const [],
  });

  final String purchaseId;
  final String? number;
  final int total;
  final int balance;

  /// La había ingresado otra persona, o este mismo envío antes.
  final bool already;
  final int units;

  /// Las que cobraron y no venían.
  final int missing;
  final List<SupplierBoxStock> products;
  final List<SupplierBoxWaiting> waiting;

  bool get isPaid => balance <= 0;

  static SupplierBoxEntered fromMap(Object? raw) {
    final invoice = raw is Map ? raw['invoice'] : null;
    final id = invoice is Map ? _text(invoice['id']) : null;
    if (raw is! Map || invoice is! Map || id == null) {
      throw const FormatException('supplier_order_receive_v1 sin compra');
    }
    return SupplierBoxEntered(
      purchaseId: id,
      number: _text(invoice['number']),
      total: _whole(invoice['total']) ?? 0,
      balance: _whole(invoice['balance']) ?? 0,
      already: raw['already'] == true,
      units: _whole(raw['units']) ?? 0,
      missing: _whole(raw['missing']) ?? 0,
      products: [
        if (raw['products'] case final List<Object?> products)
          for (final product in products)
            if (SupplierBoxStock.fromMap(product) case final product?) product,
      ],
      waiting: SupplierBoxWaiting.listFrom(raw['waiting']),
    );
  }
}

String? _text(Object? raw) {
  final text = raw?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

double? _number(Object? raw) => switch (raw) {
      final num value => value.toDouble(),
      final String value => double.tryParse(value),
      _ => null,
    };

int? _whole(Object? raw) => _number(raw)?.round();

DateTime? _instant(Object? raw) =>
    raw == null ? null : DateTime.tryParse('$raw')?.toUtc();

/// Un día sin hora.
DateTime? _day(Object? raw) {
  final day = raw == null ? null : DateTime.tryParse('$raw');
  return day == null ? null : DateTime.utc(day.year, day.month, day.day);
}
