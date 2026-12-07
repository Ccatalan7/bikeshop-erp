import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_job_events.dart';
import 'package:vinabike_erp/modules/messaging/widgets/conversation_job_event_line.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// B2.3 (R-27): un hecho del trabajo como una línea centrada en la
// conversación, en claro y oscuro, y legible en un teléfono.

ConversationJobEvent _event(String kind, {String? label, Object? amount}) =>
    ConversationJobEvent.fromMap({
      'event_id': '$kind-1',
      'job_id': 'job-1',
      'job_number': 'PG-00743',
      'kind': kind,
      'label': label,
      'amount': amount,
      'occurred_at': '2026-12-04T17:49:00Z',
    })!;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(body: Column(children: [child])),
  ));
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('el estado y la aprobación se leen (${brightness.name})',
        (tester) async {
      await _pump(
        tester,
        Column(
          children: [
            ConversationJobEventLine(
              event: _event('status', label: 'Terminado'),
            ),
            ConversationJobEventLine(
              event: _event('approved', label: 'WhatsApp', amount: 43000),
            ),
          ],
        ),
        brightness: brightness,
      );
      expect(find.text('Estado: Terminado · 14:49'), findsOneWidget);
      expect(
        find.text(r'Aprobado · WhatsApp · $43.000 · 14:49'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Estado: Terminado · 14:49'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('con varios trabajos dice de cuál, y cabe en un teléfono',
      (tester) async {
    await _pump(
      tester,
      ConversationJobEventLine(
        event: _event('change_approved',
            label: 'Autorización del taller', amount: 158000),
        withJobNumber: true,
      ),
      width: 360,
    );
    expect(
      find.text(
        r'PG-00743 · Cambio aprobado · Autorización del taller · $158.000 · 14:49',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
