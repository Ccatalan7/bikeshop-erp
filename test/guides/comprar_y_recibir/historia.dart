// «Comprar y recibir»: un pedido a un proveedor, desde que falta algo hasta que
// entra al stock. El proveedor, su vendedor, los productos y los montos son
// inventados.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_service.dart';
import 'package:vinabike_erp/shared/models/supplier.dart';

import '../../support/fake_stock_needs_service.dart';
import '../../support/fake_supplier_box_service.dart';
import '../../support/fake_supplier_dues_gateway.dart';
import '../../support/frame_capture.dart';
import '../../support/guide_chats.dart';
import '../../support/guide_screens.dart';
import '../../support/silent_realtime.dart';

const folder = 'comprar-y-recibir';
const guide = GuideScreens(folder);

/// Su chat y su ficha, como los nombra [FakeStockNeedsService.suppliers].
const supplier = 'Distribuidora Norte';
const chat = 'chat-norte';

const tube27 = 'Cámara 27.5, válvula auto';
const tube29 = 'Cámara 29, válvula francesa';
const cassette = 'Cassette de 9 v';

Future<void> prepare() async {
  await prepareFrameCapture();
  SharedPreferences.setMockInitialValues({});
  await initializeDateFormatting('es_CL');
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'guia',
    authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(), autoRefreshToken: false),
    realtimeClientOptions: silentRealtimeOptions,
    httpClient: MockClient((request) async => http.Response(
          jsonEncode(const <Object?>[]),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        )),
  );
}

/// Lo que falta de ese proveedor: \$40.000 más IVA.
List<Map<String, Object?>> needs() => [
      _coded(
          'CAM-275',
          FakeStockNeedsService.need('camara:27.5:auto', tube27,
              product: 'Cámara 27.5 x 1.75/2.40 válvula auto',
              state: 'none',
              perMonth: 3.7,
              have: 0,
              suggest: 8)),
      _coded(
          'CAM-29F',
          FakeStockNeedsService.need('camara:29:francesa', tube29,
              product: 'Cámara 29 x 1.95/2.25 válvula francesa',
              state: 'low',
              perMonth: 2.2,
              have: 2,
              suggest: 3)),
      _coded(
          'CAS-9',
          FakeStockNeedsService.need('cassette:9', cassette,
              product: 'Cassette 9 velocidades 11-36',
              family: 'Transmisión',
              state: 'none',
              perMonth: 0.6,
              have: 0,
              suggest: 1,
              cost: 12500)),
    ];

/// Con el código que tendría en el ERP.
Map<String, Object?> _coded(String sku, Map<String, Object?> need) => {
      ...need,
      'buy': {...need['buy']! as Map<String, Object?>, 'sku': sku},
      'products': [
        for (final product in need['products']! as List)
          {...(product as Map).cast<String, Object?>(), 'sku': sku},
      ],
    };

const total = 47600;

const buyKey = 'stock:buy:norte:semana';
Map<String, Object?> buyRow() => {
      'key': buyKey,
      'kind': 'stock_buy',
      'group': 'first',
      'count': 3,
      'net': 40000,
      'payable': total,
      'needs': const <Object?>[],
      'turn': {
        'supplier_id': 'norte',
        'supplier': supplier,
        'gone': 2,
        'units': 12,
        'days': 32,
        'every_days': 30,
        'last_on': '2026-11-28',
      },
    };

Map<String, Object?> arrivedRow() => {
      'key': 'order:pedido:enter',
      'kind': 'order_enter',
      'group': 'first',
      'order': {
        'id': 'pedido',
        'supplier': supplier,
        'arrived_at': today(const Duration(minutes: 35)).toIso8601String(),
        'lines': 3,
        'total': total,
        'waiting': [
          {'who': 'Benjamín', 'number': 'PG-00851'},
        ],
      },
    };

/// Una fila de otra cosa, para que se vea dónde sale la del proveedor.
Map<String, Object?> pickupRow() {
  final comes = todayAt(17, 30).toIso8601String();
  return {
    'key': 'job:renata:job_pickup',
    'kind': 'job_pickup',
    'group': 'pickup',
    'customer': {'id': 'cliente-renata', 'name': 'Renata Lobos'},
    'conversation_id': 'renata',
    'job': {
      'id': 'job-renata',
      'number': 'PG-00839',
      'bike': 'Trek FX 2',
      'balance': 32000,
    },
    'visit': {'from': comes, 'to': comes, 'purpose': 'pickup'},
  };
}

/// El chat del proveedor. [quoted]: ya contestó con su cotización.
Talk talk({bool quoted = false, bool arrived = false}) => Talk(
      chat,
      supplier,
      isSupplier: true,
      hint: const ConversationContextHint(
          supplierId: 'norte', supplierName: supplier),
      lines: [
        if (!quoted && !arrived) ...[
          answered('Llegó todo bien, gracias!', daysAgo(1, 12, 40)),
          said('Hola! Necesitan algo esta semana?',
              today(const Duration(minutes: 25))),
        ],
        if (quoted) ...[
          answered('Hola Alex! Te dejo el pedido de la semana',
              today(const Duration(minutes: 50))),
          said('Hola! Te mando la cotización',
              today(const Duration(minutes: 12))),
        ],
        if (arrived) ...[
          said('Hoy les debería llegar la caja', yesterdayAt(16, 10)),
          answered('Gracias! Te aviso cuando la revise',
              yesterdayAt(16, 10).add(const Duration(minutes: 4))),
        ],
      ],
    );

/// Lo que el panel de proveedores lee de Compras: a quién se le compra.
class _Purchases extends ChangeNotifier implements PurchaseService {
  static final _suppliers = [
    Supplier(
      id: 'norte',
      tenantId: 'taller',
      name: supplier,
      phone: '+56900000001',
      salesRepName: 'Alex',
      createdAt: DateTime.utc(2025),
      updatedAt: DateTime.utc(2025),
    ),
  ];

  @override
  bool get hasSuppliersCache => true;

  @override
  bool get hasListInvoicesCache => true;

  @override
  List<Supplier> get cachedSuppliers => _suppliers;

  @override
  List<PurchaseInvoice> get cachedListInvoices => const [];

  @override
  Future<List<Supplier>> getSuppliers(
          {bool forceRefresh = false, bool activeOnly = false}) async =>
      _suppliers;

  @override
  Future<List<PurchaseInvoice>> getPurchaseInvoicesForList(
          {bool forceRefresh = false}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<InheritedProvider<Object?>> supplierProviders(Chats chats) => [
      ...chatProviders(chats),
      ChangeNotifierProvider<PurchaseService>(create: (_) => _Purchases()),
    ];

/// Contestó, y una cosa no aparece.
Map<String, Object?> quote() => {
      ...supplierQuote('cotizacion',
          ref: '4123',
          total: 38675,
          asked: 3,
          missing: [
            {'name': tube29, 'quantity': 3}
          ],
          raised: [
            {'name': cassette, 'was': 11900, 'now': 12500}
          ]),
      'at': today(const Duration(minutes: 12)).toIso8601String(),
    };

/// Miércoles 30 de diciembre de 2026, a mediodía en el taller.
final boxNow = DateTime.utc(2026, 12, 30, 15);

/// La caja del pedido, pagada, y las que se ven en Compras.
class Boxes extends FakeSupplierBoxService {
  static const _tube27 = SupplierBoxProduct(
      id: 'camara-27', name: tube27, sku: 'CAM-275', stock: 0, cost: 2500);
  static const _tube29 = SupplierBoxProduct(
      id: 'camara-29', name: tube29, sku: 'CAM-29F', stock: 2, cost: 2500);
  static const _cassette = SupplierBoxProduct(
      id: 'cassette-9', name: cassette, sku: 'CAS-9', stock: 0, cost: 12500);

  Boxes() {
    box1 = SupplierBox(
      id: FakeSupplierBoxService.first,
      supplierId: 'norte',
      supplier: supplier,
      chatId: chat,
      orderedAt: DateTime.utc(2026, 12, 23, 15),
      arrivedAt: DateTime.utc(2026, 12, 30, 14),
      net: 40000,
      total: total,
      isReady: true,
      paid: (on: DateTime.utc(2026, 12, 24), amount: total),
      lines: const [
        SupplierBoxLine(
            id: 'l1',
            code: '275175',
            description: tube27,
            quantity: 8,
            unit: 2500,
            product: _tube27),
        SupplierBoxLine(
            id: 'l2',
            code: '290175',
            description: tube29,
            quantity: 3,
            unit: 2500,
            product: _tube29),
        SupplierBoxLine(
            id: 'l3',
            code: '911362',
            description: cassette,
            quantity: 1,
            unit: 12500,
            product: _cassette),
      ],
    );
    here = [
      SupplierBoxArrived(
        id: FakeSupplierBoxService.first,
        supplier: supplier,
        arrivedAt: DateTime.utc(2026, 12, 30, 14),
        total: total,
        lines: 3,
      ),
    ];
    coming = [
      SupplierBoxComing(
        id: 'en-camino',
        supplier: 'Repuestos Andinos',
        orderedAt: DateTime.utc(2026, 12, 28, 15),
        arrivesOn: DateTime.utc(2027, 1, 5),
        total: 86000,
        lines: 9,
      ),
    ];
    jobsWaiting = const [
      SupplierBoxJob(
        id: 'job-benjamin',
        number: 'PG-00851',
        who: 'Benjamín',
        products: [cassette],
      ),
    ];
  }

  @override
  Future<SupplierBoxEntered> receive({
    required String orderId,
    required List<SupplierBoxCheck> lines,
    required SupplierBoxPaper paper,
  }) async {
    final entered =
        await super.receive(orderId: orderId, lines: lines, paper: paper);
    const products = [_tube27, _tube29, _cassette];
    return SupplierBoxEntered(
      purchaseId: entered.purchaseId,
      number: entered.number,
      total: entered.total,
      units: entered.units,
      missing: entered.missing,
      products: [
        for (final check in lines)
          for (final product in products)
            if (product.id == check.productId && check.arrived > 0)
              SupplierBoxStock(
                id: product.id,
                name: product.name,
                before: product.stock,
                after: product.stock + check.arrived,
              ),
      ],
    );
  }
}
