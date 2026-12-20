import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'authority_scoped_cache.dart';
import 'database_service.dart';
import 'tenant_service.dart';
import 'tenant_table_changes.dart';

/// A screen owns this reader and its compatibility data. Never put a page
/// into a service cache whose consumers expect complete records.
class ListReader {
  ListReader(this._db, this._tenant, {TenantTableChanges? changes})
      : _changes = changes ?? TenantTableChanges.instance;
  final TenantTableChanges _changes;

  final DatabaseService _db;
  final TenantService _tenant;
  final _scope = AuthorityCacheScope();
  final _fallback = <(String, String), Future<List<Map<String, dynamic>>>>{};

  static bool missing(Object error) =>
      error is PostgrestException &&
      (error.code == 'PGRST202' || error.code == '42883');

  Future<AuthorityCacheLease> _lease() async {
    final user = _tenant.currentAuthUserId;
    final tenant = await _tenant.getTenantId();
    if (user != _tenant.currentAuthUserId) {
      throw const AuthorityScopeChangedException();
    }
    final binding = _scope.resolve(userId: user, tenantId: tenant);
    if (binding.didChange) invalidate();
    final lease = _scope.capture();
    if (!binding.isAccepted || lease == null) {
      throw const AuthorityScopeChangedException();
    }
    return lease;
  }

  Future<void> _check(AuthorityCacheLease lease, List<dynamic> rows) async {
    await _lease();
    if (!_scope.owns(lease) ||
        rows.any((row) => row['tenant_id'] != lease.scope.tenantId)) {
      throw const AuthorityScopeChangedException();
    }
  }

  Future<Map<String, dynamic>> read(
      String rpc, Map<String, dynamic> query) async {
    final lease = await _lease();
    final raw = await _db.rpc(rpc, params: {'p_query': query});
    final response = Map<String, dynamic>.from(raw as Map);
    if (response['tenant_id'] != lease.scope.tenantId) {
      throw const AuthorityScopeChangedException();
    }
    await _check(lease, response['rows'] as List);
    return response;
  }

  void invalidate() => _fallback.clear();

  /// Explicit complete projections and the legacy fallback. Unique order
  /// even when all the names or issue dates are identical.
  Future<List<Map<String, dynamic>>> readAll(String table,
      {required String columns}) async {
    final lease = await _lease();
    final key = (table, columns);
    final load = _fallback[key] ??= _db.select(table,
        where: 'tenant_id=${lease.scope.tenantId}',
        selectColumns: columns,
        orderBy: 'id',
        fetchAll: true);
    try {
      final rows = await load;
      await _check(lease, rows);
      return rows;
    } catch (_) {
      if (identical(_fallback[key], load)) _fallback.remove(key);
      rethrow;
    }
  }

  Stream<String> watch(Set<String> tables) {
    late final StreamController<String> stream;
    final subscriptions = <TenantTableChangeSubscription>[];
    Future<void> start() async {
      try {
        final lease = await _lease();
        bool active() =>
            stream.hasListener &&
            _scope.owns(lease) &&
            _tenant.currentAuthUserId == lease.scope.userId;
        for (final table in tables) {
          if (!active()) return;
          void changed() {
            if (!active()) return;
            invalidate();
            stream.add(table);
          }

          final sub = await _changes.listen(
            client: _db.supabase,
            tenantId: lease.scope.tenantId,
            table: table,
            readRows: false,
            onChange: (_) => changed(),
            onReload: changed,
          );
          if (!active()) {
            await sub.unsubscribe();
            return;
          }
          subscriptions.add(sub);
        }
      } catch (error) {
        if (kDebugMode && stream.hasListener) debugPrint('List watch: $error');
      }
    }

    stream = StreamController<String>(
      onListen: () => unawaited(start()),
      onCancel: () async {
        await Future.wait(subscriptions.map((sub) => sub.unsubscribe()));
      },
    );
    return stream.stream;
  }
}
