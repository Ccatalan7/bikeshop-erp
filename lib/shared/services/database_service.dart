import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'query_performance_service.dart';
import 'tenant_service.dart';

class DatabaseService extends ChangeNotifier {
  DatabaseService({SupabaseClient? client, TenantService? tenantService})
      : _client = client ?? Supabase.instance.client,
        _tenantServiceOverride = tenantService;

  final SupabaseClient _client;
  final TenantService? _tenantServiceOverride;

  SupabaseClient get supabase => _client;

  TenantService get _tenantService => _tenantServiceOverride ?? TenantService();

  // Tables that should NOT have tenant_id auto-injected
  static const _excludedTables = {
    'tenants',
    'user_profiles',
    'reserved_subdomains',
    'user_invitations',
  };

  /// Tables whose rows without a tenant (`tenant_id is null`) every shop
  /// reads: 138 global brands and «Gastos Varios» (measured 2026-10-30).
  static const _sharedRowTables = {
    'product_brands',
    'expense_categories',
  };

  /// Automatically injects tenant_id for multi-tenant tables
  Future<void> _injectTenantId(
      String table, Map<String, dynamic> payload) async {
    // Skip if table is excluded from multi-tenancy
    if (_excludedTables.contains(table)) {
      return;
    }

    // Check if tenant_id already exists and is valid (not placeholder)
    final existingTenantId = payload['tenant_id'];
    final isPlaceholder = existingTenantId == null ||
        existingTenantId == '' ||
        existingTenantId == '00000000-0000-0000-0000-000000000000';

    // Skip injection if valid tenant_id already exists
    if (payload.containsKey('tenant_id') && !isPlaceholder) {
      return;
    }

    try {
      // Get tenant_id from current user's profile
      final userId = _client.auth.currentUser?.id;
      if (userId == null) {
        debugPrint('⚠️ No authenticated user - cannot inject tenant_id');
        return;
      }

      final profileResponse = await _client
          .from('user_profiles')
          .select('tenant_id')
          .eq('user_id', userId)
          .maybeSingle();

      if (profileResponse != null && profileResponse['tenant_id'] != null) {
        payload['tenant_id'] = profileResponse['tenant_id'];
        debugPrint(
            '✅ Auto-injected tenant_id: ${payload['tenant_id']} into $table');
      } else {
        debugPrint('⚠️ User has no tenant_id in user_profiles');
      }
    } catch (e) {
      debugPrint('⚠️ Failed to inject tenant_id: $e');
      // Don't rethrow - let RLS handle the error
    }
  }

  // Generic CRUD operations
  Future<List<Map<String, dynamic>>> select(
    String table, {
    String? selectColumns,
    String? where,
    List<String>? whereIn,
    String? orderBy,
    bool descending = false,
    int? limit,

    /// Fila desde la que empezar. Con [limit] forma una página real, así una
    /// lista larga puede traer "los siguientes N" en vez de subir el tope y
    /// recargar todo de nuevo.
    int? offset,
    bool fetchAll = false, // New parameter to fetch all records with pagination
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      if (kDebugMode) {
        debugPrint(
            '🔍 DB Query: $table | where: $where | whereIn: ${whereIn?.length} items | orderBy: $orderBy | limit: $limit | fetchAll: $fetchAll');
      }

      // If fetchAll is true and no explicit limit, use pagination to get ALL records
      if (fetchAll && limit == null) {
        return await _selectWithPagination(
          table,
          selectColumns: selectColumns,
          where: where,
          whereIn: whereIn,
          orderBy: orderBy,
          descending: descending,
        );
      }

      // Use dynamic to handle different builder types in the chain
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);

      // Handle simple WHERE clause
      if (where != null && where.contains('=')) {
        final parts = where.split('=');
        final field = parts[0].trim();
        final rawValue = parts.sublist(1).join('=').trim();
        // Parse numeric values properly for integer columns
        final dynamic value = int.tryParse(rawValue) ??
            double.tryParse(rawValue) ??
            (rawValue == 'true'
                ? true
                : rawValue == 'false'
                    ? false
                    : rawValue);
        query = query.eq(field, value);
      }

      // Handle WHERE IN clause
      if (where != null && whereIn != null && whereIn.isNotEmpty) {
        query = query.inFilter(where, whereIn);
      }

      if (_readsById(where)) {
        query = _scopedRead(query, table, await _tenantIdForRead(table));
      }

      // Handle ORDER BY
      if (orderBy != null) {
        query = query.order(orderBy, ascending: !descending);
      }

      // Handle LIMIT / OFFSET
      if (offset != null && offset > 0 && limit != null) {
        query = query.range(offset, offset + limit - 1);
      } else if (limit != null) {
        query = query.limit(limit);
      }

      final data = await query;

      stopwatch.stop();

      if (kDebugMode) {
        debugPrint(
            '✅ DB Result: ${data == null ? "NULL" : (data as List).length} rows from $table');
      }

      if (data == null) {
        _recordReadMetric(
          label: table,
          operation: 'select',
          rowCount: 0,
          data: const [],
          durationMs: stopwatch.elapsedMilliseconds,
        );
        return [];
      }

      final listData = data as List;

      _recordReadMetric(
        label: table,
        operation: 'select',
        rowCount: listData.length,
        data: data,
        durationMs: stopwatch.elapsedMilliseconds,
      );

      return listData
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('❌ Database select error on $table: $e');
      }
      rethrow;
    }
  }

  // Private helper for pagination (fetches all records in batches)
  Future<List<Map<String, dynamic>>> _selectWithPagination(
    String table, {
    String? selectColumns,
    String? where,
    List<String>? whereIn,
    String? orderBy,
    bool descending = false,
  }) async {
    const int batchSize = 1000;
    int offset = 0;
    List<Map<String, dynamic>> allRecords = [];
    final stopwatch = Stopwatch()..start();

    if (kDebugMode) {
      debugPrint(
          '📄 Starting paginated fetch for $table (batch size: $batchSize)');
    }

    while (true) {
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);

      // Apply filters
      if (where != null && where.contains('=')) {
        final parts = where.split('=');
        final field = parts[0].trim();
        final value = parts.sublist(1).join('=').trim();
        query = query.eq(field, value);
      }

      if (where != null && whereIn != null && whereIn.isNotEmpty) {
        query = query.inFilter(where, whereIn);
      }

      if (_readsById(where)) {
        query = _scopedRead(query, table, await _tenantIdForRead(table));
      }

      // Apply ordering
      if (orderBy != null) {
        query = query.order(orderBy, ascending: !descending);
      }

      // Apply pagination
      query = query.range(offset, offset + batchSize - 1);

      final data = await query;
      if (data == null) {
        if (kDebugMode) {
          debugPrint('⚠️ DB returned null during pagination for $table');
        }
        break;
      }

      final listData = data as List;
      final batch =
          listData.map((row) => Map<String, dynamic>.from(row as Map)).toList();

      allRecords.addAll(batch);

      if (kDebugMode) {
        debugPrint(
            '📄 Fetched batch: ${batch.length} rows (total: ${allRecords.length})');
      }

      // If we got less than batchSize, we've reached the end
      if (batch.length < batchSize) {
        break;
      }

      offset += batchSize;
    }

    if (kDebugMode) {
      debugPrint(
          '✅ Completed paginated fetch for $table: ${allRecords.length} total rows');
    }

    stopwatch.stop();
    _recordReadMetric(
      label: table,
      operation: 'select_paginated',
      rowCount: allRecords.length,
      data: allRecords,
      durationMs: stopwatch.elapsedMilliseconds,
    );

    return allRecords;
  }

  /// Select records with specific pagination range (for UI pagination)
  Future<List<Map<String, dynamic>>> selectWithPagination(
    String table, {
    required int from,
    required int to,
    String? selectColumns,
    String? where,
    String? orderBy,
    bool descending = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);

      // The session tenant, like the other reads. [getTenantId] read
      // `user_profiles` once per page: 600 lookups in eight minutes on
      // 2026-12-05, while the catalog reloaded the inventory.
      query = _scopedRead(query, table, await _tenantIdForRead(table));

      // Apply additional filters
      if (where != null && where.contains('=')) {
        final parts = where.split('=');
        final field = parts[0].trim();
        final value = parts.sublist(1).join('=').trim();
        query = query.eq(field, value);
      }

      // Apply ordering
      if (orderBy != null) {
        query = query.order(orderBy, ascending: !descending);
      }

      // Apply range
      query = query.range(from, to);

      final data = await query as List;
      stopwatch.stop();
      _recordReadMetric(
        label: table,
        operation: 'select_range',
        rowCount: data.length,
        data: data,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return data.map((row) => Map<String, dynamic>.from(row as Map)).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('❌ Error in selectWithPagination: $e');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> selectById(
    String table,
    String id, {
    String? selectColumns,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);
      query = _scopedRead(
        query.eq('id', id),
        table,
        await _tenantIdForRead(table),
      );
      final data = await query.maybeSingle();
      stopwatch.stop();
      _recordReadMetric(
        label: table,
        operation: 'select_by_id',
        rowCount: data == null ? 0 : 1,
        data: data,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return data != null ? Map<String, dynamic>.from(data as Map) : null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database selectById error: $e');
      }
      rethrow;
    }
  }

  /// Tablas cuyas altas llevan su `id` desde el equipo.
  ///
  /// **Por qué (2026-11-04).** Con la conexión del taller cortándose, un alta
  /// que llegó pero cuya respuesta se perdió no se podía reintentar: dos envíos
  /// eran dos filas. Con el `id` puesto aquí, el reintento del transporte
  /// choca con su propia fila (409) y [insert] devuelve esa fila en vez de
  /// fallar (la reconoce leyéndola por su `id`: con RLS el choque no lo dice). Medido en producción ese día: en todas estas tablas `id` es la
  /// llave primaria, `uuid` con valor por defecto, y ningún disparador lo
  /// cambia (`bike_history` no existe como tabla y no está).
  ///
  /// Una tabla nueva entra sólo si cumple lo mismo: con `id bigint` o `text`
  /// el alta fallaría.
  static const Set<String> clientIdentityTables = {
    'accounts',
    'bike_brands',
    'bike_component_lifecycles',
    'bike_events',
    'bike_interventions',
    'bike_models',
    'bike_observations',
    'bikes',
    'customer_addresses',
    'customers',
    'expense_lines',
    'expense_payments',
    'expense_templates',
    'expenses',
    'job_statuses',
    'job_subjects',
    'loyalty',
    'mechanic_job_bikes',
    'mechanic_job_items',
    'mechanic_job_tasks',
    'mechanic_job_timeline',
    'product_brands',
    'products',
    'purchase_invoices',
    'purchase_payments',
    'reset_configurations',
    'sales_invoices',
    'sales_payments',
    'service_packages',
    'smart_purchase_list',
    'wheel_builds',
    'wheel_hubs',
    'wheel_rims',
    'wheel_spokes',
  };

  Future<Map<String, dynamic>> insert(String table, Map<String, dynamic> data,
      {bool applyTimestamps = true,
      String? selectColumns,
      String? recordId}) async {
    final outcome = await insertIdentified(
      table,
      data,
      applyTimestamps: applyTimestamps,
      selectColumns: selectColumns,
      recordId: recordId,
    );
    return outcome.row;
  }

  /// Como [insert], y dice si la fila ya estaba: un intento anterior con la
  /// misma identidad había llegado.
  ///
  /// [recordId] es la identidad que el dueño sostiene entre intentos (un
  /// formulario nuevo con borrador, ver `RecordIdentities`). Sin ella, las
  /// tablas de [clientIdentityTables] reciben una por llamada, que basta para
  /// los reintentos del transporte.
  Future<IdentifiedInsert> insertIdentified(
    String table,
    Map<String, dynamic> data, {
    bool applyTimestamps = true,
    String? selectColumns,
    String? recordId,
  }) async {
    try {
      final payload = Map<String, dynamic>.from(data);

      // ⚠️ CRITICAL: Auto-inject tenant_id for multi-tenant tables
      await _injectTenantId(table, payload);

      if (applyTimestamps) {
        _applyTimestamps(payload, isInsert: true);
      }
      final identity = _assignIdentity(table, payload, recordId);
      try {
        final mutation = _client.from(table).insert(payload);
        final result = selectColumns == null
            ? await mutation.select().single()
            : await mutation.select(selectColumns).single();
        notifyListeners();
        return IdentifiedInsert(Map<String, dynamic>.from(result as Map));
      } on PostgrestException catch (error) {
        // Un choque de llave única (23505) puede ser con la propia fila (el
        // intento anterior llegó) o con otra llave (el RUT). Con RLS el detalle
        // no dice cuál (Postgres oculta los valores): se lee la fila por su id.
        if (identity == null || error.code != '23505') rethrow;
        final existing =
            await selectById(table, identity, selectColumns: selectColumns);
        if (existing == null) rethrow;
        notifyListeners();
        return IdentifiedInsert(existing, alreadySaved: true);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database insert error: $e');
      }
      rethrow;
    }
  }

  /// La identidad que este alta puso (y que por eso reconoce como suya), o
  /// `null` si la fila trae la suya o la tabla no la acepta.
  static String? _assignIdentity(
    String table,
    Map<String, dynamic> payload,
    String? recordId,
  ) {
    final given = recordId?.trim();
    if (given != null && given.isNotEmpty) {
      payload['id'] = given;
      return given;
    }
    if (payload['id'] != null || !clientIdentityTables.contains(table)) {
      return null;
    }
    final id = const Uuid().v4();
    payload['id'] = id;
    return id;
  }

  Future<Map<String, dynamic>> update(
      String table, String id, Map<String, dynamic> data,
      {bool applyTimestamps = true, String? selectColumns}) async {
    try {
      final payload = Map<String, dynamic>.from(data);
      if (applyTimestamps) {
        _applyTimestamps(payload, isInsert: false);
      }
      final tenantId = await _tenantIdForWrite(table);
      var mutation = _client.from(table).update(payload).eq('id', id);
      if (tenantId != null) mutation = mutation.eq('tenant_id', tenantId);
      final result = selectColumns == null
          ? await mutation.select().single()
          : await mutation.select(selectColumns).single();
      notifyListeners();
      return Map<String, dynamic>.from(result as Map);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database update error: $e');
      }
      rethrow;
    }
  }

  Future<void> delete(String table, String id) async {
    try {
      final tenantId = await _tenantIdForWrite(table);
      var mutation = _client.from(table).delete().eq('id', id);
      if (tenantId != null) mutation = mutation.eq('tenant_id', tenantId);
      await mutation;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database delete error: $e');
      }
      rethrow;
    }
  }

  /// Delete records matching a where clause (e.g., 'voucher_id', voucherId)
  Future<void> deleteWhere(String table, String column, String value) async {
    try {
      final tenantId = await _tenantIdForWrite(table);
      var mutation = _client.from(table).delete().eq(column, value);
      if (tenantId != null) mutation = mutation.eq('tenant_id', tenantId);
      await mutation;
      notifyListeners();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database deleteWhere error: $e');
      }
      rethrow;
    }
  }

  Future<String?> ensureAccount({
    required String code,
    required String name,
    required String type,
    required String category,
    String? description,
    String? parentCode,
  }) async {
    try {
      final result = await _client.rpc('ensure_account', params: {
        'p_code': code,
        'p_name': name,
        'p_type': type,
        'p_category': category,
        'p_description': description,
        'p_parent_code': parentCode,
      });

      return result?.toString();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Database ensureAccount error: $e');
      }
      rethrow;
    }
  }

  // Accounting-specific operations
  Future<String> createJournalEntry(
    Map<String, dynamic> entry,
    List<Map<String, dynamic>> lines,
  ) async {
    try {
      _applyTimestamps(entry, isInsert: true);
      final insertedEntry =
          await _client.from('journal_entries').insert(entry).select().single();

      final entryId = insertedEntry['id'].toString();

      if (lines.isNotEmpty) {
        final now = DateTime.now().toUtc().toIso8601String();
        final mappedLines = lines
            .map((line) => {
                  ...line,
                  'entry_id':
                      entryId, // Correct column name from core_schema.sql
                  'created_at': line['created_at'] ?? now,
                  'updated_at': line['updated_at'] ?? now,
                })
            .toList();

        await _client.from('journal_lines').insert(mappedLines);
      }

      notifyListeners();
      return entryId;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Journal entry creation error: $e');
      }
      rethrow;
    }
  }

  // Inventory operations
  Future<Map<String, dynamic>> adjustStock(
    String productId,
    int quantity,
    String type,
    String reference, {
    String? adjustmentOrigin,
  }) async {
    try {
      final normalizedType = type.trim().toUpperCase();
      final result =
          await _client.rpc('apply_manual_stock_adjustment', params: {
        'p_product_id': productId,
        'p_quantity': quantity,
        'p_type': normalizedType,
        'p_reason': reference,
        'p_adjustment_origin': adjustmentOrigin,
      });

      notifyListeners();
      return Map<String, dynamic>.from(result as Map);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Stock adjustment error: $e');
      }
      rethrow;
    }
  }

  // Search operations
  Future<List<Map<String, dynamic>>> searchRecords(
    String table,
    String searchColumn,
    String searchTerm, {
    String? selectColumns,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);
      final data = await query.ilike(searchColumn, '%${searchTerm.trim()}%');
      final rows = List<Map<String, dynamic>>.from(data);
      stopwatch.stop();
      _recordReadMetric(
        label: table,
        operation: 'search:$searchColumn',
        rowCount: rows.length,
        data: rows,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return rows;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Search error: $e');
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> searchRecordsMultiToken(
    String table,
    List<String> columns,
    List<String> searchTerms, {
    int limit = 50,
    String? selectColumns,
    String? where,
  }) async {
    if (searchTerms.isEmpty || columns.isEmpty) return [];

    final stopwatch = Stopwatch()..start();
    try {
      dynamic query = selectColumns == null
          ? _client.from(table).select()
          : _client.from(table).select(selectColumns);

      if (where != null && where.contains('=')) {
        final parts = where.split('=');
        final field = parts[0].trim();
        final rawValue = parts.sublist(1).join('=').trim();
        final dynamic value = int.tryParse(rawValue) ??
            double.tryParse(rawValue) ??
            (rawValue == 'true'
                ? true
                : rawValue == 'false'
                    ? false
                    : rawValue);
        query = query.eq(field, value);
      }

      var hasAppliedFilter = false;

      // For every search token, it MUST be present in AT LEAST ONE of the columns
      for (final term in searchTerms) {
        final normalizedTerm = term
            .trim()
            .replaceAll(RegExp(r'[,()]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (normalizedTerm.isEmpty) continue;

        final safeTerm =
            normalizedTerm.replaceAll('%', '\\%').replaceAll('_', '\\_');
        // e.g. "name.ilike.%term%,sku.ilike.%term%"
        final orFilter =
            columns.map((col) => '$col.ilike.%$safeTerm%').join(',');
        query = query.or(orFilter);
        hasAppliedFilter = true;
      }

      if (!hasAppliedFilter) return [];

      final data = await query.limit(limit);
      final rows = List<Map<String, dynamic>>.from(data);
      stopwatch.stop();
      _recordReadMetric(
        label: table,
        operation: 'search_multi',
        rowCount: rows.length,
        data: rows,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return rows;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('searchRecordsMultiToken error: $e');
      }
      rethrow;
    }
  }

  // Generic RPC call for custom PostgreSQL functions
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    final stopwatch = Stopwatch()..start();
    try {
      if (kDebugMode) {
        debugPrint('🔧 RPC Call: $functionName | params: $params');
      }
      final result = await _client.rpc(functionName, params: params);
      stopwatch.stop();
      _recordReadMetric(
        label: 'rpc:$functionName',
        operation: 'rpc',
        rowCount: _estimateRowCount(result),
        data: result,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      if (kDebugMode) {
        debugPrint('✅ RPC Result: $functionName completed');
      }
      return result;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('❌ RPC error on $functionName: $e');
      }
      rethrow;
    }
  }

  void _applyTimestamps(Map<String, dynamic> data, {required bool isInsert}) {
    final now = DateTime.now().toUtc().toIso8601String();
    if (isInsert) {
      data['created_at'] ??= now;
    }
    data['updated_at'] = now;
  }

  /// Get current user's tenant ID
  Future<String?> getTenantId() async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) return null;

      final profileResponse = await _client
          .from('user_profiles')
          .select('tenant_id')
          .eq('user_id', userId)
          .maybeSingle();

      return profileResponse?['tenant_id'] as String?;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ Error getting tenant_id: $e');
      }
      return null;
    }
  }

  /// Check if table should be excluded from tenant filtering
  bool _isSystemTable(String table) {
    return _excludedTables.contains(table);
  }

  /// The session tenant a write by id or column must carry, or null for a
  /// system table. Writes are scoped explicitly, not only by row-level
  /// security. Resolved through [TenantService], whose cache costs no request,
  /// instead of [getTenantId], which reads `user_profiles` on every call.
  Future<String?> _tenantIdForWrite(String table) async {
    if (_isSystemTable(table)) return null;
    return requireSessionTenantId();
  }

  static bool _readsById(String? where) =>
      where != null && where.split('=').first.trim() == 'id';

  /// The session tenant a read by id carries, or null for a system table or
  /// a session with no single active shop (a customer of the public store),
  /// whose read stays under row-level security.
  Future<String?> _tenantIdForRead(String table) async {
    if (_isSystemTable(table)) return null;
    final tenantId = await _tenantService.getTenantId();
    return tenantId == null || tenantId.isEmpty ? null : tenantId;
  }

  /// [query] scoped to [tenantId], keeping the shared rows of
  /// [_sharedRowTables]. Synchronous on purpose: a PostgREST builder is a
  /// `Future`, so returning it from an `async` function would run the query.
  dynamic _scopedRead(dynamic query, String table, String? tenantId) {
    if (tenantId == null) return query;
    return _sharedRowTables.contains(table)
        ? query.or('tenant_id.eq.$tenantId,tenant_id.is.null')
        : query.eq('tenant_id', tenantId);
  }

  /// The session tenant for a query built on [supabase] outside these helpers,
  /// resolved the same way as their own filter. Throws when the session has no
  /// single active shop.
  Future<String> requireSessionTenantId() async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }

  void _recordReadMetric({
    required String label,
    required String operation,
    required int rowCount,
    required Object? data,
    required int durationMs,
  }) {
    if (!QueryPerformanceService.isEnabled) return;

    QueryPerformanceService.instance.recordRead(
      label: label,
      operation: operation,
      rowCount: rowCount,
      estimatedBytes: _estimatePayloadBytes(data),
      durationMs: durationMs,
    );
  }

  int _estimatePayloadBytes(Object? data) {
    if (!QueryPerformanceService.isEnabled || data == null) return 0;
    try {
      return utf8.encode(jsonEncode(data)).length;
    } catch (_) {
      return 0;
    }
  }

  int _estimateRowCount(Object? data) {
    if (data is List) return data.length;
    if (data is Map) return 1;
    return data == null ? 0 : 1;
  }
}

/// Lo que devolvió un alta con identidad.
@immutable
class IdentifiedInsert {
  const IdentifiedInsert(this.row, {this.alreadySaved = false});

  final Map<String, dynamic> row;

  /// La fila ya estaba: un intento anterior con la misma identidad llegó.
  final bool alreadySaved;
}
