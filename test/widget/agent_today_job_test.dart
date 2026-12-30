import 'dart:async';
import 'dart:ui' show instantiateImageCodec;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_job_glance_gateway.dart';
import '../support/fake_job_moves.dart';
import '../support/frame_capture.dart';
import '../support/job_phase_fixtures.dart';
import '../support/real_fonts.dart';
import '../support/today_jobs_fixture.dart';

const _photo = 'https://fotos.invalid/bici.jpg';

/// La foto de una bici no baja de internet en una prueba, y la captura espera
/// para siempre una que no termina de cargar: se deja ya cargada.
Future<void> _keepPhoto(WidgetTester tester) => tester.runAsync(() async {
      final data = await rootBundle.load('assets/images/bike_profile_mtb.webp');
      final codec = await instantiateImageCodec(data.buffer.asUint8List());
      final image = (await codec.getNextFrame()).image;
      final key = await const ResizeImage(CachedNetworkImageProvider(_photo),
              width: 102)
          .obtainKey(ImageConfiguration.empty);
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
            SynchronousFuture(ImageInfo(image: image))),
      );
    });

/// La ficha de un trabajo en «Hoy»: qué se manda antes de mandarlo, qué hay que
/// hacerle a la bici y con qué encargo llegó (2026-12-29: mostraba el monto en
/// grande y nada más). Y tocar una fila sin nada más que decir hace lo de su
/// botón.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeJobGlanceGateway jobs;
  late AgentTodayBar bar;

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(items: todayJobRows());
    jobs = FakeJobGlanceGateway(todayJobGlances(photo: _photo))
      ..words = {
        'conv-q1': JobLastWord(
          text: '¿Me pueden decir cuánto saldría antes del viernes?',
          at: DateTime.parse(todayAt(-1, 17, 12)),
        ),
        // De hace meses: no es de esta visita.
        'conv-p1': JobLastWord(
          text: 'Gracias, quedó perfecta',
          at: DateTime.parse(todayAt(-90, 12)),
        ),
      }
      ..stocks = {
        'w2': {
          'l2': const JobLineStock(
            itemId: 'l2',
            quantity: 1,
            onHand: 0,
            otherJobsQuantity: 0,
            otherJobNumbers: [],
            onlineReserved: 0,
            available: 0,
          ),
        },
      };
    final before = JobGlanceService.shared;
    JobGlanceService.shared = JobGlanceService(gateway: jobs);
    addTearDown(() => JobGlanceService.shared = before);
    bar = AgentTodayBar(service);
  });

  const quote = 'Presupuesto para Josefa';
  const start = 'Marta · Marca Dos Lago';
  const finish = 'Pablo · Marca Tres Beta';
  const diagnose = 'Rosa · Marca Cuatro Norte';
  const pickup = 'Tomás · Marca Cinco Cerro';

  final sheet = find.byType(AgentTodaySheetView);
  Finder inSheet(String text) =>
      find.descendant(of: sheet, matching: find.text(text));
  Finder inHeader(String text) => find.descendant(
      of: find.byType(AgentTodaySheetTitle), matching: find.text(text));

  Future<Finder> reach(WidgetTester tester, String title) async {
    final row = find.text(title).first;
    await tester.scrollUntilVisible(row, 160,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    return row;
  }

  Future<void> open(WidgetTester tester, String title) async =>
      bar.tap(tester, await reach(tester, title));

  Future<void> close(WidgetTester tester) async {
    bar.toolbar.closeAssistantPage();
    await tester.pumpAndSettle();
  }

  /// De arriba abajo, cada texto queda bajo el anterior.
  void inOrder(WidgetTester tester, List<String> texts) {
    double? last;
    for (final text in texts) {
      final y = tester.getTopLeft(inSheet(text).first).dy;
      expect(last == null || y > last, isTrue, reason: text);
      last = y;
    }
  }

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('las fichas de trabajo: $screen, ${brightness.name}',
          (tester) async {
        await _keepPhoto(tester);
        await bar.pump(tester, size: size, brightness: brightness);
        for (final (name, title) in [
          ('presupuesto', quote),
          ('comenzar', start),
          ('terminar', finish),
          ('diagnosticar', diagnose),
          ('retiro', pickup),
        ]) {
          await open(tester, title);
          expect(sheet, findsOneWidget, reason: title);
          expect(tester.takeException(), isNull, reason: title);
          await captureFrame('trabajo-$name-$screen-${brightness.name}');
          await close(tester);
        }
      });
    }
  }

  testWidgets('con letra grande cabe todo', (tester) async {
    await _keepPhoto(tester);
    await bar.pump(tester, size: AgentTodayBar.phone, textScale: 1.6);
    for (final title in [quote, finish, pickup]) {
      await open(tester, title);
      expect(tester.takeException(), isNull, reason: title);
      await close(tester);
    }
  });

  testWidgets('antes de mandar un presupuesto se ve qué lleva', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    // Un presupuesto que salió no vuelve: el botón de la lista no lo manda.
    await reach(tester, quote);
    await bar.tap(tester, AgentTodayBar.run('job:q1:job_quote'));
    expect(sheet, findsOneWidget);
    expect(service.marks, isEmpty);

    expect(inHeader('Presupuesto para'), findsOneWidget);
    expect(inHeader('Josefa Miranda'), findsOneWidget);
    expect(inSheet('Marca Uno Sierra'), findsOneWidget);
    expect(inSheet('Verde y gris'), findsOneWidget);
    // Con las palabras de su fila, y una sola vez.
    expect(inSheet('Llegó ayer'), findsOneWidget);
    // Cada cosa con su precio, y la indicación que alguien le escribió.
    expect(inSheet('Enrayado + centrado ×2'), findsOneWidget);
    expect(inSheet(r'$36.000'), findsOneWidget);
    expect(inSheet('Rayos nuevos por precaucion'), findsOneWidget);
    expect(inSheet('Cadena 1/2 X 3/32 114 E 8 vel en Bolsa'), findsOneWidget);
    // Lo que se contestó al configurar el servicio es para quien repara.
    expect(inSheet('Tamaño de rueda: 24"'), findsNothing);
    expect(find.text('Enviar por WhatsApp'), findsOneWidget);

    await tester.scrollUntilVisible(inSheet('Trabajo PG-00201'), 200,
        scrollable:
            find.descendant(of: sheet, matching: find.byType(Scrollable)));
    inOrder(tester, [
      'Total',
      'Pidió',
      'Revisión general antes de un viaje',
      '«¿Me pueden decir cuánto saldría antes del viernes?»',
      'Josefa · ayer 17:12',
      'Trabajo PG-00201',
    ]);
    expect(inSheet(r'$116.000'), findsOneWidget);
    await bar.tap(tester, find.byKey(const ValueKey('agent-today-job-chat')));
    expect(bar.toolbar.chats, ['conv-q1']);
  });

  // El taller dio por lista la bici y después el cliente aceptó otra cosa: la
  // fila pregunta y la ficha muestra los dos mensajes.
  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'escribió después de que la dieran por lista: $screen, '
          '${brightness.name}', (tester) async {
        final rows = todayJobRows();
        final row =
            rows.firstWhere((row) => row['key'] == 'job:w1:job_workshop')
              ..['key'] = 'ask:a1'
              ..['group'] = 'first'
              ..['said'] = {
                'step': 'finish',
                'text': 'Está listo el cambio de eje',
                'by': 'Pedro',
                'at': todayAt(0, 0, 2),
                'from_customer': false,
                'ask_id': 'a1',
                'after': {
                  'text': 'Ya, háganle los frenos también',
                  'at': todayAt(0, 0, 9),
                  'from_customer': true,
                },
              }
              ..['ask'] = {
                'id': 'a1',
                'type': 'estado',
                'title': 'Marcar terminada la de Marta',
                'quote': 'Está listo el cambio de eje',
                'messages': [
                  {
                    'text': 'Está listo el cambio de eje',
                    'by': 'Pedro',
                    'at': todayAt(0, 0, 2),
                    'from_customer': false,
                  },
                  {
                    'text': 'Ya, háganle los frenos también',
                    'at': todayAt(0, 0, 9),
                    'from_customer': true,
                  },
                ],
              };
        service.items = [row, ...rows.where((other) => !identical(other, row))];
        await bar.pump(tester, size: size, brightness: brightness);
        await captureFrame('escribio-despues-lista-$screen-${brightness.name}');
        await open(tester, '$start, ¿está lista?');
        expect(inHeader('Por confirmar'), findsOneWidget);
        inOrder(tester, [
          'Está listo el cambio de eje',
          'Marta · hoy 0:09',
          'Ya, háganle los frenos también',
        ]);
        expect(find.text('Terminar'), findsWidgets);
        expect(tester.takeException(), isNull);
        await captureFrame('escribio-despues-ficha-$screen-${brightness.name}');
      });
    }
  }

  testWidgets('para quien repara, lo primero es qué hacer', (tester) async {
    await bar.pump(tester);
    await open(tester, finish);
    expect(inHeader('Por terminar'), findsOneWidget);
    inOrder(tester, [
      'Marca Tres Beta',
      'Qué hacer',
      'Enrayado + centrado',
      'Mecánica media',
      '+Limpieza de cassette, +regulación de frenos',
      'Repuestos',
      'Maza Trasera Disco 32H 8V con Cierre',
      'El diagnóstico pide, y no está',
      'Pidió',
      'Cotizar sillín 240mm',
      'Nota del taller',
      'Trabajo PG-00192',
    ]);
    // Una vez: desde cuándo está en curso ya dice que está aquí.
    expect(find.textContaining('aquí'), findsNothing);
    // Lo que falta se dice; lo que hay, no.
    expect(inSheet('Sin stock'), findsOneWidget);
    // La plata, en su línea.
    expect(find.textContaining(r'$'), findsOneWidget);
    expect(inSheet(r'$105.000'), findsOneWidget);

    // Lo que se contestó al configurarlo se abre ahí mismo.
    expect(inSheet('Cantidad de perforaciones: 32H'), findsNothing);
    await bar.tap(tester, inSheet('Enrayado + centrado'));
    expect(inSheet('Cantidad de perforaciones: 32H'), findsOneWidget);
    await bar.tap(tester, inSheet('Enrayado + centrado'));
    expect(inSheet('Cantidad de perforaciones: 32H'), findsNothing);
  });

  testWidgets('desde cuándo está aquí se dice una vez', (tester) async {
    await bar.pump(tester);
    await open(tester, start);
    expect(inSheet('Para el ${_weekday(2)} · en la cola desde ayer'),
        findsOneWidget);
    expect(find.textContaining('aquí'), findsNothing);
    await close(tester);
    await open(tester, diagnose);
    expect(inSheet('Llegó hoy'), findsOneWidget);
    expect(find.textContaining('aquí'), findsNothing);
  });

  testWidgets('sin una sola línea, el encargo es el trabajo', (tester) async {
    await bar.pump(tester);
    await open(tester, diagnose);
    expect(inSheet('Suena al pedalear en subida.'), findsOneWidget);
    expect(inSheet('Qué hacer'), findsNothing);
    // «El diagnóstico pide» sería repetirlo.
    expect(find.byKey(const ValueKey('agent-today-pending')), findsNothing);
  });

  testWidgets('al entregarla: qué se le hizo y cuánto debe', (tester) async {
    await bar.pump(tester);
    await open(tester, pickup);
    inOrder(tester, [
      'Ok, mañana paso por ella. Gracias',
      'Qué se le hizo',
      'Recarga de sellante ×2',
      'Descuento',
      'Total',
      'Su chat',
    ]);
    expect(inSheet(r'−$3.000'), findsOneWidget);
    expect(find.text(r'Cobrar $39.000'), findsOneWidget);
    expect(inSheet('Pidió'), findsNothing);
    // Lo que escribió hace meses no es de esta visita.
    expect(find.textContaining('quedó perfecta'), findsNothing);
  });

  testWidgets('pasar al siguiente trabajo no espera', (tester) async {
    await bar.pump(tester);
    await open(tester, start);
    // Todos los del recorrido, en la misma consulta.
    expect(jobs.asked.single.first, 'w1');
    expect(jobs.asked.single, unorderedEquals(['q1', 'p1', 'w1', 'w2', 'd1']));
    jobs.hold = Completer<void>();
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Siguiente')));
    expect(inHeader('Pablo Lagos'), findsOneWidget);
    expect(inSheet('Mecánica media'), findsOneWidget);
    // Se pone al día atrás, y sólo ése.
    expect(jobs.asked.last, ['w2']);
  });

  testWidgets('mientras llega, y si no llega, está lo que la lista sabía',
      (tester) async {
    jobs
      ..hold = Completer<void>()
      ..error = StateError('sin red');
    await bar.pump(tester);
    final row = await reach(tester, finish);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(inSheet('Marca Tres Beta'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(inSheet('El diagnóstico pide, y no está'), findsOneWidget);

    jobs.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(inSheet('No cargó el trabajo'), findsOneWidget);
    expect(find.text('Terminar'), findsWidgets);

    jobs.error = null;
    await bar.tap(tester, find.byKey(const ValueKey('agent-today-job-retry')));
    expect(inSheet('Mecánica media'), findsOneWidget);
  });

  testWidgets('la ficha dice en qué quedó el paso, y ahí mismo se deshace',
      (tester) async {
    final moves = FakeJobMoves();
    addTearDown(moves.dispose);
    final statuses = FakeJobStatuses();
    addTearDown(statuses.dispose);
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<BikeshopService>.value(value: moves),
      ChangeNotifierProvider<JobStatusService>.value(value: statuses),
    ]);
    JobNextStepService.shared.debugApply(jobPhaseRead([
      jobPhasePlanJson(
        jobId: 'w1',
        code: 'COMENZAR',
        stage: 'taller',
        steps: ['start'],
        total: 22000,
      ),
    ]));
    addTearDown(JobNextStepService.shared.clear);
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, start);

    moves.fails = true;
    await bar.tap(tester, AgentTodayBar.action);
    // Lo que no se pudo se dice sobre el botón que lo reintenta.
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(tester.getCenter(find.byIcon(Icons.error_outline)).dy,
        lessThan(tester.getTopLeft(AgentTodayBar.action).dy));

    moves.fails = false;
    await bar.tap(tester, AgentTodayBar.action);
    final receipt = find.byKey(const ValueKey('agent-today-sheet-receipt'));
    expect(find.descendant(of: receipt, matching: find.text('En Curso')),
        findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // Quien acaba de empezarla sigue leyendo qué hacer.
    expect(inSheet('Centrado de rueda (c/u)'), findsOneWidget);
    expect(find.text('Siguiente: $finish'), findsOneWidget);
    await captureFrame('trabajo-paso-hecho-telefono-light');
    expect(service.marks, contains('acted job:w1:job_workshop'));

    await bar.tap(tester, find.byKey(const ValueKey('agent-today-sheet-undo')));
    expect(moves.log.where((line) => line != 'lee'),
        ['pasa a s-cur', 'pasa a s-antes']);
    expect(receipt, findsNothing);
    expect(AgentTodayBar.action, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sin nada más que decir, tocar la fila hace lo de su botón',
      (tester) async {
    await bar.pump(tester);
    await open(tester, 'Contar la caja');
    expect(sheet, findsNothing);
    expect(bar.workspaces.opened, ['/accounting/cash/count']);
    expect(service.marks, ['acted cash:hoy']);
  });

  testWidgets('lo de a veces, apretándola largo o con el botón derecho',
      (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await tester.longPress(await reach(tester, 'Contar la caja'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(find.text('Después'), findsOneWidget);
    expect(find.text('No corresponde'), findsOneWidget);
    expect(bar.workspaces.opened, isEmpty);
    await close(tester);

    await tester.tap(await reach(tester, start), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(inHeader('Marta Díaz'), findsOneWidget);
    expect(find.text('Después'), findsOneWidget);
  });
}

String _weekday(int days) {
  final day = shopTime(DateTime.parse(todayAt(days, 0)));
  return const [
    'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo', //
  ][DateTime.utc(day.year, day.month, day.day).weekday - 1];
}
