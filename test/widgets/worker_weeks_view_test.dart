import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:vinabike_erp/shared/home/worker_weeks.dart';
import 'package:vinabike_erp/shared/home/widgets/worker_weeks_view.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El Inicio de quien trabaja en el taller: sus horas y lo que va a cobrar.
/// Las cifras son inventadas.
void main() {
  setUpAll(() async {
    tz_data.initializeTimeZones();
    // Sin una letra de verdad cada carácter mide un em y nada cabe.
    final loader = FontLoader('Roboto');
    for (final asset in const <String>[
      'assets/fonts/Manrope-Regular.ttf',
      'assets/fonts/Manrope-Medium.ttf',
      'assets/fonts/Manrope-Bold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
    final icons =
        File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
            '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(
              ByteData.view(icons.readAsBytesSync().buffer),
            )))
          .load();
    }
  });

  String iso(DateTime day) => day.toIso8601String().substring(0, 10);

  /// Trece semanas hasta la del lunes 21 de diciembre de 2026.
  Map<String, Object?> payload({
    double rate = 1000,
    double? usualHours = 20,
    String? openSince,
    double advance = 0,
    int weeks = 13,
    bool due = true,
  }) {
    final monday = DateTime(2026, 12, 21);
    return {
      'today': '2026-12-26',
      'rate': rate,
      'usualHours': usualHours,
      'openSince': openSince,
      'advance': advance,
      'days': [
        for (var i = 0; i < 7; i++)
          {
            'day': iso(DateTime(2026, 12, 21 + i)),
            'hours': i == 1 ? 8.5 : 0,
            'start': i == 1 ? '2026-12-22T13:40:00+00:00' : null,
            'end': i == 1 ? '2026-12-22T22:10:00+00:00' : null,
          },
      ],
      'weeks': [
        for (var back = weeks - 1; back >= 0; back--)
          {
            'monday':
                iso(DateTime(monday.year, monday.month, monday.day - 7 * back)),
            'hours': back == 0 ? 8.5 : 20 + back / 10,
            'amount': rate * (back == 0 ? 8.5 : 20 + back / 10),
            'paidOn': back > 1 || (back == 1 && !due)
                ? iso(DateTime(
                    monday.year, monday.month, monday.day - 7 * back + 8))
                : null,
            'state': back == 0
                ? 'running'
                : back == 1 && due
                    ? 'due'
                    : 'paid',
          },
      ],
    };
  }

  WorkerWeeks read(Map<String, Object?> json) => WorkerWeeks.fromJson(json)!;

  CurrentUserProfile person(String role, {bool worker = true}) =>
      CurrentUserProfile(
        userId: 'u',
        email: 'u@example.invalid',
        emailVerified: true,
        displayName: 'Persona',
        tenantId: 't',
        tenantName: 'Taller',
        tenantSubdomain: null,
        role: role,
        permissions: const {},
        employeeLinkState:
            worker ? EmployeeLinkState.linked : EmployeeLinkState.unlinked,
        employee: !worker
            ? null
            : CurrentEmployeeProfile(
                id: 'e',
                fullName: 'Persona',
                employeeNumber: '1',
                email: null,
                rut: null,
                jobTitle: 'Mecánico',
                departmentName: null,
                status: 'active',
                photoUrl: null,
                phone: null,
                address: null,
                city: null,
                emergencyContactName: null,
                emergencyContactPhone: null,
                updatedAt: DateTime.utc(2026),
              ),
      );

  test('abre en sus semanas quien trabaja ahí y no lleva la contabilidad', () {
    expect(homeOpensOnWorkerWeeks(person('mechanic')), isTrue);
    expect(homeOpensOnWorkerWeeks(person('cashier')), isTrue);
    // El Inicio de quien administra sigue siendo el de los ingresos y gastos.
    for (final role in ['owner', 'admin', 'manager', 'accountant']) {
      expect(homeOpensOnWorkerWeeks(person(role)), isFalse, reason: role);
    }
    expect(homeOpensOnWorkerWeeks(person('mechanic', worker: false)), isFalse);
    expect(homeOpensOnWorkerWeeks(null), isFalse);
  });

  group('lo que se lee', () {
    test('una cuenta sin ficha no tiene semanas', () {
      expect(WorkerWeeks.fromJson(null), isNull);
      expect(WorkerWeeks.fromJson({'weeks': []}), isNull);
    });

    test('con el turno abierto, hoy y la semana suman hasta ahora', () {
      final weeks = read(payload(openSince: '2026-12-26T13:30:00+00:00'));
      final live = weeks.live(DateTime.utc(2026, 12, 26, 15, 0));
      expect(live.days[5].hours, 1.5);
      expect(live.current.hours, 10);
      expect(live.current.amount, 10000);
      expect(live.weeks.length, weeks.weeks.length);
      // Lo de otro día y las semanas anteriores no cambian.
      expect(live.days[1].hours, 8.5);
      expect(live.weeks[11].hours, weeks.weeks[11].hours);
      // Un reloj atrasado no resta.
      expect(weeks.live(DateTime.utc(2026, 12, 26, 12)).current.hours, 8.5);
    });

    test('el anticipo va con la próxima semana que se paga', () {
      expect(read(payload()).nextPaid.monday, DateTime(2026, 12, 14));
      expect(read(payload(due: false)).nextPaid.monday, DateTime(2026, 12, 21));
    });
  });

  test('una respuesta que llega tarde no pisa a la última', () async {
    final slow = Completer<WorkerWeeks?>();
    var calls = 0;
    final controller = WorkerWeeksController(
      load: () =>
          ++calls == 1 ? slow.future : Future.value(read(payload(rate: 2000))),
    );
    addTearDown(controller.dispose);
    final first = controller.load();
    await controller.load();
    slow.complete(read(payload()));
    await first;
    expect(controller.weeks!.rate, 2000);
    expect(controller.loading, isFalse);
  });

  test('al volver a la app se lee de nuevo sólo si pasó un rato', () async {
    var now = DateTime.utc(2026, 12, 26, 14);
    var calls = 0;
    final controller = WorkerWeeksController(
      load: () async {
        calls++;
        return read(payload());
      },
      now: () => now,
    );
    addTearDown(controller.dispose);
    await controller.load();
    now = now.add(const Duration(seconds: 20));
    await controller.resume();
    expect(calls, 1);
    now = now.add(const Duration(minutes: 1));
    await controller.resume();
    expect(calls, 2);
  });

  Future<WorkerWeeksController> pumpAt(
    WidgetTester tester,
    double width, {
    required FutureOr<WorkerWeeks?> Function() load,
    Brightness brightness = Brightness.light,
    DateTime Function()? now,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = WorkerWeeksController(
      load: () async => load(),
      now: now,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: brightness,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: WorkerWeeksView(controller: controller),
        ),
      ),
    ));
    await controller.load();
    await tester.pumpAndSettle();
    return controller;
  }

  for (final brightness in Brightness.values) {
    for (final width in [360.0, 390.0, 700.0, 1024.0, 1440.0]) {
      testWidgets('se lee entera a ${width.toInt()} px, ${brightness.name}',
          (tester) async {
        await pumpAt(
          tester,
          width,
          brightness: brightness,
          load: () => read(payload(rate: 4200, advance: 20000)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Mi semana'), findsOneWidget);
        expect(find.text(r'$35.700'), findsNWidgets(2));
        expect(find.text('Pago esperado'), findsOneWidget);
        expect(find.text('43 % de una semana habitual'), findsOneWidget);
        expect(find.text(r'20 h · $84.000'), findsOneWidget);
        // En el teléfono una barra por dedo; en ancho, las trece.
        expect(
          find.text(width < 624 ? 'Últimas 8' : 'Últimas 13'),
          findsOneWidget,
        );
        expect(find.text('En curso'), findsOneWidget);
      });
    }
  }

  testWidgets('una semana se toca y dice qué se trabajó y en qué va su pago',
      (tester) async {
    await pumpAt(tester, 390, load: () => read(payload(advance: 5000)));
    expect(find.text('Esta semana'), findsOneWidget);
    expect(find.textContaining('Anticipo'), findsNothing);
    final before = tester.getTopLeft(find.text('2 nov'));

    await tester.tap(find.bySemanticsLabel(RegExp(r'^14–20 dic')));
    await tester.pumpAndSettle();
    expect(find.text('14–20 dic'), findsOneWidget);
    expect(find.text('Por pagar'), findsOneWidget);
    expect(find.text(r'$20.100'), findsOneWidget);
    expect(find.text(r'Anticipo −$5.000'), findsOneWidget);
    // El gráfico no se corre al elegir otra semana.
    expect(tester.getTopLeft(find.text('2 nov')), before);

    await tester.tap(find.bySemanticsLabel(RegExp(r'^7–13 dic')));
    await tester.pumpAndSettle();
    expect(find.text('Pagado 15 dic'), findsOneWidget);
    expect(find.textContaining('Anticipo'), findsNothing);
    expect(tester.getTopLeft(find.text('2 nov')), before);

    await tester.tap(find.text('Pago'));
    await tester.pumpAndSettle();
    expect(find.text('20k'), findsWidgets);
    expect(find.text('Pagado 15 dic'), findsOneWidget);
  });

  testWidgets('sin semanas por pagar, el anticipo va con la de ahora',
      (tester) async {
    await pumpAt(
      tester,
      390,
      load: () => read(payload(advance: 5000, due: false)),
    );
    expect(find.text('Anticipo por descontar'), findsOneWidget);
    expect(find.text(r'−$5.000'), findsOneWidget);
  });

  testWidgets('en el teléfono todo se toca con el dedo', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpAt(tester, 390, load: () => read(payload()));
    // Las semanas van pegadas y altas; el borde de la opción también la elige.
    final bar = tester.getRect(find.bySemanticsLabel(RegExp(r'^7–13 dic')));
    expect(bar.width, greaterThanOrEqualTo(40));
    expect(bar.height, greaterThanOrEqualTo(150));
    final box = tester.getRect(find.bySemanticsLabel('Pago'));
    expect(box.height, greaterThanOrEqualTo(48));
    expect(box.width, greaterThanOrEqualTo(48));
    await tester.tapAt(box.topCenter + const Offset(0, 2));
    await tester.pumpAndSettle();
    expect(find.text('20k'), findsWidgets);
    handle.dispose();
  });

  testWidgets('en ancho las dos tarjetas miden lo mismo y los días llenan',
      (tester) async {
    for (final due in [true, false]) {
      await pumpAt(
        tester,
        1200,
        load: () => read(payload(advance: 5000, due: due)),
      );
      final weekLetters = tester.getBottomLeft(find.text('Hoy')).dy;
      final weekDates = tester.getBottomLeft(find.text('21 dic')).dy;
      expect((weekLetters - weekDates).abs(), lessThan(6), reason: '$due');
    }
  });

  testWidgets('un día se toca y dice su entrada y su salida', (tester) async {
    await pumpAt(tester, 390, load: () => read(payload()));
    await tester.tap(find.text('8,5').first);
    await tester.pumpAndSettle();
    expect(find.text('10:40 – 19:10'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('en turno, las horas corren solas', (tester) async {
    var now = DateTime.utc(2026, 12, 26, 14, 0);
    String? since = '2026-12-26T13:30:00+00:00';
    final controller = await pumpAt(
      tester,
      390,
      load: () => read(payload(openSince: since)),
      now: () => now,
    );
    expect(find.text('En turno desde las 10:30'), findsOneWidget);
    expect(find.text(r'$9.000'), findsNWidgets(2));
    now = DateTime.utc(2026, 12, 26, 15, 0);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text(r'$10.000'), findsNWidgets(2));
    // Al marcar la salida deja de contar.
    since = null;
    await controller.load();
    await tester.pumpAndSettle();
    expect(find.textContaining('En turno'), findsNothing);
    expect(find.text(r'$8.500'), findsNWidgets(2));
  });

  testWidgets('sin valor por hora no se habla de plata', (tester) async {
    await pumpAt(tester, 390, load: () => read(payload(rate: 0)));
    expect(find.text('Trabajadas'), findsOneWidget);
    expect(find.text('Pago esperado'), findsNothing);
    expect(find.text('Pago'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('quien recién entra ve su primera semana', (tester) async {
    await pumpAt(
      tester,
      390,
      load: () => read(payload(weeks: 1, usualHours: null)),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('La primera'), findsOneWidget);
    expect(find.textContaining('semana habitual'), findsNothing);
  });

  testWidgets('una cuenta sin ficha no ve la tarjeta', (tester) async {
    await pumpAt(tester, 390, load: () => null);
    expect(find.text('Mi semana'), findsNothing);
  });

  testWidgets('si no cargó, se reintenta', (tester) async {
    var fail = true;
    await pumpAt(
      tester,
      390,
      load: () => fail ? throw StateError('sin red') : read(payload()),
    );
    fail = false;
    await tester.tap(find.text('No cargó · Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Mi semana'), findsOneWidget);
  });
}
