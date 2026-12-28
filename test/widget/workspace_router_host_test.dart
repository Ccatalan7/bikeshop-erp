import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/shared/widgets/workspace_router_host.dart';

GoRouter _tab(String name) => GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(body: Text('$name: lista')),
        routes: [
          GoRoute(
            path: 'ficha',
            builder: (_, __) => Scaffold(body: Text('$name: ficha')),
          ),
        ],
      ),
    ]);

void main() {
  late GoRouter jobs;
  late GoRouter page;
  late void Function(int) show;

  /// Dos pestañas como las del ERP: las dos vivas y una sola a la vista.
  Future<void> pumpTabs(WidgetTester tester) async {
    jobs = _tab('Trabajos');
    page = _tab('Enlace');
    addTearDown(jobs.dispose);
    addTearDown(page.dispose);
    await tester.pumpWidget(MaterialApp(
      onNavigationNotification: PhoneBackButton.onNavigationNotification,
      home: StatefulBuilder(builder: (context, setState) {
        return _Tabs(
          routers: [jobs, page],
          onReady: (select) => show = select,
        );
      }),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('«atrás» no toca la pestaña que no se ve', (tester) async {
    await pumpTabs(tester);
    jobs.push('/ficha');
    await tester.pumpAndSettle();
    show(1);
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    show(0);
    await tester.pumpAndSettle();
    expect(find.text('Trabajos: ficha'), findsOneWidget,
        reason: 'lo que quedó abierto en la otra pestaña sigue ahí');

    // Y en la que se ve, sí.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Trabajos: lista'), findsOneWidget);
  });

  testWidgets('«atrás» funciona en la segunda pestaña', (tester) async {
    await pumpTabs(tester);
    show(1);
    await tester.pumpAndSettle();
    page.push('/ficha');
    await tester.pumpAndSettle();
    expect(find.text('Enlace: ficha'), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Enlace: lista'), findsOneWidget);
  });

  testWidgets('Android sabe si la pestaña que se ve se hace cargo del «atrás»',
      (tester) async {
    final told = <bool>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        told.add(call.arguments as bool);
      }
      return null;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpTabs(tester);
    jobs.push('/ficha');
    await tester.pumpAndSettle();
    expect(told.last, isTrue);

    show(1);
    await tester.pumpAndSettle();
    expect(told.last, isFalse, reason: 'en esta pestaña no hay a dónde volver');

    // Lo que pase en la escondida no cambia la respuesta de la que se ve.
    jobs.pop();
    jobs.push('/ficha');
    await tester.pumpAndSettle();
    expect(told.last, isFalse);

    show(0);
    await tester.pumpAndSettle();
    expect(told.last, isTrue, reason: 'aquí quedó una ficha abierta');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('cerrar un diálogo no le quita el «atrás» a la ficha abierta',
      (tester) async {
    final told = <bool>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        told.add(call.arguments as bool);
      }
      return null;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpTabs(tester);
    jobs.push('/ficha');
    await tester.pumpAndSettle();
    expect(told.last, isTrue);

    Future<void> dialog() async {
      final page = tester.element(find.byType(IndexedStack));
      showDialog<void>(context: page, builder: (_) => const Text('¿Entregar?'));
      await tester.pumpAndSettle();
      expect(told.last, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Entregar?'), findsNothing);
    }

    await dialog();
    expect(find.text('Trabajos: ficha'), findsOneWidget);
    expect(told.last, isTrue, reason: 'la ficha sigue abierta');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Trabajos: lista'), findsOneWidget);
    expect(told.last, isFalse);

    // Sin nada abierto, un diálogo tampoco deja prometido un «atrás».
    await dialog();
    expect(told.last, isFalse);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

class _Tabs extends StatefulWidget {
  const _Tabs({required this.routers, required this.onReady});

  final List<GoRouter> routers;
  final void Function(void Function(int)) onReady;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    widget.onReady((index) => setState(() => _shown = index));
  }

  @override
  Widget build(BuildContext context) => IndexedStack(
        index: _shown,
        sizing: StackFit.expand,
        children: [
          for (final (index, router) in widget.routers.indexed)
            WorkspaceRouterHost(router: router, visible: index == _shown),
        ],
      );
}
