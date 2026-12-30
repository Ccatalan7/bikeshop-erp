import 'package:vinabike_erp/modules/accounting/models/expense.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_category.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_line.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_payment.dart';

import 'fake_expense_entry.dart';
import 'fake_expenses.dart';

/// Los gastos de `fake_expenses.dart` como los leen las pantallas de siempre:
/// uno por uno, con sus líneas y sus pagos.
final fakeExpenseHistoryCategories = <ExpenseCategory>[
  for (final MapEntry(key: code, value: name) in fakeExpenseKinds.entries)
    ExpenseCategory(id: 'c-$code', name: name),
];

final fakeExpenseHistory = <Expense>[
  for (final (index, one) in fakeExpenses.indexed)
    Expense(
      id: 'g-$index',
      tenantId: 'shop',
      expenseNumber: 'GTO-${(203 - index).toString().padLeft(5, '0')}',
      categoryId: 'c-${one.kind}',
      category: ExpenseCategory(
          id: 'c-${one.kind}', name: fakeExpenseKinds[one.kind]!),
      supplierName: one.supplier,
      documentType: ExpenseDocumentType.receipt,
      documentNumber: one.document,
      reference: one.document,
      issueDate: DateTime.utc(one.day.year, one.day.month, one.day.day),
      postingStatus: ExpensePostingStatus.posted,
      paymentStatus: ExpensePaymentStatus.paid,
      totalAmount: one.total.toDouble(),
      subtotal: one.total.toDouble(),
      amountPaid: one.total.toDouble(),
      notes: one.notes,
      paymentMethodId: fakeMethods
          .where((method) => method.name == one.method)
          .firstOrNull
          ?.id,
      lines: [
        ExpenseLine(
          id: 'l-$index',
          tenantId: 'shop',
          expenseId: 'g-$index',
          lineIndex: 0,
          accountId: 'cuenta-${one.kind}',
          accountCode: one.kind == 'sueldos' ? '6101-01' : one.kind,
          accountName: fakeExpenseKinds[one.kind]!,
          description: one.notes,
          quantity: 1,
          unitPrice: one.total.toDouble(),
          subtotal: one.total.toDouble(),
          taxRate: 0,
          taxAmount: 0,
          total: one.total.toDouble(),
        ),
      ],
    ),
];

/// Uno que pagó un movimiento del banco: nadie eligió su documento, y su texto es
/// el de la cartola.
Expense fakePaidByBank({
  ExpensePostingStatus posting = ExpensePostingStatus.posted,
  String account = '6801',
  String? supplier = 'Electricidad Valle',
}) =>
    Expense(
      id: 'g-8',
      tenantId: 'shop',
      expenseNumber: 'GTO-00188',
      supplierName: supplier,
      documentType: ExpenseDocumentType.other,
      issueDate: DateTime.utc(2026, 12, 21, 12),
      postingStatus: posting,
      paymentStatus: posting == ExpensePostingStatus.voided
          ? ExpensePaymentStatus.voided
          : ExpensePaymentStatus.paid,
      totalAmount: 41650,
      subtotal: 41650,
      amountPaid: 41650,
      notes: 'Pago Electricidad Valle',
      paymentMethodId: 'medio-transfer',
      createdAt: DateTime.utc(2026, 12, 22, 14),
      updatedAt: DateTime.utc(2026, 12, 22, 14),
      lines: [
        ExpenseLine(
          id: 'l-8',
          tenantId: 'shop',
          expenseId: 'g-8',
          lineIndex: 0,
          accountId: 'cuenta-$account',
          accountCode: account,
          accountName: account == '6801' ? 'Gastos Varios' : 'Luz',
          description: 'Pago Electricidad Valle',
          quantity: 1,
          unitPrice: 41650,
          subtotal: 41650,
          taxRate: 0,
          taxAmount: 0,
          total: 41650,
        ),
      ],
      payments: [
        ExpensePayment(
          id: 'pago-8',
          expenseId: 'g-8',
          paymentMethodId: 'medio-transfer',
          amount: 41650,
          paymentDate: DateTime.utc(2026, 12, 21, 12),
        ),
      ],
    );

/// Uno con lo que no está en ninguna lista: el proveedor escrito a mano, la
/// boleta y el seguimiento de su envío con números distintos, un medio que ya no
/// se ofrece y una cuenta que ya no está en el plan.
Expense fakeWrittenByHand({
  String? supplierId,
  String? supplierName = 'Taller de la esquina',
  String? document = '1377',
  String? reference = '285274194',
  String? notes = 'Rayos',
  String? detail = 'Rayos',
}) =>
    Expense(
      id: 'g-9',
      tenantId: 'shop',
      expenseNumber: 'GTO-9',
      categoryId: 'c-basicos',
      supplierId: supplierId,
      supplierName: supplierName,
      supplierRut: '9.999.999-9',
      documentType: ExpenseDocumentType.receipt,
      documentNumber: document,
      reference: reference,
      issueDate: DateTime.parse('2026-12-24T01:30:00Z'),
      postingStatus: ExpensePostingStatus.posted,
      paymentStatus: ExpensePaymentStatus.paid,
      totalAmount: 8000,
      subtotal: 8000,
      notes: notes,
      paymentMethodId: 'medio-card_debit',
      paymentAccountId: 'plata-card_debit',
      updatedAt: DateTime.utc(2026, 12, 24),
      lines: [
        ExpenseLine(
          id: 'l-9',
          tenantId: 'shop',
          expenseId: 'g-9',
          lineIndex: 0,
          accountId: 'cuenta-vieja',
          accountCode: '9999',
          accountName: 'Cuenta que ya no está',
          description: detail,
          quantity: 1,
          unitPrice: 8000,
          subtotal: 8000,
          taxRate: 0,
          taxAmount: 0,
          total: 8000,
        ),
      ],
    );
