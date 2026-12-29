import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/pages/expenses_page.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_expenses.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Gastos, por mes y sin lo que nunca sirvió (dueño, 2026-12-29).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321',
        publishableKey: 'local',
        httpClient: MockClient((_) async => http.Response('[]', 200)));
  });

  late FakeExpenseBase base;
  late RightToolbarService toolbar;
  late FinancialProjectionRefreshCoordinator changes;
  late List<String> opened;

  setUp(() {
    base = FakeExpenseBase();
    toolbar = RightToolbarService();
    changes = FinancialProjectionRefreshCoordinator(
        coalesceWindow: const Duration(milliseconds: 1));
    opened = [];
  });

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 1000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool startsEntry = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manager = WorkspaceManager(sessionIdentity: 'expenses-page-test');
    final workspace = manager.activeWorkspace!
      ..isPinned = true
      ..pinnedRouteRoot = '/accounting/expenses';
    Widget other(GoRouterState state) {
      opened.add(state.uri.toString());
      return Scaffold(
        body: Builder(
          builder: (context) => TextButton(
              onPressed: () => context.pop(), child: const Text('Volver')),
        ),
      );
    }

    final router = GoRouter(initialLocation: '/accounting/expenses', routes: [
      GoRoute(
        path: '/accounting/expenses',
        builder: (_, __) =>
            ExpensesPage(startsEntry: startsEntry, fetch: base.fetch),
      ),
      GoRoute(
          path: '/accounting/expenses/:id',
          builder: (_, state) => other(state)),
      GoRoute(
          path: '/accounting/accounts', builder: (_, state) => other(state)),
    ]);
    addTearDown(router.dispose);
    addTearDown(manager.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<NavigationService>(
            create: (_) => NavigationService()),
        ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
        ChangeNotifierProvider<AppearanceService>(
            create: (_) => AppearanceService()),
        ChangeNotifierProvider<ChatProvider>(create: (_) => ChatProvider()),
        Provider<Workspace>.value(value: workspace),
        ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
        Provider<FinancialProjectionRefreshCoordinator>.value(value: changes),
        ChangeNotifierProvider<TenantService>(
            create: (_) => TenantService.testing(
                currentUserId: () => 'user',
                profileLookup: (_) async => [
                      {'tenant_id': 'shop'}
                    ])),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        locale: const Locale('es', 'CL'),
        supportedLocales: const [Locale('es', 'CL')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [
    ('computador', const Size(1440, 900)),
    ('con-panel', const Size(960, 900)),
    ('telefono', const Size(412, 915)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('captura: $name, ${brightness.name}', (tester) async {
        await pump(tester, size: size, brightness: brightness);
        expect(tester.takeException(), isNull);
        await captureFrame('gastos-despues-$name-${brightness.name}');
      });
    }
  }

  testWidgets(
      'cada mes con su total; el que corre, contra el anterior a esta '
      'altura', (tester) async {
    await pump(tester);
    expect(find.text('Diciembre'), findsOneWidget);
    expect(find.text(r'$1.027.920'), findsOneWidget);
    expect(find.text(r'noviembre al 29: $692.000'), findsOneWidget);
    expect(find.text('Noviembre'), findsOneWidget);
    expect(find.text(r'$730.600'), findsOneWidget);
    expect(find.text('Octubre'), findsOneWidget);
    expect(find.textContaining('octubre al'), findsNothing,
        reason: 'un mes entero se compara con su propio encabezado');
    for (final gone in ['Pendiente', 'Programado', 'Parcial', 'Pagado']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('una fila dice qué fue, a quién, en qué y con qué',
      (tester) async {
    await pump(tester);
    String line(String id) => tester
        .widgetList<RichText>(find.descendant(
            of: key('expense-$id'), matching: find.byType(RichText)))
        .map((text) => text.text.toPlainText())
        .where((text) => text.length > 1)
        .join(' | ');
    expect(line('g-0'),
        r'lun 28 | X1 Alcohol Isopropilico   Ferretería El Roble | Insumos de Taller | Efectivo | $4.950');
    expect(line('g-4'),
        r'mié 23 | Flete compra 8841 · Ciclo Norte   Transportes del Sur | Gastos por Transporte | Efectivo | $12.400');
    expect(line('g-6'),
        r'sáb 19 | Desoxidante · Cepillo Metalico | Insumos de Taller | Efectivo | $6.500');
    await tester.tap(key('expense-g-0'));
    await tester.pumpAndSettle();
    expect(opened, ['/accounting/expenses/g-0']);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(key('expense-g-0'), findsOneWidget);
  });

  testWidgets('los sueldos de un día son una línea que se abre',
      (tester) async {
    await pump(tester);
    final group = key('sueldos-2026-12-27');
    expect(
        find.descendant(
            of: group,
            matching: find.textContaining('3 sueldos   Ana, Beto y Carla',
                findRichText: true)),
        findsOneWidget);
    expect(find.descendant(of: group, matching: find.text(r'$298.500')),
        findsOneWidget);
    expect(find.descendant(of: group, matching: find.text('Varios')),
        findsOneWidget);
    expect(find.text('Ana Soto'), findsNothing);
    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(key('expense-g-1'), findsOneWidget);
    expect(key('expense-g-3'), findsOneWidget);
    await captureFrame('gastos-despues-sueldos-light');
    await tester.tap(key('expense-g-2'));
    await tester.pumpAndSettle();
    expect(opened, ['/accounting/expenses/g-2']);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    await tester.tap(key('sueldos-2026-12-27'));
    await tester.pumpAndSettle();
    expect(key('expense-g-1'), findsNothing);
  });

  testWidgets('se busca en la base, no en lo que ya bajó', (tester) async {
    await pump(tester);
    base.asked.clear();
    await tester.enterText(key('expenses-search'), 'Cámara');
    await tester.pump(const Duration(milliseconds: 100));
    expect(base.asked, isEmpty, reason: 'espera a que se deje de escribir');
    await tester.pumpAndSettle();
    expect(base.asked.single['patterns'], ['camara']);
    expect(base.asked.single['page'], 1);
    expect(find.text(r'1 gasto · $26.400'), findsOneWidget);
    expect(find.text('Diciembre'), findsNothing);
    await tester.enterText(key('expenses-search'), 'nada de nada');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Ningún gasto calza'), findsOneWidget);
    await tester.tap(key('expenses-clear'));
    await tester.pumpAndSettle();
    expect(find.text('Diciembre'), findsOneWidget);
    expect(key('expenses-clear'), findsNothing);
  });

  testWidgets('la categoría es la de Inicio, y dice cuánto se fue en cada una',
      (tester) async {
    await pump(tester);
    await tester.tap(key('expenses-kind'));
    await tester.pumpAndSettle();
    await captureFrame('gastos-despues-categoria-light');
    expect(find.text('Todas'), findsOneWidget);
    expect(find.text(r'$1.260.000'), findsOneWidget);
    await tester.tap(key('expenses-kind-6201'));
    await tester.pumpAndSettle();
    expect(base.asked.last['kind'], '6201');
    expect(find.text(r'3 gastos · $1.260.000'), findsOneWidget);
    expect(
        find.descendant(
            of: key('expenses-kind'),
            matching: find.text('Arriendo de Locales')),
        findsOneWidget);
    // Quitarla es elegir todas.
    await tester.tap(key('expenses-kind'));
    await tester.pumpAndSettle();
    await tester.tap(key('expenses-kind-all'));
    await tester.pumpAndSettle();
    expect(base.asked.last.containsKey('kind'), isFalse);
  });

  testWidgets('las fechas se eligen con sus atajos', (tester) async {
    await pump(tester);
    await tester.tap(key('expenses-dates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mes anterior'));
    await tester.pumpAndSettle();
    if (find.text('Aplicar').evaluate().isNotEmpty) {
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
    }
    expect(base.asked.last['from'], '2026-11-01');
    expect(base.asked.last['to'], '2026-11-30');
    expect(find.text('Mes anterior'), findsOneWidget);
    expect(find.text('Diciembre'), findsNothing);
    expect(find.text('Noviembre'), findsOneWidget);
  });

  testWidgets('lo que falta pagar aparece arriba sólo si hay', (tester) async {
    await pump(tester);
    expect(key('expenses-owed'), findsNothing);
    base.expenses.add(FakeExpense(DateTime(2026, 12, 20), 90000,
        kind: '7001', notes: 'Herramientas', owes: 40000));
    changes.recordCommitted(const FinancialProjectionChange(
        kind: FinancialProjectionChangeKind.expense,
        origin: FinancialProjectionChangeOrigin.remoteRealtime));
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(r'Por pagar $40.000'), findsOneWidget,
        reason: 'lo anota otro y la lista se pone al día sola');
    expect(find.text(r'Falta $40.000'), findsOneWidget);
    await tester.tap(key('expenses-owed'));
    await tester.pumpAndSettle();
    expect(base.asked.last['owed'], isTrue);
    expect(find.text(r'1 gasto · $90.000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('sin llevar la contabilidad se ven los gastos y no los totales',
      (tester) async {
    base = FakeExpenseBase(books: false);
    await pump(tester);
    expect(find.text('Diciembre'), findsOneWidget);
    expect(find.text(r'$1.027.920'), findsNothing);
    expect(find.textContaining('noviembre al'), findsNothing);
    await tester.tap(key('expenses-kind'));
    await tester.pumpAndSettle();
    expect(find.text(r'$1.260.000'), findsNothing);
    expect(key('expenses-accounts'), findsNothing);
  });

  testWidgets('si no se puede leer, queda lo último y se reintenta',
      (tester) async {
    await pump(tester);
    base.fails = true;
    await tester.enterText(key('expenses-search'), 'arriendo');
    await tester.pumpAndSettle();
    expect(
        find.textContaining('No se pudieron leer los gastos'), findsOneWidget);
    expect(find.text('Diciembre'), findsOneWidget);
    base.fails = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text(r'3 gastos · $1.260.000'), findsOneWidget);
    expect(find.textContaining('No se pudieron leer'), findsNothing);
  });

  testWidgets('«Nuevo gasto» se anota al lado en el computador',
      (tester) async {
    await pump(tester);
    await tester.tap(key('expenses-new'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.expenses);
    expect(opened, isEmpty);
    toolbar.close();
    await pump(tester, startsEntry: true);
    expect(toolbar.activeTool, ToolbarTool.expenses);
  });

  testWidgets('y en su página en el teléfono, donde nada se corta',
      (tester) async {
    await pump(tester, size: const Size(360, 780), textScale: 1.3);
    expect(tester.takeException(), isNull);
    await tester.tap(key('expenses-new'));
    await tester.pumpAndSettle();
    expect(opened, ['/accounting/expenses/new']);
    expect(toolbar.activeTool, isNull);
  });

  testWidgets('la página siguiente se pide al llegar a ella', (tester) async {
    base = FakeExpenseBase(expenses: [
      for (var n = 0; n < 150; n++)
        FakeExpense(DateTime(2026, 12, 28).subtract(Duration(days: n)), 1000,
            kind: '7001', notes: 'Compra $n'),
    ]);
    await pump(tester);
    expect(base.asked, hasLength(1));
    expect(find.text('Compra 0'), findsOneWidget);
    final position = tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(base.asked.map((q) => q['page']), containsAll([1, 3]));
    expect(tester.takeException(), isNull);
  });
}
