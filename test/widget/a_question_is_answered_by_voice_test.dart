import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/services/spoken_draft.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/fake_voice_recorder.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// La pregunta del manual en «Hoy» dice cuál es y se contesta hablando, en la
/// barra real (20261231600000). Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeShopManualService manual;
  late FakeAgentTodayService service;
  late AgentTodayBar bar;
  late List<FakeVoiceRecorder> recorders;
  late FakeSpokenTextService voice;

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    manual = FakeShopManualService(entries: [], questions: [
      {
        'id': 'regalo',
        'area': 'caja',
        'title': 'Envolver un regalo',
        'question': '¿Cómo se envuelve un regalo, paso por paso?',
        'context': 'Para quien lo haga solo la primera vez.',
      },
      {
        'id': 'planta',
        'area': 'local',
        'title': 'Regar la planta',
        'question': '¿Cada cuánto se riega la planta de la entrada?',
      },
    ])
      ..canSpeak = true;
    service = FakeAgentTodayService(manual: manual)..isOwner = false;
    bar = AgentTodayBar(service, manual: manual);
    (:recorders, service: voice) = installFakeVoice(
        'Primero se elige el papel. Después se dobla por la mitad. '
        'Al final va la cinta y el adhesivo del taller.');
  });
  tearDown(SpokenDraft.reset);

  final line = find.byKey(const ValueKey('agent-today-manual'));
  final field = find.byKey(const ValueKey('agent-today-manual-text'));
  final spoken = find.byKey(const ValueKey('agent-today-manual-bar'));
  Finder button(String name) =>
      find.byKey(ValueKey('agent-today-manual-$name'));
  Finder says(String text) => find.descendant(
      of: line, matching: find.textContaining(text, findRichText: true));

  testWidgets('la línea dice cuál es, y abrirla queda anotado', (tester) async {
    await bar.pump(tester);
    expect(says('Envolver un regalo'), findsOneWidget);
    expect(says('Falta en el manual'), findsOneWidget);
    expect(
        find.textContaining('por contestar', findRichText: true), findsNothing);
    await bar.tap(tester, line);
    expect(find.text('¿Cómo se envuelve un regalo, paso por paso?'),
        findsOneWidget);
    expect(service.marks, ['opened questions:2026-12-16']);
  });

  testWidgets('se habla, se revisa y se guarda', (tester) async {
    await bar.pump(tester);
    await bar.tap(tester, line);
    expect(button('save'), findsNothing, reason: 'un solo botón principal');
    await bar.tap(tester, button('speak'));
    expect(find.text('Grabando'), findsOneWidget);
    expect(find.text('Otra'), findsNothing);
    recorders.single.runs(const Duration(seconds: 34));
    await tester.pump();
    expect(find.text('0:34'), findsOneWidget);

    voice.writing = Completer();
    await tester.tap(button('spoken'));
    await tester.pump();
    expect(find.text('Escribiendo'), findsOneWidget);
    voice.writing!.complete();
    await tester.pumpAndSettle();
    expect(spoken, findsNothing);
    expect(
        tester.widget<TextField>(field).controller!.text,
        'Primero se elige el papel.\nDespués se dobla por la mitad.\n'
        'Al final va la cinta y el adhesivo del taller.');

    await bar.tap(tester, button('save'));
    expect(manual.commands.single, startsWith('answer regalo: Primero'));
    expect(says('Regar la planta'), findsOneWidget, reason: 'pasa a la otra');
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('también se escribe, y se puede seguir hablando', (tester) async {
    await bar.pump(tester);
    await bar.tap(tester, line);
    await tester.enterText(field, 'Con papel.');
    await tester.pump();
    expect(button('save'), findsOneWidget);
    expect(find.text('Hablar'), findsNothing);
    voice.says = 'Y con cinta.';
    await bar.tap(tester, find.byTooltip('Seguir hablando'));
    expect(find.text('Con papel.'), findsOneWidget, reason: 'sigue a la vista');
    await bar.tap(tester, button('spoken'));
    expect(tester.widget<TextField>(field).controller!.text,
        'Con papel.\nY con cinta.');
  });

  testWidgets('si falla se reintenta sin decirlo de nuevo', (tester) async {
    voice.error = StateError('sin red');
    await bar.pump(tester);
    await bar.tap(tester, line);
    await bar.tap(tester, button('speak'));
    await bar.tap(tester, button('spoken'));
    expect(find.text('No se pudo escribir'), findsOneWidget);
    voice.error = null;
    await bar.tap(tester, button('retry'));
    expect(recorders.single.starts, 1);
    expect(button('save'), findsOneWidget);

    // Descartar una nueva deja lo escrito.
    await bar.tap(tester, find.byTooltip('Seguir hablando'));
    await bar.tap(tester, find.text('Descartar'));
    expect(tester.widget<TextField>(field).controller!.text,
        startsWith('Primero se elige'));
  });

  testWidgets('sin micrófono lo dice y deja escribir', (tester) async {
    await bar.pump(tester);
    await bar.tap(tester, line);
    recorders.single.refuses = 'Sin permiso para usar el micrófono.';
    await bar.tap(tester, button('speak'));
    expect(find.text('Sin permiso para usar el micrófono.'), findsOneWidget);
    await tester.enterText(field, 'Con papel.');
    await tester.pump();
    await bar.tap(tester, button('save'));
    expect(manual.commands.single, 'answer regalo: Con papel.');
  });

  testWidgets('cambiar de panel mientras se habla no la pierde',
      (tester) async {
    await bar.pump(tester);
    await bar.tap(tester, line);
    await bar.tap(tester, button('speak'));
    // Se cierra la barra, y mientras tanto ya toca otra pregunta.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    manual.questions = [manual.questions.last];
    bar = AgentTodayBar(service, manual: manual);
    await bar.pump(tester);
    expect(says('Envolver un regalo'), findsOneWidget);
    expect(says('Sin guardar'), findsOneWidget);
    await bar.tap(tester, line);
    expect(tester.widget<TextField>(field).controller!.text,
        startsWith('Primero se elige'));
  });

  testWidgets('apagado, se escribe como siempre', (tester) async {
    manual.canSpeak = false;
    await bar.pump(tester);
    await bar.tap(tester, line);
    expect(find.text('Hablar'), findsNothing);
    expect(tester.widget<FilledButton>(button('save')).onPressed, isNull);
    await tester.enterText(field, 'Con papel.');
    await tester.pump();
    expect(find.byTooltip('Seguir hablando'), findsNothing);
    expect(tester.widget<FilledButton>(button('save')).onPressed, isNotNull);
  });

  testWidgets('en un teléfono con letra grande nada se corta', (tester) async {
    voice.error = StateError('sin red');
    await bar.pump(tester, size: const Size(360, 780), textScale: 1.3);
    await tester.scrollUntilVisible(line, 200,
        scrollable: find
            .descendant(
                of: find.byKey(const PageStorageKey('agent-today')),
                matching: find.byType(Scrollable))
            .first);
    expect(tester.getSize(line).height, greaterThanOrEqualTo(48));
    await bar.tap(tester, line);
    expect(tester.getSize(button('speak')).height, greaterThanOrEqualTo(48));
    await bar.tap(tester, button('speak'));
    expect(tester.takeException(), isNull);
    await bar.tap(tester, button('spoken'));
    expect(tester.takeException(), isNull);
    voice.error = null;
    await bar.tap(tester, button('retry'));
    expect(tester.getSize(find.byTooltip('Seguir hablando')).height,
        greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size) in [
    ('telefono', const Size(384, 832)),
    ('computador', const Size(1280, 940)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('captura $name ${brightness.name}', (tester) async {
        final tag = brightness == Brightness.dark ? '$name-oscuro' : name;
        await bar.pump(tester, size: size, brightness: brightness);
        await tester.ensureVisible(line);
        await tester.pumpAndSettle();
        await captureFrame('hablar-0-cerrada-$tag');
        await bar.tap(tester, line);
        await tester.ensureVisible(button('speak'));
        await tester.pumpAndSettle();
        await captureFrame('hablar-1-pregunta-$tag');
        await bar.tap(tester, button('speak'));
        recorders.single.runs(const Duration(seconds: 34));
        await tester.pump();
        await captureFrame('hablar-2-grabando-$tag');
        await bar.tap(tester, button('spoken'));
        await tester.ensureVisible(button('save'));
        await tester.pumpAndSettle();
        await captureFrame('hablar-3-escrito-$tag');
      });
    }
  }
}
