import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/models/supplier.dart' as shared_supplier;
import '../../../shared/models/supplier_ocr_template.dart';
import '../../../shared/models/tax_treatment.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../accounting/services/accounting_service.dart';
import '../../accounting/services/financial_projection_refresh_coordinator.dart';
import '../models/legacy_supplier_adapter.dart';
import '../models/purchase_invoice.dart';
import '../models/purchase_order_message.dart';
import '../models/purchase_payment.dart';
import '../models/supplier_foundation.dart';
import 'supplier_relationship_service.dart';

@visibleForTesting
class SupplierCommandRetryLedger {
  SupplierCommandRetryLedger({String Function()? newOperationId})
      : _newOperationId = newOperationId ?? (() => const Uuid().v4());

  final String Function() _newOperationId;
  final Map<String, String> _operationIds = {};

  String retain(String requestFingerprint) =>
      _operationIds.putIfAbsent(requestFingerprint, _newOperationId);

  void complete(String requestFingerprint, String operationId) {
    if (_operationIds[requestFingerprint] == operationId) {
      _operationIds.remove(requestFingerprint);
    }
  }

  void clear() => _operationIds.clear();
}

/// What a «marcar como enviada» attempt did to a purchase document.
enum PurchaseDocumentSendOutcome {
  /// The draft moved to «Enviada».
  marked,

  /// Someone had already moved it past «Borrador»; it was left untouched.
  alreadyAdvanced,

  /// The document is no longer readable.
  missing,
}

class PurchaseService extends ChangeNotifier {
  PurchaseService(
    this._db,
    this._tenantService, {
    FinancialProjectionRefreshCoordinator? financialProjectionRefresh,
    SupplierRelationshipService? supplierRelationshipService,
  })  : _financialProjectionRefresh = financialProjectionRefresh ??
            FinancialProjectionRefreshCoordinator.fallback,
        _supplierRelationshipService = supplierRelationshipService ??
            SupplierRelationshipService(tenantService: _tenantService) {
    // Toda escritura de proveedor pasa por el servicio de relaciones, pero
    // los lectores (panel de WhatsApp de proveedores, chat, listas) leen esta
    // caché de cinco minutos. Sin esto, un teléfono recién guardado desde la
    // ficha no aparecía ni recargando el panel.
    _supplierRelationshipService.supplierCommandRevision.addListener(
      _handleSupplierCommandCommitted,
    );
  }

  final DatabaseService _db;
  final TenantService _tenantService;
  final FinancialProjectionRefreshCoordinator _financialProjectionRefresh;
  final SupplierRelationshipService _supplierRelationshipService;
  static AccountingService? _accountingService;

  // Helper to get Supabase client
  SupabaseClient get _supabase => Supabase.instance.client;

  /// A write by id is scoped to the session's tenant explicitly, not only by
  /// row-level security.
  Future<String> _requireTenantId() async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo obtener el tenant ID');
    }
    return tenantId;
  }

  List<shared_supplier.Supplier> _supplierCache = const [];
  List<PurchaseInvoice> _invoiceCache = const [];
  List<PurchaseInvoice> _listInvoiceCache = const [];
  List<PurchasePayment> _paymentCache = const [];
  List<PurchaseSourceDocumentKind> _sourceDocumentKindCache = const [];
  bool _suppliersLoaded = false;
  bool _invoicesLoaded = false;
  bool _paymentsLoaded = false;
  Future<List<PurchaseInvoice>>? _listInvoicesLoad;
  ErpAuthorityScopeKey? _listInvoicesLoadScope;
  ErpAuthorityScopeKey? _listInvoicesCacheScope;
  bool _disposed = false;
  final AuthorityCacheScope _supplierCacheScope = AuthorityCacheScope();
  final SupplierCommandRetryLedger _supplierCreateRetries =
      SupplierCommandRetryLedger();
  final SupplierCommandRetryLedger _supplierOcrRetries =
      SupplierCommandRetryLedger();
  late final AuthorityScopedLoad<List<shared_supplier.Supplier>>
      _suppliersLoad =
      AuthorityScopedLoad<List<shared_supplier.Supplier>>(_supplierCacheScope);

  // ============================================================
  // CACHING - TTL-based cache for performance optimization
  // ============================================================
  DateTime? _suppliersCacheTime;
  DateTime? _invoicesCacheTime;
  DateTime? _listInvoicesCacheTime;
  DateTime? _paymentsCacheTime;
  static const Duration _cacheMaxAge = Duration(minutes: 5);

  // Public getters for cached data (instant UI access)
  List<shared_supplier.Supplier> get cachedSuppliers =>
      List.unmodifiable(_supplierCache);
  List<PurchaseInvoice> get cachedInvoices => List.unmodifiable(_invoiceCache);
  List<PurchaseInvoice> get cachedListInvoices =>
      List.unmodifiable(_listInvoiceCache);
  List<PurchasePayment> get cachedPayments => List.unmodifiable(_paymentCache);
  bool get hasSuppliersCache =>
      _supplierCache.isNotEmpty && _suppliersCacheTime != null;
  bool get hasInvoicesCache =>
      _invoiceCache.isNotEmpty && _invoicesCacheTime != null;
  bool get hasListInvoicesCache =>
      _listInvoicesCacheTime != null &&
      _listInvoicesCacheScope == _currentListInvoicesScope;
  ErpAuthorityScopeKey? get _currentListInvoicesScope =>
      ErpAuthorityScopeKey.from(
        userId: _tenantService.currentAuthUserId,
        tenantId: _tenantService.currentTenantId,
      );
  bool get hasPaymentsCache =>
      _paymentCache.isNotEmpty && _paymentsCacheTime != null;
  ErpAuthorityScopeKey? get supplierAuthorityScope => _supplierCacheScope.key;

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

  /// Check if cache is still valid
  bool _isCacheValid(DateTime? cacheTime) {
    if (cacheTime == null) return false;
    return DateTime.now().difference(cacheTime) < _cacheMaxAge;
  }

  /// Invalidate supplier cache (call after create/update/delete)
  void _handleSupplierCommandCommitted() {
    invalidateSuppliersCache();
    notifyListeners();
  }

  void invalidateSuppliersCache() {
    _supplierCacheScope.invalidate();
    _suppliersLoad.detach();
    _suppliersCacheTime = null;
    _suppliersLoaded = false;
    debugPrint('🗑️ [PurchaseService] Suppliers cache invalidated');
  }

  void bindSupplierAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    if (!_supplierCacheScope.bind(userId: userId, tenantId: tenantId)) return;
    _clearSupplierAuthorityOwnedState();
  }

  AuthorityScopeResolution _resolveSupplierAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    final resolution = _supplierCacheScope.resolve(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution.didChange) _clearSupplierAuthorityOwnedState();
    return resolution;
  }

  void _clearSupplierAuthorityOwnedState() {
    final hadCache = _supplierCache.isNotEmpty;
    _suppliersLoad.detach();
    _supplierCache = const [];
    _supplierCreateRetries.clear();
    _supplierOcrRetries.clear();
    _suppliersCacheTime = null;
    _suppliersLoaded = false;
    if (hadCache) notifyListeners();
  }

  Future<bool> _ensureSupplierAuthorityScope() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) {
      _resolveSupplierAuthorityScope(userId: null, tenantId: null);
      return false;
    }

    final tenantId = await _tenantService.getTenantId();
    if (_supabase.auth.currentUser?.id != userId) return false;
    if (tenantId == null || tenantId.isEmpty) {
      _resolveSupplierAuthorityScope(userId: null, tenantId: null);
      return false;
    }
    final resolution = _resolveSupplierAuthorityScope(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution == AuthorityScopeResolution.rejectedTenantChange) {
      throw const AuthorityScopeChangedException();
    }
    return resolution.isAccepted;
  }

  Future<AuthorityCacheLease> _requireSupplierAuthorityLease() async {
    if (!await _ensureSupplierAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    final lease = _supplierCacheScope.capture();
    if (lease == null) throw const AuthorityScopeChangedException();
    return lease;
  }

  /// Invalidate invoice cache (call after create/update/delete)
  void invalidateInvoicesCache() {
    _invoicesCacheTime = null;
    _listInvoicesCacheTime = null;
    _invoicesLoaded = false;
    debugPrint('🗑️ [PurchaseService] Invoices cache invalidated');
  }

  PurchaseInvoice _toListPreviewInvoice(PurchaseInvoice invoice) {
    return PurchaseInvoice(
      id: invoice.id,
      tenantId: invoice.tenantId,
      invoiceNumber: invoice.invoiceNumber,
      sourceDocumentKind: invoice.sourceDocumentKind,
      sourceDocumentKindLabel: invoice.sourceDocumentKindLabel,
      sourceDocumentWorkflowKind: invoice.sourceDocumentWorkflowKind,
      supplierId: invoice.supplierId,
      supplierName: invoice.supplierName,
      supplierRut: invoice.supplierRut,
      date: invoice.date,
      dueDate: invoice.dueDate,
      reference: invoice.reference,
      status: invoice.status,
      subtotal: invoice.subtotal,
      ivaAmount: invoice.ivaAmount,
      total: invoice.total,
      taxTreatment: invoice.taxTreatment,
      netAmount: invoice.netAmount,
      discountType: invoice.discountType,
      discountValue: invoice.discountValue,
      discountAmount: invoice.discountAmount,
      isDiscountBeforeTax: invoice.isDiscountBeforeTax,
      items: invoice.items,
      createdAt: invoice.createdAt,
      updatedAt: invoice.updatedAt,
      prepaymentModel: invoice.prepaymentModel,
      sentDate: invoice.sentDate,
      confirmedDate: invoice.confirmedDate,
      receivedDate: invoice.receivedDate,
      paidDate: invoice.paidDate,
      supplierInvoiceNumber: invoice.supplierInvoiceNumber,
      supplierInvoiceDate: invoice.supplierInvoiceDate,
      paidAmount: invoice.paidAmount,
      creditedAmount: invoice.creditedAmount,
      supplierCreditBalance: invoice.supplierCreditBalance,
      receiptFulfillment: invoice.receiptFulfillment,
      transportCarriers: invoice.transportCarriers,
      freightInInvoice: invoice.freightInInvoice,
      balance: invoice.balance,
    );
  }

  void _upsertInvoice(PurchaseInvoice invoice) {
    final fullInvoices = List<PurchaseInvoice>.from(_invoiceCache);
    final fullIndex = fullInvoices.indexWhere((inv) => inv.id == invoice.id);
    if (fullIndex >= 0) {
      fullInvoices[fullIndex] = invoice;
    } else {
      fullInvoices.add(invoice);
    }
    fullInvoices.sort((a, b) => b.date.compareTo(a.date));
    _invoiceCache = fullInvoices;

    final listInvoices = List<PurchaseInvoice>.from(_listInvoiceCache);
    final listIndex = listInvoices.indexWhere((inv) => inv.id == invoice.id);
    final existingListInvoice = listIndex >= 0 ? listInvoices[listIndex] : null;
    final existingFulfillment = existingListInvoice?.receiptFulfillment;
    final authoritativeFulfillment =
        invoice.receiptFulfillment ?? existingFulfillment;

    // The list cache is owned by purchase_invoice_list_read_model. A full
    // purchase_invoices fetch does not contain physical receiving state, so it
    // must never introduce a financial-only row that will be corrected a frame
    // later. It may refresh an existing authoritative row only while preserving
    // that row's fulfillment snapshot.
    if (authoritativeFulfillment != null) {
      final previewInvoice = _toListPreviewInvoice(
        invoice.copyWith(
          receiptFulfillment: authoritativeFulfillment,
          sourceDocumentKindLabel: invoice.sourceDocumentKindLabel ??
              existingListInvoice?.sourceDocumentKindLabel,
          sourceDocumentWorkflowKind: invoice.sourceDocumentWorkflowKind ??
              existingListInvoice?.sourceDocumentWorkflowKind,
          transportCarriers: invoice.transportCarriers ??
              existingListInvoice?.transportCarriers,
          freightInInvoice:
              invoice.freightInInvoice ?? existingListInvoice?.freightInInvoice,
        ),
      );
      if (listIndex >= 0) {
        listInvoices[listIndex] = previewInvoice;
      } else {
        listInvoices.add(previewInvoice);
      }
    } else if (listIndex >= 0) {
      listInvoices.removeAt(listIndex);
      _listInvoicesCacheTime = null;
    }
    listInvoices.sort((a, b) => b.date.compareTo(a.date));
    _listInvoiceCache = listInvoices;
  }

  void _upsertPayment(PurchasePayment payment) {
    final payments = List<PurchasePayment>.from(_paymentCache);
    final index = payments.indexWhere((item) => item.id == payment.id);
    if (index >= 0) {
      payments[index] = payment;
    } else {
      payments.add(payment);
    }
    payments.sort((a, b) => b.date.compareTo(a.date));
    _paymentCache = payments;
  }

  /// Invalidate payment cache (call after create/update/delete)
  void invalidatePaymentsCache() {
    _paymentsCacheTime = null;
    _paymentsLoaded = false;
    debugPrint('🗑️ [PurchaseService] Payments cache invalidated');
  }

  // Pending data from smart purchase list
  String? _pendingSupplierId;
  List<Map<String, dynamic>>? _pendingLineItems;

  // Realtime channels
  TenantTableChangeSubscription? _purchaseInvoicesChannel;
  TenantTableChangeSubscription? _purchasePaymentsChannel;
  List<TenantTableChangeSubscription> _purchaseReceivingChannels = const [];
  bool _realtimeSetupInFlight = false;

  /// Tenant the live channels are bound to. Every list load used to tear the
  /// three channels down and rebuild them; two loads in flight left one set
  /// orphaned and the events of the gap were lost, which is why a saved
  /// document sometimes never reached the list.
  String? _realtimeTenantId;

  // Public getters for reactive UI
  UnmodifiableListView<PurchaseInvoice> get purchaseInvoices =>
      UnmodifiableListView(_invoiceCache);
  UnmodifiableListView<PurchaseInvoice> get listInvoices =>
      UnmodifiableListView(_listInvoiceCache);
  bool get isLoadingListInvoices => _listInvoicesLoad != null;

  static void setAccountingService(AccountingService accountingService) {
    _accountingService = accountingService;
  }

  // Store data from smart purchase list to be picked up by form page
  void setPendingSmartPurchaseData({
    String? supplierId,
    List<Map<String, dynamic>>? lineItems,
  }) {
    _pendingSupplierId = supplierId;
    _pendingLineItems = lineItems;
    debugPrint(
        '📦 PurchaseService: Stored pending data - supplier: $supplierId, items: ${lineItems?.length}');
  }

  // Retrieve and clear pending data (consume once)
  Map<String, dynamic>? consumePendingSmartPurchaseData() {
    if (_pendingSupplierId == null && _pendingLineItems == null) {
      return null;
    }

    final data = {
      'supplierId': _pendingSupplierId,
      'lineItems': _pendingLineItems,
    };

    // Clear after consuming
    _pendingSupplierId = null;
    _pendingLineItems = null;

    debugPrint('📦 PurchaseService: Consumed pending data');
    return data;
  }

  Future<List<shared_supplier.Supplier>> getSuppliers({
    bool forceRefresh = false,
    bool activeOnly = false,
  }) async {
    if (!await _ensureSupplierAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    // Return cached data if valid
    if (!forceRefresh &&
        _isCacheValid(_suppliersCacheTime) &&
        _supplierCache.isNotEmpty) {
      debugPrint(
          '📦 [PurchaseService] Using cached suppliers (${_supplierCache.length} items)');
      return activeOnly
          ? _supplierCache.where((s) => s.isActive).toList()
          : _supplierCache;
    }
    try {
      final suppliers = await _suppliersLoad.run(
        load: (lease) async {
          final data = await _db.select(
            'suppliers',
            selectColumns: shared_supplier.Supplier.secretFreeSelect,
            orderBy: 'id',
            fetchAll: true,
          );
          final loadedSuppliers = data
              .map((row) => shared_supplier.Supplier.fromJson(row))
              .toList();
          if (loadedSuppliers.any(
            (supplier) => supplier.tenantId != lease.scope.tenantId,
          )) {
            throw StateError(
              'Supplier query returned data outside the authority tenant',
            );
          }
          loadedSuppliers.sort((a, b) {
            final byName = a.name.compareTo(b.name);
            return byName != 0 ? byName : a.id.compareTo(b.id);
          });
          return loadedSuppliers;
        },
        publish: (loadedSuppliers, _) {
          _supplierCache = loadedSuppliers;
          _suppliersLoaded = true;
          _suppliersCacheTime = DateTime.now();
          debugPrint(
            '✅ [PurchaseService] Cached ${_supplierCache.length} suppliers',
          );
          notifyListeners();
        },
      );
      return activeOnly
          ? suppliers.where((supplier) => supplier.isActive).toList()
          : suppliers;
    } on AuthorityScopeChangedException {
      rethrow;
    } catch (e) {
      throw Exception('No se pudieron cargar los proveedores: $e');
    }
  }

  Future<shared_supplier.Supplier?> getSupplier(String id) async {
    if (id.isEmpty) return null;
    if (!await _ensureSupplierAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    if (!_suppliersLoaded) {
      await getSuppliers(forceRefresh: true);
    }
    try {
      return _supplierCache.firstWhere((supplier) => supplier.id == id);
    } catch (_) {}

    try {
      final data = await _db.selectById(
        'suppliers',
        id,
        selectColumns: shared_supplier.Supplier.secretFreeSelect,
      );
      if (data == null) return null;
      return shared_supplier.Supplier.fromJson(data);
    } catch (e) {
      debugPrint('PurchaseService: error obteniendo proveedor $id -> $e');
      return null;
    }
  }

  Future<shared_supplier.Supplier> createSupplier(String name) async {
    try {
      final lease = await _requireSupplierAuthorityLease();
      final tenantId = lease.scope.tenantId;
      final displayName = name.trim();
      if (displayName.isEmpty) {
        throw ArgumentError.value(name, 'name', 'Supplier name is required');
      }

      // Quick-create intentionally does not infer role, accounting behavior or
      // IVA from the screen that happened to create the counterparty. Those
      // dimensions stay open for the supplier profile to define explicitly.
      final provisionalPartyId = const Uuid().v4();
      final retryKey = displayName.toLowerCase();
      final operationId = _supplierCreateRetries.retain(retryKey);
      final result = await _supplierRelationshipService.saveProfile(
        SaveSupplierRelationshipProfileCommand(
          operationId: operationId,
          party: ExternalParty(
            id: provisionalPartyId,
            tenantId: tenantId,
            kind: ExternalPartyKind.other,
            name: displayName,
          ),
          relationship: SupplierRelationship(
            id: provisionalPartyId,
            tenantId: tenantId,
            externalPartyId: provisionalPartyId,
            name: displayName,
            status: SupplierRelationshipStatus.active,
          ),
          defaultTaxTreatment: TaxTreatment.noTax,
        ),
      );
      final supplier = LegacySupplierAdapter.toLegacy(result.profile);
      if (supplier.tenantId != tenantId) {
        throw StateError(
          'Supplier command returned data outside the authority tenant',
        );
      }
      _supplierCreateRetries.complete(retryKey, operationId);
      if (_supplierCacheScope.owns(lease)) {
        invalidateSuppliersCache();
        notifyListeners();
      }
      return supplier;
    } catch (e) {
      throw Exception('No se pudo crear el proveedor: $e');
    }
  }

  Future<shared_supplier.Supplier> updateSupplierOcrTemplate({
    required shared_supplier.Supplier supplier,
    required SupplierOcrTemplate template,
  }) async {
    try {
      final lease = await _requireSupplierAuthorityLease();
      final tenantId = lease.scope.tenantId;
      if (supplier.tenantId != tenantId || supplier.id.isEmpty) {
        throw const AuthorityScopeChangedException();
      }
      final retryKey = [
        supplier.id,
        supplier.updatedAt.toUtc().toIso8601String(),
        template.enabled,
        template.discountParser.name,
      ].join('|');
      final operationId = _supplierOcrRetries.retain(retryKey);
      final result = await _supplierRelationshipService.updateOcrTemplate(
        UpdateSupplierOcrTemplateCommand(
          operationId: operationId,
          supplierId: supplier.id,
          expectedUpdatedAt: supplier.updatedAt,
          template: template,
        ),
      );
      if (result.tenantId != tenantId || result.supplierId != supplier.id) {
        throw const AuthorityScopeChangedException();
      }
      _supplierOcrRetries.complete(retryKey, operationId);
      final updated = supplier.copyWith(
        tenantId: tenantId,
        ocrTemplate: result.template,
        updatedAt: result.updatedAt,
      );
      if (!_supplierCacheScope.owns(lease)) return updated;
      _supplierCache = _supplierCache
          .map((item) => item.id == updated.id ? updated : item)
          .toList(growable: false);
      _suppliersCacheTime = DateTime.now();
      notifyListeners();
      return updated;
    } catch (e) {
      throw Exception('No se pudo actualizar la plantilla OCR: $e');
    }
  }

  Future<List<PurchaseInvoice>> getPurchaseInvoices(
      {bool forceRefresh = false}) async {
    // Return cached data if valid
    if (!forceRefresh &&
        _isCacheValid(_invoicesCacheTime) &&
        _invoiceCache.isNotEmpty) {
      debugPrint(
          '📦 [PurchaseService] Using cached invoices (${_invoiceCache.length} items)');
      return _invoiceCache;
    }
    try {
      final data = await _db.select('purchase_invoices');
      _invoiceCache = data.map((row) => PurchaseInvoice.fromJson(row)).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      _invoicesLoaded = true;
      _invoicesCacheTime = DateTime.now();
      debugPrint('✅ [PurchaseService] Cached ${_invoiceCache.length} invoices');
      _setupPurchaseRealtime(); // Setup realtime after first load
      notifyListeners(); // Notify UI to rebuild after loading invoices
      return _invoiceCache;
    } catch (e) {
      throw Exception('No se pudieron cargar los documentos de compra: $e');
    }
  }

  Future<List<PurchaseSourceDocumentKind>> getSourceDocumentKinds({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _sourceDocumentKindCache.isNotEmpty) {
      return _sourceDocumentKindCache;
    }
    try {
      final rows = await _db.select(
        'purchase_source_document_kinds',
        selectColumns:
            'code,display_name,description,workflow_kind,sort_order,is_active',
        where: 'is_active=true',
        orderBy: 'sort_order',
      );
      final kinds = rows
          .map(PurchaseSourceDocumentKind.fromJson)
          .where((kind) => kind.isActive)
          .toList(growable: false);
      if (kinds.isEmpty ||
          kinds.every(
            (kind) => kind.code != PurchaseSourceDocumentKind.defaultCode,
          )) {
        throw const FormatException(
          'Purchase source document catalog is incomplete',
        );
      }
      _sourceDocumentKindCache = kinds;
      return kinds;
    } catch (e) {
      throw Exception(
        'No se pudo cargar el catálogo de comprobantes de compra: $e',
      );
    }
  }

  Future<List<PurchaseInvoice>> getPurchaseInvoicesForList(
      {bool forceRefresh = false}) {
    final scope = _currentListInvoicesScope;
    final pending = _listInvoicesLoad;
    // Un consumidor que llega durante la carga espera su resultado. Devolver
    // aquí la caché vacía publicaba «sin compras» como una lectura completa.
    if (pending != null && _listInvoicesLoadScope == scope) return pending;
    if (!forceRefresh &&
        hasListInvoicesCache &&
        _isCacheValid(_listInvoicesCacheTime)) {
      debugPrint(
          '📦 [PurchaseService] Using cached purchase invoice list preview (${_listInvoiceCache.length} items)');
      return Future.value(_listInvoiceCache);
    }

    final completion = Completer<List<PurchaseInvoice>>();
    _listInvoicesLoad = completion.future;
    _listInvoicesLoadScope = scope;
    notifyListeners();
    unawaited(_readPurchaseInvoiceList(completion, scope));
    return completion.future;
  }

  Future<void> _readPurchaseInvoiceList(
    Completer<List<PurchaseInvoice>> completion,
    ErpAuthorityScopeKey? scope,
  ) async {
    try {
      final data = await _db.select(
        'purchase_invoice_list_read_model_v2',
        selectColumns: PurchaseInvoice.listReadModelSelect,
        fetchAll: true,
      );
      if (_disposed ||
          scope != _currentListInvoicesScope ||
          !identical(_listInvoicesLoad, completion.future)) {
        throw const AuthorityScopeChangedException();
      }
      _listInvoiceCache = data
          .map((row) => PurchaseInvoice.fromJson(row))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      _listInvoicesCacheTime = DateTime.now();
      _listInvoicesCacheScope = scope;
      debugPrint(
          '✅ [PurchaseService] Cached ${_listInvoiceCache.length} purchase invoice list preview rows');
      _setupPurchaseRealtime();
      completion.complete(_listInvoiceCache);
    } catch (error, stack) {
      completion.completeError(
        error is AuthorityScopeChangedException
            ? error
            : Exception(
                'No se pudieron cargar los documentos de compra: $error'),
        stack,
      );
    } finally {
      if (identical(_listInvoicesLoad, completion.future)) {
        _listInvoicesLoad = null;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<List<PurchaseInvoice>> getInvoicesBySupplier(String supplierId) async {
    try {
      final List<dynamic> data = await _supabase
          .from('purchase_invoices')
          .select()
          .eq('tenant_id', await _tenantService.getTenantId() ?? '')
          .eq('supplier_id', supplierId)
          .order('date', ascending: false);
      return data.map((row) => PurchaseInvoice.fromJson(row)).toList();
    } catch (e) {
      debugPrint('Error getting invoices for supplier: $e');
      return [];
    }
  }

  Future<PurchaseInvoice?> getPurchaseInvoice(String id,
      {bool refresh = false}) async {
    try {
      if (!refresh) {
        for (final invoice in _invoiceCache) {
          if (invoice.id == id) return invoice;
        }
      }

      final data = await _db.selectById('purchase_invoices', id);
      if (data == null) return null;
      final invoice = PurchaseInvoice.fromJson(data);
      _upsertInvoice(invoice);
      return invoice;
    } catch (e) {
      throw Exception('No se pudo obtener la factura: $e');
    }
  }

  Future<PurchaseInvoice?> fetchPurchaseInvoice(String id,
      {bool refresh = false}) {
    return getPurchaseInvoice(id, refresh: refresh);
  }

  /// Check if an invoice number already exists (for duplicate detection)
  /// Returns the existing invoice if found, null otherwise
  /// [excludeId] - Exclude this invoice ID from the check (for editing existing invoices)
  Future<PurchaseInvoice?> checkInvoiceNumberExists(
    String invoiceNumber, {
    String? excludeId,
  }) async {
    if (invoiceNumber.isEmpty) return null;

    try {
      // Ensure cache is loaded
      if (!_invoicesLoaded || _invoiceCache.isEmpty) {
        await getPurchaseInvoices(forceRefresh: true);
      }

      // Check cached invoices for duplicate
      final normalizedNumber = invoiceNumber.trim().toLowerCase();
      for (final invoice in _invoiceCache) {
        if (invoice.id == excludeId) continue; // Skip the invoice being edited
        if (invoice.invoiceNumber.trim().toLowerCase() == normalizedNumber) {
          debugPrint(
              '⚠️ Duplicate invoice number found: $invoiceNumber (ID: ${invoice.id})');
          return invoice;
        }
      }

      return null; // No duplicate found
    } catch (e) {
      debugPrint('Error checking invoice number: $e');
      return null;
    }
  }

  Future<PurchaseInvoice> savePurchaseInvoice(PurchaseInvoice invoice) async {
    try {
      PurchaseInvoice saved;
      if (invoice.id == null) {
        final payload = invoice.toJson()..remove('id');
        // Add tenant_id for new invoices
        final invoiceData = _tenantService.addTenantId(payload);
        final result = await _db.insert('purchase_invoices', invoiceData);
        saved = PurchaseInvoice.fromJson(result);
      } else {
        final payload = invoice.toJson();
        payload.remove('created_at');
        await _db.update('purchase_invoices', invoice.id!, payload);
        // Without `refresh` this handed back the cached pre-edit row, so the
        // form and the list kept showing the document as it was before saving.
        final refreshed = await getPurchaseInvoice(invoice.id!, refresh: true);
        saved = refreshed ?? invoice;
      }

      _recordFinancialChange(
        FinancialProjectionChangeKind.purchaseInvoice,
        entityId: saved.id,
        tenantId: saved.tenantId,
      );
      _upsertInvoice(saved);
      // The full cache stays complete — the saved row was just patched into
      // it — so it is only marked stale for the next explicit load. Flagging
      // it as unloaded made the next save's duplicate-number check reload the
      // whole table, items included, before the operator could continue.
      _invoicesCacheTime = null;
      _listInvoicesCacheTime = null;
      // The list rows come from the read model (derived columns live server
      // side), so the list is re-read here instead of waiting for realtime to
      // notice our own write. It runs in the background: the edited row was
      // already patched in place above and the caller can navigate at once.
      if (_listInvoicesCacheTime != null || _listInvoiceCache.isNotEmpty) {
        unawaited(_refreshListInvoicesQuietly());
      }
      // NOTE: Accounting entries are now created automatically by database triggers
      // when invoice status changes to 'received'. No need to call _postAccountingEntry here.
      // await _postAccountingEntry(saved);
      notifyListeners();
      return saved;
    } catch (e) {
      throw Exception('No se pudo guardar la factura de compra: $e');
    }
  }

  Future<void> deletePurchaseInvoice(String id) async {
    debugPrint('🗑️ DELETE PURCHASE INVOICE CALLED - ID: $id');

    try {
      final client = Supabase.instance.client;

      // The database permits deletion only for drafts. Posted accounting and
      // inventory evidence is reversed through document commands, never erased
      // by the client.
      debugPrint('🗑️ Deleting purchase invoice from database...');
      final tenantId = await _requireTenantId();
      final response = await client
          .from('purchase_invoices')
          .delete()
          .eq('id', id)
          .eq('tenant_id', tenantId)
          .select(); // Request response to verify deletion

      debugPrint('📊 Delete response: $response');
      debugPrint('✅ Purchase invoice deleted from database');

      // Clear cache and reload
      debugPrint('🔄 Clearing cache and refreshing invoice list...');
      invalidateInvoicesCache();
      _recordFinancialChange(
        FinancialProjectionChangeKind.purchaseInvoice,
        entityId: id,
        tenantId: _tenantService.currentTenantId,
      );
      _invoiceCache = const []; // Clear cache
      _invoicesLoaded = false;
      await getPurchaseInvoices(forceRefresh: true);
      debugPrint('🔔 Notifying listeners...');
      notifyListeners();
      debugPrint('✅ DELETE COMPLETE!');
    } catch (e) {
      debugPrint('❌ DELETE ERROR: $e');
      rethrow;
    }
  }

  /// Update the status of a purchase invoice
  /// This triggers database triggers for inventory and accounting
  Future<PurchaseInvoice?> updateInvoiceStatus(
    String invoiceId,
    PurchaseInvoiceStatus status,
  ) async {
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      final payload = {
        'status': status.name,
        'updated_at': now,
      };

      // Set the appropriate workflow date field based on status
      switch (status) {
        case PurchaseInvoiceStatus.sent:
          payload['sent_date'] = now;
          break;
        case PurchaseInvoiceStatus.confirmed:
          payload['confirmed_date'] = now;
          break;
        case PurchaseInvoiceStatus.received:
          payload['received_date'] = now;
          break;
        case PurchaseInvoiceStatus.paid:
          payload['paid_date'] = now;
          break;
        default:
          // For draft and cancelled, don't set any workflow date
          break;
      }

      final previous = _findCachedInvoice(invoiceId);
      final result = await _db.update('purchase_invoices', invoiceId, payload);
      final updated = PurchaseInvoice.fromJson(result);

      _upsertInvoice(updated);
      _recordFinancialChange(
        FinancialProjectionChangeKind.purchaseInvoice,
        entityId: updated.id,
        tenantId: updated.tenantId,
      );

      // The triggers post or delete the journal entry only when the document
      // enters or leaves confirmed/received/paid. Draft ↔ sent touches no
      // accounting, yet every transition waited here for the chart of
      // accounts and a page of journal entries — two round trips that made
      // «Volver a borrador» feel heavy. When the journal did change, the
      // reload runs in the background: nothing on the document page reads
      // it before the next frame.
      if (_accountingService != null &&
          (_postsAccounting(status) ||
              previous == null ||
              _postsAccounting(previous.status))) {
        unawaited(_refreshAccountingProjection());
      }

      // Read the row back: AFTER triggers recalculate balances the RETURNING
      // row does not carry yet.
      final refreshed = await getPurchaseInvoice(invoiceId, refresh: true);

      notifyListeners();
      return refreshed ?? updated;
    } catch (e) {
      debugPrint('PurchaseService.updateInvoiceStatus error: $e');
      rethrow;
    }
  }

  /// **Un pedido a proveedor queda «Enviado» sólo con lo que salió.**
  ///
  /// [sentLines] son las líneas que llevaba el PDF que se le mandó (producto y
  /// cantidad). La base las compara con el pedido guardado: si entretanto
  /// entró otra venta, no lo marca y lo dice, porque lo nuevo no le llegó al
  /// proveedor (`purchase_order_mark_sent_v1`, 20261122010000). Repetirlo con
  /// el pedido ya enviado devuelve lo mismo.
  Future<PurchaseInvoice> markOrderSent(
    String invoiceId, {
    required List<({String productId, double quantity})> sentLines,
  }) async {
    final tenantId = await _requireTenantId();
    final raw = await _db.rpc(
      'purchase_order_mark_sent_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_purchase_invoice_id': invoiceId,
        'p_sent_lines': [
          for (final line in sentLines)
            {'product_id': line.productId, 'quantity': line.quantity},
        ],
      },
    );
    final sent = PurchaseInvoice.fromJson(
      Map<String, dynamic>.from(raw as Map),
    );
    _upsertInvoice(sent);
    _recordFinancialChange(
      FinancialProjectionChangeKind.purchaseInvoice,
      entityId: sent.id,
      tenantId: sent.tenantId,
    );
    notifyListeners();
    return sent;
  }

  /// El chat de WhatsApp del proveedor donde va el PDF del pedido: el de su
  /// vendedor y, si no, el más reciente. Dice si el proveedor escribió en las
  /// últimas 24 h (`purchase_order_supplier_chat_v1`, 20261122010000).
  Future<PurchaseOrderSupplierChat> supplierOrderChat(String supplierId) async {
    final tenantId = await _requireTenantId();
    final raw = await _db.rpc(
      'purchase_order_supplier_chat_v1',
      params: {'p_tenant_id': tenantId, 'p_supplier_id': supplierId},
    );
    final data = Map<String, dynamic>.from(raw as Map);
    return PurchaseOrderSupplierChat(
      conversationId: data['conversation_id']?.toString(),
      windowOpen: data['window_open'] == true,
    );
  }

  /// Cuándo le sale solo el pedido abierto de un proveedor, en la mañana de
  /// un día hábil (20261122030000); null si no sale solo (no lleva ventas
  /// web, el proveedor no tiene hora o la tienda no lo encendió).
  Future<DateTime?> openOrderSendAt(String invoiceId) async {
    final tenantId = await _requireTenantId();
    final raw = await _db.rpc(
      'supplier_open_order_schedule_v1',
      params: {'p_tenant_id': tenantId, 'p_purchase_invoice_id': invoiceId},
    );
    final data = raw is Map ? raw : const {};
    final sendAt = data['send_at'];
    return sendAt == null ? null : DateTime.tryParse(sendAt.toString());
  }

  static bool _postsAccounting(PurchaseInvoiceStatus status) =>
      status == PurchaseInvoiceStatus.confirmed ||
      status == PurchaseInvoiceStatus.received ||
      status == PurchaseInvoiceStatus.paid;

  PurchaseInvoice? _findCachedInvoice(String id) {
    for (final invoice in _invoiceCache) {
      if (invoice.id == id) return invoice;
    }
    for (final invoice in _listInvoiceCache) {
      if (invoice.id == id) return invoice;
    }
    return null;
  }

  Future<void> _refreshAccountingProjection() async {
    final accounting = _accountingService;
    if (accounting == null) return;
    try {
      await accounting.initialize();
      await accounting.journalEntries.loadJournalEntries();
    } catch (e) {
      debugPrint('PurchaseService: no se pudo refrescar el libro diario: $e');
    }
  }

  Future<void> _refreshPaymentsQuietly() async {
    try {
      await getPurchasePayments(forceRefresh: true);
    } catch (e) {
      debugPrint('PurchaseService: no se pudo refrescar los pagos: $e');
    }
  }

  Future<void> _refreshListInvoicesQuietly() async {
    try {
      await getPurchaseInvoicesForList(forceRefresh: true);
    } catch (e) {
      debugPrint('PurchaseService: no se pudo refrescar la lista: $e');
    }
  }

  void _removeInvoiceFromCaches(String id) {
    _invoiceCache = _invoiceCache.where((invoice) => invoice.id != id).toList();
    _listInvoiceCache =
        _listInvoiceCache.where((invoice) => invoice.id != id).toList();
  }

  void _releasePurchaseRealtime() {
    final invoices = _purchaseInvoicesChannel;
    final payments = _purchasePaymentsChannel;
    final receiving = _purchaseReceivingChannels;
    _purchaseInvoicesChannel = null;
    _purchasePaymentsChannel = null;
    _purchaseReceivingChannels = const [];
    if (invoices != null) unawaited(invoices.unsubscribe());
    if (payments != null) unawaited(payments.unsubscribe());
    for (final channel in receiving) {
      unawaited(channel.unsubscribe());
    }
  }

  /// A statement changed more invoices than a message names, or the topic
  /// came back after a gap: both caches are read again.
  Future<void> _reloadInvoicesAfterBulkChange() async {
    final hadFullCache = _invoicesCacheTime != null || _invoiceCache.isNotEmpty;
    try {
      if (hadFullCache) await getPurchaseInvoices(forceRefresh: true);
    } catch (e) {
      debugPrint('PurchaseService: no se pudo releer las facturas: $e');
    }
    await _refreshListInvoicesQuietly();
    if (!_disposed) notifyListeners();
  }

  /// One changed row refreshes one row. Reloading the whole
  /// `purchase_invoices` table — items included — after every status click
  /// was most of what made a simple transition feel heavy. The list read
  /// model is still re-read because its derived columns live server side.
  Future<void> _handleInvoiceRealtimeChange(
    PostgresChangePayload payload,
  ) async {
    if (!kReleaseMode) {
      debugPrint(
        '🔔 [PurchaseService] Purchase invoice changed: ${payload.eventType}',
      );
    }
    final hadFullCache = _invoicesCacheTime != null || _invoiceCache.isNotEmpty;
    final hadListCache =
        _listInvoicesCacheTime != null || _listInvoiceCache.isNotEmpty;
    if (payload.eventType == PostgresChangeEvent.delete) {
      final id = payload.oldRecord['id']?.toString() ?? '';
      if (id.isNotEmpty) _removeInvoiceFromCaches(id);
    } else if (hadFullCache) {
      final id = payload.newRecord['id']?.toString() ?? '';
      if (id.isNotEmpty) {
        try {
          await getPurchaseInvoice(id, refresh: true);
        } catch (e) {
          debugPrint('PurchaseService: no se pudo releer $id: $e');
        }
      }
    }
    if (hadListCache) unawaited(_refreshListInvoicesQuietly());
    notifyListeners();
  }

  /// Moves a document that was just dispatched to the supplier from
  /// «Borrador» to «Enviada», and says what actually happened.
  ///
  /// The transition lives here, not in the surface that sent it: a chat window
  /// should not know the purchase workflow, and a document someone else
  /// already advanced must not be walked backwards by a late confirmation.
  Future<PurchaseDocumentSendOutcome> markDocumentSentAfterDispatch(
    String invoiceId,
  ) async {
    final current = await getPurchaseInvoice(invoiceId, refresh: true);
    if (current == null) return PurchaseDocumentSendOutcome.missing;
    if (current.status != PurchaseInvoiceStatus.draft) {
      return PurchaseDocumentSendOutcome.alreadyAdvanced;
    }
    await updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.sent);
    return PurchaseDocumentSendOutcome.marked;
  }

  /// Mark invoice as received (triggers inventory increase and accounting)
  Future<PurchaseInvoice?> markAsReceived(String invoiceId) async {
    return updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.received);
  }

  /// Mark invoice as paid
  Future<PurchaseInvoice?> markAsPaid(String invoiceId) async {
    return updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.paid);
  }

  /// Cancel invoice
  Future<PurchaseInvoice?> cancelInvoice(String invoiceId) async {
    return updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.cancelled);
  }

  /// Revert to draft (from received or paid)
  /// This reverses inventory and accounting changes
  Future<PurchaseInvoice?> revertToDraft(String invoiceId) async {
    try {
      // Reversal is handled by database triggers
      return updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.draft);
    } catch (e) {
      debugPrint('PurchaseService.revertToDraft error: $e');
      rethrow;
    }
  }

  /// Revert to received (from paid)
  /// This only changes status, keeps inventory/accounting
  Future<PurchaseInvoice?> revertToReceived(String invoiceId) async {
    try {
      return updateInvoiceStatus(invoiceId, PurchaseInvoiceStatus.received);
    } catch (e) {
      debugPrint('PurchaseService.revertToReceived error: $e');
      rethrow;
    }
  }

  // ignore: unused_element
  Future<void> _postAccountingEntry(PurchaseInvoice invoice) async {
    try {
      if (_accountingService == null) return;
      if (invoice.status == PurchaseInvoiceStatus.draft) return;

      await _accountingService!.postPurchaseEntry(
        date: invoice.date,
        supplierName: invoice.supplierName ?? 'Proveedor',
        invoiceNumber: invoice.invoiceNumber,
        subtotal: invoice.subtotal,
        ivaAmount: invoice.ivaAmount,
        total: invoice.total,
      );
    } catch (e) {
      debugPrint('PurchaseService: error creando asiento contable -> $e');
    }
  }

  // =====================================================
  // Purchase Payments
  // =====================================================

  Future<List<PurchasePayment>> getPurchasePayments(
      {bool forceRefresh = false}) async {
    if (_paymentsLoaded && !forceRefresh) {
      return _paymentCache;
    }

    try {
      final data = await _db.select(
        'purchase_payments',
        fetchAll: true,
      );
      _paymentCache = data
          .map((row) => PurchasePayment.fromJson(row))
          .where((payment) => payment.deletedAt == null)
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date)); // Most recent first

      _paymentsLoaded = true;
      notifyListeners();
      return _paymentCache;
    } catch (e) {
      throw Exception('No se pudieron cargar los pagos de compras: $e');
    }
  }

  Future<PurchasePayment?> getPurchasePayment(String id,
      {bool refresh = false}) async {
    if (!refresh) {
      for (final payment in _paymentCache) {
        if (payment.id == id && payment.deletedAt == null) return payment;
      }
    }

    try {
      final data = await _db.selectById('purchase_payments', id);
      if (data == null) return null;
      final payment = PurchasePayment.fromJson(data);
      if (payment.deletedAt != null) return null;
      return payment;
    } catch (e) {
      throw Exception('No se pudo obtener el pago de compra: $e');
    }
  }

  Future<PurchasePayment?> fetchPurchasePayment(String id,
      {bool refresh = false}) {
    return getPurchasePayment(id, refresh: refresh);
  }

  Future<List<PurchasePayment>> getPaymentsForInvoice(String invoiceId) async {
    try {
      final data = await _db.select(
        'purchase_payments',
        where: 'invoice_id=$invoiceId',
      );

      return data
          .map((row) => PurchasePayment.fromJson(row))
          .where((payment) => payment.deletedAt == null)
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    } catch (e) {
      throw Exception('No se pudieron cargar los pagos de la factura: $e');
    }
  }

  Future<PurchasePayment> createPayment(PurchasePayment payment) async {
    try {
      final payload = payment.toJson()..remove('id');
      final result = await _db.insert('purchase_payments', payload);
      final created = PurchasePayment.fromJson(result);
      _recordFinancialChange(
        FinancialProjectionChangeKind.purchasePayment,
        entityId: created.id,
        tenantId: created.tenantId,
      );

      await _refreshAfterPayment(payment.invoiceId);
      return created;
    } on PostgrestException catch (e) {
      if (_isPaymentIdempotencyConflict(e) && payment.idempotencyKey != null) {
        final existing = await _findPaymentByIdempotencyKey(payment);
        if (existing != null) {
          _recordFinancialChange(
            FinancialProjectionChangeKind.purchasePayment,
            entityId: existing.id,
            tenantId: existing.tenantId,
          );
          await _refreshAfterPayment(existing.invoiceId);
          return existing;
        }
      }
      throw Exception('No se pudo registrar el pago: ${e.message}');
    } catch (e) {
      throw Exception('No se pudo registrar el pago: $e');
    }
  }

  /// Applies an explicit correction to an existing supplier payment through
  /// the database-owned accounting command. The command preserves payment and
  /// invoice identities, checks optimistic concurrency, records the reason,
  /// and rebuilds settlement evidence only when a financial field changed.
  Future<PurchasePaymentCorrectionResult> correctPurchasePayment({
    required PurchasePayment current,
    required String paymentMethodId,
    required double amount,
    required DateTime date,
    required String? reference,
    required String? notes,
    required String reason,
    String? operationKey,
  }) async {
    final paymentId = current.id;
    if (paymentId == null || paymentId.isEmpty) {
      throw ArgumentError('El pago no tiene una identidad persistida.');
    }

    final key = operationKey?.trim().isNotEmpty == true
        ? operationKey!.trim()
        : const Uuid().v4();
    final params = <String, dynamic>{
      'p_payment_id': paymentId,
      'p_expected_updated_at': current.updatedAt.toUtc().toIso8601String(),
      'p_operation_key': key,
      'p_payment_method_id': paymentMethodId,
      'p_amount': amount.round(),
      'p_date': date.toUtc().toIso8601String(),
      'p_reference': _blankToNull(reference),
      'p_notes': _blankToNull(notes),
      'p_reason': reason.trim(),
    };

    dynamic raw;
    try {
      raw = await _db.rpc(
        'correct_purchase_payment',
        params: params,
      );
    } catch (error, stackTrace) {
      if (!_isOutcomeAmbiguous(error)) rethrow;
      try {
        raw = await _db.rpc(
          'get_purchase_payment_edit_operation',
          params: {'p_operation_key': key},
        );
      } catch (_) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (raw == null) Error.throwWithStackTrace(error, stackTrace);
    }

    final result = _parsePaymentCorrectionResult(raw);
    _upsertPayment(result.payment);
    invalidateInvoicesCache();
    invalidatePaymentsCache();
    _recordFinancialChange(
      FinancialProjectionChangeKind.purchasePayment,
      entityId: result.payment.id,
      tenantId: result.payment.tenantId,
    );
    notifyListeners();

    // The correction is already durably committed and acknowledged. Refresh
    // failures must not turn that success into a false save failure or invite
    // an unsafe second correction.
    try {
      await getPurchaseInvoice(result.payment.invoiceId, refresh: true);
    } catch (error) {
      debugPrint(
        'PurchaseService.correctPurchasePayment post-commit refresh failed: '
        '$error',
      );
    }
    unawaited(_refreshPaymentsQuietly());
    if (_listInvoicesCacheTime != null || _listInvoiceCache.isNotEmpty) {
      unawaited(_refreshListInvoicesQuietly());
    }
    unawaited(_refreshAccountingProjection());
    return result;
  }

  Future<List<PurchasePaymentEditEvent>> loadPurchasePaymentEditEvents(
    String paymentId,
  ) async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) return const [];

    final response = await _supabase
        .from('purchase_payment_edit_events')
        .select()
        .eq('tenant_id', tenantId)
        .eq('payment_id', paymentId)
        .order('created_at', ascending: false);
    return (response as List)
        .map(
          (row) => PurchasePaymentEditEvent.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList(growable: false);
  }

  PurchasePaymentCorrectionResult _parsePaymentCorrectionResult(dynamic raw) {
    if (raw is! Map || raw['payment'] is! Map || raw['event'] is! Map) {
      throw StateError('La respuesta de corrección del pago es inválida.');
    }
    final payment = PurchasePayment.fromJson(
      Map<String, dynamic>.from(raw['payment'] as Map),
    );
    final event = PurchasePaymentEditEvent.fromJson(
      Map<String, dynamic>.from(raw['event'] as Map),
    );
    return PurchasePaymentCorrectionResult(
      payment: payment,
      event: event,
      replayed: raw['replayed'] == true,
      financialFieldsChanged: raw['financial_fields_changed'] == true ||
          event.financialFieldsChanged,
      legacyJournalRelinked:
          raw['legacy_journal_relinked'] == true || event.legacyJournalRelinked,
    );
  }

  bool _isOutcomeAmbiguous(Object error) {
    return error is! PostgrestException ||
        error.code == null ||
        error.code!.isEmpty;
  }

  String? _blankToNull(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  bool _isPaymentIdempotencyConflict(PostgrestException error) {
    final details = error.details?.toString() ?? '';
    return error.code == '23505' &&
        (error.message.contains('idempotency') ||
            details.contains('idempotency'));
  }

  Future<PurchasePayment?> _findPaymentByIdempotencyKey(
      PurchasePayment payment) async {
    final data = await _supabase
        .from('purchase_payments')
        .select()
        .eq('tenant_id', payment.tenantId)
        .eq('idempotency_key', payment.idempotencyKey!)
        .maybeSingle();

    if (data == null) {
      return null;
    }

    return PurchasePayment.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> _refreshAfterPayment(String invoiceId) async {
    // The payment is committed. The invoice row is read back because its
    // balance decides whether the document is now paid; the payments list
    // and the list read model are projections and refresh in the background
    // instead of holding the payment screen (the old path reloaded the whole
    // invoices table, items included, before returning).
    final updatedInvoice = await getPurchaseInvoice(invoiceId, refresh: true);
    unawaited(_refreshPaymentsQuietly());
    if (_listInvoicesCacheTime != null || _listInvoiceCache.isNotEmpty) {
      unawaited(_refreshListInvoicesQuietly());
    }
    final balance = updatedInvoice == null
        ? 0.0
        : (updatedInvoice.balance.abs() < 1 ? 0.0 : updatedInvoice.balance);
    if (updatedInvoice != null &&
        balance <= 0 &&
        updatedInvoice.paidAmount > 0 &&
        updatedInvoice.status != PurchaseInvoiceStatus.received &&
        updatedInvoice.receivedDate == null &&
        updatedInvoice.status != PurchaseInvoiceStatus.paid) {
      debugPrint(
          '💰 Invoice ${updatedInvoice.invoiceNumber} fully paid (balance: $balance). Updating status to PAID.');
      await markAsPaid(updatedInvoice.id!);
    }

    notifyListeners();
  }

  Future<void> deletePayment(String paymentId) async {
    try {
      await _db.delete('purchase_payments', paymentId);
      _recordFinancialChange(
        FinancialProjectionChangeKind.purchasePayment,
        entityId: paymentId,
        tenantId: _tenantService.currentTenantId,
      );

      // Refresh caches
      await getPurchasePayments(forceRefresh: true);
      await getPurchaseInvoices(forceRefresh: true);

      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo eliminar el pago: $e');
    }
  }

  // =====================================================
  // 5-Status Workflow Methods
  // =====================================================

  /// Mark invoice as sent to supplier (Draft → Sent)
  Future<void> markInvoiceAsSent(String invoiceId) async {
    try {
      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({
            'status': 'sent',
            'sent_date': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo marcar como enviada: $e');
    }
  }

  /// Confirm invoice with supplier details (Sent → Confirmed)
  Future<void> confirmInvoice({
    required String invoiceId,
    required String supplierInvoiceNumber,
    required DateTime supplierInvoiceDate,
  }) async {
    try {
      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({
            'status': 'confirmed',
            'confirmed_date': DateTime.now().toUtc().toIso8601String(),
            'supplier_invoice_number': supplierInvoiceNumber,
            'supplier_invoice_date':
                supplierInvoiceDate.toUtc().toIso8601String(),
          })
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo confirmar la factura: $e');
    }
  }

  /// Mark invoice as received (Confirmed → Received)
  /// Triggers inventory update via database trigger
  Future<void> markInvoiceAsReceived(String invoiceId) async {
    try {
      // DEBUG: Log the update data being sent
      final updateData = {
        'status': 'received',
        'received_date': DateTime.now().toUtc().toIso8601String(),
      };
      print(
          '🔵 DEBUG - markInvoiceAsReceived: Updating invoice $invoiceId with data: $updateData');

      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update(updateData)
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      print(
          '✅ DEBUG - markInvoiceAsReceived: Successfully updated to received status');

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      print('❌ DEBUG - markInvoiceAsReceived ERROR: $e');
      print('   Invoice ID: $invoiceId');
      if (e is PostgrestException) {
        print('   Postgrest code: ${e.code}');
        print('   Postgrest message: ${e.message}');
        print('   Postgrest details: ${e.details}');
        print('   Postgrest hint: ${e.hint}');
      }
      throw Exception('No se pudo marcar como recibida: $e');
    }
  }

  /// Register payment for invoice
  /// Creates payment record and journal entry
  Future<void> registerInvoicePayment({
    required String invoiceId,
    required double amount,
    required String paymentMethod,
    required String bankAccountId,
    required DateTime paymentDate,
    String? idempotencyKey,
    String? reference,
    String? notes,
  }) async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        throw Exception('No se pudo obtener el tenant ID');
      }

      await createPayment(
        PurchasePayment(
          tenantId: tenantId,
          invoiceId: invoiceId,
          paymentMethodId: paymentMethod,
          idempotencyKey: idempotencyKey,
          amount: amount,
          date: paymentDate,
          reference: reference,
          notes: notes,
        ),
      );
    } catch (e) {
      throw Exception('No se pudo registrar el pago: $e');
    }
  }

  /// Revert invoice to Draft status
  /// Deletes journal entries and reverses inventory (via trigger)
  Future<void> revertInvoiceToDraft(String invoiceId) async {
    try {
      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({'status': 'draft'})
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo revertir a borrador: $e');
    }
  }

  /// Revert invoice to Sent status
  Future<void> revertInvoiceToSent(String invoiceId) async {
    try {
      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({'status': 'sent'})
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo revertir a enviada: $e');
    }
  }

  /// Revert invoice to Confirmed status
  Future<void> revertInvoiceToConfirmed(String invoiceId) async {
    try {
      // DEBUG: Log the revert action
      print(
          '🔵 DEBUG - revertInvoiceToConfirmed: Reverting invoice $invoiceId from paid to confirmed');

      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({'status': 'confirmed'})
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      print(
          '✅ DEBUG - revertInvoiceToConfirmed: Successfully reverted to confirmed status');

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      print('❌ DEBUG - revertInvoiceToConfirmed ERROR: $e');
      print('   Invoice ID: $invoiceId');
      if (e is PostgrestException) {
        print('   Postgrest code: ${e.code}');
        print('   Postgrest message: ${e.message}');
        print('   Postgrest details: ${e.details}');
        print('   Postgrest hint: ${e.hint}');
      }
      throw Exception('No se pudo revertir a confirmada: $e');
    }
  }

  /// Revert invoice to Paid status (for prepayment model)
  Future<void> revertInvoiceToPaid(String invoiceId) async {
    try {
      final tenantId = await _requireTenantId();
      await _supabase
          .from('purchase_invoices')
          .update({'status': 'paid'})
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId);

      await getPurchaseInvoices(forceRefresh: true);
      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo revertir a pagada: $e');
    }
  }

  /// Delete last payment and revert status
  /// Deletes payment record and associated journal entry
  Future<void> undoLastPayment(String invoiceId) async {
    try {
      final tenantId = await _requireTenantId();
      // Get the invoice to check prepayment model
      final invoiceData = await _supabase
          .from('purchase_invoices')
          .select('prepayment_model')
          .eq('id', invoiceId)
          .eq('tenant_id', tenantId)
          .single();

      final isPrepayment = invoiceData['prepayment_model'] == true;

      // Get last payment
      final payments = await _supabase
          .from('purchase_payments')
          .select()
          .eq('invoice_id', invoiceId)
          .eq('tenant_id', tenantId)
          .order('date', ascending: false)
          .limit(1);

      if (payments.isEmpty) {
        throw Exception('No hay pagos para deshacer');
      }

      final paymentId = payments.first['id'];
      await _db.delete('purchase_payments', paymentId);

      // Check if there are remaining payments
      final remainingPayments = await _supabase
          .from('purchase_payments')
          .select()
          .eq('invoice_id', invoiceId)
          .eq('tenant_id', tenantId);

      // If no payments left, revert status based on model
      if (remainingPayments.isEmpty) {
        final newStatus = isPrepayment ? 'confirmed' : 'received';
        await _supabase
            .from('purchase_invoices')
            .update({'status': newStatus})
            .eq('id', invoiceId)
            .eq('tenant_id', tenantId);
      }

      // Refresh caches
      await getPurchasePayments(forceRefresh: true);
      await getPurchaseInvoices(forceRefresh: true);

      notifyListeners();
    } catch (e) {
      throw Exception('No se pudo deshacer el pago: $e');
    }
  }

  // Realtime subscriptions for purchase invoices and payments
  void _setupPurchaseRealtime() async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        debugPrint('⚠️ [PurchaseService] Cannot setup realtime: no tenant_id');
        return;
      }

      // Unirse es asíncrono: una segunda llamada mientras la primera sigue
      // en camino dejaría dos escuchas por tabla.
      if (_realtimeTenantId == tenantId &&
          (_purchaseInvoicesChannel != null || _realtimeSetupInFlight)) {
        return;
      }
      _realtimeTenantId = tenantId;
      _realtimeSetupInFlight = true;

      await _purchaseInvoicesChannel?.unsubscribe();
      await _purchasePaymentsChannel?.unsubscribe();
      for (final channel in _purchaseReceivingChannels) {
        await channel.unsubscribe();
      }
      _purchaseReceivingChannels = const [];

      // La base avisa qué fila cambió por el tema privado de la tienda
      // (`tenant_table_changes.dart`). El manejador de facturas relee la
      // suya por id; sólo necesita saber cuál fue.
      _purchaseInvoicesChannel = await TenantTableChanges.instance.listen(
        client: _supabase,
        tenantId: tenantId,
        table: 'purchase_invoices',
        readRows: false,
        onChange: _handleInvoiceRealtimeChange,
        onReload: () {
          if (_disposed) return;
          unawaited(_reloadInvoicesAfterBulkChange());
        },
      );

      _purchasePaymentsChannel = await TenantTableChanges.instance.listen(
        client: _supabase,
        tenantId: tenantId,
        table: 'purchase_payments',
        readRows: false,
        onChange: (payload) {
          if (_disposed) return;
          if (!kReleaseMode) {
            debugPrint('🔔 [PurchaseService] Purchase payment changed');
          }
          getPurchasePayments(forceRefresh: true);
        },
      );

      void refreshReceiptReadModel(PostgresChangePayload payload) {
        if (!kReleaseMode) {
          debugPrint(
            '🔔 [PurchaseService] Purchase receiving evidence changed: '
            '${payload.table} ${payload.eventType}',
          );
        }
        if (_disposed) return;
        getPurchaseInvoicesForList(forceRefresh: true);
      }

      _purchaseReceivingChannels = [
        for (final table in const [
          'purchase_receipts',
          'purchase_receipt_resolution_allocations',
          'purchase_credit_notes',
          // Asignar o quitar el transporte cambia la columna «Transporte».
          'expense_links',
        ])
          await TenantTableChanges.instance.listen(
            client: _supabase,
            tenantId: tenantId,
            table: table,
            readRows: false,
            onChange: refreshReceiptReadModel,
          ),
      ];

      if (_disposed) {
        _releasePurchaseRealtime();
        return;
      }

      if (!kReleaseMode) {
        debugPrint('✅ [PurchaseService] Realtime subscriptions active');
      }
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('❌ [PurchaseService] Failed to setup realtime: $e');
      }
    } finally {
      _realtimeSetupInFlight = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _supplierRelationshipService.supplierCommandRevision.removeListener(
      _handleSupplierCommandCommitted,
    );
    _releasePurchaseRealtime();
    _realtimeTenantId = null;
    super.dispose();
  }
}
