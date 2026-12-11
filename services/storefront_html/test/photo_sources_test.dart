import 'package:test/test.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_storefront_html/src/photo_sources.dart';

/// A photo of the site brings the copy its place needs (2026-12-10): the
/// home showed at 220 px an Instagram photo of 364 KB.
void main() {
  group('how wide a photo is drawn', () {
    String sizes(
      List<PhotoPlace> places, {
      double shape = 1,
      bool contain = false,
    }) => photoSizes(places, shape: shape, contain: contain);

    test('a place of its own size, per layout', () {
      expect(
        sizes(shape: 9 / 16, const [
          PhotoPlace.pixels(220, height: 391, upTo: 599),
          PhotoPlace.pixels(349, height: 620),
        ]),
        '(max-width: 599px) 220px, 349px',
      );
    });

    test('one it covers: a wide photo in a tall place is drawn wider', () {
      expect(
        sizes(const [PhotoPlace.pixels(349, height: 620)]),
        '620px',
        reason: 'a square photo is as wide as the place is tall',
      );
    });

    test('one it fits in: a tall photo is drawn narrower', () {
      expect(
        sizes(shape: 0.5, contain: true, const [
          PhotoPlace.pixels(300, height: 200),
        ]),
        '100px',
      );
    });

    test('a share of the window, and as tall as a band', () {
      // 640 tall and 3:2: 960 px wide by its height; a window wider than
      // that stretches it.
      expect(
        sizes(shape: 1.5, const [PhotoPlace.window(1, height: 640)]),
        '(min-width: 960px) 100vw, 960px',
      );
      expect(
        sizes(shape: 1.5, const [
          PhotoPlace.window(1, height: 300, upTo: 599),
          PhotoPlace.window(0.5, height: 380),
        ]),
        '(min-width: 450px) and (max-width: 599px) 100vw, '
        '(max-width: 599px) 450px, '
        '(min-width: 1140px) 50vw, 570px',
      );
      // By its height it is wider than any window of that layout.
      expect(
        sizes(shape: 3, const [
          PhotoPlace.window(1, height: 300, upTo: 599),
          PhotoPlace.pixels(400),
        ]),
        '(max-width: 599px) 900px, 400px',
      );
    });

    test('a share of the window it fits in', () {
      expect(
        sizes(contain: true, const [
          PhotoPlace.window(1, height: 154, upTo: 599),
          PhotoPlace.window(0.5, height: 234),
        ]),
        '(max-width: 154px) 100vw, (max-width: 599px) 154px, '
        '(max-width: 468px) 50vw, 234px',
      );
    });

    test('a composition that grows with the window', () {
      expect(
        sizes(const [PhotoPlace.window(0.25, tall: 0.4)]),
        '40vw',
        reason: 'it covers its height too',
      );
      expect(
        sizes(contain: true, const [PhotoPlace.window(0.25, tall: 0.4)]),
        '25vw',
      );
    });
  });

  group('what an image takes', () {
    const photo = 'https://cdn.example/foto.jpg';
    final copies = PublicImageThumbnail.byUrl([
      {
        'source_url': photo,
        'source_width': 720,
        'source_height': 1280,
        'variants': [
          {
            'width': 400,
            'height': 711,
            'url': 'https://cdn.example/t-400.webp',
          },
        ],
      },
    ]);
    const places = [PhotoPlace.pixels(349, height: 620)];

    test('its copies and the size it is drawn at', () {
      expect(photoSources(copies, photo, places), {
        'srcset': 'https://cdn.example/t-400.webp 400w, $photo 720w',
        'sizes': '349px',
      });
    });

    test('for a slide that waits, what the script will bring', () {
      expect(photoSources(copies, photo, places, deferred: true).keys, [
        'data-srcset',
        'sizes',
      ]);
    });

    test('nothing while it has no copies', () {
      expect(photoSources(copies, 'https://cdn.example/otra.jpg', places), {});
    });
  });
}
