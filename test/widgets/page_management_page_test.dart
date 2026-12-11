import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/models/website_page_models.dart';
import 'package:vinabike_erp/modules/website/pages/page_management_page.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';

import '../support/site_admin_host.dart';
import '../support/website_admin_fakes.dart';

WebsitePage _page(
  String slug,
  String title, {
  bool home = false,
  bool seen = true,
  PageTemplate template = PageTemplate.defaultTemplate,
}) =>
    WebsitePage(
      id: 'p-$slug',
      tenantId: websiteAdminTenantId,
      slug: slug,
      title: title,
      isHome: home,
      isPublished: seen,
      template: template,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

class _Pages extends OfflineWebsiteService {
  _Pages(super.tenants);

  final toggled = <(String, bool)>[];

  @override
  Future<void> loadPages() async {}

  @override
  List<WebsitePage> get pages => [
        _page('promo', 'Promo', seen: false),
        _page('contacto', 'Contacto'),
        _page('inicio', 'Inicio', home: true),
        _page('frenos', 'Frenos', template: PageTemplate.blog),
      ];

  @override
  String getSetting(String key, [String defaultValue = '']) =>
      key == 'store_url' ? 'https://tienda.test' : defaultValue;

  @override
  Future<void> togglePagePublished(String pageId, bool isPublished) async =>
      toggled.add((pageId, isPublished));
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  late _Pages service;
  late List<String> opened;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
  }) async {
    opened = <String>[];
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = _Pages(FakeWebsiteTenants());
    addTearDown(service.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<WebsiteService>.value(
        value: service,
        child: siteAdminHost(
          PageManagementPage(
            embedded: true,
            onOpenPage: (page) async => opened.add(page.slug),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, String words) =>
      tester.getTopLeft(find.text(words)).dy;

  Future<void> choose(WidgetTester tester, String page, String what) async {
    await tester.tap(find.byTooltip('Más de $page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(what));
    await tester.pumpAndSettle();
  }

  testWidgets('the start first, the guides apart, what is hidden said',
      (tester) async {
    await show(tester);
    expect(top(tester, 'Inicio'), lessThan(top(tester, 'Contacto')));
    expect(top(tester, 'Contacto'), lessThan(top(tester, 'Promo')));
    expect(top(tester, 'Promo'), lessThan(top(tester, 'Frenos')));
    expect(find.text('/guias/frenos'), findsOneWidget);
    expect(find.text('Oculta'), findsOneWidget);

    await tester.tap(find.text('Contacto'));
    await tester.pumpAndSettle();
    expect(opened, ['contacto']);
  });

  testWidgets('one the store leads to cannot be deleted', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Más de Contacto'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar'), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Más de Promo'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar'), findsOneWidget);
    expect(find.text('Mostrar'), findsOneWidget);
  });

  testWidgets('its address is copied as a customer opens it', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await show(tester);
    await choose(tester, 'Frenos', 'Copiar la dirección');
    expect(copied, 'https://tienda.test/guias/frenos');
    expect(find.text('Dirección copiada'), findsOneWidget);
  });

  testWidgets('it fits a phone', (tester) async {
    await show(tester, size: const Size(390, 844));
    await choose(tester, 'Promo', 'Mostrar');
    expect(service.toggled, [('p-promo', true)]);
    expect(tester.takeException(), isNull);
  });
}
