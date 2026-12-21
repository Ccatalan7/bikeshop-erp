import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_panel.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_step_cell.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';

import '../support/job_phase_fixtures.dart';

final _left = find.byKey(const ValueKey('job-state-face'));
final _right = find.byKey(const ValueKey('job-next-face'));
final _arrow = find.byKey(const ValueKey('job-next-arrow'));

BoxDecoration _paint(WidgetTester tester, Finder finder) =>
    tester.widget<DecoratedBox>(finder).decoration as BoxDecoration;

JobTableNext? _next(Map<String, dynamic> json) =>
    JobTableNext.fromPlan(JobNextPlan.fromMap(json));

void main() {
  late JobStepPressGuard guard;
  late List<String> taps;

  setUp(() {
    guard = JobStepPressGuard();
    taps = [];
  });

  Future<void> mount(
    WidgetTester tester, {
    double width = 278,
    bool mobile = false,
    String id = 'a',
    Brightness brightness = Brightness.light,
    Map<String, dynamic>? data,
    bool busy = false,
    String label = 'COMENZAR',
    String? note = 'Sin presupuesto',
    Color? nextAccent = const Color(0xff16a34a),
    bool still = false,
  }) async {
    final plan = data ??
        jobPhasePlanJson(
            code: 'COMENZAR', stage: 'taller', steps: ['start', 'finish']);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: MediaQuery(
          data: MediaQueryData.fromView(tester.view)
              .copyWith(disableAnimations: still),
          child: Scaffold(
              body: Center(
            child: SizedBox(
                width: width,
                child: JobStatusStepCell(
                  key: ValueKey(id),
                  guard: guard,
                  mobile: mobile,
                  busy: busy,
                  label: label,
                  accent: const Color(0xff326dd0),
                  metaText: note,
                  timestamp: DateTime.now().subtract(const Duration(hours: 5)),
                  next: _next(plan),
                  nextAccent: nextAccent,
                  onStatus: (_) => taps.add('state'),
                  onNext: (_) => taps.add('next-$id'),
                )),
          ))),
    ));
    await tester.pump();
  }

  testWidgets('dos zonas contiguas y el menú sólo se abre al pulsar Estado',
      (tester) async {
    await mount(tester);
    expect(tester.getSize(_left), const Size(214, 48));
    expect(tester.getSize(_right).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(_right).right - tester.getRect(_left).right, 48);
    expect(tester.getRect(_left).right - tester.getRect(_right).left, 1);
    expect(find.byIcon(Icons.build_outlined), findsOneWidget);
    expect(find.text('En curso'), findsNothing);
    expect(tester.getCenter(_arrow).dx, tester.getRect(_left).right);
    expect(find.text('Comenzar'), findsOneWidget);
    expect(find.text('5 h · Sin presupuesto'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_left));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(JobPhasePanel), findsNothing);
    expect(find.byType(Tooltip), findsNothing);
    expect(taps, isEmpty);
    await tester.tap(_left);
    expect(taps, ['state']);
    await tester.tapAt(tester.getTopRight(_left) + const Offset(-6, 6));
    expect(taps, ['state', 'state']);
    await mouse.removePointer();
  });

  testWidgets(
      'con el mouse el chip siguiente tapa al actual y se devuelve al salir',
      (tester) async {
    await mount(tester);
    final base = _paint(tester, _right).color;
    expect(
        base, Theme.of(tester.element(_right)).colorScheme.surfaceContainerLow);
    final point = tester.getRect(_right).centerRight - const Offset(14, 0);
    final rest = tester.getRect(_right);
    final icon = tester.getCenter(find.byIcon(Icons.build_outlined));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_left));
    await tester.pump();
    expect(_paint(tester, _right).color, base);
    await mouse.moveTo(point);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Queda sobre todo el chip, con el ícono donde estaba y la flecha en el
    // lugar del punto del estado.
    expect(tester.getRect(_right).left, tester.getRect(_left).left);
    expect(tester.getRect(_right).right, rest.right);
    expect(tester.getCenter(find.byIcon(Icons.build_outlined)), icon);
    expect(tester.getCenter(_arrow).dx - tester.getRect(_left).left, 23);
    expect(_paint(tester, _right).color, isNot(base));
    expect(_paint(tester, _arrow).color, const Color(0xff16a34a));
    expect(find.text('En curso'), findsOneWidget);
    expect(find.byType(JobPhasePanel), findsNothing);
    expect(taps, isEmpty);
    await mouse.moveTo(tester.getCenter(_left));
    await tester.pumpAndSettle();
    expect(tester.getRect(_right), rest);
    expect(_paint(tester, _right).color, base);
    expect(find.text('En curso'), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('cruzar la columna con el mouse no mueve ningún chip',
      (tester) async {
    await mount(tester);
    final rest = tester.getRect(_right);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rest.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    expect(tester.getRect(_right).left, closeTo(rest.left, .5));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.getRect(_right), rest);
    await mouse.removePointer();
  });

  testWidgets(
      'al apretar sigue a la vista mientras corre y queda apagado hasta salir',
      (tester) async {
    await mount(tester);
    final rest = tester.getRect(_right);
    final base = _paint(tester, _right).color;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final point = rest.centerRight - const Offset(14, 0);
    await mouse.addPointer(location: point);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await mouse.down(point);
    await mouse.up();
    expect(taps, ['next-a']);
    await mount(tester, busy: true);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(_right).left, tester.getRect(_left).left);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // El estado ya cambió: se devuelve y deja a la vista el paso nuevo, en gris.
    await mount(tester, data: inProgressJson(), label: 'En Curso');
    await tester.pumpAndSettle();
    expect(tester.getRect(_right), rest);
    expect(_paint(tester, _right).color, base);
    expect(find.byIcon(Icons.task_alt_rounded), findsOneWidget);
    expect(find.text('Terminado'), findsNothing);
    await mouse.moveTo(tester.getCenter(_left));
    await tester.pump();
    await mouse.moveTo(point);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Terminado'), findsOneWidget);
    expect(_paint(tester, _right).color, isNot(base));
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('sin animaciones el chip siguiente aparece de una vez',
      (tester) async {
    await mount(tester, still: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_right));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(_right).left, tester.getRect(_left).left);
    expect(find.text('En curso'), findsOneWidget);
    await mouse.removePointer();
    await tester.pump();
  });

  testWidgets('en oscuro parte en gris y toma el color de la etapa que sigue',
      (tester) async {
    await mount(tester, brightness: Brightness.dark);
    final scheme = Theme.of(tester.element(_right)).colorScheme;
    expect(_paint(tester, _right).color, scheme.surfaceContainerLow);
    expect(_paint(tester, _arrow).color, scheme.outlineVariant);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_right));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_paint(tester, _arrow).color, const Color(0xff16a34a));
    expect(tester.widget<Text>(find.text('En curso')).style?.color,
        scheme.onSurface);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('el foco muestra el destino, se anuncia y Enter avanza',
      (tester) async {
    await mount(tester);
    final context = tester.element(_right);
    final scheme = Theme.of(context).colorScheme;
    final ring = VinabikeThemeRoles.of(context).focusRing;
    expect(find.bySemanticsLabel('Pasar a En curso'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_paint(tester, _left).boxShadow!.first.color, ring);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_paint(tester, _right).boxShadow!.first.color, ring);
    expect(find.text('En curso'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 451));
    expect(taps, ['next-a']);
    expect(_paint(tester, _right).color, scheme.surfaceContainerLow);
  });

  testWidgets(
      'la flecha y el borde avanzan una sola vez en 450 ms, aun si cambia la fila',
      (tester) async {
    await mount(tester);
    await tester.tapAt(tester.getCenter(_arrow) - const Offset(7, 0));
    expect(taps, ['next-a']);
    await mount(tester, id: 'b');
    final corner = tester.getBottomRight(_right) - const Offset(5, 5);
    await tester.pump(const Duration(milliseconds: 449));
    await tester.tapAt(corner);
    expect(taps, ['next-a']);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.tapAt(corner);
    expect(taps, ['next-a', 'next-b']);
    await tester.pump(const Duration(milliseconds: 450));
    await mount(tester, busy: true);
    await tester.tapAt(tester.getBottomRight(_right) - const Offset(5, 5));
    await tester.tap(_left);
    expect(taps, ['next-a', 'next-b']);
  });

  Future<void> mountPhone(WidgetTester tester,
          {double width = 358, String id = 'a', bool still = false}) =>
      mount(tester,
          width: width,
          mobile: true,
          id: id,
          still: still,
          brightness: Brightness.dark,
          data: readyJson(paid: 18000),
          label: 'ESPERANDO APROBACIÓN',
          note: 'Aprobado en persona');
  Offset icon(WidgetTester tester) =>
      tester.getCenter(find.byIcon(Icons.directions_bike_rounded));

  testWidgets('en el teléfono se ve igual: el estado y sólo el ícono',
      (tester) async {
    for (final width in [296.0, 358.0]) {
      await mountPhone(tester, width: width);
      final scheme = Theme.of(tester.element(_left)).colorScheme;
      expect(scheme.brightness, Brightness.dark);
      expect(tester.getSize(_left), Size(width - 56, 54));
      expect(tester.getRect(_right).right - tester.getRect(_left).right, 56);
      expect(find.byIcon(Icons.directions_bike_rounded), findsOneWidget);
      expect(find.text('Entregado'), findsNothing);
      expect(find.text(r'$55.000 por cobrar'), findsNothing);
      // En reposo, gris como un control sin usar.
      expect(_paint(tester, _right).color, scheme.surfaceContainerLow);
      expect(_paint(tester, _arrow).color, scheme.outlineVariant);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('el primer toque desliza el chip siguiente y el segundo avanza',
      (tester) async {
    await mountPhone(tester);
    final at = icon(tester);
    await tester.tapAt(at);
    await tester.pump();
    expect(taps, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(_right).left, tester.getRect(_left).left);
    expect(icon(tester), at);
    expect(find.text('Entregado'), findsOneWidget);
    expect(find.text(r'$55.000 por cobrar'), findsOneWidget);
    expect(_paint(tester, _arrow).color, const Color(0xff16a34a));
    // Abierto avanza el chip entero, no sólo el ícono.
    await tester.tapAt(tester.getCenter(_right));
    expect(taps, ['next-a']);
    // Sin nada corriendo, vuelve solo a su lugar.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Entregado'), findsNothing);
  });

  testWidgets('dos toques seguidos por accidente no avanzan', (tester) async {
    for (final still in [false, true]) {
      await mountPhone(tester, id: 'quieto-$still', still: still);
      final at = icon(tester);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, isEmpty);
    }
  });

  testWidgets('tocar fuera, o dejarlo abierto, lo cierra sin avanzar',
      (tester) async {
    await mountPhone(tester);
    final left = tester.getRect(_right).left;
    for (final leave in [
      () async => tester.tapAt(const Offset(5, 5)),
      () async => tester.pump(const Duration(seconds: 6)),
    ]) {
      await tester.tapAt(icon(tester));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Entregado'), findsOneWidget);
      await leave();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Entregado'), findsNothing);
      expect(tester.getRect(_right).left, left);
    }
    expect(taps, isEmpty);
  });

  testWidgets('con lector de pantalla basta una vez', (tester) async {
    final handle = tester.ensureSemantics();
    await mountPhone(tester);
    final node =
        tester.getSemantics(find.bySemanticsLabel('Pasar a Entregado'));
    tester.binding.performSemanticsAction(SemanticsActionEvent(
      type: SemanticsAction.tap,
      viewId: tester.view.viewId,
      nodeId: node.id,
    ));
    await tester.pump();
    expect(taps, ['next-a']);
    await tester.pump(const Duration(seconds: 1));
    handle.dispose();
  });

  testWidgets('entregado y pagado queda sin lado derecho y conserva el menú',
      (tester) async {
    final closed = jobPhasePlanJson(code: 'ENTREGADO', stage: 'cerrado');
    await mount(tester, label: 'ENTREGADO', note: 'Pagado', data: closed);
    expect(tester.getSize(_left), const Size(214, 48));
    expect(find.text('5 h · Pagado'), findsOneWidget);
    expect(_right, findsNothing);
    expect(_arrow, findsNothing);
    await tester.tap(_left);
    expect(taps, ['state']);
    await mount(tester,
        label: 'ENTREGADO',
        note: 'Pagado',
        data: closed,
        mobile: true,
        width: 304);
    expect(tester.getSize(_left), const Size(304, 54));
    expect(_right, findsNothing);
  });

  testWidgets('si falta el sí no se salta al estado de la segunda opción',
      (tester) async {
    final pending = _next(queuedWithoutApprovalJson())!;
    expect(pending.label, 'Registrar aprobación');
    expect(pending.note, 'Falta aprobación');
    expect(pending.icon, Icons.thumb_up_alt_outlined);
    final approval = waitingJson();
    (approval['steps'] as List).first.addAll({
      'target_name': 'COMENZAR',
      'target_status_id': 's-com',
    });
    final start = _next(approval)!;
    expect(start.label, 'Comenzar');
    expect(start.note, 'Falta aprobación');
    expect(start.icon, Icons.play_arrow_rounded);
  });

  test('el destino al reanudar viene del plan, incluso si es propio del taller',
      () {
    final plan =
        jobPhasePlanJson(code: 'EN_PAUSA', stage: 'taller', steps: ['resume']);
    (plan['steps'] as List).first.addAll({
      'target_name': 'REVISIÓN FINAL',
      'target_status_id': 's-otro',
    });
    expect(_next(plan)!.label, 'Revisión final');
    expect(_next(plan)!.note, isNull);
    expect(JobTableNext.fromPlan(null), isNull);
    expect(_next(diagnosedJson())!.label, 'Armar presupuesto');
    for (final entry in {
      'send_quote': 'Enviar presupuesto',
      'resend_quote': 'Reenviar presupuesto'
    }.entries) {
      expect(
          _next(jobPhasePlanJson(
                  code: 'PRESUPUESTO', stage: 'recepcion', steps: [entry.key]))!
              .label,
          entry.value);
    }
  });

  test('pagada se entrega y retirada con deuda sólo se cobra', () {
    final paid = _next(readyJson(paid: 73000))!;
    expect(paid.label, 'Entregado');
    expect(paid.note, isNull);
    final due = _next(jobPhasePlanJson(
        code: 'ENTREGADO',
        stage: 'cerrado',
        steps: ['collect'],
        balance: 17000))!;
    expect(due.label, 'Cobrar');
    expect(due.note, r'$17.000 por cobrar');
    expect(
        _next(jobPhasePlanJson(code: 'CANCELADO', stage: 'cerrado')), isNull);
  });

  test('el tiempo corre desde el cambio de estado y la fecha es del taller',
      () {
    final now = DateTime.utc(2026, 10, 21);
    expect(jobStatusAge(now, now), 'Ahora');
    expect(
        jobStatusAge(now.subtract(const Duration(minutes: 8)), now), '8 min');
    expect(jobStatusAge(now.subtract(const Duration(days: 2)), now), '2 d');
    expect(jobStatusAge(DateTime.utc(2026, 10, 13, 1), now), '12 oct');
  });
}
