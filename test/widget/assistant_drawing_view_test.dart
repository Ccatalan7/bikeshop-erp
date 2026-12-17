import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_answer_blocks.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_destination.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/assistant_drawing.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_drawing_look.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_drawing_plot.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_drawing_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_goal_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_simulator_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

import '../support/fake_business_cut_service.dart';
import '../support/real_fonts.dart';

/// Los dibujos del asistente se tocan (dueño, 2026-12-16: «que las barras son
/// cliqueables y te muestran detalles… piensa más allá»). Todo inventado; las
/// respuestas son las mismas que prueba el servidor.
void main() {
  setUpAll(loadRealFonts);

  final contract = jsonDecode(
    File('test/fixtures/assistant_drawings.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<AIAssistantAnswerBlock> answer(int at) => parseAIAssistantAnswer(
      ((contract['answers'] as List)[at] as Map)['drawn'] as String);
  AssistantDrawing drawing(int at) =>
      answer(at).whereType<AIAssistantAnswerDrawing>().single.drawing;
  const result = 0, lines = 1, stacked = 2, running = 3, ranking = 4;
  const waterfall = 5, parts = 6, map = 7, goal = 8, written = 9, whatIf = 10;

  late FakeBusinessCutService service;
  late List<String> asked;
  late List<AIAssistantEntityRef> opened;

  setUp(() {
    service = FakeBusinessCutService();
    asked = <String>[];
    opened = <AIAssistantEntityRef>[];
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    double width = 420,
    double screen = 1440,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool still = true,
    Alignment at = Alignment.topLeft,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(screen, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: Align(
              alignment: at,
              child: SizedBox(
                width: width,
                child: ListView(children: <Widget>[child]),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Widget view(int at) => AssistantDrawingView(
        drawing: drawing(at),
        service: service,
        onAsk: asked.add,
        onOpen: opened.add,
      );

  /// La barra [at] de [count], contando las cifras del eje a la derecha.
  Offset bar(WidgetTester tester, int at, int count) {
    final box = tester.getRect(find.byType(AssistantPlotView));
    return box.topLeft + Offset((box.width - 62) / count * (at + 0.5), 60);
  }

  testWidgets('quieto ya dice la cifra de la que habla', (tester) async {
    await show(tester, view(result));
    expect(find.text('Septiembre salvó el trimestre'), findsOneWidget);
    expect(find.text('Octubre va hasta el día 16'), findsOneWidget);
    expect(find.text('Resultado por mes · jul – oct'), findsOneWidget);
    expect(find.text(r'$300.000'), findsOneWidget);
    expect(find.text('Septiembre'), findsOneWidget);
    // Que se abre se ve sin pasar el mouse.
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(service.asked, isEmpty);
  });

  testWidgets('con el mouse se lee otra; al salir, vuelve', (tester) async {
    await show(tester, view(result));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(bar(tester, 0, 4));
    await tester.pump();
    expect(find.text(r'−$120.000'), findsOneWidget);
    expect(find.text('Julio'), findsOneWidget);
    await mouse.moveTo(const Offset(800, 800));
    await tester.pump();
    expect(find.text(r'$300.000'), findsOneWidget);
  });

  testWidgets('una barra se abre hasta el documento y se vuelve',
      (tester) async {
    await show(tester, view(result));
    await tester.tapAt(bar(tester, 2, 4));
    await tester.pumpAndSettle();
    expect(service.asked.single['into'], {'key': '2026-09'});
    expect(service.asked.single['limit'], 6);

    // Adentro: por dónde mirarlo, sus filas y cuánto queda fuera.
    expect(find.text('Categorías'), findsOneWidget);
    expect(find.text('Repuestos de transmisión'), findsOneWidget);
    expect(find.text('2 más'), findsOneWidget);

    // Una fila, más adentro.
    await tester.tap(find.text('Repuestos de ruedas'));
    await tester.pumpAndSettle();
    expect(service.asked.last['into'], {'key': 'Componentes / Ruedas'});
    expect(service.asked.last['start'], '2026-09-01');
    expect(find.byTooltip('Volver'), findsOneWidget);

    // Y por la pestaña, sus ventas.
    await tester.tap(find.text('Ventas'));
    await tester.pumpAndSettle();
    expect(service.asked.last['by'], 'record');
    expect(service.asked.last.containsKey('into'), isFalse);
    expect(find.text('FV-0101'), findsOneWidget);
    expect(find.text('Rita Prueba · 28 sept'), findsOneWidget);
    // Un movimiento de los libros no tiene dónde abrirse.
    expect(find.byIcon(Icons.arrow_outward), findsOneWidget);
    await tester.tap(find.text('Ajuste de mes'), warnIfMissed: false);
    expect(opened, isEmpty);
    await tester.tap(find.text('FV-0101'));
    expect(opened.single.kind, AIAssistantEntityKind.salesInvoice);
    expect(opened.single.detailWorkspaceRoute,
        '/sales/invoices/11111111-1111-4111-8111-111111111111');

    // De vuelta: primero el mes, después nada.
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Repuestos de ruedas'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsNothing);
  });

  testWidgets('tocar la misma barra la cierra; otra la reemplaza',
      (tester) async {
    await show(tester, view(result));
    await tester.tapAt(bar(tester, 2, 4));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsOneWidget);
    await tester.tapAt(bar(tester, 0, 4));
    await tester.pumpAndSettle();
    expect(service.asked.last['into'], {'key': '2026-07'});
    expect(find.text('Categorías'), findsOneWidget);
    await tester.tapAt(bar(tester, 0, 4));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsNothing);
  });

  testWidgets('con el teclado: flechas, Intro y Escape', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, view(result));
    final plot = find.descendant(
      of: find.byType(AssistantPlotView),
      matching: find.byType(GestureDetector),
    );
    Focus.of(tester.element(plot.first)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('Agosto'), findsOneWidget);
    final node = tester.getSemantics(
        find.bySemanticsLabel('Septiembre salvó el trimestre').last);
    expect(node.value, r'agosto: −$40.000');
    expect(node.increasedValue, r'septiembre: $300.000');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(service.asked.single['into'], {'key': '2026-08'});
    expect(find.text('Categorías'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsNothing);
    semantics.dispose();
  });

  testWidgets('más filas, y la pregunta queda empezada', (tester) async {
    await show(tester, view(ranking));
    await tester.tap(find.text('3 más'));
    await tester.pumpAndSettle();
    // Más de lo mismo no cambia lo que dijo el asistente.
    expect(service.asked.single['limit'], 13);
    expect(find.text('Transmisión y ruedas son la mitad'), findsOneWidget);
    expect(find.text('Volver'), findsNothing);

    await tester.tap(find.text('Repuestos de ruedas').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 más').first);
    await tester.pumpAndSettle();
    expect(service.asked.last['limit'], 13);
    await tester.ensureVisible(find.text('Preguntar por esto'));
    await tester.tap(find.text('Preguntar por esto'));
    expect(asked, [r'Repuestos de ruedas, ago – oct ($700.000): ']);
  });

  testWidgets('si no carga lo dice, y se pide de nuevo', (tester) async {
    await show(tester, view(result));
    service.failure = Exception('sin red');
    await tester.tapAt(bar(tester, 2, 4));
    await tester.pumpAndSettle();
    expect(find.text('No cargó'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('No cargó'), findsNothing);
    expect(find.text('Categorías'), findsOneWidget);
    expect(service.asked.last, service.asked.first);

    // Lo que ya se veía no se pierde por una pestaña que falló.
    service.failure = const PostgrestException(message: 'x', code: '42501');
    await tester.tap(find.text('Clientes'));
    await tester.pumpAndSettle();
    expect(find.text('Sin permiso para verlo'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(service.asked.last['by'], 'customer');
    expect(find.text('Repuestos de ruedas'), findsOneWidget);
  });

  testWidgets('lo que llega tarde no vuelve a abrir lo que se cerró',
      (tester) async {
    await show(tester, view(result));
    final slow = service.hold = Completer<void>();
    await tester.tapAt(bar(tester, 2, 4));
    await tester.pump();
    // El nombre y la cifra ya están: son los de la barra.
    expect(find.text(r'$300.000'), findsNWidgets(2));
    await tester.tapAt(bar(tester, 2, 4));
    await tester.pump();
    service.hold = null;
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se mira de otra forma y se vuelve a lo que dijo el asistente',
      (tester) async {
    await show(tester, view(lines));
    expect(find.text('Servicios'), findsOneWidget);
    // La protagonista es la que nombró primero.
    expect(tester.getTopLeft(find.text('Servicios')).dx,
        lessThan(tester.getTopLeft(find.text('Repuestos')).dx));

    await tester.tap(find.text('por mes y por tipo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Por categoría'));
    await tester.pumpAndSettle();
    expect(service.asked.single['by'], 'category');
    expect(service.asked.single['split'], isNull);
    expect(find.text('Vendido por categoría'), findsOneWidget);
    expect(find.text('Repuestos de transmisión'), findsOneWidget);

    await tester.tap(find.text('Vendido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cobrado'));
    await tester.pumpAndSettle();
    expect(service.asked.last['measure'], 'collected');

    await tester.tap(find.text('ago – oct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mes pasado'));
    await tester.pumpAndSettle();
    expect(service.asked.last['start'], '2026-09-01');
    expect(service.asked.last['end'], '2026-09-30');

    await tester.tap(find.text('ago – oct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comparar con lo anterior'));
    await tester.pumpAndSettle();
    expect(service.asked.last['compare'], 'previous');

    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Los servicios crecieron más'), findsOneWidget);
    expect(find.text('Servicios'), findsOneWidget);
    expect(find.text('Volver'), findsNothing);
  });

  testWidgets('contra lo anterior, los dos totales van antes de la lista',
      (tester) async {
    await show(tester, view(ranking));
    await tester.tap(find.text('ago – oct'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comparar con lo anterior'));
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('Repuestos de transmisión')).dy;
    for (final text in <String>[
      'Ago – oct',
      r'$700.000',
      'Agosto',
      r'$640.000',
    ]) {
      expect(tester.getTopLeft(find.text(text)).dy, lessThan(first),
          reason: text);
    }
  });

  testWidgets('en el borde de la pantalla, el menú no se sale del dibujo',
      (tester) async {
    await show(tester, view(ranking), at: Alignment.topRight);
    await tester.tap(find.text('ago – oct'));
    await tester.pumpAndSettle();
    final menu = tester.getRect(find.byType(VbPopoverSurface));
    final drawn = tester.getRect(find.byType(AssistantDrawingView));
    expect(menu.left, greaterThanOrEqualTo(drawn.left));
    expect(menu.right, lessThanOrEqualTo(drawn.right));
  });

  testWidgets('sumar cada día con los anteriores no vuelve a leer',
      (tester) async {
    await show(tester, view(running));
    // 250 contra 200 al quinto día.
    expect(find.text(r'$250.000'), findsOneWidget);
    expect(find.text(r'$200.000'), findsOneWidget);
    expect(find.text('Al 5 oct'), findsOneWidget);
    await tester.tap(find.text('por día, acumulado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acumulado'));
    await tester.pumpAndSettle();
    expect(service.asked, isEmpty);
    // Ahora cada día por su cuenta, con la marca de lo anterior.
    expect(find.text('Vendido por día'), findsOneWidget);
    expect(find.text(r'$60.000'), findsOneWidget);
    expect(find.textContaining(r'$80.000 antes'), findsOneWidget);
    expect(find.text('1 sept – 5 sept'), findsOneWidget);
  });

  testWidgets('las partes de cada mes se leen con su nombre', (tester) async {
    await show(tester, view(stacked));
    for (final name in <String>['Repuestos', 'Servicios', 'Accesorios']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text(r'$150.000'), findsOneWidget);
    expect(find.text('Octubre, al 16'), findsOneWidget);
  });

  testWidgets('un total que termina en otro', (tester) async {
    await show(tester, view(waterfall));
    expect(find.text('Quedó'), findsOneWidget);
    expect(find.text(r'$300.000'), findsOneWidget);
    expect(find.text('aprox.'), findsOneWidget);
    await tester.tap(find.text('Sueldos'));
    await tester.pumpAndSettle();
    expect(service.asked.single['into'], {'key': 'wages'});
    // Se abre debajo de su fila.
    expect(tester.getTopLeft(find.text('Categorías')).dy,
        lessThan(tester.getTopLeft(find.text('Arriendo')).dy));
  });

  testWidgets('en qué se fue lo vendido, y lo que quedó', (tester) async {
    await show(tester, view(parts));
    expect(find.text('Vendido sin IVA'), findsNothing);
    expect(
      <double>[
        for (final name in <String>[
          'Sueldos',
          'Mercadería',
          'Arriendo',
          'Otros gastos',
          'Quedó',
        ])
          tester.getTopLeft(find.text(name)).dy,
      ],
      isSorted,
    );
    // Parte de lo vendido, como lo dice la respuesta.
    expect(find.text('35 %'), findsOneWidget);
    expect(find.text(r'$350.000'), findsOneWidget);
    expect(find.text('30 %'), findsOneWidget);
    expect(find.text(r'$300.000'), findsOneWidget);
    await tester.tap(find.text('Mercadería'));
    await tester.pumpAndSettle();
    expect(service.asked.single['into'], {'key': 'goods'});
  });

  testWidgets('un mes que perdió no inventa que algo quedó', (tester) async {
    final drawn = ((contract['answers'] as List)[parts] as Map)['drawn'];
    final lines = '$drawn'.split('\n');
    final raw = jsonDecode(lines[1]) as Map<String, dynamic>;
    final rows = (raw['corte'] as Map)['rows'] as List;
    (rows.first as Map)['value'] = 600000;
    final lost = parseAssistantDrawing(jsonEncode(raw)) as AssistantDrawing;
    await show(tester, AssistantDrawingView(drawing: lost, service: service));
    expect(find.text('Quedó'), findsNothing);
    expect(find.text('50 %'), findsOneWidget, reason: 'parte de lo gastado');
  });

  testWidgets('un cuadro del mapa abre ese día a esa hora', (tester) async {
    await show(tester, view(map));
    expect(find.text('9 trabajos'), findsOneWidget);
    expect(find.text('Sábado, 12:00'), findsOneWidget);
    expect(find.text('Sin hora o fuera de horario'), findsOneWidget);

    final box = tester.getRect(find.byType(AssistantHeatMap));
    // El último de la primera fila: sábado a las 11.
    await tester.tapAt(box.topRight + const Offset(-20, 35));
    await tester.pumpAndSettle();
    expect(service.asked.single['into'], {'key': '11', 'split': '6'});
    expect(find.text('3 trabajos'), findsOneWidget);
    expect(find.text('Sábado, 11:00'), findsNWidgets(2));
    // Uno en cero no abre nada: miércoles a las 11.
    await tester.tapAt(box.topLeft + Offset(box.width * 0.48, 35));
    await tester.pumpAndSettle();
    expect(service.asked, hasLength(1));
    expect(find.text('0 trabajos'), findsOneWidget);
  });

  testWidgets('lo que escribió el asistente se lee, pero no se abre',
      (tester) async {
    await show(tester, view(written));
    expect(find.text('Resto'), findsOneWidget);
    expect(find.text('65 %'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    await tester.tap(find.text('Sueldos'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(service.asked, isEmpty);
  });

  testWidgets('una meta dice cuánto falta, o cuánto pasó', (tester) async {
    final half = answer(goal).whereType<AIAssistantAnswerGoal>().single.goal;
    await show(tester, AssistantGoalView(goal: half));
    expect(find.text('Falta'), findsOneWidget);
    expect(find.text(r'$300.000'), findsNWidgets(2));
    await show(
      tester,
      const AssistantGoalView(
        goal: AssistantGoal(
          title: 'Pasó',
          unit: 'clp',
          value: 700000,
          target: 600000,
          valueName: 'Vendido',
          targetName: 'Para no perder',
        ),
      ),
    );
    expect(find.text('De más'), findsOneWidget);
    expect(find.text(r'$100.000'), findsOneWidget);
  });

  testWidgets('los supuestos se mueven y la cuenta se rehace', (tester) async {
    final simulator =
        answer(whatIf).whereType<AIAssistantAnswerSimulator>().single.simulator;
    await show(
      tester,
      AssistantSimulatorView(simulator: simulator, onAsk: asked.add),
    );
    expect(find.text(r'$325.000'), findsOneWidget);
    expect(find.text(r'+$25.000'), findsOneWidget);
    expect(find.text('9,1 %'), findsOneWidget);
    expect(find.text('Volver al inicio'), findsNothing);

    // Perder todos los que se puede mover: 30 % menos de trabajos.
    final lost = find.byType(Slider).last;
    await tester.drag(lost, const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('30 %'), findsOneWidget);
    expect(find.text(r'$242.500'), findsOneWidget);
    expect(find.text(r'−$57.500'), findsOneWidget);

    await tester.tap(find.text('Preguntar por esto'));
    expect(asked, [
      r'Alza de los servicios 10 %, Trabajos que se pierden 30 % ($242.500): ',
    ]);
    await tester.tap(find.text('Volver al inicio'));
    await tester.pumpAndSettle();
    expect(find.text(r'$325.000'), findsOneWidget);
  });

  testWidgets('lo abierto sigue abierto al deslizar la conversación',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1440, 700);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: ListView.builder(
          itemCount: 40,
          itemBuilder: (_, index) =>
              index == 0 ? view(ranking) : const SizedBox(height: 300),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repuestos de ruedas').first);
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 6000));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsOneWidget);
    expect(service.asked, hasLength(1));
  });

  testWidgets('en un teléfono chico, con letra grande y abierto, nada se corta',
      (tester) async {
    for (final brightness in Brightness.values) {
      for (final scale in <double>[1, 1.6]) {
        for (final at in <int>[
          result,
          lines,
          stacked,
          running,
          ranking,
          waterfall,
          parts,
          map,
          written,
        ]) {
          service = FakeBusinessCutService();
          await show(
            tester,
            KeyedSubtree(key: UniqueKey(), child: view(at)),
            width: 288,
            screen: 320,
            brightness: brightness,
            textScale: scale,
          );
          final plot = find.byType(AssistantPlotView);
          final heat = find.byType(AssistantHeatMap);
          if (plot.evaluate().isNotEmpty) {
            await tester.tapAt(bar(tester, 1, 4));
          } else if (heat.evaluate().isNotEmpty) {
            final box = tester.getRect(heat);
            await tester.tapAt(box.topRight + const Offset(-20, 70));
          } else if (at != written) {
            await tester.tap(find.byIcon(Icons.chevron_right).first);
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$at $scale');
        }
      }
    }
  });

  testWidgets('con el dedo, lo que se toca mide 48', (tester) async {
    await show(tester, view(ranking), width: 360, screen: 390);
    await tester.tap(find.text('Repuestos de ruedas').first);
    await tester.pumpAndSettle();
    for (final finder in <Finder>[
      find.text('Vendido').first,
      find.text('Categorías'),
      find.text('3 más'),
      find.text('2 más'),
      find.text('Preguntar por esto'),
      find.text('Repuestos de transmisión').first,
    ]) {
      final target = find.ancestor(of: finder, matching: find.byType(InkWell));
      expect(tester.getSize(target.first).height, greaterThanOrEqualTo(47),
          reason: '$finder');
    }
    expect(tester.getSize(find.byTooltip('Volver')).height, 48);
  });

  testWidgets('los tonos se leen en claro y en oscuro', (tester) async {
    double contrast(Color one, Color other) {
      final a = one.computeLuminance() + 0.05;
      final b = other.computeLuminance() + 0.05;
      return a > b ? a / b : b / a;
    }

    for (final preset in AppearancePresets.all) {
      for (final brightness in Brightness.values) {
        late AssistantDrawingLook look;
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(preset: preset, brightness: brightness),
          home: Builder(builder: (context) {
            look = AssistantDrawingLook.of(context);
            return const SizedBox.shrink();
          }),
        ));
        await tester.pumpAndSettle();
        for (final tone in look.heat) {
          expect(contrast(look.inkOn(tone), tone), greaterThanOrEqualTo(4.5),
              reason: '$brightness $tone');
        }
        // La protagonista y la segunda se distinguen de la superficie.
        for (final at in <int>[0, 1, 2]) {
          expect(
              contrast(look.series(at), look.surface), greaterThanOrEqualTo(3),
              reason: '$brightness serie $at');
        }
      }
    }
  });
}

/// De arriba abajo.
final Matcher isSorted = predicate<List<double>>(
  (values) {
    for (var at = 1; at < values.length; at++) {
      if (values[at] <= values[at - 1]) return false;
    }
    return true;
  },
  'va en orden',
);
