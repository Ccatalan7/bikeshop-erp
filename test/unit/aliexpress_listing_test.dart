import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vinabike_erp/shared/services/aliexpress_listing.dart';
import 'package:vinabike_erp/shared/services/aliexpress_daily_invoice_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/shared/services/incoming_share_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 14);
  final uri =
      Uri.parse('https://es.aliexpress.com/item/1234567801.html?track=demo');
  final raw = {
    'item_id': '1234567801',
    'title': 'Disco de prueba',
    'variant': '160',
    'variant_key': 'sku:45263',
    'incomplete': false,
    'price': 4500,
    'shipping': 500,
    'currency': 'CLP',
    'properties': {'size': '160 mm'},
    'store': 'Estrella',
    'rating': 4.8,
    'delivery': 'Dec. 28 - Jan. 05 (84.3% ≤ 16 days)',
    'images': [
      'https://a.alicdn.com/photo.jpg',
      'https://a.alicdn.com.ejemplo.invalid/otra.jpg',
      'https://a.alicdn.com/foto.jpg?session=no',
    ],
  };

  test(
      'Compartir sólo abre una publicación o enlace corto HTTPS en la entrada general',
      () {
    const short = 'https://a.aliexpress.com/_tST89';
    final batch = {
      'id': 'test',
      'target': 'hub',
      'text': 'Mira este artículo ($short).'
    };
    expect(IncomingShareBatch.fromChannel(batch)?.listing, Uri.parse(short));
    expect(sharedAliExpressLink('Mira $uri'), uri);
    expect(IncomingShareBatch.fromChannel({...batch, 'target': 'whatsapp'}),
        isNull);
    for (final bad in [
      'http://a.aliexpress.com/_tST89',
      'https://a.aliexpress.com.ejemplo.invalid/_tST89',
      'https://ejemplo.invalid@a.aliexpress.com/_tST89',
      'https://a.aliexpress.com:9090/_tST89',
      'https://www.aliexpress.com/order/12345678.html',
      'Compartir texto',
    ]) {
      expect(IncomingShareBatch.fromChannel({...batch, 'text': bad}), isNull,
          reason: bad);
    }
    final android =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(
        android
            .split('IncomingShareHubAlias')
            .last
            .split('</activity-alias>')
            .first,
        contains('android:mimeType="text/plain"'));
  });

  test(
      'La publicación y la variante corresponden a la pestaña. Sin parámetros privados',
      () {
    final page =
        AliExpressListing.parse(uri, jsonEncode(jsonEncode(raw)), now: now)!;
    expect(page.incomplete, isFalse);
    final line = page.toLine();
    expect(line['url'],
        'https://es.aliexpress.com/item/1234567801.html?sku_id=45263');
    expect(line['price'], 4500);
    expect(line['shipping'], 500);
    expect(line['photos'], ['https://a.alicdn.com/photo.jpg']);
    expect(line['store'], 'Estrella');
    expect(line['rating'], 4.8);
    expect(line['arrives_from'], '2026-12-28');
    expect(line['arrives_to'], '2027-01-05');
    expect(
        AliExpressListing.parse(uri, {...raw, 'item_id': '987654321'},
            now: now),
        isNull);
    expect(
        AliExpressListing.parse(uri.replace(host: 'ejemplo.invalid'), raw,
            now: now),
        isNull);
    expect(
        AliExpressListing.parse(uri, {...raw, 'variant_key': 'default'},
                now: now)!
            .incomplete,
        isTrue);
    final changed =
        AliExpressListing.parse(uri, {...raw, 'price': 4321}, now: now)!;
    expect(page.descriptionKey, changed.descriptionKey);
    expect(page.offerKey, isNot(changed.offerKey));
    final unknown = AliExpressListing.parse(
        uri, {...raw, 'currency': null, 'shipping': null},
        now: now)!;
    expect(unknown.price, isNull);
    expect(unknown.shipping, isNull);
  });

  test(
      'Las fechas usan la ventana, conservan el año y descartan plazos relativos',
      () {
    expect(
        aliDelivery('28 de dic. al 5 de ene.', now)?.to, DateTime(2027, 1, 5));
    expect(aliDelivery('Entrega del 22 al 26 de diciembre', now)?.from,
        DateTime(2026, 12, 22));
    expect(aliDelivery('Jan 2 - 6', now)?.from, DateTime(2027, 1, 2));
    expect(aliDelivery('Entrega en 4 a 5 días', now), isNull);
    expect(aliDelivery('31 feb - 2 mar', now), isNull);
  });

  test('un número global, una URL local y la opción que se ve', () {
    const global = '1005000000000123';
    const local = '3256799813685371';
    final us =
        Uri.parse('https://www.aliexpress.us/item/$local.html?sku_id=222');
    final cl = Uri.parse('https://es.aliexpress.com/item/$global.html');
    expect(aliItemId(us), aliItemId(cl));
    expect(canonicalAliItemId('3250000000000123'), '3250000000000123');
    expect(canonicalAliItemId(global), global);
    expect(StockCartLine.listingKey('demo', local, 'props:14:20'),
        StockCartLine.listingKey('demo', global, 'props:14:20'));
    final page = AliExpressListing.parse(
        us,
        {
          ...raw,
          'item_id': local,
          'variant_key': 'props:14:20',
          'delivery': 'Delivery: Dec. 27 - Jan. 04 (81% ≤ 10 days)'
        },
        now: now)!;
    expect(page.itemId, global);
    expect(page.toLine()['item_id'], global);
    expect(page.toLine()['url'], 'https://www.aliexpress.us/item/$local.html');
    expect(page.toLine()['arrives_to'], '2027-01-04');
    expect(page.variantKey, 'props:14:20');
    expect(aliDelivery('Envío: 30 de DIC. - 07 de ENE.', now)?.to,
        DateTime(2027, 1, 7));
  });

  test('Sólo imágenes anónimas de la CDN, sin redirección, hasta 2 MiB',
      () async {
    final calls = <http.Request>[];
    final client = MockClient((request) async {
      calls.add(request);
      expect(request.headers.containsKey('cookie'), isFalse);
      final name = request.url.path;
      return http.Response.bytes(
          name == '/large'
              ? List.filled(2097153, 0)
              : [255, 216, 255, ...List.filled(30, 0)],
          name == '/redirect' ? 302 : 200,
          headers: {
            'content-type': name == '/wrong' ? 'text/html' : 'image/jpeg'
          });
    });
    for (final url in [
      'https://ejemplo.invalid/evil',
      'https://a.alicdn.com/file?session=demo',
      'http://a.alicdn.com/a'
    ]) {
      expect(await aliProductPhoto(Uri.parse(url), client: client), isNull);
    }
    expect(calls, isEmpty);
    for (final name in ['large', 'redirect', 'wrong']) {
      expect(
          await aliProductPhoto(Uri.parse('https://a.alicdn.com/$name'),
              client: client),
          isNull);
    }
    expect(
        await aliProductPhoto(Uri.parse('https://a.alicdn.com/a'),
            client: client),
        hasLength(33));
  });
}
