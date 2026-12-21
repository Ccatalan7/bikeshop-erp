import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/models/workshop_operation_metrics.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_cell.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_track.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/job_phase_fixtures.dart';

// «Etapa» en la tabla, el formulario, el chat y el teléfono (lienzo «Fases
// del trabajo»): se abre al pasar el mouse, se fija al apretarla y cada paso
// avisa qué se eligió.

JobPhaseBoard _board(Map<String, dynamic> json) {
  final read = jobPhaseRead([json]);
  return JobPhaseBoard.fromPlan(read.plans.values.single,
      targets: read.targets);
}

typedef _Tap = ({JobStepCode step, JobApprovalChannel? channel});

Future<void> _pump(
  WidgetTester tester,
  JobPhaseBoard board, {
  List<_Tap>? taps,
  Size size = const Size(1400, 900),
  Alignment alignment = Alignment.topLeft,
  Brightness brightness = Brightness.light,
  bool busy = false,
  double? cellWidth,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.pacific,
      brightness: brightness,
    ),
    home: Scaffold(
      body: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: SizedBox(
            width: cellWidth,
            child: JobPhaseCell(
              board: board,
              jobLabel: 'PG-00001',
              busy: busy,
              onAction: taps == null
                  ? null
                  : (action, channel, _) =>
                      taps.add((step: action.step, channel: channel)),
            ),
          ),
        ),
      ),
    ),
  ));
}

Finder _action(String code) => find.byKey(ValueKey('job-phase-action-$code'));
Finder _tab(JobPhase phase) =>
    find.byKey(ValueKey('job-phase-tab-${phase.name}'));

void main() {
  for (final touch in [false, true]) {
    testWidgets(
        'Saltado y PDF de una versión en ${touch ? 'teléfono' : 'escritorio'}',
        (tester) async {
      final taps = <_Tap>[];
      await _pump(
          tester,
          _board({
            ...inProgressJson(),
            'missing': [],
            'skipped': ['diagnose'],
            'documents': {
              'job_number': 'OT-01',
              'quotes': [
                {'id': 'a', 'version': 1, 'total': 149000}
              ],
            }
          }),
          taps: taps,
          size: touch ? const Size(412, 915) : const Size(1400, 900),
          brightness: touch ? Brightness.dark : Brightness.light);
      await tester.tap(find.byType(JobPhaseTrack));
      await tester.pumpAndSettle();
      expect(_action('finish'), findsOneWidget);
      await tester.tap(_tab(JobPhase.reception));
      await tester.pumpAndSettle();
      expect(find.textContaining('Saltado'), findsOneWidget);
      final pdf = find.byKey(const ValueKey('job-doc-quote-a'));
      expect(pdf, findsOneWidget);
      if (touch) expect(tester.getSize(pdf).height, greaterThanOrEqualTo(48));
      await tester.tap(pdf);
      await tester.pumpAndSettle();
      expect(taps, [(step: JobStepCode.document, channel: null)]);
      expect(_tab(JobPhase.reception), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('la línea dice la fase, cómo va y las horas', (tester) async {
    final handle = tester.ensureSemantics();
    final since = DateTime.utc(2026, 12, 15, 15);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: JobPhaseSummary(
          board: _board(queuedWithoutApprovalJson()),
          tramo: JobTramo(
            jobId: 'job-1',
            kind: WorkshopTramoKind.queue,
            owner: WorkshopTimeOwner.workshop,
            since: since,
            openHours: 0.6,
            source: WorkshopTimeSource.measured,
            asOf: since,
          ),
          now: since,
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Taller'), findsOneWidget);
    expect(find.textContaining('! Sin sí'), findsOneWidget);
    expect(find.text('Comenzar'), findsOneWidget);
    expect(find.text('En curso'), findsOneWidget);
    expect(find.text('Terminado'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(
          r'^Fase Taller, 2 de 3, En cola, .*h de taller abierto, falta la aprobación$')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets(
      'muestra en el riel segmentado sólo los tres pasos de la fase actual',
      (tester) async {
    await _pump(tester, _board(inProgressJson()), taps: []);
    expect(find.textContaining('Taller'), findsOneWidget);
    expect(find.textContaining('2/3'), findsOneWidget);
    expect(find.text('Comenzar'), findsOneWidget);
    expect(find.text('En curso'), findsOneWidget);
    expect(find.text('Terminado'), findsOneWidget);
    expect(find.text('Factura'), findsNothing);

    await _pump(tester, _board(waitingJson()), taps: []);
    expect(find.textContaining('Recepción'), findsOneWidget);
    expect(find.textContaining('Esperando cliente'), findsOneWidget);
    expect(find.text('Diagnóstico'), findsOneWidget);
    expect(find.text('Presupuesto'), findsOneWidget);
    expect(find.text('Aprobación'), findsOneWidget);

    await _pump(tester, _board(readyJson()), taps: []);
    expect(find.text('Entrega  3/3'), findsOneWidget);
    expect(find.text('Factura'), findsOneWidget);
    expect(find.text('Pago'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(JobPhaseTrack),
        matching: find.text('Entrega'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('cabe en un espacio angosto sin desbordarse', (tester) async {
    for (final width in [288.0, 200.0, 140.0, 90.0]) {
      await _pump(tester, _board(waitingJson()), taps: [], cellWidth: width);
      expect(tester.takeException(), isNull, reason: '$width');
      expect(tester.getSize(find.byType(JobPhaseTrack)).width,
          lessThanOrEqualTo(width));
    }
  });

  testWidgets('al pasar el mouse se abre, y al salir se cierra',
      (tester) async {
    await _pump(tester, _board(inProgressJson()), taps: []);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 700));
    addTearDown(mouse.removePointer);

    // Cruzarla sin detenerse no abre nada.
    await mouse.moveTo(tester.getCenter(find.byType(JobPhaseTrack)));
    await tester.pump(const Duration(milliseconds: 60));
    await mouse.moveTo(const Offset(900, 700));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsNothing);

    await mouse.moveTo(tester.getCenter(find.byType(JobPhaseTrack)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsOneWidget);
    expect(find.text('Falta repuesto'), findsOneWidget);

    // Del renglón al panel no se cierra.
    await mouse.moveTo(tester.getCenter(_action('finish')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_action('finish'), findsOneWidget);

    await mouse.moveTo(const Offset(1300, 850));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsNothing);
  });

  testWidgets('apretarla la deja abierta y cada fase muestra lo suyo',
      (tester) async {
    final taps = <_Tap>[];
    await _pump(tester, _board(inProgressJson()), taps: taps);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsOneWidget);

    await tester.tap(_tab(JobPhase.handover));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsNothing);
    expect(find.textContaining('FV-00001'), findsOneWidget);

    await tester.tap(_action('collect'));
    await tester.pumpAndSettle();
    expect(taps, [(step: JobStepCode.collect, channel: null)]);
    // Elegido un paso, el panel se cierra.
    expect(_tab(JobPhase.handover), findsNothing);
  });

  testWidgets('cobrar y entregar van por separado', (tester) async {
    final taps = <_Tap>[];
    await _pump(tester, _board(readyJson()), taps: taps);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(_action('collect'), findsOneWidget);
    await tester.tap(_action('deliver'));
    await tester.pumpAndSettle();
    expect(taps, [(step: JobStepCode.deliver, channel: null)]);
  });

  testWidgets('sin la aprobación se abre en recepción y un toque la registra',
      (tester) async {
    final taps = <_Tap>[];
    await _pump(tester, _board(queuedWithoutApprovalJson()), taps: taps);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(find.textContaining('Falta registrarla'), findsOneWidget);
    for (final way in jobPhaseApprovalChannels) {
      expect(find.byKey(ValueKey('job-phase-approve-${way.channel.code}')),
          findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('job-phase-approve-phone')));
    await tester.pumpAndSettle();
    expect(
        taps, [(step: JobStepCode.approve, channel: JobApprovalChannel.phone)]);
  });

  testWidgets('se cierra con un toque afuera y con Escape', (tester) async {
    await _pump(tester, _board(inProgressJson()), taps: []);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1200, 800));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsNothing);

    // Con el teclado: se llega, se abre, se elige y se vuelve.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_action('finish'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_action('finish'), findsNothing);
  });

  testWidgets('en la última fila se abre hacia arriba y entera',
      (tester) async {
    await _pump(
      tester,
      _board(queuedWithoutApprovalJson()),
      taps: [],
      size: const Size(1200, 640),
      alignment: Alignment.bottomRight,
    );
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final panel =
        tester.getRect(find.byKey(const ValueKey('job-phase-panel-PG-00001')));
    expect(panel.top, greaterThanOrEqualTo(0));
    expect(panel.bottom, lessThanOrEqualTo(640));
    expect(panel.right, lessThanOrEqualTo(1200));
    expect(panel.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(JobPhaseTrack)).top));
  });

  testWidgets('en el teléfono se abre desde abajo, con objetivos de 48',
      (tester) async {
    final taps = <_Tap>[];
    await _pump(
      tester,
      _board(queuedWithoutApprovalJson()),
      taps: taps,
      size: const Size(400, 840),
    );
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const ValueKey('job-phase-sheet-PG-00001')), findsOneWidget);
    expect(find.text('PG-00001'), findsOneWidget);
    final way = find.byKey(const ValueKey('job-phase-approve-in_person'));
    expect(tester.getSize(way).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(_tab(JobPhase.workshop)).height,
        greaterThanOrEqualTo(48));
    await tester.tap(_tab(JobPhase.workshop));
    await tester.pumpAndSettle();
    expect(tester.getSize(_action('start')).height, greaterThanOrEqualTo(48));
    await tester.tap(_action('start'));
    await tester.pumpAndSettle();
    expect(taps, [(step: JobStepCode.start, channel: null)]);
    expect(
        find.byKey(const ValueKey('job-phase-sheet-PG-00001')), findsNothing);
  });

  testWidgets('con un paso corriendo, o sin la lectura, sólo informa',
      (tester) async {
    final taps = <_Tap>[];
    await _pump(tester, _board(inProgressJson()), taps: taps, busy: true);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_action('finish'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await _pump(
      tester,
      JobPhaseBoard.fromStatus(
          stage: JobStage.workshop, statusCode: 'EN_CURSO'),
      taps: taps,
    );
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(find.byType(InkWell), findsNothing);
    expect(taps, isEmpty);
  });

  testWidgets('en oscuro no se rompe', (tester) async {
    await _pump(tester, _board(waitingJson()),
        taps: [], brightness: Brightness.dark);
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Esperando al cliente'), findsOneWidget);
  });

  testWidgets(
      'redimensionar a teléfono con el panel abierto no muta LayoutBuilder en layout',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 860);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.dark,
      ),
      home: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 600) {
              return ListView(
                children: [
                  LayoutBuilder(
                    builder: (_, __) => JobPhaseCell(
                      key: const ValueKey('mobile-cell'),
                      board: _board(inProgressJson()),
                      jobLabel: 'PG-00001',
                      onAction: (_, __, ___) {},
                    ),
                  ),
                ],
              );
            }
            return ListView(
              children: [
                JobPhaseCell(
                  key: const ValueKey('desktop-cell'),
                  board: _board(inProgressJson()),
                  jobLabel: 'PG-00001',
                  onAction: (_, __, ___) {},
                ),
              ],
            );
          },
        ),
      ),
    ));

    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    expect(_action('finish'), findsOneWidget);

    tester.view.physicalSize = const Size(430, 860);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_action('finish'), findsNothing);
  });

  testWidgets(
      'nunca quedan dos paneles flotando a la vez y Escape cierra aunque se abra con mouse',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 860);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              JobPhaseCell(
                key: const ValueKey('row-1'),
                board: _board(queuedWithoutApprovalJson()),
                jobLabel: 'PG-00001',
                onAction: (_, __, ___) {},
              ),
              const SizedBox(height: 340),
              JobPhaseCell(
                key: const ValueKey('row-2'),
                board: _board(inProgressJson()),
                jobLabel: 'PG-00002',
                onAction: (_, __, ___) {},
              ),
            ],
          ),
        ),
      ),
    ));

    // Fila 1 queda fijada con un clic.
    await tester.tap(find.byKey(const ValueKey('row-1')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('job-phase-panel-PG-00001')), findsOneWidget);

    // Pasar el mouse a la fila 2 cierra el de la fila 1 antes de abrir el suyo.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 700));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('row-2'))));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('job-phase-panel-PG-00001')), findsNothing);
    expect(
        find.byKey(const ValueKey('job-phase-panel-PG-00002')), findsOneWidget);

    // Escape lo cierra incluso habiendo sido abierto con el mouse.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('job-phase-panel-PG-00002')), findsNothing);
  });

  testWidgets(
      'cerrar o desplazar antes del primer frame tras insertar el OverlayEntry no deja un popup zombi',
      (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 860);
    addTearDown(tester.view.reset);

    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: ListView(
          controller: controller,
          children: [
            Padding(
              padding: const EdgeInsets.all(40),
              child: JobPhaseCell(
                key: const ValueKey('race-cell'),
                board: _board(queuedWithoutApprovalJson()),
                jobLabel: 'PG-00999',
                onAction: (_, __, ___) {},
              ),
            ),
            const SizedBox(height: 1400),
          ],
        ),
      ),
    ));

    // Tap inserta el OverlayEntry pero AÚN no se dibuja el frame (entry.mounted == false),
    // e inmediatamente la lista se mueve en el mismo turno antes de pump().
    await tester.tap(find.byKey(const ValueKey('race-cell')));
    controller.jumpTo(120);
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('job-phase-panel-PG-00999')), findsNothing);
  });
}
