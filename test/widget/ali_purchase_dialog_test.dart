import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_purchase_dialog.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_ali_account_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Traer una compra de AliExpress por el número de uno de sus pedidos. Los
/// números son inventados.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  const reading = {'number': '8100000000001234', 'state': 'reading'};
  const ready = {
    'number': '8100000000001234',
    'state': 'ready',
    'order': {
      'id': 'pedido-ae',
      'ref': 'AE131226',
      'total': '64000.00',
      'lines': [
        {'description': 'Pastilla', 'product_id': 'p1'},
        {'description': 'Freno', 'product_id': null},
      ],
    },
  };
  final number = find.byKey(const ValueKey('ali-purchase-number'));
  final bring = find.byKey(const ValueKey('ali-purchase-follow'));

  late FakeAliAccountService account;
  String? opened;
  setUp(() {
    account = FakeAliAccountService({'state': 'active'});
    opened = null;
  });

  Future<void> pump(WidgetTester tester,
      {bool phone = false, Brightness brightness = Brightness.light}) async {
    tester.view
      ..physicalSize = phone ? const Size(384, 800) : const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                opened = await showAliPurchaseDialog(context, service: account),
            child: const Text('Traer una compra'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Traer una compra'));
    await tester.pumpAndSettle();
  }

  testWidgets('se espera la lectura y se abre la compra', (tester) async {
    account.purchases = [reading, reading, ready];
    await pump(tester);
    await captureFrame('traer-compra');
    await tester.enterText(number, '8100000000001234');
    await tester.tap(bring);
    await tester.pump();
    expect(account.followed, ['8100000000001234']);
    expect(find.text('Leyendo la compra'), findsOneWidget);
    await tester.tap(bring, warnIfMissed: false);
    expect(account.followed, hasLength(1), reason: 'no se pide dos veces');
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Leyendo la compra'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('\$64.000'), findsOneWidget);
    expect(
        find.text('AE131226 · 2 productos · 1 por reconocer'), findsOneWidget);
    await captureFrame('traer-compra-lista');
    await tester.tap(find.byKey(const ValueKey('ali-purchase-open')));
    await tester.pumpAndSettle();
    expect(opened, 'pedido-ae');
  });

  testWidgets('se pega el enlace del pedido y se trae de una vez',
      (tester) async {
    const copied = 'https://www.aliexpress.com/p/order/detail.html'
        '?orderId=8100000000001234';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, Object?>{'text': copied}
          : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    account.purchases = [ready];
    await pump(tester, phone: true, brightness: Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('ali-purchase-paste')));
    await tester.pumpAndSettle();
    expect(account.followed, [copied]);
    expect(find.text('Abrir la compra'), findsOneWidget);
    await captureFrame('traer-compra-tel-oscuro');
    await tester.tap(find.byKey(const ValueKey('ali-purchase-close')));
    await tester.pumpAndSettle();
    expect(opened, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dice por qué no viene, y se puede intentar otro número',
      (tester) async {
    account.refusal = 'Ese número no es un pedido de la cuenta conectada';
    await pump(tester);
    await tester.enterText(number, '1005000000000001');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Ese número no es un pedido de la cuenta conectada'),
        findsOneWidget);

    account
      ..refusal = null
      ..purchases = [
        {'number': '8100000000001234', 'state': 'unpaid'},
      ];
    await tester.enterText(number, '8100000000001234');
    await tester.tap(bring);
    await tester.pumpAndSettle();
    expect(find.text('Sin pagar todavía'), findsOneWidget);
    expect(find.text('Abrir la compra'), findsNothing);
  });

  testWidgets('si se demora deja de esperar y no queda pegado', (tester) async {
    account.purchases = [reading];
    await pump(tester);
    await tester.enterText(number, '8100000000001234');
    await tester.tap(bring);
    for (var i = 0; i < 62; i++) {
      await tester.pump(const Duration(seconds: 3));
    }
    expect(find.text('AliExpress se está demorando'), findsOneWidget);
    expect(find.text('Traer'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
