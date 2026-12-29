import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/sales/models/invoice_list_block.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/pages/invoice_list_page.dart';
import 'package:vinabike_erp/modules/sales/pages/reports/sales_report_invoices.dart';
import 'package:vinabike_erp/modules/sales/pages/reports/sales_by_product_detail_page.dart';
import 'package:vinabike_erp/modules/sales/services/invoice_list_reader.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/list_reader.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

class _Sales extends ChangeNotifier implements SalesService {
  @override
  final invoiceRevision = ValueNotifier<int>(0);

  final detailRequests = <String>[];
  int reports = 0;

  @override
  Future<void> loadInvoices({bool forceRefresh = false}) async {
    reports++;
  }

  @override
  String? get invoiceError => null;

  @override
  List<Invoice> get cachedInvoices => [
        _detail('invoice-0'),
        if (reports > 0)
          _detail('invoice-1').copyWith(items: [
            InvoiceItem.fromJson({
              'product_id': 'item',
              'product_name': 'Ficha de prueba',
              'quantity': 17,
              'unit_price': 4,
              'line_total': 68
            }),
          ]),
      ];

  Invoice _detail(String id) => Invoice(
        id: id,
        tenantId: 'shop',
        invoiceNumber: 'FV-${id.split('-').last}',
        date: DateTime.utc(2026),
        total: 99,
        balance: 16,
        customerName: 'Versión ${invoiceRevision.value}',
        status: InvoiceStatus.sent,
      );

  @override
  Future<Invoice?> fetchInvoice(String id, {bool refresh = false}) async {
    detailRequests.add(id);
    return _detail(id);
  }

  @override
  Future<Invoice?> fetchInvoiceByNumber(String number,
      {bool allowShort = false}) async {
    detailRequests.add(number);
    return _detail('invoice-666');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db extends DatabaseService {
  final requests = <Map<String, dynamic>>[];
  int fullReads = 0;
  bool missing = false;
  bool offline = false;

  // No socket. This fixture supplies only a local invalidation signal.
  @override
  SupabaseClient get supabase => throw UnsupportedError('sin conexión');

  Map<String, dynamic> row(int n) => {
        'tenant_id': 'shop',
        'id': 'invoice-$n',
        'invoice_number': 'FV-$n',
        'customer_name': 'Órbita',
        'date': '2026-05-01T00:00:00Z',
        'status': 'sent',
        'total': 99,
        'balance': 16,
        'source': 'manual_sale',
      };

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    if (functionName != 'sales_invoice_page_v1') throw StateError(functionName);
    final query = params!['p_query'] as Map<String, dynamic>;
    requests.add(query);
    if (offline) throw StateError('sin conexión');
    if (missing) {
      throw const PostgrestException(message: 'missing', code: 'PGRST202');
    }
    final current = query['page'] as int;
    return {
      'tenant_id': 'shop',
      'page': current,
      'total': 200,
      'rows': List.generate(100, (i) => row(i + (current - 1) * 100)),
      'receivable': 3200,
      'overdue': 0,
      'overdue_count': 0,
      'due_in_30_days': 0,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> select(
    String table, {
    String? selectColumns,
    String? where,
    List<String>? whereIn,
    String? orderBy,
    bool descending = false,
    int? limit,
    int? offset,
    bool fetchAll = false,
  }) async {
    fullReads++;
    expect(table, 'sales_invoices');
    expect(selectColumns, isNot(contains('items')));
    expect(fetchAll, isTrue);
    return List.generate(1101, row);
  }
}

TenantService _tenant() => TenantService.testing(
      currentUserId: () => 'user',
      profileLookup: (_) async => [
        {'tenant_id': 'shop'}
      ],
    );

Future<(_Db, _Sales)> _open(
  WidgetTester tester, {
  Size size = const Size(1600, 920),
  Widget list = const InvoiceListPage(),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final db = _Db();
  final sales = _Sales();
  final manager = WorkspaceManager(sessionIdentity: 'invoice-page-test');
  final workspace = manager.activeWorkspace!
    ..isPinned = true
    ..pinnedRouteRoot = '/sales/invoices';
  final visible = ValueNotifier(false);
  final router = GoRouter(
    initialLocation: '/sales/invoices',
    routes: [
      GoRoute(
        path: '/sales/invoices',
        builder: (_, __) => ValueListenableBuilder(
          valueListenable: visible,
          child: list,
          builder: (_, show, child) => Visibility(
            visible: show,
            maintainState: true,
            maintainAnimation: true,
            child: child!,
          ),
        ),
      ),
      for (final path in ['/sales/invoices/new', '/sales/invoices/:id/edit'])
        GoRoute(
          path: path,
          builder: (context, _) => Scaffold(
            body: TextButton(
                onPressed: () => context.pop(), child: const Text('Volver')),
          ),
        ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(visible.dispose);
  addTearDown(manager.dispose);
  addTearDown(sales.invoiceRevision.dispose);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<NavigationService>(
          create: (_) => NavigationService()),
      ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
      ChangeNotifierProvider<AppearanceService>(
          create: (_) => AppearanceService()),
      ChangeNotifierProvider<ChatProvider>(create: (_) => ChatProvider()),
      Provider<Workspace>.value(value: workspace),
      ChangeNotifierProvider<RightToolbarService>(
          create: (_) => RightToolbarService()),
      ChangeNotifierProvider<TenantService>(create: (_) => _tenant()),
      ChangeNotifierProvider<DatabaseService>.value(value: db),
      ChangeNotifierProvider<SalesService>.value(value: sales),
    ],
    child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.light,
        )),
  ));
  await tester.pumpAndSettle();
  expect(db.requests, isEmpty);
  expect(db.fullReads, 0);
  expect(sales.reports, 0);
  visible.value = true;
  await tester.pumpAndSettle();
  return (db, sales);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => NewScreens.showsNew = false);
  tearDown(() => NewScreens.showsNew = true);
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    );
  });

  testWidgets('el informe por cliente lee todos los encabezados sin las líneas',
      (tester) async {
    final (db, sales) = await _open(tester,
        list: SalesReportInvoices(
            title: 'Ventas',
            withItems: false,
            builder: (context, rows) => Text('Filas ${rows.length}')));
    expect(db.fullReads, 1);
    expect(sales.reports, 0);
    expect(find.text('Filas 1101'), findsOneWidget);
  });

  testWidgets('enlace al detalle por producto con una sola factura en caché',
      (tester) async {
    final (db, sales) = await _open(tester,
        list: const SalesByProductDetailPage(productId: 'item'));
    expect(sales.reports, 1);
    expect(db.requests, isEmpty);
    expect(find.text('17.00'), findsWidgets);
  });

  test('respaldo completo sólo sin RPC, nunca por error de conexión', () async {
    final db = _Db()..missing = true;
    final reader = InvoiceListReader(ListReader(db, _tenant()));
    final query = InvoiceListQuery(now: DateTime.utc(2026));
    final page = await reader.page(query, 12, visible: () => true);
    expect(page.total, 1101);
    expect(page.rows.length, 1);
    expect(page.receivable, 1101 * 16);
    await reader.page(query, 1, visible: () => true);
    expect(db.fullReads, 1);
    reader.invalidate();
    await reader.page(query, 1, visible: () => true);
    expect(db.fullReads, 2);
    db.offline = true;
    await expectLater(
        reader.page(query, 1, visible: () => true), throwsStateError);
    expect(db.fullReads, 2);
  });

  testWidgets(
      'Activas, página, desplazamiento, guardado y regreso sin otra lista',
      (tester) async {
    final (db, sales) = await _open(tester);
    expect(db.requests.single['page'], 1);
    expect(db.requests.single['sort'], 'date');
    expect(db.requests.single['ascending'], isFalse);
    expect(db.requests.single['status'], isNull);
    expect(find.text('Activas'), findsOneWidget);
    expect(find.text('FV-0'), findsOneWidget);
    await tester.tap(find.byTooltip('Página siguiente'));
    await tester.pumpAndSettle();
    expect(db.requests.last['page'], 2);
    expect(find.text('FV-100'), findsOneWidget);
    await tester.drag(find.text('FV-100'), const Offset(0, -760));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first,
        )
        .position;
    final offset = position.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    sales.invoiceRevision.value++;
    sales.invoiceRevision.value++;
    await tester.pumpAndSettle();
    expect(db.requests.length, 2);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(db.requests.length, 3);
    expect(db.requests.last['page'], 2);
    expect(position.pixels, offset);
    sales.invoiceRevision.value++;
    await tester.pumpAndSettle();
    expect(db.requests.length, 4);
    expect(position.pixels, offset);
    final row =
        find.textContaining(RegExp(r'^FV-1[0-9]{2}$')).hitTestable().first;
    final number = tester.widget<Text>(row).data!;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(sales.detailRequests, [number.replaceFirst('FV-', 'invoice-')]);
    await tester.tap(find.byTooltip('Cerrar').last);
    await tester.pumpAndSettle();
    final restored = tester
        .state<ScrollableState>(
          find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first,
        )
        .position;
    expect(restored.pixels, offset);
    expect(db.requests, hasLength(4));
    await tester.enterText(find.byType(TextField), 'orbita');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(db.requests.last['patterns'], ['orbita']);
    expect(db.requests.last['page'], 1);
    expect(db.fullReads, 0);
  });

  testWidgets(
      'el enlace en teléfono lee sólo el folio y refresca la elegida al guardar',
      (tester) async {
    final (db, sales) = await _open(tester,
        size: const Size(412, 915),
        list: const InvoiceListPage(initialInvoiceNumber: 'FV-666'));
    expect(sales.detailRequests, ['FV-666']);
    expect(db.requests, isEmpty);
    expect(db.fullReads, 0);
    expect(sales.reports, 0);
    await tester.tap(find.byTooltip('Acciones de la factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar factura'));
    await tester.pumpAndSettle();
    sales.invoiceRevision.value++;
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(sales.detailRequests, ['FV-666', 'invoice-666']);
    expect(find.text('Versión 1'), findsWidgets);
    expect(db.requests, isEmpty);
    expect(db.fullReads, 0);
    expect(sales.reports, 0);
  });
}
