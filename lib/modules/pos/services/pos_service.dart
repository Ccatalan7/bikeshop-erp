import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/models/product.dart';
import '../../../shared/models/customer.dart';
import '../../../shared/models/payment_method.dart' as pm;
import '../../../shared/models/tax_treatment.dart';
import '../../../shared/services/form_drafts/document_draft_store.dart';
import '../../../shared/services/inventory_service.dart';
import '../../../shared/services/network/operation_identity.dart';
import '../../../shared/services/number_generation_service.dart';
import '../../../shared/services/payment_method_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/unsaved_work.dart';
import '../../sales/models/sales_models.dart' as sales_models;
import '../../sales/services/sales_service.dart';
import '../models/payment_method.dart';
import '../models/pos_cart_item.dart';
import '../models/pos_transaction.dart';

class POSService extends ChangeNotifier {
  InventoryService _inventoryService;
  SalesService _salesService;
  PaymentMethodService _paymentMethodService;
  TenantService _tenantService;
  final Uuid _uuid = const Uuid();
  String _checkoutIdempotencyKey = const Uuid().v4();

  // Current sale state
  final List<POSCartItem> _cartItems = [];
  Customer? _selectedCustomer;
  bool _isProcessingSale = false;
  TaxTreatment _taxTreatment = TaxTreatment.noTax; // Default: no tax for POS
  pm.PaymentMethod?
      _selectedPaymentMethod; // Primary payment method for tax detection

  // Invoice payment mode state (NEW)
  sales_models.Invoice? _linkedInvoice;

  POSService({
    required InventoryService inventoryService,
    required SalesService salesService,
    required PaymentMethodService paymentMethodService,
    required TenantService tenantService,
  })  : _inventoryService = inventoryService,
        _salesService = salesService,
        _paymentMethodService = paymentMethodService,
        _tenantService = tenantService {
    UnsavedWork.watch(this, () => hasItemsInCart || _isProcessingSale,
        lostAs: () => null);
  }

  // ---- El computador del taller cambia de persona. El carrito es de quien lo armó: vive
  // en este servicio, que sigue ahí para la que entra.
  static const _draftKey = 'venta:pos';
  static const _staleAfter = Duration(hours: 12);

  /// [userId] deja el computador: su carrito queda guardado a su nombre, y vacío aquí.
  Future<void> keepFor(String userId) async {
    final items = List.of(_cartItems);
    if (items.isNotEmpty) {
      await DocumentDrafts.store.write(DocumentDraft(
        key: _draftKey,
        userId: userId,
        savedAt: DateTime.now(),
        data: {
          'items': [for (final item in items) item.toJson()],
          'customer': _selectedCustomer?.toJson(),
          'tax': _taxTreatment.name,
          // El mismo cobro: si alcanzó a salir, no se repite.
          'key': _checkoutIdempotencyKey,
        },
      ));
    }
    _linkedInvoice = null;
    _selectedPaymentMethod = null;
    clearCart();
  }

  /// [userId] entra de nuevo: vuelve lo que tenía.
  Future<void> bringBack(String userId) async {
    final draft = await DocumentDrafts.store.read(userId, _draftKey);
    if (draft == null) return;
    await DocumentDrafts.store.remove(userId, _draftKey);
    if (_cartItems.isNotEmpty ||
        DateTime.now().difference(draft.savedAt) >= _staleAfter) {
      return;
    }
    final customer = draft.data['customer'];
    _cartItems.addAll([
      for (final item in draft.data['items'] as List)
        POSCartItem.fromJson(Map<String, dynamic>.from(item as Map)),
    ]);
    _selectedCustomer = customer is Map
        ? Customer.fromJson(Map<String, dynamic>.from(customer))
        : null;
    _taxTreatment = TaxTreatment.values.byName(draft.data['tax'] as String);
    _checkoutIdempotencyKey = draft.data['key'] as String;
    notifyListeners();
  }

  @override
  void dispose() {
    UnsavedWork.release(this);
    super.dispose();
  }

  @override
  void notifyListeners() {
    debugPrint(
        '🔔 [POSService] notifyListeners() — stack: ${StackTrace.current.toString().split('\n').take(4).join(' | ')}');
    super.notifyListeners();
  }

  void updateDependencies({
    InventoryService? inventoryService,
    SalesService? salesService,
    PaymentMethodService? paymentMethodService,
    TenantService? tenantService,
  }) {
    if (inventoryService != null) {
      _inventoryService = inventoryService;
    }
    if (salesService != null) {
      _salesService = salesService;
    }
    if (paymentMethodService != null) {
      _paymentMethodService = paymentMethodService;
    }
    if (tenantService != null) {
      _tenantService = tenantService;
    }
  }

  // Getters
  List<POSCartItem> get cartItems => List.unmodifiable(_cartItems);
  Customer? get selectedCustomer => _selectedCustomer;
  bool get isProcessingSale => _isProcessingSale;
  bool get hasItemsInCart => _cartItems.isNotEmpty;
  TaxTreatment get taxTreatment => _taxTreatment;
  pm.PaymentMethod? get selectedPaymentMethod => _selectedPaymentMethod;

  // Invoice payment mode getters (NEW)
  bool get isInvoicePaymentMode => _linkedInvoice != null;
  sales_models.Invoice? get linkedInvoice => _linkedInvoice;

  // Cart calculations (POS uses INCLUDED tax like sales invoices)
  double get cartSubtotal =>
      _cartItems.fold(0.0, (sum, item) => sum + item.subtotal);
  double get cartDiscountAmount =>
      _cartItems.fold(0.0, (sum, item) => sum + item.discountAmount);

  // Net amount after discounts
  double get cartNetAmount => cartSubtotal - cartDiscountAmount;

  // Tax calculation: When tax_included, extract tax by dividing
  double get cartTaxAmount {
    if (_taxTreatment == TaxTreatment.taxIncluded) {
      // Tax is included in price - extract it
      final totalWithTax = cartNetAmount;
      final netBeforeTax = totalWithTax / 1.19;
      return totalWithTax - netBeforeTax;
    } else {
      return 0; // No tax
    }
  }

  // Total is always the net amount (price customer sees)
  double get cartTotal => cartNetAmount;

  double get cartTotalCost =>
      _cartItems.fold(0.0, (sum, item) => sum + item.totalCost);
  int get cartTotalItems =>
      _cartItems.fold(0, (sum, item) => sum + item.quantity);

  // Cart operations
  Future<bool> addToCart(Product product,
      {int quantity = 1, double? customPrice}) async {
    if (quantity <= 0) return false;

    // Check stock availability
    if (product.trackStock && product.availableStockQuantity < quantity) {
      return false;
    }

    // Check if product already in cart
    final existingIndex =
        _cartItems.indexWhere((item) => item.product?.id == product.id);

    if (existingIndex != -1) {
      // Update quantity if product exists
      final existingItem = _cartItems[existingIndex];
      final newQuantity = existingItem.quantity + quantity;

      if (product.trackStock && product.availableStockQuantity < newQuantity) {
        return false;
      }

      _cartItems[existingIndex] = existingItem.copyWith(quantity: newQuantity);
    } else {
      // Add new item
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) return false;

      final cartItem = POSCartItem(
        id: _uuid.v4(),
        tenantId: tenantId,
        product: product,
        quantity: quantity,
        unitPrice: customPrice ?? product.price,
      );
      _cartItems.add(cartItem);
    }

    notifyListeners();
    return true;
  }

  /// Add ad-hoc item (custom description) to cart
  Future<bool> addAdHocItem({
    required String description,
    required double price,
    int quantity = 1,
  }) async {
    if (quantity <= 0 || price < 0) return false;
    if (description.trim().isEmpty) return false;

    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null) return false;

    final cartItem = POSCartItem(
      id: _uuid.v4(),
      tenantId: tenantId,
      product: null,
      adHocDescription: description.trim(),
      quantity: quantity,
      unitPrice: price,
    );

    _cartItems.add(cartItem);
    notifyListeners();
    return true;
  }

  bool removeFromCart(String itemId) {
    final initialLength = _cartItems.length;
    _cartItems.removeWhere((item) => item.id == itemId);
    if (_cartItems.length < initialLength) {
      notifyListeners();
      return true;
    }
    return false;
  }

  bool updateCartItemQuantity(String itemId, int newQuantity) {
    if (newQuantity <= 0) {
      return removeFromCart(itemId);
    }

    final itemIndex = _cartItems.indexWhere((item) => item.id == itemId);
    if (itemIndex != -1) {
      final item = _cartItems[itemIndex];

      // Check stock availability (only for real products, not ad-hoc)
      if (item.product != null) {
        final requiresStock =
            item.product!.productType == ProductType.product &&
                item.product!.trackStock;
        if (requiresStock &&
            item.product!.availableStockQuantity < newQuantity) {
          if (kDebugMode) {
            print('POSService: Insufficient stock for quantity $newQuantity');
          }
          return false;
        }
      }

      _cartItems[itemIndex] = item.copyWith(quantity: newQuantity);
      notifyListeners();
      return true;
    }
    return false;
  }

  bool updateCartItemDiscount(String itemId, double discountPercentage) {
    if (discountPercentage < 0 || discountPercentage > 100) return false;

    final itemIndex = _cartItems.indexWhere((item) => item.id == itemId);
    if (itemIndex != -1) {
      _cartItems[itemIndex] =
          _cartItems[itemIndex].copyWith(discount: discountPercentage);
      notifyListeners();
      return true;
    }
    return false;
  }

  String _holdCheckoutKey() {
    StableOperationKeys.hold(_checkoutIdempotencyKey);
    return _checkoutIdempotencyKey;
  }

  void clearCart() {
    _cartItems.clear();
    _selectedCustomer = null;
    _taxTreatment = TaxTreatment.noTax; // Reset to default
    // La venta se confirmó (o se vació el carro): el próximo carro es otra
    // venta. Mientras tanto la llave se sostiene: la bandeja puede reenviar
    // sola esta venta sin cobrarla dos veces.
    StableOperationKeys.release(_checkoutIdempotencyKey);
    _checkoutIdempotencyKey = _uuid.v4();
    notifyListeners();
  }

  void setCustomer(Customer? customer) {
    _selectedCustomer = customer;
    notifyListeners();
  }

  void setTaxTreatment(TaxTreatment treatment) {
    _taxTreatment = treatment;
    notifyListeners();
  }

  /// Set primary payment method and auto-detect tax treatment
  void setPaymentMethod(pm.PaymentMethod? method) {
    _selectedPaymentMethod = method;

    // Auto-detect tax treatment based on payment method's default
    if (method != null) {
      _taxTreatment = method.defaultTaxTreatment;
    }

    notifyListeners();
  }

  // Invoice payment mode methods (NEW)

  /// Enter invoice payment mode - clears cart and links invoice
  void enterInvoicePaymentMode(sales_models.Invoice invoice) {
    _linkedInvoice = invoice;
    _cartItems.clear(); // Clear cart when entering invoice mode
    notifyListeners();
  }

  /// Exit invoice payment mode - returns to normal POS mode
  void exitInvoicePaymentMode() {
    _linkedInvoice = null;
    notifyListeners();
  }

  /// Get the display total (invoice balance or cart total)
  double get displayTotal {
    if (_linkedInvoice != null) {
      return _linkedInvoice!.balance;
    }
    return cartTotal;
  }

  // Barcode/SKU scanning
  Future<bool> scanProduct(String code) async {
    try {
      // Try barcode first
      Product? product = await _inventoryService.getProductByBarcode(code);

      // If not found by barcode, try SKU
      product ??= await _inventoryService.getProductBySku(code);

      if (product != null) {
        return await addToCart(product);
      }

      if (kDebugMode) print('POSService: Product not found for code: $code');
      return false;
    } catch (e) {
      if (kDebugMode) print('POSService: Error scanning product: $e');
      return false;
    }
  }

  // Checkout process
  pm.PaymentMethod? _databasePaymentMethodFor(POSPayment payment) {
    final canonical = _paymentMethodService.getPaymentMethodById(
      payment.method.id,
    );
    if (canonical != null) return canonical;
    return switch (payment.method.type) {
      PaymentType.cash => _paymentMethodService.getPaymentMethodByCode('cash'),
      // A generic card fallback would collapse debit/credit and could post a
      // customer collection to the legacy outbound business-card account.
      // Card tenders must preserve the exact database method selected by POS.
      PaymentType.card => null,
      PaymentType.transfer =>
        _paymentMethodService.getPaymentMethodByCode('transfer'),
      PaymentType.voucher =>
        _paymentMethodService.getPaymentMethodByCode('cash'),
    };
  }

  Future<POSTransaction?> checkout(List<POSPayment> payments,
      {String? notes}) async {
    if (_cartItems.isEmpty) return null;
    if (_isProcessingSale) return null;
    if (payments.isEmpty) {
      throw Exception('Debe registrar al menos un pago.');
    }

    _isProcessingSale = true;
    notifyListeners();

    final timestamp = DateTime.now();

    final tenantId = await TenantService().getTenantId();
    if (tenantId == null) {
      throw Exception('User does not have a tenant_id. Cannot proceed.');
    }

    try {
      // CRITICAL: Ensure payment methods are loaded from database
      if (_paymentMethodService.paymentMethods.isEmpty) {
        if (kDebugMode) {
          print('POSService: Loading payment methods before checkout...');
        }
        await _paymentMethodService.loadPaymentMethods(forceRefresh: true);
      }

      final totalPaid =
          payments.fold<double>(0, (sum, payment) => sum + payment.amount);
      if (totalPaid < cartTotal) {
        throw Exception('Monto insuficiente para completar la venta.');
      }

      final invoiceItems = _cartItems.map((item) {
        final discountAmount = item.discountAmount;
        return sales_models.InvoiceItem(
          productId: item.product?.id,
          productName: item.displayName,
          productSku: item.product?.sku,
          quantity: item.quantity.toDouble(),
          unitPrice: item.unitPrice,
          discount: discountAmount,
          lineTotal: item.total,
          cost: item.product?.cost ?? 0,
          purchaseTreatment:
              item.product?.purchaseTreatment ?? PurchaseTreatment.inventory,
          isService: item.product?.isService ?? false,
        );
      }).toList();

      final atomicPayments = <sales_models.SalesCheckoutPayment>[];
      double atomicRemaining = cartTotal;
      for (final payment in payments) {
        if (atomicRemaining <= 0) break;
        final method = _databasePaymentMethodFor(payment);
        if (method == null) {
          throw Exception(
              'Método de pago "${payment.method.name}" no encontrado en la base de datos.');
        }
        final applied =
            atomicRemaining < payment.amount ? atomicRemaining : payment.amount;
        if (applied <= 0) continue;
        atomicPayments.add(sales_models.SalesCheckoutPayment(
          paymentMethodId: method.id,
          amount: applied,
          reference: payment.reference,
        ));
        atomicRemaining -= applied;
      }

      try {
        final savedInvoice = await _salesService.createAtomicCheckout(
          source: 'pos',
          checkoutKey: _holdCheckoutKey(),
          saleDate: timestamp,
          taxTreatment: _taxTreatment,
          items: invoiceItems,
          payments: atomicPayments,
          customerId: _selectedCustomer?.id,
          customerName: _selectedCustomer?.name ?? 'Cliente Mostrador',
          customerRut: _selectedCustomer?.rut,
          reference: notes,
        );
        final transaction = POSTransaction(
          id: savedInvoice.id!,
          tenantId: tenantId,
          cashierId: 'current_user',
          customerId: _selectedCustomer?.id,
          customer: _selectedCustomer,
          items: List.from(_cartItems),
          payments: payments,
          subtotal: cartNetAmount,
          taxAmount: cartTaxAmount,
          discountAmount: cartDiscountAmount,
          total: cartTotal,
          status: POSTransactionStatus.completed,
          notes: notes,
          createdAt: timestamp,
          completedAt: timestamp,
          receiptNumber: savedInvoice.invoiceNumber,
        );
        clearCart();
        _isProcessingSale = false;
        notifyListeners();
        return transaction;
      } catch (error) {
        if (!sales_models.isAtomicCheckoutUnavailable(error)) rethrow;
        debugPrint(
            '⚠️ Atomic POS RPC unavailable; using compatible legacy path.');
      }

      final numberService = NumberGenerationService();
      final invoiceNumber = await numberService.nextSalesInvoiceNumber();

      final invoice = sales_models.Invoice(
        tenantId: tenantId,
        customerId: _selectedCustomer?.id,
        invoiceNumber: invoiceNumber,
        customerName: _selectedCustomer?.name ?? 'Cliente Mostrador',
        customerRut: _selectedCustomer?.rut?.isNotEmpty == true
            ? _selectedCustomer!.rut
            : null,
        date: timestamp,
        dueDate: timestamp,
        reference: notes,
        // POS sales are immediately confirmed (not just sent) to trigger accounting
        status: payments.isNotEmpty
            ? sales_models.InvoiceStatus.confirmed
            : sales_models.InvoiceStatus.draft,
        subtotal: cartNetAmount, // Total before tax (for line items display)
        netAmount: cartNetAmount -
            cartTaxAmount, // ✅ CRITICAL: Net revenue (total - IVA)
        ivaAmount: cartTaxAmount,
        total: cartTotal,
        taxTreatment: _taxTreatment, // ✅ Include tax treatment
        items: invoiceItems,
        source: 'pos',
      );

      final savedInvoice = await _salesService.saveInvoice(invoice);
      if (savedInvoice.id == null) {
        throw Exception(
            'No se pudo obtener el identificador de la factura generada.');
      }
      final invoiceId = savedInvoice.id!;

      // Safety net: ensure invoice journal entry is created even if trigger missed it
      try {
        await Supabase.instance.client.rpc(
          'ensure_sales_invoice_journal_entry',
          params: {'p_invoice_id': invoiceId},
        );
      } catch (e) {
        if (kDebugMode) print('⚠️ POS: ensure_sales_invoice_journal_entry: $e');
      }

      double remaining = cartTotal;
      for (final payment in payments) {
        if (remaining <= 0) {
          break;
        }

        final appliedAmount =
            remaining < payment.amount ? remaining : payment.amount;
        if (appliedAmount <= 0) {
          continue;
        }

        // Map POS payment method to payment_method_id
        final dbPaymentMethod = _databasePaymentMethodFor(payment);

        if (dbPaymentMethod == null) {
          if (kDebugMode) {
            print(
                'POSService: Payment method not found for ${payment.method.type}');
            print(
                'POSService: Available payment methods: ${_paymentMethodService.paymentMethods.map((pm) => '${pm.code} (${pm.name})').join(', ')}');
          }
          throw Exception(
              'Método de pago "${payment.method.name}" no encontrado en la base de datos. Por favor, configure los métodos de pago en Configuración.');
        }

        final salesPayment = sales_models.Payment(
          tenantId: savedInvoice.tenantId, // Get from parent invoice
          invoiceId: invoiceId,
          invoiceReference: savedInvoice.invoiceNumber.isNotEmpty
              ? savedInvoice.invoiceNumber
              : invoiceId,
          paymentMethodId: dbPaymentMethod.id,
          idempotencyKey: _uuid.v4(),
          amount: appliedAmount,
          date: timestamp,
          reference: payment.reference,
        );

        await _salesService.registerPayment(salesPayment);
        remaining -= appliedAmount;
      }

      final transaction = POSTransaction(
        id: invoiceId,
        tenantId: tenantId,
        cashierId: 'current_user', // TODO: enlazar con el usuario autenticado
        customerId: _selectedCustomer?.id,
        customer: _selectedCustomer,
        items: List.from(_cartItems),
        payments: payments,
        subtotal: cartNetAmount,
        taxAmount: cartTaxAmount,
        discountAmount: cartDiscountAmount,
        total: cartTotal,
        status: POSTransactionStatus.completed,
        notes: notes,
        createdAt: timestamp,
        completedAt: timestamp,
        receiptNumber: savedInvoice.invoiceNumber.isNotEmpty
            ? savedInvoice.invoiceNumber
            : invoiceId,
      );

      clearCart();

      _isProcessingSale = false;
      notifyListeners();

      return transaction;
    } catch (e) {
      _isProcessingSale = false;
      notifyListeners();
      if (kDebugMode) {
        print('POSService: Checkout error: $e');
      }
      rethrow;
    }
  }

  // Receipt operations
  Future<bool> printReceipt(POSTransaction transaction) async {
    if (kDebugMode) {
      print('POSService: Printing receipt for transaction ${transaction.id}');
    }

    // TODO: Implement actual receipt printing
    // This could integrate with thermal printers, PDF generation, etc.

    return true;
  }

  // Cash drawer operations
  Future<bool> openCashDrawer() async {
    if (kDebugMode) print('POSService: Opening cash drawer');

    // TODO: Implement cash drawer trigger
    // This could send a signal to hardware cash drawer

    return true;
  }

  // Product search for POS
  Future<List<Product>> searchProducts(String query) async {
    return await _inventoryService.searchProducts(query);
  }

  // Calculate change amount
  double calculateChange(double totalPaid) {
    return totalPaid - cartTotal;
  }

  // Validate if transaction can be completed
  bool canCompleteTransaction() {
    return _cartItems.isNotEmpty && !_isProcessingSale;
  }

  // Get available payment methods
  List<PaymentMethod> getAvailablePaymentMethods() {
    return PaymentMethod.defaultMethods
        .where((method) => method.isActive)
        .toList();
  }
}
