import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/pages/cash_ahead_page.dart';
import 'package:vinabike_erp/modules/accounting/widgets/purchase_budget.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_cash_ahead_service.dart';
import '../support/real_fonts.dart';

/// «cuánto hay, qué viene y cuánto queda para comprar» (2026-12-17).
void main() {
  setUpAll(loadRealFonts);

  late FakeCashAheadService service;
  late List<String> opened;

  setUp(() {
    service = FakeCashAheadService();
    opened = [];
  });

  ThemeData theme(Brightness brightness) => AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      );

  Future<void> pump(
    WidgetTester tester, {
    String? bill,
    Size size = const Size(1200, 1500),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget other(GoRouterState state) {
      opened.add(state.uri.toString());
      return const Scaffold(body: Text('Otra página'));
    }

    final router = GoRouter(
      initialLocation:
          bill == null ? CashAheadPage.route : CashAheadPage.routeFor(bill),
      routes: [
        GoRoute(
          path: CashAheadPage.route,
          builder: (context, state) => CashAheadPage(
            openBill: state.uri.queryParameters['bill'],
            service: service,
            includeWorkspaceShell: false,
          ),
        ),
        GoRoute(path: '/accounting/:page', builder: (_, state) => other(state)),
        GoRoute(path: '/hr/payroll', builder: (_, state) => other(state)),
        GoRoute(path: '/purchases/:id', builder: (_, state) => other(state)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      theme: theme(brightness),
      locale: const Locale('es', 'CL'),
      supportedLocales: const [Locale('es', 'CL')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  testWidgets('dice cuánto queda este mes, qué hay y qué viene',
      (tester) async {
    await pump(tester);
    expect(find.text('Para comprar en diciembre'), findsOneWidget);
    expect(find.text(r'$348.000'), findsOneWidget);
    expect(find.text(r'de $675.000 · comprado $230.000 · pedido $97.000'),
        findsOneWidget);
    expect(find.text('Contada ayer'), findsOneWidget);
    expect(find.text('Cartola al 16 de diciembre'), findsOneWidget);
    expect(find.text('Ventas del 15 y 16 dic'), findsOneWidget);
    expect(find.text(r'$429.000'), findsOneWidget);
    expect(find.text('Por depositar, aparte'), findsOneWidget);
    // Los sueldos de tres lunes son un renglón.
    expect(find.text('Sueldos'), findsOneWidget);
    expect(find.text('Cada lunes · promedio de seis semanas'), findsOneWidget);
    expect(find.text('jueves 17 de diciembre'), findsNothing,
        reason: 'va en el mismo texto que el título');
    expect(find.textContaining('jueves 17 de diciembre', findRichText: true),
        findsOneWidget);
    // Lo que sobra a lo ancho es de la página, no de un margen.
    expect(tester.getRect(key('planned-add')).right, greaterThan(600));
    expect(tester.getRect(key('purchase-month-2026-1')).left, lessThan(140));
  });

  testWidgets('una compra dice si cabe', (tester) async {
    await pump(tester);
    expect(find.textContaining('Cabe', findRichText: true), findsNothing);
    await tester.enterText(key('ahead-spend'), '400000');
    await tester.pumpAndSettle();
    expect(
        find.text(r'Se pasa · $52.000 sobre el presupuesto',
            findRichText: true),
        findsOneWidget);
    await tester.enterText(key('ahead-spend'), '50000');
    await tester.pumpAndSettle();
    expect(
        find.text(r'Cabe · quedan $298.000 para diciembre', findRichText: true),
        findsOneWidget);
  });

  testWidgets('un mes se toca y dice cuánto se compró y qué parte fue',
      (tester) async {
    await pump(tester);
    expect(find.text(r'$230.000 en diciembre'), findsOneWidget);
    expect(find.text(r'16 % de $1.400.000 que van · pedido $97.000'),
        findsOneWidget);
    expect(find.text('Presupuesto · 25 % de lo que entra'), findsOneWidget);
    await tester.tap(key('purchase-month-2026-11'));
    await tester.pumpAndSettle();
    expect(find.text(r'$875.000 en noviembre'), findsOneWidget);
    expect(find.text(r'35 % de $2.500.000 que entraron'), findsOneWidget);
    await tester.tap(key('purchase-month-2025-12'));
    await tester.pumpAndSettle();
    expect(find.text(r'$700.000 en diciembre de 2025'), findsOneWidget);
    await tester.tap(key('purchase-month-2025-12'));
    await tester.pumpAndSettle();
    expect(find.text(r'$230.000 en diciembre'), findsOneWidget);
  });

  group('lo que falta que aparezca en el banco', () {
    setUp(() => service = FakeCashAheadService(cashAheadWaitingRaw()));

    testWidgets('se resta del total y se dice cuánto y qué es', (tester) async {
      await pump(tester);
      expect(find.text('Falta que aparezcan 3 pagos'), findsOneWidget);
      expect(
          find.text('Contador · IVA de noviembre · Sueldos'), findsOneWidget);
      expect(find.text('−\$220.000'), findsOneWidget);
      expect(find.text(r'$780.000'), findsOneWidget);
      expect(find.text(r'$1.000.000'), findsNothing,
          reason: 'esa plata ya salió o se debe');
      expect(find.text('No aparece pagado'), findsNothing,
          reason: 'lo contesta la cartola');
      // La semana que venció ayer todavía se paga.
      expect(
        find.text('Venció el 28 de diciembre · nómina guardada · '
            'después cada lunes'),
        findsOneWidget,
      );
    });

    testWidgets('abierto, cada uno resta en la misma línea y va a lo suyo',
        (tester) async {
      await pump(tester);
      await tester.tap(key('ahead-waiting'));
      await tester.pumpAndSettle();
      expect(find.text('Contador · IVA de noviembre · Sueldos'), findsNothing,
          reason: 'cada uno tiene su renglón');
      expect(find.text('Venció el 21 de diciembre · estimado'), findsOneWidget);
      final edges = {
        for (final amount in [
          '−\$220.000',
          '−\$10.000',
          '−\$90.000',
          '−\$120.000',
          r'$780.000',
        ])
          tester.getTopRight(find.text(amount)).dx.round(),
      };
      expect(edges, hasLength(1), reason: '$edges');
      await tester.tap(key('ahead-waits-wages:2026-12-14'));
      await tester.pumpAndSettle();
      expect(opened.last, '/hr/payroll?voucher=v1');
    });

    testWidgets('uno se puede anotar antes de que llegue la cartola',
        (tester) async {
      await pump(tester);
      await tester.tap(key('ahead-waiting'));
      await tester.pumpAndSettle();
      await tester.tap(key('ahead-waits-vat:2026-11'));
      await tester.pumpAndSettle();
      await tester.tap(key('bill-source-owner'));
      await tester.pumpAndSettle();
      await tester.tap(key('bill-save'));
      await tester.pumpAndSettle(const Duration(milliseconds: 600));
      expect(service.sent, ['pagado vat:2026-11 90000 2026-12-21 owner']);
      expect(find.text('IVA de noviembre · pagado'), findsOneWidget);
    });

    testWidgets('propone un día que esa cartola no alcanza a cubrir',
        (tester) async {
      (service.raw['waiting']! as Map)['through'] = '2026-12-27';
      await pump(tester);
      await tester.tap(key('ahead-waiting'));
      await tester.pumpAndSettle();
      await tester.tap(key('ahead-waits-vat:2026-11'));
      await tester.pumpAndSettle();
      expect(find.text('28 de diciembre'), findsOneWidget,
          reason: 'hasta el 27 no está');
      await tester.tap(key('bill-source-bank'));
      await tester.pumpAndSettle();
      await tester.tap(key('bill-save'));
      await tester.pumpAndSettle(const Duration(milliseconds: 600));
      expect(service.sent, ['pagado vat:2026-11 90000 2026-12-28 bank']);
      expect(find.text('IVA de noviembre · pagado, llega con la cartola'),
          findsOneWidget);
    });

    testWidgets('uno que ya se dijo que salió del banco no pide nada más',
        (tester) async {
      (((service.raw['waiting']! as Map)['items'] as List).first
          as Map)['paid'] = '2026-12-22';
      await pump(tester);
      await tester.tap(key('ahead-waiting'));
      await tester.pumpAndSettle();
      expect(find.text('Pagado el 22 de diciembre'), findsOneWidget);
      await tester.tap(key('ahead-waits-planned:p1:2026-12-20'));
      await tester.pumpAndSettle();
      expect(key('bill-save'), findsNothing);
      expect(find.text(r'$780.000'), findsOneWidget,
          reason: 'y sigue restando');
    });

    testWidgets('desde «Hoy» se abre con ese pago listo', (tester) async {
      await pump(tester, bill: 'vat:2026-11', size: const Size(400, 800));
      expect(key('bill-source-bank'), findsOneWidget);
      expect(tester.getRect(key('ahead-waits-vat:2026-11')).top,
          inInclusiveRange(0, 800));
    });

    testWidgets('dos semanas que se deben son dos deudas', (tester) async {
      final bills =
          (service.raw['bills']! as List).cast<Map<String, Object?>>();
      bills.insert(2, {
        ...bills[2],
        'key': 'wages:2026-12-14',
        'amount': 120000,
        'on': '2026-12-21',
        'missing': '2026-12-28',
        'ref': 'v1',
      });
      service.raw.remove('waiting');
      await pump(tester);
      expect(find.text('Sueldos'), findsNWidgets(2));
      expect(
        find.text('Venció el 21 de diciembre · nómina guardada · '
            'no está en la cartola al 28 dic'),
        findsOneWidget,
      );
      expect(find.textContaining('después cada lunes'), findsOneWidget);
      await tester.tap(key('ahead-wages-wages:2026-12-14'));
      await tester.pumpAndSettle();
      expect(opened.last, '/hr/payroll?voucher=v1');
    });

    for (final (name, size, brightness, scale) in [
      ('teléfono claro', const Size(375, 760), Brightness.light, 1.0),
      (
        'teléfono oscuro con letra grande',
        const Size(360, 760),
        Brightness.dark,
        1.6
      ),
      ('escritorio oscuro', const Size(1280, 900), Brightness.dark, 1.0),
    ]) {
      testWidgets('cabe en $name, con todo abierto', (tester) async {
        await pump(tester,
            bill: 'vat:2026-11',
            size: size,
            brightness: brightness,
            textScale: scale);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
            key('ahead-waits-wages:2026-12-14'), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('sin compras en tres meses no se inventa un presupuesto',
      (tester) async {
    service.raw.remove('month');
    await pump(tester);
    expect(find.textContaining('Para comprar'), findsNothing);
    expect(key('ahead-spend'), findsNothing);
    expect(find.text('Hay hoy'), findsOneWidget);
    expect(find.text('Lo que viene'), findsOneWidget);
  });

  testWidgets('lo que no aparece pagado se anota con de dónde salió',
      (tester) async {
    await pump(tester);
    await tester.tap(key('ahead-settle-vat:2026-10'));
    await tester.pumpAndSettle();
    expect(find.text('20 de noviembre'), findsOneWidget);
    // Sin decir de dónde salió no se guarda.
    await tester.tap(key('bill-save'));
    await tester.pumpAndSettle();
    expect(service.sent, isEmpty);
    expect(find.text(r'De lo que iba al banco · $30.000'), findsOneWidget);
    await tester.tap(key('bill-source-owner'));
    await tester.enterText(key('bill-amount'), '21500');
    await tester.pumpAndSettle();
    await tester.tap(key('bill-save'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent, ['pagado vat:2026-10 21500 2026-11-20 owner']);
    expect(find.text('IVA de octubre · pagado'), findsOneWidget);
    expect(find.text('No aparece pagado'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent.last, 'deshacer vat:2026-10');
  });

  testWidgets('si no se debía, no pide monto ni fecha', (tester) async {
    await pump(tester);
    await tester.tap(key('ahead-settle-vat:2026-10'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-source-none'));
    await tester.pumpAndSettle();
    expect(key('bill-amount'), findsNothing);
    await tester.tap(key('bill-save'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent, ['pagado vat:2026-10 20000 2026-12-17 none']);
    expect(find.text('IVA de octubre · no se debía'), findsOneWidget);
  });

  testWidgets('si no llega, lo escrito sigue ahí', (tester) async {
    service.failures.add(const PostgrestException(message: 'sin red'));
    await pump(tester);
    await tester.tap(key('ahead-settle-vat:2026-10'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-source-cash'));
    await tester.enterText(key('bill-amount'), '19000');
    await tester.pumpAndSettle();
    await tester.tap(key('bill-save'));
    await tester.pumpAndSettle();
    expect(find.text(r'19.000'), findsOneWidget);
    await tester.tap(key('bill-save'), warnIfMissed: false);
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent, hasLength(2));
    expect(find.text('No aparece pagado'), findsNothing);
  });

  testWidgets('un aviso con «Deshacer» se cierra solo', (tester) async {
    await pump(tester);
    await tester.tap(key('ahead-settle-vat:2026-10'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-source-none'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-save'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(find.text('Deshacer'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('se agrega un pago con su fecha y cada cuánto', (tester) async {
    await pump(tester);
    await tester.tap(key('planned-add'));
    await tester.pumpAndSettle();
    await tester.enterText(key('planned-label'), 'Patente comercial');
    await tester.enterText(key('planned-amount'), '70000');
    await tester.pumpAndSettle();
    await tester.tap(key('planned-save'));
    await tester.pumpAndSettle();
    expect(service.sent, isEmpty, reason: 'falta cuándo');
    await tester.tap(key('planned-on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('31'));
    await tester.tap(find.text('ACEPTAR'));
    await tester.pumpAndSettle();
    expect(find.text('31 de diciembre'), findsOneWidget);
    await tester.tap(key('planned-halfYearly'));
    await tester.pumpAndSettle();
    await tester.tap(key('planned-save'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent, ['guardar Patente comercial 70000 2026-12-31 6']);
    expect(key('planned-label'), findsNothing);
  });

  testWidgets('uno agregado se cambia o se quita', (tester) async {
    await pump(tester);
    await tester.tap(key('ahead-bill-planned:p1:2026-12-20'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-edit'));
    await tester.pumpAndSettle();
    await tester.enterText(key('planned-amount'), '12000');
    await tester.pumpAndSettle();
    await tester.tap(key('planned-save'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent, ['guardar Contador 12000 2026-12-20 1']);
    await tester.tap(key('ahead-bill-planned:p2:2027-01-05'));
    await tester.pumpAndSettle();
    await tester.tap(key('bill-edit'));
    await tester.pumpAndSettle();
    await tester.tap(key('planned-remove'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent.last, 'quitar Máquina nueva 1400000 2027-01-05 null');
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.sent.last, 'guardar Máquina nueva 1400000 2027-01-05 null');
  });

  testWidgets('el IVA no se cambia a mano', (tester) async {
    await pump(tester);
    await tester.tap(key('ahead-bill-vat:2026-11'));
    await tester.pumpAndSettle();
    expect(key('bill-edit'), findsNothing);
    // Todavía no vence: se propone hoy, no el domingo.
    expect(find.text('17 de diciembre'), findsOneWidget);
  });

  testWidgets('desde «Hoy» se abre con ese pago listo', (tester) async {
    await pump(tester, bill: 'vat:2026-10', size: const Size(400, 800));
    expect(key('bill-source-bank'), findsOneWidget);
    expect(
      tester.getRect(key('ahead-settle-vat:2026-10')).top,
      inInclusiveRange(0, 800),
      reason: 'la página baja hasta él',
    );
  });

  testWidgets('cada parte lleva a lo suyo', (tester) async {
    await pump(tester);
    for (final (what, where) in [
      ('Caja', '/accounting/cash'),
      ('Banco', '/accounting/bank-reconciliation'),
      ('Sueldos', '/hr/payroll'),
      ('Mayorista Prueba', '/purchases/c1'),
    ]) {
      await tester.tap(find.text(what));
      await tester.pumpAndSettle();
      expect(opened.last, where);
      GoRouter.of(tester.element(find.text('Otra página'))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('la nómina guardada va con su monto y abre esa semana',
      (tester) async {
    final first = (service.raw['bills']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((bill) => bill['kind'] == 'wages');
    first
      ..['amount'] = 200000
      ..['ref'] = 'v1'
      ..remove('estimated');
    await pump(tester);
    expect(
      find.descendant(
          of: key('ahead-wages'), matching: find.textContaining('200.000')),
      findsOneWidget,
    );
    expect(find.textContaining('nómina guardada'), findsOneWidget);
    await tester.tap(find.text('Sueldos'));
    await tester.pumpAndSettle();
    expect(opened.last, '/hr/payroll?voucher=v1');
  });

  testWidgets('los montos de una lista terminan en la misma línea',
      (tester) async {
    await pump(tester);
    final edges = {
      for (final amount in [
        r'$100.000',
        r'$280.000',
        r'$49.000',
        r'$429.000',
        r'$90.000',
        r'$1.400.000',
      ])
        tester.getTopRight(find.text(amount).last).dx.round(),
    };
    expect(edges, hasLength(1), reason: '$edges');
  });

  testWidgets('si lo que hay no cubre lo que viene, va primero en la lista',
      (tester) async {
    service.raw
      ..['short'] = 85000
      ..['tight'] = '2027-01-04';
    await pump(tester);
    expect(find.text('Falta para cubrirlo'), findsOneWidget);
    expect(find.text(r'$85.000'), findsOneWidget);
    expect(find.textContaining('La semana del 4 de enero'), findsOneWidget);
    // Es otra cuenta: lo que se puede comprar no cambia.
    expect(find.text(r'$348.000'), findsOneWidget);
  });

  for (final (name, size, brightness, scale) in [
    ('teléfono claro', const Size(375, 760), Brightness.light, 1.0),
    (
      'teléfono oscuro con letra grande',
      const Size(360, 760),
      Brightness.dark,
      1.6
    ),
    ('tableta', const Size(800, 1100), Brightness.light, 1.0),
    ('escritorio oscuro', const Size(1280, 900), Brightness.dark, 1.0),
  ]) {
    testWidgets('cabe en $name, con todo abierto', (tester) async {
      await pump(tester,
          bill: 'vat:2026-10',
          size: size,
          brightness: brightness,
          textScale: scale);
      expect(tester.takeException(), isNull);
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(key('purchase-month-2026-11'), -200,
          scrollable: list);
      await tester.tap(key('purchase-month-2026-11'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(key('planned-add'), 300,
          scrollable: list);
      await tester.pumpAndSettle();
      await tester.tap(key('planned-add'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(key('planned-save')).bottom,
          lessThanOrEqualTo(size.height),
          reason: 'lo que se abre se ve entero');
      for (final button
          in tester.widgetList<AIRowButton>(find.byType(AIRowButton))) {
        expect(button.width, AIRowButton.columnWidth);
      }
    });
  }

  testWidgets('un error de lectura se puede reintentar', (tester) async {
    service.loadFailure = Exception('sin red');
    await pump(tester);
    expect(find.text('No cargó'), findsOneWidget);
    service.loadFailure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text(r'$348.000'), findsOneWidget);
  });

  group('en un pedido', () {
    Future<void> budget(WidgetTester tester, int amount) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme(Brightness.light),
        home: Scaffold(
          body: PurchaseBudget(
            amount: amount,
            service: service,
            onOpen: () => opened.add('disponible'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('dice si cabe, con IVA', (tester) async {
      await budget(tester, 59500);
      expect(find.text('Para comprar en diciembre'), findsOneWidget);
      expect(find.text(r'$348.000'), findsOneWidget);
      expect(find.text(r'$59.500'), findsOneWidget);
      expect(find.text(r'de $675.000 · comprado $230.000 · pedido $97.000'),
          findsOneWidget);
      expect(
          find.text(r'Cabe · quedan $289.000 para diciembre',
              findRichText: true),
          findsOneWidget);
      await tester.tap(key('purchase-budget'));
      expect(opened, ['disponible']);
    });

    testWidgets('quien compra sin contabilidad ve cuánto, y no de dónde',
        (tester) async {
      // Lo que devuelve `purchase_budget_v1` sin acceso contable.
      service.raw['month'] = {
        'month': '2026-12-01',
        'left': 296000,
        'bought': 415000,
        'ordered': 86000,
      };
      await budget(tester, 118431);
      expect(find.text(r'$296.000'), findsOneWidget);
      expect(find.text(r'$118.431'), findsOneWidget);
      expect(
          find.text(r'Cabe · quedan $178.000 para diciembre',
              findRichText: true),
          findsOneWidget);
      expect(find.textContaining('comprado'), findsNothing);
      await tester.tap(key('purchase-budget'), warnIfMissed: false);
      expect(opened, isEmpty, reason: 'la cuenta entera no se le abre');

      await tester.pumpWidget(const SizedBox());
      await budget(tester, 1300000);
      expect(
          find.text(r'Se pasa · $1.004.000 sobre el presupuesto',
              findRichText: true),
          findsOneWidget);
    });

    testWidgets('un mes ya pasado no ofrece plata', (tester) async {
      service.raw['month'] = purchaseMonthRaw(left: -30000);
      await budget(tester, 59500);
      expect(find.text('Pasado en diciembre'), findsOneWidget);
      expect(find.text(r'$30.000'), findsOneWidget);
      expect(find.textContaining(r'Se pasa · $90.000', findRichText: true),
          findsOneWidget);
    });

    testWidgets('sin presupuesto todavía, no estorba', (tester) async {
      service.raw.remove('month');
      await budget(tester, 59500);
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('quien no compra no lo ve', (tester) async {
      service.loadFailure = const PostgrestException(
          message: 'purchase_budget_forbidden', code: '42501');
      await budget(tester, 59500);
      expect(find.byType(Text), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
