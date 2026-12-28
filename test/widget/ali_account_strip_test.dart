import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_account_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_ali_account_service.dart';

void main() {
  final opened = <Uri>[];
  setUp(opened.clear);

  Future<void> pump(WidgetTester tester, FakeAliAccountService account,
      {bool phone = false}) async {
    tester.view
      ..physicalSize = phone ? const Size(384, 800) : const Size(1290, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: Brightness.light),
      home: Scaffold(
        body: Column(children: [
          AliAccountStrip(
            service: account,
            openLink: (url) async {
              opened.add(url);
              return true;
            },
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    expect(opened.single.host, 'api-sg.aliexpress.com');
    account.answer = {
      'state': 'active',
      'until': day(60),
      'can_connect': true,
    };
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Conectar'), findsNothing);
    expect(find.text('AliExpress conectado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sólo aparece cuando una persona tiene que hacer algo',
      (tester) async {
    await pump(
        tester,
        FakeAliAccountService({
          'state': 'active',
          'until': day(40),
          'can_connect': true,
        }));
    expect(find.byType(OutlinedButton), findsNothing);
    for (final (answer, text) in [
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
      expect(find.textContaining(text), findsOneWidget);
      expect(find.text('Autorizar de nuevo'), findsOneWidget);
    }
    for (final answer in [
      {'state': 'none', 'can_connect': false},
      null,
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, FakeAliAccountService(answer));
      expect(find.byType(OutlinedButton), findsNothing,
          reason: 'Quien no la conecta, o sin respuesta, no ve nada');
    }
  });

  testWidgets('sin la clave de la aplicación lo dice y no abre nada',
      (tester) async {
    final account =
        FakeAliAccountService({'state': 'none', 'can_connect': true})
          ..refusal = 'Falta la clave de la aplicación de AliExpress';
    await pump(tester, account);
    await tester.tap(find.text('Conectar'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(account.starts, 1);
    expect(find.text('Falta la clave de la aplicación de AliExpress'),
        findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNotNull);
  });
}
