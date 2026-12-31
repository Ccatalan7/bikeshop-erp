import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_page_reading.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/job_page_samples.dart';

void main() {
  setUpAll(prepareFrameCapture);

  JobPageReading read(
    Map<String, Object?> plan, {
    Map<String, Object?>? job,
    Map<String, Object?>? part,
  }) =>
      JobPageReading(
        glance: JobGlance.fromMap(job ?? jobPageRow())!,
        now: jobPageNow,
        plan: JobNextPlan.fromMap(plan),
        parts: part == null ? null : JobParts.fromMap(jobPageParts(part)),
      );

  /// Lo que se tocó, en orden.
  final touched = <String>[];

  Future<void> show(
    WidgetTester tester,
    JobPageReading reading, {
    Size size = const Size(384, 832),
    bool dark = false,
    double letters = 1,
    bool busy = false,
  }) async {
    touched.clear();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      home: MediaQuery(
        data:
            MediaQueryData(size: size, textScaler: TextScaler.linear(letters)),
        child: Scaffold(
          body: JobPageView(
            reading: reading,
            status: (name: 'En curso', color: const Color(0xFF3B82F6)),
            photos: const {'bici-1': 4},
            busy: busy,
            chat: const SizedBox.square(
                dimension: 48, child: Icon(Icons.chat_bubble_outline)),
            history: (_) => const Text('lun 28 · Recibida'),
            onStatus: (_) => touched.add('estado'),
            onStep: (option, _) => touched.add(option.step.code),
            onEdit: () => touched.add('líneas'),
            onAccepted: (id) => touched.add('aceptó $id'),
            onCustomer: () => touched.add('cliente'),
            onInvoice: () => touched.add('factura'),
            onReview: () => touched.add('diagnóstico'),
            onBike: (bike) => touched.add('bici ${bike.id}'),
            onPhotos: (bike) => touched.add('fotos ${bike.id}'),
            onAccountCode: () => touched.add('qr'),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Finder key(String name) => find.byKey(ValueKey('job-page-$name'));

  final busyJob = jobPagePlan(
    paid: 20000,
    missing: const [
      {'code': 'part', 'name': 'Pastillas de disco', 'count': 1},
    ],
    accepted: const {
      'id': 'a-1',
      'names': ['CUBRE CAMARA 29'],
      'amount': 1000,
    },
  );
  const coming = {
    'step': 'coming',
    'order': {'asked_at': '2026-12-28T15:00:00Z', 'on': '2027-01-02'},
  };

  for (final (name, size, dark, letters) in const [
    ('celular', Size(384, 832), false, 1.0),
    ('celular-oscuro', Size(384, 832), true, 1.0),
    ('celular-letra-grande', Size(360, 740), false, 1.3),
    ('tableta', Size(820, 1100), false, 1.0),
    ('computador', Size(986, 760), false, 1.0),
    ('computador-oscuro', Size(986, 760), true, 1.0),
  ]) {
    testWidgets('entra entero: $name', (tester) async {
      await show(tester, read(busyJob, part: coming),
          size: size, dark: dark, letters: letters);
      expect(tester.takeException(), isNull);
      expect(find.text('Oxford Orion'), findsOneWidget);
      expect(find.textContaining('En camino · llega el sáb 2'), findsWidgets);
      await captureFrame('trabajo-$name');
    });
  }

  testWidgets('la primera línea se ve sin bajar, y el botón siempre',
      (tester) async {
    await show(tester, read(busyJob, part: coming));
    expect(tester.getTopLeft(key('line-l-rueda')).dy, lessThan(460));
    expect(tester.getBottomLeft(key('step-finish')).dy, lessThanOrEqualTo(832));
    expect(tester.getSize(key('step-finish')).height, greaterThanOrEqualTo(48));
  });

  testWidgets('un botón, y lo demás en «⋯»', (tester) async {
    await show(tester, read(busyJob, part: coming));
    await tester.tap(key('step-finish'));
    expect(touched, ['finish']);
    expect(find.text('Pausar'), findsNothing);
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    expect(find.text('Falta repuesto'), findsOneWidget);
    await tester.tap(find.text('Pausar'));
    await tester.pumpAndSettle();
    expect(touched, ['finish', 'pause']);
  });

  testWidgets('cada cosa lleva a lo suyo', (tester) async {
    await show(tester, read(busyJob, part: coming));
    await tester.tap(key('status'));
    await tester.tap(key('customer'));
    await tester.tap(key('accepted-add'));
    await tester.tap(key('line-l-rueda'));
    for (final name in ['add', 'review', 'bike-b-1', 'photos-b-1']) {
      await tester.ensureVisible(key(name));
      await tester.pump();
      await tester.tap(key(name));
    }
    expect(touched, [
      'estado',
      'cliente',
      'aceptó a-1',
      'líneas',
      'líneas',
      'diagnóstico',
      'bici b-1',
      'fotos b-1',
    ]);
  });

  testWidgets('la cuenta y la historia se abren ahí mismo', (tester) async {
    await show(tester, read(busyJob, part: coming));
    expect(find.text(r'$20.000'), findsNothing);
    await tester.ensureVisible(key('account'));
    await tester.pump();
    await tester.tap(key('account'));
    await tester.pump();
    expect(find.text(r'$20.000'), findsOneWidget);
    await tester.ensureVisible(key('invoice'));
    await tester.pump();
    await tester.tap(key('invoice'));
    expect(touched, ['factura']);
    await tester.ensureVisible(key('history'));
    await tester.pump();
    await tester.tap(key('history'));
    await tester.pump();
    expect(find.text('lun 28 · Recibida'), findsOneWidget);
  });

  testWidgets('un encargo largo deja ver las líneas, y se abre entero',
      (tester) async {
    final long = List.generate(9, (i) => 'Cosa número ${i + 1}').join('\n');
    await show(tester, read(jobPagePlan(), job: jobPageRow(request: long)));
    expect(find.text('Ver todo'), findsOneWidget);
    expect(tester.getTopLeft(key('line-l-rueda')).dy, lessThan(330));
    await tester.tap(find.text('Ver todo'));
    await tester.pump();
    expect(find.text('Ver menos'), findsOneWidget);
    expect(tester.getTopLeft(key('line-l-rueda')).dy, greaterThan(330));
    // Todavía sin líneas, el encargo es el trabajo: va entero.
    await show(
        tester,
        read(jobPagePlan(total: 0),
            job: jobPageRow(request: long, lines: const [])));
    expect(find.text('Ver todo'), findsNothing);
  });

  testWidgets('mientras corre un paso nada se aprieta dos veces',
      (tester) async {
    await show(tester, read(busyJob, part: coming), busy: true);
    for (final name in ['status', 'step-finish', 'line-l-rueda']) {
      await tester.tap(key(name), warnIfMissed: false);
    }
    expect(touched, isEmpty);
  });

  testWidgets('sin plan todavía se ve la bici y lo que lleva', (tester) async {
    await show(
        tester,
        JobPageReading(
            glance: JobGlance.fromMap(jobPageRow())!, now: jobPageNow));
    expect(tester.takeException(), isNull);
    expect(key('line-l-rueda'), findsOneWidget);
    expect(find.text(r'$51.000'), findsOneWidget);
    expect(find.byKey(const ValueKey('job-page-step-finish')), findsNothing);
  });
}
