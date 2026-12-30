import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/guides/app_guide.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

void main() {
  const guide = AppGuide.bikeIntake;
  final link = Uri.parse('https://example.com/guia');
  late WorkspaceManager tabs;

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
    SharedPreferences.setMockInitialValues({});
    tabs = WorkspaceManager(sessionIdentity: 'staff');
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

  /// [child] en su pantalla, con lo que se abre encima a la vista.
  Future<void> show(WidgetTester tester, Widget child,
      {Size size = const Size(1280, 800)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(body: Center(child: child)),
        ),
        GoRoute(
          path: '/tools/web',
          builder: (_, state) => Scaffold(
            body: Text('${state.uri.queryParameters['name']}: '
                '${state.uri.queryParameters['url']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: tabs,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
  }

  /// Las páginas abiertas en pestañas del navegador del ERP.
  List<String?> openGuides() => [
        for (final tab in tabs.workspaces)
          if (tab.isBrowserWorkspace)
            Uri.parse(tab.initialRoute).queryParameters['url'],
      ];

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
    expect(openGuides(), ['$link']);
    expect(tabs.activeWorkspace?.title, 'Guía de ingreso');
    expect(find.byType(SnackBar), findsNothing);

    // Apretar de nuevo desde Trabajos vuelve a esa pestaña, también cuando la
    // página ya cargó y agregó algo a su dirección.
    final guideTab = tabs.activeWorkspace!;
    tabs.updateBrowserWorkspaceState(guideTab.id,
        url: '$link?v=2#4', title: 'Del mesón al celular');
    tabs.switchToWorkspace(0);
    expect(tabs.activeWorkspace, isNot(guideTab));
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pump();
    expect(openGuides(), hasLength(1));
    expect(tabs.activeWorkspace, guideTab);
  });

  testWidgets('varias en un solo botón; con una publicada, el suyo',
      (tester) async {
    await show(tester, const AppGuidesButton(AppGuide.workshop));
    expect(tester.getSize(find.byType(AppGuidesButton)), Size.zero);

    AppGuideService.shared.debugSet({guide: link});
    await tester.pump();
    expect(find.text('Guía de ingreso'), findsOneWidget);
    expect(find.text('Guías'), findsNothing);

    final other = Uri.parse('https://example.com/entrega');
    AppGuideService.shared.debugSet({guide: link, AppGuide.jobDelivery: other});
    await tester.pump();
    expect(find.text('Guía de ingreso'), findsNothing);
    await tester.tap(find.text('Guías'));
    await tester.pumpAndSettle();
    expect(find.text('Guía de ingreso'), findsOneWidget);
    await tester.tap(find.text('Guía de entrega'));
    await tester.pumpAndSettle();
    expect(openGuides(), ['$other']);
    expect(find.text('Guía de entrega'), findsNothing, reason: 'se cerró');
  });

  testWidgets('en el teléfono cierra la hoja y la abre encima, para volver',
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
      size: const Size(412, 900),
    );
    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pumpAndSettle();
    expect(find.byType(AppGuideTile), findsNothing);
    expect(find.text('Guía de ingreso: $link'), findsOneWidget);
    expect(openGuides(), isEmpty, reason: 'sin barra de pestañas no se cierra');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Filtros'), findsOneWidget);
  });

  testWidgets('con todas las pestañas ocupadas, dice qué hacer',
      (tester) async {
    while (tabs.workspaces.length < WorkspaceManager.maxWorkspaces) {
      tabs.addWorkspace(title: 'Clientes', initialRoute: '/clientes');
    }
    AppGuideService.shared.debugSet({guide: link});
    await show(tester, const AppGuideButton(guide));
    await tester.tap(find.text('Guía de ingreso'));
    await tester.pump();
    expect(find.text('Cierra una pestaña para abrir «Guía de ingreso»'),
        findsOneWidget);
    expect(openGuides(), isEmpty);
  });
}
