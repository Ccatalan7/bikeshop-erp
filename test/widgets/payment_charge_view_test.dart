import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/pages/invoice_payment_page.dart';
import 'package:vinabike_erp/modules/sales/widgets/payment_charge_view.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

PaymentMethod _method(String code, String name,
        {bool number = false, bool iva = false, bool card = false}) =>
    PaymentMethod(
      id: code,
      tenantId: 't',
      code: code,
      name: name,
      accountId: 'a',
      requiresReference: number,
      defaultTaxTreatment: iva ? TaxTreatment.taxIncluded : TaxTreatment.noTax,
      paymentInstrument:
          card ? PaymentCardInstrument.debit : PaymentCardInstrument.unknown,
    );

/// En el orden en que los guarda el taller, que no es el de uso.
final _methods = [
  _method('cash', 'Efectivo'),
  _method('transfer', 'Transferencia', number: true),
  _method('check', 'Cheque', number: true),
  _method('card_debit', 'Tarjeta de débito', iva: true, card: true),
  _method('mercadopago', 'MercadoPago', number: true, iva: true),
  _method('card_credit', 'Tarjeta de crédito', iva: true, card: true),
];

/// Como `PaymentForm`: guarda lo elegido y vuelve a dibujar.
class _Host extends StatefulWidget {
  const _Host({required this.invoice, this.chosen});

  final Invoice invoice;
  final String? chosen;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final _amount = TextEditingController(
      text: widget.invoice.amountDue.round() == 18000
          ? '18.000'
          : '${widget.invoice.amountDue.round() ~/ 1000}.000');
  final _reference = TextEditingController();
  PaymentMethod? _method;
  bool _iva = false;
  int charged = 0;

  @override
  void initState() {
    super.initState();
    _method = _methods.where((m) => m.code == widget.chosen).firstOrNull;
    _iva = _method?.defaultTaxTreatment == TaxTreatment.taxIncluded;
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = PaymentChargeView(
      balance: widget.invoice.amountDue,
      total: widget.invoice.total,
      amount: int.tryParse(_amount.text.replaceAll('.', '')),
      amountController: _amount,
      methods: _methods,
      method: _method,
      includesIva: _iva,
      date: DateTime.now(),
      referenceController: _reference,
      isSaving: false,
      onMethod: (method) => setState(() {
        _method = method;
        _iva = method.defaultTaxTreatment == TaxTreatment.taxIncluded;
      }),
      onIva: (value) => setState(() => _iva = value),
      onDate: () {},
      onSubmit: () => setState(() => charged++),
    );
    return InvoiceChargeLayout(
        invoice: widget.invoice, onBack: () {}, form: view);
  }
}

Invoice _invoice({double paid = 0, double total = 18000}) => Invoice(
      id: 'i',
      tenantId: 't',
      invoiceNumber: 'FV-00902',
      customerName: 'Marta Soto',
      date: DateTime(2026, 12, 28),
      status: InvoiceStatus.confirmed,
      total: total,
      paidAmount: paid,
      balance: total - paid,
      items: [
        InvoiceItem(
            productName: 'Regulación de frenos',
            quantity: 1,
            unitPrice: 4000,
            lineTotal: 4000,
            isService: true),
        InvoiceItem(
            productName: 'Cámara 700 x 28/38, válvula francesa',
            quantity: 2,
            unitPrice: 7000,
            lineTotal: 14000),
      ],
    );

Future<void> _pump(WidgetTester tester, Widget child,
    {Size size = const Size(400, 860),
    Brightness brightness = Brightness.light,
    double text = 1}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.resolve(
        preset: AppearancePresets.all.first, brightness: brightness),
    builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: app!),
    home: Scaffold(body: SafeArea(child: child)),
  ));
  await tester.pumpAndSettle();
}

final _submit = find.byKey(const ValueKey('payment-charge-submit'));
Finder _tile(String code) =>
    find.byKey(ValueKey('payment-charge-method-$code'));
int _charged(WidgetTester tester) =>
    tester.state<_HostState>(find.byType(_Host)).charged;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await prepareFrameCapture();
  });

  test('a la vista van los cuatro de siempre, en el orden en que se usan', () {
    final (:shown, :others) = chargeMethods(_methods);
    expect(shown.map((m) => m.code),
        ['card_debit', 'cash', 'transfer', 'card_credit']);
    expect(others.map((m) => m.code), ['check', 'mercadopago']);
    expect(shown.map(chargeMethodName),
        ['Débito', 'Efectivo', 'Transferencia', 'Crédito']);
    // Un taller con otros medios los ve todos, con su nombre.
    final own = [
      _method('a', 'Vale'),
      _method('b', 'Tarjeta de Crédito/Débito')
    ];
    expect(chargeMethods(own).shown, own);
    expect(chargeMethodName(own.last), 'Tarjeta de Crédito/Débito');
  });

  testWidgets('no viene un medio elegido, y sin elegir no se cobra',
      (tester) async {
    await _pump(tester, _Host(invoice: _invoice()));
    await captureFrame('cobrar-1-telefono-light');
    await tester.tap(_submit, warnIfMissed: false);
    await tester.pump();
    expect(_charged(tester), 0);
    await tester.tap(_tile('card_debit'));
    await tester.pumpAndSettle();
    // El IVA lo decide el medio, y se dice.
    expect(find.text('Fecha de hoy · IVA \$2.874'), findsOneWidget);
    await captureFrame('cobrar-2-telefono-light');
    await tester.tap(find.text('Cobrar \$18.000'));
    expect(_charged(tester), 1);
  });

  testWidgets('una transferencia pide su número antes de cobrar',
      (tester) async {
    await _pump(tester, _Host(invoice: _invoice()));
    await tester.tap(_tile('transfer'));
    await tester.pumpAndSettle();
    await tester.tap(_submit);
    await tester.pumpAndSettle();
    expect(_charged(tester), 0);
    expect(find.text('Falta el número'), findsOneWidget);
    await captureFrame('cobrar-3-transferencia-light');
    await tester.enterText(
        find.byKey(const ValueKey('payment-charge-reference')), '01236');
    await tester.pumpAndSettle();
    expect(find.text('Falta el número'), findsNothing);
    await tester.tap(_submit);
    expect(_charged(tester), 1);
  });

  testWidgets('un abono dice cuánto queda debiendo, y de más no se cobra',
      (tester) async {
    await _pump(tester, _Host(invoice: _invoice(), chosen: 'cash'));
    final amount = find.byKey(const ValueKey('payment-charge-amount'));
    await tester.enterText(amount, '10000');
    await tester.pumpAndSettle();
    expect(find.text('10.000'), findsOneWidget);
    expect(find.text('Queda debiendo \$8.000'), findsOneWidget);
    await captureFrame('cobrar-4-abono-light');
    await tester.enterText(amount, '20000');
    await tester.pumpAndSettle();
    expect(find.text('Debe \$18.000'), findsOneWidget);
    await tester.tap(_submit, warnIfMissed: false);
    expect(_charged(tester), 0);
    await tester.tap(find.text('Todo'));
    await tester.pumpAndSettle();
    expect(find.text('Cobrar \$18.000'), findsOneWidget);
  });

  testWidgets('lo que casi nunca cambia se abre en una línea', (tester) async {
    await _pump(tester, _Host(invoice: _invoice(), chosen: 'card_debit'));
    expect(find.text('Lleva IVA'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('payment-charge-details')));
    await tester.pumpAndSettle();
    await captureFrame('cobrar-5-abierto-light');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Fecha de hoy · sin IVA'), findsOneWidget);
    await tester.tap(find.text('Otro medio'));
    await tester.pumpAndSettle();
    expect(find.text('Cheque'), findsOneWidget);
  });

  testWidgets('lo ya abonado se dice', (tester) async {
    await _pump(tester, _Host(invoice: _invoice(paid: 10000, total: 28000)),
        brightness: Brightness.dark);
    expect(find.text('Falta · abonó \$10.000 de \$28.000'), findsOneWidget);
    expect(find.text('−\$10.000'), findsOneWidget);
    await captureFrame('cobrar-6-telefono-dark');
  });

  for (final brightness in Brightness.values) {
    testWidgets('en el computador usa todo el ancho · ${brightness.name}',
        (tester) async {
      await _pump(tester, _Host(invoice: _invoice(), chosen: 'card_debit'),
          size: const Size(1120, 640), brightness: brightness);
      final left = tester.getRect(_submit);
      expect(tester.getRect(find.text('Total').last).left,
          greaterThan(left.right));
      await captureFrame('cobrar-7-computador-${brightness.name}');
    });
  }

  for (final size in const [Size(320, 700), Size(500, 700), Size(760, 700)]) {
    testWidgets('cabe a ${size.width.toInt()} con letra grande',
        (tester) async {
      await _pump(tester, _Host(invoice: _invoice(), chosen: 'transfer'),
          size: size, text: 1.6);
      expect(tester.takeException(), isNull);
      for (final code in const ['card_debit', 'cash']) {
        expect(tester.getSize(_tile(code)).height, greaterThanOrEqualTo(48));
      }
    });
  }

  // «Transferenci/a» en el celular y «Transfere/ncia» en el computador.
  for (final size in const [Size(360, 800), Size(384, 832), Size(992, 640)]) {
    testWidgets('ningún medio se parte en dos a ${size.width.toInt()}',
        (tester) async {
      await loadRealFonts();
      await _pump(tester, _Host(invoice: _invoice()), size: size);
      final heights = {
        for (final code in const [
          'card_debit',
          'cash',
          'transfer',
          'card_credit'
        ])
          tester.getSize(_tile(code)).height,
      };
      expect(heights, hasLength(1));
      final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.text('Transferencia'), matching: find.byType(RichText)));
      expect(paragraph.size.height, lessThan(30));
    });
  }

  testWidgets('si la barra ya dice «Cobrar», va qué factura y de quién',
      (tester) async {
    await _pump(
        tester,
        InvoiceChargeLayout(
            invoice: _invoice(paid: 18000),
            onBack: () {},
            form: null,
            barSaysIt: true));
    expect(find.text('Cobrar'), findsNothing);
    expect(find.text('FV-00902'), findsOneWidget);
    expect(find.text('Marta Soto'), findsOneWidget);
  });

  testWidgets('pagada: no hay nada que cobrar', (tester) async {
    await _pump(
        tester,
        InvoiceChargeLayout(
            invoice: _invoice(paid: 18000), onBack: () {}, form: null));
    expect(find.text('Pagada · \$18.000'), findsOneWidget);
    expect(_submit, findsNothing);
  });
}
