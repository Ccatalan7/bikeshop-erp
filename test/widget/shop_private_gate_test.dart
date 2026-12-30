import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_computer_gate.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_private_gate.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_shop_computer.dart';
import '../support/frame_capture.dart';

/// Sueldos, banco, contabilidad y usuarios en el computador del taller. Todo inventado.
void main() {
  final opened = DateTime.utc(2026, 12, 29, 13, 43);

  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late DateTime now;
  late Duration idle;
  late FakeShopBase base;
  late FakeShopVault vault;
  late FakeShopSessions sessions;
  late ShopComputerController shop;
  late List<String> log;
  late int built;

  Future<void> settle(WidgetTester tester) async {
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    bool confirmed = false,
    Brightness brightness = Brightness.light,
    void Function()? before,
  }) async {
    tester.view
      ..physicalSize = const Size(1180, 700) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    now = DateTime.utc(2026, 12, 29, 14, 20);
    idle = Duration.zero;
    built = 0;
    vault = FakeShopVault(secret_: 'secreto');
    sessions = FakeShopSessions(vault)
      ..current = FakeShopSessions.session('aurora');
    base = FakeShopBase(now: () => now)
      ..caller = (() => sessions.current?.user.id)
      ..crew = [
        for (final (id, name) in [('aurora', 'Aurora'), ('benito', 'Benito')])
          ShopPerson(
              employeeId: 'e-$id',
              firstName: name,
              name: '$name Ejemplo',
              userId: id,
              since: opened),
      ]
      ..desk = 'aurora'
      ..how = confirmed ? ShopEntry.phone : ShopEntry.touch
      ..deskSince = opened
      ..confirmedAt = confirmed ? opened : null;
    base.inside['aurora'] = opened;
    before?.call();
    log = [];
    shop = ShopComputerController(
      gateway: base,
      vault: vault,
      sessions: sessions,
      deviceKey: () async => 'este-equipo',
      idleFor: () => idle,
      now: () => now,
    );
    final appearance =
        AppearanceService(companySettingsLoader: (_) async => []);
    addTearDown(appearance.dispose);
    await tester.pumpWidget(MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider<ShopComputerController?>.value(value: shop),
        ChangeNotifierProvider<AppearanceService>.value(value: appearance),
      ],
      child: ShopComputerGate(
        handover: FakeShopHandover(log),
        child: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.vinabike, brightness: brightness),
          home: ShopPrivateGate(
            location: '/hr/payroll',
            frame: (title, child) => Scaffold(body: child),
            builder: (_) => _Payroll(onBuilt: () => built++),
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    shop.dispose();
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('con un toque no se abre: ni siquiera se arma', (tester) async {
    await pump(tester);
    expect(find.text('Nóminas'), findsOneWidget);
    expect(find.text('Se abre con la huella de Aurora'), findsOneWidget);
    expect(built, 0);
    await captureFrame('delicado-claro');

    // Se confirma en su teléfono y sigue en lo mismo: nada la lleva a otra parte.
    await tester.tap(find.text('Pedir a su teléfono'));
    await settle(tester);
    expect(find.text('47'), findsOneWidget);
    expect(base.calls, contains('ask confirm aurora'));
    base.phone = const ShopAskState(state: 'approved');
    await tester.pump(const Duration(milliseconds: 1300));
    await settle(tester);
    expect(find.text('47'), findsNothing);
    expect(find.byKey(const ValueKey('monto')), findsOneWidget);
    expect(built, 1);
    expect(log, isEmpty);
    await end(tester);
  });

  testWidgets('con su contraseña también, y sigue en la misma página',
      (tester) async {
    await pump(tester, brightness: Brightness.dark);
    await captureFrame('delicado-oscuro');
    await tester.tap(find.text('Usar contraseña'));
    await settle(tester);
    await tester.enterText(
        find.byKey(const ValueKey('shop-password')), 'la clave');
    await tester.tap(find.byKey(const ValueKey('shop-password-enter')));
    await settle(tester);
    expect(find.byKey(const ValueKey('monto')), findsOneWidget);
    expect(log, isEmpty, reason: 'la cuenta es la misma');
    expect(shop.turn, 0);
    await end(tester);
  });

  testWidgets('un rato sin nadie con otra persona adentro: se tapa, no se bota',
      (tester) async {
    await pump(tester, confirmed: true);
    await tester.enterText(find.byKey(const ValueKey('monto')), '150000');
    idle = const Duration(minutes: 6);
    now = now.add(const Duration(minutes: 6));
    await tester.pump(const Duration(seconds: 31));
    await settle(tester);
    expect(find.text('Se abre con la huella de Aurora'), findsOneWidget);
    expect(find.text('150000').hitTestable(), findsNothing);

    idle = Duration.zero;
    await tester.tap(find.text('Pedir a su teléfono'));
    await settle(tester);
    base.phone = const ShopAskState(state: 'approved');
    await tester.pump(const Duration(milliseconds: 1300));
    await settle(tester);
    expect(find.text('150000').hitTestable(), findsOneWidget);
    expect(built, 1, reason: 'es la misma página, con lo que tenía');
    await end(tester);
  });

  testWidgets('en otro equipo, la página tal cual', (tester) async {
    await pump(tester, before: () => base.on = false);
    // Todavía no contestaba la base: no se alcanzó a ver nada.
    expect(find.byKey(const ValueKey('monto')), findsOneWidget);
    expect(find.text('Pedir a su teléfono'), findsNothing);
    await end(tester);
  });

  testWidgets('si el equipo no deja leer lo suyo, la página tal cual',
      (tester) async {
    await pump(tester, before: () {
      base.on = false;
      vault.broken = StateError('sin disco');
    });
    expect(find.byKey(const ValueKey('monto')), findsOneWidget);
    await end(tester);
  });

  testWidgets('al partir la app no se alcanza a ver lo que quedó abierto',
      (tester) async {
    await pump(tester, before: () => base.offline = true);
    expect(built, 0);
    expect(find.text('Pedir a su teléfono'), findsNothing,
        reason: 'todavía no se sabe de quién es la cuenta');
    base
      ..offline = false
      ..confirmedAt = opened
      ..how = ShopEntry.phone;
    await tester.pump(const Duration(seconds: 31));
    await settle(tester);
    expect(find.byKey(const ValueKey('monto')), findsOneWidget);
    await end(tester);
  });
}

class _Payroll extends StatefulWidget {
  const _Payroll({required this.onBuilt});

  final VoidCallback onBuilt;

  @override
  State<_Payroll> createState() => _PayrollState();
}

class _PayrollState extends State<_Payroll> {
  @override
  void initState() {
    super.initState();
    widget.onBuilt();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(40),
          child: TextField(key: ValueKey('monto')),
        ),
      );
}
