import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/widgets/attendance_week_calendar.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/cut_text.dart';
import '../support/real_fonts.dart';

/// La semana de asistencias se lee entera: el sábado no queda cortado y lo que
/// sobra del ancho lo toman los días.
void main() {
  setUpAll(loadRealFonts);

  final monday = DateTime(2026, 12, 28);

  AttendanceWeekEntry entry(int day, int hour, int minutes, Duration worked) {
    final checkIn = DateTime(2026, 12, 28 + day, hour, minutes);
    return AttendanceWeekEntry(
      id: 'e$day',
      workerId: 'w1',
      checkIn: checkIn,
      checkOut: checkIn.add(worked),
      status: 'completed',
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required double width,
    List<AttendanceWeekEntry>? entries,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 700);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Scaffold(
        body: AttendanceWeekCalendar(
          weekStart: monday,
          workers: const [
            AttendanceWeekWorker(
              id: 'w1',
              fullName: 'Persona de Prueba Apellido',
              initials: 'PP',
              jobTitle: 'Mecánico',
              color: Colors.teal,
            ),
          ],
          entriesByWorkerId: {
            'w1': entries ??
                [entry(5, 10, 45, const Duration(hours: 10, minutes: 5))],
          },
          toDisplayTimeZone: (value) => value,
        ),
      ),
    ));
  }

  ScrollPosition sideways(WidgetTester tester) => tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .map((state) => state.position)
      .firstWhere((position) => position.axis == Axis.horizontal);

  testWidgets('en el computador se ve hasta el sábado, sin correrla',
      (tester) async {
    await pump(tester, width: 1229);
    expect(sideways(tester).maxScrollExtent, closeTo(0, .01));
    expect(tester.getRect(find.text('Sáb')).right, lessThan(1229));
    expect(find.text('Dom'), findsNothing);
    expect(cutTexts(), isEmpty);
  });

  testWidgets('en una ventana ancha los días toman lo que sobra',
      (tester) async {
    await pump(tester, width: 1920);
    expect(sideways(tester).maxScrollExtent, closeTo(0, .01));
    // Del borde del último día al de la ventana queda sólo el margen.
    final saturday = tester.getRect(find
        .ancestor(of: find.text('Sáb'), matching: find.byType(Container))
        .first);
    expect(1920 - saturday.right, closeTo(16, 1));
  });

  testWidgets('el domingo sale si alguien lo trabajó', (tester) async {
    await pump(tester,
        width: 1229, entries: [entry(6, 11, 0, const Duration(hours: 3))]);
    expect(find.text('Dom'), findsOneWidget);
    expect(find.text('3:00 (11:00-14:00)'), findsOneWidget);
  });

  testWidgets('angosta se corre de lado, y la hora no se corta',
      (tester) async {
    await pump(tester, width: 700);
    expect(sideways(tester).maxScrollExtent, greaterThan(0));
    expect(cutTexts(), isEmpty);
  });

  testWidgets('en oscuro no queda ninguna celda blanca', (tester) async {
    await pump(tester, width: 1229, brightness: Brightness.dark);
    final cells = tester
        .widgetList<Container>(find.byType(Container))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .whereType<Color>();
    expect(cells, isNotEmpty);
    expect(cells, isNot(contains(Colors.white)));
    // El día de hoy va en el color del tema, que en oscuro es claro.
    final today = AppTheme.resolve(
      preset: AppearancePresets.vinabike,
      brightness: Brightness.dark,
    ).colorScheme.primary;
    expect(
        cells.where((color) => color != today && color.computeLuminance() > .3),
        isEmpty);
  });
}
