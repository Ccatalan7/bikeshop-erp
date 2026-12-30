import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/accounting/models/account.dart';
import 'package:vinabike_erp/modules/accounting/models/expense.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_bank_row.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_category.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_entry_check.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_line.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_link.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_template.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/accounting/services/expense_service.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/models/supplier.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';

/// El taller inventado donde se anotan gastos en las pruebas.

Account _account(String code, String name) => Account(
      id: 'cuenta-$code',
      tenantId: 'shop',
      code: code,
      name: name,
      type: AccountType.expense,
      category: AccountCategory.operatingExpense,
    );

final fakeAccounts = <Account>[
  _account('5102', 'Repuestos de talleres locales'),
  _account('6101-01', 'Sueldo de Ana'),
  _account('6201', 'Arriendo de Locales'),
  _account('6202-02', 'Luz'),
  _account('6205', 'Suministros de Oficina'),
  _account('6207', 'Servicios Digitales'),
  _account('6402', 'Gastos por Transporte'),
  _account('6801', 'Gastos Varios'),
  _account('7001', 'Insumos de Taller'),
];

PaymentMethod _method(String code, String name, int order,
        {PaymentMethodUsageScope scope = PaymentMethodUsageScope.both}) =>
    PaymentMethod(
      id: 'medio-$code',
      tenantId: 'shop',
      code: code,
      name: name,
      accountId: 'plata-$code',
      sortOrder: order,
      usageScope: scope,
    );

final fakeMethods = <PaymentMethod>[
  _method('cash', 'Efectivo', 1),
  _method('transfer', 'Transferencia', 2),
  _method('check', 'Cheque', 3),
  _method('card', 'Tarjeta de Crédito/Débito', 4,
      scope: PaymentMethodUsageScope.outbound),
  _method('card_debit', 'Tarjeta de débito', 5,
      scope: PaymentMethodUsageScope.inbound),
];

Supplier _supplier(String id, String name, {String? rut}) => Supplier(
      id: id,
      tenantId: 'shop',
      name: name,
      rut: rut,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

final fakeSuppliers = <Supplier>[
  _supplier('p-ferreteria', 'Ferretería El Roble', rut: '76.111.111-1'),
  _supplier('p-transportes', 'Transportes del Sur'),
  _supplier('p-capri', 'Almacén Capri'),
];

const fakeCategories = <ExpenseCategory>[
  ExpenseCategory(id: 'c-basicos', name: 'Servicios Básicos'),
  ExpenseCategory(id: 'c-transporte', name: 'Gastos por Transporte'),
  ExpenseCategory(id: 'c-oficina', name: 'Suministros de Oficina'),
  ExpenseCategory(
      id: 'c-arriendo', name: 'Arriendos', defaultAccountId: 'cuenta-6201'),
];

const fakeTemplates = <ExpenseTemplate>[
  ExpenseTemplate(
    id: 't-arriendo',
    tenantId: 'shop',
    name: 'Arriendo',
    defaultAccountId: 'cuenta-6201',
    defaultAmount: 420000,
    defaultDescription: 'Arriendo del mes',
    defaultDocumentType: ExpenseDocumentType.receipt,
  ),
  ExpenseTemplate(
    id: 't-flete',
    tenantId: 'shop',
    name: 'Transportes del Sur',
    triggerSupplierId: 'p-transportes',
    defaultAccountId: 'cuenta-6402',
    defaultDocumentType: ExpenseDocumentType.receipt,
    linkPurchaseInvoice: true,
    linkKind: 'delivery',
  ),
];

final fakePurchases = <PurchaseInvoice>[
  PurchaseInvoice(
    id: 'compra-1',
    tenantId: 'shop',
    invoiceNumber: '8841',
    supplierId: 'p-norte',
    supplierName: 'Ciclo Norte',
    date: DateTime(2026, 12, 21),
    total: 318900,
  ),
  PurchaseInvoice(
    id: 'compra-2',
    tenantId: 'shop',
    invoiceNumber: '8790',
    supplierId: 'p-norte',
    supplierName: 'Ciclo Norte',
    date: DateTime(2026, 11, 22),
    total: 204500,
  ),
];

abstract class _Fake extends ChangeNotifier {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAccounting extends _Fake implements AccountingService {
  @override
  Future<List<Account>> getAccounts({String? searchTerm}) async => fakeAccounts;
}

class FakePaymentMethods extends _Fake implements PaymentMethodService {
  bool _loaded = false;

  @override
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async =>
      _loaded = true;

  @override
  List<PaymentMethod> get paymentMethods => _loaded ? fakeMethods : const [];

  @override
  List<PaymentMethod> get outgoingPaymentMethods => [
        for (final one in paymentMethods)
          if (one.supportsOutbound) one
      ];
}

class FakePurchases extends _Fake implements PurchaseService {
  int purchasesRead = 0;

  @override
  Future<List<Supplier>> getSuppliers(
          {bool activeOnly = false, bool forceRefresh = false}) async =>
      fakeSuppliers;

  @override
  Future<List<PurchaseInvoice>> getPurchaseInvoicesForList(
      {bool forceRefresh = false}) async {
    purchasesRead++;
    return fakePurchases;
  }
}

class FakeExpenses extends _Fake implements ExpenseService {
  final saved = <(Expense, String?)>[];

  /// La identidad de cada intento, también la de los que no llegaron.
  final tried = <String?>[];
  final links = <ExpenseLink>[];
  final looked = <ExpenseEntry>[];
  int allRead = 0;

  /// Lo que el gasto dice solo mientras se escribe.
  ExpenseEntryCheck Function(ExpenseEntry entry) check =
      (_) => ExpenseEntryCheck.nothing;

  /// El que se mira o se corrige.
  Expense? stored;

  /// Lo que lleva ligado: su compra, o la nómina en que se pagó.
  List<ExpenseLink> storedLinks = const [];
  String? payroll;

  /// El movimiento del banco que lo pagó.
  ExpenseBankRow? bankRow;
  final deleted = <String>[];
  Object? failsWith;

  /// Todos los que hay: sólo los leen las pantallas de siempre.
  List<Expense> history = const [];
  @override
  List<ExpenseCategory> categories = fakeCategories;

  @override
  Future<List<ExpenseCategory>> fetchCategories(
          {bool forceRefresh = false}) async =>
      categories.toList();

  @override
  Future<List<ExpenseTemplate>> fetchTemplates(
          {bool forceRefresh = false}) async =>
      fakeTemplates;

  @override
  Future<List<String>> usualAccountCodes() async => ['6402', '5102', '7001'];

  @override
  Future<List<Expense>> fetchExpenses({bool forceRefresh = false}) async {
    allRead++;
    return history.toList();
  }

  @override
  Future<List<ExpenseLine>> fetchLinesForExpenses(List<String> ids) async => [
        for (final one in history)
          if (ids.contains(one.id)) ...one.lines,
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchPaymentsForExpenses(
          List<String> ids) async =>
      const [];

  @override
  Future<List<ExpenseLink>> fetchLinksForExpenses(List<String> ids) async =>
      const [];

  @override
  Future<Expense?> getExpense(String id) async => stored;

  @override
  Future<Map<String, String>> fetchPaymentMethods() async =>
      {for (final method in fakeMethods) method.id: method.name};

  @override
  Future<List<ExpenseLink>> fetchLinksForExpense(String expenseId) async =>
      storedLinks;

  @override
  Future<String?> payrollOf(String expenseId) async => payroll;

  @override
  Future<ExpenseBankRow?> bankRowOf(String expenseId) async => bankRow;

  @override
  Future<void> deleteExpense(String id) async {
    if (failsWith case final error?) throw error;
    deleted.add(id);
  }

  @override
  Future<ExpenseEntryCheck> checkEntry(ExpenseEntry entry) async {
    looked.add(entry);
    return check(entry);
  }

  @override
  Future<Expense> saveExpense(Expense expense, {String? recordId}) async {
    tried.add(recordId);
    if (failsWith case final error?) throw error;
    saved.add((expense, recordId));
    return expense.copyWith(id: expense.id ?? 'gasto-${saved.length}');
  }

  @override
  Future<ExpenseLink> saveExpenseLink(ExpenseLink link) async {
    links.add(link);
    return link;
  }
}
