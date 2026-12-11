import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/pages/website_settings_page.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/site_admin_host.dart';
import '../support/website_admin_fakes.dart';

class _Settings extends OfflineWebsiteService {
  _Settings(super.tenants);

  final values = <String, String>{
    'store_name': 'Taller',
    'store_url': 'https://taller.test',
    'contact_email': 'hola@taller.test',
    'contact_phone': '+56 9 1111 1111',
  };
  final saved = <Map<String, String>>[];
  bool fails = false;
  bool unread = false;

  @override
  Future<void> loadSettings() async {
    if (unread) throw StateError('sin red');
  }

  @override
  String getSetting(String key, [String defaultValue = '']) =>
      values[key] ?? defaultValue;

  @override
  Future<void> saveSettings(Map<String, String> settings) async {
    if (fails) throw StateError('sin red');
    saved.add(Map.of(settings));
    values.addAll(settings);
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  late _Settings service;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
    List<WebsiteSettingsGroup> groups = WebsiteSettingsGroups.store,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tenants = FakeWebsiteTenants();
    service = _Settings(tenants);
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WebsiteService>.value(value: service),
          ChangeNotifierProvider<TenantService>.value(value: tenants),
        ],
        child: siteAdminHost(
          WebsiteSettingsPage(
            key: ValueKey<int>(groups.length),
            embedded: true,
            groups: groups,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String key) =>
      find.byKey(ValueKey<String>('website-setting-$key'));
  final save = find.byKey(const ValueKey<String>('website-admin-save'));
  bool pending(WidgetTester tester) => !tester
      .widget<IgnorePointer>(
        find.ancestor(of: save, matching: find.byType(IgnorePointer)).first,
      )
      .ignoring;

  testWidgets('only what was changed is saved', (tester) async {
    await show(tester);
    expect(pending(tester), isFalse);

    await tester.enterText(field('contact_phone'), '+56 9 2222 2222');
    await tester.pumpAndSettle();
    expect(pending(tester), isTrue);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(service.saved, [
      {'contact_phone': '+56 9 2222 2222'},
    ]);
    expect(pending(tester), isFalse);
  });

  testWidgets('written back as it was, there is nothing to save',
      (tester) async {
    await show(tester);
    await tester.enterText(field('store_name'), 'Otro');
    await tester.pumpAndSettle();
    expect(pending(tester), isTrue);
    await tester.enterText(field('store_name'), 'Taller');
    await tester.pumpAndSettle();
    expect(pending(tester), isFalse);
  });

  testWidgets('what is wrong is told on its field, and nothing is saved',
      (tester) async {
    await show(tester);
    await tester.enterText(field('contact_email'), 'no es');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('No es un correo'), findsOneWidget);
    expect(service.saved, isEmpty);

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(find.text('hola@taller.test'), findsOneWidget);
    expect(pending(tester), isFalse);
  });

  testWidgets('what could not be saved is still written', (tester) async {
    await show(tester);
    service.fails = true;
    await tester.enterText(field('store_name'), 'Otro');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(find.text('Otro'), findsOneWidget);

    service.fails = false;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.saved, [
      {'store_name': 'Otro'},
    ]);
  });

  testWidgets('another page of the settings can be seen meanwhile',
      (tester) async {
    await show(tester);
    await tester.enterText(field('store_name'), 'A medias');
    await tester.pumpAndSettle();

    await show(tester, groups: WebsiteSettingsGroups.payments);
    expect(pending(tester), isFalse);

    await show(tester);
    expect(find.text('A medias'), findsOneWidget);
    expect(pending(tester), isTrue);
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
  });

  testWidgets('what could not be read cannot be saved over', (tester) async {
    final tenants = FakeWebsiteTenants();
    service = _Settings(tenants)..unread = true;
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WebsiteService>.value(value: service),
          ChangeNotifierProvider<TenantService>.value(value: tenants),
        ],
        child: siteAdminHost(const WebsiteSettingsPage(embedded: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(field('store_name'), findsNothing);
    service.unread = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(field('store_name'), findsOneWidget);
    expect(pending(tester), isFalse);
  });

  testWidgets('it fits a phone', (tester) async {
    await show(tester, size: const Size(390, 844));
    expect(field('store_name'), findsOneWidget);
    await tester.enterText(field('store_name'), 'Otro');
    await tester.pumpAndSettle();
    expect(pending(tester), isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
  });
}
