import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/hr/pages/kiosk_mode_page.dart';
import 'package:vinabike_erp/modules/hr/services/hr_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/fake_agent_today_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Quien se fue ayer sin marcar entra hoy: el reloj pregunta a qué hora se fue,
/// con una sugerida, y marca las dos de una vez. Sin saberla, entra igual.
void main() {
  late _Clock clock;
  late RightToolbarService toolbar;
  late AgentTodayController today;

  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  setUp(() {
    clock = _Clock();
    toolbar = RightToolbarService();
    today = AgentTodayController(service: FakeAgentTodayService());
  });

  tearDown(() {
    clock.dispose();
    toolbar.dispose();
    today.dispose();
  });

  /// Ayer a esa hora, en el día del taller que corre.
  DateTime yesterday(int hour, [int minute = 0]) {
    final day = shopTime(DateTime.now()).subtract(const Duration(hours: 28));
    return _plain(shopClockToUtc(day.year, day.month, day.day, hour, minute));
  }

  ForgottenExit forgotten({DateTime? since, bool isUsual = false}) =>
      ForgottenExit(
        since: since ?? yesterday(10, 2),
        out: isUsual ? yesterday(17, 15) : yesterday(19),
        isUsual: isUsual,
      );

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
    Brightness brightness = Brightness.light,
    bool compact = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<HRService>.value(value: clock),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<AgentTodayController>.value(value: today),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: Scaffold(
            body: KioskModePage(embedded: true, compact: compact),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder part(String name) => find.byKey(ValueKey('forgotten-exit$name'));
  String hour(WidgetTester tester) => tester
      .widget<Text>(
          find.descendant(of: part('-hour'), matching: find.byType(Text)))
      .data!;
  String under(WidgetTester tester) =>
      tester.widget<Text>(part('-under')).data!;

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    expect(find.text('Salida de ayer'), findsOneWidget);
  }

  testWidgets('la lista dice que falta la salida de ayer, y ofrece entrar',
      (tester) async {
    clock.forgot = forgotten();
    await pump(tester);
    expect(find.text('Sin salida ayer'), findsOneWidget);
    expect(find.text('Toca para entrar'), findsOneWidget);
    expect(find.text('En el lugar'), findsNothing);
  });

  testWidgets('con la hora sugerida, un solo botón marca las dos',
      (tester) async {
    clock.forgot = forgotten();
    await pump(tester);
    await open(tester);
    expect(find.text('Camila · entró a las 10:02'), findsOneWidget);
    expect(hour(tester), '19:00');
    expect(under(tester), 'Hora de cierre · 8 h 58 min');
    await captureFrame('salida-de-ayer-computador');

    await tester.tap(part('-save'));
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', yesterday(19))]);
    expect(find.text('Entrada registrada'), findsOneWidget);
    expect(find.text('Salida de ayer: 19:00'), findsOneWidget);
    await captureFrame('salida-de-ayer-registrada');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // El día parte como siempre.
    expect(today.welcomeName, 'Camila');
    expect(toolbar.assistantTab, AssistantTab.today);
    expect(find.text('Sin salida ayer'), findsNothing);
  });

  testWidgets('la hora se cambia ahí mismo', (tester) async {
    clock.forgot = forgotten(isUsual: true);
    await pump(tester);
    await open(tester);
    expect(hour(tester), '17:15');
    expect(under(tester), startsWith('Su hora de los '));
    expect(under(tester), endsWith(' · 7 h 13 min'));

    await tester.tap(part('-later'));
    await tester.tap(part('-later'));
    await tester.pump();
    expect(hour(tester), '17:45');
    expect(under(tester), '7 h 43 min', reason: 'ya no es la sugerida');
    await tester.tap(part('-earlier'));
    await tester.pump();
    expect(hour(tester), '17:30');

    // Escrita, con sus minutos.
    await tester.tap(part('-hour'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '18');
    await tester.enterText(find.byType(TextField).last, '07');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(hour(tester), '18:07');
    await tester.tap(part('-later'));
    await tester.pump();
    expect(hour(tester), '18:15', reason: 'al cuarto de hora que sigue');
    await tester.tap(part('-earlier'));
    await tester.pump();
    expect(hour(tester), '18:00');

    await tester.tap(part('-save'));
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', yesterday(18))]);
  });

  testWidgets('una hora de antes de su entrada no entra', (tester) async {
    clock.forgot = forgotten();
    await pump(tester);
    await open(tester);
    await tester.tap(part('-hour'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '9');
    await tester.enterText(find.byType(TextField).last, '30');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(under(tester), 'Antes de su entrada');
    expect(hour(tester), '19:00', reason: 'queda la que había');
    await tester.tap(part('-earlier'));
    await tester.pump();
    expect(under(tester), '8 h 43 min');
  });

  testWidgets('los pasos no salen de esa jornada', (tester) async {
    clock.forgot = ForgottenExit(
      since: yesterday(10, 2),
      out: yesterday(10, 15),
    );
    await pump(tester);
    await open(tester);
    bool works(String name) =>
        tester
            .widget<IconButton>(find.descendant(
                of: part(name), matching: find.byType(IconButton)))
            .onPressed !=
        null;
    expect(works('-earlier'), isFalse, reason: 'sería antes de entrar');
    expect(works('-later'), isTrue);
    expect(under(tester), 'Hora de cierre · 13 min');
  });

  testWidgets('sin saber la hora se entra igual, y queda dicho',
      (tester) async {
    clock.forgot = forgotten();
    await pump(tester);
    await open(tester);
    await tester.tap(find.text('Entrar sin la hora'));
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', null)]);
    expect(find.text('Entrada registrada'), findsOneWidget);
    expect(find.text('Salida de ayer: sin hora'), findsOneWidget);
  });

  testWidgets('sin una hora que sugerir, no se inventa', (tester) async {
    clock.forgot = ForgottenExit(since: yesterday(19, 40));
    await pump(tester);
    await open(tester);
    expect(hour(tester), '--:--');
    expect(under(tester), 'Sin hora');
    expect(
      tester
          .widget<FilledButton>(find.descendant(
              of: part('-save'), matching: find.byType(FilledButton)))
          .onPressed,
      isNull,
    );
    await tester.tap(part('-later'));
    await tester.pump();
    expect(hour(tester), '19:45');
    await tester.tap(part('-save'));
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', yesterday(19, 45))]);
  });

  testWidgets('cancelar no marca nada', (tester) async {
    clock.forgot = forgotten();
    await pump(tester);
    await open(tester);
    await tester.tap(find.byTooltip('Cancelar'));
    await tester.pumpAndSettle();
    expect(clock.marks, isEmpty);
    expect(find.text('Sin salida ayer'), findsOneWidget);
    expect(find.text('Entrada registrada'), findsNothing);
  });

  testWidgets('si no se guardó, reintentar lleva la misma hora',
      (tester) async {
    clock
      ..forgot = forgotten()
      ..error = Exception('sin conexión');
    await pump(tester);
    await open(tester);
    await tester.tap(part('-earlier'));
    await tester.pump();
    await tester.tap(part('-save'));
    await tester.pumpAndSettle();
    expect(find.text('No se registró la entrada'), findsOneWidget);
    clock.error = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', yesterday(18, 45))]);
    expect(find.text('Salida de ayer: 18:45'), findsOneWidget);
  });

  testWidgets('sin nada pendiente, la entrada es la de siempre',
      (tester) async {
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    expect(part(''), findsNothing);
    expect(find.text('Registrar Entrada'), findsOneWidget);
    await tester.tap(find.text('Entrar').last);
    await tester.pumpAndSettle();
    expect(clock.marks, [('p1', null)]);
    expect(find.textContaining('Salida de ayer'), findsNothing);
  });

  testWidgets(
      'la entrada y la salida juntas al cierre: nadie se olvidó de nada',
      (tester) async {
    await pump(tester);
    for (final action in ['Entrar', 'Salir']) {
      await tester.tap(find.textContaining('Camila').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Salida de ayer'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    expect(clock.marks, [('p1', null), ('p1', null)]);
    expect(find.textContaining('Sin salida'), findsNothing);
    expect(find.text('Toca para entrar'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('en el teléfono de cada uno, ${brightness.name}',
        (tester) async {
      clock.forgot = forgotten(isUsual: true);
      await pump(
        tester,
        size: const Size(384, 640),
        brightness: brightness,
        compact: true,
      );
      await captureFrame('salida-de-ayer-lista-telefono-${brightness.name}');
      await open(tester);
      await captureFrame('salida-de-ayer-telefono-${brightness.name}');
      for (final name in ['-earlier', '-later', '-hour', '-save', '-cancel']) {
        expect(tester.getSize(part(name)).height, greaterThanOrEqualTo(48),
            reason: name);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('con la letra grande cabe entera', (tester) async {
    clock.forgot = forgotten(isUsual: true);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, size: const Size(360, 640), compact: true);
    await open(tester);
    await tester.ensureVisible(find.text('Entrar sin la hora'));
    expect(tester.takeException(), isNull);
  });
}

/// El mismo momento, sin la zona del taller: así se comparan.
DateTime _plain(DateTime at) => DateTime.fromMillisecondsSinceEpoch(
      at.millisecondsSinceEpoch,
      isUtc: true,
    );

class _Clock extends HRService {
  _Clock()
      : super(
          TenantService.testing(
            currentUserId: () => 'cuenta',
            profileLookup: (_) async => const [
              {'tenant_id': 'taller'},
            ],
          ),
        );

  /// A quién se marcó y con qué salida de otro día.
  final marks = <(String, DateTime?)>[];
  ForgottenExit? forgot;
  DateTime? inside;
  Object? error;

  @override
  Stream<void> clockChanges() => const Stream.empty();

  @override
  Future<List<ClockPerson>> getClockPeople() async => [
        ClockPerson(
          employeeId: 'p1',
          firstName: 'Camila',
          name: 'Camila Ejemplo',
          jobTitle: 'Mecánica',
          since: inside,
          forgot: forgot,
        ),
      ];

  @override
  Future<ClockMark> markClock(
    String employeeId, {
    required bool leaving,
    DateTime? leftAt,
  }) async {
    if (error case final error?) throw error;
    marks.add((employeeId, leftAt == null ? null : _plain(leftAt)));
    final before = forgot;
    final now = DateTime.now().toUtc();
    forgot = null;
    inside = leaving ? null : now;
    return ClockMark(
      employeeId: employeeId,
      leaving: leaving,
      attendanceId: 'turno',
      at: now,
      left: before == null ? null : (since: before.since, at: leftAt),
    );
  }
}
