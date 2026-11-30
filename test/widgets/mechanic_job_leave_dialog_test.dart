import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/mechanic_job_form_page.dart';

/// La pregunta antes de salir de un trabajo con algo sin guardar
/// (2026-11-30). Antes, salir por la barra lateral botaba una pega nueva sin
/// decir nada: el cliente y la bici quedaban, la pega no.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<MechanicJobLeaveChoice?> choose(
    WidgetTester tester, {
    required bool isNewJob,
    required String tap,
  }) async {
    MechanicJobLeaveChoice? result;
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showDialog<MechanicJobLeaveChoice>(
                    context: context,
                    builder: (_) => MechanicJobLeaveDialog(isNewJob: isNewJob),
                  );
                  closed = true;
                },
                child: const Text('salir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('salir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey(tap)));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    return result;
  }

  testWidgets('un trabajo nuevo dice que no existe hasta «Guardar»',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: MechanicJobLeaveDialog(isNewJob: true)),
    );
    expect(find.text('Este trabajo todavía no está guardado'), findsOneWidget);
    expect(
      find.textContaining('no queda en la tabla de trabajos'),
      findsOneWidget,
    );
    expect(find.text('Seguir editando'), findsOneWidget);
    expect(find.text('Salir sin guardar'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
  });

  testWidgets('uno guardado dice que se pierden los cambios', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: MechanicJobLeaveDialog(isNewJob: false)),
    );
    expect(find.text('Hay cambios sin guardar'), findsOneWidget);
    expect(find.textContaining('se pierden'), findsOneWidget);
  });

  testWidgets('cada botón devuelve su respuesta', (tester) async {
    expect(
      await choose(tester, isNewJob: true, tap: 'mechanic-job-leave-stay'),
      MechanicJobLeaveChoice.stay,
    );
    expect(
      await choose(tester, isNewJob: true, tap: 'mechanic-job-leave-discard'),
      MechanicJobLeaveChoice.discard,
    );
    expect(
      await choose(tester, isNewJob: false, tap: 'mechanic-job-leave-save'),
      MechanicJobLeaveChoice.save,
    );
  });

  test('las dos rutas del trabajo preguntan antes de salir', () {
    final router = File('lib/shared/routes/app_router.dart').readAsStringSync();
    for (final path in ["'/taller/pegas/nueva'", "'/taller/pegas/:id'"]) {
      final start = router.indexOf('path: $path');
      expect(start, isNonNegative, reason: path);
      final route = router.substring(start, router.indexOf('GoRoute(', start));
      expect(route, contains('onExit: guardJobFormExit'), reason: path);
      expect(route, contains('exitGuardScope: jobFormExitKey(state)'),
          reason: path);
    }

    final form = File('lib/modules/bikeshop/pages/mechanic_job_form_page.dart')
        .readAsStringSync();
    expect(
      form,
      contains('RouteExitGuard.register(exitGuardScope, this, _confirmCanLeave)'),
    );
    expect(form, contains('registerWorkspaceCloseGuard('));
    // La pega sale sola después de guardar, descartar o abrir lo creado: esas
    // salidas no preguntan.
    final goes = RegExp(r"context\.go\('/taller/pegas[^']*'\)").allMatches(form);
    for (final match in goes) {
      final before = form.substring(match.start - 80, match.start);
      expect(before, contains('_leavingDeliberately = true'),
          reason: match.group(0));
    }
  });
}
