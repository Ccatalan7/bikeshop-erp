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
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/services/quick_sale_charges.dart';
import 'package:vinabike_erp/shared/widgets/quick_sale_panel.dart';

import '../support/frame_capture.dart';
import '../support/memory_document_drafts.dart';
import '../support/real_fonts.dart';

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
  /// Lo que se demora cada búsqueda.
  static final slow = <String, Completer<void>>{};

  @override
  Future<List<Product>> searchProducts(String query,
      {int limit = 50, ProductType? productType}) async {
    await slow[query]?.future;
    return [
      if (query == 'piola') _tube.copyWith(id: 'p-2', name: 'Piola') else _tube
    ];
  }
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

  setUpAll(() async {
    // Con la letra de prueba todo mide de más y no se sabe si cabe.
    await loadRealFonts();
    await prepareFrameCapture();
  });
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

  Future<void> open(
    WidgetTester tester,
    String person, {
    double width = 420,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    FormDrafts.currentUserId = () => person;
    tester.view.physicalSize = Size(width, 900);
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
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: const Scaffold(body: QuickSalePanel()),
        ),
      ),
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

  testWidgets('Una búsqueda que llega tarde no pisa la de ahora',
      (tester) async {
    final late = _Shelf.slow['cam'] = Completer();
    addTearDown(_Shelf.slow.clear);
    await open(tester, 'ana');
    await tester.enterText(find.byType(TextField).first, 'cam');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, 'piola');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Piola'), findsOneWidget);
    late.complete();
    await tester.pump();
    expect(find.text('Piola'), findsOneWidget);
    expect(find.text('Cámara 29'), findsNothing);
    // Borrado lo escrito, tampoco vuelve a abrir la lista.
    final later = _Shelf.slow['cam'] = Completer();
    await tester.enterText(find.byType(TextField).first, 'cam');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();
    later.complete();
    await tester.pump();
    expect(find.text('Cámara 29'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await close(tester);
  });

  testWidgets('En efectivo ofrece los billetes de más, cada monto una vez',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await goToPayment(tester);
    await tester.tap(find.text('Efectivo'));
    await tester.pump();
    expect(find.text('Exacto'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, r'$5.000'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, r'$10.000'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, r'$20.000'), findsOneWidget);
    await close(tester);
  });

  final pill = find.byKey(const ValueKey('quick-sale-brought-back'));

  testWidgets('La que vuelve dice que no es de ahora, y se vacía de un toque',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    expect(pill, findsNothing, reason: 'ésta es de ahora');
    await close(tester);

    await open(tester, 'ana');
    expect(pill, findsOneWidget);
    expect(find.textContaining('Venta de hace'), findsOneWidget);
    await captureFrame('venta-rapida-vuelve');
    // También en el pago: ahí se decide cuánto se cobra.
    await goToPayment(tester);
    expect(pill, findsOneWidget);
    await captureFrame('venta-rapida-vuelve-pago');
    await tester.tap(find.text('Vaciar'));
    await tester.pump();
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    expect(pill, findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(equipo.saved, isEmpty);

    // La siguiente ya es otra.
    await add(tester);
    expect(find.text('Cámara 29'), findsOneWidget);
    expect(pill, findsNothing);
    await close(tester);
  });

  testWidgets('El aviso cabe angosto, con letra grande y en oscuro',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await close(tester);
    await open(tester, 'ana',
        width: 360, textScale: 1.3, brightness: Brightness.dark);
    expect(pill, findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureFrame('venta-rapida-vuelve-angosto');
    await tester.tap(find.byTooltip('Cerrar aviso'));
    await tester.pump();
    expect(pill, findsNothing);
    expect(find.text('Cámara 29'), findsOneWidget,
        reason: 'sólo se fue el aviso');
    await close(tester);
  });

  testWidgets('Si se sacó todo lo que volvió, la que sigue es de ahora',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await close(tester);
    await open(tester, 'ana');
    expect(pill, findsOneWidget);
    await tester.tap(find.byIcon(Icons.remove).first);
    await tester.pump();
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    await add(tester);
    expect(pill, findsNothing);
    await close(tester);
  });

  testWidgets('Reabrir a mitad de un cobro espera en qué quedó',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await goToPayment(tester);
    sales.hold = Completer<void>();
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    await close(tester);

    await open(tester, 'ana');
    expect(find.text('Confirmar Pago'), findsNothing,
        reason: 'todavía no se sabe');
    sales.hold!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Confirmar Pago'), findsNothing, reason: 'se cobró');
    expect(find.text('Busca y agrega productos'), findsOneWidget);
    expect(sales.keys, hasLength(1));
    await close(tester);
  });

  testWidgets('Si ese cobro no salió, la venta vuelve y es la misma',
      (tester) async {
    await open(tester, 'ana');
    await add(tester);
    await goToPayment(tester);
    sales
      ..hold = Completer<void>()
      ..fail = StateError('sin señal');
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    await close(tester);

    await open(tester, 'ana');
    expect(find.text('Confirmar Pago'), findsNothing);
    sales.hold!.complete();
    await tester.pump();
    await tester.pump();
    expect(pill, findsOneWidget);
    sales.fail = null;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Confirmar Pago'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(sales.keys, hasLength(2));
    expect(sales.keys.toSet(), hasLength(1));
    await close(tester);
  });

  testWidgets('Volver al carro sin cambiar nada es el mismo cobro',
      (tester) async {
    Future<void> confirm() async {
      await goToPayment(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Confirmar Pago'));
      await tester.pump();
      // Hasta que se va el aviso de abajo, que tapa el botón.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(seconds: 1));
    }

    // Llegó, pero la respuesta no volvió: aquí se ve como que no se pudo.
    sales.fail = StateError('sin señal');
    await open(tester, 'ana');
    await add(tester);
    await confirm();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await confirm();
    expect(sales.keys, hasLength(2));
    expect(sales.keys.toSet(), hasLength(1));

    // Con otra cosa ya es otra venta.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    await confirm();
    expect(sales.keys.toSet(), hasLength(2));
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
    expect(QuickSaleCharges.any, isTrue);
    await close(tester);
    expect(QuickSaleCharges.any, isTrue);
    sales.hold!.complete();
    await tester.pump();
    await tester.pump();
    expect(QuickSaleCharges.any, isFalse);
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
