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
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/mail/work/mail_today_badge.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/sales/models/job_invoice_difference.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/pages/invoice_form_page.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/modules/sales/pages/invoice_list_page.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/list_reader.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// Un taller inventado con sus facturas, para abrir las páginas de verdad con sus
/// servicios de verdad menos la red: lo que se pide y lo que se manda queda
/// anotado en [InvoiceShop.sent].
const shopTenant = 'a0000000-0000-4000-8000-000000000001';
const _user = 'a0000000-0000-4000-8000-000000000002';

String invoiceId(int n) =>
    'b0000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// A esa hora del taller, tantos días atrás.
DateTime shopAt(int daysAgo, int hour, int minute) {
  final day = shopTime(DateTime.now()).subtract(Duration(days: daysAgo));
  return shopClockToUtc(day.year, day.month, day.day, hour, minute);
}

InvoiceItem line(String name, double price,
        {double times = 1, String? note, String? ride, double discount = 0}) =>
    InvoiceItem(
      productId:
          'c0000000-0000-4000-8000-${name.length.toString().padLeft(12, '0')}',
      productName: name,
      description: note,
      quantity: times,
      unitPrice: price,
      discount: discount,
      jobBikeId: ride,
    );

class FixtureInvoice {
  FixtureInvoice(
    this.n, {
    required this.at,
    required this.source,
    required this.items,
    this.customer,
    this.status = InvoiceStatus.paid,
    this.paid = const [],
    this.job,
    this.bike,
    this.rides = const {},
    this.iva = false,
    this.dueInDays = 30,
    this.voidReason,
    this.reference,
  });

  final int n;
  final DateTime at;
  final String source;
  final String? customer;
  final List<InvoiceItem> items;
  final InvoiceStatus status;

  /// Con qué, cuánto y cuándo.
  final List<(String, double, DateTime)> paid;
  final String? job;
  final String? bike;
  final Map<String, String> rides;
  final bool iva;
  final int dueInDays;
  final String? voidReason;
  final String? reference;

  double get total => items.fold(0, (sum, item) => sum + item.lineTotal);
  double get received => paid.fold(0, (sum, payment) => sum + payment.$2);
  bool get posted => const {
        InvoiceStatus.confirmed,
        InvoiceStatus.paid,
        InvoiceStatus.overdue
      }.contains(status);
  double get balance => posted ? total - received : 0;

  Invoice get invoice => Invoice(
        id: invoiceId(n),
        tenantId: shopTenant,
        invoiceNumber: 'FV-0$n',
        // «Sin registro» tiene ficha, y no es de nadie.
        customerId: customer == null || customer == 'Cliente Mostrador'
            ? null
            : 'd0000000-0000-4000-8000-000000000001',
        customerName: customer,
        date: at,
        dueDate: at.add(Duration(days: dueInDays)),
        status: status,
        subtotal: total,
        total: total,
        ivaAmount: iva ? total - (total / 1.19).roundToDouble() : 0,
        netAmount: iva ? (total / 1.19).roundToDouble() : total,
        taxTreatment: iva ? TaxTreatment.taxIncluded : TaxTreatment.noTax,
        paidAmount: received,
        balance: balance,
        items: items,
        source: source,
        reference: reference ?? (job == null ? null : 'Trabajo $job'),
        voidReason: voidReason,
        voidedAt: voidReason == null ? null : at.add(const Duration(hours: 1)),
        updatedAt: at,
        createdAt: at,
      );
}

/// Las facturas del taller inventado, de la más nueva a la más antigua.
List<FixtureInvoice> shopInvoices() => [
      FixtureInvoice(1322,
          at: shopAt(0, 16, 27),
          source: 'mechanic_job',
          customer: 'Camila Rojas',
          job: 'PG-00902',
          bike: 'Trek Marlin 5',
          iva: true,
          items: [
            line('Mantención completa', 45000,
                note:
                    'Limpieza de transmisión, ajuste de cambios y frenos, y engrase de dirección.'),
            line('Cassette 8 velocidades 11-34', 26000),
            line('Pastillas de freno', 7500, times: 2),
          ],
          paid: [
            ('Tarjeta de débito', 86000, shopAt(0, 16, 31))
          ]),
      FixtureInvoice(1321,
          at: shopAt(0, 13, 5),
          source: 'quick_sale',
          customer: 'Cliente Mostrador',
          items: [line('Cámara 29 x 2.1, válvula auto', 4500, times: 2)],
          paid: [('Efectivo', 9000, shopAt(0, 13, 5))]),
      FixtureInvoice(1320,
          at: shopAt(0, 11, 48),
          source: 'mechanic_job',
          customer: 'Tomás Leiva',
          job: 'PG-00897',
          bike: 'Oxford Orion 3',
          status: InvoiceStatus.confirmed,
          items: [
            line('Mantención básica', 28000),
            line('Cadena 9 velocidades', 18000),
            line('Cinta de manubrio', 14000, discount: 2000),
          ],
          paid: [
            ('Transferencia', 30000, shopAt(0, 11, 52))
          ]),
      FixtureInvoice(1319,
          at: shopAt(1, 18, 40),
          source: 'ecommerce',
          customer: 'Marta Soto',
          reference: 'Pedido online #WEB-26-00031 (Envío)',
          iva: true,
          items: [
            line('Casco urbano negro, talla M', 32990),
            line('Luz trasera recargable', 12990),
          ],
          paid: [
            ('MercadoPago', 45980, shopAt(1, 18, 40))
          ]),
      FixtureInvoice(1318,
          at: shopAt(1, 17, 12),
          source: 'mechanic_job',
          customer: 'Familia Pardo',
          job: 'PG-00893',
          rides: {
            'e0000000-0000-4000-8000-000000000001': 'Bianchi Stone 27.5',
            'e0000000-0000-4000-8000-000000000002': 'Royal Baby 20',
          },
          items: [
            line('Mantención básica', 28000,
                ride: 'e0000000-0000-4000-8000-000000000001'),
            line('Neumático 27.5 x 2.2', 16000,
                times: 2, ride: 'e0000000-0000-4000-8000-000000000001'),
            line('Ajuste de frenos', 8000,
                ride: 'e0000000-0000-4000-8000-000000000002'),
          ],
          paid: [
            ('Efectivo', 40000, shopAt(1, 17, 15)),
            ('Tarjeta de crédito', 28000, shopAt(1, 17, 16)),
          ]),
      FixtureInvoice(1317, at: shopAt(1, 12, 2), source: 'quick_sale', items: [
        line('Piola de freno', 2500, times: 2),
        line('Funda de freno, 1 metro', 1500, times: 2),
        line('Terminales', 200, times: 4),
      ], paid: [
        ('Efectivo', 8800, shopAt(1, 12, 2))
      ]),
      FixtureInvoice(1316,
          at: shopAt(1, 11, 20),
          source: 'quick_sale',
          status: InvoiceStatus.cancelled,
          voidReason: 'Se marcó dos veces',
          items: [line('Parche en caja', 2500)]),
      FixtureInvoice(1315,
          at: shopAt(4, 18, 55),
          source: 'mechanic_job',
          customer: 'Ignacio Vera',
          job: 'PG-00871',
          bike: 'Specialized Rockhopper',
          status: InvoiceStatus.confirmed,
          dueInDays: 1,
          items: [
            line('Purga de frenos hidráulicos', 36000),
          ]),
      FixtureInvoice(1314,
          at: shopAt(4, 16, 9),
          source: 'mechanic_job',
          customer: 'Josefa Luna',
          job: 'PG-00868',
          bike: 'Giant Escape 2',
          items: [line('Centrado de rueda', 9000)],
          paid: [('Tarjeta de débito', 9000, shopAt(4, 16, 12))]),
      FixtureInvoice(1313,
          at: shopAt(4, 12, 33),
          source: 'manual_sale',
          customer: 'Club Los Cerros',
          status: InvoiceStatus.sent,
          reference: 'Orden de compra 118',
          items: [line('Kit de herramientas', 58000)]),
      FixtureInvoice(1312,
          at: shopAt(4, 11, 10),
          source: 'manual_sale',
          customer: 'Daniel Mora',
          status: InvoiceStatus.draft,
          items: [line('Portabicicletas de muro', 24000)]),
      FixtureInvoice(1311,
          at: shopAt(4, 10, 45),
          source: 'quick_sale',
          customer: 'Sin registro',
          items: [line('Aceite para cadena', 6900)],
          paid: [('Tarjeta de débito', 6900, shopAt(4, 10, 45))]),
    ];

class InvoiceShop {
  InvoiceShop() : invoices = {for (final f in shopInvoices()) f.n: f};

  final Map<int, FixtureInvoice> invoices;

  /// Lo que la pantalla mandó hacer.
  final sent = <String>[];
  final opened = <String>[];

  /// Los pagos que un movimiento del banco ya explica, y cuántos más explica.
  final Map<String, int> inBank = {};

  /// Los pagos que la base no deja deshacer, y lo que contesta.
  final Map<String, String> stays = {};

  /// Los borradores que tuvieron un pago corregido: eliminarlos los deja anulados.
  final Set<int> withHistory = {};

  FixtureInvoice? byId(String id) =>
      invoices.values.where((f) => invoiceId(f.n) == id).firstOrNull;

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path;
    final query = request.url.queryParameters;
    Object? body = const [];
    if (path.endsWith('/user_profiles')) {
      body = [
        {'tenant_id': shopTenant, 'role': 'admin', 'permissions': {}}
      ];
    } else if (path.endsWith('_control_settings')) {
      body = {'control_mode': 'enforce'};
    } else if (path.endsWith('/sales_payments')) {
      final fixture = byId((query['invoice_id'] ?? '').replaceFirst('eq.', ''));
      body = [
        for (final (index, payment) in (fixture?.paid ?? const []).indexed)
          {
            'id':
                'f0000000-0000-4000-8000-${'${fixture!.n}$index'.padLeft(12, '0')}',
            'date': payment.$3.toIso8601String(),
            'amount': payment.$2,
            'payment_methods': {'name': payment.$1},
          }
      ].reversed.toList();
    } else if (path.endsWith('/journal_entries')) {
      // El asiento es de su documento, no de un número que puede repetirse.
      final owned = query['or'] ?? '';
      final fixture = invoices.values
          .where((f) => f.posted && owned.contains('eq.${invoiceId(f.n)}'))
          .firstOrNull;
      body = [
        if (fixture != null)
          {
            'id': 'j-${fixture.n}',
            'entry_number': 'AS-0${fixture.n}',
            'entry_date': fixture.at.toIso8601String(),
            'source_module': 'sales_invoices',
            'source_reference': 'FV-0${fixture.n}',
            'journal_lines': [
              {
                'account_code': '1201',
                'account_name': 'Clientes',
                'debit_amount': fixture.total,
                'credit_amount': 0
              },
              {
                'account_code': '4101',
                'account_name': 'Ventas',
                'debit_amount': 0,
                'credit_amount': fixture.total
              },
            ],
          }
      ];
    } else if (path.endsWith('/mechanic_jobs') ||
        path.endsWith('/online_orders')) {
      final id = (query['invoice_id'] ?? query['sales_invoice_id'] ?? '')
          .replaceFirst('eq.', '');
      final fixture = byId(id);
      final row = fixture == null
          ? null
          : path.endsWith('/online_orders')
              ? {'id': 'a1000000-0000-4000-8000-000000000001'}
              : fixture.job == null
                  ? null
                  : {
                      'id': 'a2000000-0000-4000-8000-000000000001',
                      'job_number': fixture.job,
                      'bike': fixture.bike == null
                          ? null
                          : {'brand': fixture.bike, 'model': ''},
                      'rides': [
                        for (final MapEntry(:key, :value)
                            in fixture.rides.entries)
                          {
                            'id': key,
                            'bike': {'brand': value, 'model': ''}
                          }
                      ],
                    };
      // `maybeSingle` pide un objeto; las demás, una lista.
      final single = request.headers['Accept']?.contains('object') == true;
      if (single && row == null) {
        return http.Response(
            jsonEncode(
                {'code': 'PGRST116', 'details': '0 rows', 'message': ''}),
            406,
            headers: {'content-type': 'application/json'},
            request: request);
      }
      body = single ? row : [if (row != null) row];
    }
    return http.Response(jsonEncode(body), 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request);
  }

  Map<String, dynamic> list(Map<String, dynamic> query) {
    final detail = query['detail'] == true;
    final words = [
      for (final pattern in (query['patterns'] as List? ?? const []))
        RegExp('$pattern', caseSensitive: false),
    ];
    // Lo que se vendió se busca sólo si se pide el detalle (20261231018000).
    String? found(FixtureInvoice f) => detail && words.isNotEmpty
        ? f.items
            .map((item) => item.productName ?? '')
            .where((name) => words.any((word) => word.hasMatch(name)))
            .firstOrNull
        : null;
    final wanted = invoices.values.where((f) {
      final status = query['status'];
      final matches = status == null || status == 'active'
          ? f.status != InvoiceStatus.cancelled
          : f.status.name == status;
      final text = [
        'FV-0${f.n}', f.customer ?? '', //
        if (detail) ...[
          f.job ?? '',
          f.bike ?? '',
          for (final item in f.items) item.productName ?? '',
        ],
      ].join('\n');
      return matches &&
          (query['owing'] != true || f.balance > 0) &&
          words.every((word) => word.hasMatch(text));
    }).toList();
    final days = <String, List<FixtureInvoice>>{};
    for (final f in invoices.values.where((f) => f.posted)) {
      final day = shopTime(f.at);
      final key = '${day.year}-${'${day.month}'.padLeft(2, '0')}-'
          '${'${day.day}'.padLeft(2, '0')}';
      days.putIfAbsent(key, () => []).add(f);
    }
    final states = <String, int>{};
    for (final f in invoices.values) {
      states.update(f.status.name, (n) => n + 1, ifAbsent: () => 1);
    }
    final owing = invoices.values.where((f) => f.balance > 0);
    return {
      'tenant_id': shopTenant,
      'page': 1,
      'total': wanted.length,
      'receivable': owing.fold<double>(0, (sum, f) => sum + f.balance),
      'overdue': 36000,
      'overdue_count': 1,
      'due_in_30_days': 30000,
      if (detail) ...{
        'receivable_count': owing.length,
        'states': states,
        'days': {
          for (final MapEntry(:key, :value) in days.entries)
            key: {
              'n': value.length,
              'total': value.fold<double>(0, (sum, f) => sum + f.total)
            }
        },
      },
      'rows': [
        for (final f in wanted)
          {
            'id': invoiceId(f.n),
            'tenant_id': shopTenant,
            'invoice_number': 'FV-0${f.n}',
            'customer_name': f.customer,
            'date': f.at.toIso8601String(),
            'due_date': f.at.add(Duration(days: f.dueInDays)).toIso8601String(),
            'status': f.status.name,
            'total': f.total,
            'balance': f.balance,
            'source': f.source,
            if (detail) ...{
              if (f.job != null) 'job_id': 'a2',
              if (f.job != null) 'job_number': f.job,
              if (f.bike != null) 'bike': f.bike,
              'what': f.items.first.productName,
              if (found(f) case final name?) 'found': name,
              'lines': f.items.length,
              if (f.paid.isNotEmpty)
                'paid_with': [for (final p in f.paid) p.$1],
            },
          }
      ],
    };
  }
}

class _Sales extends ChangeNotifier implements SalesService {
  _Sales(this.shop);
  final InvoiceShop shop;

  @override
  final invoiceRevision = ValueNotifier<int>(0);

  @override
  UnmodifiableListView<Invoice> get invoices => UnmodifiableListView(const []);

  @override
  Future<Invoice?> fetchInvoice(String id, {bool refresh = false}) async =>
      shop.byId(id)?.invoice;

  @override
  Future<List<SalesNegativeStockWarning>> previewNegativeStock(
          List<InvoiceItem> items) async =>
      const [];

  @override
  Future<Invoice?> updateInvoiceStatus(String id, InvoiceStatus status) async {
    shop.sent.add('estado ${status.name}');
    return shop.byId(id)!.invoice.copyWith(status: status);
  }

  @override
  Future<void> loadPayments(
      {String? invoiceId, bool forceRefresh = false}) async {}

  @override
  List<Payment> getPaymentsForInvoice(String invoiceId) => [
        for (final (index, paid) in shop.byId(invoiceId)!.paid.indexed)
          Payment(
            id: 'pago-$index',
            tenantId: shopTenant,
            invoiceId: invoiceId,
            paymentMethodId: paid.$1,
            amount: paid.$2,
            date: paid.$3,
          ),
      ];

  @override
  Future<Payment> registerPaymentWithInvoiceTax(
    Payment payment,
    TaxTreatment taxTreatment, {
    JobInvoiceDifference? difference,
    JobInvoiceTotal total = JobInvoiceTotal.invoice,
  }) async {
    shop.sent.add('cobra ${payment.amount.round()} ${payment.paymentMethodId} '
        '${taxTreatment.name}');
    return payment;
  }

  @override
  Future<SalesPaymentToUndo?> paymentToUndo(String invoiceId) async {
    final paid = shop.byId(invoiceId)!.paid;
    if (paid.isEmpty) return null;
    final id = 'pago-${paid.length - 1}';
    return SalesPaymentToUndo(
      id: id,
      amount: paid.last.$2,
      date: paid.last.$3,
      method: paid.last.$1,
      inBank: shop.inBank.containsKey(id),
      together: shop.inBank[id] ?? 0,
    );
  }

  @override
  Future<Invoice?> undoPayment(String invoiceId, String paymentId) async {
    if (shop.stays[paymentId] case final why?) {
      throw PostgrestException(message: why, code: '23514');
    }
    shop.sent.add('deshace $paymentId');
    final one = shop.byId(invoiceId)!;
    return one.invoice.copyWith(
        status: InvoiceStatus.confirmed,
        paidAmount: one.received - one.paid.last.$2);
  }

  @override
  Future<Invoice?> deleteInvoice(String id) async {
    final one = shop.byId(id)!;
    shop.sent.add('elimina ${one.n}');
    return shop.withHistory.contains(one.n)
        ? one.invoice.copyWith(status: InvoiceStatus.cancelled)
        : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Methods extends ChangeNotifier implements PaymentMethodService {
  @override
  List<PaymentMethod> get incomingPaymentMethods => [
        for (final (code, name, tax) in const [
          ('cash', 'Efectivo', TaxTreatment.noTax),
          ('card_debit', 'Tarjeta de débito', TaxTreatment.taxIncluded),
          ('transfer', 'Transferencia', TaxTreatment.noTax),
        ])
          PaymentMethod(
            id: code,
            tenantId: shopTenant,
            code: code,
            name: name,
            accountId: 'caja',
            defaultTaxTreatment: tax,
          ),
      ];

  @override
  Future<void> loadPaymentMethods({bool forceRefresh = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db extends DatabaseService {
  _Db(this.shop);
  final InvoiceShop shop;

  @override
  SupabaseClient get supabase => Supabase.instance.client;

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    if (functionName != 'sales_invoice_page_v1') throw StateError(functionName);
    return shop.list(params!['p_query'] as Map<String, dynamic>);
  }

  @override
  Future<Map<String, dynamic>?> selectById(String table, String id,
          {String? selectColumns}) async =>
      null;
}

class _Customers extends ChangeNotifier implements CustomerService {
  _Customers(this.shop);
  final InvoiceShop shop;

  @override
  Future<Customer?> getCustomerById(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Inventory extends ChangeNotifier implements InventoryService {
  @override
  List<Product> get products => const [];

  @override
  Future<List<Product>> loadProductPreviewPage(
          {required int page, int pageSize = 50, bool reset = false}) async =>
      const [];

  @override
  Future<List<Product>> getProductsByIds(Iterable<String> ids,
          {bool forceRefresh = false}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bikeshop extends ChangeNotifier implements BikeshopService {
  @override
  Future<List<MechanicJobBike>> getJobBikes(String jobId,
          {bool forceRefresh = false}) async =>
      [
        MechanicJobBike(
          id: 'e0000000-0000-4000-8000-000000000009',
          tenantId: shopTenant,
          jobId: jobId,
          bikeId: 'e1000000-0000-4000-8000-000000000001',
          bike: Bike(
            id: 'e1000000-0000-4000-8000-000000000001',
            tenantId: shopTenant,
            customerId: 'd0000000-0000-4000-8000-000000000001',
            brand: 'Trek',
            model: 'Marlin 5',
          ),
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Messaging implements MessagingService {
  @override
  String? get currentUserId => _user;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('sin mensajes');
}

InvoiceShop? _shop;

/// La pantalla de siempre pide letras por nombre que una prueba no tiene, y en
/// la captura salían como cajas.
Future<void> loadInvoiceShopLetters() async {
  final barlow = await rootBundle.load('assets/fonts/Barlow-Medium.ttf');
  for (final family in const ['monospace', 'FlutterTest', 'Ahem']) {
    await (FontLoader(family)..addFont(Future.value(barlow))).load();
  }
}

/// En un `setUpAll`: la sesión inventada, con una sola red falsa para el archivo.
Future<void> prepareInvoiceShop() async {
  SharedPreferences.setMockInitialValues({});
  // Quién es y de qué taller se pregunta una vez y queda sabido.
  _shop = InvoiceShop();
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'test-anon-key',
    httpClient: MockClient((request) =>
        _shop?.answer(request) ??
        Future.value(http.Response('[]', 200, request: request))),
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
  // Los avisos en vivo y el contador del correo son uno para toda la app y dejan
  // un reloj andando: parten aquí, fuera del reloj de cada prueba.
  ListReader(_Db(InvoiceShop()), TenantService())
      .watch({'sales_invoices'}).listen((_) {});
  MailTodayBadge.instance.ensureStarted();
  await Future<void>.delayed(const Duration(milliseconds: 200));
}

/// Abre la página de verdad en [location] con el taller inventado.
Future<InvoiceShop> openInvoiceShop(
  WidgetTester tester,
  String location, {
  Size size = const Size(1360, 860),
  Brightness brightness = Brightness.light,
  void Function(InvoiceShop shop)? prepare,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final shop = _shop = InvoiceShop();
  prepare?.call(shop);
  final manager = WorkspaceManager(sessionIdentity: 'invoice-shop');
  final workspace = manager.activeWorkspace!
    ..isPinned = true
    ..pinnedRouteRoot = '/sales/invoices';
  Widget other(BuildContext context, GoRouterState state) {
    shop.opened.add('${state.uri}');
    return Scaffold(
      body: TextButton(
          onPressed: () => context.canPop() ? context.pop() : null,
          child: Text('Otra: ${state.uri.path}')),
    );
  }

  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
          path: '/sales/invoices', builder: (_, __) => const InvoiceListPage()),
      GoRoute(path: '/sales/invoices/new', builder: other),
      GoRoute(
          path: '/sales/invoices/:id',
          builder: (_, state) =>
              InvoiceFormPage(invoiceId: state.pathParameters['id'])),
      GoRoute(path: '/sales/invoices/:id/payment', builder: other),
      GoRoute(
          path: '/sales/invoices/:id/edit',
          builder: (_, state) =>
              InvoiceFormPage(invoiceId: state.pathParameters['id'])),
      GoRoute(path: '/sales/payments', builder: other),
      GoRoute(path: '/clientes/:id', builder: other),
      GoRoute(path: '/taller/pegas/:id', builder: other),
      GoRoute(path: '/website/orders', builder: other),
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
      ChangeNotifierProvider<DatabaseService>(create: (_) => _Db(shop)),
      ChangeNotifierProvider<SalesService>(create: (_) => _Sales(shop)),
      ChangeNotifierProvider<PaymentMethodService>(create: (_) => _Methods()),
      ChangeNotifierProvider<CustomerService>(create: (_) => _Customers(shop)),
      ChangeNotifierProvider<InventoryService>(create: (_) => _Inventory()),
      ChangeNotifierProvider<BikeshopService>(create: (_) => _Bikeshop()),
      Provider<MessagingService>(create: (_) => _Messaging()),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      locale: const Locale('es', 'CL'),
      supportedLocales: const [Locale('es', 'CL')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.resolve(
          preset: AppearancePresets.all.first, brightness: brightness),
    ),
  ));
  await settleInvoiceShop(tester);
  return shop;
}

/// Lo que llega de la red falsa llega fuera del reloj de la prueba.
Future<void> settleInvoiceShop(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Cierra la página y deja pasar lo que tenía programado.
Future<void> closeInvoiceShop(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(Supabase.instance.client.removeAllChannels);
  await tester.pump(const Duration(seconds: 30));
}
