/// La tarjeta de existencias de un producto con costo promedio ponderado
/// (`product_cost_card_v1`): el producto y las fichas unidas a él, una fila por
/// movimiento con el costo con que entró o salió, y el promedio y el stock
/// después de cada uno.
class ProductCostCard {
  const ProductCostCard({
    required this.productId,
    required this.requestedProductId,
    required this.sku,
    required this.name,
    required this.tracked,
    required this.averageCost,
    required this.productCost,
    required this.ledgerStock,
    required this.stock,
    required this.value,
    required this.price,
    required this.websitePrice,
    required this.taxRate,
    required this.openingCost,
    required this.openingSource,
    required this.merged,
    required this.rows,
    this.mergedIntoProductId,
    this.brand,
    this.categoryName,
    this.imageUrl,
    this.alternateCodes = const [],
    this.supplierCodes = 0,
  });

  final String? brand;
  final String? categoryName;
  final String? imageUrl;

  /// Códigos de las fichas unidas que también la identifican.
  final List<String> alternateCodes;

  /// Códigos de proveedor que reconocen esta ficha en la próxima compra.
  final int supplierCodes;

  /// La ficha que encabeza el grupo (la que quedó si se pidió una unida).
  final String productId;
  final String requestedProductId;
  final String? mergedIntoProductId;
  final String sku;
  final String name;

  /// Si el producto lleva stock propio (los servicios, juegos y consumibles
  /// no tienen tarjeta).
  final bool tracked;

  /// Último promedio de la tarjeta, neto de IVA. `null` sin movimientos.
  final double? averageCost;
  final double? productCost;

  /// Stock que suman los movimientos de la tarjeta.
  final double? ledgerStock;

  /// Stock de las fichas del grupo según la bodega (`products.stock_quantity`).
  final double stock;

  /// Stock × promedio.
  final double? value;
  final double? price;
  final double? websitePrice;
  final double? taxRate;
  final double? openingCost;
  final String? openingSource;
  final List<ProductCostMergedFicha> merged;
  final List<ProductCostRow> rows;

  bool get hasHistory => rows.isNotEmpty;

  /// La tarjeta y la bodega no suman lo mismo (stock que cambió sin
  /// movimiento, antes de que todo pasara por la tarjeta).
  bool get stockDiffers =>
      ledgerStock != null && (ledgerStock! - stock).abs() > 0.0001;

  double get vatFactor => 1 + ((taxRate ?? 19) / 100);

  /// Precio tienda sin IVA.
  double? get netPrice => price == null ? null : price! / vatFactor;

  /// Margen neto por unidad al precio tienda, con el costo promedio.
  double? get margin {
    final net = netPrice;
    final cost = averageCost;
    if (net == null || cost == null) return null;
    return net - cost;
  }

  double? get marginRatio {
    final net = netPrice;
    final value = margin;
    if (net == null || value == null || net <= 0) return null;
    return value / net;
  }

  /// Las compras, para los puntos del gráfico.
  List<ProductCostRow> get purchases =>
      rows.where((row) => row.isPurchase).toList(growable: false);

  factory ProductCostCard.fromJson(Map<String, dynamic> json) {
    final opening = json['opening'];
    return ProductCostCard(
      productId: json['product_id']?.toString() ?? '',
      requestedProductId: json['requested_product_id']?.toString() ?? '',
      mergedIntoProductId: json['merged_into_product_id']?.toString(),
      brand: (json['brand'] as String?)?.trim(),
      categoryName: (json['category_name'] as String?)?.trim(),
      imageUrl: (json['image_url'] as String?)?.trim(),
      alternateCodes: [
        for (final code in (json['alternate_codes'] as List? ?? const []))
          if (code != null && code.toString().trim().isNotEmpty)
            code.toString().trim(),
      ],
      supplierCodes: (json['supplier_codes'] as num?)?.toInt() ?? 0,
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      tracked: json['tracked'] as bool? ?? true,
      averageCost: _number(json['average_cost']),
      productCost: _number(json['product_cost']),
      ledgerStock: _number(json['ledger_stock']),
      stock: _number(json['stock']) ?? 0,
      value: _number(json['value']),
      price: _number(json['price']),
      websitePrice: _number(json['website_price']),
      taxRate: _number(json['tax_rate']),
      openingCost: opening is Map ? _number(opening['unit_cost']) : null,
      openingSource: opening is Map ? opening['source']?.toString() : null,
      merged: [
        for (final item in (json['merged'] as List? ?? const []))
          if (item is Map)
            ProductCostMergedFicha.fromJson(Map<String, dynamic>.from(item)),
      ],
      rows: [
        for (final item in (json['rows'] as List? ?? const []))
          if (item is Map) ProductCostRow.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class ProductCostMergedFicha {
  const ProductCostMergedFicha({
    required this.id,
    required this.sku,
    required this.name,
    this.mergedAt,
  });

  final String id;
  final String sku;
  final String name;
  final DateTime? mergedAt;

  factory ProductCostMergedFicha.fromJson(Map<String, dynamic> json) {
    return ProductCostMergedFicha(
      id: json['id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      mergedAt: DateTime.tryParse(json['merged_at']?.toString() ?? ''),
    );
  }
}

class ProductCostRow {
  const ProductCostRow({
    required this.movementId,
    required this.seq,
    required this.occurredAt,
    required this.movementType,
    required this.isIn,
    required this.quantity,
    required this.unitCost,
    required this.costSource,
    required this.averageAfter,
    required this.stockAfter,
    required this.valueAfter,
    this.documentType,
    this.documentId,
    this.documentNumber,
    this.reference,
    this.counterparty,
    this.productId,
    this.fromMergedSku,
  });

  final String movementId;
  final int seq;
  final DateTime occurredAt;
  final String movementType;
  final bool isIn;
  final double quantity;
  final double unitCost;

  /// purchase · reversal · average · opening.
  final String costSource;
  final double averageAfter;
  final double stockAfter;
  final double valueAfter;
  final String? documentType;
  final String? documentId;
  final String? documentNumber;
  final String? reference;
  final String? counterparty;
  final String? productId;

  /// SKU de la ficha unida de la que viene el movimiento, si no es la que quedó.
  final String? fromMergedSku;

  bool get isPurchase => costSource == 'purchase';

  /// Cantidad con signo: + entra, − sale.
  double get signedQuantity => isIn ? quantity : -quantity;

  /// El número con que se nombra el documento: el de la factura, o el del
  /// conteo. `null` si el movimiento no tiene uno.
  String? get number {
    final document = (documentNumber ?? '').trim();
    if (document.isNotEmpty) return document;
    final ref = (reference ?? '').trim();
    final isCount = movementType == 'count_gain' || movementType == 'count_loss';
    return isCount && ref.startsWith('AJ-') ? ref : null;
  }

  /// Qué fue el movimiento, como lo dice el taller.
  String get kindLabel {
    switch (movementType) {
      case 'initial':
        return 'Saldo inicial';
      case 'sale':
      case 'sales_invoice':
      case 'sales_invoice_component':
      case 'sales_invoice_legacy_repair':
        return 'Venta';
      case 'sales_invoice_reversal':
        return 'Venta anulada';
      case 'purchase_invoice':
      case 'purchase_invoice_set_component_repair':
      case 'purchase_receipt':
      case 'purchase_receipt_component':
        return 'Compra';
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
      case 'product_set_parent_stock_transfer_in':
      case 'product_set_parent_stock_transfer_out':
        return 'Traspaso de juego';
      case 'product_set_conversion':
        return 'Juego convertido';
      default:
        return 'Movimiento';
    }
  }

  /// El movimiento con su número: «Compra 578377», «Conteo AJ-00034».
  String get label => [kindLabel, if (number != null) number!].join(' ');

  factory ProductCostRow.fromJson(Map<String, dynamic> json) {
    return ProductCostRow(
      movementId: json['movement_id']?.toString() ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      occurredAt:
          DateTime.tryParse(json['occurred_at']?.toString() ?? '') ?? DateTime(1970),
      movementType: json['movement_type']?.toString() ?? '',
      isIn: json['direction'] == 'in',
      quantity: _number(json['quantity']) ?? 0,
      unitCost: _number(json['unit_cost']) ?? 0,
      costSource: json['cost_source']?.toString() ?? 'average',
      averageAfter: _number(json['average_cost_after']) ?? 0,
      stockAfter: _number(json['stock_after']) ?? 0,
      valueAfter: _number(json['value_after']) ?? 0,
      documentType: json['document_type']?.toString(),
      documentId: json['document_id']?.toString(),
      documentNumber: json['document_number']?.toString(),
      reference: json['reference']?.toString(),
      counterparty: json['counterparty']?.toString(),
      productId: json['product_id']?.toString(),
      fromMergedSku: json['from_merged_sku']?.toString(),
    );
  }
}

double? _number(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}
