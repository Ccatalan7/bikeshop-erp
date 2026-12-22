import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_intake_quick_review.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

QuickReviewTask _task(
  String bike, {
  String job = 'alta',
  int missing = 2,
  int total = 6,
}) =>
    QuickReviewTask(
      jobId: job,
      jobBikeId: 'bici-$bike',
      bikeName: bike,
      arrivedAt: DateTime.utc(2026, 12, 20),
      missing: missing,
      total: total,
    );

Future<BuildContext> _intake(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double width = 1024,
}) async {
  tester.view
    ..physicalSize = Size(width, 720)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: const Scaffold(body: Text('Recibido')),
  ));
  return tester.element(find.text('Recibido'));
}

void main() {
  for (final (width, desk) in [(1440.0, true), (390.0, false)]) {
    testWidgets('a $width px la bici queda junto a su botón', (tester) async {
      final context = await _intake(tester, width: width);
      final step = offerIntakeQuickReview(
        context,
        jobId: 'alta',
        pendingForJob: (_) async => [_task('Bianchi')],
        open: (_, __) async {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), desk ? findsOneWidget : findsNothing);
      expect(find.byType(BottomSheet), desk ? findsNothing : findsOneWidget);
      expect(find.text('Trabajo recibido'), findsOneWidget);
      final now = find.byKey(const ValueKey('intake-review-bici-Bianchi'));
      expect(
          tester.getTopRight(now).dx -
              tester.getTopLeft(find.text('Bianchi')).dx,
          lessThan(480));
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();
      await step;
    });
  }

  testWidgets('sin tarea en la base, el pedido directo pasa de largo',
      (tester) async {
    final context = await _intake(tester);
    for (final tasks in [
      <QuickReviewTask>[],
      [_task('Bianchi', job: 'otra'), _task('Scott Aspect', missing: 0)],
    ]) {
      final opened = <String>[];
      final step = offerIntakeQuickReview(
        context,
        jobId: 'alta',
        pendingForJob: (_) async => tasks,
        open: (_, id) async => opened.add(id),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diagnóstico rápido'), findsNothing);
      expect(opened, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Recibido'), findsOneWidget);
      await step;
    }
  });

  testWidgets('Saltar mantiene la rutina pendiente en Hoy, sin escribir',
      (tester) async {
    final context =
        await _intake(tester, width: 360, brightness: Brightness.dark);
    final today = [_task('Marlin 4', missing: 3, total: 3)];
    var reads = 0;
    final step = offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (jobId) async {
        expect(jobId, 'alta');
        reads++;
        return today;
      },
      open: (_, __) async => today.clear(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diagnóstico rápido'), findsOneWidget);
    expect(find.text('Marlin 4'), findsOneWidget);
    expect(find.text('Faltan 3 de 3'), findsOneWidget);
    for (final button in find.byType(VbButton).evaluate()) {
      expect(button.size!.height, greaterThanOrEqualTo(48));
    }
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    await step;
    expect(reads, 1);
    expect(today.single.missing, 3);
    expect(find.text('Diagnóstico rápido'), findsNothing);
    expect(find.text('Recibido'), findsOneWidget);
  });

  testWidgets('un doble toque abre sólo la bici elegida de la recepción',
      (tester) async {
    final context = await _intake(tester);
    final opened = <String>[];
    final finished = Completer<void>();
    final step = offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async => [
        _task('Bianchi', missing: 1, total: 2),
        _task('Scott Aspect'),
      ],
      open: (_, id) async {
        opened.add(id);
        await finished.future;
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Falta 1 de 2'), findsOneWidget);
    expect(find.text('Faltan 2 de 6'), findsOneWidget);
    final now = find.byKey(const ValueKey('intake-review-bici-Scott Aspect'));
    await tester.tap(now);
    await tester.tap(now, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(opened, ['bici-Scott Aspect']);
    finished.complete();
    await tester.pumpAndSettle();
    expect(find.text('Scott Aspect'), findsNothing);
    expect(find.text('Bianchi'), findsOneWidget);
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    await step;
    expect(opened, ['bici-Scott Aspect']);
  });

  testWidgets('un error de lectura mantiene el alta y no reenvía el comando',
      (tester) async {
    final context = await _intake(tester);
    var attempts = 0;
    final opened = <String>[];
    await offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async {
        attempts++;
        throw StateError('sin conexión');
      },
      open: (_, id) async => opened.add(id),
    );
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(opened, isEmpty);
    expect(
        find.text('Trabajo recibido · Revisión no disponible'), findsOneWidget);
    expect(find.text('Recibido'), findsOneWidget);
  });

  testWidgets('sin aviso de otro taller si cambió la sesión al leer',
      (tester) async {
    final context = await _intake(tester);
    await offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async => throw const AuthorityScopeChangedException(),
      open: (_, __) async => fail('La sesión ya terminó'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Diagnóstico rápido'), findsNothing);
  });
}
