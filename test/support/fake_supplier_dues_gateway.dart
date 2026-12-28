import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';

/// La base de «Lo que nos debe un proveedor» en una prueba: contesta como
/// `supplier_dues_v1` y `supplier_due_close_v1` (20261229020000).
class FakeSupplierDuesGateway extends SupplierDuesGateway {
  FakeSupplierDuesGateway(this.rows, {this.money = true});

  List<Map<String, Object?>> rows;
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
    return (dues: SupplierDue.listFrom(rows), money: money);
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
