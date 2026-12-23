import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/shared/services/window_zoom_service.dart';
import 'package:vinabike_erp/shared/widgets/copyable_text_scope.dart';
import 'package:vinabike_erp/shared/widgets/window_zoom_scope.dart';

/// El taller, 2026-12-23: «cada vez que modifico un producto el scroller se
/// sube hacia el principio solo y no deja de subir… pasa algo similar al
/// modificar fechas de pago en la vista de calendario».
///
/// La ventana del ERP va al 80 % (`WindowZoomScope`) y Flutter calcula mal
/// dónde quedó el mouse dentro de una lista desplazada cuando algo la achica:
/// cree que está muy por encima y la mueve sola, sin fin a la vista.
class _MouseDragsToScroll extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
}

/// Donde existe marcar texto con el mouse y se usa el ERP.
const _desktop = TargetPlatformVariant(
  {TargetPlatform.macOS, TargetPlatform.windows},
);

/// Lo que dura el clic de una persona. Bajo 100 ms Flutter ni anota dónde fue
/// y la falla no se ve: por eso un clic automático corto no la muestra.
const _humanPress = Duration(milliseconds: 240);

void main() {
  late List<String> copied;

  setUp(() {
    copied = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// La app como se usa: ventana de escritorio y el zoom con que parte, 0,8.
  Future<void> pumpApp(
    WidgetTester tester,
    Widget page, {
    double zoom = 0.8,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) {
        final service = WindowZoomService();
        while (service.scale < zoom - 0.001) {
          service.zoomIn();
        }
        return service;
      },
      child: MaterialApp(
        scrollBehavior: _MouseDragsToScroll(),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('es')],
        builder: (context, child) => WindowZoomScope(child: child!),
        home: Scaffold(body: CopyableTextScope(child: page)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Widget rows(ScrollController controller, {VoidCallback? onTap}) =>
      ListView.builder(
        controller: controller,
        itemExtent: 64,
        itemCount: 260,
        itemBuilder: (_, index) => InkWell(
          onTap: onTap,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Producto $index'),
          ),
        ),
      );

  Future<TestGesture> press(WidgetTester tester, Offset at) async {
    final mouse = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await tester.pump(_humanPress);
    return mouse;
  }

  /// Deja correr el tiempo cuadro a cuadro, como en la pantalla.
  Future<void> waitSeconds(WidgetTester tester, int seconds) async {
    for (var frame = 0; frame < seconds * 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> pressCopy(WidgetTester tester) async {
    final command = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.meta
        : LogicalKeyboardKey.control;
    await tester.sendKeyDownEvent(command);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(command);
    await tester.pump();
  }

  ScrollController scrollController() {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    return controller;
  }

  for (final zoom in [0.8, 1.0, 1.25]) {
    testWidgets('a click on a row leaves a scrolled list where it was ($zoom)',
        (tester) async {
      final controller = scrollController();
      var opened = 0;
      await pumpApp(
        tester,
        rows(controller, onTap: () => opened++),
        zoom: zoom,
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final before = controller.offset;

      final mouse =
          await press(tester, tester.getCenter(find.text('Producto 255')));
      await mouse.up();
      await waitSeconds(tester, 3);

      expect(opened, 1);
      expect(controller.offset, before);
    }, variant: _desktop);

    testWidgets('marking text far down a list copies what is there ($zoom)',
        (tester) async {
      final controller = scrollController();
      await pumpApp(tester, rows(controller), zoom: zoom);
      controller.jumpTo(8000);
      await tester.pumpAndSettle();

      final row = find.text('Producto 128');
      final from = tester.getTopLeft(row) + const Offset(1, 6);
      final to = tester.getTopRight(row) + const Offset(-1, 6);
      final mouse = await press(tester, from);
      await mouse.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await mouse.moveTo(to);
      await tester.pump();
      await mouse.up();
      await waitSeconds(tester, 2);

      expect(controller.offset, 8000);
      await pressCopy(tester);
      expect(copied, ['Producto 128']);

      // Doble clic marca la palabra que se tocó, también lejos del comienzo.
      final word =
          tester.getTopLeft(find.text('Producto 130')) + const Offset(20, 6);
      for (var click = 0; click < 2; click++) {
        final again = await tester.startGesture(
          word,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 40));
        await again.up();
        await tester.pump(const Duration(milliseconds: 40));
      }
      await waitSeconds(tester, 1);
      expect(controller.offset, 8000);
      await pressCopy(tester);
      expect(copied.last, 'Producto');
    }, variant: _desktop);
  }

  // Al abrir un producto cambia el texto del panel de al lado, y Flutter
  // vuelve a aplicar el último clic a toda la página.
  testWidgets('a text that changes elsewhere after a click does not move it',
      (tester) async {
    final controller = scrollController();
    final detail = ValueNotifier<String>('Sin producto');
    addTearDown(detail.dispose);
    await pumpApp(
      tester,
      Row(
        children: [
          Expanded(child: rows(controller)),
          SizedBox(
            width: 300,
            child: ValueListenableBuilder<String>(
              valueListenable: detail,
              builder: (_, text, __) => Column(
                key: ValueKey(text),
                children: [Text(text), Text('$text · en venta')],
              ),
            ),
          ),
        ],
      ),
    );
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final before = controller.offset;

    final mouse =
        await press(tester, tester.getCenter(find.text('Producto 255')));
    await mouse.up();
    for (final product in ['Eje trasero', 'Luz trasera', 'Oliva']) {
      detail.value = product;
      await waitSeconds(tester, 1);
    }

    expect(controller.offset, before);
  }, variant: _desktop);

  testWidgets('picking a day leaves the calendar in its month', (tester) async {
    DateTime? picked;
    await pumpApp(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked = await showDatePicker(
            context: context,
            initialDate: DateTime(2026, 12, 23),
            firstDate: DateTime(2000),
            lastDate: DateTime(2026, 12, 24),
          ),
          child: const Text('Fecha de pago'),
        ),
      ),
    );
    await tester.tap(find.text('Fecha de pago'));
    await tester.pumpAndSettle();
    expect(find.text('diciembre de 2026'), findsOneWidget);

    final mouse = await press(tester, tester.getCenter(find.text('22')));
    await mouse.up();
    await waitSeconds(tester, 3);

    expect(find.text('diciembre de 2026'), findsOneWidget);
    await tester.tap(find.text('ACEPTAR').hitTestable());
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 12, 22));
  }, variant: _desktop);

  testWidgets(
      'dragging past the edge moves the list, only while the button is down',
      (tester) async {
    final controller = scrollController();
    await pumpApp(
      tester,
      Column(
        children: [
          const SizedBox(height: 120),
          Expanded(child: rows(controller)),
        ],
      ),
    );
    controller.jumpTo(8000);
    await tester.pumpAndSettle();

    final list = tester.getRect(find.byType(ListView));
    final mouse = await press(tester, list.topLeft + const Offset(40, 90));
    await mouse.moveTo(list.topLeft + const Offset(44, 40));
    await tester.pump();
    expect(controller.offset, 8000, reason: 'dentro de la lista no se mueve');

    await mouse.moveTo(list.topLeft + const Offset(44, -40));
    await waitSeconds(tester, 1);
    final reached = controller.offset;
    expect(reached, closeTo(8000 - 600, 60),
        reason: 'marcar hacia arriba la sube, a 600 píxeles por segundo');

    // Un dedo apoyado en la pantalla no la deja andando al soltar el mouse.
    final finger = await tester.startGesture(
      list.bottomLeft + const Offset(300, -60),
      pointer: 91,
    );
    await mouse.up();
    final released = controller.offset;
    await waitSeconds(tester, 2);
    expect(controller.offset, released, reason: 'al soltar queda donde está');
    await finger.up();
  }, variant: _desktop);

  // Los menús de Flutter piden una lista sin barra ni rebote (`copyWith`).
  testWidgets('a long open menu does not move by itself', (tester) async {
    int? chosen;
    await pumpApp(
      tester,
      DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: 150,
          items: [
            for (var i = 0; i < 200; i++)
              DropdownMenuItem(value: i, child: Text('Cuenta $i')),
          ],
          onChanged: (value) => chosen = value,
        ),
      ),
    );
    await tester.tap(find.text('Cuenta 150').first);
    await tester.pumpAndSettle();
    final menu = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((state) => state.position)
        .firstWhere((position) => position.maxScrollExtent > 2000);
    final before = menu.pixels;
    expect(before, greaterThan(1000));

    final mouse =
        await press(tester, tester.getCenter(find.text('Cuenta 152').last));
    await waitSeconds(tester, 1);
    expect(menu.pixels, before);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(chosen, 152);
  }, variant: _desktop);

  // Los pedidos y los trabajos: una tabla ancha que corre hacia el lado, con
  // sus filas adentro.
  testWidgets('a click in a wide table moves neither of its two scrolls',
      (tester) async {
    final across = scrollController();
    final down = scrollController();
    await pumpApp(
      tester,
      SingleChildScrollView(
        controller: across,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: 4000,
          child: ListView.builder(
            controller: down,
            itemExtent: 48,
            itemCount: 300,
            itemBuilder: (_, row) => Row(
              children: [
                for (var column = 0; column < 20; column++)
                  SizedBox(width: 200, child: Text('F$row C$column')),
              ],
            ),
          ),
        ),
      ),
    );
    across.jumpTo(1500);
    down.jumpTo(6000);
    await tester.pumpAndSettle();

    final cell = find.text('F130 C10');
    final mouse = await press(tester, tester.getCenter(cell));
    await mouse.up();
    await waitSeconds(tester, 2);
    expect((across.offset, down.offset), (1500, 6000));

    final from = tester.getTopLeft(cell) + const Offset(1, 6);
    final drag = await press(tester, from);
    await drag.moveBy(const Offset(20, 1));
    await tester.pump();
    await drag.moveTo(tester.getTopRight(cell) + const Offset(-1, 6));
    await tester.pump();
    await drag.up();
    await waitSeconds(tester, 1);
    expect((across.offset, down.offset), (1500, 6000));
    await pressCopy(tester);
    expect(copied.last, startsWith('F130 C10'));
  }, variant: _desktop);

  // La red: una lista armada con un comportamiento nuevo, que no parte del
  // vigente, se queda sin marcar texto en vez de moverse sola.
  testWidgets('a list with its own scroll behaviour does not move either',
      (tester) async {
    final controller = scrollController();
    await pumpApp(
      tester,
      ScrollConfiguration(
        behavior: const MaterialScrollBehavior(),
        child: rows(controller),
      ),
    );
    controller.jumpTo(8000);
    await tester.pumpAndSettle();

    final mouse =
        await press(tester, tester.getCenter(find.text('Producto 128')));
    await mouse.up();
    await waitSeconds(tester, 2);
    expect(controller.offset, 8000);
  }, variant: _desktop);

  testWidgets('leaving the page while the list is moving is safe',
      (tester) async {
    final controller = scrollController();
    final open = ValueNotifier<bool>(true);
    addTearDown(open.dispose);
    await pumpApp(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: open,
        builder: (_, shown, __) => shown
            ? Column(
                children: [
                  const SizedBox(height: 120),
                  Expanded(child: rows(controller)),
                ],
              )
            : const Text('Otra página'),
      ),
    );
    controller.jumpTo(8000);
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(ListView));
    final mouse = await press(tester, list.topLeft + const Offset(40, 90));
    await mouse.moveTo(list.topLeft + const Offset(44, -40));
    await waitSeconds(tester, 1);
    expect(controller.offset, lessThan(8000));

    open.value = false;
    await waitSeconds(tester, 1);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('Otra página'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: _desktop);

  // Quien arrastra en un diálogo y lo cierra con Esc suelta el botón cuando la
  // zona ya no está.
  testWidgets('releasing the button after the zone is gone is safe',
      (tester) async {
    await pumpApp(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => Dialog(
              child: SizedBox(
                width: 400,
                height: 300,
                child: ListView(
                  children: [
                    for (var i = 0; i < 80; i++) Text('Pago $i'),
                  ],
                ),
              ),
            ),
          ),
          child: const Text('Pagos'),
        ),
      ),
    );
    await tester.tap(find.text('Pagos'));
    await tester.pumpAndSettle();

    final list = tester.getRect(find.byType(ListView));
    final mouse = await press(tester, list.center);
    await mouse.moveTo(list.bottomCenter + const Offset(0, 60));
    await waitSeconds(tester, 1);
    Navigator.of(tester.element(find.byType(Dialog))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await mouse.moveBy(const Offset(0, 20));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: _desktop);
}
