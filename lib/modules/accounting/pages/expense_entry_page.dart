import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/payment_method.dart';
import '../../../shared/models/supplier.dart' show Supplier;
import '../../../shared/services/payment_method_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/utils/row_search.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/form_draft_scope.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/quick_access_expense_rail.dart';
import '../../purchases/services/purchase_service.dart';
import '../models/account.dart';
import '../models/expense.dart';
import '../models/expense_bank_row.dart';
import '../models/expense_category.dart';
import '../models/expense_category_match.dart';
import '../models/expense_line.dart';
import '../models/expense_page.dart' show expenseDayOf;
import '../services/accounting_service.dart';
import '../services/expense_service.dart';
import '../widgets/expense_bank_movement.dart';
import '../widgets/expense_entry_strips.dart';
import '../widgets/expense_entry_view.dart';
import '../widgets/expense_facts.dart';
import 'expenses_page.dart';

const _list = '/accounting/expenses';

/// «Nuevo gasto» (`/accounting/expenses/new`): la misma forma de «Gastos
/// Rápidos», que es la que usa el taller. En el computador se anota al lado de la
/// lista; en el teléfono, en su página, que se cierra al guardar.
class NewExpensePage extends StatefulWidget {
  const NewExpensePage({super.key});

  @override
  State<NewExpensePage> createState() => _NewExpensePageState();
}

class _NewExpensePageState extends State<NewExpensePage> {
  /// Se decide al abrir: girar la tableta no borra lo que se está escribiendo.
  bool? _hasOwnPage;

  @override
  Widget build(BuildContext context) {
    final hasOwnPage =
        _hasOwnPage ??= ResponsiveViewport.usesCompactShell(context);
    if (!hasOwnPage) return const ExpensesPage(startsEntry: true);
    void close([bool? saved]) =>
        ReturnNavigation.close(context, fallbackRoute: _list, result: saved);
    return MainLayout(
      title: 'Nuevo gasto',
      onBackPressed: close,
      body: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child:
            QuickAccessExpenseRail(embedded: true, onSaved: () => close(true)),
      ),
    );
  }
}

/// Corregir un gasto (`/accounting/expenses/:id/edit`), con la misma forma con
/// que se anotan.
///
/// Guarda por `save_expense_aggregate`, como siempre: lo que no se toca queda como
/// estaba, también el proveedor escrito a mano, que la de antes borraba. En uno que
/// pagó un movimiento del banco, el monto, el medio y la fecha se leen y no se
/// cambian (R-269).
class EditExpensePage extends StatefulWidget {
  const EditExpensePage({super.key, required this.expenseId});

  final String expenseId;

  @override
  State<EditExpensePage> createState() => _EditExpensePageState();
}

class _EditExpensePageState extends State<EditExpensePage> {
  final _draft = GlobalKey<FormDraftScopeState>();
  final _amount = TextEditingController();
  final _what = TextEditingController();
  final _supplier = TextEditingController();
  final _document = TextEditingController();
  final _note = TextEditingController();

  Expense? _expense;
  ExpenseBankRow? _bank;
  List<Account> _accounts = const [];
  List<PaymentMethod> _methods = const [];
  List<Supplier> _suppliers = const [];
  List<ExpenseCategory> _categories = const [];

  Account? _account;
  PaymentMethod? _method;
  ExpenseDocumentType _documentType = ExpenseDocumentType.receipt;

  /// Sólo si alguien la cambió: la hora con que se guardó también dice algo.
  DateTime? _date;

  /// El de la ficha, si alguien eligió otro.
  Supplier? _chosenSupplier;

  /// Una nota distinta de lo que fue: se anotaba aparte.
  bool _hasOwnNote = false;
  bool _isSaving = false;
  ExpenseEntryNote? _failure;
  String? _error;

  static String _documentOf(Expense expense) =>
      (expense.documentNumber ?? '').trim();

  bool get _hasOwnReference {
    final reference = _expense?.reference?.trim() ?? '';
    return reference.isNotEmpty &&
        reference != _expense?.documentNumber?.trim();
  }

  @override
  void initState() {
    super.initState();
    for (final field in [_amount, _supplier, _document]) {
      field.addListener(_changed);
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final field in [_amount, _what, _supplier, _document, _note]) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted && _expense != null) setState(() {});
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final expenses = context.read<ExpenseService>();
    final methods = context.read<PaymentMethodService>();
    try {
      final (expense, bank, accounts, _, suppliers, categories) = await (
        expenses.getExpense(widget.expenseId),
        expenses.bankRowOf(widget.expenseId),
        context.read<AccountingService>().getAccounts(),
        methods.loadPaymentMethods(forceRefresh: true),
        context.read<PurchaseService>().getSuppliers(),
        expenses.fetchCategories(),
      ).wait;
      if (!mounted) return;
      if (expense == null) {
        setState(() => _error = 'Este gasto ya no está');
        return;
      }
      _bank = bank != null && bank.canCorrect ? bank : null;
      _fill(expense, accounts, methods.outgoingPaymentMethods,
          methods.paymentMethods, suppliers, categories);
    } catch (error) {
      debugPrint('expense read failed: $error');
      if (mounted) setState(() => _error = 'No se pudo leer el gasto');
    }
  }

  void _fill(
    Expense expense,
    List<Account> accounts,
    List<PaymentMethod> methods,
    List<PaymentMethod> all,
    List<Supplier> suppliers,
    List<ExpenseCategory> categories,
  ) {
    final line = expense.lines.firstOrNull;
    final what = line?.description?.trim() ?? '';
    final note = expense.notes?.trim() ?? '';
    final account = line == null
        ? null
        : accounts.where((one) => one.id == line.accountId).firstOrNull ??
            // La cuenta ya no está en el plan: se muestra la que tiene.
            Account(
              id: line.accountId,
              tenantId: expense.tenantId,
              code: line.accountCode,
              name: line.accountName,
              type: AccountType.expense,
              category: AccountCategory.operatingExpense,
            );
    setState(() {
      _amount.text = _pesos(expense.totalAmount);
      _what.text = what.isEmpty ? note : what;
      _note.text = note;
      _hasOwnNote = note.isNotEmpty && what.isNotEmpty && note != what;
      _supplier.text = expense.supplierName ?? '';
      _document.text = _documentOf(expense);
      _date = null;
      _documentType = expense.documentType;
      _accounts = [
        for (final one in accounts)
          if (one.type == AccountType.expense && one.isActive) one,
      ]..sort((a, b) => a.name.compareTo(b.name));
      _account = account;
      _method =
          all.where((one) => one.id == expense.paymentMethodId).firstOrNull;
      _methods = [
        ...methods,
        // El suyo, aunque ya no se ofrezca.
        if (_method != null && !methods.contains(_method)) _method!,
      ];
      _suppliers = [
        for (final one in suppliers)
          if (one.isActive) one,
      ];
      _categories = categories;
      _expense = expense;
    });
  }

  static String _pesos(double amount) => const ClpAmountInputFormatter()
      .formatEditUpdate(
          TextEditingValue.empty, TextEditingValue(text: '${amount.round()}'))
      .text;

  double get _total => double.tryParse(_amount.text.replaceAll('.', '')) ?? 0;
  bool get _hasIva => _documentType == ExpenseDocumentType.invoice;
  double get _net =>
      !_hasIva || _total <= 0 ? _total : (_total / 1.19).roundToDouble();

  bool get _supplierIsTheSame =>
      _supplier.text.trim() == (_expense!.supplierName ?? '').trim();

  Iterable<Supplier> get _suggestions {
    if (_chosenSupplier != null || _supplierIsTheSame) return const [];
    final search = RowSearch(_supplier.text);
    if (search.isEmpty) return const [];
    return _suppliers
        .where(
            (one) => search.matches([...one.identityNames, one.rut, one.phone]))
        .take(6);
  }

  Future<void> _save() async {
    final before = _expense!;
    final account = _account!;
    final method = _method!;
    final what = _what.text.trim();
    final document = _document.text.trim();
    final supplier = _supplier.text.trim();
    final accountChanged = account.id != before.lines.firstOrNull?.accountId;
    final keepsSupplier = _supplierIsTheSame;
    final keepsDocument = document == _documentOf(before);
    String? orNull(String text) => text.isEmpty ? null : text;
    setState(() {
      _isSaving = true;
      _failure = null;
    });
    try {
      await context.read<ExpenseService>().saveExpense(Expense(
            id: before.id,
            tenantId: before.tenantId,
            expenseNumber: before.expenseNumber,
            updatedAt: before.updatedAt,
            categoryId: accountChanged
                ? expenseCategoryForAccount(account, _categories)?.id ??
                    before.categoryId
                : before.categoryId,
            supplierId: keepsSupplier ? before.supplierId : _chosenSupplier?.id,
            supplierName:
                keepsSupplier ? before.supplierName : orNull(supplier),
            supplierRut:
                keepsSupplier ? before.supplierRut : _chosenSupplier?.rut,
            documentType: _documentType,
            documentNumber:
                keepsDocument ? before.documentNumber : orNull(document),
            // El seguimiento de un envío va en la referencia y no es el número de
            // la boleta: cambiar uno no toca el otro.
            reference: keepsDocument || _hasOwnReference
                ? before.reference
                : orNull(document),
            issueDate: _date ?? before.issueDate,
            postingStatus: before.postingStatus,
            paymentStatus: before.paymentStatus,
            subtotal: _net,
            taxAmount: _total - _net,
            totalAmount: _total,
            amountPaid: _total,
            paymentAccountId: method.accountId,
            paymentMethodId: method.id,
            // Lo que fue se guarda en la línea y en la nota: es lo que muestran
            // la lista y el asiento.
            notes: orNull(_hasOwnNote ? _note.text.trim() : what),
            lines: [
              ExpenseLine(
                id: before.lines.firstOrNull?.id,
                tenantId: before.tenantId,
                expenseId: before.id,
                lineIndex: 0,
                accountId: account.id!,
                accountCode: account.code,
                accountName: account.name,
                description: orNull(what),
                quantity: 1,
                unitPrice: _net,
                subtotal: _net,
                taxRate: _hasIva ? 19 : 0,
                taxAmount: _total - _net,
                total: _total,
              ),
            ],
          ));
      _draft.currentState?.markSaved();
      if (mounted) {
        ReturnNavigation.close(context, fallbackRoute: _list, result: true);
      }
    } catch (error) {
      if (mounted) {
        setState(() =>
            _failure = expenseSaveFailure(error, failed: 'No se pudo guardar'));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = _expense;
    return MainLayout(
      title: 'Corregir gasto',
      onBackPressed: _close,
      body: SizedBox.expand(
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: _error != null
              ? ExpenseUnread(text: _error!, onRetry: _load)
              : expense == null
                  ? const Center(child: BrandedLoading())
                  : _form(context),
        ),
      ),
    );
  }

  void _close() => ReturnNavigation.close(context, fallbackRoute: _list);

  Widget _form(BuildContext context) => ExpenseEntryView(
        // En el teléfono el título va en la cabecera de la app.
        above: ResponsiveViewport.usesCompactShell(context)
            ? null
            : ExpensePageTitle(
                title: 'Corregir gasto',
                number: _expense!.expenseNumber,
                onBack: _close,
              ),
        wrapFields: (fields) => FormDraftScope(
          key: _draft,
          draftKey: 'gasto:${widget.expenseId}',
          bannerAtBottom: true,
          child: fields,
        ),
        amount: _amount,
        what: _what,
        supplier: _supplier,
        document: _document,
        note: _hasOwnNote ? _note : null,
        bank: _bank,
        onBank: _bank == null ? null : opensBankMovement(context, _bank!),
        total: _total,
        iva: _total - _net,
        documentType: _documentType,
        date: _date ?? expenseDayOf(_expense!.issueDate),
        methods: _methods,
        method: _method,
        accounts: _accounts,
        account: _account,
        isAccountSure: true,
        suppliers: _suggestions.toList(growable: false),
        onSupplier: (one) => setState(() {
          _chosenSupplier = one;
          _supplier.text = one.name;
        }),
        onSupplierText: (text) => setState(() {
          _chosenSupplier = _supplierIsTheSame
              ? null
              : _suppliers
                  .where((one) =>
                      foldSearchText(one.name) == foldSearchText(text.trim()))
                  .firstOrNull;
        }),
        onMethod: (one) => setState(() => _method = one),
        onAccount: (one) => setState(() => _account = one),
        onDate: (day) => setState(() => _date = day),
        onDocumentType: (type) => setState(() => _documentType = type),
        onSubmit: _save,
        submitLabel: 'Guardar',
        showsTotalOnSubmit: false,
        startsOnAmount: false,
        isSaving: _isSaving,
        footer: _failure == null ? null : ExpenseNoteStrip(_failure!),
      );
}
