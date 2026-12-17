import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/pages/month_review_page.dart';
import 'package:vinabike_erp/modules/accounting/widgets/month_review_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_month_review_service.dart';
import '../support/real_fonts.dart';

/// «cuánto quedó cada mes, por qué y qué falta para creerle» (2026-12-17).
void main() {
  setUpAll(loadRealFonts);

  late FakeMonthReviewService service;
  late List<String> opened;

  setUp(() {
    service = FakeMonthReviewService();
    opened = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    String? month,
    Size size = const Size(1280, 1500),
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
      initialLocation: month == null
          ? MonthReviewPage.route
          : '${MonthReviewPage.route}?month=$month',
      routes: [
        GoRoute(
          path: MonthReviewPage.route,
          builder: (context, state) => MonthReviewPage(
            month: state.uri.queryParameters['month'],
            service: service,
            includeWorkspaceShell: false,
          ),
        ),
        GoRoute(path: '/accounting/:page', builder: (_, state) => other(state)),
        GoRoute(
            path: '/accounting/expenses/:id',
            builder: (_, state) => other(state)),
        GoRoute(
            path: '/sales/invoices/:id', builder: (_, state) => other(state)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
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
  Finder inside(String within, Finder what) =>
      find.descendant(of: key(within), matching: what);
  // El signo lleva un unificador para no separarse de su monto.
  Finder fact(String text) => find.byWidgetPredicate((widget) =>
      widget is RichText &&
      widget.text.toPlainText().replaceAll('⁠', '') == text);

  testWidgets('abre el último mes que terminó, contra el anterior',
      (tester) async {
    await pump(tester);
    expect(service.asked, [null]);
    expect(find.text('En noviembre quedaron'), findsOneWidget);
    expect(tester.widget<Text>(key('month-figure')).data, r'$170.000');
    expect(find.text(r'En octubre quedaron $236.000'), findsOneWidget);
    expect(find.textContaining('Cerrado el 4 de diciembre', findRichText: true),
        findsNWidgets(2),
        reason: 'junto al título, y donde dice qué cambió desde entonces');
    expect(find.text('contra octubre'), findsOneWidget);
    expect(fact(r'$81.000 menos · Repuestos −$100.000'), findsOneWidget);
    expect(fact(r'$2.000 menos'), findsOneWidget);
    expect(fact('Igual'), findsOneWidget);
    expect(find.text('−\$250.000'), findsNWidgets(2),
        reason: 'la mercadería y los sueldos restan');
    expect(find.text('Quedaron'), findsOneWidget);
  });

  testWidgets('una parte se abre por dentro, con los dos meses',
      (tester) async {
    await pump(tester);
    expect(key('month-lines-sales'), findsNothing);
    await tester.tap(key('month-part-sales'));
    await tester.pumpAndSettle();
    expect(inside('month-lines-sales', find.text('octubre')), findsOneWidget);
    expect(inside('month-lines-sales', find.text(r'$600.000')), findsOneWidget);
    expect(inside('month-lines-sales', find.text(r'$500.000')), findsOneWidget);
    expect(inside('month-lines-sales', find.text('−\$19.000')), findsOneWidget);
    expect(inside('month-lines-sales', find.text('—')), findsOneWidget,
        reason: 'lo que este mes no hubo');
    // Abrir otra cierra ésta.
    await tester.tap(key('month-part-other'));
    await tester.pumpAndSettle();
    expect(key('month-lines-sales'), findsNothing);
    expect(
        inside('month-lines-other', find.text('Honorarios')), findsOneWidget);
    // El arriendo no tiene nada adentro: no se abre.
    await tester.tap(key('month-part-rent'));
    await tester.pumpAndSettle();
    expect(key('month-lines-rent'), findsNothing);
    expect(key('month-lines-other'), findsOneWidget);
    await tester.tap(key('month-warehouse'));
    await tester.pumpAndSettle();
    expect(inside('month-lines-warehouse', find.text('Faltó al contar')),
        findsOneWidget);
    expect(inside('month-lines-warehouse', find.text('−\$36.000')),
        findsOneWidget);
  });

  testWidgets('una barra abre su mes, y lo abierto sigue abierto',
      (tester) async {
    await pump(tester);
    await tester.tap(key('month-part-sales'));
    await tester.pumpAndSettle();
    await tester.tap(key('month-2026-09'));
    await tester.pumpAndSettle();
    expect(service.asked, [null, '2026-09']);
    expect(find.text('En septiembre faltaron'), findsOneWidget);
    expect(tester.widget<Text>(key('month-figure')).data, r'$45.000');
    expect(find.text(r'En agosto faltaron $245.000'), findsOneWidget);
    expect(find.text('Faltaron'), findsOneWidget);
    expect(find.text('Todo explicado'), findsOneWidget);
    expect(find.text('Cambió después de cerrar'), findsNothing);
    await tester.tap(key('month-2026-11'));
    await tester.pumpAndSettle();
    expect(key('month-lines-sales'), findsOneWidget);
  });

  testWidgets('la cifra responde al tiro, y lo de adentro no miente',
      (tester) async {
    await pump(tester);
    service.gate = Completer<void>();
    await tester.tap(key('month-2026-09'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('month-figure')).data, r'$45.000');
    expect(find.text('contra octubre').hitTestable(), findsNothing,
        reason: 'lo de noviembre ya no se puede tocar');
    final faded = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
    expect(faded.opacity, lessThan(.5));
    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('contra agosto'), findsOneWidget);
  });

  testWidgets('si un mes no carga, se queda el que estaba', (tester) async {
    await pump(tester);
    service.loadFailures.add(const PostgrestException(message: 'sin red'));
    await tester.tap(key('month-2026-09'));
    await tester.pumpAndSettle();
    expect(find.text('En noviembre quedaron'), findsOneWidget);
    expect(find.textContaining('No cargó'), findsOneWidget);
    expect(find.text('contra octubre').hitTestable(), findsOneWidget);
  });

  testWidgets('la primera lectura que falla se reintenta', (tester) async {
    service.loadFailures.add(const PostgrestException(message: 'sin red'));
    await pump(tester);
    expect(find.text('No cargó'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('En noviembre quedaron'), findsOneWidget);
  });

  testWidgets('el mes que va corriendo no se compara ni está cerrado',
      (tester) async {
    await pump(tester, month: '2026-12');
    expect(service.asked, ['2026-12']);
    expect(find.text('En diciembre, hasta el 17, faltan'), findsOneWidget);
    expect(find.textContaining('contra'), findsNothing);
    expect(find.textContaining('Cerrado', findRichText: true), findsNothing);
    expect(fact('Según las horas marcadas'), findsOneWidget);
    expect(fact('Lo que va del mes'), findsOneWidget);
    expect(find.text('Faltan'), findsOneWidget);
    // Sólo queda algo que llega solo.
    expect(find.text('Todavía falta'), findsOneWidget);
    expect(find.text('Por revisar'), findsNothing);
  });

  testWidgets('lo que hay que revisar dice cuál es y lleva ahí',
      (tester) async {
    await pump(tester);
    expect(find.text('Por revisar'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'el IVA todavía no vence');
    expect(tester.getTopLeft(key('month-check-vat:2026-11')).dy,
        greaterThan(tester.getTopLeft(key('month-check-owed')).dy),
        reason: 'lo que no hay que hacer va al final');
    await tester.tap(key('month-check-owed'));
    await tester.pumpAndSettle();
    expect(fact('FV-1 · 15 de noviembre'), findsOneWidget);
    await tester.tap(find.text('Cliente Prueba'));
    await tester.pumpAndSettle();
    expect(opened.last, '/sales/invoices/f1');
    GoRouter.of(tester.element(find.text('Otra página'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(key('month-check-bank'));
    await tester.pumpAndSettle();
    expect(find.text('−\$59.000'), findsOneWidget);
    for (final (what, where) in [
      (find.text('TRASPASO A: Prueba'), '/accounting/bank-reconciliation'),
      (key('month-check-cash'), '/accounting/cash'),
      (
        key('month-check-vat:2026-11'),
        '/accounting/available?bill=vat%3A2026-11'
      ),
    ]) {
      await tester.tap(what);
      await tester.pumpAndSettle();
      expect(opened.last, where);
      GoRouter.of(tester.element(find.text('Otra página'))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('lo que cambió después de cerrar se ve y se deja así',
      (tester) async {
    await pump(tester);
    expect(find.text('Cambió después de cerrar'), findsOneWidget);
    expect(fact('Gasto del 5 de noviembre'), findsOneWidget);
    expect(find.text('−\$12.000'), findsOneWidget);
    expect(find.text(r'+$5.000'), findsOneWidget);
    expect(find.text(r'Quedaban $177.000'), findsOneWidget);
    await tester.tap(find.text('Ferretería Prueba'));
    await tester.pumpAndSettle();
    expect(opened.last, '/accounting/expenses/g1');
    GoRouter.of(tester.element(find.text('Otra página'))).pop();
    await tester.pumpAndSettle();
    // Si no llega, sigue ahí.
    service.acceptFailures.add(const PostgrestException(message: 'sin red'));
    await tester.tap(key('month-accept'));
    await tester.pumpAndSettle();
    expect(find.text('Cambió después de cerrar'), findsOneWidget);
    await tester.tap(key('month-accept'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(service.accepted, ['2026-11', '2026-11']);
    expect(find.text('Cambió después de cerrar'), findsNothing);
  });

  testWidgets('un taller sin ventas lo dice', (tester) async {
    service.months = [];
    await pump(tester);
    expect(find.text('Sin ventas todavía'), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets('en el teléfono se pasa de a un mes', (tester) async {
    await pump(tester, size: const Size(390, 844));
    expect(tester.getSize(key('month-back')), const Size(48, 48));
    await tester.tap(key('month-back'));
    await tester.pumpAndSettle();
    await tester.tap(key('month-back'));
    await tester.pumpAndSettle();
    expect(service.asked.last, '2026-09');
    for (var taps = 0; taps < 3; taps++) {
      // Sin esperar lo de adentro: la cifra ya cambió.
      await tester.tap(key('month-next'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(service.asked.last, '2026-12');
    expect(tester.widget<IconButton>(key('month-next')).onPressed, isNull,
        reason: 'no hay otro después');
  });

  testWidgets('las barras dicen su mes a quien no las ve', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
        tester.getSemantics(key('month-2026-09')),
        matchesSemantics(
          label: r'En septiembre faltaron $45.000',
          isButton: true,
          hasSelectedState: true,
          hasTapAction: true,
        ));
    handle.dispose();
  });

  testWidgets('los montos terminan en la misma línea', (tester) async {
    await pump(tester);
    final edges = {
      for (final amount in [
        r'$800.000',
        '−\$110.000',
        '−\$20.000',
        '−\$34.000'
      ])
        tester.getTopRight(find.text(amount)).dx.round(),
      tester
          .getTopRight(find
              .descendant(
                of: find.byType(MonthReviewView),
                matching: find.text(r'$170.000'),
              )
              .last)
          .dx
          .round(),
    };
    expect(edges, hasLength(1), reason: '$edges');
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
    ('escritorio', const Size(1440, 900), Brightness.dark, 1.0),
    (
      'escritorio con letra grande',
      const Size(1100, 900),
      Brightness.light,
      1.4
    ),
  ]) {
    testWidgets('cabe entera: $name', (tester) async {
      await pump(tester, size: size, brightness: brightness, textScale: scale);
      expect(tester.takeException(), isNull);
      await tester.tap(key('month-part-sales'));
      await tester.pumpAndSettle();
      for (final what in ['month-check-bank', 'month-accept']) {
        await tester.scrollUntilVisible(key(what), 240,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        if (what == 'month-check-bank') await tester.tap(key(what));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
