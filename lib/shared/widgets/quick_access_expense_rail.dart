import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../utils/shop_time.dart';
import '../access/erp_access.dart';
import '../utils/row_search.dart';
import '../../modules/accounting/models/account.dart';
import '../../modules/accounting/models/expense.dart';
import '../../modules/accounting/models/expense_category.dart';
import '../../modules/accounting/models/expense_category_match.dart';
import '../../modules/accounting/models/expense_link.dart';
import '../../modules/accounting/models/expense_line.dart';
import '../../modules/accounting/models/expense_template.dart';
import '../../modules/accounting/services/accounting_service.dart';
import '../../modules/accounting/services/expense_entry_watch.dart';
import '../../modules/accounting/services/expense_service.dart';
import '../../modules/accounting/widgets/expense_entry_strips.dart';
import '../../modules/accounting/widgets/expense_entry_view.dart';
import '../../modules/accounting/widgets/expense_noted_strip.dart';
import '../../modules/purchases/models/purchase_invoice.dart';
import '../../modules/purchases/services/purchase_service.dart';
import '../models/payment_method.dart';
import '../models/supplier.dart' as shared_supplier;
import '../services/current_user_profile_service.dart';
import '../services/device_identity.dart';
import '../services/form_drafts/form_draft_store.dart';
import '../services/new_screens.dart';
import '../services/number_generation_service.dart';
import '../services/ocr_file_handoff_service.dart';
import '../services/payment_method_service.dart';
import '../services/screen_opens.dart';
import '../services/invoice_parser_service.dart';
import '../services/pdf_parser_service.dart';
import '../services/quick_expense_receipt_parser.dart';
import '../services/tenant_service.dart';
import '../services/veryfi_adapter.dart';
import '../services/veryfi_proxy_service.dart';
import '../utils/chilean_utils.dart';
import '../utils/responsive_viewport.dart';
import 'form_draft_scope.dart';
import 'ocr_upload_widget.dart';
import 'vb_button.dart';
import 'vb_more_menu.dart';
import '../services/network/operation_identity.dart';
import '../services/network/transport_failure.dart';
import 'save_failure_feedback.dart';
import '../utils/error_words.dart';

enum _QuickExpenseTab {
  capture,
}

enum _UtilityExpenseKind {
  water,
  electricity,
}

class _QuickExpenseOcrResult {
  const _QuickExpenseOcrResult({
    required this.parsedInvoice,
    required this.documentType,
    this.reference,
    this.description,
    this.utilityKind,
    this.isTransportExpense = false,
    this.isDigitalInfrastructureExpense = false,
    this.isOfficeSupplyExpense = false,
    this.paymentMethodHint,
    this.sourceSupplierId,
    this.sourceSupplierName,
  });

  final ParsedInvoice parsedInvoice;
  final ExpenseDocumentType documentType;
  final String? reference;
  final String? description;
  final _UtilityExpenseKind? utilityKind;
  final bool isTransportExpense;
  final bool isDigitalInfrastructureExpense;
  final bool isOfficeSupplyExpense;
  final String? paymentMethodHint;
  final String? sourceSupplierId;
  final String? sourceSupplierName;
}

class QuickAccessExpenseRail extends StatefulWidget {
  const QuickAccessExpenseRail({
    super.key,
    this.embedded = false,
    this.onSaved,
  });

  final bool embedded;

  /// En su propia página: guardar un gasto la cierra. En la barra derecha queda
  /// lista para el siguiente.
  final VoidCallback? onSaved;

  @override
  State<QuickAccessExpenseRail> createState() => _QuickAccessExpenseRailState();
}

class _QuickAccessExpenseRailState extends State<QuickAccessExpenseRail> {
  /// La identidad del gasto que se está ingresando: un segundo «Registrar»
  /// tras un corte no crea otro gasto.
  final HeldRecordIdentity _newExpenseIdentity = HeldRecordIdentity();

  static const Set<String> _supportedQuickOcrExtensions = {
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'bmp',
    'tif',
    'tiff',
    'heic',
    'heif',
  };

  final NumberFormat _numberFormat = NumberFormat('#,##0', 'es_CL');
  final NumberFormat _currencyFormat = ChileanUtils.currencyFormat;
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();
  final TextEditingController _supplierController = TextEditingController();
  final TextEditingController _purchaseInvoiceSearchController =
      TextEditingController();
  final FocusNode _purchaseInvoiceSearchFocusNode = FocusNode();
  late final OcrFileHandoffService _ocrFileHandoffService;
  final PDFParserService _pdfParserService = PDFParserService();
  final VeryfiProxyService _veryfiProxyService = VeryfiProxyService();
  final QuickExpenseReceiptParser _quickExpenseReceiptParser =
      const QuickExpenseReceiptParser();

  bool _isExpanded = false;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSavingTemplate = false;
  bool _isProcessingOcrFile = false;
  bool _isDraggingOcrFile = false;
  bool _isPurchaseInvoicePickerOpen = false;
  bool _isUpdatingDescription = false;
  bool _descriptionWasAutoGenerated = false;
  String? _loadError;
  String? _bannerMessage;
  String? _lastAutoDescription;
  String? _ocrFileName;
  double? _ocrNetAmount;
  double? _ocrTaxAmount;
  double? _ocrTotalAmount;
  String? _ocrSupplierName;
  String? _ocrSupplierRut;
  _QuickExpenseTab _activeTab = _QuickExpenseTab.capture;

  /// Sólo si alguien la eligió o la dijo la boleta: con el panel abierto desde
  /// ayer, el gasto de hoy se anotaba con la fecha de ayer.
  DateTime? _chosenDate;
  DateTime get _expenseDate => _chosenDate ?? shopNow();
  // Casi todo lo que se anota aquí es una boleta, que no da crédito de IVA: al
  // partir en factura, el jabón y el almuerzo quedaban con IVA (2026-12-29).
  ExpenseDocumentType _documentType = ExpenseDocumentType.receipt;
  Account? _selectedAccount;
  ExpenseCategory? _selectedCategory;
  String? _selectedPaymentMethodId;
  shared_supplier.Supplier? _selectedSupplier;
  ExpenseTemplate? _appliedTemplate;
  PurchaseInvoice? _selectedPurchaseInvoice;
  bool _linkToPurchaseInvoice = false;
  String _selectedLinkKind = 'general';

  List<Account> _accounts = const [];
  List<ExpenseCategory> _categories = const [];
  List<PaymentMethod> _paymentMethods = const [];
  List<shared_supplier.Supplier> _suppliers = const [];
  List<Expense> _expenses = const [];

  late final ExpenseEntryWatch _entryWatch;

  /// La cuenta la eligió una persona, una plantilla o la lectura del
  /// comprobante: ya no se propone otra.
  bool _accountChosen = false;
  bool _accountSuggested = false;
  List<ExpenseTemplate> _templates = const [];
  List<PurchaseInvoice> _purchaseInvoices = const [];

  /// La forma rehecha (`ExpenseEntryView`, `company_settings.new_screens`);
  /// `null` mientras no se sabe cuál toca.
  bool? _isNew = NewScreens.shared.known('gastos');

  /// Lo escrito queda en el equipo hasta guardarlo, con la identidad del gasto:
  /// si un intento anterior llegó, el siguiente no crea otro.
  final _draft = GlobalKey<FormDraftScopeState>();
  Future<String>? _draftClaim;
  String? _draftSlot;

  /// Los códigos de las cuentas en que más se anota.
  List<String> _usualAccounts = const [];
  bool _purchasesRead = false;
  bool _wantsPurchase = false;
  ({String id, String what, double total})? _saved;
  ExpenseEntryNote? _note;

  /// No hay un borrador que recuperar: se parte escribiendo el monto.
  bool _startsClean = false;

  @override
  void initState() {
    super.initState();
    _ocrFileHandoffService = context.read<OcrFileHandoffService>();
    _ocrFileHandoffService.addListener(_handleOcrFileHandoffChanged);
    _entryWatch = ExpenseEntryWatch(context.read<ExpenseService>().checkEntry)
      ..addListener(_handleEntryCheck);
    _amountController.addListener(_handleFormValueChanged);
    _referenceController.addListener(_lookAtEntry);
    _descriptionController.addListener(_handleDescriptionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
  }

  @override
  void dispose() {
    _newExpenseIdentity.renew();
    if (_draftSlot case final slot?) DraftSlots.release(slot);
    _entryWatch.dispose();
    _ocrFileHandoffService.removeListener(_handleOcrFileHandoffChanged);
    _amountController.removeListener(_handleFormValueChanged);
    _descriptionController.removeListener(_handleDescriptionChanged);
    _amountController.dispose();
    _descriptionController.dispose();
    _referenceController.dispose();
    _supplierController.dispose();
    _purchaseInvoiceSearchController.dispose();
    _purchaseInvoiceSearchFocusNode.dispose();
    super.dispose();
  }

  void _handleOcrFileHandoffChanged() {
    unawaited(_consumePendingQuickExpenseOcrFile());
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _lookAtEntry();
  }

  void _lookAtEntry() {
    _entryWatch.look((
      text: _descriptionController.text,
      supplierId: _selectedSupplier?.id,
      supplierName: _supplierController.text.trim(),
      total: _totalAmount,
      day: DateUtils.dateOnly(_expenseDate),
      document: _referenceController.text.trim(),
    ));
  }

  void _handleEntryCheck() {
    if (!mounted) return;
    setState(() {
      if (!_accountChosen) _suggestAccount(_entryWatch.check.accountId);
    });
  }

  void _suggestAccount(String? accountId) {
    final account =
        _accounts.where((account) => account.id == accountId).firstOrNull;
    if (account == null) {
      if (!_accountSuggested) return;
      _accountSuggested = false;
      _selectedAccount = _resolveDefaultAccount(_accounts);
      _selectedCategory =
          _resolveDefaultCategory(_categories, _selectedAccount);
      return;
    }
    _accountSuggested = true;
    _selectedAccount = account;
    _selectedCategory = _resolveCategoryForAccount(account);
  }

  bool get _hasIva => _documentType == ExpenseDocumentType.invoice;

  double get _totalAmount => _parseAmount(_amountController.text);

  double get _netAmount {
    if (!_hasIva || _totalAmount <= 0) return _totalAmount;
    if (_hasExactOcrTaxBreakdown) return _ocrNetAmount!;
    return _totalAmount / 1.19;
  }

  double get _ivaAmount {
    if (!_hasIva || _totalAmount <= 0) return 0;
    if (_hasExactOcrTaxBreakdown) return _ocrTaxAmount!;
    return _totalAmount - _netAmount;
  }

  bool get _hasExactOcrTaxBreakdown {
    final netAmount = _ocrNetAmount;
    final taxAmount = _ocrTaxAmount;
    final ocrTotal = _ocrTotalAmount;
    if (netAmount == null ||
        taxAmount == null ||
        ocrTotal == null ||
        netAmount < 0 ||
        taxAmount < 0 ||
        ocrTotal <= 0) {
      return false;
    }
    return (_totalAmount - ocrTotal).abs() < 0.01 &&
        (netAmount + taxAmount - ocrTotal).abs() <= 1;
  }

  String? get _resolvedSupplierRut {
    final selectedRut = _selectedSupplier?.rut?.trim();
    if (selectedRut != null && selectedRut.isNotEmpty) return selectedRut;

    final ocrRut = _ocrSupplierRut?.trim();
    final ocrSupplierName = _ocrSupplierName?.trim();
    if (ocrRut == null ||
        ocrRut.isEmpty ||
        ocrSupplierName == null ||
        ocrSupplierName.isEmpty) {
      return null;
    }
    return _normalizeSearchText(_supplierController.text) ==
            _normalizeSearchText(ocrSupplierName)
        ? ocrRut
        : null;
  }

  Iterable<shared_supplier.Supplier> get _supplierSuggestions {
    final query = RowSearch(_supplierController.text);
    if (query.isEmpty) {
      return const Iterable<shared_supplier.Supplier>.empty();
    }

    return _suppliers.where((supplier) {
      return query
          .matches([...supplier.identityNames, supplier.rut, supplier.phone]);
    }).take(6);
  }

  bool get _keepsTheBooks => erpCan(
      context.read<CurrentUserProfileService?>()?.profile,
      ErpAccess.accounting);

  Iterable<Expense> get _recentExpenses => _expenses.take(6);

  // Las cifras miran todos los gastos. Miraban los seis de la lista de abajo, y
  // «Este mes» decía $51.950 cuando iban $1.238.736 (2026-12-29).
  double _spentWhere(bool Function(DateTime day) counts) => _expenses
      .where((expense) =>
          expense.postingStatus != ExpensePostingStatus.voided &&
          counts(expense.issueDate))
      .fold(0, (sum, expense) => sum + expense.totalAmount);

  double get _monthExpenseTotal {
    final now = shopNow();
    return _spentWhere((day) => DateUtils.isSameMonth(day, now));
  }

  double get _todayExpenseTotal {
    final now = shopNow();
    return _spentWhere((day) => DateUtils.isSameDay(day, now));
  }

  Iterable<Expense> get _pendingExpenses => _expenses.where((expense) =>
      expense.postingStatus != ExpensePostingStatus.voided &&
      expense.paymentStatus != ExpensePaymentStatus.paid);

  double get _pendingBalanceTotal =>
      _pendingExpenses.fold(0, (sum, expense) => sum + expense.balance);

  PaymentMethod? get _selectedPaymentMethod {
    final selectedId = _selectedPaymentMethodId;
    if (selectedId == null) return null;

    for (final method in _paymentMethods) {
      if (method.id == selectedId) return method;
    }

    return null;
  }

  List<PurchaseInvoice> get _filteredPurchaseInvoices {
    final search = RowSearch(
        foldSearchText(_purchaseInvoiceSearchController.text)
            .replaceAll(RegExp(r'[^a-z0-9]+'), ' '));
    return _purchaseInvoices
        .where((invoice) =>
            search.isEmpty || search.matches(_purchaseInvoiceFields(invoice)))
        .take(12)
        .toList(growable: false);
  }

  void _handleFormValueChanged() {
    if (!mounted) return;
    // Lo que se avisó era de lo que había antes de seguir escribiendo.
    setState(() => _note = null);
  }

  void _handleDescriptionChanged() {
    if (_isUpdatingDescription) {
      return;
    }

    if (_descriptionWasAutoGenerated &&
        _descriptionController.text != _lastAutoDescription) {
      _descriptionWasAutoGenerated = false;
      _lastAutoDescription = null;
    }

    if (!mounted || _appliedTemplate != null) {
      _handleFormValueChanged();
      return;
    }

    final match = _findTemplateForText(_descriptionController.text);
    if (match != null) {
      _applyTemplate(
        match,
        overwriteAmount: false,
        overwriteDescription: false,
        showMessage: false,
      );
      return;
    }

    _handleFormValueChanged();
  }

  void _setDescriptionText(String value, {bool autoGenerated = false}) {
    _isUpdatingDescription = true;
    _descriptionController.text = value;
    _descriptionController.selection = TextSelection.collapsed(
      offset: _descriptionController.text.length,
    );
    _isUpdatingDescription = false;
    _descriptionWasAutoGenerated = autoGenerated;
    _lastAutoDescription = autoGenerated ? value : null;
  }

  int get _pendingExpenseCount => _pendingExpenses.length;

  Future<void> _loadData({bool refresh = false}) async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final accountingService = context.read<AccountingService>();
      final expenseService = context.read<ExpenseService>();
      final purchaseService = context.read<PurchaseService>();
      final paymentMethodService = context.read<PaymentMethodService>();

      // Si ya se sabía, esto lo deja al día para la próxima vez.
      final read = NewScreens.shared.isOn('gastos');
      final isNew = _isNew ?? await read;
      if (!mounted) return;
      if (isNew) {
        await _loadEntry(refresh: refresh);
        return;
      }
      if (_isNew == null) setState(() => _isNew = false);

      final results = await Future.wait([
        accountingService.getAccounts(),
        expenseService.fetchCategories(forceRefresh: refresh),
        expenseService.fetchExpenses(forceRefresh: refresh),
        purchaseService.getSuppliers(),
        paymentMethodService.loadPaymentMethods(forceRefresh: refresh),
        NumberGenerationService(tenants: context.read<TenantService>())
            .previewExpenseNumber(),
        expenseService.fetchTemplates(forceRefresh: refresh),
        purchaseService.getPurchaseInvoicesForList(forceRefresh: refresh),
      ]);

      final allAccounts = (results[0] as List<Account>)
          .where((account) =>
              account.type == AccountType.expense && account.isActive)
          .toList()
        ..sort((left, right) => left.code.compareTo(right.code));
      final categories = (results[1] as List<ExpenseCategory>)
        ..sort((left, right) => left.name.compareTo(right.name));
      final expenses = (results[2] as List<Expense>)
        ..sort((left, right) => right.issueDate.compareTo(left.issueDate));
      final suppliers = (results[3] as List<shared_supplier.Supplier>)
          .where((supplier) => supplier.isActive)
          .toList()
        ..sort((left, right) => left.name.compareTo(right.name));
      final methods =
          List<PaymentMethod>.from(paymentMethodService.outgoingPaymentMethods)
            ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
      final nextNumber = results[5] as String;
      final templates = (results[6] as List<ExpenseTemplate>)
          .where((template) => template.isActive)
          .toList()
        ..sort((left, right) {
          final priority = left.priority.compareTo(right.priority);
          if (priority != 0) return priority;
          return left.name.compareTo(right.name);
        });
      final purchaseInvoices = (results[7] as List<PurchaseInvoice>)
          .where((invoice) => invoice.id != null && invoice.id!.isNotEmpty)
          .take(40)
          .toList(growable: false);

      if (!mounted) return;

      setState(() {
        _accounts = allAccounts;
        _categories = categories;
        _expenses = expenses;
        _suppliers = suppliers;
        _paymentMethods = methods;
        _templates = templates;
        _purchaseInvoices = purchaseInvoices;

        _selectedAccount ??= _resolveDefaultAccount(allAccounts);
        _selectedCategory ??=
            _resolveDefaultCategory(categories, _selectedAccount);
        _selectedPaymentMethodId = _resolveSelectedPaymentMethodId(methods);

        _bannerMessage = 'Próximo folio: $nextNumber';
        _isLoading = false;
      });
      unawaited(_consumePendingQuickExpenseOcrFile());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = errorSentence(error);
      });
    }
  }

  /// Lo que pide la forma nueva. La de antes esperaba además todos los gastos y
  /// todas las compras, y mientras tanto no dejaba escribir ni el monto.
  Future<void> _loadEntry({bool refresh = false}) async {
    if (_isNew != true) setState(() => _isNew = true);
    if (_draftClaim == null) {
      final claim = _draftClaim = FormDrafts.claimNew('gasto:nuevo');
      unawaited(claim.then((slot) async {
        final user = FormDrafts.currentUserId();
        final written = user == null
            ? null
            : await FormDrafts.store.read(user, slot).catchError((_) => null);
        if (!mounted) {
          DraftSlots.release(slot);
          return;
        }
        setState(() {
          _draftSlot = slot;
          _startsClean = written == null;
        });
      }));
    }
    final accountingService = context.read<AccountingService>();
    final expenseService = context.read<ExpenseService>();
    final purchaseService = context.read<PurchaseService>();
    final paymentMethodService = context.read<PaymentMethodService>();
    // El orden de las categorías ayuda; sin él se ofrecen por su nombre.
    unawaited(expenseService.usualAccountCodes().then((codes) {
      if (mounted) setState(() => _usualAccounts = codes);
    }).catchError((Object error) {
      debugPrint('usual expense accounts failed: $error');
    }));
    final (accounts, categories, suppliers, _, templates) = await (
      accountingService.getAccounts(),
      expenseService.fetchCategories(forceRefresh: refresh),
      purchaseService.getSuppliers(),
      paymentMethodService.loadPaymentMethods(forceRefresh: refresh),
      expenseService.fetchTemplates(forceRefresh: refresh),
    ).wait;
    if (!mounted) return;
    setState(() {
      _accounts = [
        for (final account in accounts)
          if (account.type == AccountType.expense && account.isActive) account,
      ]..sort((left, right) => left.code.compareTo(right.code));
      _categories = categories.toList()
        ..sort((left, right) => left.name.compareTo(right.name));
      _suppliers = [
        for (final supplier in suppliers)
          if (supplier.isActive) supplier,
      ]..sort((left, right) => left.name.compareTo(right.name));
      _paymentMethods = paymentMethodService.outgoingPaymentMethods.toList()
        ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
      _templates = [
        for (final template in templates)
          if (template.isActive) template,
      ]..sort((left, right) => left.name.compareTo(right.name));
      _selectedAccount ??= _resolveDefaultAccount(_accounts);
      _selectedCategory ??=
          _resolveDefaultCategory(_categories, _selectedAccount);
      _selectedPaymentMethodId =
          _resolveSelectedPaymentMethodId(_paymentMethods);
      _isLoading = false;
    });
    unawaited(_consumePendingQuickExpenseOcrFile());
  }

  /// Las compras se leen recién cuando alguien busca de cuál es el flete.
  Future<void> _readPurchases() async {
    if (_purchasesRead) return;
    try {
      final purchases =
          await context.read<PurchaseService>().getPurchaseInvoicesForList();
      if (!mounted) return;
      setState(() {
        _purchasesRead = true;
        _purchaseInvoices = purchases
            .where((invoice) => invoice.id != null && invoice.id!.isNotEmpty)
            .take(40)
            .toList(growable: false);
      });
    } catch (error) {
      _showMessage('No se pudieron leer las compras: ${errorWords(error)}',
          isError: true);
    }
  }

  Future<void> _consumePendingQuickExpenseOcrFile() async {
    if (!mounted ||
        _isLoading ||
        _isSaving ||
        _isProcessingOcrFile ||
        !_ocrFileHandoffService.hasPendingFor(
          OcrFileHandoffTarget.quickExpense,
        )) {
      return;
    }

    final payload =
        _ocrFileHandoffService.take(OcrFileHandoffTarget.quickExpense);
    if (payload == null || !mounted) return;

    setState(() => _activeTab = _QuickExpenseTab.capture);
    await _processQuickExpenseOcrFile(
      fileName: payload.fileName,
      bytes: payload.bytes,
      extension: payload.extension,
      sourceSupplierId: payload.sourceSupplierId,
      sourceSupplierName: payload.sourceSupplierName,
    );
  }

  Account? _resolveDefaultAccount(List<Account> accounts) {
    if (accounts.isEmpty) return null;
    for (final preferredCode in ['6205', '6801']) {
      final match = accounts.where((account) => account.code == preferredCode);
      if (match.isNotEmpty) return match.first;
    }
    return null;
  }

  ExpenseCategory? _resolveDefaultCategory(
    List<ExpenseCategory> categories,
    Account? selectedAccount,
  ) {
    if (categories.isEmpty) return null;
    if (selectedAccount != null) {
      final matchingCategories = categories.where(
        (category) => category.defaultAccountId == selectedAccount.id,
      );
      if (matchingCategories.isNotEmpty) {
        return matchingCategories.first;
      }
    }
    return null;
  }

  PaymentMethod? _resolveDefaultPaymentMethod(List<PaymentMethod> methods) {
    if (methods.isEmpty) return null;
    for (final preferredCode in ['cash', 'transfer', 'card']) {
      final match = methods.where((method) => method.code == preferredCode);
      if (match.isNotEmpty) return match.first;
    }
    return methods.first;
  }

  String? _resolveSelectedPaymentMethodId(List<PaymentMethod> methods) {
    if (methods.isEmpty) return null;

    final currentId = _selectedPaymentMethodId;
    if (currentId != null) {
      for (final method in methods) {
        if (method.id == currentId) return currentId;
      }
    }

    return _resolveDefaultPaymentMethod(methods)?.id;
  }

  ExpenseTemplate? _findTemplateForCategory(ExpenseCategory category) {
    for (final template in _templates) {
      if (template.triggerCategoryId == category.id ||
          template.defaultCategoryId == category.id) {
        return template;
      }
    }
    return null;
  }

  ExpenseTemplate? _findTemplateForSupplier(shared_supplier.Supplier supplier) {
    for (final template in _templates) {
      if (template.triggerSupplierId == supplier.id ||
          template.defaultSupplierId == supplier.id) {
        return template;
      }
    }
    return null;
  }

  ExpenseTemplate? _findTemplateForText(String rawText) {
    final text = _normalizeSearchText(rawText);
    if (text.length < 3) return null;

    for (final template in _templates) {
      for (final keyword in template.triggerKeywords) {
        final normalizedKeyword = _normalizeSearchText(keyword);
        if (normalizedKeyword.length >= 3 && text.contains(normalizedKeyword)) {
          return template;
        }
      }
    }
    return null;
  }

  String _normalizeSearchText(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[áàäâ]'), 'a')
        .replaceAll(RegExp(r'[éèëê]'), 'e')
        .replaceAll(RegExp(r'[íìïî]'), 'i')
        .replaceAll(RegExp(r'[óòöô]'), 'o')
        .replaceAll(RegExp(r'[úùüû]'), 'u')
        .replaceAll('ñ', 'n')
        .trim();
  }

  void _applyTemplate(
    ExpenseTemplate template, {
    bool overwriteAmount = true,
    bool overwriteDescription = true,
    bool showMessage = true,
  }) {
    final categoryId = template.defaultCategoryId ?? template.triggerCategoryId;
    final accountId = template.defaultAccountId;
    final supplierId = template.defaultSupplierId ?? template.triggerSupplierId;

    ExpenseCategory? category;
    if (categoryId != null) {
      for (final item in _categories) {
        if (item.id == categoryId) {
          category = item;
          break;
        }
      }
    }

    Account? account;
    if (accountId != null) {
      for (final item in _accounts) {
        if (item.id == accountId) {
          account = item;
          break;
        }
      }
    }

    shared_supplier.Supplier? supplier;
    if (supplierId != null) {
      for (final item in _suppliers) {
        if (item.id == supplierId) {
          supplier = item;
          break;
        }
      }
    }

    PaymentMethod? method;
    final methodId = template.defaultPaymentMethodId;
    if (methodId != null) {
      for (final item in _paymentMethods) {
        if (item.id == methodId) {
          method = item;
          break;
        }
      }
    }

    Account? categoryAccount;
    final categoryAccountId = category?.defaultAccountId;
    if (categoryAccountId != null) {
      for (final item in _accounts) {
        if (item.id == categoryAccountId) {
          categoryAccount = item;
          break;
        }
      }
    }

    final previous = _appliedTemplate;
    setState(() {
      _appliedTemplate = template;
      _selectedCategory = category ?? _selectedCategory;
      _selectedAccount = account ?? categoryAccount ?? _selectedAccount;
      _accountChosen |= (account ?? categoryAccount) != null;
      _selectedSupplier = supplier ?? _selectedSupplier;
      if (supplier != null) {
        _supplierController.text = supplier.name;
      } else if ((template.defaultSupplierName ?? '').isNotEmpty) {
        _supplierController.text = template.defaultSupplierName!;
      }
      if (method != null) {
        _selectedPaymentMethodId = method.id;
      }
      _documentType = template.defaultDocumentType;
      // Sin monto propio, la plantilla deja el que ya se escribió: elegir a
      // Starken después del monto lo dejaba en 0 (2026-12-29).
      if (overwriteAmount && template.hasDefaultAmount) {
        _amountController.text =
            _numberFormat.format(template.defaultAmount!.round());
      }
      final said = (template.defaultDescription ?? '').trim();
      if (overwriteDescription &&
          (said.isNotEmpty ||
              _descriptionController.text.trim() ==
                  previous?.defaultDescription?.trim())) {
        _setDescriptionText(said);
      } else if (_descriptionController.text.trim().isEmpty &&
          (template.defaultDescription ?? '').trim().isNotEmpty) {
        _setDescriptionText(template.defaultDescription!.trim());
      }
      _linkToPurchaseInvoice = template.linkPurchaseInvoice;
      _selectedLinkKind = template.linkKind;
      if (!template.linkPurchaseInvoice) {
        _selectedPurchaseInvoice = null;
      }
      if (overwriteDescription &&
          template.linkPurchaseInvoice &&
          (template.defaultDescription ?? '').trim().isEmpty) {
        _applyLinkedInvoiceDescription(force: true);
      }
    });

    if (showMessage) {
      _showMessage('Plantilla aplicada: ${template.name}', isError: false);
    }
  }

  void _applyLinkedInvoiceDescription({bool force = false}) {
    final invoice = _selectedPurchaseInvoice;
    if (!_linkToPurchaseInvoice || invoice == null) return;

    final generated = _buildLinkedPurchaseDescription(invoice);
    final canReplace = force ||
        _descriptionWasAutoGenerated ||
        _descriptionController.text.trim().isEmpty;

    if (!canReplace) return;
    _setDescriptionText(generated, autoGenerated: true);
  }

  String _buildLinkedPurchaseDescription(PurchaseInvoice invoice) {
    final invoiceNumber = invoice.invoiceNumber.trim().isEmpty
        ? 'factura de compra'
        : 'compra ${invoice.invoiceNumber.trim()}';
    final supplier = (invoice.supplierName ?? '').trim();
    final suffix = supplier.isEmpty ? '' : ' · $supplier';

    switch (_selectedLinkKind) {
      case 'delivery':
        return 'Entrega / transporte $invoiceNumber$suffix';
      case 'import_cost':
        return 'Costo de importación $invoiceNumber$suffix';
      default:
        return 'Gasto relacionado $invoiceNumber$suffix';
    }
  }

  void _clearAppliedTemplate() {
    setState(() {
      _appliedTemplate = null;
    });
  }

  Future<void> _deleteAppliedTemplate() async {
    final template = _appliedTemplate;
    if (template?.id == null) return;
    final expenseService = context.read<ExpenseService>();

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar plantilla'),
        content: Text('¿Eliminar "${template!.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (shouldDelete != true || !mounted) return;

    try {
      await expenseService.deleteTemplate(template!.id!);
      if (!mounted) return;
      setState(() {
        _templates = _templates
            .where((item) => item.id != template.id)
            .toList(growable: false);
        _appliedTemplate = null;
      });
      _showMessage('Plantilla eliminada.', isError: false);
    } catch (error) {
      _showMessage('No se pudo eliminar la plantilla: ${errorWords(error)}',
          isError: true);
    }
  }

  Future<void> _pickExpenseDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _expenseDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      locale: const Locale('es', 'CL'),
    );

    if (pickedDate == null || !mounted) return;
    setState(() => _chosenDate = pickedDate);
  }

  void _selectCategory(ExpenseCategory category) {
    setState(() {
      _selectedCategory = category;
      _accountChosen = true;
      if (category.defaultAccountId != null) {
        for (final account in _accounts) {
          if (account.id == category.defaultAccountId) {
            _selectedAccount = account;
            break;
          }
        }
      }
    });

    final template = _findTemplateForCategory(category);
    if (template != null) _applyTemplateBeside(template);
  }

  /// La que trae un proveedor o una categoría: completa lo que falta y no pisa lo
  /// que ya se escribió.
  void _applyTemplateBeside(ExpenseTemplate template) => _applyTemplate(
        template,
        overwriteAmount: _amountController.text.trim().isEmpty,
        overwriteDescription: _descriptionController.text.trim().isEmpty,
        showMessage: _isNew != true,
      );

  void _selectSupplier(shared_supplier.Supplier supplier) {
    setState(() {
      _selectedSupplier = supplier;
      if (_supplierController.text != supplier.name) {
        _supplierController.text = supplier.name;
      }
    });

    final template = _findTemplateForSupplier(supplier);
    if (template != null) _applyTemplateBeside(template);
  }

  void _clearSupplier() {
    setState(() {
      _selectedSupplier = null;
      _supplierController.clear();
      if (_appliedTemplate?.triggerSupplierId != null ||
          _appliedTemplate?.defaultSupplierId != null) {
        _appliedTemplate = null;
      }
    });
  }

  Future<void> _saveQuickExpense() async {
    FocusScope.of(context).unfocus();

    if (_selectedAccount?.id == null) {
      _showMessage('Selecciona una cuenta de gasto.', isError: true);
      return;
    }

    if (_selectedPaymentMethod == null) {
      _showMessage('Selecciona un método de pago.', isError: true);
      return;
    }

    if (_totalAmount <= 0) {
      _showMessage('Ingresa un monto válido.', isError: true);
      return;
    }

    if (_isNew != true &&
        _linkToPurchaseInvoice &&
        _selectedPurchaseInvoice == null) {
      _showMessage(
        'Selecciona la factura de compra relacionada.',
        isError: true,
      );
      return;
    }

    final description = _descriptionController.text.trim();
    final supplierName =
        _selectedSupplier?.name ?? _supplierController.text.trim();
    final expenseService = context.read<ExpenseService>();
    final tenants = context.read<TenantService>();

    final tenantId = await tenants.getTenantId();
    if (tenantId == null) {
      _showMessage('No se pudo obtener el tenant actual.', isError: true);
      return;
    }

    setState(() {
      _isSaving = true;
      _note = null;
    });

    try {
      final expenseNumber =
          await NumberGenerationService(tenants: tenants).nextExpenseNumber();
      final now = DateTime.now();
      final expense = Expense(
        tenantId: tenantId,
        expenseNumber: expenseNumber,
        categoryId: _selectedCategory?.id,
        supplierId: _selectedSupplier?.id,
        supplierName: supplierName.isEmpty ? null : supplierName,
        supplierRut: _resolvedSupplierRut,
        documentType: _documentType,
        documentNumber: _referenceController.text.trim().isEmpty
            ? null
            : _referenceController.text.trim(),
        issueDate: _expenseDate,
        currency: 'CLP',
        exchangeRate: 1,
        postingStatus: ExpensePostingStatus.posted,
        paymentStatus: ExpensePaymentStatus.paid,
        subtotal: _netAmount,
        taxAmount: _ivaAmount,
        totalAmount: _totalAmount,
        amountPaid: _totalAmount,
        balance: 0,
        notes: description.isEmpty ? null : description,
        reference: _referenceController.text.trim().isEmpty
            ? null
            : _referenceController.text.trim(),
        approvalStatus: ExpenseApprovalStatus.approved,
        postedAt: now,
        paidAt: now,
        paymentAccountId: _selectedPaymentMethod!.accountId,
        paymentMethodId: _selectedPaymentMethod!.id,
        updatedAt: now,
        lines: [
          ExpenseLine(
            tenantId: tenantId,
            lineIndex: 0,
            accountId: _selectedAccount!.id!,
            accountCode: _selectedAccount!.code,
            accountName: _selectedAccount!.name,
            description: description.isEmpty ? null : description,
            quantity: 1,
            unitPrice: _netAmount,
            subtotal: _netAmount,
            taxRate: _hasIva ? 19.0 : 0.0,
            taxAmount: _ivaAmount,
            total: _totalAmount,
          ),
        ],
      );

      final claim = _draftClaim;
      final savedExpense = await expenseService.saveExpense(
        expense,
        recordId: claim == null
            ? _newExpenseIdentity.take()
            : await RecordIdentities.of(await claim),
      );
      _newExpenseIdentity.renew();
      final selectedPurchaseInvoice = _selectedPurchaseInvoice;
      if (selectedPurchaseInvoice?.id != null &&
          selectedPurchaseInvoice!.id!.isNotEmpty &&
          savedExpense.id != null) {
        await expenseService.saveExpenseLink(
          ExpenseLink(
            tenantId: tenantId,
            expenseId: savedExpense.id!,
            purchaseInvoiceId: selectedPurchaseInvoice.id!,
            linkKind: _selectedLinkKind,
            allocatedAmount: _totalAmount,
            notes: description.isEmpty ? null : description,
          ),
        );
      }
      if (!mounted) return;

      setState(() {
        _amountController.clear();
        _setDescriptionText('');
        _referenceController.clear();
        _chosenDate = null;
        _documentType = ExpenseDocumentType.receipt;
        _accountChosen = false;
        _appliedTemplate = null;
        _selectedPurchaseInvoice = null;
        _linkToPurchaseInvoice = false;
        _selectedLinkKind = 'general';
      });
      _clearSupplier();
      if (_isNew == true) {
        _startNext(savedExpense, description, supplierName);
        return;
      }
      await _loadData(refresh: true);
      _showMessage('Gasto $expenseNumber registrado.', isError: false);
    } catch (error) {
      if (_isNew == true) {
        if (mounted) {
          setState(() => _note =
              expenseSaveFailure(error, failed: 'No se pudo registrar'));
        }
      } else if (error is ErpConnectionException && error.kept) {
        // Quedó en el equipo: se dice qué va a pasar, sin «No se pudo».
        if (mounted) {
          setState(() => _bannerMessage = error.message);
          showSaveFailure(context, error,
              failed: 'No se pudo registrar el gasto');
        }
      } else {
        _showMessage('No se pudo registrar el gasto: ${errorWords(error)}',
            isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  /// El gasto quedó guardado y vacío para el siguiente: la categoría y el medio
  /// vuelven a los de siempre, que si no el próximo nacía con los del anterior.
  void _startNext(Expense saved, String description, String supplierName) {
    setState(() {
      _selectedPaymentMethodId =
          _resolveDefaultPaymentMethod(_paymentMethods)?.id;
      _selectedAccount = _resolveDefaultAccount(_accounts);
      _selectedCategory =
          _resolveDefaultCategory(_categories, _selectedAccount);
      _accountSuggested = false;
      _wantsPurchase = false;
      if (saved.id case final id?) {
        _saved = (
          id: id,
          what: description.isNotEmpty ? description : supplierName,
          total: saved.totalAmount,
        );
      }
    });
    _draft.currentState?.markSaved();
    widget.onSaved?.call();
  }

  void _showMessage(String message, {required bool isError}) {
    if (_isNew == true) {
      if (mounted) {
        setState(
            () => _note = (text: message, isProblem: isError, isSafe: false));
      }
      return;
    }
    setState(() {
      _bannerMessage = message;
    });

    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? Colors.red.shade600 : Colors.green.shade600,
      ),
    );
  }

  Future<void> _saveCurrentAsTemplate() {
    return _openTemplateEditor();
  }

  Future<void> _editAppliedTemplate() {
    final template = _appliedTemplate;
    if (template == null) {
      return _saveCurrentAsTemplate();
    }
    return _openTemplateEditor(template: template);
  }

  Future<void> _openTemplateEditor({ExpenseTemplate? template}) async {
    if (_selectedAccount?.id == null) {
      _showMessage('Selecciona una cuenta antes de guardar plantilla.',
          isError: true);
      return;
    }

    final expenseService = context.read<ExpenseService>();
    final tenantId = await TenantService().getTenantId();
    if (tenantId == null) {
      _showMessage('No se pudo obtener el tenant actual.', isError: true);
      return;
    }
    if (!mounted) return;

    final isEditing = template != null;
    final suggestedName = _selectedCategory?.name ??
        _selectedSupplier?.name ??
        (_descriptionController.text.trim().isEmpty
            ? 'Gasto frecuente'
            : _descriptionController.text.trim());
    final nameController =
        TextEditingController(text: template?.name ?? suggestedName);
    final customRecurrenceController = TextEditingController(
      text: _isPresetPeriod(template?.recurrenceIntervalMonths)
          ? ''
          : (template?.recurrenceIntervalMonths?.toString() ?? ''),
    );
    final customReviewController = TextEditingController(
      text: _isPresetPeriod(_reviewIntervalMonths(template))
          ? ''
          : (_reviewIntervalMonths(template)?.toString() ?? ''),
    );

    var linkToPurchaseInvoice =
        template?.linkPurchaseInvoice ?? _linkToPurchaseInvoice;
    var linkKind = template?.linkKind ?? _selectedLinkKind;
    var isRecurring = template?.recurrenceIntervalMonths != null ||
        template?.nextDueDate != null;
    var recurrencePeriod =
        _periodPreset(template?.recurrenceIntervalMonths ?? 1);
    var recurrenceStartDate = template?.nextDueDate ?? _expenseDate;
    var reviewAmount = template?.nextReviewDate != null;
    var reviewPeriod = _periodPreset(_reviewIntervalMonths(template) ?? 6);
    var reviewDate = template?.nextReviewDate ??
        DateTime(
          DateTime.now().year,
          DateTime.now().month + 6,
          DateTime.now().day,
        );
    var reminderDays = template?.reviewReminderDays ?? 15;

    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogTheme = Theme.of(dialogContext);
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(isEditing
                ? 'Editar plantilla de gasto'
                : 'Guardar plantilla de gasto'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Nombre',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: isRecurring,
                      onChanged: (value) => setDialogState(
                        () => isRecurring = value,
                      ),
                      title: const Text('Gasto recurrente'),
                      subtitle: const Text(
                        'Para arriendo, servicios, suscripciones o pagos que vuelven.',
                      ),
                    ),
                    if (isRecurring) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey('recurrence-$recurrencePeriod'),
                        initialValue: recurrencePeriod,
                        decoration: const InputDecoration(
                          labelText: 'Frecuencia',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '1',
                            child: Text('Mensual'),
                          ),
                          DropdownMenuItem(
                            value: '2',
                            child: Text('Cada 2 meses'),
                          ),
                          DropdownMenuItem(
                            value: '3',
                            child: Text('Trimestral'),
                          ),
                          DropdownMenuItem(
                            value: '6',
                            child: Text('Semestral'),
                          ),
                          DropdownMenuItem(
                            value: '12',
                            child: Text('Anual'),
                          ),
                          DropdownMenuItem(
                            value: 'custom',
                            child: Text('Personalizada'),
                          ),
                        ],
                        onChanged: (value) => setDialogState(
                          () => recurrencePeriod = value ?? '1',
                        ),
                      ),
                      if (recurrencePeriod == 'custom') ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: customRecurrenceController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Cada cuántos meses',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await _pickTemplateDate(
                            dialogContext,
                            recurrenceStartDate,
                          );
                          if (picked == null) return;
                          setDialogState(() => recurrenceStartDate = picked);
                        },
                        icon: const Icon(Icons.event_repeat_rounded, size: 18),
                        label: Text(
                          'Desde / próximo pago: ${_formatFullDate(recurrenceStartDate)}',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: reviewAmount,
                      onChanged: (value) => setDialogState(
                        () => reviewAmount = value,
                      ),
                      title: const Text('Revisar monto'),
                      subtitle: const Text(
                        'Para montos fijos que cambian cada cierto periodo.',
                      ),
                    ),
                    if (reviewAmount) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey('review-$reviewPeriod'),
                        initialValue: reviewPeriod,
                        decoration: const InputDecoration(
                          labelText: 'Frecuencia de revisión',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '1',
                            child: Text('Mensual'),
                          ),
                          DropdownMenuItem(
                            value: '3',
                            child: Text('Trimestral'),
                          ),
                          DropdownMenuItem(
                            value: '6',
                            child: Text('Semestral'),
                          ),
                          DropdownMenuItem(
                            value: '12',
                            child: Text('Anual'),
                          ),
                          DropdownMenuItem(
                            value: 'custom',
                            child: Text('Personalizada'),
                          ),
                        ],
                        onChanged: (value) => setDialogState(
                          () => reviewPeriod = value ?? '6',
                        ),
                      ),
                      if (reviewPeriod == 'custom') ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: customReviewController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Revisar cada cuántos meses',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await _pickTemplateDate(
                            dialogContext,
                            reviewDate,
                          );
                          if (picked == null) return;
                          setDialogState(() => reviewDate = picked);
                        },
                        icon: const Icon(Icons.notification_important_outlined,
                            size: 18),
                        label: Text(
                          'Primera revisión: ${_formatFullDate(reviewDate)}',
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        key: ValueKey('reminder-$reminderDays'),
                        initialValue: reminderDays,
                        decoration: const InputDecoration(
                          labelText: 'Avisar antes',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 0, child: Text('El mismo día')),
                          DropdownMenuItem(
                              value: 7, child: Text('7 días antes')),
                          DropdownMenuItem(
                              value: 15, child: Text('15 días antes')),
                          DropdownMenuItem(
                              value: 30, child: Text('30 días antes')),
                          DropdownMenuItem(
                              value: 60, child: Text('60 días antes')),
                        ],
                        onChanged: (value) => setDialogState(
                          () => reminderDays = value ?? 15,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: linkToPurchaseInvoice,
                      onChanged: (value) => setDialogState(
                        () => linkToPurchaseInvoice = value,
                      ),
                      title: const Text('Pedir factura de compra relacionada'),
                      subtitle: const Text(
                        'Útil para fletes o costos que pertenecen a una compra.',
                      ),
                    ),
                    if (linkToPurchaseInvoice) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: ValueKey('link-kind-$linkKind'),
                        initialValue: linkKind,
                        decoration: const InputDecoration(
                          labelText: 'Tipo de vínculo',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'delivery',
                            child: Text('Entrega / transporte'),
                          ),
                          DropdownMenuItem(
                            value: 'import_cost',
                            child: Text('Costo de importación'),
                          ),
                          DropdownMenuItem(
                            value: 'general',
                            child: Text('Relacionado'),
                          ),
                        ],
                        onChanged: (value) => setDialogState(
                          () => linkKind = value ?? 'general',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Se guardarán los valores actuales del panel: proveedor, cuenta, categoría, pago, documento y monto.',
                      style: dialogTheme.textTheme.bodySmall?.copyWith(
                        color: dialogTheme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(isEditing ? 'Actualizar' : 'Guardar'),
              ),
            ],
          ),
        );
      },
    );

    final templateName = nameController.text.trim();
    final recurrenceMonths = isRecurring
        ? _periodMonthsFromSelection(
            recurrencePeriod,
            customRecurrenceController.text,
          )
        : null;
    final reviewMonths = reviewAmount
        ? _periodMonthsFromSelection(reviewPeriod, customReviewController.text)
        : null;

    nameController.dispose();
    customRecurrenceController.dispose();
    customReviewController.dispose();

    if (shouldSave != true) return;

    if (templateName.isEmpty) {
      _showMessage('La plantilla necesita nombre.', isError: true);
      return;
    }
    if (isRecurring && recurrenceMonths == null) {
      _showMessage('Define una frecuencia recurrente válida.', isError: true);
      return;
    }
    if (reviewAmount && reviewMonths == null) {
      _showMessage('Define una frecuencia de revisión válida.', isError: true);
      return;
    }

    setState(() => _isSavingTemplate = true);
    try {
      final description = _descriptionController.text.trim();
      final templateDescription =
          _descriptionWasAutoGenerated ? '' : description;
      final keywords = <String>{
        ...?template?.triggerKeywords,
        if (_selectedCategory != null) _selectedCategory!.name,
        if (_selectedSupplier != null) ..._selectedSupplier!.identityNames,
        if (templateDescription.isNotEmpty) templateDescription,
      }.where((value) => value.trim().length >= 3).toList(growable: false);

      final metadata =
          Map<String, dynamic>.from(template?.metadata ?? const {});
      if (reviewAmount && reviewMonths != null) {
        metadata['amount_review_interval_months'] = reviewMonths;
      } else {
        metadata.remove('amount_review_interval_months');
      }
      if (isRecurring && recurrenceMonths != null) {
        metadata['recurrence_started_at'] =
            recurrenceStartDate.toIso8601String();
      } else {
        metadata.remove('recurrence_started_at');
      }

      final editedTemplate = ExpenseTemplate(
        id: template?.id,
        tenantId: template?.tenantId.isNotEmpty == true
            ? template!.tenantId
            : tenantId,
        name: templateName,
        isActive: template?.isActive ?? true,
        priority: template?.priority ?? 100,
        triggerCategoryId: _selectedCategory?.id ?? template?.triggerCategoryId,
        triggerSupplierId: _selectedSupplier?.id ?? template?.triggerSupplierId,
        triggerKeywords: keywords,
        defaultCategoryId: _selectedCategory?.id ?? template?.defaultCategoryId,
        defaultSupplierId: _selectedSupplier?.id ?? template?.defaultSupplierId,
        defaultSupplierName:
            _selectedSupplier?.name ?? template?.defaultSupplierName,
        defaultSupplierRut:
            _selectedSupplier?.rut ?? template?.defaultSupplierRut,
        defaultAccountId: _selectedAccount!.id ?? template?.defaultAccountId,
        defaultPaymentMethodId:
            _selectedPaymentMethodId ?? template?.defaultPaymentMethodId,
        defaultDocumentType: _documentType,
        defaultAmount: _totalAmount,
        defaultDescription: templateDescription,
        defaultTaxRate: _hasIva ? 19 : 0,
        recurrenceIntervalMonths: recurrenceMonths,
        nextDueDate: isRecurring ? recurrenceStartDate : null,
        nextReviewDate: reviewAmount ? reviewDate : null,
        reviewReminderDays: reviewAmount ? reminderDays : 15,
        linkPurchaseInvoice: linkToPurchaseInvoice,
        linkKind: linkKind,
        notes: template?.notes,
        metadata: metadata,
        createdBy: template?.createdBy,
        createdAt: template?.createdAt,
      );

      final saved = await expenseService.saveTemplate(editedTemplate);
      if (!mounted) return;
      setState(() {
        _templates = [
          ..._templates.where((item) => item.id != saved.id),
          saved,
        ]..sort((left, right) {
            final priority = left.priority.compareTo(right.priority);
            if (priority != 0) return priority;
            return left.name.compareTo(right.name);
          });
        _appliedTemplate = saved;
      });
      _showMessage(
        isEditing
            ? 'Plantilla actualizada: ${saved.name}'
            : 'Plantilla guardada: ${saved.name}',
        isError: false,
      );
    } catch (error) {
      _showMessage(
        isEditing
            ? 'No se pudo actualizar la plantilla: ${errorWords(error)}'
            : 'No se pudo guardar la plantilla: ${errorWords(error)}',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isSavingTemplate = false);
      }
    }
  }

  bool _isPresetPeriod(int? months) {
    return months == null || const {1, 2, 3, 6, 12}.contains(months);
  }

  String _periodPreset(int months) {
    return _isPresetPeriod(months) ? months.toString() : 'custom';
  }

  int? _periodMonthsFromSelection(String selection, String customValue) {
    if (selection != 'custom') {
      return int.tryParse(selection);
    }
    final value = int.tryParse(customValue.trim());
    if (value == null || value <= 0) return null;
    return value;
  }

  int? _reviewIntervalMonths(ExpenseTemplate? template) {
    final raw = template?.metadata['amount_review_interval_months'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  Future<DateTime?> _pickTemplateDate(
    BuildContext dialogContext,
    DateTime initialDate,
  ) {
    return showDatePicker(
      context: dialogContext,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
      locale: const Locale('es', 'CL'),
    );
  }

  String _formatFullDate(DateTime date) {
    return DateFormat('dd/MM/yyyy', 'es_CL').format(date);
  }

  Future<void> _openExpenseOcrDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final windowSize = MediaQuery.of(dialogContext).size;
        return Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            width:
                ((windowSize.width - 32).clamp(420.0, 900.0) as num).toDouble(),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: ((windowSize.height - 40).clamp(420.0, 780.0) as num)
                    .toDouble(),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                      child: IconButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.close),
                        tooltip: 'Cerrar',
                      ),
                    ),
                  ),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: OCRUploadWidget(
                        documentType: OCRDocumentType.invoice,
                        showPreview: true,
                        showLineItemReview: false,
                        title: 'Escanear gasto',
                        supplierId: _selectedSupplier?.id,
                        supplierName: _selectedSupplier?.name,
                        onComplete: (parsedInvoice) {
                          Navigator.of(dialogContext).pop();
                          _applyOcrData(parsedInvoice);
                        },
                        onError: (error) {
                          _showMessage('OCR: ${errorWords(error)}',
                              isError: true);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickQuickExpenseOcrFile() async {
    if (_isSaving || _isProcessingOcrFile) return;

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: _supportedQuickOcrExtensions.toList(),
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('No se pudo leer el archivo seleccionado.');
      }

      await _processQuickExpenseOcrFile(
        fileName: file.name,
        bytes: bytes,
        extension: _fileExtension(file.name, fallback: file.extension),
      );
    } catch (error) {
      _showMessage('OCR: ${errorWords(error)}', isError: true);
      if (mounted) {
        setState(() => _isProcessingOcrFile = false);
      }
    }
  }

  Future<void> _handleDroppedQuickExpenseFiles(List<DropItem> files) async {
    if (_isSaving || _isProcessingOcrFile) return;

    try {
      DropItem? selectedFile;
      for (final file in files) {
        final name = _dropFileName(file);
        if (_supportedQuickOcrExtensions.contains(_fileExtension(name))) {
          selectedFile = file;
          break;
        }
      }

      if (selectedFile == null) {
        throw Exception('Usa un PDF o imagen compatible.');
      }

      if (files.length > 1) {
        _showMessage(
          'OCR usará ${_dropFileName(selectedFile)}.',
          isError: false,
        );
      }

      final fileName = _dropFileName(selectedFile);
      await _processQuickExpenseOcrFile(
        fileName: fileName,
        bytes: await selectedFile.readAsBytes(),
        extension: _fileExtension(fileName),
      );
    } catch (error) {
      _showMessage('OCR: ${errorWords(error)}', isError: true);
      if (mounted) {
        setState(() {
          _isProcessingOcrFile = false;
          _isDraggingOcrFile = false;
        });
      }
    }
  }

  Future<void> _processQuickExpenseOcrFile({
    required String fileName,
    required Uint8List bytes,
    required String extension,
    String? sourceSupplierId,
    String? sourceSupplierName,
  }) async {
    if (bytes.isEmpty) {
      throw Exception('El archivo está vacío.');
    }

    setState(() {
      _isProcessingOcrFile = true;
      _isDraggingOcrFile = false;
      _ocrFileName = fileName;
      _bannerMessage = 'Leyendo $fileName...';
    });

    try {
      final normalizedExtension =
          extension.isNotEmpty ? extension : _inferQuickOcrExtension(bytes);
      ParsedInvoice? directInvoice;
      ParsedInvoice? cloudInvoice;

      if (normalizedExtension == 'pdf') {
        directInvoice = await _pdfParserService.parseInvoiceFromBytes(
          bytes,
          filename: fileName,
        );
      }

      if (directInvoice == null ||
          _quickExpenseNeedsCloudOcr(directInvoice, normalizedExtension)) {
        try {
          final response =
              await _veryfiProxyService.parseInvoiceFromBytes(bytes, fileName);
          cloudInvoice = VeryfiAdapter.toParsedInvoice(response);
        } catch (error) {
          if (!_quickExpenseHasUsableData(directInvoice)) rethrow;
          debugPrint(
            '⚠️ Cloud OCR failed; keeping usable PDF extraction: $error',
          );
        }
      }

      final parsedInvoice = _mergeQuickExpenseOcrInvoices(
        directInvoice,
        cloudInvoice,
      );
      if (!_quickExpenseHasUsableData(parsedInvoice)) {
        throw Exception(
          'No se reconocieron datos utilizables. Revisa que el documento sea '
          'legible e inténtalo nuevamente.',
        );
      }
      final ocrResult = _buildQuickExpenseOcrResult(
        parsedInvoice!,
        fileName: fileName,
        sourceSupplierId: sourceSupplierId,
        sourceSupplierName: sourceSupplierName,
      );
      _applyQuickExpenseOcrResult(ocrResult);
    } catch (error) {
      _showMessage('No se pudo leer el comprobante: ${errorWords(error)}',
          isError: true);
    } finally {
      if (mounted) {
        setState(() => _isProcessingOcrFile = false);
        if (_ocrFileHandoffService.hasPendingFor(
          OcrFileHandoffTarget.quickExpense,
        )) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(_consumePendingQuickExpenseOcrFile());
          });
        }
      }
    }
  }

  bool _quickExpenseNeedsCloudOcr(
    ParsedInvoice parsedInvoice,
    String extension,
  ) {
    if (extension != 'pdf') return true;
    if (_looksLikePaymentReceipt(parsedInvoice.rawText)) return false;

    final total = parsedInvoice.total;
    final supplierName = (parsedInvoice.supplierName ?? '').trim();
    final hasDocumentIdentity =
        (parsedInvoice.invoiceNumber ?? '').trim().isNotEmpty ||
            (parsedInvoice.rut ?? '').trim().isNotEmpty;
    return total == null ||
        total <= 0 ||
        parsedInvoice.date == null ||
        !_isPlausibleOcrSupplierName(supplierName) ||
        !hasDocumentIdentity;
  }

  bool _quickExpenseHasUsableData(ParsedInvoice? parsedInvoice) {
    if (parsedInvoice == null) return false;
    return (parsedInvoice.total ?? 0) > 0 ||
        parsedInvoice.date != null ||
        (parsedInvoice.invoiceNumber ?? '').trim().isNotEmpty ||
        (parsedInvoice.rut ?? '').trim().isNotEmpty ||
        _isPlausibleOcrSupplierName(parsedInvoice.supplierName);
  }

  ParsedInvoice? _mergeQuickExpenseOcrInvoices(
    ParsedInvoice? directInvoice,
    ParsedInvoice? cloudInvoice,
  ) {
    if (directInvoice == null) return cloudInvoice;
    if (cloudInvoice == null) return directInvoice;

    final directSupplier = directInvoice.supplierName;
    return ParsedInvoice(
      rut: (directInvoice.rut ?? '').trim().isNotEmpty
          ? directInvoice.rut
          : cloudInvoice.rut,
      invoiceNumber: (directInvoice.invoiceNumber ?? '').trim().isNotEmpty
          ? directInvoice.invoiceNumber
          : cloudInvoice.invoiceNumber,
      date: directInvoice.date ?? cloudInvoice.date,
      total: (directInvoice.total ?? 0) > 0
          ? directInvoice.total
          : cloudInvoice.total,
      netAmount: (directInvoice.netAmount ?? 0) > 0
          ? directInvoice.netAmount
          : cloudInvoice.netAmount,
      taxAmount: (directInvoice.taxAmount ?? 0) > 0
          ? directInvoice.taxAmount
          : cloudInvoice.taxAmount,
      supplierName: _isPlausibleOcrSupplierName(directSupplier)
          ? directSupplier
          : cloudInvoice.supplierName,
      lineItems: directInvoice.lineItems.isNotEmpty
          ? directInvoice.lineItems
          : cloudInvoice.lineItems,
      rawText: directInvoice.rawText.trim().isNotEmpty
          ? directInvoice.rawText
          : cloudInvoice.rawText,
    );
  }

  bool _isPlausibleOcrSupplierName(String? value) {
    final supplierName = (value ?? '').trim();
    if (supplierName.isEmpty ||
        _quickExpenseReceiptParser.isGenericSupplierName(supplierName)) {
      return false;
    }
    final normalized = _normalizeSearchText(supplierName);
    if (normalized.contains('pagina') &&
        RegExp(r'\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}').hasMatch(supplierName)) {
      return false;
    }
    return !normalized.contains('factura electronica') &&
        !normalized.contains('boleta electronica');
  }

  _QuickExpenseOcrResult _buildQuickExpenseOcrResult(
    ParsedInvoice parsedInvoice, {
    required String fileName,
    String? sourceSupplierId,
    String? sourceSupplierName,
  }) {
    final rawText = parsedInvoice.rawText;
    if (_looksLikePaymentReceipt(rawText)) {
      final receipt = _quickExpenseReceiptParser.parse(
        rawText,
        fileName: fileName,
      );
      final supplierName = receipt.supplierName ??
          parsedInvoice.supplierName ??
          _supplierNameFromFileName(fileName);
      final total = receipt.total ?? parsedInvoice.total;
      final date = receipt.date ?? parsedInvoice.date;
      final reference =
          receipt.transactionNumber ?? receipt.authorizationCode ?? receipt.cub;
      final utilityKind = _inferUtilityKind('$supplierName\n$rawText');
      final isTransportExpense =
          _looksLikeTransportExpense('$supplierName\n$rawText');

      final descriptionParts = <String>[
        'Pago ${supplierName ?? 'servicio'}',
        if (receipt.purchaseDescription != null)
          receipt.purchaseDescription!
        else if (receipt.identifier != null)
          'ID ${receipt.identifier}',
        if (receipt.dueDate != null)
          'vence ${DateFormat('dd/MM/yyyy', 'es_CL').format(receipt.dueDate!)}',
        if (receipt.authorizationCode != null)
          'autorización ${receipt.authorizationCode}',
      ];

      return _QuickExpenseOcrResult(
        parsedInvoice: ParsedInvoice(
          rut: parsedInvoice.rut,
          invoiceNumber: reference ?? parsedInvoice.invoiceNumber,
          date: date,
          total: total,
          netAmount: parsedInvoice.netAmount,
          taxAmount: parsedInvoice.taxAmount,
          supplierName: supplierName,
          lineItems: parsedInvoice.lineItems,
          rawText: rawText,
        ),
        documentType: ExpenseDocumentType.receipt,
        reference: reference ?? parsedInvoice.invoiceNumber,
        description: descriptionParts.join(' · '),
        utilityKind: utilityKind,
        isTransportExpense: isTransportExpense,
        isDigitalInfrastructureExpense: receipt.isDomainService,
        paymentMethodHint: receipt.paymentMethod,
        sourceSupplierId: sourceSupplierId,
        sourceSupplierName: sourceSupplierName,
      );
    }

    final documentText = '${parsedInvoice.supplierName ?? ''}\n$rawText';
    final isOfficeSupplyExpense = _looksLikeOfficeSupplyExpense(parsedInvoice);
    final isMercadoLibreInvoice = _looksLikeMercadoLibreInvoice(parsedInvoice);
    return _QuickExpenseOcrResult(
      parsedInvoice: parsedInvoice,
      documentType: ExpenseDocumentType.invoice,
      reference: parsedInvoice.invoiceNumber,
      description: _defaultOcrDescription(parsedInvoice),
      utilityKind: _inferUtilityKind(documentText),
      isTransportExpense: !isOfficeSupplyExpense &&
          _looksLikeTransportOnlyExpense(parsedInvoice),
      isOfficeSupplyExpense: isOfficeSupplyExpense,
      paymentMethodHint: isMercadoLibreInvoice ? 'card' : null,
      sourceSupplierId: sourceSupplierId,
      sourceSupplierName: sourceSupplierName,
    );
  }

  bool _looksLikePaymentReceipt(String rawText) {
    return _quickExpenseReceiptParser.looksLikePaymentReceipt(rawText);
  }

  void _applyOcrData(ParsedInvoice parsedInvoice) {
    _applyQuickExpenseOcrResult(
      _buildQuickExpenseOcrResult(parsedInvoice, fileName: 'ocr'),
    );
  }

  void _applyQuickExpenseOcrResult(_QuickExpenseOcrResult ocrResult) {
    final parsedInvoice = ocrResult.parsedInvoice;
    final supplier = _matchSupplierFromOcr(
      parsedInvoice,
      sourceSupplierId: ocrResult.sourceSupplierId,
      sourceSupplierName: ocrResult.sourceSupplierName,
    );
    final template = supplier == null
        ? _findTemplateForText(parsedInvoice.rawText)
        : _findTemplateForSupplier(supplier) ??
            _findTemplateForText(parsedInvoice.rawText);

    setState(_resetDraftForNewOcrResult);
    if (template != null) {
      _applyTemplate(
        template,
        overwriteAmount: false,
        overwriteDescription: false,
        showMessage: false,
      );
    }

    final resolvedAccount = _resolveOfficeSupplyAccount(ocrResult) ??
        _resolveTransportAccount(ocrResult) ??
        _resolveDigitalInfrastructureAccount(ocrResult) ??
        _resolveUtilityAccount(ocrResult);
    final resolvedCategory = _resolveCategoryForAccount(resolvedAccount);
    final paymentMethod = _resolvePaymentMethodFromHint(
      ocrResult.paymentMethodHint,
    );

    setState(() {
      _documentType = ocrResult.documentType;
      _ocrNetAmount = parsedInvoice.netAmount;
      _ocrTaxAmount = parsedInvoice.taxAmount;
      _ocrTotalAmount = parsedInvoice.total;
      _ocrSupplierName = parsedInvoice.supplierName;
      _ocrSupplierRut = parsedInvoice.rut;
      if (parsedInvoice.total != null && parsedInvoice.total! > 0) {
        _amountController.text =
            _numberFormat.format(parsedInvoice.total!.round());
      } else {
        _amountController.clear();
      }
      final reference = ocrResult.reference ?? parsedInvoice.invoiceNumber;
      if (reference != null && reference.trim().isNotEmpty) {
        _referenceController.text = reference.trim();
      } else {
        _referenceController.clear();
      }
      _chosenDate = parsedInvoice.date;
      if (resolvedAccount != null) {
        _selectedAccount = resolvedAccount;
        _accountChosen = true;
      }
      if (resolvedCategory != null) {
        _selectedCategory = resolvedCategory;
      }
      if (paymentMethod != null) {
        _selectedPaymentMethodId = paymentMethod.id;
      }
      if (supplier != null) {
        _selectedSupplier = supplier;
        _supplierController.text = supplier.name;
      } else if ((parsedInvoice.supplierName ?? '').trim().isNotEmpty) {
        _supplierController.text = parsedInvoice.supplierName!.trim();
      } else {
        _selectedSupplier = null;
        _supplierController.clear();
      }
      _setDescriptionText(
        _descriptionForOcrResult(ocrResult, supplier),
        autoGenerated: true,
      );
    });

    final missingFields = <String>[
      if ((parsedInvoice.total ?? 0) <= 0) 'monto',
      if (parsedInvoice.date == null) 'fecha',
      if (supplier == null &&
          !_isPlausibleOcrSupplierName(parsedInvoice.supplierName))
        'proveedor',
    ];
    final status = missingFields.isEmpty
        ? 'OCR aplicado al gasto.'
        : 'OCR parcial: revisa ${missingFields.join(', ')}.';
    _showMessage(
      template == null ? status : '$status Plantilla: ${template.name}.',
      isError: false,
    );
  }

  void _resetDraftForNewOcrResult() {
    _amountController.clear();
    _ocrNetAmount = null;
    _ocrTaxAmount = null;
    _ocrTotalAmount = null;
    _ocrSupplierName = null;
    _ocrSupplierRut = null;
    _setDescriptionText('');
    _referenceController.clear();
    _supplierController.clear();
    _chosenDate = null;
    _documentType = ExpenseDocumentType.invoice;
    _selectedAccount = null;
    _selectedCategory = null;
    _accountChosen = false;
    _accountSuggested = false;
    _selectedPaymentMethodId = null;
    _selectedSupplier = null;
    _appliedTemplate = null;
    _selectedPurchaseInvoice = null;
    _linkToPurchaseInvoice = false;
    _selectedLinkKind = 'general';
    _isPurchaseInvoicePickerOpen = false;
    _purchaseInvoiceSearchController.clear();
  }

  String _dropFileName(DropItem file) {
    final name = file.name.trim();
    if (name.isNotEmpty) return name;
    return file.path.split(RegExp(r'[/\\]')).last;
  }

  String _fileExtension(String fileName, {String? fallback}) {
    final fallbackText = fallback?.trim().toLowerCase();
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex >= 0 && dotIndex < fileName.length - 1) {
      return fileName.substring(dotIndex + 1).toLowerCase();
    }
    return fallbackText ?? '';
  }

  String _inferQuickOcrExtension(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46) {
      return 'pdf';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    return '';
  }

  String? _supplierNameFromFileName(String fileName) {
    final name = fileName
        .replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
    return name.isEmpty ? null : name;
  }

  String _defaultOcrDescription(ParsedInvoice parsedInvoice) {
    final supplierName = parsedInvoice.supplierName?.trim();
    final itemDescriptions = parsedInvoice.lineItems
        .map((item) => item.description.trim())
        .where((description) => description.isNotEmpty)
        .take(2)
        .toList(growable: false);
    if (itemDescriptions.isNotEmpty) {
      return [
        itemDescriptions.join(' + '),
        if (supplierName != null && supplierName.isNotEmpty) supplierName,
      ].join(' · ');
    }
    if (supplierName != null && supplierName.isNotEmpty) {
      return 'Gasto $supplierName';
    }
    return 'Gasto escaneado';
  }

  String _descriptionForOcrResult(
    _QuickExpenseOcrResult result,
    shared_supplier.Supplier? supplier,
  ) {
    if (!result.isTransportExpense) {
      return result.description ?? _defaultOcrDescription(result.parsedInvoice);
    }

    final supplierName = supplier?.displayName ??
        supplier?.name ??
        result.parsedInvoice.supplierName?.trim() ??
        'proveedor';
    final reference =
        (result.reference ?? result.parsedInvoice.invoiceNumber)?.trim();
    return [
      'Flete $supplierName',
      if (reference != null && reference.isNotEmpty) 'factura $reference',
    ].join(' · ');
  }

  bool _looksLikeTransportExpense(String text) {
    final normalized = _normalizeSearchText(text);
    return normalized.contains('starken') ||
        normalized.contains('kaudat') ||
        normalized.contains('courier') ||
        normalized.contains('flete') ||
        normalized.contains('encomienda') ||
        normalized.contains('transporte') ||
        normalized.contains('despacho') ||
        normalized.contains('envio');
  }

  bool _looksLikeTransportOnlyExpense(ParsedInvoice parsedInvoice) {
    final supplierText = _normalizeSearchText(parsedInvoice.supplierName ?? '');
    if (supplierText.contains('starken') ||
        supplierText.contains('kaudat') ||
        supplierText.contains('courier') ||
        supplierText.contains('transportes') ||
        supplierText.contains('encomiendas')) {
      return true;
    }

    if (parsedInvoice.lineItems.isNotEmpty) {
      final hasNonTransportItem = parsedInvoice.lineItems.any((item) {
        final text = _normalizeSearchText(item.description);
        return !(text.contains('envio') ||
            text.contains('despacho') ||
            text.contains('flete') ||
            text.contains('transporte'));
      });
      if (hasNonTransportItem) return false;
    }

    final documentText = parsedInvoice.rawText;
    final normalizedDocument = _normalizeSearchText(documentText);
    if ((normalizedDocument.contains('nombre del producto') ||
            normalizedDocument.contains('detalle')) &&
        (normalizedDocument.contains('costo de envio') ||
            normalizedDocument.contains('despacho por cuenta del emisor'))) {
      return false;
    }
    return _looksLikeTransportExpense(
      '${parsedInvoice.supplierName ?? ''}\n$documentText',
    );
  }

  bool _looksLikeOfficeSupplyExpense(ParsedInvoice parsedInvoice) {
    final text = _normalizeSearchText([
      ...parsedInvoice.lineItems.map((item) => item.description),
      parsedInvoice.rawText,
    ].join('\n'));
    return text.contains('rj45') ||
        text.contains('cable de red') ||
        text.contains('cable ethernet') ||
        text.contains('patch cord');
  }

  bool _looksLikeMercadoLibreInvoice(ParsedInvoice parsedInvoice) {
    final text = _normalizeSearchText(parsedInvoice.rawText);
    return (text.contains('mercadolibre') || text.contains('mercado libre')) &&
        text.contains('por cuenta y orden del vendedor');
  }

  _UtilityExpenseKind? _inferUtilityKind(String text) {
    final normalized = _normalizeSearchText(text);
    if (normalized.contains('esval') ||
        normalized.contains('agua') ||
        normalized.contains('aguas') ||
        normalized.contains('sanitari') ||
        normalized.contains('alcantarill')) {
      return _UtilityExpenseKind.water;
    }
    if (normalized.contains('luz') ||
        normalized.contains('electric') ||
        normalized.contains('energia') ||
        normalized.contains('enel') ||
        normalized.contains('cge') ||
        normalized.contains('chilquinta') ||
        normalized.contains('saesa') ||
        normalized.contains('frontel')) {
      return _UtilityExpenseKind.electricity;
    }
    return null;
  }

  Account? _resolveUtilityAccount(_QuickExpenseOcrResult result) {
    final kind = result.utilityKind;
    if (kind == null) return null;

    final preferredCodes = switch (kind) {
      _UtilityExpenseKind.water => const ['6202-01'],
      _UtilityExpenseKind.electricity => const ['6202-02'],
    };
    for (final code in preferredCodes) {
      for (final account in _accounts) {
        if (account.code == code) return account;
      }
    }

    final nameNeedles = switch (kind) {
      _UtilityExpenseKind.water => const ['agua'],
      _UtilityExpenseKind.electricity => const ['luz', 'electric'],
    };
    for (final account in _accounts) {
      final normalized = _normalizeSearchText(
        '${account.name} ${account.description ?? ''}',
      );
      if (nameNeedles.any(normalized.contains)) return account;
    }
    return null;
  }

  Account? _resolveDigitalInfrastructureAccount(
    _QuickExpenseOcrResult result,
  ) {
    if (!result.isDigitalInfrastructureExpense) return null;

    for (final code in const [
      QuickExpenseReceiptParser.domainExpenseAccountCode,
    ]) {
      for (final account in _accounts) {
        if (account.code == code) return account;
      }
    }

    for (final account in _accounts) {
      final normalized = _normalizeSearchText(
        '${account.name} ${account.description ?? ''}',
      );
      if (normalized.contains('dominio') ||
          normalized.contains('hosting') ||
          normalized.contains('alojamiento web')) {
        return account;
      }
    }
    return null;
  }

  Account? _resolveOfficeSupplyAccount(_QuickExpenseOcrResult result) {
    if (!result.isOfficeSupplyExpense) return null;

    for (final account in _accounts) {
      if (account.code == '6205') return account;
    }

    for (final account in _accounts) {
      final normalized = _normalizeSearchText(
        '${account.name} ${account.description ?? ''}',
      );
      if (normalized.contains('suministro') ||
          normalized.contains('insumo') ||
          normalized.contains('oficina')) {
        return account;
      }
    }
    return null;
  }

  Account? _resolveTransportAccount(_QuickExpenseOcrResult result) {
    if (!result.isTransportExpense) return null;

    for (final account in _accounts) {
      if (account.code == '6402') return account;
    }

    for (final account in _accounts) {
      final normalized = _normalizeSearchText(
        '${account.name} ${account.description ?? ''}',
      );
      if (normalized.contains('transporte') ||
          normalized.contains('flete') ||
          normalized.contains('encomienda') ||
          normalized.contains('envio') ||
          normalized.contains('courier')) {
        return account;
      }
    }
    return null;
  }

  ExpenseCategory? _resolveCategoryForAccount(Account? account) =>
      expenseCategoryForAccount(account, _categories);

  PaymentMethod? _findPaymentMethodByNeedles(Iterable<String> needles) {
    for (final method in _paymentMethods) {
      final text = _normalizeSearchText('${method.code} ${method.name}');
      if (needles.any(text.contains)) return method;
    }
    return null;
  }

  PaymentMethod? _findCardPaymentMethod({String? preferredKind}) {
    if (preferredKind == null) {
      for (final method in _paymentMethods) {
        final code = _normalizeSearchText(method.code);
        final text = _normalizeSearchText('${method.code} ${method.name}');
        final isCombinedCard = code == 'card' ||
            ((text.contains('debito') || text.contains('debit')) &&
                (text.contains('credito') || text.contains('credit')));
        if (isCombinedCard) return method;
      }
    }

    final preferredNeedles = switch (preferredKind) {
      'debit' => const ['debit_card', 'debit', 'debito'],
      'credit' => const ['credit_card', 'credit', 'credito'],
      _ => const ['card', 'tarjeta'],
    };

    final preferred = _findPaymentMethodByNeedles(preferredNeedles);
    if (preferred != null) return preferred;

    return _findPaymentMethodByNeedles(const [
      'debit_card',
      'credit_card',
      'card',
      'tarjeta',
      'debit',
      'debito',
      'credit',
      'credito',
    ]);
  }

  PaymentMethod? _resolvePaymentMethodFromHint(String? rawHint) {
    final hint = _normalizeSearchText(rawHint ?? '');
    if (hint.isEmpty) return null;

    if (hint.contains('debit') || hint.contains('debito')) {
      return _findCardPaymentMethod(preferredKind: 'debit');
    }
    if (hint.contains('credit') || hint.contains('credito')) {
      return _findCardPaymentMethod(preferredKind: 'credit');
    }
    if (hint.contains('card') || hint.contains('tarjeta')) {
      return _findCardPaymentMethod();
    }
    if (hint.contains('transfer')) {
      return _findPaymentMethodByNeedles(const [
        'bank_transfer',
        'transfer',
        'banco',
      ]);
    }
    if (hint.contains('cash') || hint.contains('efectivo')) {
      return _findPaymentMethodByNeedles(const ['cash', 'efectivo']);
    }

    return null;
  }

  shared_supplier.Supplier? _matchSupplierFromOcr(
    ParsedInvoice parsedInvoice, {
    String? sourceSupplierId,
    String? sourceSupplierName,
  }) {
    final sourceId = sourceSupplierId?.trim();
    if (sourceId != null && sourceId.isNotEmpty) {
      for (final supplier in _suppliers) {
        if (supplier.id == sourceId) return supplier;
      }
    }

    final sourceName = _normalizeSearchText(sourceSupplierName ?? '');
    if (sourceName.isNotEmpty) {
      for (final supplier in _suppliers) {
        final identityTerms = supplier.identityNames
            .map(_normalizeSearchText)
            .where((term) => term.length >= 3);
        for (final term in identityTerms) {
          if (term == sourceName ||
              term.contains(sourceName) ||
              sourceName.contains(term)) {
            return supplier;
          }
        }
      }
    }

    final parsedRut = _normalizeRut(parsedInvoice.rut);
    if (parsedRut.isNotEmpty) {
      for (final supplier in _suppliers) {
        if (_normalizeRut(supplier.rut) == parsedRut) return supplier;
      }
    }

    final parsedName = _normalizeSearchText(parsedInvoice.supplierName ?? '');
    final documentText = _normalizeSearchText(parsedInvoice.rawText);

    if (_looksLikeKaudatStarken(parsedInvoice) ||
        parsedName.contains('kaudat')) {
      for (final supplier in _suppliers) {
        final supplierText = _supplierSearchText(supplier);
        if (supplierText.contains('starken') ||
            supplierText.contains('kaudat')) {
          return supplier;
        }
      }
    }

    if (parsedName.isEmpty && documentText.isEmpty) return null;

    for (final supplier in _suppliers) {
      final identityTerms = supplier.identityNames
          .map(_normalizeSearchText)
          .where((term) => term.length >= 3);
      for (final term in identityTerms) {
        if (parsedName.isNotEmpty &&
            (term == parsedName ||
                term.contains(parsedName) ||
                parsedName.contains(term))) {
          return supplier;
        }
        if (term.length >= 5 && documentText.startsWith(term)) {
          return supplier;
        }
      }
    }
    return null;
  }

  bool _looksLikeKaudatStarken(ParsedInvoice parsedInvoice) {
    final text = _normalizeSearchText(
      '${parsedInvoice.supplierName ?? ''}\n${parsedInvoice.rawText}',
    );
    return text.contains('kaudat') &&
        (text.contains('flete') ||
            text.contains('courier') ||
            text.contains('starken'));
  }

  String _supplierSearchText(shared_supplier.Supplier supplier) {
    return _normalizeSearchText([
      ...supplier.identityNames,
      supplier.rut ?? '',
      supplier.phone ?? '',
    ].join(' '));
  }

  String _supplierSubtitle(shared_supplier.Supplier supplier) {
    final parts = <String>[
      if ((supplier.legalName ?? '').trim().isNotEmpty)
        supplier.legalName!.trim(),
      if ((supplier.tradeName ?? '').trim().isNotEmpty)
        supplier.tradeName!.trim(),
      if (supplier.aliases.isNotEmpty) supplier.aliases.take(3).join(', '),
    ];
    if (parts.isEmpty) return supplier.rut ?? '';
    return parts.join(' · ');
  }

  String _normalizeRut(String? value) {
    return (value ?? '')
        .replaceAll(RegExp(r'[^0-9kK]'), '')
        .toLowerCase()
        .trim();
  }

  double _parseAmount(String text) {
    if (text.trim().isEmpty) return 0;
    final normalized = text.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }

  String _formatDate(DateTime date) {
    return DateFormat('dd/MM', 'es_CL').format(date);
  }

  String _paymentStatusLabel(ExpensePaymentStatus status) {
    switch (status) {
      case ExpensePaymentStatus.pending:
        return 'Pendiente';
      case ExpensePaymentStatus.scheduled:
        return 'Programado';
      case ExpensePaymentStatus.partial:
        return 'Parcial';
      case ExpensePaymentStatus.paid:
        return 'Pagado';
      case ExpensePaymentStatus.voided:
        return 'Anulado';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.embedded && MediaQuery.of(context).size.width < 1180) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);

    if (widget.embedded) {
      return ColoredBox(
        color: Colors.transparent,
        child: _buildPanel(theme),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 16, right: 16, bottom: 24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          width: _isExpanded ? 472 : 64,
          constraints: const BoxConstraints(maxHeight: 760),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface.withValues(alpha: 0.98),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 28,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Row(
            children: [
              if (_isExpanded) Expanded(child: _buildPanel(theme)),
              _buildRail(theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRail(ThemeData theme) {
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary.withValues(alpha: 0.08),
            theme.colorScheme.surfaceContainerHigh,
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(_isExpanded ? 0 : 28),
          bottomLeft: Radius.circular(_isExpanded ? 0 : 28),
          topRight: const Radius.circular(28),
          bottomRight: const Radius.circular(28),
        ),
      ),
      child: Column(
        children: [
          _RailButton(
            icon: Icons.receipt_long_rounded,
            tooltip: 'Caja de gastos',
            selected: _isExpanded && _activeTab == _QuickExpenseTab.capture,
            accentColor: const Color(0xFF0F9D58),
            onTap: () {
              setState(() {
                if (_isExpanded && _activeTab == _QuickExpenseTab.capture) {
                  _isExpanded = false;
                } else {
                  _isExpanded = true;
                  _activeTab = _QuickExpenseTab.capture;
                }
              });
            },
          ),
          const SizedBox(height: 10),
          _RailButton(
            icon: Icons.list_alt_rounded,
            tooltip: 'Abrir lista de gastos',
            accentColor: theme.colorScheme.primary,
            onTap: () => context.push('/accounting/expenses'),
          ),
          if (_keepsTheBooks) ...[
            const SizedBox(height: 10),
            _RailButton(
              icon: Icons.sell_outlined,
              tooltip: 'Categorías de gastos',
              accentColor: const Color(0xFFFF8F00),
              onTap: () => context.push('/accounting/expense-categories'),
            ),
          ],
          const Spacer(),
          _RailButton(
            icon: _isExpanded
                ? Icons.chevron_right_rounded
                : Icons.chevron_left_rounded,
            tooltip: _isExpanded ? 'Contraer' : 'Expandir',
            accentColor: theme.colorScheme.secondary,
            onTap: () => setState(() => _isExpanded = !_isExpanded),
          ),
        ],
      ),
    );
  }

  // ───────────── La forma nueva ─────────────

  static bool get _hasCamera => DeviceIdentity.isPhone;

  /// En el teléfono, la boleta que se tiene en la mano; en el computador, un
  /// archivo.
  Future<void> _readReceipt() async {
    ScreenOpens.shared.panel('gastos:leer-boleta');
    if (!_hasCamera) return _pickQuickExpenseOcrFile();
    try {
      final shot = await ImagePicker().pickImage(source: ImageSource.camera);
      if (shot == null || !mounted) return;
      await _processQuickExpenseOcrFile(
        fileName: shot.name,
        bytes: await shot.readAsBytes(),
        extension: _fileExtension(shot.name, fallback: 'jpg'),
      );
    } catch (error) {
      _showMessage('No se pudo leer la foto: ${errorWords(error)}',
          isError: true);
    }
  }

  void _typeSupplier(String text) {
    final name = text.trim();
    if (name.isEmpty) return _clearSupplier();
    if (name == _selectedSupplier?.name) return;
    // Escrito entero es el mismo que tocarlo en la lista.
    final same = _suppliers
        .where((one) => foldSearchText(one.name) == foldSearchText(name))
        .firstOrNull;
    if (same != null) return _selectSupplier(same);
    setState(() => _selectedSupplier = null);
  }

  void _chooseAccount(Account account) => setState(() {
        _selectedAccount = account;
        // Antes la categoría quedaba en la que estaba, y diez fletes salían en
        // «Servicios Básicos».
        _selectedCategory = _resolveCategoryForAccount(account);
        _accountChosen = true;
      });

  /// Los sueldos se anotan solos con la nómina: van al final.
  List<Account> get _accountsByUse {
    int place(Account account) {
      if (account.code.startsWith('6101')) return 1000;
      final used = _usualAccounts.indexOf(account.code);
      return used < 0 ? 500 : used;
    }

    return _accounts.toList()
      ..sort((a, b) {
        final byUse = place(a).compareTo(place(b));
        return byUse != 0 ? byUse : a.name.compareTo(b.name);
      });
  }

  /// Un flete es de una compra; lo demás, sólo si alguien lo pide.
  bool get _asksPurchase =>
      _wantsPurchase ||
      _linkToPurchaseInvoice ||
      _selectedPurchaseInvoice != null ||
      _selectedAccount?.code == '6402';

  void _choosePurchase(ExpensePurchase? purchase) {
    final invoice = _purchaseInvoices
        .where((invoice) => invoice.id == purchase?.id)
        .firstOrNull;
    if (invoice == null) {
      _clearPurchaseInvoiceSelection();
      return;
    }
    if (_selectedLinkKind == 'general' && _selectedAccount?.code == '6402') {
      _selectedLinkKind = 'delivery';
    }
    _linkToPurchaseInvoice = true;
    _selectPurchaseInvoice(invoice);
  }

  static ExpensePurchase _asPurchase(PurchaseInvoice invoice) => (
        id: invoice.id!,
        number: invoice.invoiceNumber.trim().isEmpty
            ? 'Sin número'
            : invoice.invoiceNumber.trim(),
        supplier: invoice.supplierName ?? 'Sin proveedor',
        day: invoice.date,
        total: invoice.total,
      );

  List<VbMoreAction> get _entryActions {
    final applied = _appliedTemplate;
    return [
      if (_hasCamera)
        VbMoreAction('Leer un archivo', _pickQuickExpenseOcrFile,
            icon: Icons.attach_file, counts: 'gastos:archivo'),
      if (_documentType != ExpenseDocumentType.reimbursement)
        VbMoreAction(
            'Es un reembolso',
            () => setState(
                () => _documentType = ExpenseDocumentType.reimbursement),
            icon: Icons.replay,
            counts: 'gastos:reembolso'),
      if (!_asksPurchase)
        VbMoreAction(
            'Es de una compra', () => setState(() => _wantsPurchase = true),
            icon: Icons.link, counts: 'gastos:de-una-compra'),
      VbMoreAction('Ver gastos', () => context.push('/accounting/expenses'),
          icon: Icons.receipt_long_outlined, counts: 'gastos:ver'),
      for (final (index, template) in _templates.take(8).indexed)
        VbMoreAction(
          'Usar «${template.name}»',
          () => applied?.id == template.id
              ? _clearAppliedTemplate()
              : _applyTemplate(template, showMessage: false),
          icon: Icons.bolt_outlined,
          isOn: applied?.id == template.id ? true : null,
          startsGroup: index == 0,
          counts: 'gastos:plantilla',
        ),
      if (_keepsTheBooks) ...[
        if (applied == null)
          VbMoreAction('Guardar como plantilla', _saveCurrentAsTemplate,
              icon: Icons.bookmark_add_outlined,
              startsGroup: true,
              counts: 'gastos:guardar-plantilla')
        else ...[
          VbMoreAction('Editar la plantilla', _editAppliedTemplate,
              icon: Icons.edit_outlined, startsGroup: true),
          VbMoreAction('Eliminar la plantilla', _deleteAppliedTemplate,
              icon: Icons.delete_outline, isDestructive: true),
        ],
      ],
    ];
  }

  Widget _buildEntry(ThemeData theme) {
    if (_loadError != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('No se pudo abrir', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          VbButton(
              label: 'Reintentar', onPressed: () => _loadData(refresh: true)),
        ]),
      );
    }
    return _buildQuickOcrPanelDropTarget(
      theme,
      ExpenseEntryView(
        wrapFields: (fields) => FormDraftScope(
          key: _draft,
          draftKey: _draftSlot ?? 'gasto:nuevo',
          ready: _draftSlot != null,
          bannerAtBottom: true,
          child: fields,
        ),
        amount: _amountController,
        what: _descriptionController,
        supplier: _supplierController,
        document: _referenceController,
        total: _totalAmount,
        iva: _ivaAmount,
        documentType: _documentType,
        date: _expenseDate,
        methods: _paymentMethods,
        method: _selectedPaymentMethod,
        accounts: _accountsByUse,
        account: _selectedAccount,
        isAccountSure: _accountChosen || _accountSuggested,
        suppliers: _selectedSupplier == null
            ? _supplierSuggestions.toList(growable: false)
            : const [],
        onSupplier: _selectSupplier,
        onSupplierText: _typeSupplier,
        onMethod: (method) =>
            setState(() => _selectedPaymentMethodId = method.id),
        onAccount: _chooseAccount,
        onDate: (day) => setState(() =>
            _chosenDate = DateUtils.isSameDay(day, shopNow()) ? null : day),
        onDocumentType: (type) => setState(() => _documentType = type),
        onSubmit: _saveQuickExpense,
        // Avisa y no detiene: el mismo gasto dos veces también pasa.
        isRepeated: _entryWatch.check.noted != null,
        purchase: _asksPurchase
            ? ExpensePurchaseChoice(
                chosen: _selectedPurchaseInvoice == null
                    ? null
                    : _asPurchase(_selectedPurchaseInvoice!),
                options: _purchasesRead
                    ? _purchaseInvoices.map(_asPurchase).toList()
                    : null,
                isWanted: _wantsPurchase,
                onOpen: () => unawaited(_readPurchases()),
                onChosen: _choosePurchase,
              )
            : null,
        onRead: _isProcessingOcrFile ? null : _readReceipt,
        isReading: _isProcessingOcrFile,
        more: _entryActions,
        saved: _saved,
        isSaving: _isSaving,
        isLoading: _isLoading && _accounts.isEmpty,
        startsOnAmount: _startsClean,
        footer: _entryFooter(),
      ),
    );
  }

  /// Una sola cosa sobre el botón: qué pasó, que ya está anotado, o lo recién
  /// guardado.
  Widget? _entryFooter() {
    void open(String id) => context.push('/accounting/expenses/$id');
    if (_note case final note?) return ExpenseNoteStrip(note);
    if (_entryWatch.check.noted case final noted?) {
      return ExpenseNotedStrip(
          noted: noted, onOpen: noted.opens ? () => open(noted.id) : null);
    }
    final saved = _saved;
    if (saved == null || _totalAmount > 0) return null;
    return ExpenseSavedStrip(
        what: saved.what, total: saved.total, onOpen: () => open(saved.id));
  }

  Widget _buildPanel(ThemeData theme) {
    if (_isNew ?? false) return _buildEntry(theme);
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Quick Expenses',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _loadError!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _loadData(refresh: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    return _buildQuickOcrPanelDropTarget(
      theme,
      Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(theme),
                  // Las cifras son del taller entero. Quien compra sin llevar la
                  // contabilidad ve sus gastos, y sumarlos aquí diría otra cosa.
                  if (_keepsTheBooks) ...[
                    const SizedBox(height: 14),
                    _buildStats(theme),
                  ],
                  const SizedBox(height: 22),
                  _buildFormCard(theme),
                  const SizedBox(height: 26),
                  _buildRecentExpenses(theme),
                ],
              ),
            ),
          ),
          if (_entryWatch.check.noted case final noted?)
            ExpenseNotedStrip(
              noted: noted,
              onOpen:
                  ResponsiveViewport.usesCompactShell(context) || !noted.opens
                      ? null
                      : () => context.push('/accounting/expenses/${noted.id}'),
            ),
          _buildSubmitBar(theme),
        ],
      ),
    );
  }

  Widget _buildQuickOcrPanelDropTarget(ThemeData theme, Widget child) {
    return DropTarget(
      enable: !_isSaving && !_isProcessingOcrFile,
      onDragEntered: (_) => setState(() => _isDraggingOcrFile = true),
      onDragExited: (_) => setState(() => _isDraggingOcrFile = false),
      onDragDone: (details) => _handleDroppedQuickExpenseFiles(details.files),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (_isDraggingOcrFile)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _buildQuickOcrDropOverlay(theme),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuickOcrDropOverlay(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.7),
          width: 1.6,
        ),
      ),
      child: Center(
        child: Container(
          width: 260,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.24),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.file_download_outlined,
                color: colorScheme.primary,
                size: 30,
              ),
              const SizedBox(height: 8),
              Text(
                'Suelta el comprobante',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'PDF o imagen para rellenar el gasto',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final accent = theme.colorScheme.primary;

    return Row(
      children: [
        SizedBox(
          width: 4,
          height: 42,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nuevo gasto',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _bannerMessage ?? 'Listo para registrar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Recargar',
          onPressed: _isLoading ? null : () => _loadData(refresh: true),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          tooltip: 'Abrir módulo completo',
          onPressed:
              _isSaving ? null : () => context.push('/accounting/expenses/new'),
          icon: const Icon(Icons.arrow_outward_rounded, size: 18),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildStats(ThemeData theme) {
    final divider = theme.colorScheme.outlineVariant.withValues(alpha: 0.45);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.12 : 0.055,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _ExpenseMetric(
                label: 'Hoy',
                value: _currencyFormat.format(_todayExpenseTotal),
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: divider),
            Expanded(
              child: _ExpenseMetric(
                label: 'Este mes',
                value: _currencyFormat.format(_monthExpenseTotal),
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: divider),
            Expanded(
              child: _ExpenseMetric(
                label: 'Pendientes',
                value: _pendingExpenseCount == 0
                    ? 'Ninguno'
                    : '$_pendingExpenseCount · ${_currencyFormat.format(_pendingBalanceTotal)}',
                accentColor:
                    _pendingExpenseCount == 0 ? null : const Color(0xFFC26A12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmartTemplates(ThemeData theme) {
    final visibleTemplates = _templates.take(8).toList(growable: false);
    final appliedTemplate = _appliedTemplate;
    final templateTitle = appliedTemplate?.name ??
        (visibleTemplates.isEmpty
            ? 'Crear primera plantilla'
            : 'Usar plantilla');
    final templateSubtitle = appliedTemplate == null
        ? (visibleTemplates.isEmpty
            ? 'Guarda los datos que repites con frecuencia'
            : '${visibleTemplates.length} disponibles')
        : _templateAppliedLabel(appliedTemplate);

    return Row(
      children: [
        Expanded(
          child: PopupMenuButton<ExpenseTemplate>(
            enabled: !_isSaving && visibleTemplates.isNotEmpty,
            tooltip: 'Elegir plantilla',
            offset: const Offset(0, 48),
            onSelected: _applyTemplate,
            itemBuilder: (context) => visibleTemplates
                .map(
                  (template) => PopupMenuItem<ExpenseTemplate>(
                    value: template,
                    child: Row(
                      children: [
                        Icon(
                          _appliedTemplate?.id == template.id
                              ? Icons.check_rounded
                              : template.reviewIsOverdue ||
                                      template.reviewIsSoon
                                  ? Icons.notification_important_outlined
                                  : template.linkPurchaseInvoice
                                      ? Icons.link_rounded
                                      : Icons.bolt_rounded,
                          size: 18,
                          color: _appliedTemplate?.id == template.id
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            template.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: appliedTemplate == null
                    ? theme.colorScheme.surfaceContainerLow
                    : theme.colorScheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    appliedTemplate == null
                        ? Icons.bolt_outlined
                        : Icons.check_circle_outline_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          templateTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          templateSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    visibleTemplates.isEmpty
                        ? Icons.add_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (_isSavingTemplate)
          const SizedBox.square(
            dimension: 40,
            child: Padding(
              padding: EdgeInsets.all(10),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (_keepsTheBooks || appliedTemplate != null)
          PopupMenuButton<String>(
            enabled: !_isSaving,
            tooltip: 'Opciones de plantilla',
            onSelected: (action) {
              switch (action) {
                case 'save':
                  _saveCurrentAsTemplate();
                  break;
                case 'edit':
                  _editAppliedTemplate();
                  break;
                case 'clear':
                  _clearAppliedTemplate();
                  break;
                case 'delete':
                  _deleteAppliedTemplate();
                  break;
              }
            },
            itemBuilder: (context) => [
              if (appliedTemplate == null) ...[
                const PopupMenuItem(
                  value: 'save',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.save_as_outlined),
                    title: Text('Guardar esta captura'),
                  ),
                )
              ] else ...[
                if (_keepsTheBooks)
                  const PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Editar plantilla'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'clear',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.close_rounded),
                    title: Text('Dejar de usarla'),
                  ),
                ),
                if (_keepsTheBooks)
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.delete_outline_rounded),
                      title: Text('Eliminar plantilla'),
                    ),
                  ),
              ],
            ],
            icon: const Icon(Icons.more_horiz_rounded),
          ),
      ],
    );
  }

  String _templateAppliedLabel(ExpenseTemplate template) {
    final parts = <String>['Aplicada: ${template.name}'];
    if (template.hasDefaultAmount) {
      parts.add(_currencyFormat.format(template.defaultAmount));
    }
    if (template.recurrenceIntervalMonths != null &&
        template.nextDueDate != null) {
      parts.add(
        '${_periodText(template.recurrenceIntervalMonths!)} desde ${_formatDate(template.nextDueDate!)}',
      );
    }
    if (template.reviewIsOverdue) {
      parts.add('revisión vencida');
    } else if (template.reviewIsSoon) {
      parts.add('revisar pronto');
    } else if (template.nextReviewDate != null) {
      final reviewMonths = _reviewIntervalMonths(template);
      parts.add(
        reviewMonths == null
            ? 'revisión ${_formatDate(template.nextReviewDate!)}'
            : 'revisión ${_periodText(reviewMonths)}',
      );
    }
    if (template.linkPurchaseInvoice) {
      parts.add('pedirá factura compra');
    }
    return parts.join(' · ');
  }

  String _periodText(int months) {
    switch (months) {
      case 1:
        return 'mensual';
      case 2:
        return 'cada 2 meses';
      case 3:
        return 'trimestral';
      case 6:
        return 'semestral';
      case 12:
        return 'anual';
      default:
        return 'cada $months meses';
    }
  }

  Widget _buildPurchaseInvoiceLinkField(ThemeData theme) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _linkToPurchaseInvoice
            ? theme.colorScheme.primary.withValues(alpha: 0.07)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.link_rounded,
                size: 19,
                color: _linkToPurchaseInvoice
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Relacionar con una compra',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Sólo para fletes, importaciones y costos asociados',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _linkToPurchaseInvoice,
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() {
                          _linkToPurchaseInvoice = value;
                          if (!value) {
                            _selectedPurchaseInvoice = null;
                            _isPurchaseInvoicePickerOpen = false;
                            _purchaseInvoiceSearchController.clear();
                            if (_descriptionWasAutoGenerated) {
                              _setDescriptionText('');
                            }
                          } else {
                            _applyLinkedInvoiceDescription();
                          }
                        }),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 190),
            curve: Curves.easeOutCubic,
            child: !_linkToPurchaseInvoice
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      children: [
                        _buildPurchaseInvoicePicker(theme),
                        const SizedBox(height: 10),
                        _buildLabeledField(
                          theme,
                          label: 'Tipo de vínculo',
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(
                              'expense-link-kind-$_selectedLinkKind',
                            ),
                            initialValue: _selectedLinkKind,
                            isExpanded: true,
                            decoration: _fieldDecoration(
                              theme,
                              label: 'Seleccionar vínculo',
                              icon: Icons.alt_route_rounded,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'delivery',
                                child: Text('Entrega / transporte'),
                              ),
                              DropdownMenuItem(
                                value: 'import_cost',
                                child: Text('Costo de importación'),
                              ),
                              DropdownMenuItem(
                                value: 'general',
                                child: Text('Relacionado'),
                              ),
                            ],
                            onChanged: _isSaving
                                ? null
                                : (value) => setState(() {
                                      _selectedLinkKind = value ?? 'general';
                                      _applyLinkedInvoiceDescription();
                                    }),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurchaseInvoicePicker(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPurchaseInvoicePickerButton(theme),
        if (_isPurchaseInvoicePickerOpen) ...[
          const SizedBox(height: 6),
          _buildPurchaseInvoicePickerMenu(theme),
        ],
      ],
    );
  }

  Widget _buildPurchaseInvoicePickerButton(ThemeData theme) {
    final invoice = _selectedPurchaseInvoice;
    final colorScheme = theme.colorScheme;
    final borderColor = _isPurchaseInvoicePickerOpen
        ? colorScheme.primary
        : colorScheme.outlineVariant.withValues(alpha: 0.6);
    final hasQuery = _purchaseInvoiceSearchController.text.trim().isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isSaving
            ? null
            : () {
                if (!_isPurchaseInvoicePickerOpen) {
                  _togglePurchaseInvoicePicker();
                }
              },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: BoxConstraints(
            minHeight: _isPurchaseInvoicePickerOpen ? 72 : 56,
          ),
          padding: EdgeInsets.fromLTRB(
            12,
            _isPurchaseInvoicePickerOpen ? 9 : 7,
            8,
            _isPurchaseInvoicePickerOpen ? 9 : 8,
          ),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Icon(
                _isPurchaseInvoicePickerOpen
                    ? Icons.search_rounded
                    : Icons.inventory_2_outlined,
                size: 19,
                color: _isPurchaseInvoicePickerOpen
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Factura relacionada',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: _isPurchaseInvoicePickerOpen
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (_isPurchaseInvoicePickerOpen)
                      SizedBox(
                        height: 34,
                        child: TextField(
                          controller: _purchaseInvoiceSearchController,
                          focusNode: _purchaseInvoiceSearchFocusNode,
                          onChanged: (_) => setState(() {}),
                          maxLines: 1,
                          textAlignVertical: TextAlignVertical.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 7),
                            hintText: invoice == null
                                ? 'Buscar por folio, proveedor o monto'
                                : _formatPurchaseInvoiceLabel(invoice),
                            hintStyle: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
                    else if (invoice == null)
                      Text(
                        'Buscar factura de compra',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Row(
                        children: [
                          Text(
                            invoice.invoiceNumber.isEmpty
                                ? 'S/N'
                                : invoice.invoiceNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              invoice.supplierName ?? 'Proveedor',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _currencyFormat.format(invoice.total),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (_isPurchaseInvoicePickerOpen && hasQuery)
                IconButton(
                  tooltip: 'Limpiar búsqueda',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _purchaseInvoiceSearchController.clear();
                    setState(() {});
                  },
                  icon: const Icon(Icons.close_rounded, size: 18),
                )
              else if (!_isPurchaseInvoicePickerOpen && invoice != null)
                IconButton(
                  tooltip: 'Quitar factura',
                  visualDensity: VisualDensity.compact,
                  onPressed: _isSaving ? null : _clearPurchaseInvoiceSelection,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              Icon(
                _isPurchaseInvoicePickerOpen
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPurchaseInvoicePickerMenu(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final invoices = _filteredPurchaseInvoices;
    final listHeight = invoices.isEmpty
        ? 74.0
        : (invoices.length * 62.0).clamp(86.0, 248.0).toDouble();

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.28),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          SizedBox(
            height: listHeight,
            child: invoices.isEmpty
                ? Center(
                    child: Text(
                      'Sin facturas encontradas',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    physics: const ClampingScrollPhysics(),
                    itemCount: invoices.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                    itemBuilder: (context, index) => _buildPurchaseInvoiceRow(
                      theme,
                      invoices[index],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurchaseInvoiceRow(ThemeData theme, PurchaseInvoice invoice) {
    final colorScheme = theme.colorScheme;
    final isSelected = _selectedPurchaseInvoice?.id == invoice.id;
    final statusColor = _purchaseInvoiceStatusColor(invoice.status);

    return Material(
      color: isSelected
          ? colorScheme.primary.withValues(alpha: 0.08)
          : Colors.transparent,
      child: InkWell(
        onTap: _isSaving ? null : () => _selectPurchaseInvoice(invoice),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          invoice.invoiceNumber.isEmpty
                              ? 'S/N'
                              : invoice.invoiceNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            invoice.supplierName ?? 'Proveedor',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            invoice.status.displayName,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatFullDate(invoice.date),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _currencyFormat.format(invoice.total),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _togglePurchaseInvoicePicker() {
    setState(() {
      _isPurchaseInvoicePickerOpen = !_isPurchaseInvoicePickerOpen;
      if (_isPurchaseInvoicePickerOpen) {
        _purchaseInvoiceSearchController.clear();
      }
    });

    if (_isPurchaseInvoicePickerOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _purchaseInvoiceSearchFocusNode.requestFocus();
      });
    }
  }

  void _selectPurchaseInvoice(PurchaseInvoice invoice) {
    setState(() {
      _selectedPurchaseInvoice = invoice;
      _isPurchaseInvoicePickerOpen = false;
      _purchaseInvoiceSearchController.clear();
    });
    _applyLinkedInvoiceDescription();
  }

  void _clearPurchaseInvoiceSelection() {
    setState(() {
      _selectedPurchaseInvoice = null;
      _isPurchaseInvoicePickerOpen = false;
      _purchaseInvoiceSearchController.clear();
    });
  }

  List<String> _purchaseInvoiceFields(PurchaseInvoice invoice) => [
        _formatPurchaseInvoiceLabel(invoice),
        invoice.invoiceNumber,
        invoice.supplierName ?? '',
        invoice.supplierRut ?? '',
        invoice.status.displayName,
        invoice.total.round().toString(),
        _numberFormat.format(invoice.total.round()),
      ];

  Color _purchaseInvoiceStatusColor(PurchaseInvoiceStatus status) {
    return switch (status) {
      PurchaseInvoiceStatus.paid => Colors.green.shade700,
      PurchaseInvoiceStatus.cancelled => Colors.red.shade700,
      PurchaseInvoiceStatus.received => Colors.orange.shade800,
      PurchaseInvoiceStatus.confirmed => Colors.blueGrey.shade700,
      PurchaseInvoiceStatus.sent => Colors.blue.shade700,
      PurchaseInvoiceStatus.draft => Colors.grey.shade700,
    };
  }

  String _formatPurchaseInvoiceLabel(PurchaseInvoice invoice) {
    final supplier = invoice.supplierName ?? 'Proveedor';
    final total = _currencyFormat.format(invoice.total);
    return '${invoice.invoiceNumber} · $supplier · $total';
  }

  Widget _buildFormCard(ThemeData theme) {
    final supplierSuggestions = _supplierSuggestions.toList(growable: false);

    final categoryField = _buildLabeledField(
      theme,
      label: 'Categoría',
      child: DropdownButtonFormField<ExpenseCategory>(
        key: ValueKey('expense-category-${_selectedCategory?.id ?? 'none'}'),
        initialValue: _selectedCategory,
        isExpanded: true,
        decoration: _fieldDecoration(
          theme,
          label: 'Sin categoría',
          icon: Icons.sell_outlined,
        ),
        items: [
          const DropdownMenuItem<ExpenseCategory>(
            value: null,
            child: Text('Sin categoría'),
          ),
          ..._categories.map(
            (category) => DropdownMenuItem<ExpenseCategory>(
              value: category,
              child: Text(
                category.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
        onChanged: _isSaving
            ? null
            : (category) {
                if (category == null) {
                  setState(() => _selectedCategory = null);
                } else {
                  _selectCategory(category);
                }
              },
      ),
    );
    final paymentField = _buildLabeledField(
      theme,
      label: 'Medio de pago',
      child: DropdownButtonFormField<PaymentMethod>(
        key: ValueKey(
          'expense-payment-${_selectedPaymentMethod?.id ?? 'none'}',
        ),
        initialValue: _selectedPaymentMethod,
        isExpanded: true,
        decoration: _fieldDecoration(
          theme,
          label: 'Seleccionar medio',
          icon: Icons.account_balance_outlined,
        ),
        items: _paymentMethods
            .map(
              (method) => DropdownMenuItem<PaymentMethod>(
                value: method,
                child: Text(
                  method.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        onChanged: _isSaving
            ? null
            : (method) => setState(
                  () => _selectedPaymentMethodId = method?.id,
                ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeading(
          theme,
          icon: Icons.document_scanner_outlined,
          title: 'Captura',
          subtitle: 'Escanea un comprobante o ingresa los datos a mano',
        ),
        const SizedBox(height: 12),
        _buildQuickOcrDropZone(theme),
        const SizedBox(height: 10),
        _buildDocumentTypeSelector(theme),
        if (_keepsTheBooks || _templates.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildSmartTemplates(theme),
        ],
        const SizedBox(height: 26),
        _buildSectionHeading(
          theme,
          icon: Icons.edit_note_rounded,
          title: 'Datos del gasto',
          subtitle: _hasIva
              ? 'La factura se desglosará automáticamente con IVA 19%'
              : 'Este documento se registrará sin IVA',
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          theme,
          label: 'Monto total',
          child: TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: false),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
            ],
            onChanged: (_) => _handleFormValueChanged(),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: _fieldDecoration(
              theme,
              label: 'Ingresa el monto',
              icon: Icons.payments_outlined,
            ).copyWith(suffixText: 'CLP'),
          ),
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          theme,
          label: 'Descripción',
          child: TextField(
            controller: _descriptionController,
            maxLines: 2,
            decoration: _fieldDecoration(
              theme,
              label: 'Describe la compra o servicio',
              icon: Icons.notes_rounded,
            ),
          ),
        ),
        const SizedBox(height: 26),
        _buildSectionHeading(
          theme,
          icon: Icons.account_tree_outlined,
          title: 'Clasificación contable',
          subtitle: 'Define dónde y cómo se contabiliza',
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          theme,
          label: 'Cuenta de gasto',
          child: DropdownButtonFormField<Account>(
            key: ValueKey('expense-account-${_selectedAccount?.id ?? 'none'}'),
            initialValue: _selectedAccount,
            isExpanded: true,
            decoration: _fieldDecoration(
              theme,
              label: 'Seleccionar cuenta',
              icon: Icons.account_balance_wallet_outlined,
            ),
            items: _accounts
                .map(
                  (account) => DropdownMenuItem<Account>(
                    value: account,
                    child: Text(
                      '${account.code} · ${account.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: _isSaving
                ? null
                : (account) => setState(() {
                      _selectedAccount = account;
                      _accountChosen = true;
                    }),
          ),
        ),
        const SizedBox(height: 12),
        _buildResponsivePair(
          first: categoryField,
          second: paymentField,
        ),
        const SizedBox(height: 26),
        _buildSectionHeading(
          theme,
          icon: Icons.inventory_2_outlined,
          title: 'Respaldo',
          subtitle: 'Proveedor, fecha y referencia del documento',
        ),
        const SizedBox(height: 12),
        _buildLabeledField(
          theme,
          label: 'Proveedor',
          optional: true,
          child: TextField(
            controller: _supplierController,
            decoration: _fieldDecoration(
              theme,
              label: 'Buscar por nombre, RUT o teléfono',
              icon: Icons.storefront_outlined,
            ).copyWith(
              suffixIcon: _selectedSupplier != null
                  ? IconButton(
                      onPressed: _isSaving ? null : _clearSupplier,
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Quitar proveedor',
                    )
                  : null,
            ),
            onChanged: (_) {
              if (_selectedSupplier != null &&
                  _supplierController.text.trim() != _selectedSupplier!.name) {
                _selectedSupplier = null;
              }
              setState(() {});
            },
          ),
        ),
        if (_selectedSupplier != null) ...[
          const SizedBox(height: 8),
          _buildSelectedSupplier(theme),
        ] else if (supplierSuggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.38),
              ),
            ),
            child: Column(
              children: supplierSuggestions
                  .map(
                    (supplier) => ListTile(
                      dense: true,
                      minLeadingWidth: 0,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor:
                            theme.colorScheme.primary.withValues(alpha: 0.12),
                        child: Icon(
                          Icons.person_2_outlined,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      title: Text(
                        supplier.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        _supplierSubtitle(supplier).isEmpty
                            ? supplier.rut ?? supplier.phone ?? 'Sin RUT'
                            : _supplierSubtitle(supplier),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: _selectedSupplier?.id == supplier.id
                          ? Icon(
                              Icons.check_circle,
                              color: theme.colorScheme.primary,
                              size: 18,
                            )
                          : null,
                      onTap: _isSaving ? null : () => _selectSupplier(supplier),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _buildResponsivePair(
          first: _buildLabeledField(
            theme,
            label: 'Fecha',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _isSaving ? null : _pickExpenseDate,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _formatDate(_expenseDate),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          second: _buildLabeledField(
            theme,
            label: 'Referencia',
            optional: true,
            child: TextField(
              controller: _referenceController,
              decoration: _fieldDecoration(
                theme,
                label: 'N° documento',
                icon: Icons.tag_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildPurchaseInvoiceLinkField(theme),
      ],
    );
  }

  Widget _buildSectionHeading(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 19, color: theme.colorScheme.primary),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentTypeSelector(ThemeData theme) {
    const types = [
      ExpenseDocumentType.invoice,
      ExpenseDocumentType.receipt,
      ExpenseDocumentType.reimbursement,
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final type in types)
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _isSaving
                      ? null
                      : () => setState(() => _documentType = type),
                  borderRadius: BorderRadius.circular(8),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: _documentType == type
                          ? theme.colorScheme.surface
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: _documentType == type
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          switch (type) {
                            ExpenseDocumentType.invoice =>
                              Icons.receipt_long_outlined,
                            ExpenseDocumentType.receipt =>
                              Icons.point_of_sale_outlined,
                            ExpenseDocumentType.reimbursement =>
                              Icons.replay_outlined,
                            ExpenseDocumentType.ticket =>
                              Icons.confirmation_number_outlined,
                            ExpenseDocumentType.other =>
                              Icons.description_outlined,
                          },
                          size: 15,
                          color: _documentType == type
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            switch (type) {
                              ExpenseDocumentType.invoice => 'Factura',
                              ExpenseDocumentType.receipt => 'Boleta',
                              ExpenseDocumentType.reimbursement => 'Reembolso',
                              ExpenseDocumentType.ticket => 'Ticket',
                              ExpenseDocumentType.other => 'Otro',
                            },
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: _documentType == type
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: _documentType == type
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResponsivePair({
    required Widget first,
    required Widget second,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 350) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 12), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  Widget _buildSubmitBar(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 14,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _hasIva ? 'Total · IVA incluido' : 'Total',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Text(
                    _currencyFormat.format(_totalAmount),
                    key: ValueKey(_totalAmount),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (_hasIva && _totalAmount > 0)
                  Text(
                    'Neto ${_currencyFormat.format(_netAmount)} · IVA ${_currencyFormat.format(_ivaAmount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: _isSaving ? null : _saveQuickExpense,
            icon: _isSaving
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded, size: 19),
            label: Text(_isSaving ? 'Registrando…' : 'Registrar'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(128, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickOcrDropZone(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final bgColor = _isDraggingOcrFile
        ? colorScheme.primary.withValues(alpha: 0.14)
        : colorScheme.primary.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.12 : 0.065,
          );

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap:
            _isSaving || _isProcessingOcrFile ? null : _pickQuickExpenseOcrFile,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(13, 12, 11, 12),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(14),
            border: _isDraggingOcrFile
                ? Border.all(color: colorScheme.primary, width: 1.5)
                : null,
          ),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _isProcessingOcrFile
                    ? const SizedBox.square(
                        key: ValueKey('ocr-progress'),
                        dimension: 38,
                        child: Padding(
                          padding: EdgeInsets.all(9),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Container(
                        key: ValueKey(_isDraggingOcrFile),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _isDraggingOcrFile
                              ? Icons.file_download_outlined
                              : Icons.document_scanner_outlined,
                          color: colorScheme.primary,
                          size: 20,
                        ),
                      ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isProcessingOcrFile
                          ? 'Leyendo comprobante'
                          : 'OCR de comprobante',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _isProcessingOcrFile
                          ? (_ocrFileName ?? 'Procesando archivo...')
                          : _isDraggingOcrFile
                              ? 'Suelta el archivo para analizarlo'
                              : 'PDF o imagen · completa monto, fecha y proveedor',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: _isDraggingOcrFile
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Abrir escáner con vista previa',
                visualDensity: VisualDensity.compact,
                onPressed: _isSaving || _isProcessingOcrFile
                    ? null
                    : _openExpenseOcrDialog,
                icon: Icon(
                  Icons.center_focus_strong_outlined,
                  color: colorScheme.primary,
                  size: 19,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabeledField(
    ThemeData theme, {
    required String label,
    required Widget child,
    bool optional = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (optional) ...[
              const SizedBox(width: 5),
              Text(
                'opcional',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant
                      .withValues(alpha: 0.72),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }

  InputDecoration _fieldDecoration(
    ThemeData theme, {
    required String label,
    required IconData icon,
    String? hint,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
      ),
    );
    return InputDecoration(
      hintText: hint ?? label,
      prefixIcon: Icon(
        icon,
        size: 19,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 44),
      filled: true,
      fillColor: theme.colorScheme.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(
          color: theme.colorScheme.primary,
          width: 1.4,
        ),
      ),
    );
  }

  Widget _buildSelectedSupplier(ThemeData theme) {
    final supplier = _selectedSupplier;
    if (supplier == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.storefront_outlined,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  supplier.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  _supplierSubtitle(supplier).isEmpty
                      ? supplier.rut ?? supplier.phone ?? 'Sin RUT'
                      : _supplierSubtitle(supplier),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Quitar proveedor',
            onPressed: _isSaving ? null : _clearSupplier,
            icon: const Icon(Icons.close_rounded, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildRecentExpenses(ThemeData theme) {
    final recent = _recentExpenses.take(5).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.history_rounded,
              size: 19,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 9),
            Text(
              'Últimos gastos',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => context.push('/accounting/expenses'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('Ver todos'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 4),
            child: Text(
              'Los gastos registrados aparecerán aquí.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (var index = 0; index < recent.length; index++) ...[
            _buildRecentExpenseRow(theme, recent[index]),
            if (index < recent.length - 1)
              Divider(
                height: 1,
                indent: 46,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
          ],
      ],
    );
  }

  Widget _buildRecentExpenseRow(ThemeData theme, Expense expense) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: expense.id == null
            ? null
            : () => context.push('/accounting/expenses/${expense.id}'),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.09),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.receipt_long_outlined,
                  color: theme.colorScheme.primary,
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.notes ??
                          expense.reference ??
                          expense.expenseNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        expense.supplierName,
                        _paymentStatusLabel(expense.paymentStatus),
                        _formatDate(expense.issueDate),
                      ]
                          .whereType<String>()
                          .where((value) => value.isNotEmpty)
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _currencyFormat.format(expense.totalAmount),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.accentColor,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final Color accentColor;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color:
            selected ? accentColor.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              icon,
              color: selected ? accentColor : Theme.of(context).iconTheme.color,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpenseMetric extends StatelessWidget {
  const _ExpenseMetric({
    required this.label,
    required this.value,
    this.accentColor,
  });

  final String label;
  final String value;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              color: accentColor ?? theme.colorScheme.onSurface,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
