import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/hr/models/hr_models.dart';
import 'package:vinabike_erp/modules/hr/pages/attendances_page.dart';
import 'package:vinabike_erp/modules/hr/services/hr_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/ocr_file_handoff_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/cut_text.dart';
import '../support/fake_change_history_service.dart';
import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';
import '../support/real_fonts.dart';

/// En Asistencias, una jornada que quedó sin salida se ve por revisar y no suma
/// horas; la salida que alguien puso después dice quién y cuándo.
void main() {
  pinShopNow();
  // La semana del lunes 14 de diciembre de 2026.
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime.fromMillisecondsSinceEpoch(
          shopClockToUtc(2026, 12, day, hour, minute).millisecondsSinceEpoch);

  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    await initializeDateFormatting('es');
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient((request) async => http.Response(
            '[]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          )),
    );
  });

  late _Attendances hr;

  setUp(() {
    hr = _Attendances([
      // Marcada en el momento.
      _shift('lunes', at(14, 10, 2), at(14, 19, 4)),
      // La puso ella, al otro día.
      _shift('martes', at(15, 10, 5), at(15, 18, 30)),
      // Entró sin decir a qué hora se había ido.
      _shift('miercoles', at(16, 10, 10), null,
          status: AttendanceStatus.review),
    ]);
    FakeChangeHistoryService.use(
      FakeChangeHistoryService(changes: {
        'martes': changesFrom([
          changeMap(
            'check_out',
            at(16, 10, 9),
            after: at(15, 18, 30).toUtc().toIso8601String(),
            actor: personActor('Camila Ejemplo'),
          ),
        ]),
      }),
      addTearDown,
    );
  });

  tearDown(() => hr.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1480, 760),
    String? view,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manager = WorkspaceManager(sessionIdentity: 'asistencias-prueba');
    addTearDown(manager.dispose);
    // En una pestaña fija el marco no dibuja el menú, que pide el perfil.
    manager.activeWorkspace!
      ..isPinned = true
      ..pinnedRouteRoot = '/hr/attendances';
    final router = GoRouter(initialLocation: '/hr/attendances', routes: [
      GoRoute(
        path: '/hr/attendances',
        builder: (_, __) => AttendancesPage(
          initialView: view,
          initialDate: DateTime(2026, 12, 16),
        ),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<HRService>.value(value: hr),
        ChangeNotifierProvider<NavigationService>(
            create: (_) => NavigationService()),
        ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
        Provider<Workspace>.value(value: manager.activeWorkspace!),
        ChangeNotifierProvider<AppearanceService>(
            create: (_) => AppearanceService()),
        ChangeNotifierProvider<ChatProvider>(create: (_) => ChatProvider()),
        ChangeNotifierProvider<RightToolbarService>(
            create: (_) => RightToolbarService()),
        ChangeNotifierProvider<OcrFileHandoffService>(
            create: (_) => OcrFileHandoffService()),
        ChangeNotifierProvider<TenantService>(
            create: (_) => TenantService.testing(
                  currentUserId: () => 'user',
                  profileLookup: (_) async => const [
                    {'tenant_id': 'taller'},
                  ],
                )),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        locale: const Locale('es', 'CL'),
        supportedLocales: const [Locale('es', 'CL')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    ));
    // La página se redibuja cada segundo: no se espera a que se quede quieta.
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Finder block(String text) => find.textContaining(text);
  Finder accept() => find.byWidgetPredicate(
      (widget) => widget is Text && widget.data?.toLowerCase() == 'aceptar');

  testWidgets('la semana muestra la que falta y quién puso la otra',
      (tester) async {
    await pump(tester);
    expect(block('9:02 (10:02-19:04)'), findsOneWidget);
    expect(block('8:25 (10:05-18:30)'), findsOneWidget);
    expect(block('Sin salida (10:10)'), findsOneWidget);
    // Una sola marca: la de la salida que puso ella.
    expect(find.byType(ChangeMarkButton), findsOneWidget);
    // La que falta no suma horas: lunes y martes.
    expect(find.byTooltip('Semana: 17:27'), findsOneWidget);
    await captureFrame('asistencias-semana');

    await tester.tap(find.byType(ChangeMarkButton));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('Salida'), findsOneWidget);
    expect(find.textContaining('mar 15 dic 18:30'), findsWidgets);
    expect(find.textContaining('Camila'), findsWidgets);
    await captureFrame('asistencias-quien-la-puso');
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('en el ancho del computador del taller, la hora con marca se lee',
      (tester) async {
    await pump(tester,
        size: const Size(1229, 700), brightness: Brightness.dark);
    final plain = tester.getRect(block('9:02 (10:02-19:04)'));
    final marked = tester.getRect(block('8:25 (10:05-18:30)'));
    expect(marked.height / plain.height, greaterThan(.85),
        reason: 'se achica un poco, no hasta perderse');
    expect(tester.getRect(find.byType(ChangeMarkButton)).left,
        greaterThanOrEqualTo(marked.right));
    expect(cutTexts(), isEmpty);
    await captureFrame('asistencias-semana-oscuro');
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('en oscuro se lee la vista elegida y el estado de la jornada',
      (tester) async {
    await pump(tester, brightness: Brightness.dark);
    Color fill(Finder text) => tester
        .widget<Material>(
            find.ancestor(of: text, matching: find.byType(Material)).first)
        .color!;
    Color ink(Finder text) => tester.widget<Text>(text).style!.color!;
    expect(_contrast(ink(find.text('Semana')), fill(find.text('Semana'))),
        greaterThan(4.5));
    expect(_contrast(ink(find.text('Mes')), fill(find.text('Mes'))),
        greaterThan(4.5));
    await tester.tap(block('Sin salida (10:10)'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    final chip = tester.widget<Container>(find
        .ancestor(
            of: find.text('Por revisar'), matching: find.byType(Container))
        .first);
    expect(
        _contrast(ink(find.text('Por revisar')),
            (chip.decoration! as BoxDecoration).color!),
        greaterThan(4.5));
    // Las iniciales del detalle: la última de la pantalla.
    final face = find.byType(CircleAvatar).last;
    expect(
        _contrast(ink(find.descendant(of: face, matching: find.text('CE'))),
            tester.widget<CircleAvatar>(face).backgroundColor!),
        greaterThan(4.5));
    await captureFrame('asistencias-por-revisar-oscuro');
    await close(tester);
  });

  testWidgets('al abrir la que falta se pone su hora, desde ese día',
      (tester) async {
    await pump(tester);
    await tester.tap(block('Sin salida (10:10)'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('Por revisar'), findsOneWidget);
    expect(find.text('Por aprobar'), findsNothing);
    expect(find.text('No registrado'), findsOneWidget);
    expect(find.text('--:--'), findsOneWidget, reason: 'sin horas inventadas');
    await captureFrame('asistencias-por-revisar');

    await tester.tap(find.text('No registrado'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    // El calendario abre en el día de esa jornada, no en hoy.
    expect(find.textContaining('16 dic'), findsWidgets);
    await tester.tap(accept());
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.tap(accept());
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.tap(find.text('Guardar y cerrar'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    final saved = hr.saved.single;
    expect(saved.id, 'miercoles');
    expect(saved.toMap()['status'], 'review',
        reason: 'la base la completa al recibir su hora');
    // Sin mover nada, la hora que ofrece es la de su entrada, en la del taller.
    expect(saved.checkOut!.isAtSameMomentAs(at(16, 10, 10)), isTrue);
    await close(tester);
  });

  testWidgets('la puesta después lo dice; la marcada al irse, no',
      (tester) async {
    await pump(tester);
    await tester.tap(block('8:25 (10:05-18:30)'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.textContaining('Puesta después'), findsOneWidget);
    // La hora del taller, esté donde esté el equipo que la mira.
    expect(find.text('15/12/2026 10:05'), findsOneWidget);
    expect(find.text('15/12/2026 18:30'), findsOneWidget);
    await captureFrame('asistencias-puesta-despues');
    await tester.tap(find.text('Descartar'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.tap(block('9:02 (10:02-19:04)'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('Descartar'), findsOneWidget);
    expect(find.textContaining('Puesta después'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('el día, que antes salía vacío, también la muestra',
      (tester) async {
    await pump(tester, size: const Size(412, 915), view: 'day');
    await captureFrame('asistencias-dia-telefono');
    expect(block('Sin salida (10:10)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('el mes llega al 31', (tester) async {
    await pump(tester, size: const Size(3600, 760));
    await tester.tap(find.text('Mes'));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('31'), findsOneWidget);
    expect(block('Sin salida (10:10)'), findsOneWidget);
    await close(tester);
  });
}

double _contrast(Color a, Color b) {
  final lights = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (lights.last + .05) / (lights.first + .05);
}

Attendance _shift(
  String id,
  DateTime checkIn,
  DateTime? checkOut, {
  AttendanceStatus status = AttendanceStatus.completed,
}) =>
    Attendance(
      id: id,
      tenantId: 'taller',
      employeeId: 'p1',
      checkIn: checkIn,
      checkOut: checkOut,
      status: status,
    );

class _Attendances extends HRService {
  _Attendances(this.all)
      : super(
          TenantService.testing(
            currentUserId: () => 'cuenta',
            profileLookup: (_) async => const [
              {'tenant_id': 'taller'},
            ],
          ),
        );

  final List<Attendance> all;
  final saved = <Attendance>[];

  @override
  Future<List<Employee>> getEmployees({
    EmployeeStatus? status,
    String? departmentId,
    String? searchQuery,
    bool forceRefresh = false,
  }) async =>
      [
        Employee(
          id: 'p1',
          tenantId: 'taller',
          employeeNumber: 'E1',
          firstName: 'Camila',
          lastName: 'Ejemplo',
          jobTitle: 'Mecánica',
        ),
      ];

  @override
  Future<List<Attendance>> getAttendances({
    String? employeeId,
    DateTime? startDate,
    DateTime? endDate,
    AttendanceStatus? status,
  }) async =>
      all;

  @override
  Future<Attendance> updateAttendance(Attendance attendance) async {
    saved.add(attendance);
    return attendance;
  }
}
