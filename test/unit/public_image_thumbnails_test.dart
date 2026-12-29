import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';

import '../../scripts/generate_public_image_thumbnails.dart' as job;
import '../support/fading_webp.dart';

const _tenant = '5443b130-cc28-45af-a420-cd500b288890';

void main() {
  group('the photos the job copies', () {
    test(
        'are the card photo as the listing sees it and the gallery as the '
        'page does', () {
      final photos = job.publicProductPhotos([
        {
          'id': 'a',
          'image_url': 'https://cdn.example/a.jpg',
          'image_urls': ['https://cdn.example/a-2.jpg'],
          'website_image_url': 'https://cdn.example/a-web.jpg',
        },
        {
          'id': 'b',
          'image_urls': [
            'https://cdn.example/b.jpg',
            'https://cdn.example/b-2.jpg'
          ],
        },
        {'id': 'c'},
      ]);
      expect(photos, {
        'https://cdn.example/a.jpg',
        'https://cdn.example/a-web.jpg',
        'https://cdn.example/a-2.jpg',
        'https://cdn.example/b.jpg',
        'https://cdn.example/b-2.jpg',
      });
    });

    test('a replaced photo gets copies with new names', () {
      String path(String signature) => job.publicThumbnailPath(
            tenantId: _tenant,
            sourceUrl: 'https://cdn.example/a.jpg',
            signature: signature,
            width: 400,
          );
      expect(path('"v1"'), startsWith('public/thumbs/$_tenant/'));
      expect(path('"v1"'), endsWith('-400.webp'));
      expect(path('"v1"'), path('"v1"'));
      expect(path('"v1"'), isNot(path('"v2"')));
    });
  });

  group('the photos of the site', () {
    test('are every one its content names, in any field or device', () {
      expect(
        publicSitePhotos([
          {
            'settings': {
              'store_name': 'Vinabike',
              // A setting keeps JSON inside its text.
              'instagram_media_v1':
                  '{"items":[{"image":"https://cdn.example/ig/1.jpg"}]}',
              'theme': '{no es json, pero nombra https://cdn.example/x.jpg}',
            },
          },
          [
            {
              'website_blocks': [
                {
                  'block_data': {
                    'imageUrl': ' https://cdn.example/hero.WEBP ',
                    'videoUrl': 'https://cdn.example/video.mp4',
                    'link': 'https://vinabike.cl/productos',
                    'content': 'Mire https://cdn.example/en-un-texto.jpg aquí',
                    'responsive': {
                      'mobile': {'imageUrl': 'https://cdn.example/m.png?v=2'},
                    },
                    'logo': 'assets/images/logo.webp',
                  },
                },
              ],
            },
          ],
        ]),
        {
          'https://cdn.example/ig/1.jpg',
          'https://cdn.example/hero.WEBP',
          'https://cdn.example/m.png?v=2',
        },
      );
    });
  });

  group('making the copies', () {
    // The job writes a WebP with `cwebp` and looks at it with `dwebp`; here,
    // what Dart can write, and nobody looks.
    Uint8List light(img.Image copy) => img.encodeJpg(copy, quality: 60);
    Uint8List? unseen(Uint8List bytes) => null;

    img.Image noise(int width, int height) {
      final photo = img.Image(width: width, height: height);
      var seed = 7;
      for (final pixel in photo) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        pixel.setRgb(seed >> 8 & 255, seed >> 13 & 255, seed >> 3 & 255);
      }
      return photo;
    }

    test('narrower than the photo, and as wide as it, keeping its shape', () {
      final bytes = img.encodeJpg(noise(1000, 500), quality: 100);
      final made = job.makePublicThumbnails(
        bytes,
        publicImageThumbnailWidths,
        encode: light,
        lookOf: unseen,
      )!;
      expect((made.width, made.height), (1000, 500));
      expect(made.copies.map((copy) => (copy.width, copy.height)), [
        (400, 200),
        (600, 300),
        (800, 400),
        (1000, 500),
      ]);
      for (final copy in made.copies) {
        expect(copy.bytes.length, lessThan(bytes.length));
      }
    });

    test('never as wide as a photo no screen shows whole', () {
      final made = job.makePublicThumbnails(
        img.encodeJpg(noise(1000, 200), quality: 100),
        const [200, 600],
        encode: light,
        lookOf: unseen,
      )!;
      expect(made.copies.map((copy) => copy.width), [200, 600]);
    });

    test('none that weighs about as much as the photo', () {
      final bytes = img.encodeJpg(noise(1000, 500), quality: 10);
      final made = job.makePublicThumbnails(
        bytes,
        publicImageThumbnailWidths,
        encode: light,
        lookOf: unseen,
      )!;
      expect(made.copies.map((copy) => copy.width), isNot(contains(1000)));
    });

    test('none of a picture that moves', () {
      final moving = noise(900, 300)..addFrame(noise(900, 300));
      final made = job.makePublicThumbnails(
        img.encodeGif(moving),
        publicImageThumbnailWidths,
        encode: light,
        lookOf: unseen,
      )!;
      expect(made.copies, isEmpty);
    });

    test('a copy that does not look like its photo is refused', () {
      final bytes = img.encodeJpg(noise(1000, 500), quality: 100);
      Uint8List plain(int gray, int alpha) => Uint8List.fromList([
            for (var i = 0; i < 32 * 32; i++) ...[gray, gray, gray, alpha],
          ]);
      job.PublicThumbnails? make(Uint8List copy) => job.makePublicThumbnails(
            bytes,
            const [400],
            encode: light,
            lookOf: (seen) => seen.length == bytes.length ? plain(0, 0) : copy,
          );
      // Black where the photo is transparent: the broken bicycle.
      expect(() => make(plain(0, 160)), throwsStateError);
      // The color under what is transparent shows nowhere.
      expect(make(plain(255, 0))!.copies, hasLength(1));
      // A little lighter, as any copy is.
      expect(make(plain(120, 4))!.copies, hasLength(1));
    });

    test('a wrong transparency shows on a light ground or on a dark one', () {
      Uint8List point(int gray, int alpha) =>
          Uint8List.fromList([gray, gray, gray, alpha]);
      expect(job.photoDistance(point(20, 255), point(20, 0)), greaterThan(200));
      expect(
        job.photoDistance(point(236, 255), point(236, 0)),
        greaterThan(200),
      );
      expect(job.photoDistance(point(90, 70), point(90, 70)), 0);
    });

    final tools = ['cwebp', 'dwebp'].every((program) {
      try {
        return Process.runSync(program, ['-version']).exitCode == 0;
      } on ProcessException {
        return false;
      }
    });

    test('a WebP is read as the browser does, and the check would tell', () {
      img.Image? read;
      final made = job.makePublicThumbnails(
        fadingWebp,
        const [40],
        encode: (copy) {
          read = copy;
          return Uint8List(0);
        },
        lookOf: unseen,
      )!;
      expect((made.width, made.height), (40, 40));
      expect(worstOfFading(read!), lessThanOrEqualTo(14));

      final look = job.photoLook(fadingWebp)!;
      Uint8List copyOf(img.Image photo) =>
          job.photoLook(job.encodeWebp(photo))!;
      expect(job.photoDistance(look, copyOf(read!)), lessThan(4));
      expect(
        job.photoDistance(look, copyOf(img.decodeImage(fadingWebp)!)),
        greaterThan(10),
        reason: 'what `image` reads from it must never be published',
      );
    }, skip: tools ? false : 'cwebp and dwebp are not here');

    test('what is not an image is reported, not copied', () {
      expect(
        job.makePublicThumbnails(
          img.encodePng(img.Image(width: 1, height: 1)).sublist(0, 8),
          [400],
        ),
        isNull,
      );
    });
  });

  group('a photo of ours that Google is asked not to show', () {
    late _Storage storage;
    late job.PhotoStorage api;
    late String photo;

    setUp(() async {
      storage = await _Storage.open();
      api = job.PhotoStorage(storage.url, 'llave');
      photo = '${storage.url}/storage/v1/object/public/$_path';
    });
    tearDown(() async {
      api.close();
      await storage.close();
    });

    test('is told by its header', () {
      expect(job.hidesFromGoogle('none'), isTrue);
      expect(job.hidesFromGoogle('noindex, nofollow'), isTrue);
      expect(job.hidesFromGoogle('googlebot-image: noindex'), isTrue);
      expect(job.hidesFromGoogle('all'), isFalse);
      expect(job.hidesFromGoogle(null), isFalse);
    });

    test('is stored again as it was, and open', () async {
      final before = await api.signature(photo);
      expect(before.hidden, isTrue);

      await api.showInGoogle(photo);

      expect(storage.stored, hasLength(1));
      final (:path, :headers, :bytes) = storage.stored.single;
      expect(path, '/storage/v1/object/$_path');
      expect(bytes, storage.bytes);
      expect(headers['x-upsert'], 'true');
      expect(headers['x-robots-tag'], 'all');
      expect(headers['content-type'], 'image/jpeg');
      expect(headers['cache-control'], 'max-age=3600');
      expect(
        jsonDecode(utf8.decode(base64Decode(headers['x-metadata']!))),
        {'original_file_name': 'Año nuevo.jpg'},
      );

      final after = await api.signature(photo);
      expect(after.hidden, isFalse);
      // Its copies are still those of this photo.
      expect(after.value, before.value);
    });

    test('is left alone when only the network in front says so', () async {
      storage.robots = 'all';
      expect((await api.signature(photo)).hidden, isTrue);
      await api.showInGoogle(photo);
      expect(storage.stored, isEmpty);
      expect((await api.signature(photo)).hidden, isFalse);
    });

    test('is never written with bytes that are not the stored ones', () async {
      storage.served = Uint8List.fromList([9, 9, 9]);
      await expectLater(api.showInGoogle(photo), throwsStateError);
      expect(storage.stored, isEmpty);
    });

    test('a new copy is stored open', () async {
      await api.upload('public/thumbs/a-400.webp', Uint8List.fromList([1]));
      final (:path, :headers, bytes: _) = storage.stored.single;
      expect(
          path, '/storage/v1/object/vinabike-assets/public/thumbs/a-400.webp');
      expect(headers['x-robots-tag'], 'all');
      expect(headers['content-type'], 'image/webp');
      expect(headers['cache-control'], 'max-age=31536000');
    });

    test('one kept elsewhere is only asked what it is', () async {
      final other = await _Storage.open();
      addTearDown(other.close);
      final signature =
          await api.signature('${other.url}/storage/v1/object/public/$_path');
      expect(signature.hidden, isFalse);
      expect(other.asked, ['HEAD']);
    });
  });

  group('the record the storefront reads', () {
    test('offers the copies, then the photo at its own width', () {
      final thumbnail = PublicImageThumbnail.fromRow({
        'source_url': 'https://cdn.example/a b,c.jpg',
        'source_width': 1200,
        'source_height': 900,
        'variants': [
          {'width': 800, 'height': 600, 'url': 'https://cdn.example/t-800.jpg'},
          {'width': 400, 'height': 300, 'url': 'https://cdn.example/t-400.jpg'},
          // Not narrower than the photo: never offered.
          {
            'width': 1600,
            'height': 1200,
            'url': 'https://cdn.example/t-1600.jpg'
          },
        ],
      })!;
      expect(thumbnail.smallestUrl, 'https://cdn.example/t-400.jpg');
      expect(
        thumbnail.srcset,
        'https://cdn.example/t-400.jpg 400w, https://cdn.example/t-800.jpg 800w, '
        'https://cdn.example/a%20b%2Cc.jpg 1200w',
      );
    });

    test('leaves the photo out when a copy does for it', () {
      PublicImageThumbnail of(int width, List<int> copies) =>
          PublicImageThumbnail.fromRow({
            'source_url': 'https://cdn.example/a.jpg',
            'source_width': width,
            'source_height': width,
            'variants': PublicImageThumbnail.variantsJson([
              for (final copy in copies)
                (
                  width: copy,
                  height: copy,
                  url: 'https://cdn.example/$copy.jpg'
                ),
            ]),
          })!;
      // As wide as it: the same photo, lighter.
      expect(
        of(720, [400, 720]).srcset,
        'https://cdn.example/400.jpg 400w, https://cdn.example/720.jpg 720w',
      );
      // Wider than any screen needs, of several MB.
      expect(of(4000, [400, 2000]).srcset, isNot(contains('4000w')));
      expect(of(1800, [400, 1600]).srcset, contains('a.jpg 1800w'));
      // A slide made for a 1.440 px window at twice the density.
      expect(of(2880, [400, 2000]).srcset, contains('a.jpg 2880w'));
    });

    test('says whether its copies look the same on any ground', () {
      PublicImageThumbnail row(List<String> copies) =>
          PublicImageThumbnail.fromRow({
            'source_url': 'https://cdn.example/a.png',
            'source_width': 900,
            'source_height': 900,
            'variants': [
              for (final copy in copies)
                {
                  'width': 400,
                  'height': 400,
                  'url': 'https://cdn.example/$copy'
                },
            ],
          })!;
      expect(row(['t.webp', 't2.webp']).faithful, isTrue);
      expect(
        row(['t.jpg']).faithful,
        isFalse,
        reason: 'a JPEG put what was transparent on white',
      );
      expect(row([]).faithful, isFalse);
    });

    test('a broken row is skipped', () {
      expect(PublicImageThumbnail.fromRow({'source_url': 'x'}), isNull);
      expect(
        PublicImageThumbnail.byUrl([
          null,
          {
            'source_url': 'https://cdn.example/a.jpg',
            'source_width': 300,
            'source_height': 300
          },
        ]).keys,
        ['https://cdn.example/a.jpg'],
      );
    });
  });
}

/// As a photo's address names it.
const _path = 'vinabike-assets/website-images/Foto%20del%20local.jpeg';

/// Our storage with one photo in it, answering as the real one does.
class _Storage {
  _Storage._(this._server) {
    _server.listen(_answer);
  }

  static Future<_Storage> open() async =>
      _Storage._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final Uint8List bytes =
      Uint8List.fromList(List.generate(900, (i) => i % 251));

  /// What the storage says of the photo, what the network in front repeats
  /// until it is told to ask again, and the bytes it gives.
  String robots = 'none';
  String repeated = 'none';
  Uint8List? served;

  final List<String> asked = [];
  final List<({String path, Map<String, String> headers, Uint8List bytes})>
      stored = [];

  String get url => 'http://${_server.address.host}:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    const objects = '/storage/v1/object/';
    final path = request.uri.path;
    final response = request.response;
    asked.add(request.method);
    if (request.method == 'POST') {
      final body = BytesBuilder();
      await request.forEach(body.add);
      final headers = <String, String>{};
      request.headers.forEach((name, all) => headers[name] = all.join(','));
      stored.add((path: path, headers: headers, bytes: body.takeBytes()));
      robots = headers['x-robots-tag'] ?? 'none';
      response.write('{}');
    } else if (request.method == 'DELETE') {
      expect(path, '/storage/v1/cdn/$_path');
      repeated = robots;
      response.write('{"message":"success"}');
    } else if (path == '${objects}info/$_path') {
      response.write(
        jsonEncode({
          'version': 'v1',
          'content_type': 'image/jpeg',
          'cache_control': 'max-age=3600',
          'etag': '"${md5.convert(bytes)}"',
          'metadata': {'original_file_name': 'Año nuevo.jpg'},
        }),
      );
    } else {
      final open = path == '${objects}public/$_path';
      expect(open || path == '${objects}authenticated/$_path', isTrue);
      final body = open ? bytes : served ?? bytes;
      final first = request.headers.value('range') == 'bytes=0-0';
      response.headers
        ..set('content-type', 'image/jpeg')
        ..set('etag', '"${md5.convert(bytes)}"')
        ..set(
          'x-robots-tag',
          request.method == 'HEAD'
              ? 'none'
              : open
                  ? repeated
                  : robots,
        );
      if (first) {
        response
          ..statusCode = 206
          ..headers.set('content-range', 'bytes 0-0/${body.length}');
      }
      if (request.method != 'HEAD') {
        response.add(first ? body.sublist(0, 1) : body);
      }
    }
    await response.close();
  }
}
