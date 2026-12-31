import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/accounting/models/expense.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_attachment.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_bank_row.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_entry_check.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_line.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_link.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_payment.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_entry_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_sheet_page.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'package:vinabike_erp/shared/widgets/quick_access_expense_rail.dart';

import '../support/expense_app.dart';
import '../support/fake_expense_entry.dart';
import '../support/fake_expense_history.dart';
import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';

/// Anotar un gasto: lo que cambia a la vista, lo demás puesto (dueño,
/// 2026-12-29). Se guarda lo mismo que guardaba «Gastos Rápidos».
void main() {
  pinShopNow();
  setUpAll(ExpenseApp.prepare);

  late ExpenseApp app;
  late FakeExpenses expenses;
  late FakePurchases purchases;
  late List<String> opened;

  setUp(() {
    app = ExpenseApp();
    expenses = app.expenses;
    purchases = app.purchases;
    opened = app.opened;
  });

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder part(String name) => key('expense-entry-$name');
  Finder inside(Finder of, String text) =>
      find.descendant(of: of, matching: find.text(text));
  const settle = ExpenseApp.settle;

  Future<GoRouter> pumpPanel(WidgetTester tester,
          {Brightness brightness = Brightness.light}) =>
      app.pump(
        tester,
        const Scaffold(body: QuickAccessExpenseRail(embedded: true)),
        size: const Size(440, 900),
        brightness: brightness,
      );

  Future<void> write(WidgetTester tester, String field, String text) async {
    await tester.enterText(part(field), text);
    await settle(tester);
  }

  /// El folio se pide por la red de mentira, que necesita el reloj de verdad.
  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await settle(tester);
  }

  for (final brightness in Brightness.values) {
    testWidgets('capturas, ${brightness.name}', (tester) async {
      await pumpPanel(tester, brightness: brightness);
      await captureFrame('gastos-nuevo-1-vacio-${brightness.name}');
      expenses.check = (_) => const ExpenseEntryCheck(accountId: 'cuenta-7001');
      await write(tester, 'amount', '4950');
      await write(tester, 'what', 'Huincha aisladora');
      await write(tester, 'supplier', 'roble');
      await captureFrame('gastos-nuevo-2-proveedor-${brightness.name}');
      await tester.tap(find.text('Ferretería El Roble'));
      await settle(tester);
      await captureFrame('gastos-nuevo-3-listo-${brightness.name}');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('guarda lo mismo que «Gastos Rápidos» y queda lista para otro',
      (tester) async {
    await pumpPanel(tester);
    expect(expenses.allRead, 0, reason: 'no baja todos los gastos para abrir');
    expect(purchases.purchasesRead, 0);
    await write(tester, 'amount', '11900');
    await write(tester, 'what', 'Alicate');
    await write(tester, 'supplier', 'roble');
    await tester.tap(find.text('Ferretería El Roble'));
    await settle(tester);
    expect(part('document-number'), findsNothing, reason: 'una boleta va sola');
    await tester.tap(find.text('Efectivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transferencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Factura'));
    await tester.pumpAndSettle();
    await write(tester, 'document-number', '1234');
    expect(find.text(r'IVA $1.900'), findsOneWidget);
    expect(inside(part('method'), 'Transferencia'), findsOneWidget);
    expect(part('methods'), findsNothing, reason: 'elegido, se cierra');
    await press(tester, r'Registrar $11.900');

    final (expense, identity) = expenses.saved.single;
    expect(identity, isNotNull);
    expect(expense.tenantId, 'shop');
    expect(expense.expenseNumber, 'GTO-350');
    expect(expense.supplierId, 'p-ferreteria');
    expect(expense.supplierName, 'Ferretería El Roble');
    expect(expense.supplierRut, '76.111.111-1');
    expect(expense.documentType, ExpenseDocumentType.invoice);
    expect(expense.documentNumber, '1234');
    expect(expense.reference, '1234');
    expect(expense.notes, 'Alicate');
    expect(expense.postingStatus, ExpensePostingStatus.posted);
    expect(expense.paymentStatus, ExpensePaymentStatus.paid);
    expect(expense.totalAmount, 11900);
    expect(expense.subtotal.round(), 10000);
    expect(expense.taxAmount.round(), 1900);
    expect(expense.balance, 0);
    expect(expense.paymentMethodId, 'medio-transfer');
    expect(expense.paymentAccountId, 'plata-transfer');
    final line = expense.lines.single;
    expect(line.accountCode, '6205', reason: 'nadie dijo otra');
    expect(line.description, 'Alicate');
    expect(line.taxRate, 19);
    expect(line.total, 11900);

    // Lo guardado queda a la vista, y el formulario vacío.
    await captureFrame('gastos-nuevo-6-guardado-light');
    expect(find.text(r'Registrado · $11.900 · Alicate'), findsOneWidget);
    expect(find.text('Registrar'), findsOneWidget);
    expect(part('document-number'), findsNothing, reason: 'vuelve a boleta');
    expect(inside(part('method'), 'Efectivo'), findsOneWidget,
        reason: 'el medio no se hereda del anterior');
    await write(tester, 'amount', '500');
    expect(find.textContaining('Registrado'), findsNothing);
    await press(tester, r'Registrar $500');
    expect(expenses.saved, hasLength(2));
    expect(expenses.saved.last.$2, isNot(identity), reason: 'es otro gasto');
  });

  testWidgets(
      'la categoría se propone, se cambia en su sitio y manda la persona',
      (tester) async {
    expenses.check = (entry) => ExpenseEntryCheck(
        accountId: entry.text.contains('ámara') ? 'cuenta-5102' : null);
    await pumpPanel(tester);
    expect(inside(part('kind'), 'Suministros de Oficina'), findsOneWidget);
    await write(tester, 'what', 'Cámara 29');
    expect(
        inside(part('kind'), 'Repuestos de talleres locales'), findsOneWidget);
    await tester.tap(part('kind'));
    await tester.pumpAndSettle();
    await captureFrame('gastos-nuevo-4-categoria-light');
    // Las que más se usan, primero; los sueldos los anota la nómina.
    double top(String code) => tester.getTopLeft(part('account-$code')).dy;
    expect(top('6402'), lessThan(top('5102')));
    expect(top('5102'), lessThan(top('7001')));
    expect(top('7001'), lessThan(top('6201')));
    await tester.enterText(part('search'), 'luz');
    await tester.pumpAndSettle();
    expect(part('account-6402'), findsNothing);
    await tester.tap(part('account-6202-02'));
    await settle(tester);
    expect(part('search'), findsNothing);
    expect(inside(part('kind'), 'Luz'), findsOneWidget);
    await write(tester, 'what', 'Cámara 26');
    expect(inside(part('kind'), 'Luz'), findsOneWidget);
    await write(tester, 'amount', '38600');
    await press(tester, r'Registrar $38.600');
    final expense = expenses.saved.single.$1;
    expect(expense.lines.single.accountCode, '6202-02');
    expect(expense.categoryId, 'c-basicos',
        reason: 'la categoría sigue a la cuenta');
    // El siguiente no hereda la categoría del anterior.
    expect(inside(part('kind'), 'Suministros de Oficina'), findsOneWidget);
  });

  testWidgets('la fecha se cambia de dos toques', (tester) async {
    await pumpPanel(tester);
    expect(inside(part('date'), 'Hoy'), findsOneWidget);
    await tester.tap(part('date'));
    await tester.pumpAndSettle();
    await captureFrame('gastos-nuevo-5-fecha-light');
    await tester.tap(find.byTooltip('Mes anterior'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await settle(tester);
    expect(part('calendar'), findsNothing);
    final now = shopNow();
    final chosen = DateTime(now.year, now.month - 1, 15);
    await write(tester, 'amount', '1000');
    await press(tester, r'Registrar $1.000');
    expect(DateUtils.dateOnly(expenses.saved.single.$1.issueDate), chosen);
    expect(inside(part('date'), 'Hoy'), findsOneWidget);
  });

  testWidgets('un flete pregunta de qué compra es, sin detener a nadie',
      (tester) async {
    await pumpPanel(tester);
    expect(part('purchase'), findsNothing);
    await write(tester, 'amount', '12400');
    await write(tester, 'supplier', 'transportes');
    await tester.tap(find.text('Transportes del Sur').last);
    await settle(tester);
    expect(find.text(r'Registrar $12.400'), findsOneWidget,
        reason: 'la plantilla del proveedor dejaba el monto en cero');
    expect(inside(part('kind'), 'Gastos por Transporte'), findsOneWidget);
    expect(inside(part('purchase'), 'Elegir'), findsOneWidget);
    expect(purchases.purchasesRead, 0);
    await tester.ensureVisible(part('purchase'));
    await tester.tap(part('purchase'));
    await tester.pumpAndSettle();
    expect(purchases.purchasesRead, 1);
    await captureFrame('gastos-nuevo-7-compra-light');
    await tester.tap(part('purchase-compra-1'));
    await settle(tester);
    expect(inside(part('purchase'), '8841 · Ciclo Norte'), findsOneWidget);
    await press(tester, r'Registrar $12.400');
    final link = expenses.links.single;
    expect(link.purchaseInvoiceId, 'compra-1');
    expect(link.linkKind, 'delivery');
    expect(link.allocatedAmount, 12400);
    expect(expenses.saved.single.$1.notes,
        'Entrega / transporte compra 8841 · Ciclo Norte');

    // Sin la compra también se registra.
    await write(tester, 'amount', '5000');
    await write(tester, 'supplier', 'transportes');
    await tester.tap(find.text('Transportes del Sur').last);
    await settle(tester);
    await press(tester, r'Registrar $5.000');
    expect(expenses.saved, hasLength(2));
    expect(expenses.links, hasLength(1));
  });

  testWidgets('«⋯» guarda lo que se usa a veces', (tester) async {
    await pumpPanel(tester);
    await tester.tap(part('more'));
    await tester.pumpAndSettle();
    await captureFrame('gastos-nuevo-8-opciones-light');
    expect(find.text('Guardar como plantilla'), findsOneWidget);
    await tester.tap(find.text('Es de una compra'));
    await settle(tester);
    expect(part('purchase-compra-1'), findsOneWidget,
        reason: 'quien lo pide va a elegirla');
    await tester.tap(part('more'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar «Arriendo»'));
    await settle(tester);
    expect(find.text(r'Registrar $420.000'), findsOneWidget);
    expect(find.text('Arriendo del mes'), findsOneWidget);
    expect(inside(part('kind'), 'Arriendo de Locales'), findsOneWidget);
    await tester.tap(part('more'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar la plantilla'), findsOneWidget);
    await tester.tap(find.text('Ver gastos'));
    await tester.pumpAndSettle();
    expect(opened, ['/accounting/expenses']);
  });

  testWidgets('avisa que ya está anotado y deja pasar', (tester) async {
    expenses.check = (entry) => ExpenseEntryCheck(
          noted: entry.total == 4950
              ? NotedExpense(
                  id: 'g-1',
                  number: 'GTO-349',
                  total: 4950,
                  day: DateTime(2026, 12, 28),
                  supplier: 'Ferretería El Roble')
              : null,
        );
    await pumpPanel(tester);
    await write(tester, 'amount', '4950');
    await write(tester, 'what', 'Huincha');
    expect(find.text('Ya está anotado'), findsOneWidget);
    await captureFrame('gastos-nuevo-9-repetido-light');
    expect(find.text(r'Registrar $4.950'), findsNothing);
    await press(tester, 'Registrar igual');
    expect(expenses.saved, hasLength(1));
  });

  testWidgets('lo escrito vuelve si el panel se cierra sin guardar',
      (tester) async {
    final router = await pumpPanel(tester);
    await write(tester, 'amount', '7000');
    await write(tester, 'what', 'Bolsas');
    await tester.pump(const Duration(seconds: 2));
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('La lista'), findsOneWidget);
    router.push(ExpenseApp.route);
    await tester.pumpAndSettle();
    await settle(tester);
    expect(find.text('Bolsas'), findsOneWidget);
    expect(find.text(r'Registrar $7.000'), findsOneWidget);
    await press(tester, r'Registrar $7.000');
    expect(expenses.saved, hasLength(1));
  });

  testWidgets(
      'si no se pudo guardar, lo escrito sigue y el intento es el mismo',
      (tester) async {
    await pumpPanel(tester);
    await write(tester, 'amount', '9000');
    await write(tester, 'what', 'Pintura');
    expenses.failsWith = StateError('sin conexión');
    await press(tester, r'Registrar $9.000');
    expect(find.text('Pintura'), findsOneWidget);
    expect(expenses.saved, isEmpty);
    expenses.failsWith = null;
    await press(tester, r'Registrar $9.000');
    expect(expenses.saved.single.$2, expenses.tried.first,
        reason: 'si el primero llegó, éste no crea otro');
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'en el teléfono es una página que se cierra al guardar, '
        '${brightness.name}', (tester) async {
      await app.pump(tester, const NewExpensePage(),
          size: const Size(412, 915), brightness: brightness);
      await captureFrame('gastos-nuevo-telefono-${brightness.name}');
      expect(find.byType(QuickAccessExpenseRail), findsOneWidget);
      await write(tester, 'amount', '2500');
      await press(tester, r'Registrar $2.500');
      expect(expenses.saved, hasLength(1));
      expect(find.text('La lista'), findsOneWidget);
    });
  }

  testWidgets('en la barra angosta el monto va solo en su línea',
      (tester) async {
    Finder typed() => find.descendant(
        of: part('amount'), matching: find.byType(EditableText));
    Future<void> widen(double width) async {
      tester.view.physicalSize =
          Size(width, 900) * tester.view.devicePixelRatio;
      await settle(tester);
    }

    await pumpPanel(tester);
    await write(tester, 'amount', '1190000');
    expect(tester.getTopRight(typed()).dx,
        lessThanOrEqualTo(tester.getTopLeft(part('read')).dx));

    await widen(266);
    await captureFrame('gastos-nuevo-8-barra-angosta-light');
    expect(tester.getSize(part('amount')).width, 266 - 32);
    expect(tester.getBottomLeft(part('read')).dy,
        lessThanOrEqualTo(tester.getTopLeft(typed()).dy));
    expect(find.bySemanticsLabel('Monto'), findsOneWidget);

    // El campo es el mismo: ni lo escrito ni el teclado se van.
    expect(tester.widget<EditableText>(typed()).controller.text, '1.190.000');
    expect(tester.widget<EditableText>(typed()).focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  // Con «Leer boleta» al lado, $1.250.000 se leía «$250.000» (2026-12-30).
  for (final (width, scale) in const [
    (375.0, 1.0),
    (390.0, 1.15),
    (390.0, 1.3),
    (412.0, 1.3),
  ]) {
    testWidgets('el monto se lee entero a ${width.toInt()} con letra $scale',
        (tester) async {
      await app.pump(tester, const NewExpensePage(),
          size: Size(width, 780), textScale: scale);
      await write(tester, 'amount', '12500000');
      final typed = tester
          .state<EditableTextState>(find.descendant(
              of: part('amount'), matching: find.byType(EditableText)))
          .renderEditable;
      final whole = TextPainter(
        text: typed.text,
        textDirection: TextDirection.ltr,
        textScaler: typed.textScaler,
      )..layout();
      expect(whole.width, lessThanOrEqualTo(typed.size.width));
    });
  }

  testWidgets('cabe con la letra grande en un teléfono chico', (tester) async {
    await app.pump(tester, const NewExpensePage(),
        size: const Size(360, 740), textScale: 1.3);
    await write(tester, 'amount', '11900');
    await tester.tap(find.text('Factura'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(part('method'));
    await tester.tap(part('method'));
    await tester.pumpAndSettle();
    expect(find.text('Transferencia'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('corregir', () {
    testWidgets('lo que no se toca queda como estaba', (tester) async {
      expenses.stored = fakeWrittenByHand();
      await app.pump(tester, const EditExpensePage(expenseId: 'g-9'),
          size: const Size(1100, 760));
      await captureFrame('gastos-corregir-computador-light');
      expect(inside(part('kind'), 'Cuenta que ya no está'), findsOneWidget);
      expect(inside(part('date'), 'mié 23 dic'), findsOneWidget,
          reason: 'a las 22:30 del taller era el 23');
      expect(find.text('Taller de la esquina'), findsOneWidget);
      expect(part('note'), findsNothing);
      await write(tester, 'amount', '8500');
      await press(tester, 'Guardar');
      final (expense, _) = expenses.saved.single;
      expect(expense.id, 'g-9');
      expect(expense.updatedAt, DateTime.utc(2026, 12, 24));
      expect(expense.totalAmount, 8500);
      expect(expense.supplierName, 'Taller de la esquina');
      expect(expense.supplierRut, '9.999.999-9');
      expect(expense.documentNumber, '1377');
      expect(expense.reference, '285274194');
      expect(expense.issueDate, DateTime.parse('2026-12-24T01:30:00Z'));
      expect(expense.paymentMethodId, 'medio-card_debit');
      expect(expense.categoryId, 'c-basicos');
      expect(expense.lines.single.id, 'l-9');
      expect(expense.lines.single.accountId, 'cuenta-vieja');
      expect(expense.lines.single.total, 8500);
      expect(expense.notes, 'Rayos');
      expect(find.text('La lista'), findsOneWidget);
    });

    testWidgets('lo que se cambia, se cambia en todas partes', (tester) async {
      expenses.stored = fakeWrittenByHand(reference: '1377');
      await app.pump(tester, const EditExpensePage(expenseId: 'g-9'),
          size: const Size(412, 915));
      await captureFrame('gastos-corregir-telefono-light');
      await write(tester, 'what', 'Rayos y niples');
      await write(tester, 'supplier', 'capri');
      await tester.tap(find.text('Almacén Capri'));
      await settle(tester);
      await tester.ensureVisible(part('kind'));
      await tester.tap(part('kind'));
      await tester.pumpAndSettle();
      await tester.enterText(part('search'), 'transporte');
      await tester.pumpAndSettle();
      await tester.tap(part('account-6402'));
      await settle(tester);
      await tester.ensureVisible(part('document-number'));
      await write(tester, 'document-number', '1400');
      await press(tester, 'Guardar');
      final (expense, _) = expenses.saved.single;
      expect(expense.notes, 'Rayos y niples');
      expect(expense.lines.single.description, 'Rayos y niples');
      expect(expense.supplierId, 'p-capri');
      expect(expense.supplierRut, isNull);
      expect(expense.lines.single.accountCode, '6402');
      expect(expense.categoryId, 'c-transporte');
      expect(expense.documentNumber, '1400');
      expect(expense.reference, '1400');
    });

    testWidgets('una nota aparte se sigue viendo y corrigiendo aparte',
        (tester) async {
      expenses.stored =
          fakeWrittenByHand(notes: 'Pagado por Beto', detail: 'Rayos');
      await app.pump(tester, const EditExpensePage(expenseId: 'g-9'),
          size: const Size(412, 915));
      expect(find.text('Pagado por Beto'), findsOneWidget);
      await write(tester, 'what', 'Niples');
      await press(tester, 'Guardar');
      final (expense, _) = expenses.saved.single;
      expect(expense.notes, 'Pagado por Beto');
      expect(expense.lines.single.description, 'Niples');
    });
  });

  group('La ficha', () {
    const freightText = 'Entrega / transporte compra 8841 · Ciclo Norte';
    const freightTitle = 'Flete compra 8841 · Ciclo Norte';
    Expense stored({
      ExpensePostingStatus posting = ExpensePostingStatus.posted,
      double paid = 12400,
      List<ExpensePayment>? payments,
      List<ExpenseAttachment> files = const [],
      String notes = freightText,
      String detail = freightText,
      String supplier = 'Transportes del Sur',
      String? supplierId = 'p-transportes',
      String account = 'Gastos por Transporte',
      String? document = '1377',
      String? reference = '1377',
      String? createdBy,
    }) =>
        Expense(
          id: 'g-3',
          tenantId: 'shop',
          expenseNumber: 'GTO-00199',
          supplierId: supplierId,
          supplierName: supplier,
          documentType: ExpenseDocumentType.receipt,
          documentNumber: document,
          reference: reference,
          issueDate: DateTime.parse('2026-12-24T01:30:00Z'),
          postingStatus: posting,
          paymentStatus: ExpensePaymentStatus.paid,
          totalAmount: 12400,
          subtotal: 12400,
          amountPaid: paid,
          notes: notes,
          createdBy: createdBy,
          lines: [
            ExpenseLine(
              id: 'l-3',
              tenantId: 'shop',
              expenseId: 'g-3',
              lineIndex: 0,
              accountId: 'cuenta-6402',
              accountCode: '6402',
              accountName: account,
              description: detail,
              quantity: 1,
              unitPrice: 12400,
              subtotal: 12400,
              taxRate: 0,
              taxAmount: 0,
              total: 12400,
            ),
          ],
          payments: payments ??
              [
                ExpensePayment(
                  expenseId: 'g-3',
                  paymentMethodId: 'medio-cash',
                  amount: 12400,
                  paymentDate: DateTime.parse('2026-12-24T01:30:00Z'),
                ),
              ],
          attachments: files,
        );

    const freight = ExpenseLink(
      tenantId: 'shop',
      expenseId: 'g-3',
      purchaseInvoiceId: 'compra-1',
      purchaseInvoiceNumber: '8841',
      purchaseSupplierName: 'Ciclo Norte',
      linkKind: 'delivery',
    );

    Finder fact(String label) => key('expense-fact-$label');
    const sheet = ExpenseSheetPage(expenseId: 'g-3');
    const computer = Size(1440, 700);
    const phone = Size(412, 915);

    for (final brightness in Brightness.values) {
      testWidgets('dice cada cosa una vez, ${brightness.name}', (tester) async {
        expenses
          ..stored = stored(files: const [
            ExpenseAttachment(
                expenseId: 'g-3',
                fileName: 'boleta-1377.jpg',
                fileUrl: 'shop/boleta-1377.jpg'),
          ])
          ..storedLinks = const [freight];
        for (final (name, size) in [
          ('computador', computer),
          ('telefono', phone)
        ]) {
          await app.pump(tester, sheet, size: size, brightness: brightness);
          await captureFrame('gastos-ficha-$name-${brightness.name}');
          expect(find.text(freightTitle), findsOneWidget);
          expect(find.textContaining(r'$12.400'), findsOneWidget);
          expect(inside(fact('Fecha'), 'miércoles 23 de diciembre'),
              findsOneWidget,
              reason: 'a las 22:30 del taller era el 23');
          expect(inside(fact('Pagado con'), 'Efectivo'), findsOneWidget);
          expect(inside(fact('Documento'), 'Boleta 1377'), findsOneWidget);
          expect(inside(fact('Categoría'), 'Gastos por Transporte'),
              findsOneWidget);
          expect(fact('Referencia'), findsNothing,
              reason: 'es el número de la boleta');
          expect(fact('Detalle'), findsNothing, reason: 'es lo que fue');
          expect(find.text('Contabilizar'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('lleva a lo que nombra', (tester) async {
      expenses
        ..stored = stored()
        ..storedLinks = const [freight];
      final router = await app.pump(tester, sheet, size: computer);
      for (final (label, route) in [
        ('Compra', '/purchases/compra-1'),
        ('Proveedor', '/purchases/suppliers/p-transportes'),
      ]) {
        await tester.tap(fact(label));
        await settle(tester);
        expect(opened.last, route);
        router.pop();
        await settle(tester);
      }
      await tester.tap(find.text('Corregir'));
      await settle(tester);
      expect(opened.last, '/accounting/expenses/g-3/edit');
    });

    testWidgets('eliminar dice qué se va y vuelve a la lista', (tester) async {
      expenses
        ..stored = stored()
        ..storedLinks = const [freight];
      await app.pump(tester, sheet, size: phone);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await captureFrame('gastos-ficha-eliminar-light');
      expect(find.text('$freightTitle · \$12.400'), findsOneWidget);
      expect(find.text('La compra 8841 · Ciclo Norte queda sin este flete.'),
          findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(expenses.deleted, isEmpty);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await tester.tap(key('expense-delete-confirm'));
      await settle(tester);
      expect(expenses.deleted, ['g-3']);
      expect(find.text('La lista'), findsOneWidget);
    });

    testWidgets('si no se pudo eliminar, lo dice y sigue ahí', (tester) async {
      expenses
        ..stored = stored()
        ..failsWith = Exception('sin permiso');
      await app.pump(tester, sheet, size: phone);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await tester.tap(key('expense-delete-confirm'));
      await settle(tester);
      expect(find.textContaining('No se pudo eliminar'), findsOneWidget);
      expect(find.text(freightTitle), findsOneWidget);
    });

    testWidgets('un sueldo se corrige en su nómina', (tester) async {
      expenses
        ..stored = stored(
          notes: 'Pago de salario: Ana Soto',
          detail: 'Ana Soto',
          supplier: 'Ana Soto',
          supplierId: null,
          account: 'Sueldo de Ana',
          document: null,
          reference: 'Sem 51 · 14 – 20 dic - NOM-00051',
        )
        ..payroll = 'nomina-51';
      await app.pump(tester, sheet, size: phone);
      await captureFrame('gastos-ficha-sueldo-light');
      expect(find.text('Corregir'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
      expect(inside(fact('Nómina'), 'Sem 51 · 14 – 20 dic - NOM-00051'),
          findsOneWidget);
      expect(fact('Documento'), findsNothing);
      await tester.tap(find.text('Corregir en Nómina'));
      await settle(tester);
      expect(opened.last, '/hr/payroll?voucher=nomina-51');
    });

    testWidgets('uno que nació del banco lleva a su movimiento',
        (tester) async {
      expenses
        ..stored = stored()
        ..bankRow = const ExpenseBankRow(id: 'movimiento-9');
      await app.pump(tester, sheet, size: phone);
      expect(find.text('Corregir'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
      await tester.tap(find.text('Ver en el banco'));
      await settle(tester);
      expect(opened.last, '/accounting/bank-reconciliation?row=movimiento-9');
    });

    testWidgets('lo que no es normal se ve: dos medios, saldo y borrador',
        (tester) async {
      ExpensePayment payment(String method, double amount, String at) =>
          ExpensePayment(
            expenseId: 'g-3',
            paymentMethodId: method,
            amount: amount,
            paymentDate: DateTime.parse(at),
          );
      expenses.stored = stored(
        posting: ExpensePostingStatus.draft,
        paid: 10000,
        detail: 'Dos cajas',
        payments: [
          payment('medio-cash', 6000, '2026-12-24T01:30:00Z'),
          payment('medio-transfer', 4000, '2026-12-28T00:00:00Z'),
        ],
      );
      await app.pump(tester, sheet, size: computer);
      await captureFrame('gastos-ficha-rara-light');
      expect(inside(fact('Pagado con'), r'Efectivo · $6.000'), findsOneWidget);
      expect(inside(fact('Pagado con'), r'Transferencia · $4.000 · 28 dic'),
          findsOneWidget);
      expect(inside(fact('Detalle'), 'Dos cajas'), findsOneWidget);
      expect(find.text(r'Falta $2.400'), findsOneWidget);
      expect(find.text('Borrador'), findsOneWidget);
      expect(find.text('Contabilizar'), findsOneWidget);
    });

    testWidgets('el flete que anotó otra persona no se ofrece cambiar',
        (tester) async {
      expenses.stored = stored(createdBy: 'otra');
      await app.pump(tester, sheet, size: phone, profile: fakeBuyer);
      expect(find.text('Lo anotó otra persona'), findsOneWidget);
      expect(find.text('Corregir'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
    });

    testWidgets('un gasto que ya no está lo dice', (tester) async {
      await app.pump(tester, sheet, size: phone);
      expect(find.text('Este gasto ya no está'), findsOneWidget);
    });

    testWidgets('cabe con la letra grande en un teléfono chico',
        (tester) async {
      expenses
        ..stored = stored()
        ..storedLinks = const [freight];
      await app.pump(tester, sheet, size: const Size(360, 700), textScale: 1.6);
      expect(tester.takeException(), isNull);
    });
  });
}
