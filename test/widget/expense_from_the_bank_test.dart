import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/models/expense.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_bank_row.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_detail_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_entry_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_form_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_list_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_sheet_page.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/expense_app.dart';
import '../support/fake_change_history_service.dart';
import '../support/fake_expense_entry.dart';
import '../support/fake_expense_history.dart';
import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';

/// Un gasto que pagó un movimiento del banco no se podía corregir: guardar
/// contestaba un error en inglés, y eliminarlo dejaba el movimiento suelto (R-269).
/// El monto, el medio y la fecha son del banco.
void main() {
  pinShopNow();
  setUpAll(ExpenseApp.prepare);

  late ExpenseApp app;
  late FakeExpenses expenses;

  setUp(() {
    app = ExpenseApp();
    expenses = app.expenses..stored = fakePaidByBank();
  });

  const computer = Size(1440, 760);
  const phone = Size(412, 915);
  const movement = '/accounting/bank-reconciliation?row=movimiento-9';
  const born = ExpenseBankRow(
    id: 'movimiento-9',
    text: 'PAGO ELECTRICIDAD VALLE 0042',
    canCorrect: true,
    canRemove: true,
  );
  const shared = ExpenseBankRow(
    id: 'movimiento-9',
    text: 'TRANSF CUENTAS DEL LOCAL',
    others: [
      (what: 'Agua de noviembre', amount: 18200),
      (what: 'Gas del taller', amount: 9900),
    ],
    canCorrect: true,
    canRemove: true,
  );
  const linked = ExpenseBankRow(
    id: 'movimiento-9',
    text: 'PAGO ELECTRICIDAD VALLE 0042',
    isBorn: false,
    canCorrect: true,
    canRemove: true,
  );

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder fact(String label) => key('expense-fact-$label');
  Finder part(String name) => key('expense-entry-$name');
  Finder inside(Finder of, String text) =>
      find.descendant(of: of, matching: find.text(text));
  const settle = ExpenseApp.settle;

  group('la ficha', () {
    const sheet = ExpenseSheetPage(expenseId: 'g-8');

    for (final brightness in Brightness.values) {
      testWidgets(
          'dice de qué movimiento salió y lo corrige, ${brightness.name}',
          (tester) async {
        expenses
          ..stored = fakePaidByBank(account: '6202-02')
          ..bankRow = born;
        FakeChangeHistoryService.use(
          FakeChangeHistoryService(changes: {
            'g-8': changesFrom([
              changeMap('category', shopNow(),
                  before: 'Gastos Varios',
                  after: 'Luz',
                  actor: personActor('Vera Ejemplo')),
            ]),
          }),
          addTearDown,
        );
        for (final (name, size) in [
          ('computador', computer),
          ('telefono', phone)
        ]) {
          await app.pump(tester, sheet, size: size, brightness: brightness);
          await captureFrame('gastos-banco-ficha-$name-${brightness.name}');
          expect(inside(fact('Banco'), 'Pago Electricidad Valle 0042'),
              findsOneWidget);
          expect(find.text('Corregir'), findsOneWidget);
          expect(find.text('Eliminar'), findsOneWidget);
          expect(find.text('Ver en el banco'), findsNothing);
          expect(find.byType(ChangeMark), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await tester.tap(fact('Banco'));
        await settle(tester);
        expect(app.opened.last, movement);
      });
    }

    testWidgets('la marca, sólo si alguien lo corrigió', (tester) async {
      expenses.bankRow = born;
      Finder history() => find.byType(ChangeHistoryButton);
      Finder mark() => find.byType(ChangeMarkButton);
      Future<void> look(List<Map<String, dynamic>> changes) async {
        FakeChangeHistoryService.use(
            FakeChangeHistoryService(changes: {'g-8': changesFrom(changes)}),
            addTearDown);
        await app.pump(tester, sheet, size: phone);
      }

      final at = shopNow();
      final created = changeMap('created', at.subtract(const Duration(days: 2)),
          what: 'bank', actor: personActor('Beto Ejemplo'));
      await look([created]);
      expect(mark(), findsNothing, reason: 'nadie lo tocó');
      expect(history(), findsNothing);
      await look([
        changeMap('supplier', at,
            after: 'Electricidad Valle',
            actor: personActor('Vera Ejemplo', mine: true)),
        created,
      ]);
      expect(mark(), findsNothing, reason: 'lo corrigió quien mira');
      expect(history(), findsOneWidget);
      await tester.tap(history());
      await tester.pumpAndSettle();
      await captureFrame('gastos-banco-historia-telefono-light');
      expect(
          find.textContaining('Proveedor: Electricidad Valle'), findsOneWidget);
      expect(find.textContaining('Anotado desde el banco'), findsOneWidget);
    });

    testWidgets('eliminar dice que el movimiento vuelve, y lleva a él',
        (tester) async {
      expenses.bankRow = shared;
      await app.pump(tester, sheet, size: phone);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await captureFrame('gastos-banco-eliminar-telefono-light');
      expect(
          find.text('Queda anulado y su movimiento del banco vuelve a quedar '
              'por aclarar.'),
          findsOneWidget);
      expect(find.text('Se anula también lo demás de ese movimiento'),
          findsOneWidget);
      expect(find.text('Agua de noviembre'), findsOneWidget);
      expect(find.textContaining('No se puede deshacer'), findsNothing);
      await tester.tap(key('expense-delete-confirm'));
      await settle(tester);
      expect(expenses.deleted, ['g-8']);
      expect(find.text('La lista'), findsOneWidget);
      expect(find.textContaining('movimiento por aclarar'), findsOneWidget);
      await tester.tap(find.text('Ver'));
      await settle(tester);
      expect(app.opened.last, movement);
    });

    testWidgets('uno anotado a mano que la cartola calzó, se borra',
        (tester) async {
      expenses.bankRow = linked;
      await app.pump(tester, sheet, size: computer);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await captureFrame('gastos-banco-eliminar-computador-light');
      expect(
          find.text('Se borra con su asiento y su movimiento del banco vuelve '
              'a quedar por aclarar. No se puede deshacer.'),
          findsOneWidget);
    });

    testWidgets('sin llevar la contabilidad no se ofrece abrir el banco',
        (tester) async {
      expenses
        ..stored = fakePaidByBank().copyWith(createdBy: 'user')
        ..bankRow = linked;
      await app.pump(tester, sheet, size: phone, profile: fakeBuyer);
      await tester.tap(fact('Banco'), warnIfMissed: false);
      await settle(tester);
      expect(app.opened, isEmpty);
      expect(find.text('Corregir'), findsOneWidget);
    });

    testWidgets('uno anulado no ofrece nada', (tester) async {
      expenses.stored = fakePaidByBank(posting: ExpensePostingStatus.voided);
      await app.pump(tester, sheet, size: phone);
      expect(find.text('Corregir'), findsNothing);
      expect(find.text('Eliminar'), findsNothing);
      expect(find.text('Contabilizar'), findsNothing);
    });

    testWidgets('cabe con la letra grande en un teléfono chico',
        (tester) async {
      expenses.bankRow = shared;
      await app.pump(tester, sheet, size: const Size(360, 700), textScale: 1.6);
      await tester.ensureVisible(find.text('Eliminar'));
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('corregir', () {
    const edit = EditExpensePage(expenseId: 'g-8');

    for (final brightness in Brightness.values) {
      testWidgets('el monto, la fecha y el medio se leen, ${brightness.name}',
          (tester) async {
        expenses.bankRow = born;
        for (final (name, size) in [
          ('computador', const Size(1100, 760)),
          ('telefono', phone)
        ]) {
          await app.pump(tester, edit, size: size, brightness: brightness);
          await captureFrame('gastos-banco-corregir-$name-${brightness.name}');
          expect(inside(part('amount'), r'$41.650'), findsOneWidget);
          expect(
              find.descendant(
                  of: part('amount'), matching: find.byType(TextField)),
              findsNothing);
          expect(inside(part('date'), 'lun 21 dic'), findsOneWidget);
          expect(inside(part('method'), 'Transferencia'), findsOneWidget);
          for (final fixed in ['date', 'method']) {
            await tester.ensureVisible(part(fixed));
            await tester.tap(part(fixed), warnIfMissed: false);
            await tester.pumpAndSettle();
          }
          expect(part('calendar'), findsNothing);
          expect(find.text('Efectivo'), findsNothing);
          expect(tester.takeException(), isNull);
        }
        await tester.ensureVisible(part('bank'));
        await tester.tap(part('bank'));
        await settle(tester);
        expect(app.opened.last, movement);
      });
    }

    testWidgets('lo demás se corrige y lo del banco se guarda igual',
        (tester) async {
      expenses.bankRow = born;
      await app.pump(tester, edit, size: phone);
      await tester.enterText(part('what'), 'Luz de noviembre');
      await tester.enterText(part('supplier'), 'capri');
      await settle(tester);
      await tester.tap(find.text('Almacén Capri'));
      await settle(tester);
      await tester.ensureVisible(part('kind'));
      await tester.tap(part('kind'));
      await tester.pumpAndSettle();
      await tester.enterText(part('search'), 'luz');
      await tester.pumpAndSettle();
      await tester.tap(part('account-6202-02'));
      await settle(tester);
      await tester.tap(find.text('Guardar'));
      await settle(tester);
      final (saved, _) = expenses.saved.single;
      final before = fakePaidByBank();
      expect(saved.lines.single.description, 'Luz de noviembre');
      expect(saved.notes, 'Luz de noviembre');
      expect(saved.lines.single.accountCode, '6202-02');
      expect(saved.supplierId, 'p-capri');
      expect(saved.totalAmount, before.totalAmount);
      expect(saved.paymentMethodId, before.paymentMethodId);
      expect(saved.issueDate, before.issueDate);
      expect(find.text('La lista'), findsOneWidget);
    });

    testWidgets('sin el arreglo en la base, se escribe como antes',
        (tester) async {
      expenses.bankRow = const ExpenseBankRow(id: 'movimiento-9');
      await app.pump(tester, edit, size: phone);
      expect(part('bank'), findsNothing);
      expect(
          find.descendant(
              of: part('amount'), matching: find.byType(EditableText)),
          findsOneWidget);
    });
  });

  group('las pantallas de siempre', () {
    setUp(() {
      expenses
        ..history = [fakePaidByBank(), ...fakeExpenseHistory]
        ..categories = fakeExpenseHistoryCategories
        ..bankRow = born;
      NewScreens.showsNew = false;
      addTearDown(() => NewScreens.showsNew = true);
    });

    testWidgets('corregir deja fijo lo del banco', (tester) async {
      await app.pump(tester, const ExpenseFormPage(expenseId: 'g-8'),
          size: computer);
      await captureFrame('gastos-banco-antes-corregir-computador-light');
      expect(find.text('Monto del banco'), findsOneWidget);
      expect(find.text('Cambiar'), findsNothing);
      final amount = tester.widget<EditableText>(find.descendant(
          of: find.widgetWithText(TextFormField, '41.650'),
          matching: find.byType(EditableText)));
      expect(amount.readOnly, isTrue);
      await tester.tap(find.text('Guardar'));
      await settle(tester);
      final (saved, _) = expenses.saved.single;
      final before = fakePaidByBank();
      expect(saved.totalAmount, before.totalAmount);
      expect(saved.issueDate, before.issueDate);
      expect(saved.paymentMethodId, before.paymentMethodId);
      expect(saved.supplierName, 'Electricidad Valle');
    });

    testWidgets('uno sin movimiento se escribe entero', (tester) async {
      expenses.bankRow = null;
      await app.pump(tester, const ExpenseFormPage(expenseId: 'g-8'),
          size: computer);
      expect(find.text('Monto'), findsOneWidget);
      expect(find.text('Cambiar'), findsOneWidget);
    });

    testWidgets('la ficha dice que el movimiento vuelve', (tester) async {
      await app.pump(tester, const ExpenseDetailPage(expenseId: 'g-8'),
          size: phone);
      await tester.ensureVisible(find.text('Eliminar'));
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      await captureFrame('gastos-banco-antes-eliminar-telefono-light');
      expect(find.textContaining('Queda anulado'), findsOneWidget);
      expect(find.text('Esta acción no se puede deshacer.'), findsNothing);
      await tester.tap(find.text('Eliminar').last);
      await settle(tester);
      expect(expenses.deleted, ['g-8']);
      expect(find.textContaining('Su movimiento del banco quedó por aclarar.'),
          findsOneWidget);
    });

    testWidgets('la ficha de uno anulado no lo contabiliza de nuevo',
        (tester) async {
      expenses.stored = fakePaidByBank(posting: ExpensePostingStatus.voided);
      for (final size in [computer, phone]) {
        await app.pump(tester, const ExpenseDetailPage(expenseId: 'g-8'),
            size: size);
        expect(find.text('Contabilizar'), findsNothing);
        expect(find.byIcon(Icons.delete_outline), findsNothing);
        expect(find.byIcon(Icons.edit), findsNothing);
      }
    });

    testWidgets('la lista también dice que el movimiento vuelve',
        (tester) async {
      expenses.history = [fakePaidByBank()];
      await app.pump(tester, const ExpenseListPage(), size: computer);
      await tester.tap(find.byWidgetPredicate((one) => one is PopupMenuButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar gasto'));
      await settle(tester);
      expect(find.textContaining('Queda anulado'), findsOneWidget);
      expect(find.textContaining('GTO-00188 · '), findsOneWidget);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      expect(expenses.deleted, ['g-8']);
      expect(find.textContaining('Su movimiento del banco quedó por aclarar.'),
          findsOneWidget);
    });

    testWidgets('en la lista, uno anulado sale sólo si se pide',
        (tester) async {
      expenses.history = [
        fakePaidByBank(posting: ExpensePostingStatus.voided),
        ...fakeExpenseHistory,
      ];
      await app.pump(tester, const ExpenseListPage(), size: computer);
      expect(find.textContaining('GTO-00188'), findsNothing);
    });
  });
}
