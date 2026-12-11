import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/widgets/website_page_image_field.dart';

Widget _host(WebsitePageImageField field) => MaterialApp(
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: field),
      ),
    );

void main() {
  testWidgets('a page without a photo offers to choose one, nothing to remove',
      (tester) async {
    var picks = 0;
    await tester.pumpWidget(
      _host(
        WebsitePageImageField(
          url: '',
          isGuide: true,
          onPick: () => picks++,
          onClear: () => fail('nothing to remove'),
        ),
      ),
    );

    // A guide's photo also shows in /guias.
    expect(find.text('Foto · Guías y enlaces'), findsOneWidget);
    expect(find.text('Quitar'), findsNothing);
    await tester.tap(find.text('Elegir foto'));
    expect(picks, 1);
  });

  testWidgets('a page with a photo can change it or remove it', (tester) async {
    var picks = 0;
    var clears = 0;
    await tester.pumpWidget(
      _host(
        WebsitePageImageField(
          url: 'https://cdn.example/caliper.png',
          isGuide: false,
          onPick: () => picks++,
          onClear: () => clears++,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Foto · Enlaces compartidos'), findsOneWidget);
    await tester.tap(find.text('Cambiar'));
    await tester.tap(find.text('Quitar'));
    expect((picks, clears), (1, 1));
  });

  testWidgets('while the page saves, its photo does not change',
      (tester) async {
    await tester.pumpWidget(
      _host(
        const WebsitePageImageField(
          url: 'https://cdn.example/caliper.png',
          isGuide: true,
          onPick: null,
          onClear: null,
        ),
      ),
    );
    await tester.pump();

    for (final name in ['Cambiar', 'Quitar']) {
      expect(
        tester
            .widget<TextButton>(
              find.ancestor(
                of: find.text(name),
                matching: find.byType(TextButton),
              ),
            )
            .enabled,
        isFalse,
      );
    }
  });
}
