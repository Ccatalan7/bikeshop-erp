import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/row_search.dart';
import '../models/crm_models.dart';
import 'client_data_draft.dart';

class CustomerService extends ChangeNotifier {
  final DatabaseService _db;
  final TenantService _tenantService;

  TenantTableChangeSubscription? _customersChannel;
  bool _isDisposed = false;

  // ============================================================
  // CACHING - Avoid refetching on every page navigation
  // ============================================================
  List<Customer>? _cachedCustomers;
  DateTime? _customersCacheTime;
  List<Customer>? _cachedListCustomers;
  DateTime? _customersListCacheTime;
  static const Duration _cacheMaxAge = Duration(minutes: 5);
  bool _isLoadingCustomers = false;
  bool _isLoadingListCustomers = false;

  // Public getters for cached data (instant access)
  List<Customer> get cachedCustomers => _cachedCustomers ?? [];
  bool get hasCustomersCache => _cachedCustomers != null;
  bool get isCustomersCacheFresh =>
      _cachedCustomers != null && _isCacheValid(_customersCacheTime);
  List<Customer> get cachedListCustomers => _cachedListCustomers ?? [];
  bool get hasListCustomersCache => _cachedListCustomers != null;
  bool get isListCustomersCacheFresh =>
      _cachedListCustomers != null && _isCacheValid(_customersListCacheTime);

  bool _isCacheValid(DateTime? cacheTime) {
    if (cacheTime == null) return false;
    return DateTime.now().difference(cacheTime) < _cacheMaxAge;
  }

  void invalidateCustomersCache() {
    _cachedCustomers = null;
    _customersCacheTime = null;
    _cachedListCustomers = null;
    _customersListCacheTime = null;
  }

  CustomerService(this._db, this._tenantService);

  // Sólo la copia completa necesita releer la ficha tras cada aviso.
  // La lista paginada escucha los ids en su propio lector.
  bool _startingChannel = false;

  /// Sólo los cambios hechos aquí. La lista escucha aparte los avisos de la base.
  final customerRevision = ValueNotifier<int>(0);

  void _customerChanged() {
    invalidateCustomersCache();
    if (_isDisposed) return;
    customerRevision.value++;
    notifyListeners();
  }

  /// Los selectores no comparten la copia completa de Trabajos. Tanto los
  /// primeros como cada búsqueda se limitan después de filtrar por taller.
  Future<List<Customer>> searchCustomers(
    String term, {
    bool activeOnly = false,
    int limit = 50,
    int offset = 0,
  }) async {
    final search = RowSearch(term);
    final rows = search.isEmpty
        ? await _db.selectWithPagination(
            'customers',
            from: offset,
            to: offset + limit - 1,
            orderBy: 'name',
            where: activeOnly ? 'is_active=true' : null,
            selectColumns: Customer.listPreviewSelect,
          )
        : await _db.searchRows(
            'customers',
            search,
            orderBy: 'name',
            limit: limit,
            offset: offset,
            equals: {if (activeOnly) 'is_active': true},
            selectColumns: Customer.listPreviewSelect,
          );
    return rows.map(Customer.fromJson).toList();
  }

  /// IDs distintos en grupos que caben en una URL de PostgREST.
  Future<List<Customer>> getCustomerNamesByIds(Iterable<String> ids) async {
    final keys = ids.where((id) => id.isNotEmpty).toSet().toList();
    final customers = <Customer>[];
    for (var i = 0; i < keys.length; i += 80) {
      final rows = await _db.select(
        'customers',
        where: 'id',
        whereIn: keys.skip(i).take(80).toList(),
        selectColumns: 'id,tenant_id,name',
      );
      customers.addAll(rows.map(Customer.fromJson));
    }
    return customers;
  }

  /// Compartir descuenta los contactos que ya tienen chat. Sólo hacen
  /// falta estos dos datos para el conteo y para reconocer números conocidos.
  Future<Map<String, String>> activeCustomerPhones(String tenantId) async {
    final phones = <String, String>{};
    const size = 1000;
    for (var start = 0;; start += size) {
      final rows = await _db.selectWithPagination('customers',
          from: start,
          to: start + size - 1,
          where: 'is_active=true',
          orderBy: 'id',
          selectColumns: 'id,tenant_id,phone');
      for (final row in rows) {
        if (row['tenant_id'] == tenantId && row['phone'] is String) {
          phones[row['id'].toString()] = row['phone'] as String;
        }
      }
      if (rows.length < size) return phones;
    }
  }

  // Customer operations
  Future<List<Customer>> getCustomers(
      {String? searchTerm, bool forceRefresh = false, int limit = 50}) async {
    if (searchTerm != null && searchTerm.isNotEmpty) {
      return searchCustomers(searchTerm, limit: limit);
    }
    unawaited(_setupCustomersRealtime());
    if (!forceRefresh && isCustomersCacheFresh) return _cachedCustomers!;
    if (_isLoadingCustomers) {
      while (_isLoadingCustomers) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (_cachedCustomers != null) return _cachedCustomers!;
    }
    _isLoadingCustomers = true;
    try {
      final data =
          await _db.select('customers', fetchAll: true, orderBy: 'name');
      final customers = data.map(Customer.fromJson).toList();
      _cachedCustomers = customers;
      _customersCacheTime = DateTime.now();
      return customers;
    } finally {
      _isLoadingCustomers = false;
    }
  }

  Future<List<Customer>> getCustomersForList(
      {bool forceRefresh = false}) async {
    unawaited(_setupCustomersRealtime());
    try {
      if (!forceRefresh &&
          _isCacheValid(_customersListCacheTime) &&
          _cachedListCustomers != null) {
        debugPrint(
            '📦 [CustomerService] Using cached customer list preview (${_cachedListCustomers!.length} items)');
        return _cachedListCustomers!;
      }

      if (_isLoadingListCustomers) {
        debugPrint(
            '⏳ [CustomerService] Already loading customer list preview, waiting...');
        while (_isLoadingListCustomers) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        if (_cachedListCustomers != null) {
          return _cachedListCustomers!;
        }
      }

      _isLoadingListCustomers = true;

      final data = await _db.select(
        'customers',
        selectColumns: Customer.listPreviewSelect,
        fetchAll: true,
        orderBy: 'name',
      );

      final customers = data.map((json) => Customer.fromJson(json)).toList();
      _cachedListCustomers = customers;
      _customersListCacheTime = DateTime.now();
      debugPrint(
          '✅ [CustomerService] Cached ${customers.length} customer list preview rows');
      _isLoadingListCustomers = false;
      return customers;
    } catch (e) {
      _isLoadingListCustomers = false;
      if (kDebugMode) print('Error fetching customer list preview: $e');
      rethrow;
    }
  }

  Future<List<Customer>> getCustomersPaginated({
    required int page,
    required int pageSize,
  }) async {
    try {
      final from = page * pageSize;
      final to = from + pageSize - 1;

      final data = await _db.selectWithPagination(
        'customers',
        from: from,
        to: to,
        orderBy: 'name',
      );

      return data.map((json) => Customer.fromJson(json)).toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching customers (paginated): $e');
      rethrow;
    }
  }

  Future<Customer?> getCustomerById(String id) async {
    try {
      if (id.isEmpty) return null;
      final data = await _db.selectById('customers', id);
      return data != null ? Customer.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching customer: $e');
      rethrow;
    }
  }

  /// Cuánto sostiene un alta sin borrador la identidad de lo que se escribió,
  /// desde su último intento (ver [createCustomer]).
  static const Duration heldCreateWindow = Duration(minutes: 10);

  /// El detalle con que la base rechaza el mismo cliente creado otra vez
  /// hace un momento (`guard_customer_recent_duplicate`); la pista trae su id.
  static const String recentDuplicateDetail = 'customer_recent_duplicate';

  final Map<String, ({String id, DateTime usedAt})> _heldCreateIdentities = {};
  final Map<String, Future<Customer>> _createsInFlight = {};

  /// Crea el cliente. [recordId] es la identidad que el formulario sostiene
  /// entre intentos (`RecordIdentities`): si un intento anterior llegó y la
  /// respuesta se perdió, éste lo reconoce, deja lo último que la persona
  /// escribió y no crea un segundo cliente.
  ///
  /// Las altas sin borrador (el diálogo de cliente del trabajo, la venta)
  /// llegan sin [recordId] y sostienen la identidad por lo que se escribió:
  /// el mismo nombre y el mismo teléfono en el mismo taller, dentro de
  /// [heldCreateWindow] desde el último intento, son el mismo cliente, y dos
  /// toques que se cruzan esperan el mismo guardado.
  ///
  /// **Por qué (2026-11-25).** Con la conexión cortada, el primer «Guardar»
  /// llegaba y la respuesta se perdía; cada toque siguiente sacaba un id nuevo
  /// y quedaba otro cliente: Karla Concha seis veces en 25 s el 2026-10-30, y
  /// 15 fichas sobrantes en 9 grupos desde marzo. La base además rechaza el
  /// mismo cliente creado otra vez en esos minutos, también desde una versión
  /// vieja de la app; aquí ese rechazo devuelve el cliente que ya existe.
  Future<Customer> createCustomer(Customer customer, {String? recordId}) {
    final held = recordId?.trim();
    if (held != null && held.isNotEmpty) {
      return _createCustomer(customer, recordId: held);
    }
    final key = createIntentKey(customer);
    final inFlight = _createsInFlight[key];
    if (inFlight != null) return inFlight;
    final attempt = _createCustomer(
      customer,
      recordId: _heldCreateIdentity(key),
      // Con cuerpo: `remove` devuelve este mismo intento, y `whenComplete`
      // esperaría lo que devuelve, es decir a sí mismo, para siempre.
    ).whenComplete(() {
      _createsInFlight.remove(key);
    });
    _createsInFlight[key] = attempt;
    return attempt;
  }

  /// Lo que hace a dos altas la misma: el taller, el nombre sin mayúsculas ni
  /// espacios de más y los últimos nueve dígitos del teléfono.
  @visibleForTesting
  static String createIntentKey(Customer customer) {
    final name =
        customer.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final digits = (customer.phone ?? '').replaceAll(RegExp(r'\D'), '');
    final phone =
        digits.length > 9 ? digits.substring(digits.length - 9) : digits;
    return '${customer.tenantId}|$name|$phone';
  }

  String _heldCreateIdentity(String key) {
    final now = DateTime.now();
    _heldCreateIdentities.removeWhere(
      (_, held) => now.difference(held.usedAt) > heldCreateWindow,
    );
    final id = _heldCreateIdentities[key]?.id ?? const Uuid().v4();
    _heldCreateIdentities[key] = (id: id, usedAt: now);
    return id;
  }

  /// El id del cliente que la base dice que ya existe, si [error] es su
  /// rechazo del mismo cliente creado otra vez hace un momento.
  @visibleForTesting
  static String? recentDuplicateOf(PostgrestException error) {
    if (error.code != '23505' ||
        error.details?.toString() != recentDuplicateDetail) {
      return null;
    }
    final id = error.hint?.trim() ?? '';
    return RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id) ? id : null;
  }

  Future<Customer> _createCustomer(Customer customer,
      {required String recordId}) async {
    try {
      Customer customerToSave = customer;

      // Validate RUT only if provided (not null and not empty)
      if (customer.rut.trim().isNotEmpty) {
        if (!ChileanUtils.isValidRut(customer.rut)) {
          throw Exception('RUT inválido');
        }

        // Check if RUT already exists (el propio intento anterior no cuenta)
        final existingCustomers =
            await _db.select('customers', where: 'rut=${customer.rut}');
        final others = existingCustomers.where(
          (row) => row['id']?.toString() != recordId,
        );
        if (others.isNotEmpty) {
          throw Exception('Ya existe un cliente con este RUT');
        }

        // Format RUT for storage
        final formattedRut = ChileanUtils.formatRut(customer.rut);
        customerToSave = customer.copyWith(rut: formattedRut);
      }

      // Add tenant_id to customer data
      final customerData = _tenantService.addTenantId(customerToSave.toJson());
      final IdentifiedInsert outcome;
      try {
        outcome = await _db.insertIdentified(
          'customers',
          customerData,
          recordId: recordId,
        );
      } on PostgrestException catch (error) {
        // La base reconoce el mismo cliente creado hace un momento con otra
        // identidad (otro equipo, una versión vieja): es ése.
        final existingId = recentDuplicateOf(error);
        final existing =
            existingId == null ? null : await getCustomerById(existingId);
        if (existing == null) rethrow;
        _customerChanged();
        return existing;
      }
      var data = outcome.row;
      final customerId = data['id']?.toString();
      if (outcome.alreadySaved && customerId != null) {
        // El intento anterior había llegado: queda lo último que se escribió.
        final latest = customerToSave.toJson()..remove('created_at');
        data = await _db.update('customers', customerId, latest);
        await _ensureInitialLoyalty(customerId);
      } else if (customerId != null && customerId.isNotEmpty) {
        // Create initial loyalty record
        await _createInitialLoyalty(customerId);
      }

      _customerChanged();
      return Customer.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating customer: $e');
      rethrow;
    }
  }

  Future<Customer> updateCustomer(Customer customer) async {
    try {
      Customer customerToSave = customer.copyWith(updatedAt: DateTime.now());

      // Validate RUT only if provided (not null and not empty)
      if (customer.rut.trim().isNotEmpty) {
        if (!ChileanUtils.isValidRut(customer.rut)) {
          throw Exception('RUT inválido');
        }

        // Check if RUT already exists (excluding current customer)
        final existingCustomers =
            await _db.select('customers', where: 'rut=${customer.rut}');
        final duplicates = existingCustomers.where((c) {
          final existingId = c['id']?.toString();
          return existingId != null && existingId != customer.id;
        }).toList();
        if (duplicates.isNotEmpty) {
          throw Exception('Ya existe otro cliente con este RUT');
        }

        // Format RUT for storage
        final formattedRut = ChileanUtils.formatRut(customer.rut);
        customerToSave = customer.copyWith(
          rut: formattedRut,
          updatedAt: DateTime.now(),
        );
      }

      if (customer.id == null) {
        throw Exception('ID de cliente inválido');
      }

      final data =
          await _db.update('customers', customer.id!, customerToSave.toJson());
      _customerChanged();
      return Customer.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating customer: $e');
      rethrow;
    }
  }

  /// El cliente como lo lee su hoja «Datos», del taller actual.
  Future<ClientRecord?> getClientRecord(String id) async {
    if (id.isEmpty) return null;
    final tenantId = await _requireTenantId();
    final row = await _db.supabase
        .from('customers')
        .select(kClientRecordColumns)
        .eq('id', id)
        .eq('tenant_id', tenantId)
        .maybeSingle();
    return row == null ? null : ClientRecord.fromRow(row);
  }

  /// Guarda sólo los datos que cambiaron en [draft], contra la versión que
  /// leyó la hoja.
  ///
  /// Lanza [ClientDataSaveException] si un dato no se puede guardar (otro
  /// cliente del taller ya tiene ese RUT o ese correo) y
  /// [ClientDataStaleException] si otro guardó el cliente entre medio: no se
  /// escribe nada encima de lo suyo.
  Future<ClientRecord> saveClientData(ClientDataDraft draft) async {
    final problems = draft.problems;
    if (problems.isNotEmpty) {
      final first = problems.entries.first;
      throw ClientDataSaveException(first.value, field: first.key);
    }
    final greetingProblem = draft.greetingProblem;
    if (greetingProblem != null) throw ClientDataSaveException(greetingProblem);
    final changes = draft.changes;
    final record = draft.record;
    if (changes.isEmpty) return record;
    final tenantId = await _requireTenantId();

    final rut = changes['rut'];
    if (rut is String) {
      final other = await _otherClientWith(tenantId, record.id, 'rut', rut);
      if (other != null) {
        throw ClientDataSaveException(
          'Ya hay otro cliente con este RUT: $other.',
          field: ClientDataField.rut,
        );
      }
    }
    final email = changes['email'];
    if (email is String) {
      final other = await _otherClientWith(tenantId, record.id, 'email', email,
          caseInsensitive: true);
      if (other != null) {
        throw ClientDataSaveException(
          'Ya hay otro cliente con este correo: $other.',
          field: ClientDataField.email,
        );
      }
    }

    final List<dynamic> rows;
    try {
      rows = await _db.supabase
          .from('customers')
          .update({
            ...changes,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', record.id)
          .eq('tenant_id', tenantId)
          .eq('updated_at', record.updatedAtToken)
          .select(kClientRecordColumns);
    } on PostgrestException catch (error) {
      // Dos guardados a la vez con el mismo correo: lo atrapa el índice.
      if (error.code == '23505') {
        throw const ClientDataSaveException(
          'Ya hay otro cliente con este correo.',
          field: ClientDataField.email,
        );
      }
      rethrow;
    }
    if (rows.isEmpty) throw const ClientDataStaleException();
    _customerChanged();
    return ClientRecord.fromRow(Map<String, dynamic>.from(rows.first as Map));
  }

  /// El nombre de otro cliente del taller con este valor, si lo hay.
  Future<String?> _otherClientWith(
    String tenantId,
    String customerId,
    String column,
    String value, {
    bool caseInsensitive = false,
  }) async {
    var query = _db.supabase
        .from('customers')
        .select('id,name')
        .eq('tenant_id', tenantId)
        .neq('id', customerId);
    query = caseInsensitive
        ? query.ilike(column, _escapeLike(value))
        : query.eq(column, value);
    final rows = await query.limit(1);
    if (rows.isEmpty) return null;
    final name = rows.first['name']?.toString().trim() ?? '';
    return name.isEmpty ? 'sin nombre' : name;
  }

  static String _escapeLike(String value) =>
      value.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

  Future<String> _requireTenantId() async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo identificar el taller');
    }
    return tenantId;
  }

  /// Elimina un cliente que no tiene nada: ni bicis, ni trabajos, ni
  /// facturas, ni pedidos. Lo decide la base, en el mismo borrado: sus
  /// llaves borrarían en cascada sus bicis y trabajos, y un disparador
  /// (`trg_guard_customer_delete_activity`, 2026-10-03) lo rechaza con
  /// SQLSTATE 23503 si tiene algo, también si otro usuario se lo agregó un
  /// instante antes. Ese rechazo llega como [CustomerHasActivityException].
  Future<void> deleteCustomer(String id) async {
    if (id.isEmpty) {
      throw Exception('ID de cliente inválido');
    }
    final tenantId = await _requireTenantId();
    final List<Map<String, dynamic>> deleted;
    try {
      deleted = await _db.supabase
          .from('customers')
          .delete()
          .eq('id', id)
          .eq('tenant_id', tenantId)
          .select('id');
    } on PostgrestException catch (error) {
      if (error.code == '23503') throw const CustomerHasActivityException();
      rethrow;
    }
    if (deleted.isEmpty) {
      throw Exception('El cliente ya no existe en este taller.');
    }
    _customerChanged();
  }

  // Loyalty operations
  Future<Loyalty?> getCustomerLoyalty(String customerId) async {
    try {
      final data =
          await _db.select('loyalty', where: 'customer_id=$customerId');
      return data.isNotEmpty ? Loyalty.fromJson(data.first) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching loyalty: $e');
      return null;
    }
  }

  /// La ficha de puntos, si el intento anterior no alcanzó a crearla.
  Future<void> _ensureInitialLoyalty(String customerId) async {
    try {
      final existing = await _db.select(
        'loyalty',
        where: 'customer_id=$customerId',
      );
      if (existing.isEmpty) await _createInitialLoyalty(customerId);
    } catch (e) {
      if (kDebugMode) print('Error checking initial loyalty: $e');
    }
  }

  Future<void> _createInitialLoyalty(String customerId) async {
    try {
      if (customerId.isEmpty) return;
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) return;

      final loyalty = Loyalty(
        tenantId: tenantId,
        customerId: customerId,
        points: 0,
        tier: LoyaltyTier.bronze,
        lastUpdated: DateTime.now(),
      );

      await _db.insert('loyalty', loyalty.toJson());
    } catch (e) {
      if (kDebugMode) print('Error creating initial loyalty: $e');
      // Don't throw, as this is not critical
    }
  }

  Future<void> addLoyaltyPoints(String customerId, int points) async {
    try {
      if (customerId.isEmpty) {
        throw Exception('Cliente inválido');
      }
      final loyalty = await getCustomerLoyalty(customerId);
      if (loyalty == null) {
        await _createInitialLoyalty(customerId);
        await addLoyaltyPoints(customerId, points);
        return;
      }

      final newPoints = loyalty.points + points;
      final tempLoyalty = loyalty.copyWith(points: newPoints);
      final newTier = tempLoyalty.calculateTier();

      final updatedLoyalty = loyalty.copyWith(
        points: newPoints,
        tier: newTier,
        lastUpdated: DateTime.now(),
      );

      if (loyalty.id == null) {
        throw Exception('ID de lealtad inválido');
      }

      await _db.update('loyalty', loyalty.id!, updatedLoyalty.toJson());
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error adding loyalty points: $e');
      rethrow;
    }
  }

  Future<void> redeemLoyaltyPoints(String customerId, int points) async {
    try {
      if (customerId.isEmpty) {
        throw Exception('Cliente inválido');
      }
      final loyalty = await getCustomerLoyalty(customerId);
      if (loyalty == null || loyalty.points < points) {
        throw Exception('Puntos insuficientes');
      }

      final newPoints = loyalty.points - points;
      final tempLoyalty = loyalty.copyWith(points: newPoints);
      final newTier = tempLoyalty.calculateTier();

      final updatedLoyalty = loyalty.copyWith(
        points: newPoints,
        tier: newTier,
        lastUpdated: DateTime.now(),
      );

      if (loyalty.id == null) {
        throw Exception('ID de lealtad inválido');
      }

      await _db.update('loyalty', loyalty.id!, updatedLoyalty.toJson());
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error redeeming loyalty points: $e');
      rethrow;
    }
  }

  // Bike history operations
  Future<List<BikeHistory>> getCustomerBikeHistory(String customerId) async {
    try {
      if (customerId.isEmpty) return [];
      final data =
          await _db.select('bike_history', where: 'customer_id=$customerId');
      return data.map((json) => BikeHistory.fromJson(json)).toList()
        ..sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    } catch (e) {
      if (kDebugMode) print('Error fetching bike history: $e');
      return [];
    }
  }

  Future<BikeHistory> addBikeToHistory(BikeHistory bikeHistory) async {
    try {
      if (bikeHistory.customerId.isEmpty) {
        throw Exception('Cliente inválido');
      }
      final data = await _db.insert('bike_history', bikeHistory.toJson());

      // Award loyalty points for purchase (1 point per $1000 CLP)
      final points = (bikeHistory.purchaseAmount / 1000).floor();
      if (points > 0) {
        await addLoyaltyPoints(bikeHistory.customerId, points);
      }

      notifyListeners();
      return BikeHistory.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error adding bike to history: $e');
      rethrow;
    }
  }

  Future<BikeHistory> updateBikeHistory(BikeHistory bikeHistory) async {
    try {
      if (bikeHistory.id == null) {
        throw Exception('ID de bicicleta inválido');
      }
      final data = await _db.update(
          'bike_history', bikeHistory.id!, bikeHistory.toJson());
      notifyListeners();
      return BikeHistory.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating bike history: $e');
      rethrow;
    }
  }

  Future<void> deleteBikeHistory(String id) async {
    try {
      if (id.isEmpty) {
        throw Exception('ID de historial inválido');
      }
      await _db.delete('bike_history', id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting bike history: $e');
      rethrow;
    }
  }

  // Analytics and reports
  Future<Map<String, dynamic>> getCustomerAnalytics() async {
    try {
      final customers = await getCustomers();
      final totalCustomers = customers.length;
      final activeCustomers = customers.where((c) => c.isActive).length;

      // Region distribution
      final regionDistribution = <String, int>{};
      for (final customer in customers) {
        if (customer.region != null) {
          regionDistribution[customer.region!] =
              (regionDistribution[customer.region!] ?? 0) + 1;
        }
      }

      return {
        'total_customers': totalCustomers,
        'active_customers': activeCustomers,
        'inactive_customers': totalCustomers - activeCustomers,
        'region_distribution': regionDistribution,
      };
    } catch (e) {
      if (kDebugMode) print('Error getting customer analytics: $e');
      rethrow;
    }
  }

  // Realtime subscription for customers
  Future<void> _setupCustomersRealtime() async {
    if (_isDisposed || _startingChannel || _customersChannel != null) return;
    _startingChannel = true;
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        debugPrint('⚠️ [CustomerService] Cannot setup realtime: no tenant_id');
        return;
      }

      if (_isDisposed) return;

      // La base avisa qué cliente cambió por el tema privado de la tienda y
      // la fila se vuelve a leer con la sesión de quien mira
      // (`tenant_table_changes.dart`): lo que viaja es el id, no el cliente.
      final subscription = await TenantTableChanges.instance.listen(
        client: Supabase.instance.client,
        tenantId: tenantId,
        table: 'customers',
        onChange: (payload) {
          if (_isDisposed) return;
          debugPrint(
              '🔔 [CustomerService] Customer changed: ${payload.eventType}');

          if (payload.newRecord.isNotEmpty) {
            final updatedCustomer = Customer.fromJson(payload.newRecord);

            if (_cachedCustomers != null) {
              final index = _cachedCustomers!
                  .indexWhere((c) => c.id == updatedCustomer.id);
              if (index == -1) {
                _cachedCustomers!.add(updatedCustomer);
                _cachedCustomers!.sort((a, b) =>
                    a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              } else {
                _cachedCustomers![index] = updatedCustomer;
              }
            }

            if (_cachedListCustomers != null) {
              final index = _cachedListCustomers!
                  .indexWhere((c) => c.id == updatedCustomer.id);
              if (index == -1) {
                _cachedListCustomers!.add(updatedCustomer);
                _cachedListCustomers!.sort((a, b) =>
                    a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              } else {
                _cachedListCustomers![index] = updatedCustomer;
              }
            }
            notifyListeners();
          } else if (payload.eventType == PostgresChangeEvent.delete &&
              payload.oldRecord.isNotEmpty) {
            final id = payload.oldRecord['id']?.toString();
            if (id != null && _cachedCustomers != null) {
              _cachedCustomers!.removeWhere((c) => c.id == id);
            }
            if (id != null && _cachedListCustomers != null) {
              _cachedListCustomers!.removeWhere((c) => c.id == id);
            }
            notifyListeners();
          }
        },
        // Muchos clientes de una vez (una carga, una junta) o el tema que
        // vuelve después de un corte: lo guardado deja de valer y quien
        // escucha lo pide de nuevo.
        onReload: () {
          if (_isDisposed) return;
          invalidateCustomersCache();
          notifyListeners();
        },
      );
      if (_isDisposed) {
        await subscription.unsubscribe();
        return;
      }
      _customersChannel = subscription;

      if (!kReleaseMode) {
        debugPrint('✅ [CustomerService] Realtime subscription active');
      }
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('❌ [CustomerService] Failed to setup realtime: $e');
      }
    } finally {
      _startingChannel = false;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    customerRevision.dispose();
    _customersChannel?.unsubscribe();
    super.dispose();
  }
}

/// Un cliente con bicis, trabajos, facturas o pedidos no se elimina.
class CustomerHasActivityException implements Exception {
  const CustomerHasActivityException();

  @override
  String toString() =>
      'Este cliente tiene bicis, trabajos, facturas o pedidos: no se elimina.';
}
