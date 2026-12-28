import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_account_service.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_account_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_ali_account_service.dart';

void main() {
  final opened = <Uri>[];
  late AliAccountController controller;
  var readings = 0;
  setUp(() {
    opened.clear();
    readings = 0;
  });

  Future<void> pump(WidgetTester tester, FakeAliAccountService account,
      {bool phone = false}) async {
    tester.view
      ..physicalSize = phone ? const Size(384, 800) : const Size(1290, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = AliAccountController(
        service: account,
        onRead: () => readings++,
        every: const Duration(seconds: 4));
    addTearDown(controller.dispose);
    await controller.load();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: Brightness.light),
      home: Scaffold(
        body: Column(children: [
          AliAccountStrip(
            controller: controller,
            openLink: (url) async {
              opened.add(url);
              return true;
            },
          ),
        ]),
      ),
    ));
    await tester.pump();
  }

  String day(int days) =>
      DateTime.now().toUtc().add(Duration(days: days)).toIso8601String();

  testWidgets('sin conectar abre AliExpress y al volver se quita sola',
      (tester) async {
    final account =
        FakeAliAccountService({'state': 'none', 'can_connect': true});
    await pump(tester, account, phone: true);
    expect(find.text('Cuenta de AliExpress sin conectar'), findsOneWidget);
    expect(tester.getSize(find.byType(OutlinedButton)).height,
        greaterThanOrEqualTo(48));
    await tester.tap(find.text('Conectar'));
    await tester.pump();
    expect(opened.single.host, 'api-sg.aliexpress.com');
    expect(await controller.load(), isFalse, reason: 'Todavía no autoriza');
    account.answer = {'state': 'active', 'until': day(60), 'can_connect': true};
    expect(await controller.load(), isTrue, reason: 'Recién conectada');
    expect(await controller.load(), isFalse, reason: 'Se dice una vez');
    await tester.pump();
    expect(find.text('Conectar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sólo aparece cuando una persona tiene que hacer algo',
      (tester) async {
    for (final (answer, text) in [
      ({'state': 'active', 'until': day(40), 'can_connect': true}, null),
      ({'state': 'none', 'can_connect': false}, null),
      // Sin respuesta no se sabe: no se muestra nada.
      (null, null),
      (
        {'state': 'active', 'until': day(8), 'can_connect': true},
        'Cuenta de AliExpress: vence el '
      ),
      (
        {'state': 'ended', 'until': day(-1), 'can_connect': true},
        'Cuenta de AliExpress: venció el '
      ),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, FakeAliAccountService(answer));
      expect(find.byType(OutlinedButton),
          text == null ? findsNothing : findsOneWidget,
          reason: '$answer');
      if (text != null) {
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('Autorizar de nuevo'), findsOneWidget);
      }
    }
  });

  testWidgets('sin la clave de la aplicación lo dice y no abre nada',
      (tester) async {
    final account =
        FakeAliAccountService({'state': 'none', 'can_connect': true})
          ..refusal = 'Falta la clave de la aplicación de AliExpress';
    await pump(tester, account);
    await tester.tap(find.text('Conectar'));
    await tester.pump();
    expect(opened, isEmpty);
    expect(account.starts, 1);
    expect(find.text('Falta la clave de la aplicación de AliExpress'),
        findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNotNull);
  });

  testWidgets('sigue una lectura hasta que termina y avisa una vez',
      (tester) async {
    final account = FakeAliAccountService({
      'state': 'active',
      'until': day(40),
      'can_connect': true,
      'prices': true,
    });
    await pump(tester, account);
    expect(controller.reading, isFalse);
    account.afterReading = [
      {...account.answer!, 'reading': true},
      {...account.answer!, 'reading': true},
      {...account.answer!, 'read_at': '2026-12-28T10:50:00Z'},
    ];
    expect(await controller.readPrices(), isNull);
    expect(controller.reading, isTrue);
    expect(await controller.readPrices(), isNull);
    expect(account.reads, 1, reason: 'Mientras lee no se pide otra');
    expect(readings, 0);
    await tester.pump(const Duration(seconds: 4));
    expect(controller.reading, isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(controller.reading, isFalse);
    expect(readings, 1);
    final loads = account.loads;
    await tester.pump(const Duration(minutes: 1));
    expect(account.loads, loads, reason: 'Terminada, deja de preguntar');
    account.answer = {'state': 'none', 'can_connect': true};
    expect(await controller.readPrices(), 'AliExpress sin conectar');
  });
}
