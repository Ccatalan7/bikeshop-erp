/// «Convertir en juego» (20261212200000): lo que la base devuelve antes y
/// después de convertir una ficha en juego, y el reparto del costo que la
/// pantalla muestra mientras se arma el borrador.
library;

enum ProductSetConversionMode {
  buildHere('build_here'),
  joinExisting('join_existing');

  const ProductSetConversionMode(this.wire);
  final String wire;
}

/// Cómo se nombran las piezas al armar el juego en la ficha. [stored] es el
/// valor de `products.set_type` que ya usa el ERP.
enum ProductSetPieceLayout {
  leftRight('leftRight', 'Izquierdo y derecho'),
  frontRear('frontRear', 'Delantero y trasero'),
  numbered('custom', 'Piezas numeradas');

  const ProductSetPieceLayout(this.stored, this.label);
  final String stored;
  final String label;

  /// Etiqueta y sufijo de código de cada pieza que trae el tipo.
  List<({String label, String suffix})> get defaults {
    switch (this) {
      case ProductSetPieceLayout.leftRight:
        return const [
          (label: 'Izquierdo', suffix: 'L'),
          (label: 'Derecho', suffix: 'R'),
        ];
      case ProductSetPieceLayout.frontRear:
        return const [
          (label: 'Delantero', suffix: 'DEL'),
          (label: 'Trasero', suffix: 'TRA'),
        ];
      case ProductSetPieceLayout.numbered:
        return const [
          (label: 'Pieza 1', suffix: '1'),
          (label: 'Pieza 2', suffix: '2'),
        ];
    }
  }

  static ProductSetPieceLayout fromStored(String? value) {
    switch (value) {
      case 'frontRear':
      case 'front_rear':
        return ProductSetPieceLayout.frontRear;
      case 'custom':
        return ProductSetPieceLayout.numbered;
      default:
        return ProductSetPieceLayout.leftRight;
    }
  }
}

double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

int _toInt(dynamic value) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String? _text(dynamic value) {
  final text = value?.toString().trim();
  return (text == null || text.isEmpty) ? null : text;
}

List<Map<String, dynamic>> _maps(dynamic value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

class SetConversionProduct {
  const SetConversionProduct({
    required this.id,
    required this.sku,
    required this.name,
    required this.stock,
    required this.averageCost,
    this.brand,
    this.model,
    this.supplierName,
    this.imageUrl,
    this.cost,
    this.price,
    this.websitePrice,
    this.isActive = true,
    this.setType,
    this.updatedAt,
    this.urlPath,
  });

  final String id;
  final String sku;
  final String name;
  final String? brand;
  final String? model;
  final String? supplierName;
  final String? imageUrl;
  final int stock;

  /// Costo promedio de su tarjeta (o el anotado si no tiene): con esto salen
  /// sus unidades y se reparte entre las piezas.
  final double averageCost;
  final double? cost;
  final double? price;
  final double? websitePrice;
  final bool isActive;
  final String? setType;

  /// Tal como lo devuelve la base, para mandarlo de vuelta sin redondeos.
  final String? updatedAt;
  final String? urlPath;

  factory SetConversionProduct.fromJson(Map<String, dynamic> json) {
    return SetConversionProduct(
      id: json['id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      brand: _text(json['brand']),
      model: _text(json['model']),
      supplierName: _text(json['supplier_name']),
      imageUrl: _text(json['image_url']),
      stock: _toInt(json['stock']),
      averageCost: _toDouble(json['average_cost']) ?? 0,
      cost: _toDouble(json['cost']),
      price: _toDouble(json['price']),
      websitePrice: _toDouble(json['website_price']),
      isActive: json['is_active'] != false,
      setType: _text(json['set_type']),
      updatedAt: _text(json['updated_at']),
      urlPath: _text(json['url_path']),
    );
  }
}

/// Una pieza de un juego que ya existe.
class SetConversionPiece {
  const SetConversionPiece({
    required this.id,
    required this.sku,
    required this.name,
    required this.label,
    required this.quantityInSet,
    required this.stock,
    this.cost,
    this.price,
  });

  final String id;
  final String sku;
  final String name;
  final String label;
  final int quantityInSet;
  final int stock;
  final double? cost;
  final double? price;

  factory SetConversionPiece.fromJson(Map<String, dynamic> json) {
    return SetConversionPiece(
      id: json['id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      quantityInSet: _toInt(json['quantity_in_set']).clamp(1, 999),
      stock: _toInt(json['stock']),
      cost: _toDouble(json['cost']),
      price: _toDouble(json['price']),
    );
  }
}

/// Lo que recibe cada pieza: su parte del costo y, si es de un juego que ya
/// existe, su stock de hoy.
class SetConversionSplitLine {
  const SetConversionSplitLine({
    required this.sku,
    required this.name,
    required this.label,
    required this.quantityInSet,
    required this.unitCost,
    this.productId,
    this.stock = 0,
    this.costRatio,
  });

  final String? productId;
  final String sku;
  final String name;
  final String label;
  final int quantityInSet;
  final int stock;
  final double? costRatio;
  final double unitCost;

  factory SetConversionSplitLine.fromJson(Map<String, dynamic> json) {
    return SetConversionSplitLine(
      productId: _text(json['product_id']),
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      quantityInSet: _toInt(json['quantity_in_set']).clamp(1, 999),
      stock: _toInt(json['stock']),
      costRatio: _toDouble(json['cost_ratio']),
      unitCost: _toDouble(json['unit_cost']) ?? 0,
    );
  }
}

/// Un juego que ya existe y se parece a la ficha (o que encontró la
/// búsqueda).
class SetConversionCandidate {
  const SetConversionCandidate({
    required this.id,
    required this.sku,
    required this.name,
    required this.fullSets,
    required this.pieces,
    this.brand,
    this.model,
    this.supplierName,
    this.imageUrl,
    this.isActive = true,
    this.cost,
    this.price,
    this.createdAt,
    this.similarity,
    this.sameName = false,
    this.blocker,
    this.split = const [],
  });

  final String id;
  final String sku;
  final String name;
  final String? brand;
  final String? model;
  final String? supplierName;
  final String? imageUrl;
  final bool isActive;
  final double? cost;
  final double? price;
  final DateTime? createdAt;
  final int fullSets;
  final List<SetConversionPiece> pieces;
  final double? similarity;
  final bool sameName;

  /// Sólo en el juego elegido: por qué no se puede unir y cómo quedarían sus
  /// piezas.
  final String? blocker;
  final List<SetConversionSplitLine> split;

  /// El mismo producto: mismo nombre o casi.
  bool get looksSame => sameName || (similarity ?? 0) >= 0.8;

  factory SetConversionCandidate.fromJson(Map<String, dynamic> json) {
    return SetConversionCandidate(
      id: json['id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      brand: _text(json['brand']),
      model: _text(json['model']),
      supplierName: _text(json['supplier_name']),
      imageUrl: _text(json['image_url']),
      isActive: json['is_active'] != false,
      cost: _toDouble(json['cost']),
      price: _toDouble(json['price']),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal(),
      fullSets: _toInt(json['full_sets']),
      pieces: [
        for (final piece in _maps(json['pieces']))
          SetConversionPiece.fromJson(piece),
      ],
      similarity: _toDouble(json['similarity']),
      sameName: json['same_name'] == true,
      blocker: _text(json['blocker']),
      split: [
        for (final line in _maps(json['split']))
          SetConversionSplitLine.fromJson(line),
      ],
    );
  }
}

class SetConversionLastPurchase {
  const SetConversionLastPurchase({this.invoiceNumber, this.supplierName});

  final String? invoiceNumber;
  final String? supplierName;

  factory SetConversionLastPurchase.fromJson(Map<String, dynamic> json) {
    return SetConversionLastPurchase(
      invoiceNumber: _text(json['invoice_number']),
      supplierName: _text(json['supplier_name']),
    );
  }
}

class ProductSetConversionPreview {
  const ProductSetConversionPreview({
    required this.product,
    required this.value,
    required this.candidates,
    this.blocker,
    this.lastPurchase,
    this.sales = 0,
    this.purchases = 0,
    this.selectedSet,
    this.draft = const [],
    this.skuConflicts = const {},
  });

  final SetConversionProduct product;

  /// Por qué no se puede convertir (null = se puede).
  final String? blocker;

  /// Sus unidades a costo promedio.
  final double value;
  final SetConversionLastPurchase? lastPurchase;
  final int sales;
  final int purchases;
  final List<SetConversionCandidate> candidates;
  final SetConversionCandidate? selectedSet;
  final List<SetConversionSplitLine> draft;
  final Set<String> skuConflicts;

  /// El juego que parece ser el mismo producto, si hay uno.
  SetConversionCandidate? get sameSet {
    for (final candidate in candidates) {
      if (candidate.looksSame) return candidate;
    }
    return null;
  }

  factory ProductSetConversionPreview.fromJson(Map<String, dynamic> json) {
    final history = json['history'] is Map
        ? Map<String, dynamic>.from(json['history'] as Map)
        : const <String, dynamic>{};
    final selected = json['selected_set'];
    final purchase = json['last_purchase'];
    return ProductSetConversionPreview(
      product: SetConversionProduct.fromJson(
        json['product'] is Map
            ? Map<String, dynamic>.from(json['product'] as Map)
            : const {},
      ),
      blocker: _text(json['blocker']),
      value: _toDouble(json['value']) ?? 0,
      lastPurchase: purchase is Map
          ? SetConversionLastPurchase.fromJson(
              Map<String, dynamic>.from(purchase))
          : null,
      sales: _toInt(history['sales']),
      purchases: _toInt(history['purchases']),
      candidates: [
        for (final candidate in _maps(json['candidates']))
          SetConversionCandidate.fromJson(candidate),
      ],
      selectedSet: selected is Map
          ? SetConversionCandidate.fromJson(Map<String, dynamic>.from(selected))
          : null,
      draft: [
        for (final line in _maps(json['draft']))
          SetConversionSplitLine.fromJson(line),
      ],
      skuConflicts: {
        if (json['sku_conflicts'] is List)
          for (final sku in json['sku_conflicts'] as List) sku.toString(),
      },
    );
  }
}

class SetConversionResultPiece {
  const SetConversionResultPiece({
    required this.sku,
    required this.units,
    required this.stockAfter,
    this.unitCost,
    this.created = false,
  });

  final String sku;
  final int units;
  final int stockAfter;
  final double? unitCost;
  final bool created;

  factory SetConversionResultPiece.fromJson(Map<String, dynamic> json) {
    return SetConversionResultPiece(
      sku: json['sku']?.toString() ?? '',
      units: _toInt(json['units']),
      stockAfter: _toInt(json['stock_after']),
      unitCost: _toDouble(json['unit_cost']),
      created: json['created'] == true,
    );
  }
}

class ProductSetConversionResult {
  const ProductSetConversionResult({
    required this.conversionId,
    required this.mode,
    required this.setProductId,
    required this.setsMoved,
    required this.fullSetsAvailable,
    required this.valueIn,
    required this.pieces,
    this.replayed = false,
  });

  final String conversionId;
  final ProductSetConversionMode mode;
  final String setProductId;
  final int setsMoved;
  final int fullSetsAvailable;
  final double valueIn;
  final List<SetConversionResultPiece> pieces;
  final bool replayed;

  factory ProductSetConversionResult.fromJson(Map<String, dynamic> json) {
    return ProductSetConversionResult(
      conversionId: json['conversion_id']?.toString() ?? '',
      mode: json['mode'] == ProductSetConversionMode.joinExisting.wire
          ? ProductSetConversionMode.joinExisting
          : ProductSetConversionMode.buildHere,
      setProductId: json['set_product_id']?.toString() ?? '',
      setsMoved: _toInt(json['sets_moved']),
      fullSetsAvailable: _toInt(json['full_sets_available']),
      valueIn: _toDouble(json['value_in']) ?? 0,
      pieces: [
        for (final piece in _maps(json['pieces']))
          SetConversionResultPiece.fromJson(piece),
      ],
      replayed: json['replayed'] == true,
    );
  }
}

/// Una pieza del borrador al armar el juego en la ficha.
class SetPieceDraft {
  const SetPieceDraft({
    required this.label,
    required this.name,
    required this.sku,
    this.quantityInSet = 1,
    this.costPercent,
    this.price,
  });

  final String label;
  final String name;
  final String sku;
  final int quantityInSet;

  /// Parte del costo del juego (0–100). null = a partes iguales.
  final double? costPercent;

  /// Precio de una unidad de la pieza.
  final double? price;

  SetPieceDraft copyWith({
    String? label,
    String? name,
    String? sku,
    int? quantityInSet,
    double? costPercent,
    double? price,
  }) {
    return SetPieceDraft(
      label: label ?? this.label,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      quantityInSet: quantityInSet ?? this.quantityInSet,
      costPercent: costPercent ?? this.costPercent,
      price: price ?? this.price,
    );
  }

  Map<String, dynamic> toJson({required double? priceRatio}) => {
        'label': label.trim(),
        'name': name.trim(),
        'sku': sku.trim(),
        'quantity_in_set': quantityInSet,
        if (costPercent != null) 'cost_ratio': costPercent! / 100,
        if (price != null) 'price': price,
        if (priceRatio != null) 'price_ratio': priceRatio,
      };
}

/// El mismo reparto que `private.product_set_cost_split_v1`: cada pieza su
/// parte del costo del juego, por unidad y a 4 decimales; el resto a la pieza
/// de menor cantidad por juego (la última si empatan), para que la suma de
/// cantidad × costo sea exactamente el costo del juego. Sin porcentajes, a
/// partes iguales. Las cuentas van en diezmilésimas enteras.
List<double> splitSetCost(
  double setCost,
  List<({int quantityInSet, double? ratio})> pieces,
) {
  if (pieces.isEmpty) return const [];
  final total = (setCost < 0 ? 0 : setCost * 10000).round();
  final quantities = [
    for (final piece in pieces)
      piece.quantityInSet < 1 ? 1 : piece.quantityInSet,
  ];
  final ratios = [
    for (final piece in pieces)
      (piece.ratio == null || piece.ratio! < 0) ? 0.0 : piece.ratio!,
  ];
  final sum = ratios.fold<double>(0, (a, b) => a + b);
  final normalized = [
    for (final ratio in ratios) sum > 0 ? ratio / sum : 1 / pieces.length,
  ];
  var rest = 0;
  for (var i = 0; i < quantities.length; i++) {
    if (quantities[i] <= quantities[rest]) rest = i;
  }
  final units = List<int>.filled(pieces.length, 0);
  var assigned = 0;
  for (var i = 0; i < pieces.length; i++) {
    if (i == rest) continue;
    units[i] = (total * normalized[i] / quantities[i]).round();
    assigned += units[i] * quantities[i];
  }
  final remainder = ((total - assigned) / quantities[rest]).round();
  units[rest] = remainder < 0 ? 0 : remainder;
  return [for (final unit in units) unit / 10000];
}
