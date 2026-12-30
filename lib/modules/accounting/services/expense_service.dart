import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/database_service.dart';
import '../../../shared/services/list_reader.dart' show ListReader;
import '../models/expense.dart';
import '../models/expense_attachment.dart';
import '../models/expense_bank_row.dart';
import '../models/expense_category.dart';
import '../models/expense_entry_check.dart';
import '../models/expense_link.dart';
import '../models/expense_line.dart';
import '../models/expense_page.dart' show ExpenseKind;
import '../models/expense_payment.dart';
import '../models/expense_template.dart';
import 'financial_projection_refresh_coordinator.dart';
import '../../../shared/services/network/transport_failure.dart';
import '../../../shared/utils/error_words.dart';

/// La base no aceptó el cambio, y por qué: «El monto, el medio y la fecha son del
/// movimiento del banco».
class ExpenseRefused implements Exception {
  const ExpenseRefused(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

class ExpenseService extends ChangeNotifier {
  ExpenseService(
    this._databaseService, {
    FinancialProjectionRefreshCoordinator? financialProjectionRefresh,
  }) : _financialProjectionRefresh = financialProjectionRefresh ??
            FinancialProjectionRefreshCoordinator.fallback;

  final DatabaseService _databaseService;
  final FinancialProjectionRefreshCoordinator _financialProjectionRefresh;
  final SupabaseClient _client = Supabase.instance.client;

  bool _isLoading = false;
  String? _error;
  bool _expensesLoaded = false;
  bool _categoriesLoaded = false;
  bool _templatesLoaded = false;

  List<Expense> _expenses = const [];
  List<ExpenseCategory> _categories = const [];
  List<ExpenseTemplate> _templates = const [];

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<Expense> get expenses => _expenses;
  List<ExpenseCategory> get categories => _categories;
  List<ExpenseTemplate> get templates => _templates;

  void _recordFinancialChange(
    FinancialProjectionChangeKind kind, {
    String? entityId,
    String? tenantId,
  }) {
    _financialProjectionRefresh.recordCommitted(
      FinancialProjectionChange(
        kind: kind,
        origin: FinancialProjectionChangeOrigin.localCommit,
        entityId: entityId,
        tenantId: tenantId,
      ),
    );
  }

  Future<List<Expense>> fetchExpenses({bool forceRefresh = false}) async {
    if (_expensesLoaded && !forceRefresh) {
      return _expenses;
    }

    _setLoading(true);
    try {
      final rows = await _databaseService.select(
        'expenses',
        orderBy: 'issue_date',
        descending: true,
      );

      _expenses = rows.map(Expense.fromJson).toList();
      _expensesLoaded = true;
      _setLoading(false);
      return _expenses;
    } catch (e) {
      _registerError('No se pudieron cargar los gastos: ${errorWords(e)}');
      rethrow;
    }
  }

  /// La cuenta de un gasto que se está anotando, si el texto o el proveedor la
  /// dicen, y si ese gasto ya está. No guarda nada.
  Future<ExpenseEntryCheck> checkEntry(ExpenseEntry entry) async {
    final raw = await _databaseService.rpc(
      'expense_entry_check_v1',
      params: {
        'p_text': entry.text,
        'p_supplier_id': entry.supplierId,
        'p_supplier_name': entry.supplierName,
        'p_total': entry.total,
        'p_issued_on': entry.day.toIso8601String().substring(0, 10),
        'p_document_number': entry.document,
      },
    );
    return ExpenseEntryCheck.fromJson(Map<String, dynamic>.from(raw as Map));
  }

  /// Los códigos de las cuentas en que se anotan los gastos, la que más
  /// primero. Los sueldos no cuentan: los anota la nómina.
  Future<List<String>> usualAccountCodes() async {
    final raw = await _databaseService.rpc('expenses_page_v1', params: {
      'p_query': {'page_size': 1, 'patterns': const <String>[]},
    });
    final kinds = [
      for (final kind in (raw as Map)['kinds'] as List)
        ExpenseKind.fromJson(Map<String, dynamic>.from(kind as Map)),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return [
      for (final kind in kinds)
        if (kind.id != ExpenseKind.salaries && kind.id != ExpenseKind.none)
          kind.id,
    ];
  }

  Future<List<Map<String, dynamic>>> fetchPaymentsForExpenses(
    List<String> expenseIds,
  ) async {
    if (expenseIds.isEmpty) return [];

    // Supabase inFilter has practical limits; chunk to keep queries reliable.
    const chunkSize = 100;
    final results = <Map<String, dynamic>>[];

    for (var i = 0; i < expenseIds.length; i += chunkSize) {
      final chunk = expenseIds.sublist(
        i,
        (i + chunkSize) > expenseIds.length
            ? expenseIds.length
            : (i + chunkSize),
      );
      final rows = await _databaseService.select(
        'expense_payments',
        where: 'expense_id',
        whereIn: chunk,
      );
      results.addAll(rows);
    }

    return results;
  }

  Future<List<ExpenseLine>> fetchLinesForExpenses(
    List<String> expenseIds,
  ) async {
    if (expenseIds.isEmpty) return const [];

    const chunkSize = 100;
    final results = <ExpenseLine>[];

    for (var i = 0; i < expenseIds.length; i += chunkSize) {
      final chunk = expenseIds.sublist(
        i,
        (i + chunkSize) > expenseIds.length
            ? expenseIds.length
            : (i + chunkSize),
      );

      final rows = await _client
          .from('expense_lines')
          .select()
          .inFilter('expense_id', chunk)
          .order('expense_id', ascending: true)
          .order('line_index', ascending: true)
          .order('created_at', ascending: true) as List<dynamic>;

      results.addAll(
        rows.map(
          (row) => ExpenseLine.fromJson(Map<String, dynamic>.from(row)),
        ),
      );
    }

    return results;
  }

  /// Un gasto con todo lo suyo.
  ///
  /// Se lee el que se pide. Antes bajaba todos los gastos para encontrarlo, y
  /// sus líneas, pagos y archivos venían uno después del otro (R-267).
  Future<Expense?> getExpense(String id) async {
    final [row, lines, payments, attachments] = await Future.wait<Object?>([
      _databaseService.selectById('expenses', id),
      _client
          .from('expense_lines')
          .select()
          .eq('expense_id', id)
          .order('line_index', ascending: true)
          .order('created_at', ascending: true),
      _client
          .from('expense_payments')
          .select()
          .eq('expense_id', id)
          .order('payment_date', ascending: false),
      _client
          .from('expense_attachments')
          .select()
          .eq('expense_id', id)
          .order('uploaded_at', ascending: false),
    ]);
    if (row == null) return null;

    List<T> read<T>(Object? rows, T Function(Map<String, dynamic>) one) => [
          for (final row in rows as List)
            one(Map<String, dynamic>.from(row as Map)),
        ];
    final expense = Expense.fromJson(row as Map<String, dynamic>);
    return expense.withDetails(
      lines: read(lines, ExpenseLine.fromJson),
      payments: read(payments, ExpensePayment.fromJson),
      attachments: read(attachments, ExpenseAttachment.fromJson),
      category: expense.categoryId == null
          ? null
          : await _getCategory(expense.categoryId!),
    );
  }

  /// La nómina en que se pagó, si el gasto es un sueldo.
  Future<String?> payrollOf(String expenseId) async {
    final rows = await _databaseService.select(
      'payroll_voucher_lines',
      selectColumns: 'voucher_id',
      where: 'expense_id=$expenseId',
      limit: 1,
    );
    return rows.firstOrNull?['voucher_id']?.toString();
  }

  /// El movimiento del banco que pagó un gasto; `null` si no tiene.
  Future<ExpenseBankRow?> bankRowOf(String expenseId) async {
    try {
      final raw = await _databaseService
          .rpc('expense_bank_v1', params: {'p_expense_id': expenseId});
      return raw is Map
          ? ExpenseBankRow.fromJson(Map<String, dynamic>.from(raw))
          : null;
    } catch (error) {
      if (!ListReader.missing(error)) rethrow;
    }
    // Una base anterior a 20261231192000: sólo se puede ir a verlo.
    final payments = [
      for (final payment in await _databaseService.select('expense_payments',
          selectColumns: 'id', where: 'expense_id=$expenseId'))
        payment['id'].toString(),
    ];
    if (payments.isEmpty) return null;
    final rows = await _databaseService.select(
      'bank_reconciliation_allocations',
      selectColumns: 'row_id',
      where: 'target_id',
      whereIn: payments,
      limit: 1,
    );
    final id = rows.firstOrNull?['row_id']?.toString();
    return id == null ? null : ExpenseBankRow(id: id);
  }

  Future<ExpenseCategory> saveCategory(ExpenseCategory category) async {
    try {
      if (category.id.isEmpty) {
        final inserted = await _databaseService.insert(
          'expense_categories',
          category.toJson()..remove('id'),
        );
        final created = ExpenseCategory.fromJson(inserted);
        await fetchCategories(forceRefresh: true);
        notifyListeners();
        return created;
      } else {
        final payload = category.toJson();
        payload.remove('created_at');
        final updated = await _databaseService.update(
          'expense_categories',
          category.id,
          payload,
        );
        final saved = ExpenseCategory.fromJson(updated);
        await fetchCategories(forceRefresh: true);
        notifyListeners();
        return saved;
      }
    } catch (e) {
      throw Exception('No se pudo guardar la categoría: $e');
    }
  }

  Future<void> deleteCategory(String id) async {
    if (id.isEmpty) return;
    try {
      await _databaseService.delete('expense_categories', id);
      await fetchCategories(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo eliminar la categoría: $e');
    }
  }

  Future<List<ExpenseCategory>> fetchCategories(
      {bool forceRefresh = false}) async {
    if (_categoriesLoaded && !forceRefresh) {
      return _categories;
    }

    try {
      final rows = await _databaseService.select(
        'expense_categories',
        orderBy: 'name',
      );
      _categories = rows.map(ExpenseCategory.fromJson).toList();
      _categoriesLoaded = true;
      notifyListeners();
      return _categories;
    } catch (e) {
      throw Exception('No se pudieron cargar las categorías de gasto: $e');
    }
  }

  Future<Map<String, String>> fetchPaymentMethods() async {
    try {
      final rows = await _databaseService.select('payment_methods');
      return {
        for (var row in rows) row['id'].toString(): row['name'].toString(),
      };
    } catch (e) {
      // Return empty map on error to avoid breaking UI, log internally if needed
      return {};
    }
  }

  Future<List<ExpenseTemplate>> fetchTemplates({
    bool forceRefresh = false,
  }) async {
    if (_templatesLoaded && !forceRefresh) {
      return _templates;
    }

    try {
      final rows = await _databaseService.select(
        'expense_templates',
        orderBy: 'priority',
      );
      _templates = rows
          .map(ExpenseTemplate.fromJson)
          .where((template) => template.isActive)
          .toList()
        ..sort((left, right) {
          final priority = left.priority.compareTo(right.priority);
          if (priority != 0) return priority;
          return left.name.compareTo(right.name);
        });
      _templatesLoaded = true;
      notifyListeners();
      return _templates;
    } catch (e) {
      if (e.toString().contains('expense_templates')) {
        _templates = const [];
        _templatesLoaded = true;
        notifyListeners();
        return _templates;
      }
      throw Exception('No se pudieron cargar las plantillas de gasto: $e');
    }
  }

  Future<ExpenseTemplate> saveTemplate(ExpenseTemplate template) async {
    try {
      final payload = template.toJson();
      Map<String, dynamic> stored;

      if (template.id == null || template.id!.isEmpty) {
        payload.remove('id');
        stored = await _databaseService.insert('expense_templates', payload);
      } else {
        payload.remove('created_at');
        stored = await _databaseService.update(
          'expense_templates',
          template.id!,
          payload,
        );
      }

      final saved = ExpenseTemplate.fromJson(stored);
      await fetchTemplates(forceRefresh: true);
      notifyListeners();
      return saved;
    } catch (e) {
      throw Exception('No se pudo guardar la plantilla de gasto: $e');
    }
  }

  Future<void> deleteTemplate(String id) async {
    if (id.isEmpty) return;
    try {
      await _databaseService.delete('expense_templates', id);
      await fetchTemplates(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo eliminar la plantilla de gasto: $e');
    }
  }

  /// Guarda el gasto. Para uno nuevo, [recordId] es la identidad que su
  /// formulario sostiene con el borrador (`RecordIdentities`): si un intento
  /// anterior llegó y la respuesta se perdió, éste lo reconoce, deja lo último
  /// que la persona escribió (las líneas se reemplazan, no se suman) y no crea
  /// un segundo gasto.
  Future<Expense> saveExpense(Expense expense, {String? recordId}) async {
    try {
      if (expense.id != null && expense.id!.isNotEmpty) {
        final saved = await _saveExistingExpenseAtomically(expense);
        _recordFinancialChange(
          FinancialProjectionChangeKind.expense,
          entityId: saved.id,
          tenantId: saved.tenantId,
        );
        _expensesChanged();
        return saved.withDetails(lines: expense.lines);
      }

      final payload = expense.toDatabasePayload();
      final outcome = await _databaseService.insertIdentified(
        'expenses',
        payload,
        recordId: recordId,
      );
      var stored = outcome.row;
      final storedId = stored['id']?.toString();
      if (outcome.alreadySaved && storedId != null) {
        // El intento anterior había llegado: queda lo último que se escribió, y
        // quién lo anotó sigue siendo quien lo anotó (la base lo puso al crear).
        final latest = Map<String, dynamic>.from(payload)
          ..remove('created_at')
          ..remove('created_by');
        stored = await _databaseService.update('expenses', storedId, latest);
      }

      final saved = Expense.fromJson(stored);
      await _syncExpenseLines(saved.id!, saved.tenantId, expense.lines);

      if (saved.postingStatus == ExpensePostingStatus.posted) {
        await _databaseService.rpc(
          'rebuild_expense_journal_entry',
          params: {'p_expense_id': saved.id},
        );
      }
      _recordFinancialChange(
        FinancialProjectionChangeKind.expense,
        entityId: saved.id,
        tenantId: saved.tenantId,
      );

      // Payments are handled via dedicated endpoints to maintain audit trail.
      // Attachments are managed separately as well.

      _expensesChanged();
      return saved.withDetails(lines: expense.lines);
    } on ErpConnectionException {
      // Ya se lee como frase y dice si quedó en el equipo (y si se envía solo).
      rethrow;
    } catch (e) {
      throw _failure('No se pudo guardar el gasto', e);
    }
  }

  /// Lo que la base le contesta a la persona, sin su código; lo demás, como venía.
  static Exception _failure(String what, Object error) =>
      error is PostgrestException && (error.hint ?? '').startsWith('expense_')
          ? ExpenseRefused(error.message)
          : Exception('$what: $error');

  Future<Expense> _saveExistingExpenseAtomically(Expense expense) async {
    if (expense.updatedAt == null) {
      throw StateError(
        'El gasto no tiene versión de edición; recarga antes de guardar.',
      );
    }
    if (expense.lines.length != 1) {
      throw StateError(
        'La edición simple requiere exactamente una línea de gasto.',
      );
    }

    final line = expense.lines.single;
    final operationKey = const Uuid().v4();
    final params = <String, dynamic>{
      'p_operation_key': operationKey,
      'p_expense_id': expense.id,
      'p_expected_updated_at': expense.updatedAt!.toUtc().toIso8601String(),
      'p_payload': <String, dynamic>{
        'category_id': expense.categoryId,
        'supplier_id': expense.supplierId,
        'supplier_name': expense.supplierName,
        'supplier_rut': expense.supplierRut,
        'document_type': expense.documentType.name,
        'document_number': expense.documentNumber,
        'issue_date': expense.issueDate.toUtc().toIso8601String(),
        'payment_method_id': expense.paymentMethodId,
        'payment_account_id': expense.paymentAccountId,
        'notes': expense.notes,
        'reference': expense.reference,
        'account_id': line.accountId,
        'description': line.description,
        'total_amount': expense.totalAmount.round(),
      },
    };

    dynamic raw;
    try {
      raw = await _databaseService.rpc(
        'save_expense_aggregate',
        params: params,
      );
    } catch (error, stackTrace) {
      if (!_isOutcomeAmbiguous(error)) rethrow;

      try {
        raw = await _databaseService.rpc(
          'get_expense_aggregate_save_operation',
          params: {'p_operation_key': operationKey},
        );
      } catch (_) {
        Error.throwWithStackTrace(error, stackTrace);
      }

      if (raw == null) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    }

    if (raw is! Map || raw['expense'] is! Map) {
      throw StateError('La respuesta del guardado atómico es inválida.');
    }

    return Expense.fromJson(
      Map<String, dynamic>.from(raw['expense'] as Map),
    );
  }

  bool _isOutcomeAmbiguous(Object error) {
    return error is! PostgrestException ||
        error.code == null ||
        error.code!.isEmpty;
  }

  Future<ExpenseLink> saveExpenseLink(ExpenseLink link) async {
    try {
      final payload = link.toJson(includeIdentifier: false);
      payload.removeWhere((_, value) => value == null);
      final stored = await _client
          .from('expense_links')
          .upsert(
            payload,
            onConflict: 'tenant_id,expense_id,purchase_invoice_id,link_kind',
          )
          .select()
          .single();

      notifyListeners();
      return ExpenseLink.fromJson(Map<String, dynamic>.from(stored as Map));
    } catch (e) {
      throw Exception('No se pudo vincular el gasto: $e');
    }
  }

  Future<List<ExpenseLink>> fetchLinksForExpense(String expenseId) async {
    if (expenseId.isEmpty) return const [];

    try {
      final rows = await _client
          .from('expense_links')
          .select(
            '*, purchase_invoices(invoice_number, supplier_name)',
          )
          .eq('expense_id', expenseId)
          .order('created_at', ascending: false) as List<dynamic>;

      return rows
          .map((row) => ExpenseLink.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    } catch (e) {
      throw Exception('No se pudieron cargar los vínculos del gasto: $e');
    }
  }

  Future<List<ExpenseLink>> fetchLinksForExpenses(
    List<String> expenseIds,
  ) async {
    if (expenseIds.isEmpty) return const [];

    const chunkSize = 100;
    final links = <ExpenseLink>[];

    try {
      for (var i = 0; i < expenseIds.length; i += chunkSize) {
        final chunk = expenseIds.sublist(
          i,
          (i + chunkSize) > expenseIds.length
              ? expenseIds.length
              : (i + chunkSize),
        );

        final rows = await _client
            .from('expense_links')
            .select(
              '*, purchase_invoices(invoice_number, supplier_name)',
            )
            .inFilter('expense_id', chunk)
            .order('created_at', ascending: false) as List<dynamic>;

        links.addAll(
          rows.map(
            (row) => ExpenseLink.fromJson(Map<String, dynamic>.from(row)),
          ),
        );
      }

      return links;
    } catch (e) {
      throw Exception('No se pudieron cargar los vínculos de gastos: $e');
    }
  }

  Future<List<ExpenseLink>> fetchLinksForPurchaseInvoice(
    String purchaseInvoiceId,
  ) async {
    if (purchaseInvoiceId.isEmpty) return const [];

    try {
      final rows = await _client
          .from('expense_links')
          .select(
            '*, expenses(expense_number, supplier_name, issue_date, total_amount, tax_amount)',
          )
          .eq('purchase_invoice_id', purchaseInvoiceId)
          .order('created_at', ascending: false) as List<dynamic>;

      return rows
          .map((row) => ExpenseLink.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    } catch (e) {
      throw Exception(
        'No se pudieron cargar los gastos relacionados a la factura: $e',
      );
    }
  }

  /// Elimina un gasto con su pago y su asiento, en una sola escritura. El que
  /// nació del banco queda anulado y su movimiento vuelve como pregunta.
  Future<void> deleteExpense(String id) async {
    try {
      await _remove(id);
      _recordFinancialChange(
        FinancialProjectionChangeKind.expense,
        entityId: id,
      );
      _expensesChanged();
    } on ErpConnectionException {
      // Ya se lee como frase y dice si quedó en el equipo.
      rethrow;
    } catch (e) {
      throw _failure('No se pudo eliminar el gasto', e);
    }
  }

  Future<void> _remove(String id) async {
    try {
      await _databaseService.rpc('remove_expense_v1', params: {
        'p_expense_id': id,
        'p_operation_key': const Uuid().v4(),
      });
      return;
    } catch (error) {
      if (!ListReader.missing(error)) rethrow;
    }
    // Una base anterior a 20261231192000, de a una tabla.
    final tenantId = await _databaseService.requireSessionTenantId();
    await _client
        .from('expense_links')
        .delete()
        .eq('expense_id', id)
        .eq('tenant_id', tenantId);
    final paymentRows = await _databaseService.select(
      'expense_payments',
      where: 'expense_id=$id',
    );
    for (final payment in paymentRows) {
      final paymentId = payment['id']?.toString();
      if (paymentId == null || paymentId.isEmpty) continue;
      await _databaseService.delete('expense_payments', paymentId);
    }
    await _databaseService.delete('expenses', id);
  }

  Future<Expense> postExpense(String id) async {
    try {
      final result = await _databaseService.update('expenses', id, {
        'posting_status': 'posted',
      });
      _recordFinancialChange(
        FinancialProjectionChangeKind.expense,
        entityId: id,
      );
      _expensesChanged();
      return Expense.fromJson(result);
    } catch (e) {
      throw Exception('No se pudo contabilizar el gasto: $e');
    }
  }

  Future<Expense> revertExpenseToDraft(String id) async {
    try {
      final result = await _databaseService.update('expenses', id, {
        'posting_status': 'draft',
      });
      _recordFinancialChange(
        FinancialProjectionChangeKind.expense,
        entityId: id,
      );
      _expensesChanged();
      return Expense.fromJson(result);
    } catch (e) {
      throw Exception('No se pudo mover el gasto a borrador: $e');
    }
  }

  Future<Expense> markExpensePaid(String id) async {
    try {
      final result = await _databaseService.update('expenses', id, {
        'payment_status': 'paid',
      });
      _recordFinancialChange(
        FinancialProjectionChangeKind.expense,
        entityId: id,
      );
      _expensesChanged();
      return Expense.fromJson(result);
    } catch (e) {
      throw Exception('No se pudo marcar el gasto como pagado: $e');
    }
  }

  Future<ExpensePayment> createPayment(ExpensePayment payment) async {
    try {
      final payload = payment.toJson(includeIdentifier: false);
      final stored = await _databaseService.insert('expense_payments', payload);
      _recordFinancialChange(
        FinancialProjectionChangeKind.expensePayment,
        entityId: stored['id']?.toString() ?? payment.expenseId,
      );
      _expensesChanged();
      return ExpensePayment.fromJson(stored);
    } catch (e) {
      throw Exception('No se pudo registrar el pago: $e');
    }
  }

  Future<void> deletePayment(String paymentId) async {
    try {
      await _databaseService.delete('expense_payments', paymentId);
      _recordFinancialChange(
        FinancialProjectionChangeKind.expensePayment,
        entityId: paymentId,
      );
      _expensesChanged();
    } catch (e) {
      throw Exception('No se pudo eliminar el pago: $e');
    }
  }

  Future<void> attachDocument(ExpenseAttachment attachment) async {
    try {
      await _databaseService.insert(
        'expense_attachments',
        attachment.toJson(includeIdentifier: false),
      );
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo adjuntar el archivo: $e');
    }
  }

  Future<void> removeAttachment(String attachmentId) async {
    try {
      await _databaseService.delete('expense_attachments', attachmentId);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo eliminar el adjunto: $e');
    }
  }

  Future<void> _syncExpenseLines(
    String expenseId,
    String tenantId,
    List<ExpenseLine> lines,
  ) async {
    final existingRaw = await _client
        .from('expense_lines')
        .select('id')
        .eq('expense_id', expenseId) as List<dynamic>;

    final existingIds = existingRaw
        .map((row) => row['id']?.toString())
        .whereType<String>()
        .toSet();

    final incomingIds = <String>{};

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final payload = line
          .copyWith(
            expenseId: expenseId,
            tenantId: tenantId,
            lineIndex: i,
          )
          .toJson();

      if (line.id == null || line.id!.isEmpty) {
        await _client.from('expense_lines').insert(payload);
      } else {
        incomingIds.add(line.id!);
        payload.remove('created_at');
        await _client
            .from('expense_lines')
            .update(payload)
            .eq('id', line.id!)
            .eq('tenant_id', tenantId);
      }
    }

    final toDelete = existingIds.difference(incomingIds);
    if (toDelete.isNotEmpty) {
      await _client
          .from('expense_lines')
          .delete()
          .eq('tenant_id', tenantId)
          .inFilter('id', toDelete.toList());
    }
  }

  Future<ExpenseCategory?> _getCategory(String id) async {
    if (!_categoriesLoaded) {
      await fetchCategories();
    }
    try {
      return _categories.firstWhere((category) => category.id == id);
    } catch (_) {
      final row = await _databaseService.selectById('expense_categories', id);
      if (row == null) return null;
      final category = ExpenseCategory.fromJson(row);
      _categories = [
        ..._categories.where((c) => c.id != category.id),
        category
      ];
      return category;
    }
  }

  /// La lista que haya en memoria quedó atrás y se vuelve a leer cuando alguien
  /// la pida. Antes cada guardado bajaba todos los gastos antes de responder
  /// (R-267).
  void _expensesChanged() {
    _expensesLoaded = false;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _registerError(String message) {
    _error = message;
    _isLoading = false;
    notifyListeners();
  }
}
