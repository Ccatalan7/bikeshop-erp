/// Un movimiento de la bodega con su documento (`stock_movement_detail_v1`):
/// lo que abre una fila de «Costo» o de «Movimientos» sin salir de la ficha.
///
/// Sólo lectura. El costo, el promedio y el stock salen de la tarjeta de
/// existencias; las líneas, los totales y los pagos, del documento.
class StockMovementDetail {
  const StockMovementDetail({
    required this.id,
    required this.movementType,
    required this.isIn,
    required this.quantity,
    required this.occurredAt,
    this.reference,
    this.notes,
    this.actor,
    this.productId,
    this.card,
    this.document,
  });

  final String id;
  final String movementType;
  final bool isIn;

  /// Siempre positiva; el signo lo da [isIn].
  final double quantity;
  final DateTime occurredAt;
  final String? reference;
  final String? notes;
  final String? actor;
  final String? productId;

  /// Lo que la tarjeta de costo dice del movimiento. `null` si el producto no
  /// lleva tarjeta (servicios, juegos, consumibles).
  final StockMovementCost? card;

  /// `null` si el movimiento no tiene documento o ya no está en el ERP.
  final StockMovementDocument? document;

  double get signedQuantity => isIn ? quantity : -quantity;

  bool get isReversal => movementType.endsWith('_reversal');

  bool get isSale =>
      movementType == 'sale' || movementType.startsWith('sales_invoice');

  bool get isPurchase =>
      movementType.startsWith('purchase_invoice') ||
      movementType.startsWith('purchase_receipt');

  bool get isCount =>
      movementType == 'count_gain' || movementType == 'count_loss';

  /// Qué es, como lo dice el taller.
  String get kindLabel {
    switch (movementType) {
      case 'initial':
        return 'Saldo inicial';
      case 'sales_invoice_reversal':
        return 'Venta anulada';
      case 'purchase_invoice_reversal':
        return 'Compra anulada';
      case 'purchase_receipt_reversal':
        return 'Recepción anulada';
      case 'count_gain':
      case 'count_loss':
        return 'Conteo';
      case 'ledger_reconciliation':
        return 'Cuadre con bodega';
      case 'manual':
        return 'Ajuste manual';
      case 'correction':
        return (reference ?? '').startsWith('product_conversion')
            ? 'Paso a consumible'
            : 'Corrección';
      case 'product_set_conversion':
        return 'Juego convertido';
      case 'product_set_parent_stock_transfer_in':
      case 'product_set_parent_stock_transfer_out':
        return 'Traspaso de juego';
      case 'product_merge_transfer':
        return 'Unión de fichas';
    }
    if (isSale) return 'Venta';
    if (isPurchase) return 'Compra';
    if (movementType.startsWith('sales_return')) return 'Devolución de venta';
    if (movementType.startsWith('purchase_supplier_return')) {
      return 'Devolución al proveedor';
    }
    return 'Movimiento';
  }

  /// Lo que el documento dice de este producto, sumado si va en varias líneas.
  ///
  /// `null` si el producto salió dentro de un juego: la línea es la del juego
  /// entero y su precio no se compara con el costo de una pieza.
  ({double quantity, double amount})? get ownLine {
    final lines = document?.lines ?? const <StockMovementLine>[];
    var units = 0.0;
    var amount = 0.0;
    for (final line in lines) {
      if (!line.isCurrent || line.productId != productId) continue;
      units += line.quantity;
      amount += line.amount;
    }
    return units <= 0 ? null : (quantity: units, amount: amount);
  }

  /// Lo cobrado al cliente por unidad, IVA incluido y con el descuento del
  /// documento. Sólo en una venta cuya línea sigue en la factura.
  double? get soldUnitPrice {
    final line = ownLine;
    final ratio = document?.chargedRatio;
    if (!isSale || line == null || ratio == null) return null;
    return line.amount * ratio / line.quantity;
  }

  /// Lo mismo, sin IVA: es con lo que se compara el costo.
  double? get soldUnitNet {
    final line = ownLine;
    final ratio = document?.netRatio;
    if (!isSale || line == null || ratio == null) return null;
    return line.amount * ratio / line.quantity;
  }

  /// Margen neto por unidad: lo cobrado sin IVA menos lo que costó la unidad
  /// que salió.
  double? get unitMargin {
    final net = soldUnitNet;
    final cost = card?.unitCost;
    if (net == null || cost == null) return null;
    return net - cost;
  }

  double? get marginRatio {
    final net = soldUnitNet;
    final margin = unitMargin;
    if (net == null || margin == null || net <= 0) return null;
    return margin / net;
  }

  /// La nota del movimiento, en español y sin lo que ya dice el bloque.
  String? get readableNotes {
    final raw = (notes ?? '').trim();
    if (raw.isEmpty) return null;
    const known = {
      'Initial stock on product creation': 'Stock al crear la ficha',
      'Manual adjustment via product form': 'Ajuste desde la ficha',
    };
    final translated = known[raw];
    if (translated != null) return translated;
    final deleted =
        RegExp(r'^Reversal: (Purchase|Sales) Invoice Deleted #?(.*)$')
            .firstMatch(raw);
    if (deleted != null) {
      final what =
          deleted.group(1) == 'Purchase' ? 'Compra borrada' : 'Venta borrada';
      final number = (deleted.group(2) ?? '').trim();
      return number.isEmpty ? what : '$what · $number';
    }
    return raw;
  }

  factory StockMovementDetail.fromJson(Map<String, dynamic> json) {
    final movement = _map(json['movement']) ?? const <String, dynamic>{};
    final card = _map(json['card']);
    final document = _map(json['document']);
    return StockMovementDetail(
      id: movement['id']?.toString() ?? '',
      movementType: movement['movement_type']?.toString() ?? '',
      isIn: movement['direction'] == 'in',
      quantity: _number(movement['quantity']) ?? 0,
      occurredAt: _date(movement['occurred_at']) ?? DateTime(1970),
      reference: _text(movement['reference']),
      notes: _text(movement['notes']),
      actor: _text(movement['actor']),
      productId: _text(movement['product_id']),
      card: card == null ? null : StockMovementCost.fromJson(card),
      document:
          document == null ? null : StockMovementDocument.fromJson(document),
    );
  }
}

/// El renglón de la tarjeta de existencias.
class StockMovementCost {
  const StockMovementCost({
    required this.unitCost,
    required this.costSource,
    required this.averageBefore,
    required this.averageAfter,
    required this.stockBefore,
    required this.stockAfter,
  });

  /// Neto de IVA.
  final double unitCost;

  /// purchase · reversal · average · opening.
  final String costSource;

  /// `null` en el primer movimiento.
  final double? averageBefore;
  final double averageAfter;
  final double stockBefore;
  final double stockAfter;

  bool get averageChanged =>
      averageBefore != null && (averageBefore! - averageAfter).abs() >= 0.5;

  factory StockMovementCost.fromJson(Map<String, dynamic> json) {
    return StockMovementCost(
      unitCost: _number(json['unit_cost']) ?? 0,
      costSource: json['cost_source']?.toString() ?? 'average',
      averageBefore: _number(json['average_before']),
      averageAfter: _number(json['average_after']) ?? 0,
      stockBefore: _number(json['stock_before']) ?? 0,
      stockAfter: _number(json['stock_after']) ?? 0,
    );
  }
}

enum StockMovementDocumentKind { sale, purchase, count, reconciliation, set }

class StockMovementDocument {
  const StockMovementDocument({
    required this.kind,
    this.id,
    this.number,
    this.supplierNumber,
    this.date,
    this.status,
    this.source,
    this.counterparty,
    this.net = 0,
    this.discount = 0,
    this.tax = 0,
    this.total = 0,
    this.paid = 0,
    this.balance = 0,
    this.lines = const [],
    this.payments = const [],
    this.job,
    this.receipt,
    this.notes,
    this.actor,
    this.chargedRatio,
    this.netRatio,
  });

  final StockMovementDocumentKind kind;
  final String? id;
  final String? number;

  /// El número que el proveedor le puso a su factura, si es otro.
  final String? supplierNumber;
  final DateTime? date;
  final String? status;

  /// De dónde salió la venta: workshop, quick_sale, pos, ecommerce…
  final String? source;

  /// El cliente de la venta o el proveedor de la compra.
  final String? counterparty;

  final double net;
  final double discount;
  final double tax;
  final double total;
  final double paid;
  final double balance;
  final List<StockMovementLine> lines;
  final List<StockMovementPayment> payments;
  final StockMovementJob? job;
  final StockMovementReceipt? receipt;
  final String? notes;
  final String? actor;

  /// Lo cobrado sobre lo que suman las líneas (descuento incluido), con y sin
  /// IVA. Sólo en ventas.
  final double? chargedRatio;
  final double? netRatio;

  bool get hasMoney =>
      kind == StockMovementDocumentKind.sale ||
      kind == StockMovementDocumentKind.purchase;

  /// La página del registro: `/purchases/<id>` o `/sales/invoices/<id>`.
  String? get route {
    final value = id?.trim() ?? '';
    if (value.isEmpty) return null;
    return switch (kind) {
      StockMovementDocumentKind.purchase => '/purchases/$value',
      StockMovementDocumentKind.sale => '/sales/invoices/$value',
      _ => null,
    };
  }

  factory StockMovementDocument.fromJson(Map<String, dynamic> json) {
    final job = _map(json['job']);
    final receipt = _map(json['receipt']);
    return StockMovementDocument(
      kind: switch (json['kind']) {
        'sale' => StockMovementDocumentKind.sale,
        'purchase' => StockMovementDocumentKind.purchase,
        'reconciliation' => StockMovementDocumentKind.reconciliation,
        'set' => StockMovementDocumentKind.set,
        _ => StockMovementDocumentKind.count,
      },
      id: _text(json['id']),
      number: _text(json['number']),
      supplierNumber: _text(json['supplier_number']),
      date: _date(json['date']),
      status: _text(json['status']),
      source: _text(json['source']),
      counterparty: _text(json['counterparty']),
      net: _number(json['net']) ?? 0,
      discount: _number(json['discount']) ?? 0,
      tax: _number(json['tax']) ?? 0,
      total: _number(json['total']) ?? 0,
      paid: _number(json['paid']) ?? 0,
      balance: _number(json['balance']) ?? 0,
      lines: [
        for (final line in (json['lines'] as List? ?? const []))
          if (_map(line) case final Map<String, dynamic> value)
            StockMovementLine.fromJson(value),
      ],
      payments: [
        for (final payment in (json['payments'] as List? ?? const []))
          if (_map(payment) case final Map<String, dynamic> value)
            StockMovementPayment.fromJson(value),
      ],
      job: job == null ? null : StockMovementJob.fromJson(job),
      receipt: receipt == null ? null : StockMovementReceipt.fromJson(receipt),
      notes: _text(json['notes']),
      actor: _text(json['actor']),
      chargedRatio: _number(json['charged_ratio']),
      netRatio: _number(json['net_ratio']),
    );
  }
}

class StockMovementLine {
  const StockMovementLine({
    required this.name,
    required this.quantity,
    required this.amount,
    this.unitPrice,
    this.productId,
    this.sku,
    this.isService = false,
    this.imageUrl,
    this.isCurrent = false,
  });

  final String name;
  final double quantity;
  final double amount;
  final double? unitPrice;
  final String? productId;
  final String? sku;
  final bool isService;
  final String? imageUrl;

  /// La línea del producto de la fila que se abrió, o la del juego que lo
  /// trae.
  final bool isCurrent;

  factory StockMovementLine.fromJson(Map<String, dynamic> json) {
    return StockMovementLine(
      name: _text(json['name']) ?? 'Sin nombre',
      quantity: _number(json['quantity']) ?? 0,
      amount: _number(json['amount']) ?? 0,
      unitPrice: _number(json['unit_price']),
      productId: _text(json['product_id']),
      sku: _text(json['sku']),
      isService: json['is_service'] as bool? ?? false,
      imageUrl: _text(json['image_url']),
      isCurrent: json['is_current'] as bool? ?? false,
    );
  }
}

class StockMovementPayment {
  const StockMovementPayment({
    required this.amount,
    this.date,
    this.method,
    this.reference,
  });

  final double amount;
  final DateTime? date;
  final String? method;
  final String? reference;

  factory StockMovementPayment.fromJson(Map<String, dynamic> json) {
    return StockMovementPayment(
      amount: _number(json['amount']) ?? 0,
      date: _date(json['date']),
      method: _text(json['method']),
      reference: _text(json['reference']),
    );
  }
}

/// El trabajo del taller que se cobró con la venta.
class StockMovementJob {
  const StockMovementJob({required this.number, this.subject});

  final String number;
  final String? subject;

  factory StockMovementJob.fromJson(Map<String, dynamic> json) {
    return StockMovementJob(
      number: _text(json['number']) ?? '',
      subject: _text(json['subject']),
    );
  }
}

/// La recepción por la que entró la mercadería de una compra.
class StockMovementReceipt {
  const StockMovementReceipt({this.number, this.receivedAt, this.actor});

  final String? number;
  final DateTime? receivedAt;
  final String? actor;

  factory StockMovementReceipt.fromJson(Map<String, dynamic> json) {
    return StockMovementReceipt(
      number: _text(json['number']),
      receivedAt: _date(json['received_at']),
      actor: _text(json['actor']),
    );
  }
}

Map<String, dynamic>? _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _date(Object? value) => DateTime.tryParse(value?.toString() ?? '');

double? _number(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}
