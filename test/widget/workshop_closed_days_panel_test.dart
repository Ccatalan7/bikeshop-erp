import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/settings/services/workshop_calendar_service.dart';
import 'package:vinabike_erp/modules/settings/widgets/workshop_closed_days_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El calendario de Viñabike de diciembre de 2026 a marzo de 2027, como lo
/// devuelve `workshop_calendar_v1` (R-48).
class _FakeCalendar extends WorkshopCalendarService {
  _FakeCalendar(this.days);

  List<WorkshopCalendarDay> days;
  final calls = <({DateTime day, bool closed, String? name})>[];
  Completer<void>? pending;

  @override
  Future<List<WorkshopCalendarDay>> load(
          {DateTime? from, DateTime? to}) async =>
      days;

  @override
  Future<void> setDay(DateTime day,
      {required bool closed, String? name}) async {
    calls.add((day: day, closed: closed, name: name));
    final wait = pending;
    if (wait != null) await wait.future;
    days = [
      for (final current in days)
        current.day == day
            ? WorkshopCalendarDay(
                day: current.day,
                closed: closed,
                name: current.name,
                isHoliday: current.isHoliday,
                irrenunciable: current.irrenunciable,
                weekHours: current.weekHours,
              )
            : current,
    ];
  }
}

/// Un calendario que todavía no contesta.
class _SlowCalendar extends WorkshopCalendarService {
  final gate = Completer<List<WorkshopCalendarDay>>();

  @override
  Future<List<WorkshopCalendarDay>> load({DateTime? from, DateTime? to}) =>
      gate.future;
}

/// Un calendario que no se pudo leer.
class _BrokenCalendar extends WorkshopCalendarService {
  @override
  Future<List<WorkshopCalendarDay>> load(
          {DateTime? from, DateTime? to}) async =>
      throw Exception('sin red');
}

Future<void> _pumpLoading(
    WidgetTester tester, WorkshopCalendarService service) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike, brightness: Brightness.light),
    home: Scaffold(
      body: SingleChildScrollView(
        child: WorkshopClosedDaysPanel(service: service),
      ),
    ),
  ));
  await tester.pump();
}

WorkshopCalendarDay _day(String date, String name, double hours,
        {bool closed = true, bool irrenunciable = false}) =>
    WorkshopCalendarDay(
      day: DateTime.parse(date),
      closed: closed,
      name: name,
      isHoliday: true,
      irrenunciable: irrenunciable,
      weekHours: hours,
    );

Future<void> _pump(WidgetTester tester, _FakeCalendar service,
    {Size size = const Size(1280, 1400),
    Brightness brightness = Brightness.light}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike, brightness: brightness),
    home: Scaffold(
      body: SingleChildScrollView(
        child: WorkshopClosedDaysPanel(service: service),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  late _FakeCalendar service;

  setUp(() {
    service = _FakeCalendar([
      _day('2026-12-25', 'Navidad', 8.5, irrenunciable: true),
      _day('2027-01-01', 'Año Nuevo', 8.5, irrenunciable: true),
      _day('2027-03-26', 'Viernes Santo', 8.5),
      _day('2027-03-27', 'Sábado Santo', 5, closed: false),
      _day('2027-08-15', 'Asunción de la Virgen', 0),
    ]);
  });

  testWidgets('las cifras cuentan sólo lo que la semana habría abierto',
      (tester) async {
    await _pump(tester, service);

    expect(find.text('Días cerrados'), findsOneWidget);
    expect(find.textContaining('3 '), findsWidgets);
    expect(find.textContaining('25,5 h'), findsOneWidget);
    expect(find.textContaining('vie 25 dic'), findsWidgets);
    expect(find.text('Domingo'), findsOneWidget);
  });

  testWidgets('sin el calendario leído no hay cifras que parezcan datos',
      (tester) async {
    final slow = _SlowCalendar();
    await _pumpLoading(tester, slow);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('sin abrir'), findsNothing,
        reason: 'mientras carga se veía «0 días · 0 h sin abrir»');

    slow.gate.complete(service.days);
    await tester.pumpAndSettle();
    expect(find.textContaining('25,5 h'), findsOneWidget);
  });

  testWidgets('si la lectura falla, tampoco: se ve el error y su reintento',
      (tester) async {
    await _pumpLoading(tester, _BrokenCalendar());
    await tester.pumpAndSettle();
    expect(find.text('No se pudo leer el calendario'), findsOneWidget);
    expect(find.textContaining('sin abrir'), findsNothing);
  });

  testWidgets('un irrenunciable se ve cerrado y no tiene control',
      (tester) async {
    await _pump(tester, service);

    expect(find.text('Irrenunciable'), findsNWidgets(2));
    expect(find.text('Abre'), findsNWidgets(2));
    expect(find.text('Cierra'), findsNWidgets(2));
  });

  testWidgets('un doble toque manda un solo comando', (tester) async {
    await _pump(tester, service);
    service.pending = Completer<void>();

    await tester.tap(find.text('Abre').first);
    await tester.pump();
    await tester.tap(find.text('Abre').first);
    await tester.pump();

    expect(service.calls, hasLength(1));
    expect(service.calls.single.day, DateTime.parse('2027-03-26'));
    expect(service.calls.single.closed, isFalse);

    service.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('17 h'), findsOneWidget);
  });

  testWidgets('en el teléfono oscuro, la misma lista sin desbordes',
      (tester) async {
    await _pump(tester, service,
        size: const Size(390, 1400), brightness: Brightness.dark);

    expect(tester.takeException(), isNull);
    expect(find.text('Agregar cierre'), findsOneWidget);
    expect(find.text('Navidad'), findsOneWidget);
  });
}
