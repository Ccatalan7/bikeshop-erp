// Lo que el computador mandó a este celular se abre al abrir la app, sin tocar la
// notificación (2026-12-28).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/phone_intake_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/phone_handoff_watch.dart';
import 'package:vinabike_erp/shared/services/phone_links.dart';

import '../support/fake_bike_intake.dart';
import '../support/fake_phone_handoff.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakePhoneHandoffs server;
  late List<String> opened;
  setUp(() {
    server = FakePhoneHandoffs();
    opened = [];
  });

  Future<void> openApp(WidgetTester tester, {Widget? page}) async {
    await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
      if (page != null) page,
      PhoneHandoffWatch(gateway: server, open: opened.add),
    ])));
    await tester.pump();
  }

  Future<PhoneHandoff> send(String bike) =>
      server.start('envio-$bike', to: server.phones.first, bikeId: bike);

  Future<void> leaveAndComeBack(WidgetTester tester) async {
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  testWidgets('al partir y al volver a la app abre lo que espera',
      (tester) async {
    final first = await send('gt');
    await openApp(tester);
    expect(opened, [first.route]);
    await server.move(first.id, 'open');
    await leaveAndComeBack(tester);
    expect(opened, [first.route], reason: 'una ya abierta no se abre de nuevo');

    final second = await send('trek');
    await leaveAndComeBack(tester);
    expect(opened, [first.route, second.route]);
  },
      variant: const TargetPlatformVariant(
          {TargetPlatform.android, TargetPlatform.iOS}));

  testWidgets('quien tocó la notificación ya la tiene: no se abre dos veces',
      (tester) async {
    final task = await send('gt');
    // Abierta desde la notificación, y sin red todavía: el servidor no lo sabe.
    server.failing.add(task.id);
    final phone = PhoneHandoffSession(gateway: server);
    await openApp(tester,
        page: PhoneIntakePage(
            handoffId: task.id,
            includeWorkspaceShell: false,
            phone: phone,
            intake: BikeIntakeSession(
                gateway: FakeBikeIntake(), prepare: plainPhotos),
            camera: (_) async => null));
    await tester.pump();
    expect(PhoneIntakePage.showing(task.id), isTrue);
    await leaveAndComeBack(tester);
    expect(server.asked, greaterThan(1));
    expect(opened, isEmpty);

    await openApp(tester);
    expect(PhoneIntakePage.showing(task.id), isFalse);
    await leaveAndComeBack(tester);
    expect(opened, [task.route], reason: 'la cerró sin abrirla de verdad');
  });

  testWidgets('sin red no molesta, y la próxima vez la encuentra',
      (tester) async {
    server.failure = null;
    final task = await send('gt');
    server.failure = StateError('sin red');
    await openApp(tester);
    expect([opened, tester.takeException()], [isEmpty, isNull]);
    server.failure = null;
    await leaveAndComeBack(tester);
    expect(opened, [task.route]);
  });

  testWidgets('recién vinculado espera lo que el computador le está mandando',
      (tester) async {
    phoneJustLinked.value = null;
    await openApp(tester);
    phoneJustLinked.value = 'vinculo';
    await tester.pump(const Duration(seconds: 3));
    expect(opened, isEmpty);
    final task = await send('gt');
    await tester.pump(const Duration(seconds: 2));
    expect(opened, [task.route]);
    final asked = server.asked;
    await tester.pump(const Duration(minutes: 1));
    expect(server.asked, asked, reason: 'ya la encontró');

    // Nadie mandó nada: deja de preguntar.
    await server.move(task.id, 'done');
    phoneJustLinked.value = 'otro';
    await tester.pump(const Duration(minutes: 1));
    expect(server.asked, lessThanOrEqualTo(asked + 10));
    expect(opened, [task.route]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('un computador no pregunta', (tester) async {
    await send('gt');
    await openApp(tester);
    await leaveAndComeBack(tester);
    expect([server.asked, opened], [0, isEmpty]);
  }, variant: TargetPlatformVariant.desktop());
}
