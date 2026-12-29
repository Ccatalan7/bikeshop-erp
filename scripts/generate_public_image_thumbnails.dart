// Makes the lighter copies of the photos the public store shows, and records
// them in `public.public_image_thumbnails` (20261005130000), which the HTML
// storefront reads to give each one a `srcset`:
//
// - each photo of a published product, on its card and its page
//   (services/storefront_html/lib/src/product_card.dart, product_images.dart);
// - each photo of the site itself: what the published pages' blocks name,
//   the menus' photos and the shop's Instagram
//   (services/storefront_html/lib/src/photo_sources.dart). Until 2026-12-10
//   the home brought a 364 KB Instagram photo to show it at 220 px.
//
// One owner for every photo: the ERP uploads them from about a dozen places
// and some are hosted elsewhere (AliExpress), so the copies are made here,
// from what the page links, not at upload. The store build runs it
// (.github/workflows/firebase-hosting-store.yml); by hand, for a backfill:
//
//   SUPABASE_SECRET_KEY=… SUPABASE_URL=https://xzdvtzdqjeyqxnkqprtf.supabase.co \
//   dart run scripts/generate_public_image_thumbnails.dart \
//     --tenant-id 5443b130-cc28-45af-a420-cd500b288890 [--limit N] [--dry-run]
//
// A photo is made again when its signature (ETag, or length and date)
// changes; its new copies get new names, so they can be cached for a year.
//
// It also opens to Google each of those photos that our storage closes: a file
// stored without its own `X-Robots-Tag` is served with `none`, which asks
// search engines not to show it. The storage takes the tag only when a file is
// stored, so the photo is stored again under its own name, byte for byte
// ([PhotoStorage.showInGoogle]).
// A photo that cannot be read or decoded is reported and skipped: its card
// keeps the large photo. So is one whose copy does not look like it
// ([photoDistance]). The run fails when the record or the storage cannot be
// written, or when more than a third of the photos it tried failed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';

const _bucket = 'vinabike-assets';
const _maxPhotoBytes = 25 * 1024 * 1024;

/// The header that says what search engines may do with a file.
const _robotsTag = 'x-robots-tag';

/// Whether that header's value keeps a photo out of Google's results.
bool hidesFromGoogle(String? robotsTag) => (robotsTag ?? '')
    .toLowerCase()
    .split(RegExp('[^a-z-]+'))
    .any(const {'none', 'noindex', 'noimageindex'}.contains);

/// The photos the store shows of these product rows: the card's, which is the
/// first one as the catalog listing returns it (no website columns), and
/// the page's gallery, as the page completes it (with them).
Set<String> publicProductPhotos(Iterable<Map<String, dynamic>> products) {
  const websiteOnly = {
    'website_image_url',
    'website_image_url_optimized',
    'website_image_urls',
  };
  return {
    for (final row in products) ...[
      ...PublicCommerceProductProjection.fromJson({
        for (final entry in row.entries)
          if (!websiteOnly.contains(entry.key)) entry.key: entry.value,
      }).imageUrls.take(1),
      ...PublicCommerceProductProjection.fromJson(row).imageUrls,
    ],
  };
}

/// Where a copy is stored: named by the photo and its signature, so a
/// replaced photo gets new names and an old copy is never served for it.
String publicThumbnailPath({
  required String tenantId,
  required String sourceUrl,
  required String signature,
  required int width,
}) {
  final key = sha256
      .convert(utf8.encode('$sourceUrl\n$signature'))
      .toString()
      .substring(0, 24);
  return 'public/thumbs/$tenantId/$key-$width.webp';
}

/// What says a photo's copies are current: the photo's own [signature] and
/// how they are made. A change here makes them all again, with new names.
///
/// Those of a [webp] changed on 2026-12-14, when it stopped being read by
/// `image` ([_read]): the home had shown a bicycle broken for three days
/// although its photo was fine.
String publicThumbnailSignature(String signature, {required bool webp}) =>
    '$signature|${webp ? 'webp-2' : 'webp-1'}';

/// A copy is kept only this much lighter than the photo: an illustration
/// already saved as a light WebP weighs less than its own smaller copy.
const _lighter = 0.85;

typedef PublicThumbnails = ({
  int width,
  int height,
  List<({int width, int height, Uint8List bytes})> copies,
});

/// The photo's size and its lighter copies at [widths], with the camera's
/// rotation applied; one as wide as the photo too, the same lighter: the
/// browser keeps a copy for a year and the photo for an hour. `null` when it
/// is not a photo; one that moves has no copies.
///
/// Throws when a copy does not look like the photo ([lookOf] both): nobody
/// sees a copy before the visitors do, so none is kept on trust.
PublicThumbnails? makePublicThumbnails(
  Uint8List bytes,
  List<int> widths, {
  Uint8List Function(img.Image copy) encode = encodeWebp,
  Uint8List? Function(Uint8List bytes) lookOf = photoLook,
}) {
  final decoded = _read(bytes);
  if (decoded == null) return null;
  final photo = img.bakeOrientation(decoded);
  final moves = decoded.numFrames > 1;
  final turned = decoded.exif.imageIfd.hasOrientation &&
      decoded.exif.imageIfd.orientation != 1;
  final copies = [
    for (final width in {
      for (final width in widths)
        if (width < photo.width) width,
      if (photo.width <= widths.last) photo.width,
    })
      if (!moves)
        (() {
          final copy = width == photo.width
              ? photo
              : img.copyResize(
                  photo,
                  width: width,
                  interpolation: img.Interpolation.average,
                );
          return (
            width: copy.width,
            height: copy.height,
            bytes: encode(copy),
          );
        })(),
  ];
  final kept = [
    for (final copy in copies)
      if (copy.bytes.length < bytes.length * _lighter) copy,
  ];
  // A turned photo is compared with nothing: `cwebp` does not turn it.
  final look = kept.isEmpty || turned ? null : lookOf(bytes);
  if (look != null) {
    for (final copy in kept) {
      final its = lookOf(copy.bytes);
      final distance = its == null ? null : photoDistance(look, its);
      if (distance == null || distance > _alike) {
        throw StateError(
          'la copia de ${copy.width} px no se parece a la foto '
          '(${distance?.toStringAsFixed(1) ?? 'no se pudo leer'})',
        );
      }
    }
  }
  return (width: photo.width, height: photo.height, copies: kept);
}

/// The photo, or `null` when it is not one.
///
/// A WebP is read by `dwebp`. `image` gets the transparency of some wrong
/// and says nothing: 4.5.4 that of 3 of the site's 63 photos, and 4.13.1
/// still that of one with few levels (2026-12-14).
img.Image? _read(Uint8List bytes) {
  try {
    if (bytes.length < 12 || String.fromCharCodes(bytes, 8, 12) != 'WEBP') {
      return img.decodeImage(bytes);
    }
    final png = _through('dwebp', bytes, (from, to) => [from, '-o', to]);
    if (png != null) return img.decodePng(png);
    // `dwebp` does not read one that moves, and one that moves has no copies.
    final moving = img.decodeImage(bytes);
    return moving != null && moving.numFrames > 1 ? moving : null;
  } on ProcessException {
    rethrow;
  } on Object {
    // A cut or corrupt file throws inside the decoder instead of saying null.
    return null;
  }
}

/// What [program] makes of [bytes], or `null` when it refuses them.
Uint8List? _through(
  String program,
  Uint8List bytes,
  List<String> Function(String from, String to) arguments,
) {
  final folder = Directory.systemTemp.createTempSync('miniatura-');
  try {
    final from = File('${folder.path}/entra')..writeAsBytesSync(bytes);
    final to = '${folder.path}/sale';
    final run = Process.runSync(program, [
      '-quiet',
      ...arguments(from.path, to),
    ]);
    return run.exitCode == 0 ? File(to).readAsBytesSync() : null;
  } finally {
    folder.deleteSync(recursive: true);
  }
}

/// How far a copy may be from its photo ([photoDistance]). Measured on every
/// copy of the store on 2026-12-14: the good ones are under 4, the broken
/// ones were at 27 to 30.
const _alike = 10.0;

const _lookSide = 32;

/// How far apart two looks are ([photoLook]): the mean difference of each
/// color (0–255), over a light ground and over a dark one, the larger. A
/// wrong transparency shows on one of the two.
double photoDistance(Uint8List one, Uint8List other) {
  double over(int ground) {
    var sum = 0;
    for (var i = 0; i < one.length; i += 4) {
      for (var color = 0; color < 3; color++) {
        int drawn(Uint8List look) =>
            (look[i + color] * look[i + 3] + ground * (255 - look[i + 3])) ~/
            255;
        sum += (drawn(one) - drawn(other)).abs();
      }
    }
    return sum / (one.length / 4 * 3);
  }

  return math.max(over(236), over(20));
}

/// A photo drawn at 32 × 32 (RGBA), as libwebp, libjpeg and libpng read it,
/// which is how the browser does: never through `image`, whose mistake would
/// be in both and pass. `null` for a format `cwebp` does not read.
Uint8List? photoLook(Uint8List bytes) {
  const side = '$_lookSide';
  final small = _through(
    'cwebp',
    bytes,
    (from, to) =>
        ['-lossless', '-exact', '-resize', side, side, from, '-o', to],
  );
  final pam = small == null
      ? null
      : _through('dwebp', small, (from, to) => [from, '-pam', '-o', to]);
  // A header, then the pixels.
  return pam == null
      ? null
      : Uint8List.sublistView(pam, pam.length - _lookSide * _lookSide * 4);
}

/// A copy as a WebP, at a quality that looks like the photo: it weighs about
/// half of the JPEGs made until 2026-12-10 and keeps what is transparent.
/// The `image` package only reads the format; `cwebp` writes it.
Uint8List encodeWebp(img.Image copy) {
  final webp = _through(
    'cwebp',
    img.encodePng(copy, level: 1),
    (from, to) => ['-q', '80', '-m', '6', '-sharp_yuv', from, '-o', to],
  );
  if (webp == null) throw StateError('cwebp no pudo escribir la copia');
  return webp;
}

/// Decoding and resizing run on another core; the closure must carry only
/// the bytes (an HTTP client cannot cross isolates).
Future<PublicThumbnails?> _makeInIsolate(Uint8List bytes) =>
    Isolate.run(() => makePublicThumbnails(bytes, publicImageThumbnailWidths));

Future<void> main(List<String> args) async {
  final options = _options(args);
  final tenantId = options['tenant-id'] ?? '';
  final supabaseUrl = (Platform.environment['SUPABASE_URL'] ?? '').trim();
  final key = (Platform.environment['SUPABASE_SECRET_KEY'] ?? '').trim();
  if (tenantId.isEmpty || supabaseUrl.isEmpty || key.isEmpty) {
    stderr.writeln(
      'Uso: SUPABASE_URL=… SUPABASE_SECRET_KEY=… dart run '
      'scripts/generate_public_image_thumbnails.dart --tenant-id <uuid> '
      '[--limit N] [--dry-run]',
    );
    exitCode = 2;
    return;
  }
  try {
    Process.runSync('cwebp', const ['-version']);
    Process.runSync('dwebp', const ['-version']);
  } on ProcessException {
    stderr.writeln(
      'Faltan cwebp y dwebp (apt-get install webp, o brew install webp).',
    );
    exitCode = 2;
    return;
  }
  final limit = int.tryParse(options['limit'] ?? '');
  final dryRun = options.containsKey('dry-run');
  final api = PhotoStorage(supabaseUrl, key);
  try {
    final products = await api.selectAll('products', {
      'select': 'id,image_url,image_url_optimized,image_urls,website_image_url,'
          'website_image_url_optimized,website_image_urls',
      'tenant_id': 'eq.$tenantId',
      'is_active': 'is.true',
      'is_published': 'is.true',
      'show_on_website': 'is.true',
      'order': 'id.asc',
    });
    final goods = publicProductPhotos(products);
    // What the store's own pages show: the public settings (the menus'
    // photos, the shop's Instagram), as the storefront reads them, and the
    // blocks of every published page.
    final site = publicSitePhotos([
      await api.rpc('get_public_storefront_shell_v1', {
        'p_tenant_id': tenantId,
      }),
      await api.selectAll('website_pages', {
        'select': 'id,website_blocks(block_data)',
        'tenant_id': 'eq.$tenantId',
        'is_published': 'is.true',
        'website_blocks.tenant_id': 'eq.$tenantId',
        'order': 'id.asc',
      }),
    ]);
    final photos = {...goods, ...site}.toList()..sort();
    final known = {
      for (final row in await api.selectAll('public_image_thumbnails', {
        'select': 'source_url,source_signature',
        'tenant_id': 'eq.$tenantId',
        'order': 'source_url.asc',
      }))
        row['source_url'].toString(): row['source_signature'].toString(),
    };
    stdout.writeln(
      '${products.length} productos publicados, ${goods.length} fotos suyas '
      'y ${site.length} del sitio, ${known.length} con copias registradas',
    );

    var made = 0;
    var current = 0;
    var attempted = 0;
    var opened = 0;
    var touched = 0;
    final failures = <String>[];
    final closed = <String>[];
    var next = 0;
    Future<void> worker() async {
      while (next < photos.length) {
        if (limit != null && touched >= limit) return;
        final url = photos[next++];
        try {
          final (:value, :webp, :hidden) = await api.signature(url);
          if (hidden) {
            touched++;
            try {
              if (!dryRun) await api.showInGoogle(url);
              opened++;
              if (opened % 100 == 0) stdout.writeln('… $opened abiertas');
            } on Object catch (error) {
              // It stays as it was, and its copies are still due.
              closed.add('$url: $error');
            }
          }
          final signature = value == null
              ? null
              : publicThumbnailSignature(value, webp: webp);
          if (signature != null && known[url] == signature) {
            current++;
            continue;
          }
          attempted++;
          if (!hidden) touched++;
          final bytes = await api.download(url);
          final finalSignature = signature ??
              publicThumbnailSignature(
                'sha256:${sha256.convert(bytes)}',
                webp: webp,
              );
          if (known[url] == finalSignature) {
            current++;
            continue;
          }
          final result = await _makeInIsolate(bytes);
          if (result == null) {
            failures.add('$url: no se pudo leer la imagen');
            continue;
          }
          final variants = <PublicImageVariant>[];
          for (final copy in result.copies) {
            final path = publicThumbnailPath(
              tenantId: tenantId,
              sourceUrl: url,
              signature: finalSignature,
              width: copy.width,
            );
            if (!dryRun) await api.upload(path, copy.bytes);
            variants.add((
              width: copy.width,
              height: copy.height,
              url: '$supabaseUrl/storage/v1/object/public/$_bucket/$path',
            ));
          }
          if (!dryRun) {
            await api.upsert('public_image_thumbnails', {
              'tenant_id': tenantId,
              'source_url': url,
              'source_signature': finalSignature,
              'source_width': result.width,
              'source_height': result.height,
              'variants': PublicImageThumbnail.variantsJson(variants),
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            });
          }
          made++;
          if (made % 50 == 0) stdout.writeln('… $made fotos con copias');
        } on WriteFailed {
          rethrow;
        } on Object catch (error) {
          failures.add('$url: $error');
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    stdout.writeln(
      '${dryRun ? '(prueba, sin escribir) ' : ''}$made fotos con copias '
      'nuevas, $current al día, ${failures.length} fallidas; '
      '$opened abiertas a Google, ${closed.length} que siguen cerradas',
    );
    for (final failure in [...failures.take(20), ...closed.take(20)]) {
      stdout.writeln('  - $failure');
    }
    if (attempted > 0 && failures.length * 3 > attempted) {
      stderr.writeln('Más de un tercio de las fotos falló.');
      exitCode = 1;
    }
  } on WriteFailed catch (error) {
    stderr.writeln('No se pudo escribir: ${error.message}');
    exitCode = 1;
  } finally {
    api.close();
  }
}

Map<String, String> _options(List<String> args) {
  final out = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) continue;
    final name = arg.substring(2);
    if (name == 'dry-run') {
      out[name] = 'true';
    } else if (i + 1 < args.length) {
      out[name] = args[++i];
    }
  }
  return out;
}

class WriteFailed implements Exception {
  WriteFailed(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The store's records and photos, as the job reads and writes them.
class PhotoStorage {
  PhotoStorage(this.url, this.key);

  final String url;
  final String key;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 30)
    ..userAgent = 'vinabike-thumbnails';

  void close() => _client.close(force: true);

  void _auth(HttpClientRequest request) => request.headers
    ..set('apikey', key)
    ..set('authorization', 'Bearer $key');

  Future<List<Map<String, dynamic>>> selectAll(
    String table,
    Map<String, String> query,
  ) async {
    const page = 1000;
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += page) {
      final request = await _client.getUrl(
        Uri.parse('$url/rest/v1/$table').replace(
          queryParameters: {
            ...query,
            'limit': '$page',
            'offset': '$offset',
          },
        ),
      );
      _auth(request);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw WriteFailed('leer $table → ${response.statusCode}: $text');
      }
      final batch = (jsonDecode(text) as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      rows.addAll(batch);
      if (batch.length < page) return rows;
    }
  }

  Future<Object?> rpc(String function, Map<String, Object?> body) async {
    final request = await _client.postUrl(
      Uri.parse('$url/rest/v1/rpc/$function'),
    );
    _auth(request);
    request.headers.set('content-type', 'application/json');
    request.write(jsonEncode(body));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw WriteFailed('leer $function → ${response.statusCode}: $text');
    }
    return text.isEmpty ? null : jsonDecode(text);
  }

  /// Where a photo is in our storage (bucket and name), `null` when it is
  /// someone else's.
  String? _ours(String photo) {
    final address = Uri.parse(photo);
    const public = '/storage/v1/object/public/';
    return address.origin == Uri.parse(url).origin &&
            address.path.startsWith(public)
        ? address.path.substring(public.length)
        : null;
  }

  /// The photo's ETag, or its length and date, `null` when the host gives
  /// neither (the bytes' hash is used then); whether it is a WebP; and whether
  /// it is ours and hidden from Google.
  ///
  /// Ours is asked for its first byte: the storage answers a HEAD with `none`
  /// also for a photo that is open (2026-12-28).
  Future<({String? value, bool webp, bool hidden})> signature(
    String photo,
  ) async {
    final ours = _ours(photo) != null;
    final request = await _client
        .openUrl(ours ? 'GET' : 'HEAD', Uri.parse(photo))
        .timeout(const Duration(seconds: 30));
    if (ours) request.headers.set('range', 'bytes=0-0');
    final response = await request.close().timeout(const Duration(seconds: 30));
    await response.drain<void>();
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw HttpException('${request.method} ${response.statusCode}');
    }
    final headers = response.headers;
    final webp = headers.contentType?.mimeType == 'image/webp';
    final hidden = ours && hidesFromGoogle(headers[_robotsTag]?.join(','));
    final etag = headers.value('etag');
    if (etag != null && etag.isNotEmpty) {
      return (value: etag, webp: webp, hidden: hidden);
    }
    // «bytes 0-0/105761» when only the first one came.
    final length = headers.value('content-range')?.split('/').last ??
        headers.value('content-length');
    final modified = headers.value('last-modified');
    return (
      value: length != null && modified != null ? '$length|$modified' : null,
      webp: webp,
      hidden: hidden,
    );
  }

  /// Stores one of our photos again under its own name, with the same bytes
  /// and all it already said of itself, now open to Google.
  ///
  /// The bytes have to be those the storage has now, by their MD5: the network
  /// in front may still give the ones of a photo that was just replaced. And
  /// that network has to be told to ask again: with the same bytes it takes
  /// the photo for the one it has, and repeats its old answer.
  Future<void> showInGoogle(String photo) async {
    final path = _ours(photo)!;
    final info = jsonDecode(
      utf8.decode(
        (await _get('$url/storage/v1/object/info/$path')).bytes,
      ),
    ) as Map<String, dynamic>;
    final (:bytes, :robots) = await _get(
      '$url/storage/v1/object/authenticated/$path',
    );
    if (hidesFromGoogle(robots)) {
      if (md5.convert(bytes).toString() !=
          '${info['etag']}'.replaceAll('"', '')) {
        throw StateError('lo que se leyó no es lo que está guardado');
      }
      final said = info['metadata'];
      await _store(path, bytes, {
        'content-type': '${info['content_type']}',
        'cache-control': '${info['cache_control']}',
        if (said is Map && said.isNotEmpty)
          'x-metadata': base64Encode(utf8.encode(jsonEncode(said))),
      });
    }
    final request = await _client
        .deleteUrl(Uri.parse('$url/storage/v1/cdn/$path'))
        .timeout(const Duration(seconds: 30));
    _auth(request);
    final response = await request.close().timeout(const Duration(seconds: 30));
    await response.drain<void>();
    if (response.statusCode != 200) {
      throw HttpException('renovar la red → ${response.statusCode}');
    }
  }

  Future<({Uint8List bytes, String? robots})> _get(String address) async {
    final request = await _client
        .getUrl(Uri.parse(address))
        .timeout(const Duration(seconds: 30));
    _auth(request);
    final response = await request.close().timeout(const Duration(seconds: 60));
    final bytes = await _read(response);
    if (response.statusCode != 200) {
      throw HttpException('GET ${response.statusCode}');
    }
    return (bytes: bytes, robots: response.headers[_robotsTag]?.join(','));
  }

  Future<Uint8List> _read(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 60))) {
      builder.add(chunk);
      if (builder.length > _maxPhotoBytes) {
        throw const HttpException('más de 25 MB');
      }
    }
    return builder.takeBytes();
  }

  Future<Uint8List> download(String photo) async {
    final request = await _client
        .getUrl(Uri.parse(photo))
        .timeout(const Duration(seconds: 30));
    final response = await request.close().timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('GET ${response.statusCode}');
    }
    return _read(response);
  }

  Future<void> upload(String path, Uint8List bytes) =>
      _store('$_bucket/$path', bytes, const {
        'content-type': 'image/webp',
        'cache-control': 'max-age=31536000',
      });

  /// Everything the job stores may be shown by Google.
  Future<void> _store(
    String path,
    Uint8List bytes,
    Map<String, String> headers,
  ) async {
    final request = await _client.postUrl(
      Uri.parse('$url/storage/v1/object/$path'),
    );
    _auth(request);
    headers.forEach(request.headers.set);
    request.headers
      ..set(_robotsTag, 'all')
      ..set('x-upsert', 'true');
    request
      ..contentLength = bytes.length
      ..add(bytes);
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw WriteFailed('subir $path → ${response.statusCode}: $text');
    }
  }

  Future<void> upsert(String table, Map<String, Object?> row) async {
    final request = await _client.postUrl(
      Uri.parse('$url/rest/v1/$table?on_conflict=tenant_id,source_url'),
    );
    _auth(request);
    request.headers
      ..set('content-type', 'application/json')
      ..set('prefer', 'resolution=merge-duplicates,return=minimal');
    request.write(jsonEncode(row));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode >= 300) {
      throw WriteFailed('guardar $table → ${response.statusCode}: $text');
    }
  }
}
