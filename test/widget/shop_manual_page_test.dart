import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/bikeshop/models/shop_manual.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/shop_manual_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/shop_manual_controller.dart';
import 'package:vinabike_erp/modules/messaging/services/spoken_draft.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

import '../support/fake_shop_manual_service.dart';
import '../support/fake_voice_recorder.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Taller › Manual del taller (2026-12-17): cómo se hace cada cosa aquí, para
/// quien trabaja y para quien recién llega.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });
  tearDown(SpokenDraft.reset);

  late FakeShopManualService service;
  late ShopManualController controller;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 1000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    void Function(FakeShopManualService service)? arrange,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = FakeShopManualService();
    arrange?.call(service);
    controller = ShopManualController(service: service);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: ShopManualPage(
            controller: controller,
            includeWorkspaceShell: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('shop-manual-entry-$id'));
  Finder ask(String id) => find.byKey(ValueKey('shop-manual-question-$id'));
  Finder confirm(String id) => find.byKey(ValueKey('shop-manual-confirm-$id'));
  Finder field(String label) =>
      find.byKey(ValueKey('shop-manual-field-$label'));
  final search = find.byKey(const ValueKey('shop-manual-search'));
  final shelves = find.byKey(const ValueKey('shop-manual-shelves'));
  final save = find.byKey(const ValueKey('shop-manual-save'));
  final remove = find.byKey(const ValueKey('shop-manual-remove'));

  Future<void> show(WidgetTester tester, String shelf) async {
    await tester.tap(
      find.descendant(of: shelves, matching: find.text(shelf)).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, Finder row) async {
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(row) + const Offset(60, 24));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(search, text);
    await tester.pump(ShopManualController.typingPause);
    await tester.pumpAndSettle();
  }

  testWidgets('cada regla entera, con de dónde sale, por tema', (tester) async {
    await pump(tester);
    expect(
        find.text('5 reglas · 2 por confirmar · 1 pregunta'), findsOneWidget);
    expect(find.text('Por confirmar · 12 cosas dejadas para después'),
        findsOneWidget);
    expect(find.text('Al día · 80 trabajos de los últimos seis meses'),
        findsOneWidget);
    expect(find.text('Dicho por el dueño · julio de 2026'), findsOneWidget);
    expect(
        find.text('Dicho por el equipo · septiembre de 2026'), findsOneWidget);
    expect(find.text('Casi siempre acepta la segunda versión.'), findsOneWidget,
        reason: 'el porqué también se lee');
    // La pregunta va con su tema.
    expect(ask('abrir'), findsOneWidget);
    expect(find.text('Sin contestar'), findsOneWidget);

    await show(tester, 'Precios');
    expect(row('abono'), findsOneWidget);
    expect(row('caro'), findsNothing);
    await show(tester, 'Por confirmar');
    expect(row('caro'), findsOneWidget);
    expect(row('cadena'), findsOneWidget);
    expect(row('plazo'), findsNothing);
    await show(tester, 'Preguntas');
    expect(ask('abrir'), findsOneWidget);
    expect(row('caro'), findsNothing);
    await show(tester, 'Todo');
    expect(row('caro'), findsOneWidget);
  });

  // «el tema de los botones está super desordenado» (dueño, 2026-12-16).
  testWidgets('un solo botón a la derecha, del mismo ancho y en línea',
      (tester) async {
    await pump(tester);
    final buttons = find.byType(AIRowButton);
    expect(buttons, findsNWidgets(3),
        reason: 'dos por confirmar y la pregunta');
    final edges = {
      for (final element in buttons.evaluate())
        tester.getRect(find.byWidget(element.widget)).right,
    };
    final widths = {
      for (final element in buttons.evaluate())
        tester.getSize(find.byWidget(element.widget)).width,
    };
    expect(edges, hasLength(1));
    expect(widths, {AIRowButton.columnWidth});
  });

  testWidgets('«Así es» la confirma y la fila queda en su lugar',
      (tester) async {
    await pump(tester);
    final before = tester.getTopLeft(row('reclamo'));
    await tester.tap(confirm('caro'));
    await tester.pumpAndSettle();
    expect(service.commands, ['confirm caro']);
    expect(confirm('caro'), findsNothing);
    expect(find.text('Confirmado · diciembre de 2026'), findsOneWidget);
    expect(
        find.text('5 reglas · 1 por confirmar · 1 pregunta'), findsOneWidget);
    expect(tester.getTopLeft(row('reclamo')), before);

    service.error = StateError('sin red');
    await tester.tap(confirm('cadena'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(confirm('cadena'), findsOneWidget);
  });

  testWidgets('se busca en la base y responde en su orden', (tester) async {
    await pump(tester);
    service.queries.clear();
    await type(tester, 'bici');
    expect(service.queries, ['bici']);
    expect(row('plazo'), findsOneWidget);
    expect(row('reclamo'), findsOneWidget);
    expect(row('caro'), findsNothing);
    expect(
        find.text('Clientes · Al día · 80 trabajos de los últimos seis meses'),
        findsOneWidget,
        reason: 'mezcladas, cada una dice su tema');

    await type(tester, 'dragón');
    expect(find.text('Nada sobre «dragón»'), findsOneWidget);

    service.loadError = StateError('sin red');
    await type(tester, 'abono');
    expect(find.text('No se pudo buscar'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo buscar'), findsNothing);
    expect(row('abono'), findsOneWidget);

    service.queries.clear();
    await type(tester, '');
    expect(service.queries, isEmpty, reason: 'el manual ya está');
    expect(row('caro'), findsOneWidget);
  });

  testWidgets('una búsqueda anterior que llega tarde no tapa la última',
      (tester) async {
    await pump(tester);
    final slow = Completer<void>();
    service.holdLoad = slow;
    await tester.enterText(search, 'reclamo');
    await tester.pump(ShopManualController.typingPause);
    service.holdLoad = null;
    await type(tester, 'abono');
    expect(row('abono'), findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(row('abono'), findsOneWidget);
    expect(row('reclamo'), findsNothing);
  });

  testWidgets('tocar una la abre para corregirla', (tester) async {
    await pump(tester);
    await open(tester, row('reclamo'));
    expect(find.text('Corregir'), findsOneWidget);
    expect(tester.widget<TextField>(field('Título')).controller!.text,
        'Un reclamo: qué hacer primero');
    await tester.enterText(field('Cómo se hace'), 'Escuchar primero.');
    await tester.pump();
    service.error = StateError('sin red');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('Escuchar primero.'), findsOneWidget);
    service.error = null;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.commands, ['save reclamo: Escuchar primero.']);
    expect(service.keys.toSet(), hasLength(1));
    expect(save, findsNothing);
    expect(find.text('Escuchar primero.'), findsOneWidget);
    expect(
        find.text('5 reglas · 2 por confirmar · 1 pregunta'), findsOneWidget);
  });

  testWidgets('por confirmar y sin tocar el texto, es «Así es»',
      (tester) async {
    await pump(tester);
    await open(tester, row('cadena'));
    expect(save, findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-manual-as-is')));
    await tester.pumpAndSettle();
    expect(service.commands, ['confirm cadena']);
  });

  testWidgets('una cifra al día avisa que corregirla la deja fija',
      (tester) async {
    await pump(tester);
    await open(tester, row('plazo'));
    expect(find.textContaining('al corregirla queda fija'), findsOneWidget);
  });

  testWidgets('cerrar con algo escrito pregunta antes', (tester) async {
    await pump(tester);
    await open(tester, row('reclamo'));
    expect(UnsavedWork.any, isFalse);
    await tester.enterText(field('Cómo se hace'), 'Escuchar primero.');
    await tester.pump();
    expect(UnsavedWork.any, isTrue,
        reason: 'la app no se actualiza sola encima de lo escrito');
    // Tocar afuera.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('¿Descartar lo escrito?'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(find.text('Escuchar primero.'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-manual-discard')));
    await tester.pumpAndSettle();
    expect(field('Título'), findsNothing);
    expect(service.commands, isEmpty);
  });

  testWidgets('quitar una se puede deshacer', (tester) async {
    await pump(tester);
    await open(tester, row('reclamo'));
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(row('reclamo'), findsNothing);
    expect(find.text('Fuera del manual'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands, ['retire reclamo', 'restore reclamo']);
    expect(row('reclamo'), findsOneWidget);
  });

  testWidgets('agregar una regla en el tema que se está mirando',
      (tester) async {
    await pump(tester);
    await show(tester, 'Precios');
    await tester.tap(find.byKey(const ValueKey('shop-manual-add')));
    await tester.pumpAndSettle();
    expect(find.text('Agregar al manual'), findsOneWidget);
    await tester.enterText(field('Título'), 'Descuento a un club');
    await tester.enterText(field('Cómo se hace'), 'Se conversa con el dueño.');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.commands, ['save nueva: Se conversa con el dueño.']);
    expect(row('nueva-2'), findsOneWidget);
    expect(
        find.text('6 reglas · 2 por confirmar · 1 pregunta'), findsOneWidget);
  });

  testWidgets('una pregunta se contesta o se descarta', (tester) async {
    await pump(tester);
    await tester.ensureVisible(ask('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contestar'));
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(ask('abrir'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(ask('abrir'), findsOneWidget);
    await tester.tap(find.text('Contestar'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Respuesta'), 'Primero la cortina.');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.commands,
        ['drop abrir', 'reopen abrir', 'answer abrir: Primero la cortina.']);
    expect(ask('abrir'), findsNothing);
  });

  group('contestar hablando', () {
    final voice = find.byKey(const ValueKey('shop-manual-voice'));
    late List<FakeVoiceRecorder> recorders;
    late FakeSpokenTextService writer;

    setUp(() => (:recorders, service: writer) = installFakeVoice(
        'Primero se sube la cortina. Después se prenden las luces. '
        'Al final se saca el letrero a la vereda.'));

    Future<void> answer(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        ask('abrir'),
        240,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('shop-manual-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Contestar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contestar'));
      await tester.pumpAndSettle();
    }

    Future<void> speak(WidgetTester tester) async {
      await tester.tap(voice);
      await tester.pump();
      recorders.last.runs(const Duration(seconds: 21));
      await tester.pump();
    }

    String written(WidgetTester tester) =>
        tester.widget<TextField>(field('Respuesta')).controller!.text;

    testWidgets('se dice, se revisa y se guarda', (tester) async {
      await pump(tester, arrange: (service) => service.canSpeak = true);
      await answer(tester);
      await speak(tester);
      expect(find.text('Grabando'), findsOneWidget);
      expect(find.text('0:21'), findsOneWidget);
      expect(tester.widget<VbButton>(save).onPressed, isNull,
          reason: 'primero se termina de hablar');
      await tester.tap(voice);
      await tester.pumpAndSettle();
      expect(
          written(tester),
          'Primero se sube la cortina.\nDespués se prenden las luces.\n'
          'Al final se saca el letrero a la vereda.');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(service.commands.single, startsWith('answer abrir: Primero'));
      expect(ask('abrir'), findsNothing);
      expect(SpokenDraft.isUnfinished(shopManualDraftKey('abrir')), isFalse);
    });

    testWidgets('cerrar no la bota, y la fila lo dice', (tester) async {
      await pump(tester, arrange: (service) => service.canSpeak = true);
      expect(find.text('Sin contestar'), findsOneWidget);
      await answer(tester);
      await speak(tester);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar lo escrito?'), findsNothing);
      expect(find.text('Sin contestar'), findsNothing);
      expect(find.text('Sin guardar'), findsOneWidget);
      await answer(tester);
      expect(written(tester), startsWith('Primero se sube'));

      await tester.enterText(field('Respuesta'), '');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Sin contestar'), findsOneWidget);
    });

    testWidgets('si no se pudo escribir, se reintenta', (tester) async {
      writer.error = StateError('sin red');
      await pump(tester, arrange: (service) => service.canSpeak = true);
      await answer(tester);
      await speak(tester);
      await tester.tap(voice);
      await tester.pumpAndSettle();
      expect(find.text('No se pudo escribir'), findsOneWidget);
      writer.error = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(recorders.single.starts, 1);
      expect(written(tester), startsWith('Primero se sube'));
    });

    testWidgets('más de lo que cabe lo dice y no se guarda', (tester) async {
      writer.says = 'a' * (ShopManual.longest + 12);
      await pump(tester, arrange: (service) => service.canSpeak = true);
      await answer(tester);
      await speak(tester);
      await tester.tap(voice);
      await tester.pumpAndSettle();
      expect(find.text('Muy largo: sobran 12 letras'), findsOneWidget);
      expect(tester.widget<VbButton>(save).onPressed, isNull);
    });

    testWidgets('apagado, sólo se escribe', (tester) async {
      await pump(tester);
      await answer(tester);
      expect(voice, findsNothing);
    });

    for (final (name, size) in [
      ('telefono', const Size(384, 832)),
      ('computador', const Size(1280, 900)),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('captura $name ${brightness.name}', (tester) async {
          final tag = brightness == Brightness.dark ? '$name-oscuro' : name;
          await pump(tester,
              size: size,
              brightness: brightness,
              arrange: (service) => service.canSpeak = true);
          await answer(tester);
          await captureFrame('manual-voz-1-pregunta-$tag');
          await speak(tester);
          await captureFrame('manual-voz-2-grabando-$tag');
          await tester.tap(voice);
          await tester.pumpAndSettle();
          await captureFrame('manual-voz-3-escrito-$tag');
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('lo que se decide en «Hoy» se ve aquí', (tester) async {
    await pump(tester);
    expect(confirm('caro'), findsOneWidget);
    await service.confirm('caro');
    await tester.pumpAndSettle();
    expect(confirm('caro'), findsNothing);
  });

  testWidgets('la primera lectura que falla se puede repetir', (tester) async {
    await pump(tester,
        arrange: (service) => service.loadError = StateError('sin red'));
    expect(find.text('No cargó'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(row('caro'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('en el teléfono, con letra grande, en $brightness',
        (tester) async {
      await pump(
        tester,
        size: const Size(390, 900),
        textScale: 1.3,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(confirm('caro')).height, greaterThanOrEqualTo(48));
      // El botón va debajo del texto, no a un lado.
      expect(tester.getTopLeft(confirm('caro')).dy,
          greaterThan(tester.getTopLeft(find.text('Le pareció caro')).dy + 60));
      await open(tester, row('caro'));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(field('Título')).width, greaterThan(300));
    });
  }
}
