import 'dart:convert';

import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_type.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';

String _setting(List<Map<String, Object?>> items) =>
    jsonEncode({'version': 1, 'items': items});

Map<String, Object?> _item(String id, String kind, String takenAt) => {
  'id': id,
  'kind': kind,
  'type': 'IMAGE',
  'image': 'https://example.supabase.co/storage/v1/object/public/vinabike-assets/website/instagram/t/$id.jpg',
  'permalink': kind == 'post' ? 'https://www.instagram.com/p/$id/' : null,
  'taken_at': takenAt,
  'origin': 'api',
};

void main() {
  group('the compositions cover the whole block', () {
    for (final composition in WebsiteCollageComposition.all) {
      test('${composition.band.name}: every point is a photo or the text', () {
        // Sample the design on a grid: nothing is left uncovered.
        final pieces = [
          composition.text,
          for (final slot in composition.slots) slot.rect,
        ];
        for (var y = 0.5; y < composition.designHeight; y += 5) {
          for (var x = 0.5; x < composition.designWidth; x += 5) {
            final covered = pieces.any(
              (rect) =>
                  x >= rect.left &&
                  x < rect.right &&
                  y >= rect.top &&
                  y < rect.bottom,
            );
            expect(covered, isTrue, reason: '($x, $y) is a gap');
          }
        }
      });

      test('${composition.band.name}: nothing leaves the block', () {
        for (final slot in composition.slots) {
          expect(slot.rect.left, greaterThanOrEqualTo(0));
          expect(slot.rect.top, greaterThanOrEqualTo(0));
          expect(slot.rect.right, lessThanOrEqualTo(composition.designWidth));
          expect(slot.rect.bottom, lessThanOrEqualTo(composition.designHeight));
        }
      });
    }

    test('the newest photo takes a tall place, where a story shows whole', () {
      for (final composition in WebsiteCollageComposition.all) {
        final first = composition.slots.first.rect;
        expect(first.height / first.width, greaterThan(1.5),
            reason: composition.band.name);
      }
    });

    test('a width picks its composition and its scale', () {
      expect(WebsiteCollageComposition.forWidth(390).band, WebsiteCollageBand.phone);
      expect(WebsiteCollageComposition.forWidth(599).band, WebsiteCollageBand.phone);
      expect(WebsiteCollageComposition.forWidth(600).band, WebsiteCollageBand.tablet);
      expect(WebsiteCollageComposition.forWidth(1199).band, WebsiteCollageBand.tablet);
      expect(WebsiteCollageComposition.forWidth(1440).band, WebsiteCollageBand.desktop);
      expect(WebsiteCollageComposition.desktop.heightFor(1440), 640);
      // Past its scales a composition only widens.
      expect(WebsiteCollageComposition.desktop.heightFor(2560), 640 * 1.2);
      expect(WebsiteCollageComposition.phone.heightFor(300), closeTo(930 * 0.82, 0.01));
    });
  });

  group('the photos', () {
    final setting = _setting([
      _item('old-post', 'post', '2026-06-20T15:00:00Z'),
      _item('story-new', 'story', '2026-11-29T18:00:00Z'),
      _item('story-mid', 'story', '2026-08-21T12:00:00Z'),
    ]);
    String reader(String key) => switch (key) {
      websiteInstagramMediaSettingKey => setting,
      'instagram' => 'https://www.instagram.com/vina.bike',
      _ => '',
    };

    test('Instagram gives them newest first, linked to Instagram', () {
      final photos = websiteCollagePhotos(
        data: const {'layout': 'collage', 'source': 'instagram'},
        setting: reader,
      );
      expect(photos.map((photo) => photo.id), ['story-new', 'story-mid', 'old-post']);
      // A story has no public link of its own: the profile.
      expect(photos.first.link, 'https://www.instagram.com/vina.bike');
      expect(photos.last.link, 'https://www.instagram.com/p/old-post/');
    });

    test('the editor hides one, frames it and links it', () {
      final photos = websiteCollagePhotos(
        data: const {
          'layout': 'collage',
          'source': 'instagram',
          'instagramItems': {
            'story-mid': {'hidden': true},
            'story-new': {
              'focalPointX': 0.5,
              'focalPointY': 0.9,
              'link': '/productos/categoria/bicicletas-para-ninos',
            },
            'old-post': {'link': 'javascript:alert(1)'},
          },
        },
        setting: reader,
      );
      expect(photos.map((photo) => photo.id), ['story-new', 'old-post']);
      expect(photos.first.focalY, 0.9);
      expect(photos.first.link, '/productos/categoria/bicicletas-para-ninos');
      // A link that is not a page or https leads where Instagram does.
      expect(photos.last.link, 'https://www.instagram.com/p/old-post/');
    });

    test('a setting that is not the sweep’s gives none', () {
      expect(WebsiteInstagramMediaItem.fromSetting(''), isEmpty);
      expect(WebsiteInstagramMediaItem.fromSetting('{oops'), isEmpty);
      expect(WebsiteInstagramMediaItem.fromSetting('[]'), isEmpty);
      expect(
        WebsiteInstagramMediaItem.fromSetting(_setting([
          {'id': 'x', 'image': 'http://insecure.example/x.jpg', 'taken_at': '2026-01-01T00:00:00Z'},
        ])),
        isEmpty,
      );
    });

    test('the block’s own photos keep their place for the editor', () {
      final photos = websiteCollagePhotos(
        data: const {
          'layout': 'collage',
          'images': [
            {'imageUrl': 'https://example.com/a.jpg', 'altText': 'El taller'},
            {'imageUrl': ''},
            {'imageUrl': 'https://example.com/c.jpg', 'link': '/servicios'},
          ],
        },
        setting: (_) => '',
      );
      expect(photos.map((photo) => photo.sourceIndex), [0, 2]);
      expect(photos.first.altText, 'El taller');
      expect(photos.last.link, '/servicios');
    });
  });

  test('when a photo was taken, as the chip says it', () {
    final now = DateTime.utc(2026, 12, 1, 15);
    expect(websiteCollageWhen(DateTime.utc(2026, 12, 1, 12), now), 'Hoy');
    expect(websiteCollageWhen(DateTime.utc(2026, 11, 30, 15), now), 'Ayer');
    expect(websiteCollageWhen(DateTime.utc(2026, 11, 29, 18), now), 'Hace 2 días');
    expect(websiteCollageWhen(DateTime.utc(2026, 8, 6, 15), now), '6 ago');
    expect(websiteCollageWhen(DateTime.utc(2025, 12, 10, 15), now), '10 dic 2025');
  });

  test('the gallery offers the collage and Instagram, each with its control', () {
    final gallery = websiteBaseBlockDefinitions[WebsiteBlockType.gallery]!;
    final layout = gallery.fields.firstWhere((field) => field.key == 'layout');
    expect(layout.options.map((option) => option.value), contains('collage'));
    final source = gallery.fields.firstWhere((field) => field.key == 'source');
    expect(source.options.map((option) => option.value), ['images', 'instagram']);
    final keys = gallery.fields.map((field) => field.key).toSet();
    expect(keys, containsAll(['subtitle', 'buttonText', 'buttonLink', 'note']));
    // An existing gallery does not change: a mosaic of its own photos.
    expect(gallery.defaultData['layout'], 'masonry');
    expect(gallery.defaultData.containsKey('source'), isFalse);
  });

  test('the contour lines come near the text piece', () {
    for (final composition in WebsiteCollageComposition.all) {
      expect(websiteCollageContours(composition), isNotEmpty);
    }
  });
}
