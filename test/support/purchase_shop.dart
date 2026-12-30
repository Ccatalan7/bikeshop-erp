import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/mail/work/mail_today_badge.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_payment.dart';
import 'package:vinabike_erp/modules/purchases/pages/purchase_invoice_form_page.dart';
import 'package:vinabike_erp/modules/purchases/pages/purchase_invoice_list_page.dart';
import 'package:vinabike_erp/modules/purchases/pages/purchases_page.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/supplier.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// Un taller inventado con sus compras, para abrir las páginas de verdad: la red
/// es falsa, y lo que se manda queda anotado en [PurchaseShop.sent].
const purchaseTenant = 'a0000000-0000-4000-8000-000000000001';
const _user = 'a0000000-0000-4000-8000-000000000002';

/// Martes 29 de diciembre de 2026, a mediodía en el taller.
final purchaseNow = shopClockToUtc(2026, 12, 29, 12);

String _id(String kind, int n) =>
    '$kind-0000-4000-8000-${n.toString().padLeft(12, '0')}';
String purchaseId(int n) => _id('b0000000', n);
String supplierId(String name) => _id('d0000000', name.length);
String productId(String name) => _id('c0000000',
    name.codeUnits.fold(7, (sum, unit) => (sum * 31 + unit) % 100000000));

typedef Bought = ({String name, double many, double cost});

Bought bought(String name, double many, double cost) =>
    (name: name, many: many, cost: cost);

class FixturePurchase {
  FixturePurchase(
    this.n, {
    required this.supplier,
    required this.number,
    required this.on,
    required this.items,
    this.status = 'paid',
    this.paid = const [],
    this.received,
    this.accepted,
    this.isOld = false,
    this.disputed = 0,
    this.prepaid = true,
    this.iva = true,
    this.carrier,
    this.credited = 0,
    this.inFavor = 0,
    this.kind = 'tax_invoice',
    this.kindLabel = 'Factura',
    this.workflow = 'ordered_purchase',
    this.dueOn,
    this.reference,
  });

  final int n;
  final String supplier;
  final String number;
  final DateTime on;
  final List<Bought> items;
  String status;

  /// Con qué, cuánto (nulo: todo) y cuándo.
  final List<(String, double?, DateTime)> paid;
  DateTime? received;

  /// Cuántas entraron: nulo, todas.
  int? accepted;

  /// Recibida cuando no se anotaba qué llegó: no tiene recepción.
  final bool isOld;

  /// Por qué se anuló su recepción, y cuándo había llegado.
  String? voided;
  DateTime? voidedAt;
  int disputed;
  final bool prepaid;
  final bool iva;
  final (String, double, DateTime)? carrier;
  final double credited;
  final double inFavor;
  final String kind;
  final String kindLabel;
  final String workflow;
  final DateTime? dueOn;
  final String? reference;

  double get net => items.fold(0, (sum, item) => sum + item.many * item.cost);
  double get total => iva ? (net * 1.19).roundToDouble() : net;
  bool get posted => const {'confirmed', 'received', 'paid'}.contains(status);
  double get paidAmount =>
      paid.fold(0, (sum, payment) => sum + (payment.$2 ?? total));
  int get expected => items.fold(0, (sum, item) => sum + item.many.round());

  Map<String, dynamic> get row {
    final entered = received == null ? 0 : accepted ?? expected;
    final missing = expected - entered;
    return {
      'id': purchaseId(n),
      'tenant_id': purchaseTenant,
      'invoice_number': number,
      'supplier_id': supplierId(supplier),
      'supplier_name': supplier,
      'date': on.toUtc().toIso8601String(),
      'due_date': dueOn?.toUtc().toIso8601String(),
      'reference': reference,
      'status': status,
      'subtotal': net,
      'tax': iva ? total - net : 0,
      'total': total,
      'net_amount': net,
      'tax_treatment': iva ? 'tax_included' : 'no_tax',
      'paid_amount': paidAmount,
      'balance': posted ? total - paidAmount - credited : 0,
      'credited_amount': credited,
      'supplier_credit_balance': inFavor,
      'prepayment_model': prepaid,
      'updated_at': on.toUtc().toIso8601String(),
      'created_at': on.toUtc().toIso8601String(),
      'source_document_kind': kind,
      'source_document_kind_label': kindLabel,
      'source_document_workflow_kind': workflow,
      'items': [
        for (final item in items)
          {
            'product_id':
                item.name.startsWith('Insumo') ? null : productId(item.name),
            'product_name': item.name,
            'quantity': item.many,
            'unit_cost': item.cost,
          },
      ],
      'receipt_state': received == null
          ? 'none'
          : missing == 0
              ? 'complete'
              : 'open',
      'receipt_expected_quantity': expected,
      'receipt_accepted_quantity': entered,
      'receipt_reported_difference_quantity': disputed,
      'receipt_unresolved_difference_quantity': disputed,
      'receipt_physical_remaining_quantity': missing,
      'receipt_remaining_quantity': missing,
      'receipt_count': received == null || isOld ? 0 : 1,
      'receipt_latest_received_at':
          isOld ? null : received?.toUtc().toIso8601String(),
      'receipt_legacy_received': isOld,
      'transport_carriers': [if (carrier case final one?) one.$1],
      'freight_in_invoice': false,
    };
  }
}

DateTime _day(int month, int day) => shopClockToUtc(2026, month, day);

List<FixturePurchase> _purchases() => [
      FixturePurchase(1,
          supplier: 'Ciclo Norte',
          number: '14210',
          on: _day(12, 28),
          items: [
            bought('Cámara 29 x 2.10, válvula francesa', 12, 2230),
            bought('Cadena de 8 velocidades', 6, 2460),
            bought('Pastillas de disco B01', 10, 1360),
          ],
          paid: [('Transferencia', null, _day(12, 28))],
          received: _day(12, 29),
          carrier: ('Transportes del Sur', 6500, _day(12, 29))),
      FixturePurchase(2,
          supplier: 'Repuestos Andinos',
          number: '677102',
          on: _day(12, 21),
          items: [
            bought('Neumático 29 x 2.25', 4, 9490),
            bought('Cassette de 9 velocidades 11-36', 1, 12340),
          ],
          paid: [
            ('Transferencia', null, _day(12, 22))
          ]),
      FixturePurchase(3,
          supplier: 'Importadora Sur',
          number: '5521',
          on: _day(12, 15),
          items: [
            bought('Motor sellado 68 x 118', 6, 6660),
            bought('Volante de 3 platos', 2, 11550),
          ],
          paid: [('Transferencia', null, _day(12, 15))],
          received: _day(12, 17),
          accepted: 6,
          disputed: 2,
          carrier: ('Transportes del Sur', 4200, _day(12, 17))),
      FixturePurchase(4,
          supplier: 'Tienda en Línea',
          number: 'AE261210',
          on: _day(12, 10),
          iva: false,
          items: [bought('Collarín de 28,6 mm', 4, 2220)],
          paid: [('Tarjeta de Crédito/Débito', null, _day(12, 10))],
          received: _day(12, 27)),
      FixturePurchase(5,
          supplier: 'Ciclo Norte',
          number: '14077',
          on: _day(11, 26),
          items: [
            bought('Cámara 29 x 2.10, válvula francesa', 10, 2050),
            bought('Insumo: grasa de rodamiento', 1, 5200),
          ],
          paid: [('Transferencia', null, _day(11, 26))],
          received: _day(11, 28)),
      FixturePurchase(6,
          supplier: 'Repuestos Andinos',
          number: '676540',
          on: _day(11, 30),
          items: [bought('Neumático 26 x 1.95', 3, 7210)],
          paid: [('Transferencia', null, _day(11, 30))],
          received: _day(12, 2),
          credited: 6000,
          inFavor: 6000),
      FixturePurchase(7,
          supplier: 'Bodega Central',
          number: '88120',
          on: _day(11, 5),
          status: 'confirmed',
          prepaid: false,
          items: [bought('Freno hidráulico trasero', 2, 21400)],
          paid: [('Transferencia', 20000, _day(11, 6))],
          received: _day(11, 6),
          dueOn: _day(12, 5)),
      FixturePurchase(8,
          supplier: 'Importadora Sur',
          number: 'FC-00090',
          on: _day(9, 2),
          status: 'draft',
          items: [bought('Asiento de niño', 1, 3990)]),
      FixturePurchase(9,
          supplier: 'Bodega Central',
          number: '87001',
          on: _day(7, 23),
          status: 'cancelled',
          items: [bought('Bomba de pie', 1, 9900)]),
      FixturePurchase(10,
          supplier: 'Bodega Central',
          number: '41297',
          on: _day(6, 10),
          status: 'received',
          items: [
            bought('Cámara 26 x 1.95, válvula de auto', 8, 1890),
            bought('Rayos de acero 262 mm\nC/U', 1, 4150),
          ],
          paid: [('Transferencia', null, _day(6, 10))],
          received: _day(6, 12),
          isOld: true),
    ];

class PurchaseShop {
  final Map<int, FixturePurchase> purchases = {
    for (final one in _purchases()) one.n: one,
  };

  /// Lo que la pantalla mandó hacer.
  final sent = <String>[];

  /// A dónde llevó.
  final opened = <String>[];

  /// Las cajas que están en el taller o vienen.
  List<Map<String, dynamic>> orders = [
    {
      'id': 'caja-1',
      'state': 'arrived',
      'supplier_name': 'Bodega Central',
      'ref': 'N-4410',
      'delivered_at': shopClockToUtc(2026, 12, 28, 17).toIso8601String(),
      'total': 84000,
      'lines': [1, 2, 3],
    },
    {
      'id': 'caja-2',
      'state': 'shipping',
      'supplier_name': 'Tienda en Línea',
      'ref': 'AE261212',
      'ordered_at': shopClockToUtc(2026, 12, 12, 9).toIso8601String(),
      'arrival': {'on': '2026-12-31', 'late_days': 0},
      'total': 23400,
      'lines': [1, 2],
    },
  ];

  List<Supplier> suppliers = const [];

  /// La foto de cada producto, por su id.
  Map<String, String> photos = const {};

  /// La red entera caída.
  bool isOffline = false;

  /// Lo que no contesta: el final de su dirección, o «lista».
  final Set<String> down = {};

  FixturePurchase? byId(String id) =>
      purchases.values.where((one) => purchaseId(one.n) == id).firstOrNull;

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path;
    final query = request.url.queryParameters;
    FixturePurchase? asked(String key) => byId((query[key] ?? '')
        .replaceFirst('eq.', '')
        .replaceAll(RegExp(r'^in\.\(|[)"]'), ''));
    http.Response say(Object? body, [int code = 200]) =>
        http.Response(jsonEncode(body), code,
            headers: {'content-type': 'application/json; charset=utf-8'},
            request: request);
    if ((isOffline && !path.endsWith('/user_profiles')) ||
        down.any(path.endsWith)) {
      return say({'message': 'sin red', 'code': '500'}, 500);
    }
    if (path.endsWith('/user_profiles')) {
      return say([
        {'tenant_id': purchaseTenant, 'role': 'admin', 'permissions': {}}
      ]);
    }
    if (path.endsWith('_control_settings')) {
      return say({'control_mode': 'enforce'});
    }
    if (path.endsWith('/supplier_orders_in_transit_v1')) {
      return say({'orders': orders});
    }
    if (path.endsWith('/products')) {
      return say([
        for (final MapEntry(:key, :value) in photos.entries)
          {'id': key, 'image_url': value},
      ]);
    }
    if (path.endsWith('/purchase_payments')) {
      final one = asked('invoice_id');
      return say([
        for (final (index, payment) in (one?.paid ?? const []).indexed)
          {
            'id': _id('f0000000', one!.n * 10 + index),
            'date': payment.$3.toIso8601String(),
            'amount': payment.$2 ?? one.total,
            'payment_methods': {'name': payment.$1},
          }
      ]);
    }
    if (path.endsWith('/expense_links')) {
      final carrier = asked('purchase_invoice_id')?.carrier;
      return say([
        if (carrier != null)
          {
            'expense_id': 'gasto-1',
            'link_kind': 'delivery',
            'allocated_amount': carrier.$2,
            'expenses': {
              'id': 'gasto-1',
              'supplier_name': carrier.$1,
              'issue_date': carrier.$3.toIso8601String(),
              'total_amount': carrier.$2,
              'payment_status': 'paid',
            },
          }
      ]);
    }
    if (path.endsWith('/journal_entries')) {
      final reference = query['source_reference'] ?? '';
      final one = purchases.values
          .where((one) => one.posted && reference.contains(one.number))
          .firstOrNull;
      return say([
        if (one != null)
          {
            'id': 'j-${one.n}',
            'entry_number': 'AS-0${one.n}',
            'entry_date': one.on.toIso8601String(),
            'journal_lines': [
              {
                'account_code': '1105',
                'account_name': 'Inventario',
                'debit_amount': one.total,
              },
              {
                'account_code': '2101',
                'account_name': 'Proveedores',
                'credit_amount': one.total,
              },
            ],
          }
      ]);
    }
    if (path.endsWith('/rpc/void_purchase_goods_receipt')) {
      final asked = jsonDecode(request.body) as Map;
      final receipt = '${asked['p_receipt_id']}';
      final one = purchases[int.parse(receipt.split('-').last)]!;
      sent.add('anula $receipt: ${asked['p_reason']}');
      one
        ..voided = '${asked['p_reason']}'
        ..voidedAt = one.received
        ..received = null;
      return say({'receipt_id': receipt, 'replayed': false});
    }
    if (path.endsWith('/purchase_receipts')) {
      final one = asked('purchase_invoice_id');
      if (one?.voided case final why?) {
        return say([
          {
            'id': 'rec-${one!.n}',
            'receipt_number': 'REC-0${one.n}',
            'status': 'voided',
            'received_at': one.voidedAt!.toIso8601String(),
            'void_reason': why,
            'purchase_receipt_lines': const [],
          }
        ]);
      }
      if (one?.isOld ?? false) return say(const []);
      return say([
        if (one?.received case final at?)
          {
            'id': 'rec-${one!.n}',
            'receipt_number': 'REC-0${one.n}',
            'status': 'posted',
            'received_at': at.toIso8601String(),
            'purchase_receipt_lines': [
              {
                'accepted_quantity': one.accepted ?? one.expected,
                'shortage_quantity': one.disputed,
              }
            ],
          }
      ]);
    }
    if (path.endsWith('/purchase_receipt_lines')) {
      final one = asked('purchase_invoice_id');
      var left = one?.accepted ?? one?.expected ?? 0;
      return say([
        if (one?.received != null && !one!.isOld)
          for (final (index, item) in one.items.indexed)
            {
              'purchase_invoice_id': purchaseId(one.n),
              'source_line_index': index,
              'accepted_quantity': () {
                final here = left < item.many ? left : item.many.round();
                left -= here;
                return here;
              }(),
              'shortage_quantity':
                  index == one.items.length - 1 ? one.disputed : 0,
              'purchase_receipts': {'id': 'rec-${one.n}', 'status': 'posted'},
            }
      ]);
    }
    if (path.endsWith('/purchase_receipt_resolution_case_view')) {
      final one = asked('purchase_invoice_id');
      return say([
        if ((one?.disputed ?? 0) > 0)
          {
            'id': 'caso-${one!.n}',
            'purchase_invoice_id': purchaseId(one.n),
            'purchase_receipt_id': 'rec-${one.n}',
            'effective_status': 'open',
            'reported_quantity': one.disputed,
            'open_quantity': one.disputed,
            'created_at': one.on.toIso8601String(),
          }
      ]);
    }
    return say(const []);
  }
}

class _Purchases extends ChangeNotifier implements PurchaseService {
  _Purchases(this.shop);

  final PurchaseShop shop;

  @override
  bool hasListInvoicesCache = false;

  @override
  UnmodifiableListView<PurchaseInvoice> get listInvoices =>
      UnmodifiableListView([
        if (hasListInvoicesCache)
          for (final one in shop.purchases.values)
            PurchaseInvoice.fromJson(one.row),
      ]);

  @override
  Future<List<PurchaseInvoice>> getPurchaseInvoicesForList(
      {bool forceRefresh = false}) async {
    if (shop.isOffline || shop.down.contains('lista')) {
      throw Exception('sin red');
    }
    hasListInvoicesCache = true;
    notifyListeners();
    return listInvoices;
  }

  @override
  List<Supplier> get cachedSuppliers => shop.suppliers;

  @override
  Future<List<Supplier>> getSuppliers(
          {bool forceRefresh = false, bool activeOnly = false}) async =>
      const [];

  /// La factura guardada no trae lo que llegó ni quién la trajo.
  @override
  Future<PurchaseInvoice?> getPurchaseInvoice(String id,
      {bool refresh = false}) async {
    if (shop.isOffline) throw Exception('sin red');
    final row = shop.byId(id)?.row;
    return row == null
        ? null
        : PurchaseInvoice.fromJson({
            for (final MapEntry(:key, :value) in row.entries)
              if (!key.startsWith('receipt_') &&
                  !key.startsWith('source_document_kind_') &&
                  !key.startsWith('source_document_workflow') &&
                  key != 'transport_carriers' &&
                  key != 'freight_in_invoice')
                key: value,
          });
  }

  @override
  Future<PurchaseInvoice?> fetchPurchaseInvoice(String id,
          {bool refresh = false}) =>
      getPurchaseInvoice(id, refresh: refresh);

  @override
  Future<PurchaseInvoice?> updateInvoiceStatus(
      String id, PurchaseInvoiceStatus status) async {
    shop.sent.add('estado ${status.name}');
    shop.byId(id)!.status = status.name;
    notifyListeners();
    return getPurchaseInvoice(id);
  }

  @override
  Future<List<PurchasePayment>> getPaymentsForInvoice(String id) async => [
        for (final (index, paid) in shop.byId(id)!.paid.indexed)
          PurchasePayment(
            id: 'pago-$index',
            tenantId: purchaseTenant,
            invoiceId: id,
            paymentMethodId: paid.$1,
            amount: paid.$2 ?? shop.byId(id)!.total,
            date: paid.$3,
          ),
      ];

  @override
  Future<void> deletePayment(String id) async => shop.sent.add('borra $id');

  @override
  Future<void> deletePurchaseInvoice(String id) async {
    final one = shop.byId(id)!;
    shop.sent.add('elimina ${one.n}');
    shop.purchases.remove(one.n);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Inventory extends ChangeNotifier implements InventoryService {
  @override
  List<Product> get products => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseShop? _shop;

/// En un `setUpAll`: la sesión inventada, con una sola red falsa para el archivo.
Future<void> preparePurchaseShop() async {
  SharedPreferences.setMockInitialValues({});
  _shop = PurchaseShop();
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'test-anon-key',
    httpClient: MockClient((request) => _shop!.answer(request)),
  );
  final expires =
      DateTime.now().add(const Duration(hours: 4)).millisecondsSinceEpoch ~/
          1000;
  String part(Map<String, Object?> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final token = '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({
        'sub': _user,
        'exp': expires
      })}.x';
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': token,
    'refresh_token': 'inventado',
    'token_type': 'bearer',
    'expires_in': 14400,
    'expires_at': expires,
    'user': {
      'id': _user,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'taller@example.invalid',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  }));
  await TenantService().getTenantId();
  // El contador del correo es uno para toda la app y deja un reloj andando: parte
  // aquí, fuera del reloj de cada prueba.
  MailTodayBadge.instance.ensureStarted();
  await Future<void>.delayed(const Duration(milliseconds: 200));
}

/// La pantalla de siempre pide letras por nombre que una prueba no tiene, y en la
/// captura salían como cajas.
Future<void> loadPurchaseShopLetters() async {
  final barlow = await rootBundle.load('assets/fonts/Barlow-Medium.ttf');
  for (final family in const ['monospace', 'FlutterTest', 'Ahem']) {
    await (FontLoader(family)..addFont(Future.value(barlow))).load();
  }
}

/// Abre la página de verdad en [location]: la nueva o, con [asBefore], la de
/// siempre.
Future<PurchaseShop> openPurchaseShop(
  WidgetTester tester,
  String location, {
  Size size = const Size(1440, 900),
  Brightness brightness = Brightness.light,
  bool asBefore = false,
  PurchaseShop? shop,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final open = _shop = shop ?? PurchaseShop();
  final manager = WorkspaceManager(sessionIdentity: 'purchase-shop');
  final workspace = manager.activeWorkspace!
    ..isPinned = true
    ..pinnedRouteRoot = '/purchases';
  Widget other(BuildContext context, GoRouterState state) {
    open.opened.add('${state.uri}');
    return Scaffold(
      body: TextButton(
          onPressed: () => context.canPop() ? context.pop() : null,
          child: Text('Otra: ${state.uri}')),
    );
  }

  DateTime clock() => purchaseNow;
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
          path: '/purchases',
          builder: (_, __) => asBefore
              ? const PurchaseInvoiceListPage()
              : PurchasesPage(clock: clock)),
      for (final path in const [
        '/purchases/new',
        '/purchases/payments',
        '/purchases/box/:id',
        '/purchases/receipts/:id',
        '/purchases/suppliers/:id',
        '/purchases/invoices/:id/payment',
        '/accounting/expenses/:id',
      ])
        GoRoute(path: path, builder: other),
      GoRoute(
          path: '/purchases/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            if (state.uri.queryParameters['edit'] == 'true') {
              return other(context, state);
            }
            return asBefore
                ? PurchaseInvoiceFormPage(invoiceId: id)
                : PurchasePage(purchaseId: id, clock: clock);
          }),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(manager.dispose);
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
      ChangeNotifierProvider<TenantService>.value(value: TenantService()),
      ChangeNotifierProvider<DatabaseService>(create: (_) => DatabaseService()),
      ChangeNotifierProvider<PurchaseService>(create: (_) => _Purchases(open)),
      ChangeNotifierProvider<InventoryService>(create: (_) => _Inventory()),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'CL'),
      supportedLocales: const [Locale('es', 'CL')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
    ),
  ));
  await settlePurchaseShop(tester);
  return open;
}

/// Lo que llega de la red falsa llega fuera del reloj de la prueba.
Future<void> settlePurchaseShop(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Cierra la página y deja pasar lo que tenía programado.
Future<void> closePurchaseShop(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(Supabase.instance.client.removeAllChannels);
  await tester.pump(const Duration(seconds: 30));
}
