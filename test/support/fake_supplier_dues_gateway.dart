import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';

/// La base de «Lo que nos debe un proveedor» en una prueba: contesta como
/// `supplier_dues_v1`, `supplier_due_close_v1` (20261229020000) y
/// `supplier_quote_drop_v1` (20261229150000).
class FakeSupplierDuesGateway extends SupplierDuesGateway {
  FakeSupplierDuesGateway(this.rows,
      {this.money = true, this.quotes = const [], this.advances = const []});

  List<Map<String, Object?>> rows;
  List<Map<String, Object?>> quotes;
  List<Map<String, Object?>> advances;
  final List<String> dropped = [];
  final Map<String, Map<String, Object?>> _droppedRows = {};
  bool money;
  String? tenant = 'taller';
  Object? failure;
  int loads = 0;
  final List<String> ended = [];
  final List<String> watched = [];
  final Map<String, Map<String, Object?>> _closed = {};

  /// Las que ya no se deshacen: entraron al stock.
  final Set<String> final_ = {};
  VoidCallback? changed;

  @override
  String? get tenantId => tenant;

  @override
  Future<SupplierDuesRead?> load() async {
    loads++;
    if (failure case final failure?) throw failure;
    return (
      dues: SupplierDue.listFrom(rows),
      quotes: SupplierQuote.listFrom(quotes),
      advances: SupplierAdvance.listFrom(advances),
      money: money,
    );
  }

  @override
  Future<List<SupplierQuote>> dropQuote(String quoteId,
      {bool back = false}) async {
    if (failure case final failure?) throw failure;
    dropped.add('$quoteId ${back ? 'back' : 'drop'}');
    if (back) {
      if (_droppedRows.remove(quoteId) case final row?) {
        quotes = [...quotes, row];
      }
    } else {
      _droppedRows[quoteId] = quotes.firstWhere((row) => row['id'] == quoteId);
      quotes = [
        for (final row in quotes)
          if (row['id'] != quoteId) row,
      ];
    }
    return SupplierQuote.listFrom(quotes);
  }

  @override
  Future<List<SupplierDue>> end(String dueId, SupplierDueEnd how) async {
    if (failure case final failure?) throw failure;
    ended.add('$dueId ${how.code}');
    if (how == SupplierDueEnd.open) {
      if (_closed[dueId] case final row? when !final_.contains(dueId)) {
        rows = [...rows, row];
        _closed.remove(dueId);
      }
    } else {
      final row = rows.firstWhere((row) => row['id'] == dueId);
      _closed[dueId] = row;
      rows = [
        for (final other in rows)
          if (other['id'] != dueId) other,
      ];
    }
    final supplier = (_closed[dueId] ??
        rows.firstWhere((row) => row['id'] == dueId))['supplier_id'];
    return SupplierDue.listFrom([
      for (final row in rows)
        if (row['supplier_id'] == supplier) row,
    ]);
  }

  @override
  Future<AsyncCallback> watch(String tenantId, VoidCallback refresh) async {
    watched.add(tenantId);
    changed = refresh;
    return () async => watched.remove(tenantId);
  }
}

/// Plata a favor, como la entrega la base.
Map<String, Object?> dueMoney(
  String id, {
  int? amount = 6000,
  String supplier = 'norte',
  String state = 'open',
  String? invoice = '9001',
  String? quote = 'te quedan \$6.000 a favor',
  String? item,
  String? official,
  bool lacks = false,
  bool discounted = false,
}) =>
    {
      'id': id,
      'supplier_id': supplier,
      'supplier': 'Distribuidora Norte',
      'kind': 'money',
      'state': state,
      'amount': amount,
      'item': item,
      'reason': 'missing',
      'since': '2026-12-01T15:00:00Z',
      'quote': quote,
      'official': official,
      'lacks_document': lacks,
      'discounted': discounted,
      if (invoice != null) 'invoice': {'id': 'compra-$id', 'number': invoice},
    };

/// Una pieza por mandar.
Map<String, Object?> duePiece(
  String id,
  String item, {
  int quantity = 1,
  String supplier = 'norte',
  String reason = 'missing',
  String? invoice = '9002',
}) =>
    {
      'id': id,
      'supplier_id': supplier,
      'supplier': 'Distribuidora Norte',
      'kind': 'goods',
      'state': 'open',
      'item': item,
      'quantity': quantity,
      'reason': reason,
      'since': '2026-12-05T15:00:00Z',
      if (invoice != null) 'invoice': {'id': 'compra-$id', 'number': invoice},
    };

/// Una cotización que mandó por el chat.
Map<String, Object?> supplierQuote(
  String id, {
  String supplier = 'norte',
  String? ref = '400123',
  int total = 63760,
  bool detailed = true,
  bool paid = false,
  int asked = 7,
  int? orderTotal,
  List<Map<String, Object?>> missing = const [],
  List<Map<String, Object?>> less = const [],
  List<Map<String, Object?>> extra = const [],
  List<Map<String, Object?>> raised = const [],
  bool noted = false,
}) =>
    {
      'id': id,
      'supplier_id': supplier,
      'supplier': 'Distribuidora Norte',
      'ref': ref,
      'at': '2026-12-29T14:10:00Z',
      'total': total,
      'detailed': detailed,
      if (paid) 'paid': true,
      if (noted) 'noted': true,
      'asked': asked,
      if (orderTotal != null) 'order_total': orderTotal,
      if (missing.isNotEmpty) 'missing': missing,
      if (less.isNotEmpty) 'less': less,
      if (extra.isNotEmpty) 'extra': extra,
      if (raised.isNotEmpty) 'raised': raised,
    };
