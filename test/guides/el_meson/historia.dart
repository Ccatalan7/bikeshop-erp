// «El mesón»: vender algo sin que haya un trabajo, y contar la caja al cerrar.
// El cliente, los productos y los montos son inventados.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/services/barcode_scanner_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../../support/guide_screens.dart';

const folder = 'el-meson';
const guide = GuideScreens(folder);

ThemeData get lightTheme => AppTheme.resolve(
    preset: AppearancePresets.vinabike, brightness: Brightness.light);

void sizeTo(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Product _tube(String id, String name, double price, int stock) => Product(
      id: id,
      name: name,
      sku: 'CAM-$id',
      price: price,
      cost: price / 2.4,
      stockQuantity: stock,
      category: ProductCategory.parts,
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );

/// La bodega: contesta lo mismo a cualquier búsqueda.
class Shelf extends ChangeNotifier implements InventoryService {
  @override
  Future<List<Product>> searchProducts(String query,
          {int limit = 200, ProductType? productType}) async =>
      [
        _tube('2901', 'Cámara 29 x 1.95/2.40, válvula de auto', 6000, 4),
        _tube('2902', 'Cámara 29 x 1.95/2.40, válvula francesa', 6500, 2),
        _tube('2903', 'Cámara 29 reforzada, válvula de auto', 9000, 0),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Methods extends ChangeNotifier implements PaymentMethodService {
  @override
  final List<PaymentMethod> paymentMethods = [
    _method('cash', 'Efectivo'),
    _method('transfer', 'Transferencia'),
    _method('card_debit', 'Tarjeta de débito', card: true),
    _method('card_credit', 'Tarjeta de crédito', card: true),
  ];

  @override
  List<PaymentMethod> get incomingPaymentMethods => paymentMethods;

  @override
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PaymentMethod _method(String code, String name, {bool card = false}) =>
    PaymentMethod(
      id: code,
      tenantId: 't',
      code: code,
      name: name,
      accountId: 'a',
      requiresReference: false,
      defaultTaxTreatment: card ? TaxTreatment.taxIncluded : TaxTreatment.noTax,
      paymentInstrument:
          card ? PaymentCardInstrument.debit : PaymentCardInstrument.unknown,
    );

class Sales extends ChangeNotifier implements SalesService {
  @override
  Future<Invoice> createAtomicCheckout({
    required String source,
    required String checkoutKey,
    required DateTime saleDate,
    required TaxTreatment taxTreatment,
    required List<InvoiceItem> items,
    required List<SalesCheckoutPayment> payments,
    String? customerId,
    String? customerName,
    String? customerRut,
    String? reference,
  }) async =>
      Invoice(
        id: 'venta',
        tenantId: 't',
        invoiceNumber: 'FV-00942',
        customerName: customerName,
        date: saleDate,
        status: InvoiceStatus.paid,
        total: items.fold(0, (sum, item) => sum + item.lineTotal),
        items: items,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Shop extends ChangeNotifier implements TenantService {
  @override
  Future<String?> getTenantId() async => 't';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Scanner extends ChangeNotifier implements BarcodeScannerService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
