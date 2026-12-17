import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/inventory/models/stock_count.dart';
import 'package:vinabike_erp/modules/inventory/pages/stock_count_page.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_controller.dart';
import 'package:vinabike_erp/modules/inventory/widgets/stock_count_parts.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_stock_count_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Contar la bodega: se escribe lo que hay y el ERP se corrige.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeStockCountService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RecordIdentities.resetForTest();
    FormDrafts.store = SharedPreferencesFormDraftStore();
    FormDrafts.currentUserId = () => 'persona-prueba';
    service = FakeStockCountService();
  });
  tearDown(() => FormDrafts.currentUserId = () => null);

  Future<void> pump(
    WidgetTester tester, {
    String? location,
    Size size = const Size(1180, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = StockCountController(service: service);
    addTearDown(controller.dispose);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(location ?? StockCountPage.route),
              child: const Text('Abrir'),
            ),
          ),
        ),
        GoRoute(
          path: StockCountPage.route,
          builder: (context, state) => StockCountPage(
            group: state.uri.queryParameters['group'],
            controller: controller,
            includeWorkspaceShell: false,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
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

  Finder field(String id) => find.byKey(ValueKey('stock-count-field-$id'));
  final save = find.byKey(const ValueKey('stock-count-save'));
  final next = find.byKey(const ValueKey('stock-count-next'));
  final done = find.byKey(const ValueKey('stock-count-done'));

  Future<void> write(WidgetTester tester, Map<String, String> counts) async {
    for (final MapEntry(key: id, value: count) in counts.entries) {
      await tester.ensureVisible(field(id));
      await tester.enterText(field(id), count);
    }
    // La lista termina de acomodarse, y el borrador se escribe un poco después.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('se cuenta sin ver lo que dice el ERP, y después se sabe',
      (tester) async {
    await pump(tester);
    expect(find.textContaining('ámara 26, válvula auto', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('El ERP'), findsNothing);
    expect(find.text('6'), findsNothing,
        reason: 'una cifra a la vista empuja a darla por buena');
    expect(find.textContaining('0 de 5', findRichText: true), findsOneWidget);
    await write(tester, {'a': '5', 'b': '3', 'd': '2'});
    expect(find.textContaining('3 de 5', findRichText: true), findsOneWidget);
    await press(tester, save);
    expect(
        service.sent.single.counts, {'a': (6, 5), 'b': (3, 3), 'd': (-1, 2)});
    expect(find.text('Guardado'), findsOneWidget);
    expect(find.textContaining('10\u2002en la bodega', findRichText: true),
        findsOneWidget);
    expect(
        find.text('Cámara 26, válvula auto · el ERP decía 8'), findsOneWidget);
    expect(find.text('Cambiaron'), findsOneWidget);
    expect(find.text('Decía 6'), findsOneWidget);
    expect(find.text('Decía −1'), findsOneWidget);
    expect(find.text('Decía 3'), findsNothing, reason: 'ésa estaba bien');
  });

  testWidgets('después sigue el otro grupo, o se vuelve', (tester) async {
    await pump(tester);
    await write(tester, {'a': '6'});
    await press(tester, save);
    expect(find.textContaining('igual que en el ERP'), findsOneWidget);
    expect(find.text('Cambiaron'), findsNothing);
    expect(find.text('Seguir · Cadena de 8 v'), findsOneWidget);
    await press(tester, next);
    expect(find.textContaining('Contar cadena de 8 v', findRichText: true),
        findsOneWidget);
    await write(tester, {'h': '4'});
    await press(tester, save);
    await press(tester, done);
    expect(find.text('Abrir'), findsOneWidget,
        reason: 'vuelve a quien la abrió');
  });

  testWidgets('abre el grupo que ofreció «Hoy»', (tester) async {
    await pump(tester,
        location: StockCountPage.routeOf(FakeStockCountService.second));
    expect(service.opened, [FakeStockCountService.second]);
    expect(find.textContaining('Contar cadena de 8 v', findRichText: true),
        findsOneWidget);
  });

  testWidgets('un número muy lejos muestra el del ERP y espera otro toque',
      (tester) async {
    await pump(tester);
    await write(tester, {'b': '33'});
    await press(tester, save);
    expect(service.sent, isEmpty);
    expect(find.text('El ERP tiene 3'), findsOneWidget);
    expect(find.text('Guardar igual'), findsOneWidget);
    await write(tester, {'b': '3'});
    expect(find.text('El ERP tiene 3'), findsNothing);
    expect(find.text('Guardar'), findsOneWidget);
    await press(tester, save);
    expect(service.sent.single.counts, {'b': (3, 3)});
  });

  testWidgets('lo que falta y es de un trabajo se confirma de un toque',
      (tester) async {
    await pump(tester,
        location: StockCountPage.routeOf(FakeStockCountService.second));
    await write(tester, {'h': '3'});
    expect(find.textContaining('Ana'), findsNothing);
    await press(tester, save);
    expect(find.text('1 ya en la bici de Ana'), findsOneWidget);
    expect(find.text('Confirmar'), findsOneWidget);
    expect(find.textContaining('El ERP tiene'), findsNothing);
    await captureFrame('contar-trabajo');
    await press(tester, save);
    expect(service.apart, {'h': 1});
    expect(find.textContaining('igual que en el ERP'), findsOneWidget);
  });

  testWidgets('y si no está en la bici, se desmarca', (tester) async {
    await pump(tester,
        location: StockCountPage.routeOf(FakeStockCountService.second));
    await write(tester, {'h': '3'});
    await press(tester, save);
    await press(tester, find.text('1 ya en la bici de Ana'));
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
    await press(tester, save);
    expect(service.sent.single.counts, {'h': (4, 3)});
    expect(find.text('Decía 4'), findsOneWidget);
  });

  test('de quién es la pieza, en palabras', () {
    StockCountItem item(List<StockCountJob> jobs) =>
        StockCountItem(id: 'x', name: 'X', seen: 5, jobs: jobs);
    const ana =
        StockCountJob(number: 'PG-1', who: 'Ana', quantity: 1, booked: false);
    const beto =
        StockCountJob(number: 'PG-2', who: 'Beto', quantity: 1, booked: false);
    const none = StockCountJob(number: 'PG-3', quantity: 1, booked: false);
    expect(stockCountApartLabel(item([ana]), 4), '1 ya en la bici de Ana');
    expect(stockCountApartLabel(item([ana, beto]), 2),
        '2 ya en las bicis de Ana y Beto');
    expect(stockCountApartLabel(item([ana, beto, none]), 0),
        '3 ya en las bicis de Ana, Beto y PG-3');
    const sold =
        StockCountJob(number: 'PG-4', who: 'Cami', quantity: 2, booked: true);
    expect(
        stockCountApartLabel(item([sold]), 6), '1 es de Cami, ya con factura');
    expect(
        stockCountApartLabel(item([sold]), 8), '2 son de Cami, ya con factura');
  });

  testWidgets('lo que se vendió mientras contaban se cuenta de nuevo',
      (tester) async {
    await pump(tester);
    await write(tester, {'a': '5', 'c': '2'});
    service.stock['c'] = 1;
    await press(tester, save);
    expect(find.text('Guardado'), findsOneWidget);
    expect(find.text('Se movieron al contar'), findsOneWidget);
    expect(field('c'), findsOneWidget);
    expect(field('a'), findsNothing);
    await write(tester, {'c': '1'});
    await press(tester, save);
    expect(find.text('Se movieron al contar'), findsNothing);
    expect(find.textContaining('6\u2002en la bodega', findRichText: true),
        findsOneWidget);
  });

  testWidgets('lo que el ERP da por agotado va cerrado, y se puede anotar',
      (tester) async {
    await pump(tester);
    expect(find.text('Sin stock en el ERP'), findsOneWidget);
    expect(field('f'), findsNothing);
    await tester.tap(find.text('Sin stock en el ERP'));
    await tester.pumpAndSettle();
    await write(tester, {'f': '2'});
    await press(tester, save);
    expect(service.sent.single.counts, {'f': (0, 2)});
  });

  testWidgets('Enter y las flechas pasan al que sigue', (tester) async {
    await pump(tester);
    bool focused(String id) =>
        tester.widget<StockCountField>(field(id)).focusNode.hasFocus;
    expect(focused('a'), isTrue, reason: 'con teclado, el primero parte listo');
    await tester.enterText(field('a'), '5');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(focused('b'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused('c'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focused('b'), isTrue);
  });

  testWidgets('si no se guarda, lo escrito sigue ahí', (tester) async {
    await pump(tester);
    await write(tester, {'a': '5'});
    service.saveFailure = StateError('sin red');
    await press(tester, save);
    expect(find.textContaining('No se guardó el conteo'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await captureFrame('contar-falla');
    service.saveFailure = null;
    // El aviso no tapa el botón: se reintenta al tiro.
    await press(tester, save);
    expect(find.textContaining('No se guardó el conteo'), findsNothing);
    expect(find.text('Guardado'), findsOneWidget);
    expect(service.sent.last.key, service.sent.first.key);
  });

  testWidgets('mientras guarda, otro toque no manda otro', (tester) async {
    await pump(tester);
    await write(tester, {'a': '5'});
    service.gate = Completer<void>();
    await tester.tap(save);
    await tester.pump();
    expect(find.text('Guardando'), findsOneWidget);
    await tester.tap(save, warnIfMissed: false);
    await tester.pump();
    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(service.sent, hasLength(1));
  });

  testWidgets('lo que vuelve a la tienda se dice', (tester) async {
    service.shown = 2;
    await pump(tester);
    await write(tester, {'a': '6'});
    await press(tester, save);
    expect(find.text('Vuelven a la tienda'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('se puede partir por otro grupo', (tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(find.text('Ver los otros 2'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Grupo 6'), findsNothing);
    await press(tester, find.text('Ver los otros 2'));
    expect(find.text('Grupo 6'), findsOneWidget);
    expect(find.text('1 producto'), findsWidgets);
    await press(tester, find.text('Cadena de 8 v'));
    expect(service.opened.last, FakeStockCountService.second);
    expect(field('h'), findsOneWidget);
  });

  testWidgets('sin nada que contar lo dice', (tester) async {
    service.due = [];
    await pump(tester);
    expect(find.text('Nada por contar'), findsOneWidget);
    await press(tester, done);
    expect(find.text('Abrir'), findsOneWidget);
  });

  testWidgets('sin conexión se puede reintentar', (tester) async {
    service.readFailure = StateError('sin red');
    await pump(tester);
    expect(find.text('No cargó'), findsOneWidget);
    expect(save, findsNothing);
    service.readFailure = null;
    await press(tester, find.text('Reintentar'));
    expect(find.textContaining('ámara 26, válvula auto', findRichText: true),
        findsOneWidget);
  });

  for (final (name, size, brightness, scale) in [
    ('escritorio', const Size(1180, 900), Brightness.light, 1.0),
    ('escritorio-oscuro', const Size(1180, 900), Brightness.dark, 1.0),
    ('tablet', const Size(768, 1024), Brightness.light, 1.0),
    ('telefono', const Size(384, 820), Brightness.light, 1.0),
    ('telefono-oscuro', const Size(384, 820), Brightness.dark, 1.0),
    ('telefono-letra-grande', const Size(360, 760), Brightness.light, 1.5),
  ]) {
    testWidgets('cabe y se toca bien: $name', (tester) async {
      await pump(tester, size: size, brightness: brightness, textScale: scale);
      await write(tester, {'a': '5', 'b': '33', 'c': '2', 'd': '2'});
      await press(tester, save);
      await captureFrame('contar-$name-1');
      if (size.width < 700) {
        expect(tester.getSize(field('a')).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(save).height, greaterThanOrEqualTo(40));
      }
      // Los números quedan todos en una sola columna.
      final lefts = {
        for (final id in ['a', 'b', 'c']) tester.getTopLeft(field(id)).dx,
      };
      expect(lefts, hasLength(1));
      service.shown = 1;
      await press(tester, save);
      await captureFrame('contar-$name-2');
      expect(find.text('Guardado'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
