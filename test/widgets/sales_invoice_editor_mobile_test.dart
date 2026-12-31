import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/sales/widgets/sales_invoice_editor.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          headers: const {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
  });

  testWidgets(
    'compact invoice keeps the mobile composition and protects inline back',
    (tester) async {
      tester.view.physicalSize = const Size(384, 824);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final semanticsHandle = tester.ensureSemantics();

      final database = DatabaseService();
      final accounting = AccountingService(database);
      final sales = SalesService(database, accounting, TenantService());
      final customers = _InvoiceEditorCustomerService(database);
      final inventory = _InvoiceEditorInventoryService();
      final bikeshop = BikeshopService(database);
      addTearDown(sales.dispose);
      addTearDown(customers.dispose);
      addTearDown(inventory.dispose);
      addTearDown(bikeshop.dispose);
      addTearDown(accounting.dispose);
      addTearDown(database.dispose);

      var closeRequests = 0;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DatabaseService>.value(value: database),
            ChangeNotifierProvider<SalesService>.value(value: sales),
            ChangeNotifierProvider<CustomerService>.value(value: customers),
            ChangeNotifierProvider<InventoryService>.value(value: inventory),
            ChangeNotifierProvider<BikeshopService>.value(value: bikeshop),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SalesInvoiceEditor(
                isCompact: true,
                allowFullScreenExpansion: false,
                onCloseRequested: () => closeRequests++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const ValueKey('invoice-editor-inline-back')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('invoice-editor-mobile-lines')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('invoice-editor-issue-date')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('invoice-editor-due-date')),
        findsOneWidget,
      );
      expect(find.byTooltip('Buscar cliente'), findsOneWidget);
      final backButton =
          find.byKey(const ValueKey('invoice-editor-inline-back'));
      final saveButton = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Guardar factura',
      );
      expect(saveButton, findsOneWidget);
      expect(
        tester.widget<IconButton>(backButton).tooltip,
        'Volver a trabajos',
      );
      expect(
        tester.widget<IconButton>(saveButton).tooltip,
        'Guardar factura',
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Emisión: ')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Vencimiento: ')),
        findsOneWidget,
      );
      _expectMinimumTouchTarget(tester, backButton);
      _expectMinimumTouchTarget(tester, saveButton);
      _expectMinimumTouchTarget(
        tester,
        find.byKey(const ValueKey('invoice-editor-issue-date')),
      );
      _expectMinimumTouchTarget(
        tester,
        find.byKey(const ValueKey('invoice-editor-due-date')),
      );
      expect(tester.takeException(), isNull);

      final referenceField = find.widgetWithText(
        TextFormField,
        'Referencia / Observaciones',
      );
      await tester.ensureVisible(referenceField);
      await tester.enterText(referenceField, 'Revisión móvil');
      await tester.pump();

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.ensureVisible(referenceField);
      await tester.pumpAndSettle();

      expect(referenceField.hitTestable(), findsOneWidget);
      expect(saveButton.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();

      final inlineBack = tester.widget<IconButton>(
        backButton,
      );
      inlineBack.onPressed!.call();
      inlineBack.onPressed!.call();
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar cambios?'), findsOneWidget);
      expect(closeRequests, 0);

      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsNothing);
      expect(closeRequests, 0);

      await tester.tap(backButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar cambios'));
      await tester.pumpAndSettle();

      expect(closeRequests, 1);
      expect(tester.takeException(), isNull);
      semanticsHandle.dispose();
    },
  );

  testWidgets(
      'el cliente de una factura anterior no puede reemplazar la abierta',
      (tester) async {
    final db = DatabaseService();
    final accounting = AccountingService(db);
    final first = _invoiceWithBalance();
    final next = first.copyWith(
        id: 'segunda',
        invoiceNumber: 'FV-SEGUNDA',
        customerId: 'segunda-ficha');
    final sales = _InvoiceEditorSalesService(db, accounting, first);
    final customers = _InvoiceEditorCustomerService(db);
    final pending = customers.delayed = Completer<Customer?>();
    final inventory = _InvoiceEditorInventoryService();
    final bikeshop = BikeshopService(db);
    addTearDown(sales.dispose);
    addTearDown(customers.dispose);
    addTearDown(inventory.dispose);
    addTearDown(bikeshop.dispose);
    addTearDown(accounting.dispose);
    addTearDown(db.dispose);

    Widget panel() => _loadedInvoiceHarness(
          database: db,
          sales: sales,
          customers: customers,
          inventory: inventory,
          bikeshop: bikeshop,
          invoice: sales.invoice,
          onRegisterPaymentRequested: (_) async {},
        );
    await tester.pumpWidget(panel());
    await tester.pump();
    expect(customers.asked, [first.customerId]);
    sales.invoice = next;
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    expect(customers.asked, [first.customerId, next.customerId]);
    pending.complete(_customer);
    await tester.pumpAndSettle();
    expect(find.textContaining('FV-SEGUNDA'), findsWidgets);
    expect(find.textContaining(first.invoiceNumber), findsNothing);
  });

  testWidgets(
    'loaded compact invoice exposes one semantic payment action at every boundary',
    (tester) async {
      tester.view.physicalSize = const Size(384, 824);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();

      final database = DatabaseService();
      final accounting = AccountingService(database);
      final invoice = _invoiceWithBalance();
      final sales = _InvoiceEditorSalesService(
        database,
        accounting,
        invoice,
      );
      final customers = _InvoiceEditorCustomerService(database);
      final inventory = _InvoiceEditorInventoryService();
      final bikeshop = BikeshopService(database);
      addTearDown(sales.dispose);
      addTearDown(customers.dispose);
      addTearDown(inventory.dispose);
      addTearDown(bikeshop.dispose);
      addTearDown(accounting.dispose);
      addTearDown(database.dispose);

      final requestCompleter = Completer<void>();
      var paymentRequests = 0;
      await tester.pumpWidget(
        _loadedInvoiceHarness(
          database: database,
          sales: sales,
          customers: customers,
          inventory: inventory,
          bikeshop: bikeshop,
          invoice: invoice,
          onRegisterPaymentRequested: (requestedInvoice) {
            expect(requestedInvoice.id, invoice.id);
            paymentRequests++;
            return requestCompleter.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      const paymentKey = ValueKey('invoice-editor-register-payment');
      final paymentAction = find.byKey(paymentKey);
      for (final width in <double>[384, 599, 600, 899, 900, 1440]) {
        tester.view.physicalSize = Size(width, width == 1440 ? 900 : 824);
        await tester.pump();

        expect(paymentAction, findsOneWidget, reason: 'viewport $width');
        expect(
          find.bySemanticsLabel('Registrar abono'),
          findsOneWidget,
          reason: 'viewport $width',
        );
        _expectMinimumTouchTarget(tester, paymentAction);
        expect(tester.takeException(), isNull, reason: 'viewport $width');
      }

      final enabledAction = tester.widget<FilledButton>(paymentAction);
      enabledAction.onPressed!.call();
      enabledAction.onPressed!.call();
      await tester.pump();

      expect(paymentRequests, 1);
      expect(tester.widget<FilledButton>(paymentAction).onPressed, isNull);

      requestCompleter.complete();
      await tester.pumpAndSettle();

      expect(paymentRequests, 1);
      expect(tester.widget<FilledButton>(paymentAction).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      semanticsHandle.dispose();
    },
  );

  // La firma dice la hora si es de hoy y «ayer 16:42» o «lun 16:42» si no. Con la
  // hora del reloj, esto fallaba sólo en la media hora después de la medianoche del
  // taller (2026-12-31): se prueban los tres largos a cualquier hora.
  for (final (:day, :ago) in [
    (day: 'hoy', ago: Duration.zero),
    (day: 'ayer', ago: const Duration(days: 1)),
    (day: 'hace tres días', ago: const Duration(days: 3)),
  ]) {
    testWidgets('dice quién la confirmó y quién registró cada pago ($day)',
        (tester) async {
      tester.view.physicalSize = const Size(384, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final invoice = _invoiceWithBalance().copyWith(paidAmount: 40000);
      final now = DateTime.now().subtract(ago);
      final history = FakeChangeHistoryService(changes: {
        invoice.id!: changesFrom([
          changeMap('payment', now.subtract(const Duration(minutes: 3)),
              what: 'registered',
              amount: 20000,
              label: 'Mercado Pago',
              actor: {'kind': 'customer', 'source': 'web'}),
          changeMap('payment', now.subtract(const Duration(minutes: 9)),
              what: 'registered',
              amount: 20000,
              label: 'Efectivo',
              actor: personActor('Vera Ejemplo')),
          changeMap('status', now.subtract(const Duration(minutes: 30)),
              before: 'draft',
              after: 'confirmed',
              actor: personActor('Beto Ejemplo')),
        ]),
      });
      FakeChangeHistoryService.use(history, addTearDown);
      final database = DatabaseService();
      final accounting = AccountingService(database);
      final sales = _InvoiceEditorSalesService(database, accounting, invoice);
      final customers = _InvoiceEditorCustomerService(database);
      final inventory = _InvoiceEditorInventoryService();
      final bikeshop = BikeshopService(database);
      addTearDown(sales.dispose);
      addTearDown(customers.dispose);
      addTearDown(inventory.dispose);
      addTearDown(bikeshop.dispose);
      addTearDown(accounting.dispose);
      addTearDown(database.dispose);
      await tester.pumpWidget(_loadedInvoiceHarness(
        database: database,
        sales: sales,
        customers: customers,
        inventory: inventory,
        bikeshop: bikeshop,
        invoice: invoice,
        onRegisterPaymentRequested: (_) async {},
      ));
      await tester.pumpAndSettle();

      Finder mark(String slot) => find.byWidgetPredicate(
          (widget) => widget is ChangeMark && widget.slot == slot);
      expect(
        find.descendant(of: mark('status'), matching: find.text('B')),
        findsOneWidget,
      );
      // Una firma al lado del total le daría los dos pagos a quien hizo uno.
      await tester.ensureVisible(find.text('2 pagos'));
      await tester.tap(find.text('2 pagos'));
      await tester.pumpAndSettle();
      expect(find.text('Cliente'), findsWidgets);
      expect(find.text(r'Mercado Pago · $20.000'), findsOneWidget);
      expect(find.text(r'Pago · Efectivo · $20.000'), findsOneWidget,
          reason: 'el pago anterior, con su firma');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'compact payment action stays hidden for an ineligible invoice',
    (tester) async {
      tester.view.physicalSize = const Size(384, 824);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final database = DatabaseService();
      final accounting = AccountingService(database);
      final invoice =
          _invoiceWithBalance().copyWith(status: InvoiceStatus.cancelled);
      final sales = _InvoiceEditorSalesService(
        database,
        accounting,
        invoice,
      );
      final customers = _InvoiceEditorCustomerService(database);
      final inventory = _InvoiceEditorInventoryService();
      final bikeshop = BikeshopService(database);
      addTearDown(sales.dispose);
      addTearDown(customers.dispose);
      addTearDown(inventory.dispose);
      addTearDown(bikeshop.dispose);
      addTearDown(accounting.dispose);
      addTearDown(database.dispose);

      await tester.pumpWidget(
        _loadedInvoiceHarness(
          database: database,
          sales: sales,
          customers: customers,
          inventory: inventory,
          bikeshop: bikeshop,
          invoice: invoice,
          onRegisterPaymentRequested: (_) async {},
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('invoice-editor-register-payment')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _loadedInvoiceHarness({
  Key? editorKey,
  required DatabaseService database,
  required SalesService sales,
  required CustomerService customers,
  required InventoryService inventory,
  required BikeshopService bikeshop,
  required Invoice invoice,
  required Future<void> Function(Invoice invoice) onRegisterPaymentRequested,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<DatabaseService>.value(value: database),
      ChangeNotifierProvider<SalesService>.value(value: sales),
      ChangeNotifierProvider<CustomerService>.value(value: customers),
      ChangeNotifierProvider<InventoryService>.value(value: inventory),
      ChangeNotifierProvider<BikeshopService>.value(value: bikeshop),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.3),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SalesInvoiceEditor(
          key: editorKey,
          invoiceId: invoice.id,
          isCompact: true,
          allowFullScreenExpansion: false,
          onCloseRequested: () {},
          onRegisterPaymentRequested: onRegisterPaymentRequested,
        ),
      ),
    ),
  );
}

void _expectMinimumTouchTarget(
  WidgetTester tester,
  Finder finder,
) {
  final size = tester.getSize(finder);
  expect(size.width, greaterThanOrEqualTo(48));
  expect(size.height, greaterThanOrEqualTo(48));
}

class _InvoiceEditorCustomerService extends CustomerService {
  _InvoiceEditorCustomerService(DatabaseService database)
      : super(database, TenantService());

  final asked = <String>[];
  Completer<Customer?>? delayed;

  @override
  Future<Customer?> getCustomerById(String id) async {
    asked.add(id);
    if (id == _customer.id && delayed != null) return delayed!.future;
    return _customer.copyWith(id: id);
  }
}

class _InvoiceEditorInventoryService extends InventoryService {
  _InvoiceEditorInventoryService() : super(db: null);

  @override
  Future<List<Product>> loadProductPreviewPage({
    required int page,
    int pageSize = 80,
    bool reset = false,
  }) async {
    return const [];
  }
}

class _InvoiceEditorSalesService extends SalesService {
  _InvoiceEditorSalesService(
    DatabaseService database,
    AccountingService accounting,
    this.invoice,
  ) : super(database, accounting, TenantService());

  Invoice invoice;

  @override
  Future<Invoice?> fetchInvoice(String id, {bool refresh = false}) async {
    return invoice.id == id ? invoice : null;
  }
}

Invoice _invoiceWithBalance() {
  return Invoice(
    id: 'invoice-mobile',
    tenantId: 'tenant-mobile',
    invoiceNumber: 'FV-00902',
    customerId: _customer.id,
    customerName: _customer.name,
    date: DateTime(2026, 7, 26),
    status: InvoiceStatus.confirmed,
    total: 100000,
    paidAmount: 25000,
    balance: 75000,
  );
}

final _customer = Customer(
  id: 'customer-mobile',
  tenantId: 'tenant-mobile',
  name: 'Cliente móvil',
  rut: '11.111.111-1',
);
