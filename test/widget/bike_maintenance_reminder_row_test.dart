import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:vinabike_erp/modules/bikeshop/services/bike_maintenance_reminder.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_maintenance_reminder_row.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// Contesta como la base: anotado queda esperando, quitado queda detenido.
class _FakeService extends BikeMaintenanceReminderService {
  _FakeService(this.now);

  BikeMaintenanceReminder now;
  Object? failure;
  final List<bool> asked = [];

  @override
  Future<BikeMaintenanceReminder> load(String bikeId) async {
    if (failure case final failure?) throw failure;
    return now;
  }

  @override
  Future<BikeMaintenanceReminder> set(String bikeId, {required bool on}) async {
    asked.add(on);
    if (failure case final failure?) throw failure;
    return now = BikeMaintenanceReminder(
      canAsk: true,
      suggestedOn: DateTime.utc(2027, 5, 17),
      state: on
          ? MaintenanceReminderState.waiting
          : MaintenanceReminderState.stopped,
      dueOn: DateTime.utc(2027, 5, 17),
      askedAtShop: true,
      askedAt: DateTime.utc(2026, 12, 17, 15),
    );
  }
}

void main() {
  setUpAll(tz.initializeTimeZones);

  final today = DateTime.utc(2026, 12, 17, 15);
  final offered = BikeMaintenanceReminder(
    canAsk: true,
    suggestedOn: DateTime.utc(2027, 5, 17),
  );

  Future<_FakeService> show(
    WidgetTester tester,
    BikeMaintenanceReminder reminder, {
    Object? failure,
    bool compact = false,
    double width = 760,
    double scale = 1,
  }) async {
    final service = _FakeService(reminder)..failure = failure;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: Brightness.light,
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: BikeMaintenanceReminderRow(
                bikeId: 'bici',
                compact: compact,
                service: service,
                now: today,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('apagado no ocupa lugar', (tester) async {
    await show(tester, const BikeMaintenanceReminder());
    expect(tester.getSize(find.byType(BikeMaintenanceReminderRow)).height, 0);
  });

  testWidgets('si no llega, la ficha sigue igual', (tester) async {
    await show(tester, offered, failure: Exception('sin red'));
    expect(tester.getSize(find.byType(BikeMaintenanceReminderRow)).height, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quien lo pide en el mesón queda anotado, y se deshace',
      (tester) async {
    final service = await show(tester, offered);
    expect(find.text('Próxima mantención'), findsOneWidget);
    expect(find.text('Mayo de 2027'), findsOneWidget);

    await tester.tap(find.text('Avisarle'));
    await tester.pumpAndSettle();
    expect(find.text('Se le avisa en mayo'), findsOneWidget);
    expect(find.text('Lo pidió en el taller · 17 dic'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(find.text('No se le avisa'), findsOneWidget);
    expect(find.text('Avisarle'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Se le avisa en mayo'), findsOneWidget);
    expect(service.asked, [true, false, true]);
  });

  testWidgets('el que tocó «Sí, avísame» dice por dónde', (tester) async {
    await show(
      tester,
      BikeMaintenanceReminder(
        canAsk: true,
        state: MaintenanceReminderState.waiting,
        dueOn: DateTime.utc(2027, 7, 17),
        askedAt: DateTime.utc(2026, 12, 18, 1),
      ),
    );
    // Anoche en Chile, aunque en UTC ya sea el día siguiente.
    expect(find.text('Se le avisa en julio'), findsOneWidget);
    expect(find.text('Lo pidió por WhatsApp · 17 dic'), findsOneWidget);
  });

  testWidgets('ya avisado, sólo se dice', (tester) async {
    await show(
      tester,
      BikeMaintenanceReminder(
        canAsk: true,
        state: MaintenanceReminderState.sent,
        suggestedOn: DateTime.utc(2027, 5, 17),
        sentAt: DateTime.utc(2026, 12, 11, 15),
      ),
    );
    expect(find.text('Se le avisó el 11 dic'), findsOneWidget);
    expect(find.byKey(const ValueKey('bike-maintenance-action')), findsNothing);
  });

  testWidgets('a quien pidió que no se le nota', (tester) async {
    await show(
      tester,
      BikeMaintenanceReminder(
        canAsk: true,
        state: MaintenanceReminderState.stopped,
        suggestedOn: DateTime.utc(2027, 5, 17),
        stoppedByCustomer: true,
      ),
    );
    expect(find.text('Mayo de 2027 · pidió que no le avisen'), findsOneWidget);
  });

  testWidgets('si no se guarda, se dice y queda como estaba', (tester) async {
    final service = await show(tester, offered);
    service.failure = Exception('sin red');
    await tester.tap(find.text('Avisarle'));
    await tester.pumpAndSettle();
    expect(find.text('Avisarle'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('en el teléfono, con letra grande, cabe y se alcanza',
      (tester) async {
    await show(tester, offered, compact: true, width: 344, scale: 1.6);
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('bike-maintenance-action')))
          .height,
      greaterThanOrEqualTo(44),
    );
  });

  test('lee lo que manda la base', () {
    final reminder = BikeMaintenanceReminder.fromMap(const {
      'can_ask': true,
      'suggested_on': '2027-06-17',
      'state': 'stopped',
      'due_on': '2027-05-17',
      'asked_via': 'whatsapp',
      'closed_reason': 'customer_said',
    })!;
    expect(reminder.canAsk, isTrue);
    expect(reminder.suggestedOn, DateTime.utc(2027, 6, 17));
    expect(reminder.askedAtShop, isFalse);
    expect(reminder.stoppedByCustomer, isTrue);
    expect(BikeMaintenanceReminder.fromMap(null), isNull);
  });
}
