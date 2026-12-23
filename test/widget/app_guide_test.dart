import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide LaunchMode;
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:vinabike_erp/shared/guides/app_guide.dart';

class _Launcher extends Fake
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];
  bool works = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return works;
  }
}

void main() {
  const guide = AppGuide.bikeIntake;
  final link = Uri.parse('https://example.com/guia');
  late _Launcher launcher;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), autoRefreshToken: false),
      httpClient: MockClient((request) async => http.Response(
          jsonEncode([]), 200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );
  });

  setUp(() {
    launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    AppGuideService.shared.debugSet(const {});
  });

  test('el enlace sale de la base, y sólo si es una dirección que abre', () {
    Uri? read(Object? value) => AppGuideService.linksFromRows([
          {'key': 'guide_bike_intake', 'value': value},
        ])[guide];
    expect(read(' https://example.com/guia '), link);
    for (final value in [null, '', 'guia', 'http://example.com', 'https://']) {
      expect(read(value), isNull, reason: '$value');
    }
    expect(AppGuideService.linksFromRows([]), isEmpty);
    expect({for (final g in AppGuide.values) g.settingKey},
        hasLength(AppGuide.values.length));
  });

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: Center(child: child))),
      );

  testWidgets('sin enlace no hay botón; al llegar, aparece y abre la guía',
      (tester) async {
    await show(
      tester,
      const AppGuideButton(guide, margin: EdgeInsets.only(right: 8)),
    );
    expect(find.text('Guía de ingreso'), findsNothing);
    expect(tester.getSize(find.byType(AppGuideButton)), Size.zero);

    AppGuideService.shared.debugSet({guide: link});
    await tester.pump();
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pump();
    expect(launcher.opened.single,
        ('$link', PreferredLaunchMode.externalApplication));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('en una hoja del teléfono, la cierra y sale a la guía',
      (tester) async {
    AppGuideService.shared.debugSet({guide: link});
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (sheet) =>
                AppGuideTile(guide, onOpen: () => Navigator.pop(sheet)),
          ),
          child: const Text('Filtros'),
        ),
      ),
    );
    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pumpAndSettle();
    expect(find.byType(AppGuideTile), findsNothing);
    expect(launcher.opened, hasLength(1));
  });

  testWidgets('si el equipo no puede abrirla, lo dice', (tester) async {
    launcher.works = false;
    AppGuideService.shared.debugSet({guide: link});
    await show(tester, const AppGuideButton(guide));
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pump();
    expect(find.text('No se pudo abrir «Guía de ingreso»'), findsOneWidget);
  });
}
