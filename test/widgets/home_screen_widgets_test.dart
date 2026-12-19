import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_reports_service.dart';
import 'package:vinabike_erp/shared/home/home_deliveries.dart';
import 'package:vinabike_erp/shared/home/home_finance_controller.dart';
import 'package:vinabike_erp/shared/home/home_money.dart';
import 'package:vinabike_erp/shared/home/home_operations_controller.dart';
import 'package:vinabike_erp/shared/home/home_range.dart';
import 'package:vinabike_erp/shared/home/widgets/home_attention_band.dart';
import 'package:vinabike_erp/shared/home/widgets/home_finance_view.dart';
import 'package:vinabike_erp/shared/home/widgets/home_money_chart.dart';
import 'package:vinabike_erp/shared/home/widgets/home_operations_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';

import '../support/home_fakes.dart';

/// El Inicio dibujado en escritorio, intermedio y teléfono, claro y oscuro:
/// nada se desborda ni se corta, y lo que se toca abre lo que dice.
void main() {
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

    testWidgets('cada fila abre su lista y cada trabajo se abre', (tester) async {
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
          final labels =
              HomeMoneyLabels(cash: basis == HomeMoneyBasis.cash);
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
        final disabled = data.hasFlag(SemanticsFlag.hasEnabledState) &&
            !data.hasFlag(SemanticsFlag.isEnabled);
        if (data.hasFlag(SemanticsFlag.isButton) &&
            !disabled &&
            !data.hasAction(SemanticsAction.tap)) {
          missing.add(data.label);
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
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
