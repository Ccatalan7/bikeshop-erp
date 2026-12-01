import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/widgets/website_collage_block_content.dart';

// The gallery's collage on the Flutter canvas (2026-12-01): the same
// compositions as the HTML storefront (`website_collage.dart`), covering the
// whole block at every width with the newest photos first.
const _primary = Color(0xFF123F68);
const _accent = Color(0xFFFF6F00);
const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

final _now = DateTime.utc(2026, 12, 1, 15);

String _media(int count) => jsonEncode({
      'version': 1,
      'items': [
        for (var index = 0; index < count; index++)
          {
            'id': 'ig-$index',
            'kind': index.isEven ? 'story' : 'post',
            'type': 'IMAGE',
            'image': 'https://example.invalid/ig-$index.jpg',
            'taken_at':
                _now.subtract(Duration(days: index * 2)).toIso8601String(),
            'origin': 'api',
          },
      ],
    });

String Function(String) _settings(int count) => (key) => switch (key) {
      'instagram_media_v1' => _media(count),
      'instagram' => 'https://www.instagram.com/vina.bike',
      _ => '',
    };

const _data = {
  'eyebrow': 'Instagram · @vina.bike',
  'title': 'Desde el taller',
  'subtitle': 'Lo último de nuestras historias y publicaciones.',
  'buttonText': 'Síguenos en Instagram',
  'note': 'Se actualiza solo con cada historia y publicación.',
  'layout': 'collage',
  'source': 'instagram',
  'instagramItems': {
    'ig-1': {'hidden': true},
  },
};

Future<void> _pump(WidgetTester tester, double width, {int photos = 14}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 2400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WebsiteCollageBlockContent(
            data: _data,
            primaryColor: _primary,
            accentColor: _accent,
            setting: _settings(photos),
            imageProviderBuilder: (_) => MemoryImage(base64Decode(_pixel)),
            now: _now,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a desktop shows twelve photos edge to edge, the text on them',
      (tester) async {
    await _pump(tester, 1440);
    expect(
      tester.getSize(find.byKey(WebsiteCollageBlockContent.rootKey)),
      const Size(1440, 640),
    );
    // The newest takes the tall place at the center (560, 0, 300 × 533).
    expect(
      tester.getRect(find.byKey(WebsiteCollageBlockContent.tileKey(0))),
      const Rect.fromLTWH(560, 0, 300, 533),
    );
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(11)), findsOneWidget);
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(12)), findsNothing);
    expect(
      tester.getRect(find.byKey(WebsiteCollageBlockContent.textKey)),
      const Rect.fromLTWH(120, 120, 440, 400),
    );
    expect(find.byKey(WebsiteCollageBlockContent.badgeKey), findsOneWidget);
    expect(find.text('DESDE EL TALLER'), findsOneWidget);
    expect(find.text('Síguenos en Instagram'), findsOneWidget);
    // The newest is from today: its chip says so.
    expect(find.text('HOY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet and a phone keep the block covered and the words in',
      (tester) async {
    await _pump(tester, 768);
    expect(
      tester.getSize(find.byKey(WebsiteCollageBlockContent.rootKey)),
      const Size(768, 900),
    );
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(8)), findsOneWidget);
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(9)), findsNothing);
    expect(tester.takeException(), isNull);

    await _pump(tester, 390);
    expect(
      tester.getSize(find.byKey(WebsiteCollageBlockContent.rootKey)),
      const Size(390, 680),
    );
    // The two newest real photos as bookends, whole; the text under them.
    expect(
      tester.getRect(find.byKey(WebsiteCollageBlockContent.tileKey(0))),
      const Rect.fromLTWH(0, 0, 144, 256),
    );
    expect(
      tester.getRect(find.byKey(WebsiteCollageBlockContent.tileKey(1))),
      const Rect.fromLTWH(246, 0, 144, 256),
    );
    expect(
      tester.getRect(find.byKey(WebsiteCollageBlockContent.textKey)),
      const Rect.fromLTWH(0, 256, 390, 296),
    );
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(5)), findsOneWidget);
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(6)), findsNothing);
    // The phone has no badge, as in the canvas.
    expect(find.byKey(WebsiteCollageBlockContent.badgeKey), findsNothing);
    expect(tester.takeException(), isNull);

    await _pump(tester, 360);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with few photos the rest of the block is the collage ground',
      (tester) async {
    await _pump(tester, 1440, photos: 3);
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(1)), findsOneWidget);
    expect(find.byKey(WebsiteCollageBlockContent.tileKey(2)), findsNothing);
    expect(
      tester.getSize(find.byKey(WebsiteCollageBlockContent.rootKey)),
      const Size(1440, 640),
    );
    expect(tester.takeException(), isNull);
  });
}
