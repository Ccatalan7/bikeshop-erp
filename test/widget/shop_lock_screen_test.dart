import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_lock_screen.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_shop_computer.dart';
import '../support/frame_capture.dart';

/// La pantalla de entrada del computador del taller. Todo inventado.
void main() {
  // Martes 29 de diciembre, 10:43 en el taller.
  final morning = DateTime.utc(2026, 12, 29, 13, 43);

  setUpAll(prepareFrameCapture);

  late FakeShopBase base;
  late FakeShopSessions sessions;
  late ShopComputerController shop;
  late DateTime now;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = Brightness.light,
    void Function()? before,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    now = morning;
    final vault = FakeShopVault(secret_: 'secreto');
    sessions = FakeShopSessions(vault);
    base = FakeShopBase(now: () => now)
      ..caller = (() => sessions.current?.user.id)
      ..crew = [
        const ShopPerson(
            employeeId: 'e-benito',
            firstName: 'Benito',
            name: 'Benito Ejemplo',
            userId: 'benito'),
        ShopPerson(
            employeeId: 'e-aurora',
            firstName: 'Aurora',
            name: 'Aurora Ejemplo',
            userId: 'aurora',
            comesAt: DateTime.utc(2026, 12, 29, 14)),
        ShopPerson(
            employeeId: 'e-ciro',
            firstName: 'Ciro',
            name: 'Ciro Ejemplo',
            left: DateTime.utc(2026, 12, 29, 13, 20)),
        const ShopPerson(
            employeeId: 'e-dalia',
            firstName: 'Dalia',
            name: 'Dalia Ejemplo',
            userId: 'dalia',
            remote: true),
      ];
    before?.call();
    shop = ShopComputerController(
      gateway: base,
      vault: vault,
      sessions: sessions,
      deviceKey: () async => 'este-equipo',
      idleFor: () => Duration.zero,
      now: () => now,
    );
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: ShopLockScreen(controller: shop),
    ));
    unawaited(shop.start());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Suelta la pantalla para que no quede un reloj andando.
  Future<void> end(WidgetTester tester) async {
    shop.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets('dice la hora, el día y quién trabaja aquí', (tester) async {
    await pump(tester);
    expect(find.text('10:43'), findsOneWidget);
    expect(find.text('martes 29 de diciembre'), findsOneWidget);
    expect(find.text('Abre 10:30'), findsOneWidget);
    expect(find.text('Benito'), findsOneWidget);
    expect(find.text('Sin entrada hoy'), findsOneWidget);
    expect(find.text('Suele llegar a las 11:00'), findsOneWidget);
    // Quien no tiene cuenta marca en el reloj; quien no trabaja en el local, aparte.
    expect(find.text('Ciro'), findsNothing);
    expect(find.text('Dalia'), findsNothing);
    await captureFrame('entrada-claro');

    await tester.tap(find.text('Otra persona'));
    await tester.pump();
    expect(find.text('Dalia'), findsOneWidget);
    await end(tester);
  });

  testWidgets('en oscuro y en una ventana angosta', (tester) async {
    await pump(tester, brightness: Brightness.dark);
    await captureFrame('entrada-oscuro');
    await end(tester);
    await pump(tester, size: const Size(700, 760));
    expect(tester.takeException(), isNull);
    expect(find.text('Benito'), findsOneWidget);
    await captureFrame('entrada-angosta');
    await end(tester);
  });

  testWidgets('tocar el nombre muestra el número y si sonó su teléfono',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Benito'));
    await tester.pump();
    expect(find.text('47'), findsOneWidget);
    expect(find.text('Confirmar en su teléfono'), findsOneWidget);
    expect(find.text('Aurora'), findsNothing);
    base.phone = const ShopAskState(state: 'asked', rang: 1);
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    expect(find.text('Sonó en su teléfono'), findsOneWidget);
    await captureFrame('entrada-numero');
    base.phone = const ShopAskState(state: 'asked', rang: 0);
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    expect(find.text('Abrir el ERP en su teléfono'), findsOneWidget);

    await tester.tap(find.text('Volver'));
    await tester.pump();
    expect(find.text('Aurora'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await end(tester);
  });

  testWidgets('el número en oscuro', (tester) async {
    await pump(tester, brightness: Brightness.dark);
    await tester.tap(find.text('Benito'));
    await tester.pump();
    await captureFrame('entrada-numero-oscuro');
    await tester.tap(find.text('Volver'));
    await tester.pump(const Duration(seconds: 2));
    await end(tester);
  });

  testWidgets('si no se pudo: se pide de nuevo, con clave, o como quedó',
      (tester) async {
    await pump(tester, before: () {
      sessions.current = FakeShopSessions.session('aurora');
      base
        ..desk = 'aurora'
        ..deskSince = morning.subtract(const Duration(hours: 20))
        ..closedAt = morning.subtract(const Duration(hours: 14))
        ..closedBy = 'Aurora';
    });
    await tester.tap(find.text('Benito'));
    await tester.pump();
    base
      ..keeps = true
      ..phone = const ShopAskState(state: 'refused', why: 'number');
    await shop.look();
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    expect(find.text('Ese no era · número nuevo'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-entering-number')), findsOneWidget);
    for (var turn = 0; turn < 2; turn++) {
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump();
    }
    expect(find.text('Ese no era el número'), findsOneWidget);
    expect(find.text('Pedir de nuevo'), findsOneWidget);
    expect(find.text('Abrir como quedó'), findsOneWidget);
    expect(
        find.text('Cuenta de Aurora · sin sueldos ni banco'), findsOneWidget);
    await captureFrame('entrada-no-era');

    await tester.tap(find.text('Usar contraseña'));
    await tester.pump();
    expect(find.byKey(const ValueKey('shop-password')), findsOneWidget);
    await captureFrame('entrada-clave');
    await tester.enterText(find.byKey(const ValueKey('shop-password')), 'mala');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    await tester.pump();
    expect(find.text('Contraseña incorrecta'), findsOneWidget);
    // Lo escrito no queda a la vista ni en el campo.
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('shop-password')))
            .controller
            ?.text,
        isEmpty);

    await tester.tap(find.text('Abrir'));
    await tester.pump();
    await tester.pump();
    expect(shop.covers, isFalse);
    expect(shop.opensSensitive, isFalse);
    await end(tester);
  });

  testWidgets('el reloj control marca a cualquiera, también sin cuenta',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Reloj control'));
    await tester.pump();
    expect(find.text('Ciro'), findsOneWidget);
    expect(find.text('Salió 10:20'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('shop-clock-e-ciro')),
        matching: find.text('Marcar entrada')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Entrada de Ciro · 10:43'), findsOneWidget);
    expect(find.text('Desde 10:43'), findsOneWidget);
    // Todos los botones, del mismo ancho y en la misma línea.
    final buttons = [
      for (final button in tester.widgetList(find.byType(FilledButton)))
        tester.getRect(find.byWidget(button)),
    ];
    expect(buttons.map((rect) => rect.left).toSet(), hasLength(1));
    expect(buttons.map((rect) => rect.width).toSet(), hasLength(1));
    await captureFrame('entrada-reloj');

    base.offline = true;
    await tester.tap(find.text('Marcar salida'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No se registró la salida'), findsOneWidget);
    await end(tester);
  });

  testWidgets('quien se fue ayer sin marcar cierra las dos al entrar',
      (tester) async {
    await pump(tester, before: () {
      base.crew = [
        for (final person in base.crew)
          person.employeeId == 'e-ciro'
              ? ShopPerson(
                  employeeId: person.employeeId,
                  firstName: person.firstName,
                  name: person.name,
                  // El lunes 28 a las 10:20, y cerraba a las 19:00.
                  forgot: ForgottenExit(
                    since: DateTime.utc(2026, 12, 28, 13, 20),
                    out: DateTime.utc(2026, 12, 28, 22),
                  ),
                )
              : person,
      ];
    });
    await tester.tap(find.text('Reloj control'));
    await tester.pump();
    expect(find.text('Sin salida ayer'), findsOneWidget);
    Future<void> tapEntry() async {
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('shop-clock-e-ciro')),
          matching: find.text('Marcar entrada')));
      await tester.pumpAndSettle();
    }

    await tapEntry();
    expect(find.text('Salida de ayer'), findsOneWidget);
    expect(find.text('Ciro · entró a las 10:20'), findsOneWidget);
    expect(find.text('19:00'), findsOneWidget);
    await captureFrame('salida-de-ayer-pantalla-de-entrada');
    await tester.tap(find.byTooltip('Cancelar'));
    await tester.pumpAndSettle();
    expect(base.calls.where((call) => call.startsWith('mark')), isEmpty);

    await tapEntry();
    await tester.tap(find.byTooltip('15 minutos antes'));
    await tester.pump();
    await tester.tap(find.text('Guardar y entrar'));
    await tester.pumpAndSettle();
    expect(base.calls, contains('mark in e-ciro 2026-12-28T21:45:00.000Z'));
    expect(find.text('Entrada de Ciro · 10:43\nSalida de ayer: 18:45'),
        findsOneWidget);
    expect(find.text('Desde 10:43'), findsOneWidget);
    await captureFrame('salida-de-ayer-pantalla-de-entrada-lista');
    await end(tester);
  });

  testWidgets('sin internet al abrir, se dice y se puede reintentar',
      (tester) async {
    await pump(tester, before: () => base.offline = true);
    expect(find.text('Sin conexión'), findsNWidgets(2));
    base.offline = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Benito'), findsOneWidget);
    await end(tester);
  });
}
