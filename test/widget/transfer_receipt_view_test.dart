import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/widgets/transfer_receipt_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_transfer_receipt_service.dart';
import '../support/frame_capture.dart';
import '../support/receipt_picture.dart';

const phone = Size(412, 915);

void main() {
  late FakeTransferReceiptService service;
  final picture = receiptPicture();

  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
  });

  setUp(() => service = FakeTransferReceiptService(
      reading: readingOf('Tomas Vera Diaz', 118300)));

  Future<TransferReceiptController> open(
    WidgetTester tester, {
    Size size = phone,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool compact = false,
    String? viewerId,
    VoidCallback? onOpenPayroll,
    VoidCallback? onExpenseForm,
    ValueChanged<NotedReceipt>? onSend,
    List<ReceiptMenuItem> menu = const [],
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final it = TransferReceiptController(
      service: service,
      load: () async =>
          (bytes: picture, name: 'comprobante.png', mimeType: 'image/png'),
    );
    addTearDown(it.dispose);
    await it.start();
    final view = TransferReceiptView(
      controller: it,
      onClose: () {},
      onOpenPayroll: onOpenPayroll,
      onExpenseForm: onExpenseForm,
      onSend: onSend,
      menu: menu,
      compact: compact,
      viewerId: viewerId,
      today: d(12, 28),
    );
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: compact ? SingleChildScrollView(child: view) : view,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return it;
  }

  Finder key(String name) => find.byKey(ValueKey('transfer-receipt-$name'));
  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  bool canPress(WidgetTester tester) =>
      tester
          .widget<InkWell>(
              find.descendant(of: key('note'), matching: find.byType(InkWell)))
          .onTap !=
      null;

  testWidgets('una sola calza: dice cuál, y un botón lo anota', (tester) async {
    await open(tester);
    expect(find.text('A Tomás Vera'), findsOneWidget);
    expect(find.text(r'$118.300'), findsOneWidget);
    expect(find.text('Hoy 12:32'), findsOneWidget);
    expect(find.text('Sueldo del 21 al 27 dic'), findsOneWidget);
    expect(find.text(r'Anotar $118.300'), findsOneWidget);
    // Lo demás está guardado: ni categorías ni otras opciones a la vista.
    expect(find.text('Categoría'), findsNothing);
    expect(find.text('Anticipo de sueldo'), findsNothing);

    await tap(tester, 'note');
    expect(service.notes, hasLength(1));
    expect(find.text('Pago anotado'), findsOneWidget);
    expect(find.text(r'$118.300 a Tomás Vera · hoy'), findsOneWidget);
    expect(find.text('Guardado'), findsOneWidget);
    expect(find.text('Por llegar'), findsOneWidget);
    expect(find.text('Listo'), findsOneWidget);
  });

  testWidgets('la que calza se cambia por otra, y ésta queda marcada',
      (tester) async {
    await open(tester);
    await tap(tester, 'option-wages:tomas-21');
    expect(find.text('Anticipo de sueldo'), findsOneWidget);
    await tap(tester, 'option-advance:tomas');
    expect(find.text('Anticipo de sueldo'), findsOneWidget);
    expect(find.text('Sueldo del 21 al 27 dic'), findsNothing);
    await tap(tester, 'note');
    expect(service.notes.single.option.key, 'advance:tomas');
  });

  testWidgets('entre varias no hay ninguna marcada y el botón espera',
      (tester) async {
    service.answer =
        sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]);
    await open(tester);
    expect(find.text('Recién terminada'), findsNothing);
    expect(find.text('Terminó un día antes'), findsOneWidget);
    expect(find.text('Terminó 8 días antes'), findsOneWidget);
    expect(canPress(tester), isFalse);
    await tap(tester, 'option-wages:tomas-14');
    expect(canPress(tester), isTrue);
    await tap(tester, 'note');
    expect(service.notes.single.option.key, 'wages:tomas-14');
  });

  testWidgets('un gasto: su categoría se elige ahí mismo', (tester) async {
    service.reading = readingOf('Ferretería El Clavo', 23980);
    await open(tester);
    expect(find.text('A Ferretería El Clavo'), findsOneWidget);
    expect(find.text('Un gasto'), findsOneWidget);
    expect(canPress(tester), isFalse);
    // Las que nadie ha usado, detrás de «Todas».
    expect(find.text('Seguros'), findsNothing);
    await tap(tester, 'all-accounts');
    expect(find.text('Seguros'), findsOneWidget);
    await tap(tester, 'account-insumos');
    expect(find.text('Seguros'), findsNothing);
    expect(canPress(tester), isTrue);
    await tap(tester, 'note');
    expect(service.notes.single.option.pays,
        {'kind': 'expense', 'account': 'insumos'});
  });

  testWidgets('ya anotado y sin comprobante: sólo se guarda la imagen',
      (tester) async {
    service.answer = sheetOf(registered: [
      RegisteredPayment(
        targetKind: 'expense_payment',
        targetId: 'pago',
        on: d(12, 28),
        what: RegisteredPaymentKind.wages,
        from: d(12, 21),
        to: d(12, 27),
        partyKind: ReceiptPartyKind.employee,
        partyId: 'tomas',
        names: const ['Tomás Vera'],
      ),
    ]);
    await open(tester);
    expect(find.text('Ya estaba anotado'), findsOneWidget);
    expect(find.text('Sin comprobante'), findsOneWidget);
    expect(find.text('Guardar el comprobante'), findsOneWidget);
    expect(find.textContaining('Anotar '), findsNothing);
    await tap(tester, 'note');
    expect(service.notes.single.option.pays['kind'], 'linked');
    expect(find.text('Comprobante guardado'), findsOneWidget);
  });

  testWidgets('el mismo comprobante otra vez dice quién lo anotó',
      (tester) async {
    service.answer = sheetOf(noted: anotado(fileId: 'imagen'));
    await open(tester);
    expect(find.text('Ya estaba anotado'), findsOneWidget);
    expect(find.textContaining('Bruno Soto · Hoy'), findsOneWidget);
    expect(key('note'), findsNothing);
    expect(key('undo'), findsNothing);
    expect(find.text('Listo'), findsOneWidget);
  });

  testWidgets('de otra cuenta: avisa y lleva al gasto con lo leído',
      (tester) async {
    service.reading = readingOf('Tomas Vera Diaz', 118300, own: false);
    var forms = 0;
    await open(tester, onExpenseForm: () => forms++);
    expect(find.text('No salió de la cuenta del taller'), findsOneWidget);
    await tap(tester, 'note');
    expect(forms, 1);
    expect(service.notes, isEmpty);

    await tap(tester, 'more');
    await tester.tap(find.text('Anotarlo igual'));
    await tester.pumpAndSettle();
    expect(find.text('No salió de la cuenta del taller'), findsNothing);
    await tap(tester, 'note');
    expect(service.notes, hasLength(1));
  });

  testWidgets('un sueldo que no está guardado lleva a Nóminas', (tester) async {
    service.reading = readingOf('Tomas Vera Diaz', 55000);
    var payroll = 0;
    await open(tester, onOpenPayroll: () => payroll++);
    expect(canPress(tester), isFalse);
    await tap(tester, 'option-payroll');
    expect(find.text('Abrir Nóminas'), findsOneWidget);
    await tap(tester, 'note');
    expect(payroll, 1);
    expect(service.notes, isEmpty);
  });

  testWidgets('se dice a quién fue cuando el nombre no se reconoce',
      (tester) async {
    service.reading = readingOf('J PEREZ EIRL', 164900);
    await open(tester);
    await tap(tester, 'option-expense');
    await tap(tester, 'parties');
    await tester.enterText(key('party-search'), 'rodad');
    await tester.pumpAndSettle();
    expect(find.text('Tomás Vera'), findsNothing);
    await tap(tester, 'party-rodados');
    expect(find.text('A Rodados del Sur'), findsOneWidget);
    // El nombre del banco sigue a la vista.
    expect(find.text('Hoy 12:32 · J PEREZ EIRL'), findsOneWidget);
    expect(find.text('Pedido 48213'), findsOneWidget);
  });

  testWidgets('deshacer lo devuelve a la pregunta', (tester) async {
    await open(tester);
    await tap(tester, 'note');
    await tap(tester, 'undo');
    expect(service.undone, ['anotado']);
    expect(find.text(r'Anotar $118.300'), findsOneWidget);
  });

  testWidgets('si no se pudo, lo dice y queda como estaba', (tester) async {
    service.noteProblem = TransferReceiptProblem.unknown;
    await open(tester);
    await tap(tester, 'note');
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(find.text(r'Anotar $118.300'), findsOneWidget);
    await tap(tester, 'note');
    expect(find.text('Pago anotado'), findsOneWidget);
  });

  testWidgets('la imagen que no subió se reintenta en su renglón',
      (tester) async {
    service.imageFails = true;
    await open(tester);
    await tap(tester, 'note');
    expect(find.text('Reintentar'), findsOneWidget);
    service.imageFails = false;
    await tap(tester, 'image-retry');
    expect(find.text('Guardado'), findsOneWidget);
    expect(service.notes, hasLength(1));
  });

  testWidgets('se le puede mandar a quien se le pagó, no a uno mismo',
      (tester) async {
    service.sendToUser = 'cuenta-de-tomas';
    NotedReceipt? sent;
    await open(tester, onSend: (receipt) => sent = receipt);
    await tap(tester, 'note');
    expect(find.text('Mandárselo a Tomás'), findsOneWidget);
    await tap(tester, 'done');
    expect(sent!.id, 'anotado');

    await open(tester, viewerId: 'cuenta-de-tomas', onSend: (_) {});
    await tap(tester, 'note');
    expect(find.text('Listo'), findsOneWidget);
  });

  testWidgets('el lector de pantalla dice cada cosa por separado',
      (tester) async {
    service.answer =
        sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]);
    await open(tester);
    await tap(tester, 'option-wages:tomas-21');
    expect(
      tester.getSemantics(key('option-wages:tomas-21')),
      matchesSemantics(
        label: 'Sueldo del 21 al 27 dic\nTerminó un día antes',
        hasCheckedState: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    expect(
      tester.getSemantics(find.text(r'Anotar $118.300')),
      matchesSemantics(
        label: r'Anotar $118.300',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
  });

  testWidgets('la imagen se abre en grande', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Ver el comprobante'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  group('cabe y se toca bien', () {
    for (final width in [320.0, 360.0, 412.0, 900.0]) {
      testWidgets('a $width con la letra grande', (tester) async {
        service.answer =
            sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]);
        await open(tester, size: Size(width, 700), textScale: 1.5);
        await tap(tester, 'others');
        await tap(tester, 'parties');
        expect(tester.takeException(), isNull);
        for (final name in ['others', 'option-wages:tomas-14', 'note']) {
          expect(tester.getSize(key(name)).height, greaterThanOrEqualTo(48));
        }
        await tester.scrollUntilVisible(key('option-wages:tomas-21'), -200,
            scrollable: find.byType(Scrollable).first);
        await tap(tester, 'option-wages:tomas-21');
        await tap(tester, 'note');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('capturas', () {
    for (final brightness in Brightness.values) {
      final tone = brightness == Brightness.dark ? '-oscuro' : '';
      testWidgets('teléfono$tone', (tester) async {
        final menu = <ReceiptMenuItem>[
          (
            label: 'Enviar por WhatsApp',
            icon: Icons.chat_outlined,
            onSelected: () {}
          ),
        ];
        service.sendToUser = 'cuenta-de-tomas';
        await open(tester, brightness: brightness, menu: menu, onSend: (_) {});
        await captureFrame('comprobante-uno$tone');
        await tap(tester, 'option-wages:tomas-21');
        await captureFrame('comprobante-otras$tone');
        await tap(tester, 'option-wages:tomas-21');
        await tap(tester, 'note');
        await captureFrame('comprobante-anotado$tone');

        service
          ..sendToUser = null
          ..answer =
              sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]);
        await open(tester, brightness: brightness, menu: menu);
        await captureFrame('comprobante-elegir$tone');

        service
          ..answer = sheetOf()
          ..reading = readingOf('Ferretería El Clavo', 23980);
        await open(tester, brightness: brightness, menu: menu);
        await captureFrame('comprobante-gasto$tone');

        service.reading = readingOf('Tomas Vera Diaz', 118300, own: false);
        await open(tester, brightness: brightness, menu: menu);
        await captureFrame('comprobante-otra-cuenta$tone');
      });
    }
  });
}
