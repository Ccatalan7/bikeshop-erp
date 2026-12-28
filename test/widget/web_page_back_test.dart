import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/widgets/web_page_back.dart';
import 'package:vinabike_erp/shared/widgets/workspace_router_host.dart';

const _phone = Size(412, 900);
const _desktop = Size(1280, 800);

void main() {
  late WorkspaceManager tabs;

  /// Cuántas páginas quedan atrás dentro del sitio.
  late int behind;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tabs = WorkspaceManager(sessionIdentity: 'staff');
    behind = 0;
  });

  /// La carcasa del ERP en chico: una pestaña por espacio, todas vivas, y la
  /// página web de cada enlace.
  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: tabs,
      child: MaterialApp(
        home: Consumer<WorkspaceManager>(
          builder: (_, tabs, __) => IndexedStack(
            index: tabs.activeStackIndex,
            sizing: StackFit.expand,
            children: [
              for (final tab in tabs.workspaceStackOrder)
                _Tab(
                  key: ValueKey(tab.id),
                  tab: tab,
                  visible: identical(tab, tabs.activeWorkspace),
                  goBack: () async => behind > 0 && --behind >= 0,
                ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    tabs.activeWorkspace!.router!.push('/ficha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver en AliExpress'));
    await tester.pumpAndSettle();
    expect(find.text('Página: AliExpress'), findsOneWidget);
  }

  testWidgets('en el teléfono «atrás» la cierra y deja la ficha como estaba',
      (tester) async {
    await pump(tester, _phone);
    await open(tester);
    expect(find.text('Volver'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ver en AliExpress'), findsOneWidget);
    expect(tabs.workspaces, hasLength(1), reason: 'la pestaña no queda suelta');
  });

  testWidgets('con «Volver» del encabezado, lo mismo', (tester) async {
    await pump(tester, _phone);
    await open(tester);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Ver en AliExpress'), findsOneWidget);
    expect(tabs.workspaces, hasLength(1));
  });

  testWidgets('«atrás» retrocede primero dentro del sitio', (tester) async {
    await pump(tester, _phone);
    await open(tester);
    behind = 2;
    for (final left in [1, 0]) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(behind, left);
      expect(find.text('Página: AliExpress'), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ver en AliExpress'), findsOneWidget);
  });

  testWidgets('una página abierta desde otra vuelve a ésa', (tester) async {
    await pump(tester, _phone);
    await open(tester);
    tabs.openBrowserWorkspace('https://example.com/otra', title: 'Otra');
    await tester.pumpAndSettle();
    expect(find.text('Página: Otra'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Página: AliExpress'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ver en AliExpress'), findsOneWidget);
  });

  testWidgets('sin la pestaña de origen no promete volver', (tester) async {
    await pump(tester, _phone);
    await open(tester);
    tabs.closeWorkspaceById(tabs.workspaces.first.id);
    await tester.pumpAndSettle();
    expect(find.text('Página: AliExpress'), findsOneWidget);
    expect(find.text('Volver'), findsNothing);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('en escritorio la página es una pestaña más', (tester) async {
    await pump(tester, _desktop);
    await open(tester);
    expect(find.text('Volver'), findsNothing);
    expect(tabs.workspaces, hasLength(2));
  });

  testWidgets('lo que tapaba la pantalla se abre otra vez al volver',
      (tester) async {
    // El asistente tapa la pantalla entera del teléfono: el enlace de una
    // respuesta se abría debajo y no se veía nada.
    var covered = true;
    tabs.uncoverWorkspace = () {
      covered = false;
      return () => covered = true;
    };
    await pump(tester, _phone);
    await open(tester);
    expect(covered, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(covered, isTrue);
  });

  test('en la versión web va a una pestaña del navegador', () {
    final sent = <Uri>[];
    tabs.openPageOutside = sent.add;
    final shown = tabs.activeWorkspace!.id;
    expect(tabs.openBrowserWorkspace('https://example.com/a'), shown);
    expect(sent, [Uri.parse('https://example.com/a')]);
    expect(tabs.workspaces, hasLength(1));
    expect(tabs.openBrowserWorkspace('javascript:alert(1)'), isNull);
    expect(sent, hasLength(1));
  });
}

class _Tab extends StatefulWidget {
  const _Tab({
    super.key,
    required this.tab,
    required this.visible,
    required this.goBack,
  });

  final Workspace tab;
  final bool visible;
  final Future<bool> Function() goBack;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  late final _router = GoRouter(
    initialLocation:
        widget.tab.isBrowserWorkspace ? widget.tab.initialRoute : '/inicio',
    routes: [
      GoRoute(
        path: '/inicio',
        builder: (_, __) => const Scaffold(body: Text('Inicio')),
      ),
      GoRoute(
        path: '/ficha',
        builder: (context, __) => Scaffold(
          body: TextButton(
            onPressed: () => context
                .read<WorkspaceManager>()
                .openBrowserWorkspace('https://example.com/item',
                    title: 'AliExpress'),
            child: const Text('Ver en AliExpress'),
          ),
        ),
      ),
      GoRoute(
        path: '/tools/web',
        builder: (context, state) {
          final leave = webPageLeave(context);
          return Scaffold(
            appBar: leave == null
                ? null
                : AppBar(
                    leading: TextButton(
                        onPressed: leave, child: const Text('Volver')),
                  ),
            body: WebPageBack(
              canGoBack: false,
              goBack: widget.goBack,
              onLeave: leave,
              child: Text('Página: ${state.uri.queryParameters['name']}'),
            ),
          );
        },
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    widget.tab.router = _router;
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Provider<Workspace>.value(
        value: widget.tab,
        child: WorkspaceRouterHost(router: _router, visible: widget.visible),
      );
}
