import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_computer_gate.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_people_pill.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/workspace_shell_scope.dart';
import 'package:vinabike_erp/shared/widgets/workspace_tab_bar.dart';

import '../support/fake_shop_computer.dart';
import '../support/frame_capture.dart';

/// Los nombres arriba a la derecha y el cambio de una cuenta a otra con el ERP abierto.
/// Todo inventado.
void main() {
  // Martes 29 de diciembre, 11:20 en el taller.
  final now = DateTime.utc(2026, 12, 29, 14, 20);
  final opened = DateTime.utc(2026, 12, 29, 13, 43);

  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeShopVault vault;
  late FakeShopBase base;
  late FakeShopSessions sessions;
  late FakeShopHandover handover;
  late ShopComputerController shop;
  late List<String> log;

  ShopPerson person(String id, String name,
          {DateTime? since, DateTime? left, bool account = true}) =>
      ShopPerson(
        employeeId: 'e-$id',
        firstName: name,
        name: '$name Ejemplo',
        userId: account ? id : null,
        since: since,
        left: left,
      );

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1180, 640),
    Brightness brightness = Brightness.light,
    void Function()? before,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    vault = FakeShopVault(secret_: 'secreto');
    sessions = FakeShopSessions(vault)
      ..current = FakeShopSessions.session('aurora');
    base = FakeShopBase(now: () => now)
      ..caller = (() => sessions.current?.user.id)
      ..crew = [
        person('benito', 'Benito', since: opened),
        person('aurora', 'Aurora', since: opened),
        person('ciro', 'Ciro', since: opened, account: false),
        person('dalia', 'Dalia'),
      ]
      ..desk = 'aurora'
      ..how = ShopEntry.phone
      ..deskSince = opened
      ..confirmedAt = opened;
    base.inside['aurora'] = opened;
    log = [];
    handover = FakeShopHandover(log);
    before?.call();
    shop = ShopComputerController(
      gateway: base,
      vault: vault,
      sessions: sessions,
      deviceKey: () async => 'este-equipo',
      idleFor: () => Duration.zero,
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
        ChangeNotifierProvider<WorkspaceManager>(
          create: (_) => WorkspaceManager(sessionIdentity: 'nombres-prueba'),
        ),
      ],
      child: ShopComputerGate(
        handover: handover,
        child: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.pacific, brightness: brightness),
          home: const Scaffold(
            body: WorkspaceChromeStyle(
              data: WorkspaceChromeStyleData.vinabike,
              child: Column(children: [
                WorkspaceTabBar(),
                ShopAccountBand(),
                Expanded(child: _Erp()),
              ]),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> settle(WidgetTester tester, [int milliseconds = 400]) async {
    await tester.pump();
    await tester.pump(Duration(milliseconds: milliseconds));
    await tester.pump();
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    shop.dispose();
    // La última pregunta que estaba en camino.
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('dice de quién es la cuenta y quién más está', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('shop-people')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-switch-benito')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-switch-ciro')), findsNothing,
        reason: 'no tiene cuenta');
    expect(find.byKey(const ValueKey('shop-switch-dalia')), findsNothing,
        reason: 'no está');
    expect(find.byType(FilledButton), findsNothing);
    await captureFrame('arriba-claro');
    await end(tester);
  });

  testWidgets('en otro equipo no aparece nada', (tester) async {
    await pump(tester, before: () => base.on = false);
    expect(find.byKey(const ValueKey('shop-people')), findsNothing);
    expect(tester.getSize(find.byType(ShopPeoplePill)), Size.zero);
    await end(tester);
  });

  testWidgets('el menú: desde cuándo está, los demás, y cerrar',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('shop-people')));
    await settle(tester);
    expect(find.text('Desde 10:43'), findsNWidgets(2));
    expect(find.text('Cambiar'), findsOneWidget);
    expect(find.text('Dalia'), findsNothing);
    await captureFrame('arriba-menu');
    await tester.tap(find.text('Otra persona'));
    await settle(tester);
    expect(find.text('Dalia'), findsOneWidget);
    expect(find.text('Ciro'), findsNothing);

    await tester.tap(find.text('Cerrar el computador'));
    await settle(tester);
    expect(shop.covers, isTrue);
    expect(find.byKey(const ValueKey('shop-lock')), findsOneWidget);
    await end(tester);
  });

  testWidgets('cerrado y abierto por la misma persona: sigue como estaba',
      (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('escrito')), 'a medias');
    await shop.close();
    await settle(tester);
    expect(find.byKey(const ValueKey('escrito')).hitTestable(), findsNothing);
    await tester.tap(find.text('Aurora'));
    await settle(tester);
    expect(shop.covers, isFalse);
    expect(find.text('a medias'), findsOneWidget);
    expect(log, isEmpty, reason: 'la persona no cambió');
    expect(shop.turn, 0);
    await end(tester);
  });

  testWidgets('un toque a quien ya entró hoy: el ERP se arma de nuevo',
      (tester) async {
    await pump(tester, before: () {
      base.inside['benito'] = opened;
      vault.sessions['benito'] = 'guardada';
    });
    await tester.enterText(find.byKey(const ValueKey('escrito')), 'de Aurora');
    await tester.tap(find.byKey(const ValueKey('shop-switch-benito')));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(shop.computer.desk?.userId, 'benito');
    expect(log, [
      'deja aurora',
      'recoge aurora',
      'espera benito',
      'llega benito touch',
    ]);
    expect(find.text('de Aurora'), findsNothing);
    expect(find.byKey(const ValueKey('escrito')).hitTestable(), findsOneWidget);
    await end(tester);
  });

  testWidgets('a quien no ha entrado hoy se le pide en su teléfono, encima',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('shop-switch-benito')));
    await settle(tester);
    expect(find.text('47'), findsOneWidget);
    expect(find.text('Con la cámara'), findsOneWidget);
    // Detrás se sigue viendo el ERP, y no recibe el toque.
    expect(find.byKey(const ValueKey('escrito')), findsOneWidget);
    expect(find.byKey(const ValueKey('escrito')).hitTestable(), findsNothing);
    await captureFrame('cambiar-numero');

    await tester.tap(find.text('Volver'));
    await settle(tester);
    expect(find.text('47'), findsNothing);
    expect(find.byKey(const ValueKey('escrito')).hitTestable(), findsOneWidget);
    expect(shop.computer.desk?.userId, 'aurora');
    await end(tester);
  });

  testWidgets('lo que no vuelve solo se ve antes, y no se le pide a nadie',
      (tester) async {
    await pump(tester);
    handover.losing = ['Nuevo trabajo', 'Cuadro abierto'];
    await tester.tap(find.byKey(const ValueKey('shop-switch-benito')));
    await settle(tester);
    expect(find.text('Sin guardar de Aurora'), findsOneWidget);
    expect(find.text('Nuevo trabajo'), findsOneWidget);
    expect(base.asks, 0);
    await captureFrame('cambiar-sin-guardar');

    await tester.tap(find.byKey(const ValueKey('shop-losing-main')));
    await settle(tester);
    expect(find.text('Sin guardar de Aurora'), findsNothing);
    expect(base.asks, 0);
    expect(log, isEmpty);

    await tester.tap(find.byKey(const ValueKey('shop-switch-benito')));
    await settle(tester);
    await tester.tap(find.text('Cambiar a Benito igual'));
    await settle(tester);
    expect(base.asks, 1);
    expect(find.text('47'), findsOneWidget);
    await end(tester);
  });

  testWidgets('la cuenta de alguien que ya se fue: la franja ofrece el cambio',
      (tester) async {
    await pump(tester, before: () {
      final left = DateTime.utc(2026, 12, 29, 14, 5);
      base.crew = [
        person('benito', 'Benito', since: opened),
        person('aurora', 'Aurora', left: left),
      ];
    });
    expect(shop.wrongAccount, isTrue);
    expect(find.textContaining('salió 11:05 · está Benito', findRichText: true),
        findsOneWidget);
    await captureFrame('cuenta-ajena-claro');
    await tester.tap(find.text('Cambiar a Benito'));
    await settle(tester);
    expect(base.asks, 1);
    await end(tester);

    await pump(tester, brightness: Brightness.dark, before: () {
      base.crew = [
        person('ciro', 'Ciro', since: opened, account: false),
        person('aurora', 'Aurora', left: DateTime.utc(2026, 12, 29, 14, 5)),
      ];
    });
    // Queda alguien que no tiene cuenta: se dice, y no se ofrece lo que no se puede.
    expect(
        find.textContaining('está Ciro', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-band-change')), findsNothing);
    await captureFrame('cuenta-ajena-oscuro');
    await end(tester);
  });

  testWidgets('en la ventana más angosta del escritorio no se sale nada',
      (tester) async {
    await pump(tester, size: const Size(900, 600), before: () {
      base.crew = [
        for (final name in ['Benito', 'Aurora', 'Dalia', 'Elena', 'Fabián'])
          person(name.toLowerCase(), name, since: opened),
      ];
    });
    expect(tester.takeException(), isNull);
    // Tres al lado; el resto, en el menú.
    expect(find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith('shop-switch-');
    }), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('shop-people')));
    await settle(tester);
    expect(find.text('Cambiar'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await end(tester);
  });
}

class _Erp extends StatelessWidget {
  const _Erp();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(40),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 420,
            child: TextField(
              key: ValueKey('escrito'),
              decoration: InputDecoration(labelText: 'Observaciones'),
            ),
          ),
        ),
      );
}
