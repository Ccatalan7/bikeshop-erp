import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_detail_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_form_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_list_page.dart';
import 'package:vinabike_erp/modules/accounting/pages/expense_sheet_page.dart';
import 'package:vinabike_erp/modules/accounting/widgets/expense_entry_view.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/widgets/new_screen_gate.dart';
import 'package:vinabike_erp/shared/widgets/quick_access_expense_rail.dart';

import '../support/expense_app.dart';
import '../support/fake_expense_history.dart';
import '../support/frame_capture.dart';

/// Con «gastos» apagado, el taller sigue con sus pantallas de siempre: son
/// también las capturas del antes.
void main() {
  setUpAll(ExpenseApp.prepare);

  late ExpenseApp app;

  setUp(() {
    app = ExpenseApp();
    app.expenses
      ..history = fakeExpenseHistory
      ..categories = fakeExpenseHistoryCategories
      ..stored = fakeExpenseHistory[4];
    NewScreens.showsNew = false;
    addTearDown(() => NewScreens.showsNew = true);
  });

  const computer = Size(1440, 900);
  const phone = Size(412, 915);

  testWidgets('el interruptor elige una de las dos, sin mostrar la otra',
      (tester) async {
    Widget gate() => NewScreenGate(
          'gastos',
          title: 'Gasto',
          fresh: (_) => const ExpenseSheetPage(expenseId: 'g-4'),
          usual: (_) => const ExpenseDetailPage(expenseId: 'g-4'),
        );
    expect(NewScreens.shared.known('gastos'), isFalse);
    await app.pump(tester, gate(), size: phone);
    expect(find.byType(ExpenseDetailPage), findsOneWidget);
    expect(find.byType(ExpenseSheetPage), findsNothing);
    NewScreens.showsNew = true;
    expect(NewScreens.shared.known('gastos'), isTrue);
    await app.pump(tester, gate(), size: phone);
    expect(find.byType(ExpenseSheetPage), findsOneWidget);
    expect(find.byType(ExpenseDetailPage), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('lo de siempre sigue igual, ${brightness.name}',
        (tester) async {
      Future<void> look(String name, Widget screen, Size size) async {
        await app.pump(tester, screen, size: size, brightness: brightness);
        // El folio que muestran viene de la red de mentira, que necesita el reloj
        // de verdad.
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        await ExpenseApp.settle(tester);
        await captureFrame('gastos-antes-$name-${brightness.name}');
      }

      await look('computador', const ExpenseListPage(), computer);
      expect(find.text('Pendientes'), findsOneWidget);
      await look('telefono', const ExpenseListPage(), phone);
      await look('ficha-computador', const ExpenseDetailPage(expenseId: 'g-4'),
          computer);
      await look(
          'ficha-telefono', const ExpenseDetailPage(expenseId: 'g-4'), phone);
      await look(
          'panel',
          const Scaffold(body: QuickAccessExpenseRail(embedded: true)),
          const Size(440, 900));
      expect(find.byType(ExpenseEntryView), findsNothing);
      await look('nuevo-telefono', const ExpenseFormPage(), phone);
      await look('nuevo-computador', const ExpenseFormPage(), computer);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('corregir con la de siempre no borra lo que no se tocó',
      (tester) async {
    app.expenses.stored = fakeWrittenByHand(supplierId: 'p-sin-ficha');
    await app.pump(tester, const ExpenseFormPage(expenseId: 'g-9'),
        size: computer);
    await captureFrame('gastos-antes-corregir-computador-light');
    expect(find.text('Taller de la esquina'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await ExpenseApp.settle(tester);
    final (expense, _) = app.expenses.saved.single;
    expect(expense.supplierId, 'p-sin-ficha');
    expect(expense.supplierName, 'Taller de la esquina');
    expect(expense.supplierRut, '9.999.999-9');
    expect(expense.documentNumber, '1377');
    expect(expense.reference, '285274194');
    expect(expense.paymentMethodId, 'medio-card_debit');
    expect(expense.lines.single.accountId, 'cuenta-vieja');
    expect(expense.totalAmount, 8000);
  });
}
