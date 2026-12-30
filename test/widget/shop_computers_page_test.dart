import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/pages/shop_computers_page.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/my_sign_in_phones.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_shop_computer.dart';
import '../support/fake_shop_phone.dart';
import '../support/frame_capture.dart';

/// Configuración › Computador del taller. Todo inventado.
void main() {
  // Martes 29 de diciembre, 11:20 en el taller.
  final now = DateTime.utc(2026, 12, 29, 14, 20);

  setUpAll(prepareFrameCapture);

  late FakePhoneBase base;
  late FakeShopBase computer;

  const desk = ShopDesk(id: 'mac', key: 'mac-del-meson', name: 'Mac del mesón');
  ShopPhone phone(String id, String person, String name, DateTime used,
          {bool mine = false}) =>
      ShopPhone(
        id: id,
        person: person,
        mine: mine,
        name: name,
        addedAt: DateTime.utc(2026, 12, 1),
        usedAt: used,
      );

  setUp(() {
    base = FakePhoneBase()
      ..manages = true
      ..desks = [
        ShopDesk(
            id: desk.id,
            key: desk.key,
            name: desk.name,
            person: 'Aurora',
            since: DateTime.utc(2026, 12, 29, 14, 2)),
      ]
      ..phones = [
        phone('uno', 'Benito', 'iPhone', DateTime.utc(2026, 12, 29, 13, 43)),
        phone('dos', 'Aurora', 'Galaxy', DateTime.utc(2026, 12, 28, 21, 5),
            mine: true),
      ];
    computer = FakeShopBase(now: () => now);
  });

  Widget app(Widget home, {Brightness brightness = Brightness.light}) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        home: home,
      );

  Future<ShopComputerController> open(
    WidgetTester tester, {
    Size size = const Size(1180, 640),
    Brightness brightness = Brightness.light,
    String here = 'otro-equipo',
    bool onPhone = false,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final vault = FakeShopVault();
    final shop = ShopComputerController(
      gateway: computer,
      vault: vault,
      sessions: FakeShopSessions(vault, open: 'aurora'),
      deviceKey: () async => here,
      idleFor: () => Duration.zero,
      now: () => now,
    );
    addTearDown(shop.dispose);
    final page = ShopComputersPage(
        gateway: base, deviceKey: () async => here, now: () => now);
    await tester.pumpWidget(onPhone
        ? app(page, brightness: brightness)
        : ChangeNotifierProvider<ShopComputerController?>.value(
            value: shop, child: app(page, brightness: brightness)));
    await tester.pumpAndSettle();
    return shop;
  }

  for (final (name, size, brightness, onPhone) in [
    ('computador', const Size(1180, 640), Brightness.light, false),
    ('computador-oscuro', const Size(1180, 640), Brightness.dark, false),
    ('telefono', const Size(384, 780), Brightness.light, true),
    ('telefono-oscuro', const Size(384, 780), Brightness.dark, true),
  ]) {
    testWidgets('Los equipos del taller y con qué se entra · $name',
        (tester) async {
      await open(tester, size: size, brightness: brightness, onPhone: onPhone);
      expect(find.text('Mac del mesón'), findsOneWidget);
      expect(find.text('Aurora, desde hoy 11:02'), findsOneWidget);
      expect(find.text('iPhone de Benito'), findsOneWidget);
      expect(find.text('Usado hoy 10:43'), findsOneWidget);
      expect(find.text('Usado ayer 18:05'), findsOneWidget);
      // En un teléfono no hay computador que agregar.
      expect(find.text('Este computador'), onPhone ? findsNothing : findsOne);
      expect(tester.takeException(), isNull);
      await captureFrame('configuracion-$name');
    });
  }

  testWidgets('Se enciende ahí mismo, y apagado no muestra nada más',
      (tester) async {
    base
      ..on = false
      ..started = false;
    await open(tester);
    expect(find.text('Mac del mesón'), findsNothing);
    expect(find.text('Entran con su teléfono'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shift-session-mode')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('turn true'));
    expect(find.text('Mac del mesón'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shift-session-mode')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('turn false'));
    expect(find.text('Mac del mesón'), findsNothing);
  });

  testWidgets('Este computador se agrega con su nombre', (tester) async {
    base.desks = const [];
    await open(tester, here: 'mac-del-meson');
    await tester.tap(find.byKey(const ValueKey('shop-computer-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('shop-computer-name')), 'Mac del mesón');
    base.desks = const [desk];
    await tester.tap(find.byKey(const ValueKey('shop-computer-save')));
    await tester.pumpAndSettle();
    expect(computer.calls, contains('add'));
    expect(computer.secretHash, hasLength(64),
        reason: 'el secreto se queda en el equipo');
    expect(find.text('Este computador · Cerrado'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-computer-add')), findsNothing);
  });

  testWidgets('Se le cambia el nombre, y desde ahí se quita', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('shop-computer-name-mac')));
    await tester.pumpAndSettle();
    await captureFrame('configuracion-nombre');
    await tester.enterText(
        find.byKey(const ValueKey('shop-computer-name')), 'Mac de atrás');
    await tester.tap(find.byKey(const ValueKey('shop-computer-save')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('renameDesk mac Mac de atrás'));

    await tester.tap(find.byKey(const ValueKey('shop-computer-name-mac')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-computer-remove')));
    await tester.pumpAndSettle();
    expect(base.calls, isNot(contains('removeDesk mac')),
        reason: 'primero pregunta');
    await tester.tap(find.byKey(const ValueKey('shop-device-remove')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('removeDesk mac'));
  });

  testWidgets('Un teléfono se quita con una confirmación', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('shop-phone-remove-uno')));
    await tester.pumpAndSettle();
    expect(find.text('Quitar iPhone de Benito'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-device-remove')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('removePhone uno'));
    expect(find.text('iPhone de Benito'), findsNothing);
  });

  testWidgets('Quien no maneja al equipo ve sólo el suyo', (tester) async {
    base
      ..manages = false
      ..desks = const []
      ..phones = [
        phone('dos', 'Aurora', 'Galaxy', DateTime.utc(2026, 12, 29, 13),
            mine: true),
      ];
    await open(tester);
    expect(find.byKey(const ValueKey('shift-session-mode')), findsNothing);
    expect(find.byKey(const ValueKey('shop-computer-add')), findsNothing);
    expect(find.text('Galaxy de Aurora'), findsOneWidget);
  });

  testWidgets('Sin conexión se puede reintentar', (tester) async {
    base.offline = true;
    await open(tester);
    expect(find.text('Reintentar'), findsOneWidget);
    base.offline = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Mac del mesón'), findsOneWidget);
  });

  testWidgets('Si no se pudo guardar, lo dice y queda como estaba',
      (tester) async {
    await open(tester);
    base.offline = true;
    await tester.tap(find.byKey(const ValueKey('shift-session-mode')));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó el cambio'), findsOneWidget);
    expect(find.text('Mac del mesón'), findsOneWidget);
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const ValueKey('shift-session-mode')))
            .value,
        isTrue);
  });

  testWidgets('En «Mi perfil», sólo el suyo; sin ninguno, nada',
      (tester) async {
    await tester.pumpWidget(
        app(Scaffold(body: MySignInPhones(gateway: base, now: () => now))));
    await tester.pumpAndSettle();
    expect(find.text('Galaxy de Aurora'), findsOneWidget);
    expect(find.text('iPhone de Benito'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('shop-phone-remove-dos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shop-device-remove')));
    await tester.pumpAndSettle();
    expect(base.calls, contains('removePhone dos'));
    expect(find.text('Entrada al computador del taller'), findsNothing);
  });
}
