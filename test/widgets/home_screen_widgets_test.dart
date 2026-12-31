import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_reports_service.dart';
import 'package:vinabike_erp/modules/accounting/widgets/period_detail_panel.dart';
import 'package:vinabike_erp/shared/home/home_deliveries.dart';
import 'package:vinabike_erp/shared/home/home_finance_controller.dart';
import 'package:vinabike_erp/shared/home/home_money.dart';
import 'package:vinabike_erp/shared/home/home_operations_controller.dart';
import 'package:vinabike_erp/shared/home/home_range.dart';
import 'package:vinabike_erp/shared/home/widgets/home_attention_band.dart';
import 'package:vinabike_erp/shared/home/widgets/home_finance_view.dart';
import 'package:vinabike_erp/shared/home/widgets/home_money_chart.dart';
import 'package:vinabike_erp/shared/home/widgets/home_operations_view.dart';
import 'package:vinabike_erp/shared/home/widgets/home_spending.dart';
import 'package:vinabike_erp/shared/home/widgets/home_ui.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';
import 'package:vinabike_erp/shared/widgets/window_zoom_scope.dart';

import '../support/home_fakes.dart';
import '../support/pinned_clock.dart';

/// El Inicio dibujado en escritorio, intermedio y teléfono, claro y oscuro:
/// nada se desborda ni se corta, y lo que se toca abre lo que dice.
void main() {
  pinShopNow();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    // La letra de las pruebas pone cada carácter de un em: nada cabe. Manrope
    // es más ancha que la del Mac, así que lo que cabe aquí cabe allá.
    final loader = FontLoader('Roboto');
    for (final asset in const <String>[
      'assets/fonts/Manrope-Regular.ttf',
      'assets/fonts/Manrope-Medium.ttf',
      'assets/fonts/Manrope-Bold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
    final icons =
        File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
            '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }
  });

  final today = DateTime(2026, 12, 18);

  Future<void> pumpAt(
    WidgetTester tester,
    double width,
    Widget child, {
    Brightness brightness = Brightness.light,
    FinancialReportsService? reports,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: brightness,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      ),
    );
    await tester.pumpWidget(reports == null
        ? app
        : ChangeNotifierProvider<FinancialReportsService>.value(
            value: reports,
            child: app,
          ));
    await tester.pumpAndSettle();
  }

  /// Ningún nombre de la franja quedó cortado.
  void expectWhole(WidgetTester tester, List<String> labels) {
    for (final label in labels) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(label, findRichText: true).first,
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: '«$label» cortado');
      final size = paragraph.size;
      final full = paragraph.getMaxIntrinsicWidth(size.height);
      expect(size.width + 0.5, greaterThanOrEqualTo(full),
          reason: '«$label» no cabe entero');
    }
  }

  group('franja', () {
    for (final brightness in Brightness.values) {
      for (final width in <double>[1320, 1043, 900, 760, 390, 360, 320]) {
        testWidgets('se lee entera a ${width.toInt()} px, ${brightness.name}',
            (tester) async {
          await pumpAt(
            tester,
            width,
            HomeAttentionBand(
              queues: sampleQueues(),
              compact: width < 670,
              onOpenJob: (_) {},
            ),
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          expectWhole(tester, [
            'Por retirar',
            'Detenidos',
            'Por aprobar',
            'Esperando repuesto',
          ]);
          expect(find.text(r'$61.000'), findsOneWidget);
        });
      }
    }

    testWidgets('en el escritorio con un panel al lado tampoco se corta',
        (tester) async {
      await pumpAt(
        tester,
        548,
        HomeAttentionBand(
          queues: sampleQueues(),
          compact: false,
          onOpenJob: (_) {},
        ),
      );
      expectWhole(tester, [
        'Por retirar',
        'Detenidos',
        'Por aprobar',
        'Esperando repuesto',
      ]);
      final count = tester.getRect(find.text('Por retirar'));
      final amount = tester.getRect(find.text(r'$61.000'));
      expect(amount.left - count.right, greaterThan(40),
          reason: 'entre el nombre y el monto va cuántos son');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ningún ancho se corta, diga lo que diga el monto',
        (tester) async {
      // Con un panel abierto la franja queda de cualquier ancho. Un corte fijo
      // en 670 dejaba «Esperando repue…» a 677 con $170.000 por cobrar.
      final rows = <int, List<double>>{};
      for (final amount in [0, 61000, 170000, 1250000]) {
        for (var width = 440.0; width <= 1400; width += 24) {
          await pumpAt(
            tester,
            width,
            HomeAttentionBand(
              queues: sampleQueues(toCollect: amount),
              compact: false,
              onOpenJob: (_) {},
            ),
          );
          expect(tester.takeException(), isNull, reason: '$amount a $width');
          expectWhole(tester, [
            'Por retirar',
            'Detenidos',
            'Por aprobar',
            'Esperando repuesto',
          ]);
          final money = homeMoney(amount.toDouble());
          final due = tester.getRect(find.text(money));
          final count = tester.getRect(find.text('2'));
          expect(due.left - count.right, greaterThanOrEqualTo(12),
              reason: '«2» pegado a $money a $width');
          final drawn = tester.renderObject<RenderBox>(find.text(money));
          expect(due.width, closeTo(drawn.size.width, 0.5),
              reason: '$money achicado a $width');
          final oneRow = (tester.getCenter(find.text('Detenidos')).dy -
                      tester.getCenter(find.text('Por retirar')).dy)
                  .abs() <
              4;
          if (oneRow) rows.putIfAbsent(amount, () => []).add(width);
        }
        // En una pantalla normal siguen las cuatro en una fila.
        expect(rows[amount], contains(1064.0), reason: '$amount');
        expect(rows[amount], isNot(contains(440.0)), reason: '$amount');
      }
    });

    testWidgets('cada fila abre su lista y cada trabajo se abre',
        (tester) async {
      String? opened;
      await pumpAt(
        tester,
        1320,
        HomeAttentionBand(
          queues: sampleQueues(),
          compact: false,
          onOpenJob: (id) => opened = id,
        ),
      );
      await tester.tap(find.text('Detenidos'));
      await tester.pumpAndSettle();
      expect(find.text('PG-T0003'), findsOneWidget);
      expect(find.text('En pausa'), findsOneWidget);
      expect(find.text('20 días'), findsOneWidget);

      await tester.tap(find.text('PG-T0003'));
      expect(opened, 'j-3');

      await tester.tap(find.text('Esperando repuesto'));
      await tester.pumpAndSettle();
      expect(find.text('PG-T0003'), findsNothing, reason: 'una lista a la vez');
      expect(
        find.textContaining('Pedida a Proveedor de prueba el 10 dic'),
        findsOneWidget,
      );

      await tester.tap(find.text('Por aprobar'));
      await tester.pumpAndSettle();
      expect(find.text('Sin presupuestos por aprobar'), findsOneWidget);
    });

    testWidgets('sin pedir, o pedido por confirmar si el taller ya lo dijo',
        (tester) async {
      for (final (heard, says) in [
        (false, 'Sin pedir'),
        (true, 'Pedido por confirmar'),
      ]) {
        await pumpAt(
          tester,
          1320,
          HomeAttentionBand(
            key: ValueKey(heard),
            queues: sampleQueues(part: {
              'name': 'Cámara de prueba 700 x 25',
              'short': 'cámara',
              'step': 'missing',
              if (heard) 'heard': true,
            }),
            compact: false,
            onOpenJob: (_) {},
          ),
        );
        await tester.tap(find.text('Esperando repuesto'));
        await tester.pumpAndSettle();
        expect(find.textContaining(says), findsOneWidget);
      }
    });

    testWidgets('en el teléfono, por retirar abre su lista', (tester) async {
      await pumpAt(
        tester,
        390,
        HomeAttentionBand(
          queues: sampleQueues(),
          compact: true,
          onOpenJob: (_) {},
        ),
      );
      await tester.tap(find.text('Por retirar'));
      await tester.pumpAndSettle();
      expect(find.text('Terminada hoy'), findsOneWidget);
      expect(find.text('Terminada el 11 dic · 7 días'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('tiradores de Finanzas', () {
    final split = find.byKey(const ValueKey('home-finance-split'));
    final height = find.byKey(const ValueKey('home-finance-height'));
    final bars = find.byType(HomePairedChart);
    final categories = find.byType(HomeSpendingCard);
    final ring = find.byWidgetPredicate((w) =>
        w is Semantics &&
        w.properties.label?.contains('de gastos de Diciembre') == true);

    List<HomeMoneyPoint> months(int count) => [
          for (var i = 0; i < count; i++)
            HomeMoneyPoint(
              from: DateTime(2023, i + 1),
              to: DateTime(2023, i + 2, 0),
              unit: HomeChartUnit.month,
              income: 12345678,
              expense: 10345678,
              running: false,
            ),
        ];

    late HomeFinanceController controller;

    Future<void> open(WidgetTester tester,
        {double width = 1320,
        String user = 'ana',
        Brightness brightness = Brightness.light}) async {
      await pumpAt(
        tester,
        width,
        HomeFinanceView(
          controller: controller,
          userId: user,
          layout: width < 670 ? HomeLayout.phone : HomeLayout.wide,
          viewportHeight: 900,
        ),
        brightness: brightness,
      );
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      controller = HomeFinanceController(
        loader: HomeMoneyLoader(FakeReports()),
        loadPreferences: () async => const HomePreferences(),
        saveRange: (_) async {},
        saveBasis: (_) async {},
        today: () => today,
      );
      addTearDown(controller.dispose);
    });

    testWidgets(
        'al soltar el tirador con el mouse, se esconde al salir de su franja',
        (tester) async {
      await tester.runAsync(controller.start);
      await open(tester);
      Color line() => (tester
              .widget<Container>(find
                  .descendant(of: height, matching: find.byType(Container))
                  .first)
              .decoration as BoxDecoration)
          .color!;
      expect(line(), Colors.transparent);
      final mouse = await tester.startGesture(tester.getCenter(height),
          kind: PointerDeviceKind.mouse);
      await mouse.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(line(), isNot(Colors.transparent));
      await mouse.up();
      await mouse.moveTo(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(line(), Colors.transparent);
    });

    testWidgets('ambas tarjetas se adaptan durante el arrastre',
        (tester) async {
      await tester.runAsync(controller.start);
      await open(tester);
      final original = tester.getSize(categories);
      final plot = tester.getSize(bars);
      final bar = tester.getSize(find.byType(HomeBar).first);
      final diameter = tester.getSize(ring).width;
      final drag = await tester.startGesture(tester.getCenter(split));
      await drag.moveBy(const Offset(-80, 0));
      await tester.pump();
      final wider = tester.getSize(categories);
      expect(wider.width, greaterThan(original.width));
      expect(tester.getSize(ring).width, greaterThan(diameter));
      expect(wider.height, original.height);
      expect(tester.getSize(bars).width, lessThan(plot.width));
      await drag.up();
      await tester.pump();
      final resize = await tester.startGesture(tester.getCenter(height));
      await resize.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(tester.getSize(categories).height, greaterThan(wider.height));
      expect(tester.getSize(categories).width, wider.width);
      expect(tester.getSize(bars).height, greaterThan(plot.height));
      expect(tester.getSize(find.byType(HomeBar).first).height,
          greaterThan(bar.height));
      await resize.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('guarda por persona y cada doble clic restablece sólo su eje',
        (tester) async {
      await tester.runAsync(controller.start);
      await open(tester);
      final original = tester.getSize(categories);
      await tester.drag(split, const Offset(-90, 0));
      await tester.pumpAndSettle();
      await tester.drag(height, const Offset(0, 95));
      await tester.pumpAndSettle();
      final changed = tester.getSize(categories);
      expect(changed.width, greaterThan(original.width));
      expect(changed.height, greaterThan(original.height));
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await open(tester, user: 'otra');
      expect(tester.getSize(categories), original);
      await open(tester);
      expect(tester.getSize(categories), changed);

      Future<void> doubleClick(Finder handle) async {
        await tester.tap(handle);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(handle);
        await tester.pumpAndSettle();
      }

      await doubleClick(split);
      expect(tester.getSize(categories), Size(original.width, changed.height));
      await doubleClick(height);
      expect(tester.getSize(categories), original);
      await prefs.reload();
      await open(tester, user: 'otra');
      await open(tester);
      expect(tester.getSize(categories), original);
    });

    testWidgets('foco, flechas, etiqueta, ajustes accesibles y área táctil',
        (tester) async {
      await tester.runAsync(controller.start);
      await open(tester);
      expect(tester.getSize(split).width, 48);
      expect(tester.getSize(height).height, 48);
      for (final (handle, label, next, previous) in [
        (
          split,
          'Repartir ancho de los gráficos',
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.arrowLeft
        ),
        (
          height,
          'Altura de los gráficos',
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp
        ),
      ]) {
        final data = tester
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData();
        expect(data.hasAction(SemanticsAction.increase), isTrue);
        expect(data.hasAction(SemanticsAction.decrease), isTrue);
        final before = tester.getCenter(handle);
        await tester.tap(handle);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(next);
        await tester.pumpAndSettle();
        expect(
            tester.getCenter(handle),
            before +
                (handle == split ? const Offset(16, 0) : const Offset(0, 16)));
        await tester.sendKeyEvent(previous);
        await tester.pumpAndSettle();
        expect(tester.getCenter(handle), before);
      }
    });

    testWidgets('el zoom del ERP no encoge los 48 px del toque',
        (tester) async {
      await tester.runAsync(controller.start);
      const scale = .8;
      await pumpAt(
        tester,
        1320,
        WindowViewportMetrics(
          appliedScale: scale,
          unzoomedViewportSize: const Size(1320, 900),
          child: Transform.scale(
            scale: scale,
            child: HomeFinanceView(
              controller: controller,
              layout: HomeLayout.wide,
              viewportHeight: 900,
            ),
          ),
        ),
      );
      expect(tester.getRect(split).width, closeTo(48, .01));
      expect(tester.getRect(height).height, closeTo(48, .01));
    });

    for (final brightness in Brightness.values) {
      testWidgets(
          'límites con ocho categorías, 48 meses y pantalla ancha en ${brightness.name}',
          (tester) async {
        await tester.runAsync(controller.start);
        controller.spending = HomeSpending(
          month: today,
          total: 9876543210,
          slices: [
            for (var i = 0; i < 8; i++)
              HomeSpendingSlice(
                key: 'g$i',
                label: 'Categoría de prueba $i',
                amount: 123456789,
                colorIndex: i,
              ),
          ],
        );
        controller.points = months(48);
        await open(tester, width: 2048, brightness: brightness);
        for (final dy in [-1500.0, 1500.0]) {
          await tester.drag(height, Offset(0, dy));
          await tester.pumpAndSettle();
          expect(tester.getSize(categories).height, dy < 0 ? 424 : 800);
          for (final dx in [3000.0, -3000.0]) {
            await tester.drag(split, Offset(dx, 0));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final cards = find.byType(HomeCard);
            final left = tester.getRect(cards.first);
            final right = tester.getRect(categories);
            expect(left.height, right.height);
            expect(right.right - left.left, 2048 - 24);
            expect(dx > 0 ? right.width : left.width, dx > 0 ? 360 : 560);
            final donut = tester.getRect(ring);
            final first = tester.getRect(find.text('Categoría de prueba 0'));
            final last = tester.getRect(find.text('Categoría de prueba 7'));
            if (dx > 0) {
              expect(first.top, greaterThan(donut.bottom));
            } else {
              expect(first.left, greaterThan(donut.right));
            }
            expect(right.contains(last.bottomRight), isTrue);
            expect(right.contains(donut.topLeft), isTrue);
            final columns = find.byType(HomeBar);
            expect(columns, findsNWidgets(96));
            expect(tester.getTopRight(columns.at(1)).dx,
                lessThan(tester.getTopLeft(columns.at(2)).dx));
          }
        }
      });
    }

    testWidgets('ancho mínimo y cambio de fila con tramo largo y montos altos',
        (tester) async {
      await tester.runAsync(controller.start);
      controller
        ..basis = HomeMoneyBasis.accrual
        ..range = HomeChartRange.custom
        ..customFrom = DateTime(2023, 9, 28)
        ..customTo = today
        ..months = [
          HomeMonthTotals(
              month: DateTime(2026, 12),
              income: 1234567890,
              expense: 123456780,
              running: true)
        ];
      await open(tester, width: 1620);
      await tester.drag(split, const Offset(-1400, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.descendant(
            of: find.byType(HomeCardHead).first,
            matching: find.byType(RichText)),
      )) {
        expect(paragraph.didExceedMaxLines, isFalse,
            reason: paragraph.text.toPlainText());
      }
      await tester.drag(split, const Offset(388, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'las fechas no comparten el área de toque al estrechar las barras',
        (tester) async {
      await tester.runAsync(controller.start);
      controller.points = months(46);
      await open(tester);
      await tester.drag(split, const Offset(-1200, 0));
      await tester.pumpAndSettle();
      final labels = find.bySemanticsLabel(RegExp('^Mostrar cifras de '));
      final count = labels.evaluate().length;
      expect(count, greaterThan(1));
      for (var i = 1; i < count; i++) {
        expect(
            tester.getTopLeft(labels.at(i)).dx,
            greaterThanOrEqualTo(
                tester.getTopRight(labels.at(i - 1)).dx - .01));
      }
      expect(tester.getTopRight(labels.last).dx,
          lessThanOrEqualTo(tester.getTopRight(bars).dx + .01));
    });

    testWidgets('sin tiradores al apilar en teléfono y ventana angosta',
        (tester) async {
      await tester.runAsync(controller.start);
      for (final width in [390.0, 960.0]) {
        await open(tester, width: width);
        expect(split, findsNothing);
        expect(height, findsNothing);
        expect(tester.getTopLeft(categories).dy,
            greaterThan(tester.getBottomLeft(find.byType(HomeCard).first).dy));
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('finanzas', () {
    for (final (brightness, basis) in [
      for (final brightness in Brightness.values)
        for (final basis in HomeMoneyBasis.values) (brightness, basis),
    ]) {
      for (final (layout, width) in [
        (HomeLayout.wide, 1320.0),
        (HomeLayout.wide, 960.0),
        (HomeLayout.medium, 800.0),
        (HomeLayout.phone, 390.0),
        (HomeLayout.phone, 320.0),
      ]) {
        testWidgets(
            '${layout.name} a ${width.toInt()} px, ${brightness.name}, '
            '${basis.label}: gráfico, cifras del mes y categorías',
            (tester) async {
          final reports = FakeReports();
          final coordinator = FinancialProjectionRefreshCoordinator();
          addTearDown(coordinator.dispose);
          final controller = HomeFinanceController(
            loader: HomeMoneyLoader(reports),
            loadPreferences: () async => HomePreferences(basis: basis),
            saveRange: (_) async {},
            saveBasis: (_) async {},
            today: () => today,
            coordinator: coordinator,
          );
          addTearDown(controller.dispose);
          await tester.runAsync(controller.start);
          await pumpAt(
            tester,
            width,
            HomeFinanceView(
              controller: controller,
              layout: layout,
              viewportHeight: 844,
            ),
            brightness: brightness,
            reports: reports,
          );
          expect(tester.takeException(), isNull);
          final labels = HomeMoneyLabels(cash: basis == HomeMoneyBasis.cash);
          expect(find.text(labels.income), findsWidgets);
          expect(find.text(labels.expense), findsWidgets);
          expect(find.text(basis.label), findsOneWidget);
          expect(find.text(r'$1.000.000'), findsOneWidget);
          expect(find.text(r'+$200.000'), findsOneWidget);
          expect(find.text('Arriendo de locales'), findsOneWidget);
        });
      }
    }

    testWidgets('tocar un mes cambia las cifras; «Mes actual» vuelve',
        (tester) async {
      final reports = FakeReports();
      final controller = HomeFinanceController(
        loader: HomeMoneyLoader(reports),
        loadPreferences: () async => const HomePreferences(),
        saveRange: (_) async {},
        saveBasis: (_) async {},
        today: () => today,
      );
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      await pumpAt(
        tester,
        1320,
        HomeFinanceView(
          controller: controller,
          layout: HomeLayout.wide,
          viewportHeight: 900,
        ),
        reports: reports,
      );
      await tester.tap(find.text('Nov'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Noviembre 2026'), findsOneWidget);
      expect(find.text(r'$1.000.001'), findsOneWidget);

      await tester.tap(find.text('Mes actual ›'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text(r'$1.000.000'), findsOneWidget);
    });

    testWidgets(
        'en una barra, el primer clic elige el mes y el segundo lo abre',
        (tester) async {
      final reports = FakeReports();
      final controller = HomeFinanceController(
        loader: HomeMoneyLoader(reports),
        loadPreferences: () async => const HomePreferences(),
        saveRange: (_) async {},
        saveBasis: (_) async {},
        today: () => today,
      );
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      await pumpAt(
        tester,
        1320,
        HomeFinanceView(
          controller: controller,
          layout: HomeLayout.wide,
          viewportHeight: 900,
        ),
        reports: reports,
      );
      final label = tester.getRect(find.text('Nov'));
      final bar = Offset(label.center.dx - 5, label.top - 24);
      await tester.tapAt(bar);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Noviembre 2026'), findsOneWidget);
      expect(find.byType(PeriodDetailPanel), findsNothing);

      await tester.tapAt(bar);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(PeriodDetailPanel), findsOneWidget);
    });

    testWidgets('el tramo se elige y la estrella se marca en el panel',
        (tester) async {
      final reports = FakeReports();
      final saved = <HomeRangePreference>[];
      final controller = HomeFinanceController(
        loader: HomeMoneyLoader(reports),
        loadPreferences: () async => const HomePreferences(),
        saveRange: (range) async => saved.add(range),
        saveBasis: (_) async {},
        today: () => today,
      );
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      await pumpAt(
        tester,
        1320,
        // Los selectores van dentro de la tarjeta del gráfico.
        HomeFinanceView(
          controller: controller,
          layout: HomeLayout.wide,
          viewportHeight: 900,
        ),
        reports: reports,
      );
      await tester.tap(find.text('Últimos 6 meses'));
      await tester.pumpAndSettle();
      expect(find.text('Tramo'), findsOneWidget);
      expect(find.text('Por defecto · Últimos 6 meses'), findsOneWidget);

      await tester.tap(find.byTooltip('Por defecto').at(2));
      await tester.pumpAndSettle();
      expect(saved.single.range, HomeChartRange.week);
      expect(find.text('Por defecto · Últimos 7 días'), findsOneWidget);

      await tester.tap(find.text('Últimos 7 días'));
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50),
          ));
      await tester.pumpAndSettle();
      expect(controller.range, HomeChartRange.week);
      expect(controller.points, hasLength(7));
      expect(tester.takeException(), isNull);
    });
  });

  // 2026-12-19, pedido del dueño: la base por defecto se elige «como con una
  // estrella», igual que el tramo.
  for (final (layout, width) in [
    (HomeLayout.wide, 1320.0),
    (HomeLayout.phone, 320.0),
  ]) {
    testWidgets('la base se elige y su estrella se marca, ${layout.name}',
        (tester) async {
      final reports = FakeReports();
      final saved = <HomeMoneyBasis>[];
      var fail = false;
      final controller = HomeFinanceController(
        loader: HomeMoneyLoader(reports),
        loadPreferences: () async => const HomePreferences(),
        saveRange: (_) async {},
        saveBasis: (basis) async {
          if (fail) throw StateError('sin red');
          saved.add(basis);
        },
        today: () => today,
      );
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      await pumpAt(
        tester,
        width,
        HomeFinanceView(
          controller: controller,
          layout: layout,
          viewportHeight: 844,
        ),
        reports: reports,
      );
      final button = find.byWidgetPredicate((w) =>
          w is Semantics && w.properties.label == 'Base contable · Efectivo');
      Future<void> open() async {
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text('Base contable'), findsOneWidget);
      expect(find.text('Por defecto · Efectivo'), findsOneWidget);
      // Efectivo va primero: es la base de siempre.
      expect(
        tester.getTopLeft(find.text('Cobros y pagos').last).dy,
        lessThan(tester
            .getTopLeft(find.text('Ventas sin IVA y gastos facturados'))
            .dy),
      );

      // La estrella deja la base por defecto y no cambia lo que se mira.
      await tester.tap(find.byTooltip('Por defecto').last);
      await tester.pumpAndSettle();
      expect(saved, [HomeMoneyBasis.accrual]);
      expect(find.text('Por defecto · Devengado'), findsOneWidget);
      expect(controller.favorites.basis, HomeMoneyBasis.accrual);
      expect(controller.basis, HomeMoneyBasis.cash);

      // Sin red vuelve a la de antes y lo dice.
      fail = true;
      await tester.tap(find.byTooltip('Por defecto').first);
      await tester.pumpAndSettle();
      expect(find.text('Por defecto · Devengado'), findsOneWidget);
      expect(find.text('No se guardó la base por defecto'), findsOneWidget);
      expect(controller.favorites.basis, HomeMoneyBasis.accrual);

      // El nombre cambia la base y cierra el menú.
      await tester.tap(find.text('Ventas sin IVA y gastos facturados'));
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50),
          ));
      await tester.pumpAndSettle();
      expect(controller.basis, HomeMoneyBasis.accrual);
      expect(find.text('Base contable'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // 2026-12-18: la sombra iba en una caja sin fondo y su desenfoque teñía de
  // gris el panel entero. La caja con sombra lleva el fondo de la superficie.
  testWidgets('el panel del tramo es de su superficie, sin velo gris',
      (tester) async {
    final reports = FakeReports();
    final controller = HomeFinanceController(
      loader: HomeMoneyLoader(reports),
      loadPreferences: () async => const HomePreferences(),
      saveRange: (_) async {},
      saveBasis: (_) async {},
      today: () => today,
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.start);
    await pumpAt(
      tester,
      1320,
      HomeFinanceView(
        controller: controller,
        layout: HomeLayout.wide,
        viewportHeight: 900,
      ),
      reports: reports,
    );
    await tester.tap(find.text('Últimos 6 meses'));
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.text('Tramo'))).colorScheme;
    final shadowed = tester
        .widgetList<DecoratedBox>(find.ancestor(
          of: find.text('Tramo'),
          matching: find.byType(DecoratedBox),
        ))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.boxShadow?.isNotEmpty ?? false)
        .toList();
    expect(shadowed, isNotEmpty);
    for (final decoration in shadowed) {
      expect(decoration.color, scheme.surface);
    }
  });

  // 2026-12-18: los controles del Inicio envolvían su toque en una
  // semántica con `excludeSemantics` y sin `onTap`: para VoiceOver eran
  // botones que no se podían activar. Todo botón del Inicio tiene su acción.
  group('accesibilidad', () {
    List<String> buttonsWithoutTap(WidgetTester tester) {
      final missing = <String>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        final disabled = data.flagsCollection.isEnabled == Tristate.isFalse;
        if (data.flagsCollection.isButton &&
            !disabled &&
            !data.hasAction(SemanticsAction.tap)) {
          missing.add(data.label);
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.renderViews.single.owner!.semanticsOwner!
          .rootSemanticsNode!);
      return missing;
    }

    for (final (layout, width) in [
      (HomeLayout.wide, 1320.0),
      (HomeLayout.phone, 390.0),
    ]) {
      testWidgets('todo botón se puede tocar, ${layout.name}', (tester) async {
        final handle = tester.ensureSemantics();
        final reports = FakeReports();
        final finance = HomeFinanceController(
          loader: HomeMoneyLoader(reports),
          loadPreferences: () async => const HomePreferences(),
          saveRange: (_) async {},
          saveBasis: (_) async {},
          today: () => today,
        );
        addTearDown(finance.dispose);
        await tester.runAsync(finance.start);
        final operations = HomeOperationsController(
          loadMetrics: (_) async => sampleMetrics(),
          loadDeliveries: (day) async =>
              HomeDeliveries(today: day, byDay: const {}),
          today: () => today,
        );
        addTearDown(operations.dispose);
        await tester.runAsync(operations.load);
        await pumpAt(
          tester,
          width,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeAttentionBand(
                queues: sampleQueues(),
                compact: layout == HomeLayout.phone,
                onOpenJob: (_) {},
              ),
              HomeFinanceView(
                controller: finance,
                layout: layout,
                viewportHeight: 900,
              ),
              HomeWorkshopView(
                controller: operations,
                queues: sampleQueues(),
                layout: layout,
              ),
              HomeProductsView(controller: operations, layout: layout),
            ],
          ),
          reports: reports,
        );
        expect(buttonsWithoutTap(tester), isEmpty);

        // También dentro de la franja abierta y del panel del tramo.
        await tester.tap(find.text('Detenidos'));
        await tester.pumpAndSettle();
        await tester.tap(find.byWidgetPredicate((w) =>
            w is Semantics && w.properties.label == 'Tramo · Últimos 6 meses'));
        await tester.pumpAndSettle();
        expect(find.text('Tramo'), findsOneWidget);
        expect(buttonsWithoutTap(tester), isEmpty);

        // Y del panel de la base, con sus estrellas.
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pumpAndSettle();
        await tester.tap(find.byWidgetPredicate((w) =>
            w is Semantics &&
            w.properties.label == 'Base contable · Efectivo'));
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel('Efectivo como base por defecto'),
          findsOneWidget,
        );
        expect(buttonsWithoutTap(tester), isEmpty);
        handle.dispose();
      });
    }
  });

  group('taller y productos', () {
    HomeOperationsController operations() {
      final controller = HomeOperationsController(
        loadMetrics: (_) async => sampleMetrics(),
        loadDeliveries: (day) async => HomeDeliveries(
          today: day,
          byDay: {
            DateTime(2026, 12, 14): 3,
            DateTime(2026, 12, 1): 2,
            DateTime(2026, 11, 20): 4,
          },
        ),
        today: () => today,
      );
      addTearDown(controller.dispose);
      return controller;
    }

    for (final brightness in Brightness.values) {
      for (final (layout, width) in [
        (HomeLayout.wide, 1320.0),
        (HomeLayout.medium, 800.0),
        (HomeLayout.phone, 390.0),
        (HomeLayout.phone, 320.0),
      ]) {
        testWidgets('${layout.name} a ${width.toInt()} px, ${brightness.name}',
            (tester) async {
          final controller = operations();
          await tester.runAsync(controller.load);
          await pumpAt(
            tester,
            width,
            Column(
              children: [
                HomeWorkshopView(
                  controller: controller,
                  queues: sampleQueues(),
                  layout: layout,
                ),
                HomeProductsView(controller: controller, layout: layout),
              ],
            ),
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('6 en el taller'), findsOneWidget);
          expect(find.text('11 días o más'), findsOneWidget);
          expect(find.text('1 de 4'), findsOneWidget);
          expect(find.text('91 %'), findsOneWidget);
          expect(find.text('3,2 días'), findsOneWidget);
          expect(find.text('Sin registro'), findsOneWidget);
          expect(find.text('Producto de prueba A'), findsOneWidget);
        });
      }
    }

    testWidgets('entregas: 31 días u 8 semanas, de la misma lista',
        (tester) async {
      final controller = operations();
      await tester.runAsync(controller.load);
      await pumpAt(
        tester,
        1320,
        HomeWorkshopView(
          controller: controller,
          queues: sampleQueues(),
          layout: HomeLayout.wide,
        ),
      );
      expect(find.text('9'), findsOneWidget, reason: '31 días: 3 + 2 + 4');
      await tester.tap(find.text('8 semanas'));
      await tester.pumpAndSettle();
      expect(find.text('26 oct'), findsOneWidget);
      expect(find.text('9'), findsOneWidget, reason: 'la misma suma');
    });

    testWidgets('sin la contabilidad no se ve lo que cuestan los mecánicos',
        (tester) async {
      final controller = HomeOperationsController(
        loadMetrics: (_) async => sampleMetrics(mechanicCost: false),
        loadDeliveries: (day) async =>
            HomeDeliveries(today: day, byDay: const {}),
        today: () => today,
      );
      addTearDown(controller.dispose);
      await tester.runAsync(controller.load);
      for (final layout in HomeLayout.values) {
        await pumpAt(
          tester,
          layout == HomeLayout.phone ? 390 : 1320,
          HomeWorkshopView(
            controller: controller,
            queues: sampleQueues(),
            layout: layout,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Capacidad'), findsOneWidget);
        expect(find.text('Servicios del taller'), findsNothing);
        expect(find.text('Costo de mecánicos'), findsNothing);
      }
    });

    // 2026-12-18: un tramo de color sin hijo dentro de una fila sin estirar
    // mide cero de alto, y la barra de contribución y costo no se veía.
    testWidgets('las barras partidas se dibujan con su alto', (tester) async {
      final controller = operations();
      await tester.runAsync(controller.load);
      await pumpAt(
        tester,
        1320,
        HomeWorkshopView(
          controller: controller,
          queues: sampleQueues(),
          layout: HomeLayout.wide,
        ),
      );
      final roles = VinabikeThemeRoles.of(
        tester.element(find.byType(HomeWorkshopView)),
      );
      final split = find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == roles.chart.sales,
      );
      expect(split, findsWidgets);
      for (final element in split.evaluate()) {
        expect((element.renderObject! as RenderBox).size.height, 19);
      }
    });

    testWidgets('más vendidos se ordena por venta', (tester) async {
      final controller = operations();
      await tester.runAsync(controller.load);
      await pumpAt(
        tester,
        1320,
        HomeProductsView(controller: controller, layout: HomeLayout.wide),
      );
      final a = tester.getTopLeft(find.text('Producto de prueba A')).dy;
      final b = tester.getTopLeft(find.text('Producto de prueba B')).dy;
      expect(a, lessThan(b), reason: 'por unidades, A vendió más');
      await tester.tap(find.text('Venta'));
      await tester.pumpAndSettle();
      final a2 = tester.getTopLeft(find.text('Producto de prueba A')).dy;
      final b2 = tester.getTopLeft(find.text('Producto de prueba B')).dy;
      expect(b2, lessThan(a2), reason: 'por venta, B vendió más');
    });
  });
}
