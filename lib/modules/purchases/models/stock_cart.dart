import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../shared/services/aliexpress_daily_invoice_service.dart'
    show canonicalAliItemId;
import 'ali_offer.dart';
import 'stock_need.dart';

/// Una decisión de una persona. El cálculo sigue en StockNeed.suggest.
/// La clave de la edición no depende de la etiqueta ni de cómo se ordenó.
@immutable
class StockCartLine {
  const StockCartLine({
    required this.kind,
    required this.quantity,
    this.supplierId,
    this.supplier,
    this.id,
    this.productId,
    this.needKey,
    this.jobPartId,
    this.buy,
    this.listing,
    this.official,
    this.revision = 0,
    this.actorId,
    this.pendingChatId,
    this.actor = '',
    this.updatedAt,
  });

  final String kind;
  final String? id, supplierId, supplier, productId, needKey, jobPartId;
  final int quantity, revision;
  final String? actorId, pendingChatId;
  final String actor;
  final DateTime? updatedAt;
  final StockNeedBuy? buy;
  final Map<String, dynamic>? listing;

  /// La publicación elegida, cotizada hoy por la vía oficial y puesta en Chile
  /// (20261229130000). Mientras no lo esté vale lo que decía la página.
  final AliOffer? official;

  bool get isListing => kind == 'listing';
  String get key => switch (kind) {
        'need' => 'need:$needKey',
        'job' => 'job:$jobPartId',
        'product' => 'product:$supplierId:$productId',
        'listing' =>
          listingKey(supplierId!, listing!['item_id'], listing!['variant_key']),
        _ => throw const FormatException('Tipo de línea desconocido')
      };

  static String listingKey(
          String supplierId, String itemId, String variantKey) =>
      jsonEncode([
        'listing',
        supplierId,
        canonicalAliItemId(itemId),
        variantKey.toLowerCase()
      ]);

  String get title => listing?['title']?.toString() ?? buy?.name ?? 'Sin ficha';
  String? get variant => listing?['variant']?.toString();
  String? get photoUrl {
    if (!isListing) return buy?.imageUrl;
    final url = Uri.tryParse(listing?['photo_url']?.toString() ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.hasPort ||
        url.hasQuery ||
        url.hasFragment ||
        url.userInfo.isNotEmpty ||
        !['alicdn.com', 'aliexpress-media.com']
            .any((host) => url.host == host || url.host.endsWith('.$host'))) {
      return null;
    }
    return url.toString();
  }

  int? get packSize => (listing?['pack_size'] as num?)?.toInt();

  /// Una variante incompatible, una medida pendiente o un paquete
  /// sin contar no demuestra que se cubra el faltante.
  bool get coversNeed =>
      !isListing || (listing?['verdict'] == 'match' && (packSize ?? 0) > 0);
  String? get currency => listing?['currency']?.toString().toUpperCase();
  DateTime? get arrivesFrom =>
      DateTime.tryParse(listing?['arrives_from']?.toString() ?? '');
  DateTime? get arrivesTo =>
      DateTime.tryParse(listing?['arrives_to']?.toString() ?? '');

  /// Al comparar importes se conservan las unidades originales. Un precio
  /// publicado por paquete incluye el envío una sola vez para la línea.
  double? get listedTotal {
    final pack = packSize;
    final price = listing?['price'];
    final shipping = listing?['shipping'];
    if (pack == null ||
        pack < 1 ||
        quantity % pack != 0 ||
        price is! num ||
        price <= 0 ||
        shipping is! num ||
        shipping < 0 ||
        currency == null) {
      return null;
    }
    return price * (quantity / pack) + shipping.toDouble();
  }

  /// Sin IVA. Una publicación no lo cobra aparte: su precio es el final.
  double? get net {
    if (isListing) {
      return official?.totalFor(quantity) ??
          (currency == 'CLP' ? listedTotal : null);
    }
    final cost = buy?.costFor(quantity) ?? 0;
    return cost <= 0 ? null : cost;
  }

  Map<String, dynamic> get payload => {
        'kind': kind,
        'supplier_id': supplierId,
        'quantity': quantity,
        if (productId != null) 'product_id': productId,
        if (needKey != null) 'need_key': needKey,
        if (jobPartId != null) 'job_part_id': jobPartId,
        if (listing != null) 'listing': listing,
      };
  Map<String, dynamic> get checked => {...payload, 'revision': revision};

  StockCartLine edit({int? units, int? expected}) => StockCartLine(
        kind: kind,
        quantity: units ?? quantity,
        supplierId: supplierId,
        supplier: supplier,
        id: id,
        productId: productId,
        needKey: needKey,
        jobPartId: jobPartId,
        buy: buy,
        listing: listing,
        official: official,
        revision: expected ?? revision,
        actorId: actorId,
        pendingChatId: pendingChatId,
        actor: actor,
        updatedAt: updatedAt,
      );

  factory StockCartLine.fromMap(Map raw) => StockCartLine(
        id: raw['id'] as String?,
        kind: raw['kind'] as String,
        quantity: (raw['quantity'] as num).toInt(),
        revision: (raw['revision'] as num).toInt(),
        supplierId: raw['supplier_id'] as String?,
        supplier: raw['supplier'] as String?,
        productId: raw['product_id'] as String?,
        needKey: raw['need_key'] as String?,
        jobPartId: raw['job_part_id'] as String?,
        buy: StockNeedBuy.fromMap(raw['buy']),
        listing: raw['listing'] is Map
            ? Map<String, dynamic>.from(raw['listing'] as Map)
            : null,
        official: AliOffer.fromMap(raw['official']),
        actorId: raw['actor_id'] as String?,
        pendingChatId: raw['pending_chat_id'] as String?,
        actor: raw['actor'] as String? ?? '',
        updatedAt: DateTime.tryParse(raw['updated_at']?.toString() ?? ''),
      );
}

typedef StockCartSave = ({bool ok, StockCartLine? line});
