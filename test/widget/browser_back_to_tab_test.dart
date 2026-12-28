import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/shared/navigation/open_over_app_watch.dart';
import 'package:vinabike_erp/shared/widgets/browser_back_to_tab.dart';
import 'package:vinabike_erp/shared/widgets/workspace_router_host.dart';

/// El historial de un navegador, como lo lleva `MultiEntriesBrowserHistory`.
class _Browser {
  final entries = <({String uri, Object? state})>[(uri: '/', state: null)];
  int at = 0;

  Future<Object?> told(MethodCall call) async {
    if (call.method != 'routeInformationUpdated') return null;
    final said = call.arguments as Map;
    // Lo guardado pasa por JSON, como en el navegador de verdad.
    final entry = (
      uri: said['uri'] as String,
      state: jsonDecode(jsonEncode(said['state'])) as Object?,
    );
    if (said['replace'] == true) {
      entries[at] = entry;
    } else {
      entries.removeRange(at + 1, entries.length);
      entries.add(entry);
      at++;
    }
    return null;
  }

  String get address => entries[at].uri;
}

class _Counter extends StatefulWidget {
  const _Counter(this.name);
  final String name;
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () => setState(() => _taps++),
          child: Text('${widget.name} $_taps'),
        ),
      );
}

GoRouter _tab({String at = '/inicio'}) =>
    GoRouter(initialLocation: at, routes: [
      GoRoute(path: '/', redirect: (_, __) => '/inicio'),
      for (final name in ['inicio', 'trabajos', 'clientes'])
        GoRoute(path: '/$name', builder: (_, __) => _Counter(name)),
      GoRoute(
        path: '/trabajos/:id',
        builder: (_, state) => _Counter('ficha ${state.pathParameters['id']}'),
      ),
      GoRoute(
        path: '/con-cambios',
        builder: (context, __) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) => showDialog<void>(
              context: context, builder: (_) => const Text('¿Salir?')),
          child: const _Counter('con cambios'),
        ),
      ),
    ]);

void main() {
  late _Browser browser;
  late List<GoRouter> tabs;
  late int shown;
  late StateSetter update;

  Future<void> pump(WidgetTester tester, {int count = 1}) async {
    browser = _Browser();
    tabs = [for (var i = 0; i < count; i++) _tab()];
    shown = 0;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, browser.told);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, null));
    await tester.pumpWidget(BrowserBackToTab(
      enabled: true,
      tab: () => tabs[shown],
      above: () => OpenOverAppWatch.instance.navigator,
      child: MaterialApp(
        navigatorObservers: [OpenOverAppWatch.instance],
        home: StatefulBuilder(builder: (context, setState) {
          update = setState;
          return IndexedStack(
            index: shown,
            sizing: StackFit.expand,
            children: [
              for (final (index, router) in tabs.indexed)
                WorkspaceRouterHost(router: router, visible: index == shown),
            ],
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> step(WidgetTester tester, int by) async {
    browser.at += by;
    final entry = browser.entries[browser.at];
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(MethodCall(
        'pushRouteInformation',
        {'location': entry.uri, 'state': entry.state},
      )),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> go(WidgetTester tester, String to, {int tab = 0}) async {
    tabs[tab].go(to);
    await tester.pumpAndSettle();
  }

  testWidgets('atrás y adelante, hasta la primera pantalla', (tester) async {
    await pump(tester);
    await go(tester, '/trabajos');
    await go(tester, '/clientes');
    expect(browser.address, '/clientes');

    await step(tester, -1);
    expect(find.text('trabajos 0'), findsOneWidget);
    await step(tester, -1);
    expect(find.text('inicio 0'), findsOneWidget);
    await step(tester, 1);
    expect(find.text('trabajos 0'), findsOneWidget);
    expect(browser.address, '/trabajos');
  });

  testWidgets('desde una ficha vuelve a la lista como estaba', (tester) async {
    await pump(tester);
    await go(tester, '/trabajos');
    await tester.tap(find.text('trabajos 0'));
    await tester.pumpAndSettle();
    tabs.first.push('/trabajos/7');
    await tester.pumpAndSettle();
    expect(find.text('ficha 7 0'), findsOneWidget);

    await step(tester, -1);
    expect(find.text('ficha 7 0'), findsNothing);
    expect(find.text('trabajos 1'), findsOneWidget,
        reason: 'la lista no se arma de nuevo');
    await step(tester, -1);
    expect(find.text('inicio 0'), findsOneWidget);
  });

  testWidgets('un diálogo se cierra, y la pantalla se queda', (tester) async {
    await pump(tester);
    await go(tester, '/trabajos');
    for (final root in [true, false]) {
      showDialog<void>(
        context: tester.element(find.text('trabajos 0')),
        useRootNavigator: root,
        builder: (_) => const Text('¿Entregar?'),
      );
      await tester.pumpAndSettle();
      await step(tester, -1);
      expect(find.text('¿Entregar?'), findsNothing);
      expect(find.text('trabajos 0'), findsOneWidget);
      expect(browser.address, '/trabajos');
    }
    await step(tester, -1);
    expect(find.text('inicio 0'), findsOneWidget);
  });

  testWidgets('una ficha con cambios sin guardar pregunta antes',
      (tester) async {
    await pump(tester);
    await go(tester, '/con-cambios');
    await step(tester, -1);
    expect(find.text('¿Salir?'), findsOneWidget);
    expect(browser.address, '/con-cambios');
  });

  testWidgets('responde la pestaña que se ve', (tester) async {
    await pump(tester, count: 2);
    await go(tester, '/trabajos');
    update(() => shown = 1);
    await tester.pumpAndSettle();
    await go(tester, '/clientes', tab: 1);
    await step(tester, -1);
    expect(find.text('clientes 0'), findsNothing);
    update(() => shown = 0);
    await tester.pumpAndSettle();
    expect(find.text('trabajos 0'), findsOneWidget,
        reason: 'la otra quedó donde estaba');
  });
}
