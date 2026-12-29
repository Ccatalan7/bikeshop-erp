import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/widgets/supplier_advances_strip.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_transfer_service.dart';
import 'package:vinabike_erp/modules/purchases/widgets/supplier_advances_to_use.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_supplier_dues_gateway.dart';
import '../support/fake_supplier_transfer_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

class _Transfers extends FakeSupplierTransferGateway {
  _Transfers() : super(const {});

  final List<String> used = [];

  @override
  Future<Object?> use(String advanceId, String? invoiceId) async {
    used.add('$advanceId $invoiceId');
    return _advance(advanceId);
  }

  @override
  Future<Object?> undo(String advanceId) async {
    await super.undo(advanceId);
    return {..._advance(advanceId), 'voided': true};
  }
}

Map<String, Object?> _advance(String id,
        {int amount = 119000, String? bankOn, String source = 'bank'}) =>
    {
      'id': id,
      'supplier_id': 'norte',
      'amount': amount,
      'on': '2026-12-23',
      'source': source,
      'ref': '400123',
      'by': 'Alex',
      if (bankOn != null) 'bank_on': bankOn,
    };

/// Lo transferido a un proveedor se ve donde alguien podría pagarlo de nuevo:
/// en su chat y al pagar una compra.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeSupplierDuesGateway dues;
  late _Transfers transfers;

  setUp(() {
    dues = FakeSupplierDuesGateway([], advances: [_advance('uno')]);
    transfers = _Transfers()..onUndone = () => dues.advances = [];
    SupplierDuesService.shared = SupplierDuesService(gateway: dues);
    SupplierTransferService.shared = SupplierTransferService(
        gateway: transfers, onChanged: () => SupplierDuesService.shared.load());
  });

  tearDown(() {
    SupplierDuesService.shared = SupplierDuesService();
    SupplierTransferService.shared = SupplierTransferService();
  });

  Future<void> pump(WidgetTester tester, Widget child,
      {double width = 412,
      Brightness brightness = Brightness.light,
      double textScale = 1}) async {
    tester.view.physicalSize = Size(width, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(body: Column(children: [child])),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'en su chat dice cuánto y se puede deshacer: ${brightness.name}',
        (tester) async {
      await pump(
        tester,
        SupplierAdvancesStrip(
          supplierId: 'norte',
          compact: true,
          now: DateTime.utc(2026, 12, 29, 15),
        ),
        brightness: brightness,
      );
      expect(find.text('Transferido · falta la compra'), findsOneWidget);
      expect(
          find.textContaining(r'$119.000 · 23 de diciembre · del banco',
              findRichText: true),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('supplier-advances-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(r'$119.000 · 400123'), findsOneWidget);
      await captureFrame('chat-transferido-${brightness.name}');
      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();
      expect(transfers.undone, ['uno']);
      expect(find.text('Transferencia deshecha'), findsOneWidget);
      expect(find.text('Transferido · falta la compra'), findsNothing);
    });
  }

  testWidgets('la que ya mostró la cartola no se deshace desde ahí',
      (tester) async {
    dues.advances = [_advance('uno', bankOn: '2026-12-24')];
    await pump(tester,
        const SupplierAdvancesStrip(supplierId: 'norte', compact: true));
    await tester.tap(find.byKey(const ValueKey('supplier-advances-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('en la cartola'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('sin nada, o de otro proveedor, no ocupa lugar', (tester) async {
    await pump(tester, const SupplierAdvancesStrip(supplierId: 'sur'));
    expect(find.text('Transferido · falta la compra'), findsNothing);
    expect(tester.getSize(find.byType(SupplierAdvancesStrip)).height, 0);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'al pagar una compra se usa en vez de pagar otra vez: '
        '${brightness.name}', (tester) async {
      dues.advances = [
        _advance('uno'),
        _advance('dos', amount: 23800, source: 'cash'),
      ];
      var closed = false;
      await pump(
        tester,
        Padding(
          padding: const EdgeInsets.all(16),
          child: SupplierAdvancesToUse(
            supplierId: 'norte',
            invoiceId: 'compra-1',
            onUsed: () => closed = true,
          ),
        ),
        brightness: brightness,
        textScale: brightness == Brightness.dark ? 1.3 : 1,
      );
      expect(find.text('Transferencias sin compra'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('pago-ya-transferido-${brightness.name}');
      await tester.tap(find.byKey(const ValueKey('supplier-advance-use-dos')));
      await tester.pumpAndSettle();
      expect(transfers.used, ['dos compra-1']);
      expect(closed, isTrue);
    });
  }

  test('la base contesta con lo que faltaba o con la compra ya pagada', () {
    final paid = SupplierTransferAnswer.fromMap({
      'paid': {
        'id': 'c1',
        'number': '801',
        'on': '2026-12-20',
        'amount': 59500,
      },
    })!;
    expect(paid.advance, isNull);
    expect(paid.paid!.number, '801');
    final noted = SupplierTransferAnswer.fromMap(_advance('uno'))!;
    expect(noted.advance!.amount, 119000);
    expect(noted.advance!.on, DateTime(2026, 12, 23));
    expect(SupplierTransferAnswer.fromMap({'raro': 1}), isNull);
  });
}
