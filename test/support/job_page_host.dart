import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_page_reading.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import 'fake_job_lines_gateway.dart';
import 'job_page_samples.dart';

JobPageReading readJobPage(
  Map<String, Object?> plan, {
  Map<String, Object?>? job,
  Map<String, Object?>? part,
  JobLineApprovals approvals = JobLineApprovals.empty,
}) =>
    JobPageReading(
      glance: JobGlance.fromMap(job ?? jobPageRow())!,
      now: jobPageNow,
      plan: JobNextPlan.fromMap(plan),
      parts: part == null ? null : JobParts.fromMap(jobPageParts(part)),
      approvals: approvals,
    );

/// La página de un trabajo con sus líneas contra una base de mentira.
class JobPageHost {
  /// Lo que se tocó, en orden.
  final touched = <String>[];
  late FakeJobLinesGateway base;

  /// En la app el plan se relee al guardar. Aquí es fijo: después de guardar, lo
  /// que suma sale de las líneas.
  bool _hasSaved = false;
  late JobLinesEditor lines;

  Future<void> show(
    WidgetTester tester,
    JobPageReading reading, {
    Size size = const Size(384, 832),
    bool dark = false,
    double letters = 1,
    bool busy = false,
    JobLineProducts known = const JobLineProducts(),
  }) async {
    touched.clear();
    _hasSaved = false;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    base = FakeJobLinesGateway(reading.glance.items)..known = known;
    final lines = this.lines = JobLinesEditor('j-1', base);
    lines
      ..onSaved = () async {
        final mark = lines.mark;
        _hasSaved = true;
        lines.adopt(await base.read('j-1'), since: mark);
      }
      ..adopt(base.rows.toList(), since: lines.mark);
    await lines.learn();
    addTearDown(lines.dispose);
    // Mostrarla otra vez en la misma prueba es abrir otro trabajo.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      home: MediaQuery(
        data:
            MediaQueryData(size: size, textScaler: TextScaler.linear(letters)),
        child: Scaffold(
          body: ListenableBuilder(
            listenable: lines,
            builder: (context, _) => JobPageView(
              reading: JobPageReading(
                glance: lines.over(reading.glance),
                isAhead: lines.isAhead || _hasSaved,
                now: reading.now,
                plan: reading.plan,
                isStepComing: reading.isStepComing,
                approvals: reading.approvals,
                stock: reading.stock,
                parts: reading.parts,
                reviews: reading.reviews,
              ),
              lines: lines,
              status: (name: 'En curso', color: const Color(0xFF3B82F6)),
              photos: const {'bici-1': 4},
              busy: busy,
              chat: const SizedBox.square(
                  dimension: 48, child: Icon(Icons.chat_bubble_outline)),
              history: (_) => const Text('lun 28 · Recibida'),
              onStatus: (_) => touched.add('estado'),
              onStep: (option, _) => touched.add(option.step.code),
              onEdit: () => touched.add('formulario'),
              onAccepted: (id) => touched.add('aceptó $id'),
              onCustomer: () => touched.add('cliente'),
              onInvoice: () => touched.add('factura'),
              onCorrect: () => touched.add('corregir'),
              loadOptions: (_) async => const [],
              onDismiss: (work, {found}) => touched.add('no va ${work.name}'),
              onSheet: () => touched.add('diagnóstico'),
              onOpenJob: (id) => touched.add('trabajo $id'),
              onBike: (bike) => touched.add('bici ${bike.id}'),
              onPhotos: (bike) => touched.add('fotos ${bike.id}'),
              onAccountCode: () => touched.add('qr'),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }
}
