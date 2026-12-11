import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/models/website_page_models.dart';
import 'package:vinabike_erp/modules/website/widgets/website_page_dialog.dart';

import '../support/site_admin_host.dart';

WebsitePage _page(
  String slug, {
  String title = 'Promo',
  PageTemplate template = PageTemplate.defaultTemplate,
}) =>
    WebsitePage(
      id: 'p-1',
      tenantId: 't-1',
      slug: slug,
      title: title,
      ogImageUrl: 'https://cdn.example/foto.png',
      isPublished: true,
      template: template,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late List<WebsitePage> saved;
  Object? error;

  Future<void> show(WidgetTester tester, {WebsitePage? page}) async {
    saved = <WebsitePage>[];
    error = null;
    tester.view
      ..physicalSize = const Size(1000, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      siteAdminHost(
        Center(
          child: WebsitePageDialog(
            page: page,
            save: (value) async {
              if (error case final error?) throw error;
              saved.add(value);
              return value;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final name = find.byKey(const ValueKey<String>('website-new-page-name'));
  final address =
      find.byKey(const ValueKey<String>('website-new-page-address'));
  final create = find.byKey(const ValueKey<String>('website-new-page-create'));

  testWidgets('a new one takes its address from its name, until it is written',
      (tester) async {
    await show(tester);
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    await tester.enterText(name, 'Promoción de Año Nuevo!');
    await tester.pump();
    expect(
      tester.widget<TextField>(address).controller!.text,
      'promocion-de-ano-nuevo',
    );
    await tester.enterText(address, 'Verano');
    await tester.enterText(name, 'Otra cosa');
    await tester.pump();
    expect(tester.widget<TextField>(address).controller!.text, 'Verano');
    await tester.tap(find.text('Guía'));
    await tester.pump();
    expect(find.text('/guias/'), findsOneWidget);
  });

  testWidgets('an address that is taken is told, and nothing is lost',
      (tester) async {
    await show(tester);
    error = const PostgrestException(message: 'duplicate', code: '23505');
    await tester.enterText(name, 'Promo');
    await tester.pump();
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Otra página ya tiene esa dirección'), findsOneWidget);
    expect(find.text('Promo'), findsOneWidget);
    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
  });

  testWidgets('a page the store leads to keeps its address', (tester) async {
    await show(tester, page: _page('contacto', title: 'Contacto'));
    expect(address, findsNothing);
    expect(find.text('/contacto'), findsOneWidget);
    await tester.enterText(name, 'Hablemos');
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('website-page-save')),
    );
    await tester.pump();
    expect(saved.single.slug, 'contacto');
    expect(saved.single.title, 'Hablemos');
    // What was not touched stays.
    expect(saved.single.ogImageUrl, 'https://cdn.example/foto.png');
  });

  test('which pages keep their address', () {
    expect(WebsitePageDialog.hasFixedAddress(_page('contacto')), isTrue);
    expect(WebsitePageDialog.hasFixedAddress(_page('promo')), isFalse);
    expect(
      WebsitePageDialog.hasFixedAddress(
        _page('frenos', template: PageTemplate.blog),
      ),
      isFalse,
    );
  });
}
