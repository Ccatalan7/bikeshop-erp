import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/pages/cash_count_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/cash_page.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_cash_count_service.dart';
import '../support/real_fonts.dart';

/// «podría haber algún contador en el programa para hacer conteo de caja… y que
/// haya opciones para que se condiga con las facturas» (el taller, 2026-08-24).
DateTime _closing() => DateTime.utc(2026, 12, 17, 21, 50);

void main() {
  setUpAll(loadRealFonts);

  late FakeCashCountService service;
  late List<String> opened;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RecordIdentities.resetForTest();
    FormDrafts.store = SharedPreferencesFormDraftStore();
    FormDrafts.currentUserId = () => 'persona-prueba';
    service = FakeCashCountService();
    opened = [];
  });
  tearDown(() => FormDrafts.currentUserId = () => null);

  Future<void> pump(
    WidgetTester tester, {
    String location = CashCountPage.route,
    Size size = const Size(1200, 1000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = CashCountController(service: service, clock: _closing);
    addTearDown(controller.dispose);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(location),
              child: const Text('Abrir'),
            ),
          ),
        ),
        GoRoute(
          path: CashCountPage.cashRoute,
          builder: (context, state) => CashPage(
            service: service,
            includeWorkspaceShell: false,
            clock: _closing,
          ),
        ),
        GoRoute(
          path: CashCountPage.route,
          builder: (context, state) => CashCountPage(
            controller: controller,
            includeWorkspaceShell: false,
            clock: _closing,
          ),
        ),
        for (final path in [
          '/accounting/expenses/:id',
          '/sales/invoices/:id',
          '/sales/invoices/:id/payment',
        ])
          GoRoute(
            path: path,
            builder: (context, state) {
              opened.add(state.uri.toString());
              return const Scaffold(body: Text('Documento'));
            },
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    // La lista sólo arma lo que se ve.
    for (final step in [for (var i = 0; i < 12; i++) i < 6 ? -300.0 : 300.0]) {
      if (finder.evaluate().isNotEmpty) break;
      await tester.drag(find.byType(ListView), Offset(0, step));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
    // El borrador se escribe un momento después.
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> count(WidgetTester tester, Map<int, int> pieces) async {
    for (final MapEntry(key: piece, value: many) in pieces.entries) {
      await tester.enterText(key('cash-piece-$piece'), '$many');
    }
    await tester.pump();
    await tap(tester, key('cash-done'));
  }

  testWidgets('se cuenta sin ver cuánto debería haber', (tester) async {
    await pump(tester);
    expect(find.textContaining('Contar la caja', findRichText: true),
        findsOneWidget);
    expect(find.text('Debería haber'), findsNothing,
        reason: 'una cifra a la vista empuja a contar hasta llegar a ella');
    expect(find.text('Sin anotar'), findsNothing);
    await count(tester, {20000: 3, 100: 1});
    expect(find.text('Faltan'), findsOneWidget);
    expect(find.text(r'$29.900'), findsOneWidget);
    expect(find.text('Debería haber'), findsOneWidget);
  });

  testWidgets('lo que falta se anota de un toque y queda al guardar',
      (tester) async {
    await pump(tester);
    await count(tester, {20000: 3, 100: 1});
    await tap(tester, key('cash-hint-freight:990001'));
    expect(find.text('Anotado'), findsOneWidget);
    expect(find.text(r'Quedan $18.000 sin explicar'), findsOneWidget);
    await tap(tester, key('cash-hint-payment:cobro-1'));
    expect(find.text('Corregido'), findsOneWidget);
    expect(find.text('Cuadra'), findsOneWidget);
    expect(service.sent, isEmpty, reason: 'nada se anota hasta guardar');
    await tap(tester, key('cash-save'));
    final sent = service.sent.single;
    expect(sent['counted'], 60100);
    expect([for (final item in sent['items']! as List) item['kind']],
        ['freight', 'sale_method']);
    expect(find.text('Caja contada · cuadra'), findsOneWidget);
    expect(find.text('Abrir'), findsOneWidget,
        reason: 'vuelve a quien la abrió');
  });

  testWidgets('una compra chica trae puesto lo que falta', (tester) async {
    await pump(tester);
    await count(tester, {20000: 3, 100: 1});
    await tap(tester, key('cash-other-purchase'));
    expect(find.text('29.900'), findsOneWidget);
    await tester.enterText(key('cash-other-what'), 'Paños');
    await tester.enterText(key('cash-other-amount'), '2500');
    await tester.pump();
    await tap(tester, find.text('Aseo y oficina'));
    await tap(tester, key('cash-other-add'));
    expect(find.text('Se anota al guardar'), findsOneWidget);
    expect(find.text('Paños'), findsOneWidget);
    await tap(tester, find.byTooltip('Quitar: Paños'));
    expect(find.text('Se anota al guardar'), findsNothing);
  });

  testWidgets('un sueldo necesita a quién; al banco, sólo cuánto',
      (tester) async {
    await pump(tester);
    await count(tester, {20000: 3});
    await tap(tester, key('cash-other-wage'));
    await tap(tester, key('cash-other-add'));
    expect(key('cash-other-add'), findsOneWidget, reason: 'falta la persona');
    await tap(tester, find.text('Ana Muestra'));
    await tester.enterText(key('cash-other-amount'), '10000');
    await tester.pump();
    await tap(tester, key('cash-other-add'));
    expect(find.text('A Ana Muestra'), findsOneWidget);
    await tap(tester, key('cash-other-deposit'));
    expect(find.text('20.000'), findsOneWidget);
    await tap(tester, key('cash-other-add'));
    expect(find.text('Cuadra'), findsOneWidget);
    await tap(tester, key('cash-save'));
    expect(service.sent.single['items'], [
      {
        'kind': 'wage',
        'title': 'Ana Muestra',
        'amount': 10000,
        'employee_id': 'persona-2',
      },
      {
        'kind': 'deposit',
        'title': 'Para depositar',
        'amount': 20000,
        'what': null,
      },
    ]);
  });

  testWidgets('un cobro mal anotado se corrige con su medio', (tester) async {
    await pump(tester);
    await count(tester, {20000: 3, 10000: 1});
    await tap(tester, key('cash-other-payment'));
    expect(find.text('Cobro que no fue en efectivo'), findsOneWidget);
    await tap(tester, key('cash-payment-cobro-2'));
    await tap(tester, key('cash-method-card_debit'));
    expect(find.text('Cuadra'), findsOneWidget);
    await tap(tester, key('cash-save'));
    expect(service.sent.single['items'], [
      {
        'kind': 'sale_method',
        'title': 'Cliente Mostrador',
        'payment_id': 'cobro-2',
        'method_id': 'medio-debito',
      },
    ]);
  });

  testWidgets('si sobra, ofrece lo que pudo entrar', (tester) async {
    await pump(tester);
    await tap(tester, key('cash-mode'));
    await tester.enterText(key('cash-total'), '99000');
    await tester.pump();
    await tap(tester, key('cash-done'));
    expect(find.text('Sobran'), findsOneWidget);
    expect(key('cash-other-purchase'), findsNothing);
    expect(key('cash-other-sale'), findsOneWidget);
    await tap(tester, key('cash-other-payment'));
    expect(find.text('Cobro que fue en efectivo'), findsOneWidget);
    await tap(tester, key('cash-payment-cobro-3'));
    expect(find.text('Cuadra'), findsOneWidget);
    // Cobrar a quien quedó debiendo se hace en su venta.
    await tap(tester, key('cash-hint-invoice:venta-9'));
    expect(opened, ['/sales/invoices/venta-9/payment?method=cash']);
  });

  testWidgets('si no se guarda, lo contado sigue en la pantalla',
      (tester) async {
    service.failures.add(const PostgrestException(message: 'corte'));
    await pump(tester);
    await count(tester, {20000: 3, 100: 1});
    await tap(tester, key('cash-save'));
    expect(find.text('Faltan'), findsOneWidget);
    expect(find.textContaining('No se guardó el conteo'), findsOneWidget);
    await tap(tester, key('cash-save'));
    expect(service.sent, hasLength(2));
    expect(service.sent.first['key'], service.sent.last['key']);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'en el teléfono va por pasos y con letra grande nada se corta '
        '(${brightness.name})', (tester) async {
      await pump(tester,
          size: const Size(390, 780), brightness: brightness, textScale: 1.3);
      expect(tester.takeException(), isNull);
      await count(tester, {20000: 3, 100: 1});
      expect(tester.takeException(), isNull);
      expect(key('cash-piece-20000'), findsNothing, reason: 'un paso a la vez');
      for (final row in find.byType(AIRowButton).evaluate()) {
        expect(row.size!.height, greaterThanOrEqualTo(48));
      }
      await tap(tester, key('cash-other-purchase'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.byTooltip('Cerrar'));
      await tap(tester, find.text('Contar de nuevo'));
      expect(key('cash-piece-20000'), findsOneWidget);
    });
  }

  group('la página de la caja', () {
    Map<String, Object?> history({List<Object?>? freights}) => {
          'expected': 119168,
          'handed': 160000,
          'handed_since': '2026-11-17',
          'total': 2,
          'freights': freights ??
              [
                {
                  'kind': 'freight',
                  'key': 'freight:990001',
                  'amount': -11900,
                  'freight_order': '990001',
                  'carrier': 'Courier Prueba',
                  'supplier': 'Mayorista Prueba',
                  'received_by': 'BRUNO SINTETICO',
                  'at': '2026-12-17T19:21:00Z',
                },
              ],
          'counts': [
            {
              'id': 'c2',
              'at': '2026-12-16T21:50:00Z',
              'counted': 128000,
              'expected': 131000,
              'difference': -3000,
              'by': 'Bruno Sintético',
              'source': 'count',
              'denominations': {'20000': 6, '1000': 8},
              'items': [
                {
                  'kind': 'purchase',
                  'title': 'Paños',
                  'amount': -2500,
                  'ok': true,
                  'number': 'GTO-7',
                  'expense_id': 'gasto-7',
                },
              ],
            },
            {
              'id': 'c1',
              'at': '2026-12-15T21:50:00Z',
              'counted': 90000,
              'expected': 90000,
              'difference': 0,
              'source': 'chat',
            },
          ],
        };

    testWidgets('cuánto hay, qué falta anotar y qué está por depositar',
        (tester) async {
      service.historyRaw = history();
      await pump(tester, location: CashCountPage.cashRoute);
      expect(find.text(r'$119.168'), findsOneWidget);
      expect(find.text('Sin anotar'), findsOneWidget);
      expect(find.text('Flete de Mayorista Prueba'), findsOneWidget);
      expect(find.text('Por depositar'), findsOneWidget);
      expect(
          find.textContaining('desde el 17 de noviembre', findRichText: true),
          findsOneWidget);
    });

    testWidgets('el flete se anota ahí mismo y sale de la lista',
        (tester) async {
      service.historyRaw = history();
      service.onFreight = () => service.historyRaw = history(freights: []);
      await pump(tester, location: CashCountPage.cashRoute);
      await tap(tester, key('cash-record-freight:990001'));
      expect(service.freights, ['990001']);
      expect(find.text(r'Flete anotado · $11.900'), findsOneWidget);
      expect(find.text('Sin anotar'), findsNothing);
    });

    testWidgets('si el flete no se anota, se dice y sigue ahí', (tester) async {
      service.historyRaw = history();
      service.failures.add(const PostgrestException(message: 'corte'));
      await pump(tester, location: CashCountPage.cashRoute);
      await tap(tester, key('cash-record-freight:990001'));
      expect(find.textContaining('No se anotó el flete'), findsOneWidget);
      expect(find.text('Sin anotar'), findsOneWidget);
    });

    testWidgets('una barra abre su conteo, y de ahí se llega al documento',
        (tester) async {
      service.historyRaw = history();
      await pump(tester, location: CashCountPage.cashRoute);
      await tap(tester, key('cash-bar-c2'));
      expect(find.text(r'6 × $20.000 · 8 × $1.000'), findsOneWidget);
      await tap(tester, find.text('Paños'));
      expect(opened, ['/accounting/expenses/gasto-7']);
    });

    testWidgets('en el teléfono, con letra grande, nada se corta',
        (tester) async {
      service.historyRaw = history();
      await pump(tester,
          location: CashCountPage.cashRoute,
          size: const Size(360, 760),
          textScale: 1.3);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
