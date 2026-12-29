import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'aliexpress_daily_invoice_service.dart';
import 'workspace_manager.dart';

/// Contexto privado de la pestaña. No agregar una clave del taller, el stock
/// ni lo que se buscó a la URL ni al historial del proveedor. El número de la
/// opción sí va en la URL: es de ellos, y sin él abre otra.
typedef AliListingIntent = ({
  String? itemId,
  String? variant,
  String? skuId,
  String? needKey
});
final _intent = Expando<AliListingIntent>();
AliListingIntent? aliListingIntent(Workspace? workspace) =>
    workspace == null ? null : _intent[workspace];

/// Si un resultado se abre en otra pestaña, la necesidad viaja dentro del
/// ERP. La URL externa no recibe nombres, claves ni datos del inventario.
void inheritAliSearch(Workspace? source, Workspace? destination, Uri url) {
  final from = aliListingIntent(source);
  if (destination == null ||
      from?.itemId != null ||
      from?.needKey == null ||
      !_trusted(url)) {
    return;
  }
  _intent[destination] = (
    itemId: aliItemId(url),
    variant: null,
    skuId: null,
    needKey: from!.needKey
  );
}

Future<bool> openAliExpressListing(BuildContext context, Uri uri,
    {String? variant, String? skuId, String? needKey}) async {
  if (!_trusted(uri)) return false;
  final manager = context.read<WorkspaceManager>();
  final id = manager.openBrowserWorkspace(uri.toString(), title: 'AliExpress');
  if (id == null) return false;
  final workspace = manager.workspaceById(id);
  if (workspace != null) {
    _intent[workspace] = (
      itemId: aliItemId(uri),
      variant: variant,
      skuId: skuId,
      needKey: needKey
    );
  }
  return true;
}

bool _trusted(Uri? uri) =>
    uri != null &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    AliExpressDailyInvoiceService.isTrustedUri(uri);

String? aliItemId(Uri? uri) {
  final local = _localItemId(uri);
  return local == null ? null : canonicalAliItemId(local);
}

String? _localItemId(Uri? uri) => !_trusted(uri)
    ? null
    : RegExp(r'^/(?:item|i)/(\d{5,24})(?:\.html)?/?$', caseSensitive: false)
        .firstMatch(uri!.path)
        ?.group(1);

/// El texto compartido puede contener precio, comentario o enlaces ajenos.
/// Sólo se conserva el enlace de la publicación o el enlace corto.
Uri? sharedAliExpressLink(String? text) {
  if (text == null || text.length > 8192) return null;
  for (final match
      in RegExp(r'https://[^\s<>«»]+', caseSensitive: false).allMatches(text)) {
    final uri =
        Uri.tryParse(match[0]!.replaceFirst(RegExp(r'[.,!?;:)\]}]+$'), ''));
    if (uri == null || !_trusted(uri)) continue;
    if (aliItemId(uri) != null ||
        (uri.host == 'a.aliexpress.com' &&
            RegExp(r'^/_[A-Za-z0-9_-]{2,100}/?$').hasMatch(uri.path))) {
      return uri.removeFragment();
    }
  }
  return null;
}

Uri? _photo(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return const ['alicdn.com', 'aliexpress-media.com']
          .any((domain) => uri.host == domain || uri.host.endsWith('.$domain'))
      ? uri
      : null;
}

/// Si es una foto de una publicación, que se lee con [aliProductPhoto].
bool isAliPhoto(Uri? uri) => uri != null && _photo(uri.toString()) != null;

/// No reenviar las cookies de la sesión ni aceptar redirecciones desde la
/// CDN. Sólo las imágenes de producto que aparecieron en la publicación.
Future<Uint8List?> aliProductPhoto(Uri uri, {http.Client? client}) async {
  if (_photo(uri.toString()) == null) return null;
  final session = client ?? http.Client();
  Future<Uint8List?> read() async {
    const limit = 2 * 1024 * 1024;
    final request = http.Request('GET', uri)..followRedirects = false;
    final result = await session.send(request);
    final mime =
        result.headers['content-type']?.split(';').first.trim().toLowerCase();
    if (result.statusCode != 200 ||
        (result.contentLength ?? 0) > limit ||
        !const {'image/png', 'image/jpeg', 'image/webp'}.contains(mime)) {
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in result.stream) {
      if (bytes.length + chunk.length > limit) return null;
      bytes.add(chunk);
    }
    final raw = bytes.takeBytes();
    if (raw.length < 12) return null;
    final signature = String.fromCharCodes(raw, 0, 12);
    return signature.startsWith('\xff\xd8\xff') ||
            signature.startsWith('\x89PNG\r\n\x1a\n') ||
            (signature.startsWith('RIFF') && signature.endsWith('WEBP'))
        ? raw
        : null;
  }

  try {
    return await read().timeout(const Duration(seconds: 6));
  } catch (_) {
    return null;
  } finally {
    if (client == null) session.close();
  }
}

/// Sólo se interpretan ventanas con dos días escritos. El día de llegada
/// no sale del porcentaje de pedidos entregados antes de cierto plazo.
({DateTime from, DateTime to})? aliDelivery(String raw, DateTime today) {
  const months = [
    ['jan', 'ene'],
    ['feb'],
    ['mar'],
    ['apr', 'abr'],
    ['may'],
    ['jun'],
    ['jul'],
    ['aug', 'ago'],
    ['sep', 'set'],
    ['oct'],
    ['nov'],
    ['dec', 'dic'],
  ];
  int? month(String? name) {
    if (name == null) return null;
    final index = months.indexWhere((m) => m.any(name.startsWith));
    return index < 0 ? null : index + 1;
  }

  final text = raw
      .toLowerCase()
      .split('(')
      .first
      .replaceAll('.', '')
      .replaceAll(RegExp(r'\s+de\s+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
  final range = RegExp(
          r'\b(?:([a-z]{3,10}) )?(\d{1,2})(?: ([a-z]{3,10}))?\s*(?:-|–|—|al?|to|hasta)\s*(?:([a-z]{3,10}) )?(\d{1,2})(?: ([a-z]{3,10}))?\b')
      .firstMatch(text);
  if (range == null) return null;
  final firstMonth = month(range[1]) ?? month(range[3]);
  final lastMonth = month(range[4]) ?? month(range[6]);
  final a = firstMonth ?? lastMonth, b = lastMonth ?? firstMonth;
  if (a == null || b == null) return null;
  final first = int.parse(range[2]!), last = int.parse(range[5]!);
  final year = today.year + (a < today.month - 6 ? 1 : 0);
  final from = DateTime(year, a, first),
      to = DateTime(year + (b < a ? 1 : 0), b, last);
  if (from.day != first ||
      to.day != last ||
      to.isBefore(from) ||
      to.difference(from).inDays > 100 ||
      to.isBefore(DateTime(today.year, today.month, today.day))) {
    return null;
  }
  return (from: from, to: to);
}

class AliExpressListing {
  AliExpressListing._(
      this.itemId,
      this.title,
      this.variant,
      this.variantKey,
      this.incomplete,
      this.price,
      this.currency,
      this.shipping,
      this.photos,
      this.properties,
      this._details);

  final String itemId, title, variant, variantKey;
  final bool incomplete;
  final num? price, shipping;
  final String? currency;
  final List<Uri> photos;
  final Map<String, String> properties;
  final Map<String, dynamic> _details;

  // El precio cambia sin que haya que releer la ficha con el modelo.
  String get descriptionKey => jsonEncode([
        itemId,
        title,
        variantKey,
        variant,
        properties,
        photos.map((u) => u.toString()).toList(),
        incomplete
      ]);
  String get offerKey => jsonEncode([
        descriptionKey,
        price,
        currency,
        shipping,
        _details['store'],
        _details['delivery']
      ]);

  Map<String, dynamic> toLine() => {
        ..._details,
        'item_id': itemId,
        'variant_key': variantKey,
        'variant': variant,
        'title': title,
        'properties': properties,
        if (price != null) 'price': price,
        if (currency != null) 'currency': currency,
        if (shipping != null) 'shipping': shipping,
        if (photos.isNotEmpty) 'photo_url': photos.first.toString(),
        'photos': photos.map((e) => e.toString()).toList(),
      };

  static AliExpressListing? parse(Uri? uri, Object? raw,
      {required DateTime now}) {
    final local = _localItemId(uri);
    if (local == null || raw == null) return null;
    final id = canonicalAliItemId(local);
    Object? decoded = raw;
    for (var i = 0; i < 2 && decoded is String; i++) {
      if (decoded.length > 64000) return null;
      try {
        decoded = jsonDecode(decoded);
      } on FormatException {
        return null;
      }
    }
    if (decoded is! Map || decoded['item_id'] != local) return null;
    final data = decoded;
    String text(String key, int limit) {
      final s = data[key];
      return s is String && s.length <= limit ? s.trim() : '';
    }

    num? amount(String key) {
      final a = data[key];
      return a is num && a.isFinite && a >= 0 && a < 1e10 ? a : null;
    }

    final title = text('title', 400);
    if (title.isEmpty) return null;
    final currency = text('currency', 3);
    final known = RegExp(r'^[A-Z]{3}$').hasMatch(currency);
    final key = text('variant_key', 240);
    final variant = text('variant', 400);
    final incomplete = data['incomplete'] != false ||
        !RegExp(r'^[a-z0-9:|._-]+$').hasMatch(key) ||
        (key == 'default' && variant.isNotEmpty);
    final urls = data['images'];
    final props = data['properties'];
    final delivery = text('delivery', 200);
    final arrival = aliDelivery(delivery, now);
    final sku = RegExp(r'^sku:(\d+)$').firstMatch(key)?.group(1);
    final url = Uri.https(
        uri!.host, '/item/$local.html', sku == null ? null : {'sku_id': sku});
    return AliExpressListing._(
        id,
        title,
        variant,
        key,
        incomplete,
        known ? amount('price') : null,
        known ? currency : null,
        amount('shipping'), [
      if (urls is List)
        for (final source in urls.take(3))
          if (source is String && source.length <= 1500)
            if (_photo(source) case final url?) url
    ], {
      if (props is Map)
        for (final entry in props.entries.take(50))
          if (entry.key is String &&
              entry.value is String &&
              entry.key.length <= 80 &&
              entry.value.length <= 240)
            entry.key as String: entry.value as String
    }, {
      'read_at': now.toUtc().toIso8601String(),
      'url': url.toString(),
      for (final k in ['store', 'sold', 'delivery'])
        if (text(k, 200).isNotEmpty) k: text(k, 200),
      if (amount('rating') case final r? when r <= 5) 'rating': r,
      if (arrival != null) ...{
        'arrives_from': arrival.from.toIso8601String().substring(0, 10),
        'arrives_to': arrival.to.toIso8601String().substring(0, 10),
      },
    });
  }
}

/// Qué sabe el ERP de la opción que está abierta: si ya se compró, de qué
/// producto es y su número en AliExpress.
Future<Map<String, dynamic>> identifyAliListing(AliExpressListing page) async {
  final raw =
      await Supabase.instance.client.rpc('stock_cart_identify_v1', params: {
    'p_item_id': page.itemId,
    'p_variant_key': page.variantKey,
    'p_title': page.title,
    'p_variant': page.variant,
  });
  return Map<String, dynamic>.from(raw as Map);
}

/// Si la opción abierta es la que se vino a comprar. Con su número no hay cómo
/// confundirse: la página la escribe de otra manera y casi nunca dice el
/// número, pero la base lo sabe por el código de sus propiedades (`sku_id`,
/// 20261229140000). Nulo mientras la base no contesta ([found] nulo).
bool? aliOptionIsOpen(AliExpressListing page,
    {required String variant, String? skuId, Map<String, dynamic>? found}) {
  if (skuId == null) return variant == page.variant;
  final open = found?['sku_id'] as String? ??
      RegExp(r'^sku:(\d+)$').firstMatch(page.variantKey)?.group(1);
  if (open == null && found == null && !page.incomplete) return null;
  return open == skuId;
}
