import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/services/website_site_measure_binding.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';

class _Service extends WebsiteService {
  _Service()
      : super(
          supabase: SupabaseClient(
            'http://localhost:54321',
            'test-anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
          tenantService: TenantService.testing(
            currentUserId: () => null,
            profileLookup: (_) async => const <Map<String, dynamic>>[],
          ),
        );

  @override
  Future<void> loadSettings() async {}
}

Future<WebsiteEditModeProvider> _open(
  WidgetTester tester, {
  required String part,
  Map<String, dynamic> saved = const <String, dynamic>{},
}) async {
  final provider = WebsiteEditModeProvider()
    ..enterEditMode(const <Map<String, dynamic>>[], saved)
    ..selectBlock(part);
  final service = _Service();
  addTearDown(provider.dispose);
  addTearDown(service.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<WebsiteEditModeProvider>.value(value: provider),
        ChangeNotifierProvider<WebsiteService>.value(value: service),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 430,
              height: 850,
              child: WebsiteEditorPanel(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

Finder _slider(String key) => find.descendant(
      of: find.byKey(ValueKey<String>('website-site-measure-$key')),
      matching: find.byType(Slider),
    );

void main() {
  testWidgets(
      'the header\'s sizes are sliders, and only what is moved is '
      'written', (tester) async {
    final editor = await _open(tester, part: 'header');
    expect(find.text('MEDIDAS'), findsOneWidget);
    expect(editor.pendingHeaderSettings, isEmpty,
        reason: 'opening the panel changes nothing');
    expect(tester.widget<Slider>(_slider('header_height')).value, 56);

    await tester.drag(_slider('header_height'), const Offset(60, 0));
    await tester.pumpAndSettle();
    final height = int.parse(editor.pendingHeaderSettings['header_height']!);
    expect(height, greaterThan(56));
    expect(height.isEven, isTrue, reason: 'in steps of two pixels');
    expect(editor.pendingHeaderSettings.keys, ['header_height']);
    expect(find.text('$height px'), findsOneWidget);

    // Undone as any change of the page is, and what the panel shows with it.
    editor.undo();
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(_slider('header_height')).value, 56);
    expect(editor.pendingHeaderSettings, isEmpty);
  });

  testWidgets('a size goes back to the design\'s', (tester) async {
    final editor = await _open(
      tester,
      part: 'footer',
      saved: {'footer_logo_height': '80'},
    );
    expect(tester.widget<Slider>(_slider('footer_logo_height')).value, 80);
    await tester.tap(
      find.byKey(
          const ValueKey('website-site-measure-footer_logo_height-reset')),
    );
    await tester.pumpAndSettle();
    expect(editor.pendingFooterSettings, {'footer_logo_height': ''});
    expect(tester.widget<Slider>(_slider('footer_logo_height')).value, 60);
  });

  testWidgets('on a phone, the sizes it has there', (tester) async {
    final editor = await _open(tester, part: 'header');
    editor.setDevicePreviewMode(DevicePreviewMode.mobile);
    await tester.pumpAndSettle();
    expect(_slider('header_height'), findsNothing);
    expect(_slider('header_height_narrow'), findsOneWidget);
    expect(find.textContaining('TELÉFONO'), findsOneWidget);
  });

  testWidgets('a switch and an option write their own setting', (tester) async {
    final editor = await _open(
      tester,
      part: 'header',
      saved: {'header_style': 'sticky', 'store_name': 'Viñabike'},
    );
    await tester.ensureVisible(find.text('Se va'));
    await tester.tap(find.text('Se va'));
    await tester.pumpAndSettle();
    expect(editor.pendingHeaderSettings, {'header_style': 'transparent'});
    await tester.ensureVisible(find.text('Sombra'));
    await tester.tap(
      find.descendant(
        of: find
            .ancestor(
              of: find.text('Sombra'),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Row && widget.children.any((c) => c is Switch),
              ),
            )
            .first,
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(editor.pendingHeaderSettings, {
      'header_style': 'transparent',
      'header_shadow': 'true',
    });
  });

  testWidgets(
      'the texts of the footer are written in the panel, with the '
      'letters of each', (tester) async {
    final editor = await _open(
      tester,
      part: 'footer',
      saved: {'store_name': 'Taller Norte'},
    );
    final legal = find.descendant(
      of: find.byKey(const ValueKey('website-footer-footer_legal')),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(legal);
    final year = DateTime.now().year;
    expect(
      find.text('© $year Taller Norte. Todos los derechos reservados.'),
      findsOneWidget,
      reason: 'the design\'s, while it has none of its own',
    );
    await tester.enterText(legal, '© $year Taller Norte, Viña del Mar');
    await tester.pumpAndSettle();
    expect(
      editor.pendingFooterSettings,
      {'footer_legal': '© {año} {tienda}, Viña del Mar'},
    );

    // Each has its letter; those that share a name, one for all.
    for (final name in ['footTitle', 'footLink', 'footAbout', 'footContact']) {
      expect(
        find.byKey(ValueKey('website-letters-$name')),
        findsOneWidget,
        reason: name,
      );
    }
    final links = find.byKey(const ValueKey('website-letters-footLink'));
    await tester.ensureVisible(links);
    await tester.tap(links);
    await tester.pumpAndSettle();
    final bold = find.byTooltip('Negrita');
    await tester.ensureVisible(bold);
    await tester.tap(bold);
    await tester.pumpAndSettle();
    expect(
      editor.pendingFooterSettings['footer_letters'],
      '{"footLink":{"bold":true}}',
    );
    editor
      ..undo()
      ..undo();
    await tester.pumpAndSettle();
    expect(editor.hasUnsavedChanges, isFalse);
  });

  test('a size is written inside its range', () {
    final editor = WebsiteEditModeProvider()
      ..enterEditMode(const <Map<String, dynamic>>[], const {});
    addTearDown(editor.dispose);
    final field =
        websiteSiteMeasures(WebsiteSitePart.header, narrow: false).first;
    WebsiteSiteMeasureBinding.write(
        editor, WebsiteSitePart.header, field, 9000);
    expect(
      WebsiteSiteMeasureBinding.read(editor, WebsiteSitePart.header, field),
      field.max,
    );
    WebsiteSiteMeasureBinding.write(
        editor, WebsiteSitePart.header, field, null);
    expect(
      WebsiteSiteMeasureBinding.read(editor, WebsiteSitePart.header, field),
      isNull,
    );
  });

  // Owner, 2026-12-10: «¿por qué hay tantas cosas fijas?». The header's
  // style, its colors, its shadow, its capitals, the footer's line and
  // TikTok were in the panel and the store did not read them: a control
  // that moves nothing.
  test(
      'every setting of the header, the footer and the theme is read by the '
      'store', () {
    final store = StringBuffer();
    for (final root in [
      'services/storefront_html/lib',
      'packages/vinabike_public_core/lib',
    ]) {
      for (final file in Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))) {
        store.write(file.readAsStringSync());
      }
    }
    final read = store.toString();
    final panel = [
      'header_footer_controls.dart',
      'theme_tab.dart',
    ]
        .map((name) => File(
              'lib/modules/website/widgets/editor_panel/$name',
            ).readAsStringSync())
        .join();
    final keys = {
      for (final match in RegExp(
        r"'((?:header|footer|theme|button|top_banner|store|contact|logo)_[a-z_]+)'",
      ).allMatches(panel))
        match[1]!,
      'whatsapp',
      'instagram',
      'facebook',
      'tiktok',
      'youtube',
      'twitter',
    };
    expect(keys.length, greaterThan(25));
    expect(
      [
        for (final key in keys)
          if (!read.contains("'$key'")) key
      ],
      isEmpty,
    );
  });
}
