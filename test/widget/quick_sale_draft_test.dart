import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart' as pm;
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/services/form_drafts/document_draft_store.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/widgets/quick_sale_panel.dart';

import '../support/memory_document_drafts.dart';

final _tube = Product(
  id: 'p-1',
  name: 'Cámara 29',
  sku: 'CAM-29',
  price: 5000,
  cost: 1800,
  stockQuantity: 8,
  category: ProductCategory.parts,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _Shelf extends Fake with ChangeNotifier implements InventoryService {
  @override
  Future<List<Product>> searchProducts(String query,
          {int limit = 50, ProductType? productType}) async =>
      [_tube];
}

class _Methods extends Fake
    with ChangeNotifier
    implements PaymentMethodService {
  List<pm.PaymentMethod> known = [];

  static pm.PaymentMethod method(String id, String code, String name) =>
      pm.PaymentMethod(
          id: id, tenantId: 't', code: code, name: name, accountId: 'a');

  @override
  List<pm.PaymentMethod> get paymentMethods => known;
  @override
  List<pm.PaymentMethod> get incomingPaymentMethods => known;

  @override
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async {
    if (known.isNotEmpty) return;
    // Los métodos llegan después de la venta que volvió.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    known = [
      method('efectivo', 'cash', 'Efectivo'),
      method('transferencia', 'transfer', 'Transferencia'),
    ];
    notifyListeners();
  }
}

class _Sales extends Fake with ChangeNotifier implements SalesService {
  final keys = <String>[];
  final methods = <String>[];
  Completer<void>? hold;
  Object? fail;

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
  }) async {
    keys.add(checkoutKey);
    methods.add(payments.single.paymentMethodId);
    await hold?.future;
    if (fail case final error?) throw error;
    return Invoice(
        id: 'f-1', tenantId: 't', invoiceNumber: 'FV-1', date: saleDate);
  }
}

void main() {
  late MemoryDocumentDrafts equipo;
  late _Sales sales;
  late DocumentDraftStore before;

  setUp(() {
    before = DocumentDrafts.store;
    equipo = MemoryDocumentDrafts();
    DocumentDrafts.store = equipo;
    sales = _Sales();
    UnsavedWork.reset();
  });
  tearDown(() {
    DocumentDrafts.store = before;
    FormDrafts.currentUserId = () => null;
  });

  Future<void> open(WidgetTester tester, String person) async {
    FormDrafts.currentUserId = () => person;
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider<InventoryService>.value(value: _Shelf()),
        ChangeNotifierProvider<PaymentMethodService>.value(value: _Methods()),
        ChangeNotifierProvider<SalesService>.value(value: sales),
        ChangeNotifierProvider<TenantService>.value(
          value: TenantService.testing(
            currentUserId: () => person,
            profileLookup: (_) async => [
              {'tenant_id': 't'}
            ],
          ),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: QuickSalePanel())),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  Future<void> add(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, 'cámara');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.tap(find.text('Cámara 29').first);
    await tester.pump();
  }

  Future<void> goToPayment(WidgetTester tester) async {
    await tester.tap(find.textContaining('Cobrar').last);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('La venta a medias es de quien la arma, y le vuelve igual',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    expect(UnsavedWork.any, isTrue);
    expect(UnsavedWork.namesLost, isEmpty, reason: 'le vuelve sola');
    expect(UnsavedWork.kept, 1);
    await close(tester);

    await open(tester, 'beto');
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    expect(UnsavedWork.any, isFalse);
    await close(tester);

    await open(tester, 'ana');
    expect(find.text('Cámara 29'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Vuelve en el pago, con lo elegido, y se cobra una sola vez',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await goToPayment(tester);
    await tester.tap(find.text('Transferencia'));
    await tester.pump();
    // No se supo si llegó: la venta sigue siendo la misma.
    sales.fail = StateError('sin señal');
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await close(tester);

    sales.fail = null;
    await open(tester, 'ana');
    expect(find.text('Confirmar Pago'), findsOneWidget);
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(sales.keys, hasLength(2));
    expect(sales.keys.toSet(), hasLength(1));
    expect(sales.methods, ['transferencia', 'transferencia']);
    expect(equipo.saved, isEmpty, reason: 'ya se cobró');
    await close(tester);

    await open(tester, 'ana');
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Mientras cobra se sabe, aunque el panel se cierre',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await goToPayment(tester);
    sales.hold = Completer<void>();
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    expect(QuickSalePanel.isCharging, isTrue);
    await close(tester);
    expect(QuickSalePanel.isCharging, isTrue);
    sales.hold!.complete();
    await tester.pump();
    await tester.pump();
    expect(QuickSalePanel.isCharging, isFalse);
    expect(equipo.saved, isEmpty, reason: 'se cobró: no vuelve');
  });

  testWidgets('Una venta de ayer no vuelve', (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await close(tester);
    final left = equipo.of('ana', 'venta:rapida')!;
    await equipo.write(DocumentDraft(
      key: left.key,
      userId: left.userId,
      savedAt: DateTime.now().subtract(const Duration(hours: 13)),
      data: left.data,
    ));
    await open(tester, 'ana');
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Un borrador que no se entiende no rompe la venta rápida',
      (tester) async {
    await equipo.write(DocumentDraft(
      key: 'venta:rapida',
      userId: 'ana',
      savedAt: DateTime.now(),
      data: const {'lines': 'otra cosa'},
    ));
    await open(tester, 'ana');
    expect(tester.takeException(), isNull);
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    await close(tester);
  });
}
