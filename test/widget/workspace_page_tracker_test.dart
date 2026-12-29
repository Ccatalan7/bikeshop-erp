import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/services/workspace_page_tracker.dart';

/// La pestaña sabe qué página muestra: hasta el 2026-12-29, al cerrar una ficha
/// seguía con el nombre, el enlace y el «atrás» de la ficha cerrada.
void main() {
  const list = '/taller/pegas';
  const job = '/taller/pegas/11111111-1111-4111-8111-111111111111';
  const customer = '/clientes/22222222-2222-4222-8222-222222222222';

  late WorkspaceManager manager;
  late GoRouter router;
  Workspace tab() => manager.activeWorkspace!;

  Future<void> pumpTab(WidgetTester tester, {String at = '/dashboard'}) async {
    SharedPreferences.setMockInitialValues({});
    manager = WorkspaceManager();
    router = GoRouter(
      initialLocation: at,
      routes: [
        for (final path in [
          '/dashboard',
          list,
          '$list/:id',
          '/clientes',
          '/clientes/:id',
        ])
          GoRoute(path: path, builder: (_, state) => Text('${state.uri}')),
      ],
    );
    tab().router = router;
    final pages = WorkspacePageTracker(
      manager: manager,
      workspaceId: tab().id,
      router: router,
    );
    addTearDown(() {
      pages.dispose();
      router.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String route) async {
    router.push(route);
    await tester.pumpAndSettle();
    expect(find.text(route), findsOneWidget);
    expect(tab().currentRoute, route);
  }

  testWidgets('cerrar una ficha devuelve la pestaña a su lista',
      (tester) async {
    await pumpTab(tester);
    router.go(list);
    await tester.pumpAndSettle();
    await open(tester, job);
    expect(tab().title, 'Detalle Trabajo');
    expect(tab().shownRoutes, [job]);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text(list), findsOneWidget);
    expect(tab().title, 'Trabajos');
    expect(tab().shareRoute, list);
    // Lo que el asistente cree abierto.
    expect(tab().shownRoutes, [list]);
    // «Atrás» sigue desde la lista, y «adelante» vuelve a la ficha.
    expect(tab().routeHistory, ['/dashboard', list, job]);
    expect(tab().routeHistoryIndex, 1);

    manager.navigateActiveWorkspaceBack();
    await tester.pumpAndSettle();
    expect(find.text('/dashboard'), findsOneWidget);
    expect(tab().currentRoute, '/dashboard');
    expect(tab().routeHistoryIndex, 0);
  });

  testWidgets('volver a la lista por el menú también', (tester) async {
    await pumpTab(tester, at: list);
    await open(tester, job);

    router.go(list);
    await tester.pumpAndSettle();
    expect(find.text(list), findsOneWidget);
    expect(tab().title, 'Trabajos');
    expect(tab().currentRoute, list);

    // Y lo que se abre después se anota desde ahí.
    router.go('/clientes');
    await tester.pumpAndSettle();
    expect(tab().title, 'Clientes');
    expect(tab().routeHistory, ['/dashboard', list, '/clientes']);
    expect(tab().routeHistoryIndex, 2);
  });

  testWidgets('con dos fichas encima, cerrar una deja la otra', (tester) async {
    await pumpTab(tester, at: list);
    await open(tester, job);
    await open(tester, customer);
    expect(tab().title, 'Detalle Cliente');

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text(job), findsOneWidget);
    expect(tab().title, 'Detalle Trabajo');
    expect(tab().currentRoute, job);

    router.pop();
    await tester.pumpAndSettle();
    expect(tab().title, 'Trabajos');
    expect(tab().routeHistoryIndex, 1);
  });

  testWidgets('lo que abre el asistente o un chat vuelve igual',
      (tester) async {
    await pumpTab(tester, at: list);
    var covered = 0;
    manager.uncoverWorkspace = () => () => covered++;

    final closed = manager.pushActiveWorkspace<String>(customer);
    await tester.pumpAndSettle();
    expect(find.text(customer), findsOneWidget);
    expect(tab().title, 'Detalle Cliente');
    router.pop('listo');
    await tester.pumpAndSettle();
    expect(await closed, 'listo');
    expect(covered, 1);
    expect(tab().title, 'Trabajos');
    expect(tab().routeHistory, ['/dashboard', list, customer]);
    expect(tab().routeHistoryIndex, 1);

    // Y desde el menú, a la misma página que estaba debajo.
    manager.pushActiveWorkspace<void>(customer);
    await tester.pumpAndSettle();
    router.go(list);
    await tester.pumpAndSettle();
    expect(find.text(list), findsOneWidget);
    expect(tab().title, 'Trabajos');
    expect(tab().currentRoute, list);
  });

  testWidgets('una pestaña fijada no cambia por lo que se abre encima',
      (tester) async {
    await pumpTab(tester, at: list);
    manager.toggleWorkspacePinned(0);
    router.push(customer);
    await tester.pumpAndSettle();
    expect(find.text(customer), findsOneWidget);
    expect(tab().title, 'Trabajos');
    expect(manager.workspaces, hasLength(1));

    router.pop();
    await tester.pumpAndSettle();
    expect(tab().currentRoute, list);
  });
}
