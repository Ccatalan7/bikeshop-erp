// Moved from lib/modules/website/models/website_models.dart (2026-10-06):
// the HTML store's customer portal reads the same orders, so the model has
// one owner here; website_models.dart re-exports it.
import 'package:timezone/timezone.dart' as tz;

import '../../shared/utils/shop_zone.dart';
import 'online_order_labels.dart';

class StorefrontIdentitySnapshot {
  const StorefrontIdentitySnapshot({
    this.schemaVersion = 1,
    required this.displayName,
    this.legalName,
    this.tagline,
    this.logoUrl,
    this.supportEmail,
    this.supportPhone,
  });

  const StorefrontIdentitySnapshot.fallback()
    : schemaVersion = 1,
      displayName = 'Tienda',
      legalName = null,
      tagline = null,
      logoUrl = null,
      supportEmail = null,
      supportPhone = null;

  final int schemaVersion;
  final String displayName;
  final String? legalName;
  final String? tagline;
  final String? logoUrl;
  final String? supportEmail;
  final String? supportPhone;

  factory StorefrontIdentitySnapshot.fromJson(Object? value) {
    if (value is! Map) {
      return const StorefrontIdentitySnapshot.fallback();
    }
    final json = Map<String, dynamic>.from(value);
    if (json['schemaVersion'] != 1) {
      return const StorefrontIdentitySnapshot.fallback();
    }

    String? clean(String key) {
      final normalized = json[key]?.toString().trim() ?? '';
      return normalized.isEmpty ? null : normalized;
    }

    return StorefrontIdentitySnapshot(
      displayName: clean('displayName') ?? 'Tienda',
      legalName: clean('legalName'),
      tagline: clean('tagline'),
      logoUrl: clean('logoUrl'),
      supportEmail: clean('supportEmail'),
      supportPhone: clean('supportPhone'),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': schemaVersion,
      'displayName': displayName,
      if (legalName != null) 'legalName': legalName,
      if (tagline != null) 'tagline': tagline,
      if (logoUrl != null) 'logoUrl': logoUrl,
      if (supportEmail != null) 'supportEmail': supportEmail,
      if (supportPhone != null) 'supportPhone': supportPhone,
    };
  }
}

/// Canonical operator-facing name for an online-order delivery mode.
///
/// [OnlineOrder.deliveryDisplayName] delegates here so surfaces that only hold
/// the raw `delivery_type` string — for example an `erp_notifications` payload
/// snapshot — reuse this owner instead of maintaining a second map.
String onlineOrderDeliveryDisplayName(String deliveryType) =>
    onlineOrderDeliveryLabel(deliveryType);

/// Read-only customer copy. A missing notice means the existing
/// transfer flow, including when the server is rehearsing in shadow.
class PublicTransferNotice {
  const PublicTransferNotice._(
    this.subject,
    this.body,
    this.stockConfirmed,
    this.details, {
    required this.awaitsStock,
  });

  final String subject;
  final String body;
  final bool stockConfirmed;
  final Map<String, String> details;

  /// Nobody at the shop has confirmed the stock yet.
  final bool awaitsStock;

  static PublicTransferNotice? fromOrder(
    Map<String, dynamic> order, {
    bool portal = false,
  }) {
    if (order['transferNotice'] == null ||
        !const {
          'transfer',
          'transferencia',
          'bank_transfer',
        }.contains(order['paymentMethod']) ||
        order['status']?.toString().trim().toLowerCase() == 'cancelled' ||
        !const {'pending', 'paid'}.contains(order['paymentStatus'])) {
      return null;
    }
    final snapshot = order['transferDetails'];
    final details = <String, String>{};
    final confirmed =
        order['paymentStatus'] == 'pending' &&
        order['transferStockConfirmed'] == true;
    if (!portal && confirmed && snapshot is Map) {
      for (final key in const [
        'bankName',
        'accountType',
        'accountNumber',
        'accountHolder',
        'rut',
        'contactEmail',
        'instructions',
      ]) {
        final value = snapshot[key]?.toString().trim() ?? '';
        if (value.isNotEmpty) details[key] = value;
        if (value.isEmpty && key != 'instructions') {
          details.clear();
          break;
        }
      }
      final until = DateTime.tryParse('${snapshot['reservedUntil'] ?? ''}');
      if (details.isNotEmpty && until != null) {
        // «24/12 a las 11:30», on the shop's clock. The store loads no locale data.
        final at = tz.TZDateTime.from(until.toUtc(), shopLocation());
        String two(int value) => '$value'.padLeft(2, '0');
        details['reservedUntil'] =
            '${two(at.day)}/${two(at.month)} a las ${two(at.hour)}:${two(at.minute)}';
      }
    }
    return PublicTransferNotice._(
      order['transferSubject']?.toString() ?? '',
      order['transferNotice'].toString(),
      confirmed && (portal || details.isNotEmpty),
      Map.unmodifiable(details),
      awaitsStock:
          order['paymentStatus'] == 'pending' &&
          order['transferStockConfirmed'] != true,
    );
  }
}

class OnlineOrder {
  final String id;
  final String tenantId;
  final String orderNumber;
  final String? customerId;
  final String customerEmail;
  final String customerName;
  final String? customerPhone;
  final String? customerAddress;

  final String deliveryType;
  final String? shippingAddressLine1;
  final String? shippingAddressLine2;
  final String? shippingCity;
  final String? shippingState;
  final String? shippingPostalCode;
  final String? shippingCountry;
  final String? shippingCarrier;
  final String? trackingUrl;

  final double subtotal;
  final double taxAmount;
  final double shippingCost;
  final double discountAmount;
  final double total;

  final String status;
  final String paymentStatus;
  final int version;

  /// Placed to test the store; the ERP list hides it by default.
  final bool isTest;

  final String? paymentMethod;
  final PublicTransferNotice? transferNotice;
  final String? paymentReference;
  final DateTime? paidAt;

  final String? trackingNumber;
  final DateTime? shippedAt;
  final DateTime? deliveredAt;
  final DateTime? readyForPickupAt;
  final DateTime? cancelledAt;
  final String? cancelledReason;
  final double refundAmount;
  final DateTime? refundedAt;

  final String? salesInvoiceId;

  /// Mercado Pago provider truth is committed before stock/accounting. These
  /// fields expose the latest tenant-scoped processing projection to staff;
  /// they never replace [paymentStatus].
  final int? paymentProcessingEventId;
  final String? paymentProviderStatus;
  final String? paymentValidationOutcome;
  final String? paymentProcessingState;
  final int paymentProcessingAttemptCount;
  final DateTime? paymentProcessingLastAttemptedAt;
  final DateTime? paymentProcessingActionRequiredAt;
  final String? paymentProcessingErrorCode;
  final String? paymentProcessingErrorMessage;
  final bool paymentProcessingRequiresRefundReview;

  /// The quote this order was accepted from (20261103010000), attached by the
  /// ERP from `customer_quotes.online_order_id`; null for a cart checkout.
  final String? quoteId;
  final String? quoteNumber;

  final String? customerNotes;
  final String? internalNotes;
  final String? notes;

  final DateTime createdAt;
  final DateTime updatedAt;

  final List<OnlineOrderItem> items;
  final StorefrontIdentitySnapshot storefrontIdentity;

  OnlineOrder({
    required this.id,
    required this.tenantId,
    required this.orderNumber,
    this.customerId,
    required this.customerEmail,
    required this.customerName,
    this.customerPhone,
    this.customerAddress,
    this.deliveryType = 'shipping',
    this.shippingAddressLine1,
    this.shippingAddressLine2,
    this.shippingCity,
    this.shippingState,
    this.shippingPostalCode,
    this.shippingCountry,
    this.shippingCarrier,
    this.trackingUrl,
    required this.subtotal,
    required this.taxAmount,
    required this.shippingCost,
    required this.discountAmount,
    required this.total,
    required this.status,
    required this.paymentStatus,
    this.version = 0,
    this.isTest = false,
    this.paymentMethod,
    this.transferNotice,
    this.paymentReference,
    this.paidAt,
    this.trackingNumber,
    this.shippedAt,
    this.deliveredAt,
    this.readyForPickupAt,
    this.cancelledAt,
    this.cancelledReason,
    this.refundAmount = 0.0,
    this.refundedAt,
    this.salesInvoiceId,
    this.paymentProcessingEventId,
    this.paymentProviderStatus,
    this.paymentValidationOutcome,
    this.paymentProcessingState,
    this.paymentProcessingAttemptCount = 0,
    this.paymentProcessingLastAttemptedAt,
    this.paymentProcessingActionRequiredAt,
    this.paymentProcessingErrorCode,
    this.paymentProcessingErrorMessage,
    this.paymentProcessingRequiresRefundReview = false,
    this.quoteId,
    this.quoteNumber,
    this.customerNotes,
    this.internalNotes,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.items = const [],
    this.storefrontIdentity = const StorefrontIdentitySnapshot.fallback(),
  });

  factory OnlineOrder.fromJson(Map<String, dynamic> json) {
    return OnlineOrder(
      id: json['id'] as String,
      tenantId: json['tenant_id']?.toString() ?? '',
      orderNumber: json['order_number']?.toString() ?? 'N/A',
      customerId: json['customer_id'] as String?,
      customerEmail: json['customer_email']?.toString() ?? '',
      customerName: json['customer_name']?.toString() ?? 'Cliente',
      customerPhone: json['customer_phone'] as String?,
      customerAddress: json['customer_address'] as String?,
      deliveryType: json['delivery_type']?.toString() ?? 'shipping',
      shippingAddressLine1: json['shipping_address_line1'] as String?,
      shippingAddressLine2: json['shipping_address_line2'] as String?,
      shippingCity: json['shipping_city'] as String?,
      shippingState: json['shipping_state'] as String?,
      shippingPostalCode: json['shipping_postal_code'] as String?,
      shippingCountry: json['shipping_country'] as String?,
      shippingCarrier: json['shipping_carrier'] as String?,
      trackingUrl: json['tracking_url'] as String?,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0.0,
      taxAmount: (json['tax_amount'] as num?)?.toDouble() ?? 0.0,
      shippingCost: (json['shipping_cost'] as num?)?.toDouble() ?? 0.0,
      discountAmount: (json['discount_amount'] as num?)?.toDouble() ?? 0.0,
      total: (json['total'] as num?)?.toDouble() ?? 0.0,
      status: json['status'] as String? ?? 'pending',
      paymentStatus: json['payment_status'] as String? ?? 'pending',
      version: (json['version'] as num?)?.toInt() ?? 0,
      isTest: json['is_test'] == true,
      paymentMethod: json['payment_method'] as String?,
      paymentReference: json['payment_reference'] as String?,
      paidAt: json['paid_at'] != null
          ? DateTime.parse(json['paid_at'] as String)
          : null,
      trackingNumber: json['tracking_number'] as String?,
      shippedAt: json['shipped_at'] != null
          ? DateTime.parse(json['shipped_at'] as String)
          : null,
      deliveredAt: json['delivered_at'] != null
          ? DateTime.parse(json['delivered_at'] as String)
          : null,
      readyForPickupAt: json['ready_for_pickup_at'] != null
          ? DateTime.parse(json['ready_for_pickup_at'] as String)
          : null,
      cancelledAt: json['cancelled_at'] != null
          ? DateTime.parse(json['cancelled_at'] as String)
          : null,
      cancelledReason: json['cancelled_reason'] as String?,
      refundAmount: (json['refund_amount'] as num?)?.toDouble() ?? 0.0,
      refundedAt: json['refunded_at'] != null
          ? DateTime.parse(json['refunded_at'] as String)
          : null,
      salesInvoiceId: json['sales_invoice_id'] as String?,
      paymentProcessingEventId: (json['payment_processing_event_id'] as num?)
          ?.toInt(),
      paymentProviderStatus: json['payment_provider_status'] as String?,
      paymentValidationOutcome: json['payment_validation_outcome'] as String?,
      paymentProcessingState: json['payment_processing_state'] as String?,
      paymentProcessingAttemptCount:
          (json['payment_processing_attempt_count'] as num?)?.toInt() ?? 0,
      paymentProcessingLastAttemptedAt:
          json['payment_processing_last_attempted_at'] != null
          ? DateTime.parse(
              json['payment_processing_last_attempted_at'] as String,
            )
          : null,
      paymentProcessingActionRequiredAt:
          json['payment_processing_action_required_at'] != null
          ? DateTime.parse(
              json['payment_processing_action_required_at'] as String,
            )
          : null,
      paymentProcessingErrorCode:
          json['payment_processing_error_code'] as String?,
      paymentProcessingErrorMessage:
          json['payment_processing_error_message'] as String?,
      paymentProcessingRequiresRefundReview:
          json['payment_processing_requires_refund_review'] as bool? ?? false,
      customerNotes: json['customer_notes'] as String?,
      internalNotes: json['internal_notes'] as String?,
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      items:
          (json['online_order_items'] as List<dynamic>?)
              ?.map(
                (item) =>
                    OnlineOrderItem.fromJson(item as Map<String, dynamic>),
              )
              .toList() ??
          [],
      storefrontIdentity: StorefrontIdentitySnapshot.fromJson(
        json['storefront_identity'],
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tenant_id': tenantId,
      'order_number': orderNumber,
      'customer_id': customerId,
      'customer_email': customerEmail,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'delivery_type': deliveryType,
      'shipping_address_line1': shippingAddressLine1,
      'shipping_address_line2': shippingAddressLine2,
      'shipping_city': shippingCity,
      'shipping_state': shippingState,
      'shipping_postal_code': shippingPostalCode,
      'shipping_country': shippingCountry,
      'shipping_carrier': shippingCarrier,
      'tracking_url': trackingUrl,
      'subtotal': subtotal,
      'tax_amount': taxAmount,
      'shipping_cost': shippingCost,
      'discount_amount': discountAmount,
      'total': total,
      'status': status,
      'payment_status': paymentStatus,
      'version': version,
      'is_test': isTest,
      'payment_method': paymentMethod,
      'payment_reference': paymentReference,
      'paid_at': paidAt?.toIso8601String(),
      'tracking_number': trackingNumber,
      'shipped_at': shippedAt?.toIso8601String(),
      'delivered_at': deliveredAt?.toIso8601String(),
      'ready_for_pickup_at': readyForPickupAt?.toIso8601String(),
      'cancelled_at': cancelledAt?.toIso8601String(),
      'cancelled_reason': cancelledReason,
      'refund_amount': refundAmount,
      'refunded_at': refundedAt?.toIso8601String(),
      'sales_invoice_id': salesInvoiceId,
      'payment_processing_event_id': paymentProcessingEventId,
      'payment_provider_status': paymentProviderStatus,
      'payment_validation_outcome': paymentValidationOutcome,
      'payment_processing_state': paymentProcessingState,
      'payment_processing_attempt_count': paymentProcessingAttemptCount,
      'payment_processing_last_attempted_at': paymentProcessingLastAttemptedAt
          ?.toIso8601String(),
      'payment_processing_action_required_at': paymentProcessingActionRequiredAt
          ?.toIso8601String(),
      'payment_processing_error_code': paymentProcessingErrorCode,
      'payment_processing_error_message': paymentProcessingErrorMessage,
      'payment_processing_requires_refund_review':
          paymentProcessingRequiresRefundReview,
      'customer_notes': customerNotes,
      'internal_notes': internalNotes,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'storefront_identity': storefrontIdentity.toJson(),
    };
  }

  OnlineOrder copyWith({
    String? id,
    String? tenantId,
    String? orderNumber,
    String? customerId,
    String? customerEmail,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    String? deliveryType,
    String? shippingAddressLine1,
    String? shippingAddressLine2,
    String? shippingCity,
    String? shippingState,
    String? shippingPostalCode,
    String? shippingCountry,
    String? shippingCarrier,
    String? trackingUrl,
    double? subtotal,
    double? taxAmount,
    double? shippingCost,
    double? discountAmount,
    double? total,
    String? status,
    String? paymentStatus,
    int? version,
    bool? isTest,
    String? paymentMethod,
    PublicTransferNotice? transferNotice,
    String? paymentReference,
    DateTime? paidAt,
    String? trackingNumber,
    DateTime? shippedAt,
    DateTime? deliveredAt,
    DateTime? readyForPickupAt,
    DateTime? cancelledAt,
    String? cancelledReason,
    double? refundAmount,
    DateTime? refundedAt,
    String? salesInvoiceId,
    int? paymentProcessingEventId,
    String? paymentProviderStatus,
    String? paymentValidationOutcome,
    String? paymentProcessingState,
    int? paymentProcessingAttemptCount,
    DateTime? paymentProcessingLastAttemptedAt,
    DateTime? paymentProcessingActionRequiredAt,
    String? paymentProcessingErrorCode,
    String? paymentProcessingErrorMessage,
    bool? paymentProcessingRequiresRefundReview,
    String? quoteId,
    String? quoteNumber,
    String? customerNotes,
    String? internalNotes,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<OnlineOrderItem>? items,
    StorefrontIdentitySnapshot? storefrontIdentity,
  }) {
    return OnlineOrder(
      id: id ?? this.id,
      tenantId: tenantId ?? this.tenantId,
      orderNumber: orderNumber ?? this.orderNumber,
      customerId: customerId ?? this.customerId,
      customerEmail: customerEmail ?? this.customerEmail,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerAddress: customerAddress ?? this.customerAddress,
      deliveryType: deliveryType ?? this.deliveryType,
      shippingAddressLine1: shippingAddressLine1 ?? this.shippingAddressLine1,
      shippingAddressLine2: shippingAddressLine2 ?? this.shippingAddressLine2,
      shippingCity: shippingCity ?? this.shippingCity,
      shippingState: shippingState ?? this.shippingState,
      shippingPostalCode: shippingPostalCode ?? this.shippingPostalCode,
      shippingCountry: shippingCountry ?? this.shippingCountry,
      shippingCarrier: shippingCarrier ?? this.shippingCarrier,
      trackingUrl: trackingUrl ?? this.trackingUrl,
      subtotal: subtotal ?? this.subtotal,
      taxAmount: taxAmount ?? this.taxAmount,
      shippingCost: shippingCost ?? this.shippingCost,
      discountAmount: discountAmount ?? this.discountAmount,
      total: total ?? this.total,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      version: version ?? this.version,
      isTest: isTest ?? this.isTest,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      transferNotice: transferNotice ?? this.transferNotice,
      paymentReference: paymentReference ?? this.paymentReference,
      paidAt: paidAt ?? this.paidAt,
      trackingNumber: trackingNumber ?? this.trackingNumber,
      shippedAt: shippedAt ?? this.shippedAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      readyForPickupAt: readyForPickupAt ?? this.readyForPickupAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      cancelledReason: cancelledReason ?? this.cancelledReason,
      refundAmount: refundAmount ?? this.refundAmount,
      refundedAt: refundedAt ?? this.refundedAt,
      salesInvoiceId: salesInvoiceId ?? this.salesInvoiceId,
      paymentProcessingEventId:
          paymentProcessingEventId ?? this.paymentProcessingEventId,
      paymentProviderStatus:
          paymentProviderStatus ?? this.paymentProviderStatus,
      paymentValidationOutcome:
          paymentValidationOutcome ?? this.paymentValidationOutcome,
      paymentProcessingState:
          paymentProcessingState ?? this.paymentProcessingState,
      paymentProcessingAttemptCount:
          paymentProcessingAttemptCount ?? this.paymentProcessingAttemptCount,
      paymentProcessingLastAttemptedAt:
          paymentProcessingLastAttemptedAt ??
          this.paymentProcessingLastAttemptedAt,
      paymentProcessingActionRequiredAt:
          paymentProcessingActionRequiredAt ??
          this.paymentProcessingActionRequiredAt,
      paymentProcessingErrorCode:
          paymentProcessingErrorCode ?? this.paymentProcessingErrorCode,
      paymentProcessingErrorMessage:
          paymentProcessingErrorMessage ?? this.paymentProcessingErrorMessage,
      paymentProcessingRequiresRefundReview:
          paymentProcessingRequiresRefundReview ??
          this.paymentProcessingRequiresRefundReview,
      quoteId: quoteId ?? this.quoteId,
      quoteNumber: quoteNumber ?? this.quoteNumber,
      customerNotes: customerNotes ?? this.customerNotes,
      internalNotes: internalNotes ?? this.internalNotes,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      items: items ?? this.items,
      storefrontIdentity: storefrontIdentity ?? this.storefrontIdentity,
    );
  }

  String get statusDisplayName => onlineOrderStatusLabel(
    status,
    awaitsStock: transferNotice?.awaitsStock ?? false,
  );

  String get paymentStatusDisplayName =>
      onlineOrderPaymentStatusLabel(paymentStatus);

  /// Operational cancellation is terminal and always takes precedence over a
  /// stale or still-pending payment projection in customer-facing surfaces.
  bool get isCancelled => status.trim().toLowerCase() == 'cancelled';

  /// True only when the order contains durable evidence that money was
  /// recorded. This does not make a cancelled order active again.
  bool get hasRecordedPayment =>
      paymentStatus.trim().toLowerCase() == 'paid' || paidAt != null;

  String get deliveryDisplayName =>
      onlineOrderDeliveryDisplayName(deliveryType);

  /// Mercado Pago approved and validated this order's amount. The order's
  /// own `paymentStatus` turns `paid` only when the ERP sale is applied, so a
  /// paid order still waiting for its sale read «Pendiente» (WEB-26-00021,
  /// 2026-10-13).
  bool get hasProviderConfirmedPayment =>
      paymentProviderStatus == 'approved' &&
      (paymentValidationOutcome == 'payment_validated' ||
          paymentValidationOutcome == 'applied');

  /// The payment as the shop sees it: paid once the provider confirmed the
  /// money, even while the ERP sale is still to be created.
  String get operationalPaymentStatus =>
      paymentStatus == 'pending' && hasProviderConfirmedPayment
      ? 'paid'
      : paymentStatus;

  /// An order accepted from a quote with lines that come from the supplier
  /// and have not arrived yet (20261103010000): the payment is kept, the
  /// stock lines stay reserved and the sale is issued when the rest arrives.
  bool get isWaitingOnOrder =>
      !isCancelled && items.any((item) => item.isWaitingOnOrder);

  /// Mercado Pago validated the money of an order that waits for its
  /// on-order lines: the ERP sale comes when they arrive, so it is a wait,
  /// not an incident to fix.
  bool get isPaymentAwaitingOnOrderStock =>
      paymentProcessingState == 'action_required' &&
      paymentProcessingErrorCode == 'awaiting_on_order_stock';

  bool get hasPaymentProcessingAttention =>
      (paymentProcessingState == 'action_required' &&
          !isPaymentAwaitingOnOrderStock) ||
      (paymentProcessingState == 'pending' &&
          paymentProviderStatus == 'approved' &&
          paymentValidationOutcome == 'payment_validated');

  bool get canRetryPaymentProcessing =>
      paymentProcessingEventId != null &&
      paymentProviderStatus == 'approved' &&
      paymentValidationOutcome == 'payment_validated' &&
      paymentProcessingState != 'processed' &&
      !isPaymentAwaitingOnOrderStock &&
      !paymentProcessingRequiresRefundReview;

  String get shippingAddressDisplay {
    final parts =
        [
              shippingAddressLine1,
              shippingAddressLine2,
              shippingCity,
              shippingState,
              shippingCountry,
            ]
            .map((part) => part?.trim())
            .where((part) => part != null && part.isNotEmpty)
            .cast<String>()
            .toList();

    if (parts.isEmpty) {
      return customerAddress?.trim().isNotEmpty == true
          ? customerAddress!.trim()
          : 'Sin dirección registrada';
    }

    return parts.toSet().join(', ');
  }
}

class OnlineOrderItem {
  final String id;
  final String orderId;
  final String? productId;
  final String productName;
  final String? productSku;
  final int quantity;
  final double unitPrice;
  final double subtotal;
  final double? taxRate;
  final DateTime createdAt;
  final bool productContextLoaded;
  final bool productExists;
  final String? liveProductName;
  final String? liveProductSku;
  final String? productCategoryName;
  final int? productStockQuantity;
  final bool? productIsActive;
  final bool? productIsPublished;
  final bool? productTracksStock;
  final String? productType;
  final String? productPurchaseTreatment;

  /// The product's photo as the shop shows it (the optimized copy first), so
  /// the order reads as the thing to pick up, not only its name.
  final String? productImageUrl;

  /// `stock` or `on_order` (a quote line the supplier sends), when it reached
  /// the shop, and the lead time the offer promised (20261103010000).
  final String fulfillment;
  final DateTime? arrivedAt;
  final int? leadDaysMin;
  final int? leadDaysMax;

  bool get isOnOrder => fulfillment == 'on_order';
  bool get isWaitingOnOrder => isOnOrder && arrivedAt == null;

  OnlineOrderItem({
    required this.id,
    required this.orderId,
    this.productId,
    required this.productName,
    this.productSku,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
    this.taxRate,
    required this.createdAt,
    this.productContextLoaded = false,
    this.productExists = false,
    this.liveProductName,
    this.liveProductSku,
    this.productCategoryName,
    this.productStockQuantity,
    this.productIsActive,
    this.productIsPublished,
    this.productTracksStock,
    this.productType,
    this.productPurchaseTreatment,
    this.productImageUrl,
    this.fulfillment = 'stock',
    this.arrivedAt,
    this.leadDaysMin,
    this.leadDaysMax,
  });

  factory OnlineOrderItem.fromJson(Map<String, dynamic> json) {
    final productRaw = json.containsKey('product')
        ? json['product']
        : json.containsKey('products')
        ? json['products']
        : null;
    final productContextLoaded =
        json.containsKey('product') || json.containsKey('products');
    final product = productRaw is Map
        ? Map<String, dynamic>.from(productRaw)
        : <String, dynamic>{};

    return OnlineOrderItem(
      id: json['id']?.toString() ?? '',
      orderId: json['order_id']?.toString() ?? '',
      productId: json['product_id'] as String?,
      productName: json['product_name']?.toString() ?? 'Producto',
      productSku: json['product_sku'] as String?,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0.0,
      taxRate: (json['tax_rate'] as num?)?.toDouble(),
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
      productContextLoaded: productContextLoaded,
      productExists: product.isNotEmpty,
      liveProductName: product['name']?.toString(),
      liveProductSku: product['sku']?.toString(),
      productCategoryName: product['category_name']?.toString(),
      productStockQuantity:
          (product['stock_quantity'] is num
                  ? product['stock_quantity'] as num
                  : product['inventory_qty'] is num
                  ? product['inventory_qty'] as num
                  : null)
              ?.toInt(),
      productIsActive: product['is_active'] as bool?,
      productIsPublished: product['is_published'] as bool?,
      productTracksStock: product['track_stock'] as bool?,
      productType: product['product_type']?.toString(),
      productPurchaseTreatment: product['purchase_treatment']?.toString(),
      productImageUrl: _productImageUrl(product),
      fulfillment: json['fulfillment']?.toString() ?? 'stock',
      arrivedAt: json['arrived_at'] == null
          ? null
          : DateTime.tryParse(json['arrived_at'].toString()),
      leadDaysMin: (json['lead_days_min'] as num?)?.toInt(),
      leadDaysMax: (json['lead_days_max'] as num?)?.toInt(),
    );
  }

  static String? _productImageUrl(Map<String, dynamic> product) {
    for (final key in const ['image_url_optimized', 'image_url']) {
      final value = product[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'order_id': orderId,
      'product_id': productId,
      'product_name': productName,
      'product_sku': productSku,
      'quantity': quantity,
      'unit_price': unitPrice,
      'subtotal': subtotal,
      'tax_rate': taxRate,
      'created_at': createdAt.toIso8601String(),
      'fulfillment': fulfillment,
      'arrived_at': arrivedAt?.toIso8601String(),
      'lead_days_min': leadDaysMin,
      'lead_days_max': leadDaysMax,
    };
  }

  OnlineOrderItem copyWith({
    String? id,
    String? orderId,
    String? productId,
    String? productName,
    String? productSku,
    int? quantity,
    double? unitPrice,
    double? subtotal,
    double? taxRate,
    DateTime? createdAt,
    bool? productContextLoaded,
    bool? productExists,
    String? liveProductName,
    String? liveProductSku,
    String? productCategoryName,
    int? productStockQuantity,
    bool? productIsActive,
    bool? productIsPublished,
    bool? productTracksStock,
    String? productType,
    String? productPurchaseTreatment,
    String? productImageUrl,
  }) {
    return OnlineOrderItem(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      productSku: productSku ?? this.productSku,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      subtotal: subtotal ?? this.subtotal,
      taxRate: taxRate ?? this.taxRate,
      createdAt: createdAt ?? this.createdAt,
      productContextLoaded: productContextLoaded ?? this.productContextLoaded,
      productExists: productExists ?? this.productExists,
      liveProductName: liveProductName ?? this.liveProductName,
      liveProductSku: liveProductSku ?? this.liveProductSku,
      productCategoryName: productCategoryName ?? this.productCategoryName,
      productStockQuantity: productStockQuantity ?? this.productStockQuantity,
      productIsActive: productIsActive ?? this.productIsActive,
      productIsPublished: productIsPublished ?? this.productIsPublished,
      productTracksStock: productTracksStock ?? this.productTracksStock,
      productType: productType ?? this.productType,
      productPurchaseTreatment:
          productPurchaseTreatment ?? this.productPurchaseTreatment,
      productImageUrl: productImageUrl ?? this.productImageUrl,
      fulfillment: fulfillment,
      arrivedAt: arrivedAt,
      leadDaysMin: leadDaysMin,
      leadDaysMax: leadDaysMax,
    );
  }
}
