import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/accounting/models/day_close.dart';
import 'package:vinabike_erp/modules/accounting/pages/day_close_page.dart';
import 'package:vinabike_erp/modules/accounting/services/day_close_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/notification_deep_link.dart';

import '../support/day_close_fixture.dart';
import '../support/real_fonts.dart';

class _Service extends DayCloseService {
  _Service(this.input, this.error);
  final Map? input;
  final Exception? error;

  @override
  Future<DayClose?> load(String? day) async {
    expect(day, '2026-12-19');
    if (error case final failure?) throw failure;
    return input == null ? null : DayClose.fromMap(input!);
  }
}

Future<RightToolbarService> _open(
  WidgetTester tester,
  Map? input, {
  Exception? error,
  double width = 412,
  double scale = 1,
  Brightness brightness = Brightness.light,
  String? capture,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 915);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final toolbar = RightToolbarService();
  addTearDown(toolbar.dispose);
  final service = _Service(input, error);
  final router = GoRouter(routes: [
    GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
            body: TextButton(
                onPressed: () =>
                    context.push<void>('$dayCloseRoute?day=2026-12-19'),
                child: const Text('Origen')))),
    GoRoute(
        path: dayCloseRoute,
        builder: (_, state) => DayClosePage(
            day: state.uri.queryParameters['day'],
            service: service,
            includeWorkspaceShell: false)),
    for (final path in ['/taller/pegas/j1', '/accounting/cash'])
      GoRoute(path: path, builder: (_, state) => Scaffold(body: Text(path))),
  ]);
  addTearDown(router.dispose);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    ChangeNotifierProvider<RightToolbarService>.value(
      value: toolbar,
      child: MaterialApp.router(
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        routerConfig: router,
        builder: (context, child) => RepaintBoundary(
            key: boundary,
            child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!)),
      ),
    ),
  );
  await tester.tap(find.text('Origen'));
  await tester.pumpAndSettle();
  const folder = String.fromEnvironment('DAY_CLOSE_SCREENSHOTS');
  if (folder.isNotEmpty && capture != null) {
    await tester.runAsync(() async {
      final layer =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await layer.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/$capture.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }
  return toolbar;
}

void main() {
  setUpAll(loadRealFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (width, scale, theme, name) in [
    (412.0, 1.0, Brightness.light, 'cierre-telefono'),
    (360.0, 1.3, Brightness.dark, 'cierre-oscuro'),
    (1360.0, 1.3, Brightness.light, 'cierre-escritorio'),
  ]) {
    testWidgets(
        '$name · los datos entran, la caja sale una sola vez y se vuelve al origen',
        (tester) async {
      await _open(tester, closeFixture(),
          width: width, scale: scale, brightness: theme, capture: name);
      expect(tester.takeException(), isNull);
      expect(find.text('Cierre del sábado 19'), findsOneWidget);
      expect(find.text(r'$96.000'), findsOneWidget);
      expect(find.text('4 clientes sin respuesta'), findsOneWidget);
      expect(find.textContaining('Desde el martes', findRichText: true),
          findsOneWidget);
      expect(find.textContaining('Prometido para ayer', findRichText: true),
          findsOneWidget);
      expect(find.textContaining('Prometido para hoy', findRichText: true),
          findsNothing);
      expect(find.text('Caja sin contar'), findsOneWidget);
      expect(find.text('El lunes'), findsOneWidget);
      expect(find.text('10:30'), findsOneWidget);
      if (width > 760) {
        expect(tester.getTopLeft(find.text('El lunes')).dx,
            greaterThan(width / 2));
      }
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(find.text('Origen'), findsOneWidget);
    });
  }

  testWidgets('cada ficha del resumen llega al chat por la barra',
      (tester) async {
    final toolbar = await _open(tester, closeFixture(), width: 1360);
    await tester.tap(find.text('4 clientes sin respuesta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ficha-3'));
    await tester.pumpAndSettle();
    expect(
        toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
        'chat-3');
    expect(find.text('Cierre del sábado 19'), findsOneWidget);
  });

  testWidgets('un trabajo y la caja se abren encima del cierre',
      (tester) async {
    await _open(tester, closeFixture());
    for (final (label, path) in [
      ('Diagnóstico de frenos', '/taller/pegas/j1'),
      ('Caja sin contar', '/accounting/cash'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(path), findsOneWidget);
      GoRouter.of(tester.element(find.text(path))).pop();
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('sin caja y sin clientes esperando, lo aplazado queda aparte',
      (tester) async {
    final toolbar = await _open(
        tester,
        closeFixture(waiting: 0, later: 1)
          ..addAll({
            'other': [],
            'cash': {'used': false},
            'payments': 0,
            'collected': 0,
            'normal': null
          }),
        width: 1100);
    expect(find.text('Sin cobros'), findsOneWidget);
    expect(find.text('Nada pendiente'), findsOneWidget);
    expect(find.textContaining('sin respuesta'), findsNothing);
    expect(find.textContaining('Caja'), findsNothing);
    await tester.tap(find.text('1 quedó para el lunes'));
    await tester.pumpAndSettle();
    expect(
        toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
        'chat-0');
  });

  testWidgets('una lectura parcial no significa que no quedó nada',
      (tester) async {
    await _open(
        tester,
        closeFixture(waiting: 0)
          ..addAll({
            'incomplete': true,
            'cash': {'used': false},
            'other': []
          }));
    expect(find.text('Faltan datos de Hoy'), findsOneWidget);
    expect(find.text('Nada pendiente'), findsNothing);
  });

  testWidgets('sin cierre se distingue de un día en cero', (tester) async {
    await _open(tester, null);
    expect(find.text('Sin cierre registrado'), findsOneWidget);
    expect(find.text('Cobrado'), findsNothing);
  });

  testWidgets('sin acceso no se muestran datos ni se reintenta',
      (tester) async {
    await _open(tester, null,
        error: const PostgrestException(message: 'denied', code: '42501'));
    expect(find.text('Sin acceso a Caja'), findsOneWidget);
    expect(find.text('Cobrado'), findsNothing);
    expect(find.text('Volver a intentar'), findsNothing);
  });
}
