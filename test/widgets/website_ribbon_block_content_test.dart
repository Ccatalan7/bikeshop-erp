import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/widgets/website_ribbon_block_content.dart';

// The gallery's ribbon on the Flutter canvas (2026-12-02): the same layouts
// as the HTML storefront (`website_ribbon.dart`), the photos as tall as the
// block beside the text and, on the phone, under one line.
const _primary = Color(0xFF123F68);
const _accent = Color(0xFFFF6F00);
const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

final _now = DateTime.utc(2026, 12, 2, 15);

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
  'layout': 'ribbon',
  'source': 'instagram',
};

Future<void> _pump(WidgetTester tester, double width, {int photos = 10}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 2400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WebsiteRibbonBlockContent(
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
  testWidgets('a desktop: the text, and photos as tall as the block',
      (tester) async {
    await _pump(tester, 1440);
    final root = tester.getRect(find.byKey(WebsiteRibbonBlockContent.rootKey));
    expect(root.height, 620);
    final first = tester.getRect(
      find.byKey(WebsiteRibbonBlockContent.cardKey(0)),
    );
    expect(first.top, root.top);
    expect(first.height, 620);
    expect(first.width, closeTo(348.75, 0.01));
    // The text's side: as wide as its words, its margins at each side.
    expect(first.left, 484);
    expect(find.text('DESDE EL TALLER'), findsOneWidget);
    expect(find.text('Síguenos en Instagram'), findsOneWidget);
    // The first photo is the newest publication, its date inside it.
    final date = tester.getRect(find.text('HACE 2 DÍAS'));
    expect(first.contains(date.center), isTrue);
    expect(date.bottom, lessThan(first.bottom));
  });

  testWidgets('a phone: one line over the photos, the title for readers',
      (tester) async {
    await _pump(tester, 390);
    final root = tester.getRect(find.byKey(WebsiteRibbonBlockContent.rootKey));
    final first = tester.getRect(
      find.byKey(WebsiteRibbonBlockContent.cardKey(0)),
    );
    expect(root.height, closeTo(68 + 391, 0.01));
    expect(first.bottom, root.bottom);
    expect(first.left, 16);
    expect(find.text('INSTAGRAM · @VINA.BIKE'), findsOneWidget);
    expect(find.text('DESDE EL TALLER'), findsNothing);
    expect(find.bySemanticsLabel('Síguenos en Instagram'), findsOneWidget);
    expect(find.bySemanticsLabel('Pausar las fotos'), findsOneWidget);
    expect(find.bySemanticsLabel('Desde el taller'), findsOneWidget);
  });

  testWidgets('a few photos stay still: no pause', (tester) async {
    await _pump(tester, 390, photos: 3);
    expect(find.bySemanticsLabel('Pausar las fotos'), findsNothing);
  });
}
