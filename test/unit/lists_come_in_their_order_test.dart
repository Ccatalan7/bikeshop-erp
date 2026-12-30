import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/inventory/services/category_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_credit_note_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_supplier_return_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_credit_note_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// Hasta el 2026-12-30 estas listas llegaban al revés. La que importaba más: el
/// diálogo del reembolso parte con el primer medio de pago de la lista, y le
/// llegaba el último, así que devolverle a un cliente proponía la tarjeta y no
/// el efectivo.
void main() {
  /// Las filas de cada tabla, revueltas: la base las entrega como se le piden.
  late Map<String, List<Map<String, dynamic>>> tables;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'local',
      httpClient: MockClient((request) async {
        final rows = [...?tables[request.url.pathSegments.last]];
        final order = request.url.queryParameters['order'];
        if (order != null) rows.sort((a, b) => _compare(a, b, order));
        return http.Response(jsonEncode(rows), 200,
            request: request,
            headers: const {'content-type': 'application/json; charset=utf-8'});
      }),
    );
  });

  test('un reembolso parte con el primer medio de pago del taller', () async {
    tables = {
      'payment_methods': [
        {'id': 'm-3', 'name': 'Cheque', 'sort_order': 3},
        {'id': 'm-1', 'name': 'Efectivo', 'sort_order': 1},
        {'id': 'm-4', 'name': 'Tarjeta', 'sort_order': 4},
        {'id': 'm-2', 'name': 'Transferencia', 'sort_order': 2},
      ],
    };
    const inOrder = ['Efectivo', 'Transferencia', 'Cheque', 'Tarjeta'];

    final toCustomer = await SalesCreditNoteService().getRefundPaymentMethods();
    expect([for (final method in toCustomer) method.name], inOrder);

    final fromSupplier =
        await PurchaseCreditNoteService().getRefundPaymentMethods();
    expect([for (final method in fromSupplier) method.name], inOrder);
  });

  test('las líneas salen en el orden del documento', () async {
    Map<String, dynamic> line(int index, String name) => {
          'id': 'l-$index',
          'receipt_id': 'r-1',
          'source_line_index': index,
          'source_line_key': 'k-$index',
          'product_name': name,
          'accepted_quantity': 1,
        };
    final lines = [
      line(2, 'Cadena'),
      line(0, 'Pastillas'),
      line(1, 'Cámara'),
    ];
    tables = {
      'sales_credit_note_line_balance_view': lines,
      'purchase_credit_note_line_balance_view': lines,
      'purchase_credit_note_lines': lines,
      'purchase_receipts': [
        {'id': 'r-1', 'receipt_number': 'REC-1', 'received_at': '2026-12-01'},
      ],
      'purchase_receipt_lines': lines,
    };
    const inOrder = ['Pastillas', 'Cámara', 'Cadena'];

    final sold = await SalesCreditNoteService().getLineBalances('f-1');
    expect([for (final line in sold) line.productName], inOrder);

    final bought = await PurchaseCreditNoteService().getLineBalances('f-1');
    expect([for (final line in bought) line.productName], inOrder);

    final credited = await PurchaseCreditNoteService().getLines('n-1');
    expect([for (final line in credited) line.productName], inOrder);

    final returnable =
        await PurchaseSupplierReturnService().getReturnableReceipts('f-1');
    expect(
      [for (final line in returnable.single.lines) line.productName],
      inOrder,
    );
  });

  // El editor del sitio crea con esta lista los enlaces de un menú: lo que
  // llega al revés queda guardado al revés en la tienda.
  test('las subcategorías van por su orden y después de la A a la Z', () async {
    tables = {
      'product_categories': [
        {'id': 'c-3', 'name': 'Rotores', 'sort_order': 0, 'level': 1},
        {'id': 'c-1', 'name': 'Adaptadores', 'sort_order': 0, 'level': 1},
        {'id': 'c-4', 'name': 'Accesorios', 'sort_order': 9, 'level': 1},
        {'id': 'c-2', 'name': 'Pastillas', 'sort_order': 0, 'level': 1},
      ],
    };
    final tenants = TenantService.testing(
      currentUserId: () => 'user',
      profileLookup: (_) async => [
        {'tenant_id': 'shop'}
      ],
    );
    final categories =
        CategoryService(DatabaseService(tenantService: tenants), tenants);
    addTearDown(categories.dispose);

    final inside = await categories.getSubcategories('frenos');
    expect(
      [for (final category in inside) category.name],
      ['Adaptadores', 'Pastillas', 'Rotores', 'Accesorios'],
    );
  });
}

/// Compara dos filas como lo pide `order=a.asc.nullslast,b.desc.nullslast`.
int _compare(Map<String, dynamic> a, Map<String, dynamic> b, String order) {
  for (final term in order.split(',')) {
    final [column, direction, ...] = term.split('.');
    final result = (a[column] as Comparable<Object?>).compareTo(b[column]);
    if (result != 0) return direction == 'asc' ? result : -result;
  }
  return 0;
}
