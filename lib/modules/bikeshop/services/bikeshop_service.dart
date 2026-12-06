import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/coalesced_read.dart';
import '../models/bikeshop_models.dart';
import 'bike_technical_fact_patch.dart';
import 'job_attachments.dart';
import 'job_line_save.dart';
import 'job_completion_blocked.dart';
import 'workshop_command_outbox.dart';
import 'wheel_service_facts.dart';
import 'mechanic_job_form_persistence_policy.dart';
import 'mechanic_job_cache_reconciler.dart';
import 'mechanic_job_intake_classification_coordinator.dart';
import 'mechanic_job_quotation_command_coordinator.dart';
import 'mechanic_job_sale_classification_coordinator.dart';
import 'mechanic_job_status_transition_coordinator.dart';
import 'mechanic_job_warranty_command_coordinator.dart';

class _BikeMemoryTarget {
  final String systemKey;
  final String? componentSlotKey;
  final BikeMemoryLocation location;
  final BikeInterventionType interventionType;
  final bool createsLifecycle;

  const _BikeMemoryTarget({
    required this.systemKey,
    required this.componentSlotKey,
    required this.location,
    required this.interventionType,
    required this.createsLifecycle,
  });

  String get key =>
      '$systemKey|${componentSlotKey ?? '-'}|${location.dbValue}|${interventionType.dbValue}|$createsLifecycle';
}

class _BikeSystemStateTarget {
  final String tenantId;
  final String bikeId;
  final String systemKey;
  final BikeMemoryLocation location;

  const _BikeSystemStateTarget({
    required this.tenantId,
    required this.bikeId,
    required this.systemKey,
    required this.location,
  });

  String get key => '$bikeId|$systemKey|${location.dbValue}';
}

class BikeshopService extends ChangeNotifier {
  final DatabaseService _db;
  final TenantService _tenantService;

  static const List<String> _derivedJobObservationSources = [
    'job_diagnosis_sync',
  ];
  // `job_general_item_sync` ya no se escribe (2026-10-01): sigue en estas
  // listas para que volver a sincronizar un trabajo borre lo que se anotó
  // desde General.
  static const List<String> _derivedJobItemSources = [
    'job_item_sync',
    'job_general_item_sync',
  ];
  static const List<String> _derivedJobStateSources = [
    'diagnosis_sheet',
    'job_diagnosis_sync',
    'job_item_sync',
    'job_general_item_sync',
  ];

  TenantTableChangeSubscription? _mechanicJobsChannel;
  TenantTableChangeSubscription? _jobBikesChannel;
  TenantTableChangeSubscription?
      _salesInvoicesChannel; // For invoice status updates

  /// Joining a topic is asynchronous: every detach takes the next number and
  /// a setup that finishes after it releases what it joined.
  int _realtimeSetupSerial = 0;
  Timer? _notifyDebounceTimer;

  /// Un trabajo se relee de a una vez, lleguen los avisos que lleguen
  /// (2026-12-04). Un guardado escribe la fila del trabajo varias veces y su
  /// factura otras tantas, y cada aviso leía el trabajo entero con sus
  /// proyecciones: un equipo que sólo miraba leyó el mismo trabajo 42 veces
  /// en veinte segundos. Ahora son dos lecturas por ráfaga: la que estaba en
  /// camino y una más, que ya ve todo lo que cambió.
  late final KeyedCoalescedReads<String> _jobRefreshes =
      KeyedCoalescedReads<String>((jobId) async {
    final lease = _cacheScope.capture();
    if (lease == null) return;
    if (!await _fetchAndUpdateJob(jobId, lease)) {
      throw const _JobNotReadException();
    }
  });

  /// Un aviso pide la lectura y no espera su resultado: si falla, la lista
  /// sigue con lo que tenía y el aviso siguiente la pide otra vez.
  void _refreshJobOnNotice(String jobId) {
    unawaited(_jobRefreshes.request(jobId).catchError((Object _) {}));
  }

  /// Lo mismo para una bici de un trabajo.
  late final KeyedCoalescedReads<String> _jobBikeRefreshes =
      KeyedCoalescedReads<String>((jobBikeId) async {
    final lease = _cacheScope.capture();
    if (lease == null) return;
    await _fetchAndUpdateJobBike(jobBikeId, lease);
  });

  /// Lo que una lectura por fila —o el recibo de un comando— dejó en la lista
  /// mientras su carga completa venía en camino (2026-12-04). Esa carga leyó
  /// todo en un instante y publica uno o dos segundos después: la fila que
  /// trae puede ser más vieja que la que ya estaba, y la pisaba. Quedaba así
  /// hasta el próximo aviso de esa fila; en una tabla que nadie toca, sin
  /// plazo. Al publicar la carga, esas filas se piden de nuevo.
  final _RowsChangedDuringLoad _jobsChangedDuringLoad =
      _RowsChangedDuringLoad();
  final _RowsChangedDuringLoad _jobBikesChangedDuringLoad =
      _RowsChangedDuringLoad();

  /// Lo que hace un aviso de la base sobre un trabajo, para probarlo sin
  /// socket.
  @visibleForTesting
  Future<void> refreshJobAsANoticeWould(String jobId) =>
      _jobRefreshes.request(jobId).catchError((Object _) {});

  /// Lo mismo para el aviso de una bici de un trabajo.
  @visibleForTesting
  Future<void> refreshJobBikeAsANoticeWould(String jobBikeId) =>
      _jobBikeRefreshes.request(jobBikeId);

  /// Lo que hace el servicio después de un guardado de líneas escrito, para
  /// probarlo sin la bandeja.
  @visibleForTesting
  Future<void> refreshAfterJobLineWrite(String? jobId) =>
      _afterJobLineWrite(jobId);

  // ============================================================
  // CACHING - Avoid refetching on every page navigation
  // ============================================================
  List<MechanicJob>? _cachedJobs;
  List<Bike>? _cachedBikes;
  Map<String, List<MechanicJobBike>>? _cachedAllJobBikes;
  DateTime? _jobsCacheTime;
  DateTime? _bikesCacheTime;
  DateTime? _jobBikesCacheTime;
  static const Duration _cacheMaxAge = Duration(minutes: 5);
  final AuthorityCacheScope _cacheScope = AuthorityCacheScope();
  late final AuthorityScopedLoad<List<MechanicJob>> _jobsLoad =
      AuthorityScopedLoad<List<MechanicJob>>(_cacheScope);
  late final AuthorityScopedLoad<List<Bike>> _bikesLoad =
      AuthorityScopedLoad<List<Bike>>(_cacheScope);
  late final AuthorityScopedLoad<Map<String, List<MechanicJobBike>>>
      _jobBikesLoad =
      AuthorityScopedLoad<Map<String, List<MechanicJobBike>>>(_cacheScope);

  // Public getters for cached data (instant access)
  List<MechanicJob> get cachedJobs => _cachedJobs ?? [];
  List<Bike> get cachedBikes => _cachedBikes ?? [];
  Map<String, List<MechanicJobBike>> get cachedAllJobBikes => _cloneJobBikesMap(
      _cachedAllJobBikes ?? const <String, List<MechanicJobBike>>{});
  bool get hasJobsCache => _cachedJobs != null;
  bool get hasBikesCache => _cachedBikes != null;
  bool get hasJobBikesCache => _cachedAllJobBikes != null;
  ErpAuthorityScopeKey? get authorityScope => _cacheScope.key;
  bool get isJobsCacheFresh =>
      _cachedJobs != null && _isCacheValid(_jobsCacheTime);
  bool get isBikesCacheFresh =>
      _cachedBikes != null && _isCacheValid(_bikesCacheTime);
  bool get isJobBikesCacheFresh =>
      _cachedAllJobBikes != null && _isCacheValid(_jobBikesCacheTime);

  /// Check if cache is still valid
  bool _isCacheValid(DateTime? cacheTime) {
    if (cacheTime == null) return false;
    return DateTime.now().difference(cacheTime) < _cacheMaxAge;
  }

  /// Invalidate caches (call after create/update/delete)
  void invalidateJobsCache() {
    _jobsLoad.detach();
    _cachedJobs = null;
    _jobsCacheTime = null;
  }

  void invalidateBikesCache() {
    _bikesLoad.detach();
    _cachedBikes = null;
    _bikesCacheTime = null;
  }

  void invalidateJobBikesCache() {
    _jobBikesLoad.detach();
    _cachedAllJobBikes = null;
    _jobBikesCacheTime = null;
  }

  Map<String, List<MechanicJobBike>> _cloneJobBikesMap(
      Map<String, List<MechanicJobBike>> source) {
    return source.map(
      (jobId, bikes) => MapEntry(jobId, List<MechanicJobBike>.from(bikes)),
    );
  }

  void _cacheAllJobBikes(Map<String, List<MechanicJobBike>> jobBikesMap) {
    _cachedAllJobBikes = _cloneJobBikesMap(jobBikesMap);
    _jobBikesCacheTime = DateTime.now();
  }

  void _upsertJobBikeInCache(MechanicJobBike jobBike) {
    _jobBikesChangedDuringLoad.note(jobBike.id);
    if (_cachedAllJobBikes == null) return;

    final emptyJobIds = <String>[];
    _cachedAllJobBikes!.forEach((cachedJobId, bikes) {
      bikes.removeWhere((existing) => existing.id == jobBike.id);
      if (bikes.isEmpty) {
        emptyJobIds.add(cachedJobId);
      }
    });
    for (final emptyJobId in emptyJobIds) {
      _cachedAllJobBikes!.remove(emptyJobId);
    }

    final bikes = _cachedAllJobBikes!.putIfAbsent(jobBike.jobId, () => []);
    bikes.add(jobBike);
    bikes.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    _jobBikesCacheTime = DateTime.now();
  }

  void _removeJobBikeFromCache(String jobBikeId, {String? jobId}) {
    _jobBikesChangedDuringLoad.note(jobBikeId);
    if (_cachedAllJobBikes == null) return;

    if (jobId != null) {
      final bikes = _cachedAllJobBikes![jobId];
      bikes?.removeWhere((existing) => existing.id == jobBikeId);
      if (bikes != null && bikes.isEmpty) {
        _cachedAllJobBikes!.remove(jobId);
      }
    } else {
      final emptyJobIds = <String>[];
      _cachedAllJobBikes!.forEach((cachedJobId, bikes) {
        bikes.removeWhere((existing) => existing.id == jobBikeId);
        if (bikes.isEmpty) {
          emptyJobIds.add(cachedJobId);
        }
      });
      for (final emptyJobId in emptyJobIds) {
        _cachedAllJobBikes!.remove(emptyJobId);
      }
    }

    _jobBikesCacheTime = DateTime.now();
  }

  // ============================================================
  // PEGAS TABLE STATE PERSISTENCE
  // Stores filter/pagination state so it persists across navigation
  // ============================================================
  int pegasCurrentPage = 0;
  int pegasRowsPerPage = 25;
  String? pegasSortColumn = 'arrival_date';
  bool pegasSortAscending = false;
  String pegasStatusFilter = 'active';
  Set<String> pegasCustomStatusFilter = {};
  bool pegasStatusFilterExcludeMode = false;
  Set<String> pegasPriorityFilter = {};
  bool pegasShowOnlyOverdue = false;
  bool pegasShowOnlyUnpaid = false;
  String pegasSearchTerm = '';
  String pegasViewMode = 'table';

  BikeshopService(
    this._db, {
    TenantService? tenantService,
  }) : _tenantService = tenantService ?? TenantService() {
    // Lo que la bandeja escribe al reanudar (otra pantalla, otra sesión) deja
    // viejas las bicis en caché.
    _outboxRunsSubscription = WorkshopCommandOutbox.shared.runs.listen((run) {
      if (!run.outcome.wrote || run.trigger != WorkshopCommandTrigger.resume) {
        return;
      }
      invalidateBikesCache();
      if (run.command.kind == WorkshopCommandKind.jobLineSave ||
          run.command.kind == WorkshopCommandKind.jobInvoiceContinuation ||
          run.command.kind == WorkshopCommandKind.jobStatusTransition ||
          run.command.kind == WorkshopCommandKind.jobWarrantyDecision ||
          run.command.kind == WorkshopCommandKind.jobCreate ||
          run.command.kind == WorkshopCommandKind.jobWarrantyRegistration) {
        invalidateJobsCache();
      }
      if (run.command.kind == WorkshopCommandKind.jobWarrantyDecision ||
          run.command.kind == WorkshopCommandKind.jobWarrantyRegistration) {
        // La decisión escribe también las bicis del trabajo (el registro) y
        // su documento.
        invalidateJobBikesCache();
      }
      if (run.command.kind == WorkshopCommandKind.jobStatusTransition) {
        unawaited(_afterResumedStatusTransition(run));
      }
      if (!_isDisposed) notifyListeners();
    });
  }

  /// Un cambio de estado que la bandeja aplicó sin la pantalla que lo pidió
  /// (otra sesión, después de cerrar la app): lo que el servicio hace después
  /// de una transición —la historia de la bici al terminar y la memoria de
  /// piezas— también corre, como si se hubiera aplicado con ella abierta.
  Future<void> _afterResumedStatusTransition(WorkshopCommandRun run) async {
    try {
      final receipt = run.response;
      if (receipt == null) return;
      final nested = receipt['response_snapshot'];
      final response = nested is Map ? nested : receipt;
      final job = response['job'];
      if (job is! Map) return;
      final updatedJob = MechanicJob.fromJson(Map<String, dynamic>.from(job));
      if (response['changed'] == true) {
        final from = receipt['from_legacy_status']?.toString();
        await _logJobCompletionBikeEvent(
          previousJob: null,
          previousStatus: from == null ? null : JobStatus.fromDbValue(from),
          updatedJob: updatedJob,
        );
      }
      if ({JobStatus.finalizado, JobStatus.entregado}
          .contains(updatedJob.status)) {
        await _safeSyncBikeMemoryForJob(
          updatedJob.id,
          applyInstalledFacts: response['installed_bike_facts'] == null,
        );
      }
    } catch (error) {
      debugPrint('Lo posterior al cambio de estado reanudado falló: $error');
    }
  }

  StreamSubscription<WorkshopCommandRun>? _outboxRunsSubscription;

  /// La bandeja de este equipo para el taller y la persona de la sesión.
  Future<WorkshopCommandScope> workshopCommandScope() async {
    final tenantId = await _tenantService.getTenantId();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (tenantId == null ||
        tenantId.isEmpty ||
        userId == null ||
        userId.isEmpty) {
      throw const WorkshopOutboxPersistenceException(
        'La sesión no tiene taller y persona para respaldar el cambio.',
      );
    }
    return WorkshopCommandScope(tenantId: tenantId, userId: userId);
  }

  /// Reenvía lo que quedó pendiente de una bici o un trabajo (una sesión
  /// anterior sin red, la app cerrada a mitad de camino). El servidor escribe
  /// lo que no llegó y devuelve el recibo de lo que sí.
  Future<List<WorkshopCommandRun>> resumePendingBikeCommands({
    String? bikeId,
    String? jobId,
  }) async {
    final runs = await WorkshopCommandOutbox.shared.resume(
      await workshopCommandScope(),
      bikeId: bikeId,
      jobId: jobId,
    );
    if (runs.any((run) => run.outcome.wrote)) {
      invalidateBikesCache();
      if (!_isDisposed) notifyListeners();
    }
    return runs;
  }

  /// Reenvía un comando pendiente tal como se respaldó (un guardado que otra
  /// sesión dejó sin respuesta).
  Future<WorkshopCommandRun> retryPendingBikeCommand(
      String operationKey) async {
    final run = await WorkshopCommandOutbox.shared.run(
      await workshopCommandScope(),
      operationKey,
      trigger: WorkshopCommandTrigger.retry,
    );
    if (run.outcome.wrote) {
      invalidateBikesCache();
      if (!_isDisposed) notifyListeners();
    }
    return run;
  }

  /// Bicis nuevas de [customerId] que siguen en la bandeja del equipo (un alta
  /// sin respuesta): el alta siguiente pide decidir si es otra bici.
  Future<
      ({
        List<({String bikeId, String label})> creations,
        bool unreadable,
      })> pendingBikeCreations(String customerId) async {
    final state = await WorkshopCommandOutbox.shared
        .pendingCreationsFor(await workshopCommandScope(), customerId);
    return (
      creations: [
        for (final command in state.creations)
          (bikeId: command.bikeId!, label: command.label ?? 'sin nombre'),
      ],
      unreadable: state.unreadable,
    );
  }

  /// Lo que la bandeja guarda de [bikeId] después de reanudar: la llave de un
  /// guardado suyo todavía sin respuesta, y si hay un comando de esa bici que
  /// esta versión no sabe leer. Se lee de la bandeja, no de los intentos: uno
  /// que no se alcanzó a reenviar también cuenta.
  Future<({String? pendingSaveKey, bool unreadable})> pendingBikeSaveState(
    String bikeId,
  ) async {
    final scope = await workshopCommandScope();
    final outbox = WorkshopCommandOutbox.shared;
    final pending = await outbox.pending(scope, bikeId: bikeId);
    return (
      pendingSaveKey: pending
          .where((command) =>
              command.kind == WorkshopCommandKind.bikeAggregateSave)
          .map((command) => command.operationKey)
          .firstOrNull,
      unreadable: await outbox.hasUnreadableFor(scope, bikeId),
    );
  }

  static String? _bikeCommandLabel(Bike bike) {
    final label = '${bike.brand} ${bike.model}'.trim();
    return label.isEmpty ? null : label;
  }

  /// Lo que devolvió el servidor, o el error del intento tal cual: rechazo y
  /// ficha cambiada como `PostgrestException`, sin red como el error de
  /// transporte (el comando sigue en la bandeja con su llave).
  static T _wroteOrThrow<T>(
    WorkshopCommandRun run,
    T Function(Map<String, dynamic>) parse,
  ) {
    final response = run.response;
    if (run.outcome.wrote && response != null) return parse(response);
    throw run.error ??
        StateError('El comando ${run.command.operationKey} no escribió.');
  }

  void bindAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    if (!_cacheScope.bind(userId: userId, tenantId: tenantId)) return;
    _clearAuthorityOwnedState();
  }

  AuthorityScopeResolution _resolveAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    final resolution = _cacheScope.resolve(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution.didChange) _clearAuthorityOwnedState();
    return resolution;
  }

  void _clearAuthorityOwnedState() {
    final hadCache = _cachedJobs != null ||
        _cachedBikes != null ||
        _cachedAllJobBikes != null;
    _jobsLoad.detach();
    _bikesLoad.detach();
    _jobBikesLoad.detach();
    _cachedJobs = null;
    _cachedBikes = null;
    _cachedAllJobBikes = null;
    _jobsCacheTime = null;
    _bikesCacheTime = null;
    _jobBikesCacheTime = null;
    _detachRealtimeChannels();
    final lease = _cacheScope.capture();
    if (lease != null) {
      unawaited(_setupMechanicJobsRealtime(lease));
      unawaited(_setupMechanicJobBikesRealtime(lease));
      unawaited(_setupSalesInvoicesRealtime(lease));
    }
    if (hadCache) notifyListeners();
  }

  Future<bool> _ensureAuthorityScope() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) {
      _resolveAuthorityScope(userId: null, tenantId: null);
      return false;
    }

    final tenantId = await _tenantService.getTenantId();
    if (Supabase.instance.client.auth.currentUser?.id != userId) return false;
    if (tenantId == null || tenantId.isEmpty) {
      _resolveAuthorityScope(userId: null, tenantId: null);
      return false;
    }
    final resolution = _resolveAuthorityScope(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution == AuthorityScopeResolution.rejectedTenantChange) {
      throw const AuthorityScopeChangedException();
    }
    return resolution.isAccepted;
  }

  // ============================================================
  // BIKE OPERATIONS
  // ============================================================

  /// Get bikes with caching. Use forceRefresh=true to bypass cache.
  Future<List<Bike>> getBikes({
    String? customerId,
    String? searchTerm,
    bool forceRefresh = false,
  }) async {
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    // For filtered queries, always fetch fresh (but still cache the full list)
    final isFilteredQuery = (customerId != null && customerId.isNotEmpty) ||
        (searchTerm != null && searchTerm.isNotEmpty);

    if (!forceRefresh &&
        !isFilteredQuery &&
        _isCacheValid(_bikesCacheTime) &&
        _cachedBikes != null) {
      debugPrint(
          '📦 [BikeshopService] Using cached bikes (${_cachedBikes!.length} items)');
      return _cachedBikes!;
    }

    if (isFilteredQuery) {
      final lease = _cacheScope.capture();
      if (lease == null) throw const AuthorityScopeChangedException();
      final bikes = await _loadBikes(
        customerId: customerId,
        searchTerm: searchTerm,
        expectedTenantId: lease.scope.tenantId,
      );
      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      return bikes;
    }

    return _bikesLoad.run(
      load: (lease) => _loadBikes(
        expectedTenantId: lease.scope.tenantId,
      ),
      publish: (bikes, _) {
        _cachedBikes = bikes;
        _bikesCacheTime = DateTime.now();
        debugPrint('✅ [BikeshopService] Cached ${bikes.length} bikes');
      },
    );
  }

  Future<List<Bike>> _loadBikes({
    String? customerId,
    String? searchTerm,
    required String expectedTenantId,
  }) async {
    try {
      List<Map<String, dynamic>> data;

      if (searchTerm != null && searchTerm.isNotEmpty) {
        // Search by brand, model, serial number
        final brandResults =
            await _db.searchRecords('bikes', 'brand', searchTerm);
        final modelResults =
            await _db.searchRecords('bikes', 'model', searchTerm);
        final serialResults =
            await _db.searchRecords('bikes', 'serial_number', searchTerm);

        // Combine and deduplicate results
        final Set<String> ids = {};
        data =
            [...brandResults, ...modelResults, ...serialResults].where((item) {
          final id = item['id']?.toString();
          if (id == null) return true;
          return ids.add(id);
        }).toList();
      } else if (customerId != null && customerId.isNotEmpty) {
        data = await _db.select('bikes',
            where: 'customer_id=$customerId', fetchAll: true);
      } else {
        data = await _db.select('bikes', fetchAll: true);
      }

      final bikes = data.map((json) => Bike.fromJson(json)).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (bikes.any((bike) => bike.tenantId != expectedTenantId)) {
        throw StateError(
          'Bike query returned data outside the authority tenant',
        );
      }
      return bikes;
    } catch (e) {
      if (kDebugMode) print('Error fetching bikes: $e');
      rethrow;
    }
  }

  Future<Bike?> getBikeById(String id) async {
    try {
      if (id.isEmpty) return null;
      final data = await _db.selectById('bikes', id);
      return data != null ? Bike.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching bike: $e');
      rethrow;
    }
  }

  Future<BikeAggregate> getBikeAggregate(String bikeId) async {
    try {
      if (bikeId.isEmpty) {
        throw ArgumentError.value(bikeId, 'bikeId', 'Must not be empty');
      }

      final data = await Supabase.instance.client.rpc(
        'get_bike_aggregate',
        params: {'p_bike_id': bikeId},
      );
      if (data is! Map) {
        throw const FormatException('Invalid bicycle aggregate response');
      }

      return BikeAggregate.fromJson(Map<String, dynamic>.from(data));
    } catch (e) {
      if (kDebugMode) print('Error fetching bike aggregate: $e');
      rethrow;
    }
  }

  /// Lo que `save_bike_aggregate` recibe de [bike]. `Bike.toJson` omite
  /// `brand_id` y `model_id` nulos y, sin la clave, el servidor conserva el
  /// enlace que había: [clearCatalogLinks] nombra los que este guardado vacía
  /// a propósito (otra marca deja la bici sin modelo del catálogo).
  static Map<String, dynamic> bikeAggregatePayload(
    Bike bike, {
    Set<String> clearCatalogLinks = const {},
  }) {
    final payload = Map<String, dynamic>.from(bike.toJson())
      ..remove('id')
      ..remove('tenant_id')
      ..remove('customer_id')
      ..remove('created_at')
      ..remove('updated_at');
    for (final column in const ['brand_id', 'model_id']) {
      if (clearCatalogLinks.contains(column) && payload[column] == null) {
        payload[column] = null;
      }
    }
    return payload;
  }

  /// Saves bicycle identity and optional profile truth as one PostgreSQL
  /// transaction. The operation key must be reused after an uncertain network
  /// outcome; the server will replay the committed aggregate instead of
  /// creating a duplicate or applying a partial save.
  ///
  /// El comando pasa por la bandeja del equipo (ítem 3): se respalda antes de
  /// enviarse, y si la respuesta se pierde queda pendiente con su llave aunque
  /// la app se cierre; una respuesta perdida con recibo vuelve como escrita.
  Future<BikeAggregateSaveResult> saveBikeAggregate({
    required Bike bike,
    required BikeProfile? profile,
    required String operationKey,
    DateTime? expectedBikeUpdatedAt,
    DateTime? expectedProfileUpdatedAt,
    WorkshopCommandTrigger trigger = WorkshopCommandTrigger.save,
    Set<String>? acknowledgedPendingCreations,
    Set<String> clearCatalogLinks = const {},
  }) async {
    try {
      final bikeId = bike.id;
      if (bikeId == null || bikeId.isEmpty) {
        throw ArgumentError('Atomic bicycle save requires a stable bike id');
      }

      final bikePayload = bikeAggregatePayload(
        bike,
        clearCatalogLinks: clearCatalogLinks,
      );
      final profilePayload = profile == null
          ? null
          : (Map<String, dynamic>.from(profile.toJson())
            ..remove('tenant_id')
            ..remove('bike_id')
            ..remove('created_at')
            ..remove('updated_at'));

      final run = await WorkshopCommandOutbox.shared.submit(
        await workshopCommandScope(),
        PendingWorkshopCommand(
          operationKey: operationKey,
          kind: WorkshopCommandKind.bikeAggregateSave,
          params: {
            'p_operation_key': operationKey,
            'p_bike_id': bikeId,
            'p_customer_id': bike.customerId,
            'p_expected_bike_updated_at':
                expectedBikeUpdatedAt?.toUtc().toIso8601String(),
            'p_expected_profile_updated_at':
                expectedProfileUpdatedAt?.toUtc().toIso8601String(),
            'p_bike_payload': bikePayload,
            'p_profile_payload': profilePayload,
          },
          createdAt: DateTime.now().toUtc(),
          bikeId: bikeId,
          label: _bikeCommandLabel(bike),
        ),
        trigger: trigger,
        // Un alta lleva la decisión de quien la crea: la bandeja no la
        // respalda si apareció otra alta de ese cliente que no vio.
        creationGuard: acknowledgedPendingCreations == null
            ? null
            : WorkshopCreationGuard(
                customerId: bike.customerId,
                acknowledgedBikeIds: acknowledgedPendingCreations,
              ),
      );

      final result = _wroteOrThrow(run, BikeAggregateSaveResult.fromJson);
      invalidateBikesCache();
      notifyListeners();
      return result;
    } catch (e) {
      if (kDebugMode) print('Error saving bike aggregate: $e');
      rethrow;
    }
  }

  /// Los parámetros de `save_mechanic_job_lines_v1` para la cabecera que
  /// cambió ([header], de [jobHeaderPatch]), las líneas del trabajo [jobId]
  /// y lo que «Configurar» confirmó de cada bici, sin la llave. Cada línea
  /// lleva su sistema y posición resueltos, como al escribirla suelta.
  Map<String, dynamic> buildJobLineSaveParams({
    required String jobId,
    required List<JobLineVersion>? seenLines,
    required List<JobLineToSave>? lines,
    required Map<String, List<BikeTechnicalFact>> bikeFacts,
    Map<String, Map<String, dynamic>> header = const {},
    List<JobBikeToSave>? jobBikes,
    bool invoice = false,
  }) =>
      jobLineSaveParams(
        jobId: jobId,
        header: header,
        invoice: invoice,
        seenLines: seenLines,
        lines: lines
            ?.map((line) => JobLineToSave(
                  clientKey: line.clientKey,
                  item: _withResolvedTargetMetadata(line.item),
                  persisted: line.persisted,
                  jobBikeKey: line.jobBikeKey,
                ))
            .toList(),
        bikeFacts: bikeFacts,
        jobBikes: jobBikes,
      );

  /// Guarda las líneas del trabajo y lo que «Configurar» confirmó de la bici
  /// en una sola transacción, con recibo por [operationKey]: un corte a mitad
  /// no deja líneas sin su ficha, un reintento con la misma llave devuelve el
  /// recibo y un cambio ajeno a las líneas se rechaza
  /// ([JobLinesChangedException]). Si la ficha no toma el dato, las líneas
  /// tampoco se guardan ([JobLineSaveBikeFactException]). Desde la app sólo
  /// escribe la ficha «Configurar»: lo que instala un trabajo terminado lo
  /// escribe el servidor (ítem 4).
  ///
  /// El comando completo y su llave se respaldan en la bandeja del equipo
  /// (por taller y cuenta) **antes** de enviarse, igual que el guardado de la
  /// bici: sin respaldo no se envía. Sin respuesta queda ahí aunque la app se
  /// cierre ([JobLineSavePendingException]); la reanudación o
  /// [settleJobLineSave] lo reenvía tal cual, y una respuesta perdida se
  /// resuelve con su recibo (`get_mechanic_job_line_save_v1`).
  ///
  /// [followUps] (la decisión de garantía y el cambio de estado de este
  /// guardado, de [warrantyDecisionCommand] y [statusTransitionCommand]) se
  /// respaldan en la misma escritura, detrás del guardado: si la app se
  /// cierra después de escribir las líneas, siguen en la bandeja y salen
  /// solos; si el guardado no se escribe, salen con él sin enviarse (punto 2
  /// del cierre, 2026-09-29).
  Future<JobLineSaveResult> saveJobLines({
    required String operationKey,
    required Map<String, dynamic> params,
    String? label,
    List<PendingWorkshopCommand> followUps = const [],
  }) async {
    final run = await WorkshopCommandOutbox.shared.submit(
      await workshopCommandScope(),
      PendingWorkshopCommand(
        operationKey: operationKey,
        kind: WorkshopCommandKind.jobLineSave,
        params: {...params, 'p_operation_key': operationKey},
        createdAt: DateTime.now().toUtc(),
        jobId: params['p_job_id'] as String,
        label: label,
      ),
      followUps: followUps,
    );
    return await _jobLineSaveResult(run);
  }

  /// Respalda [first] y, detrás, [followUps] en la bandeja del equipo sin
  /// enviarlos: la decisión de garantía y el cambio de estado de un guardado
  /// que no tiene líneas que mandar. Salen cuando quien los pidió los envía
  /// ([decideWarrantyClaim], [transitionJobStatus]) o con la reanudación.
  Future<void> stageJobCommands(
    PendingWorkshopCommand first, {
    List<PendingWorkshopCommand> followUps = const [],
  }) async {
    await WorkshopCommandOutbox.shared.enqueue(
      await workshopCommandScope(),
      first,
      followUps: followUps,
    );
  }

  /// Sube un adjunto del trabajo [jobId] (también el de un alta, con el id que
  /// el formulario ya eligió) y devuelve su URL. Se anota en la bandeja del
  /// equipo antes de subirse, a nombre de [ownerForm]: si ningún guardado se
  /// lo lleva, lo borra el formulario al cerrarse o el barrido de la próxima
  /// sesión, y nunca uno que algún trabajo muestra. Lanza
  /// [JobAttachmentNotAcceptedException] si no es una foto ni un PDF.
  Future<String> uploadJobAttachment({
    required String jobId,
    required Uint8List bytes,
    required String fileName,
    required String ownerForm,
  }) async {
    final extension = jobAttachmentExtension(fileName);
    if (extension == null) throw JobAttachmentNotAcceptedException(fileName);
    final scope = await workshopCommandScope();
    final objectPath =
        '${scope.tenantId}/$jobId/${const Uuid().v4()}$extension';
    await WorkshopCommandOutbox.shared.recordImageIntent(
      scope,
      PendingBikeImage(
        bucket: jobAttachmentsBucket,
        objectPath: objectPath,
        publicUrl: ImageService.publicUrlFor(jobAttachmentsBucket, objectPath),
        jobId: jobId,
        createdAt: DateTime.now().toUtc(),
        ownerForm: ownerForm,
      ),
    );
    final upload = await ImageService.uploadBytesToPath(
      bytes: bytes,
      bucket: jobAttachmentsBucket,
      objectPath: objectPath,
    );
    await WorkshopCommandOutbox.shared.markImageUploaded(scope, objectPath);
    return upload.publicUrl;
  }

  /// Agrega [urls] (ya subidos con [uploadJobAttachment]) a los adjuntos del
  /// trabajo por el mismo comando que el formulario, sólo con la cabecera:
  /// `image_urls` con lo que tenía recién leído como lo visto. Antes la tabla
  /// reescribía la fila completa del trabajo desde su caché, también lo que
  /// otra persona había cambiado mientras tanto. Si otro cambió los adjuntos
  /// en ese instante, el servidor lo rechaza ([JobHeaderChangedException]) y
  /// no se pisa nada.
  Future<JobLineSaveResult> addJobAttachments({
    required String jobId,
    required List<String> urls,
    String? label,
  }) async {
    final scope = await workshopCommandScope();
    final row = await Supabase.instance.client
        .from('mechanic_jobs')
        .select('image_urls')
        .eq('id', jobId)
        .eq('tenant_id', scope.tenantId)
        .maybeSingle();
    if (row == null) throw StateError('Trabajo no encontrado.');
    final seen = row['image_urls'];
    final current = seen is List ? seen.map((url) => '$url').toList() : [];
    return saveJobLines(
      operationKey: const Uuid().v4(),
      params: {
        'p_job_id': jobId,
        'p_seen_lines': null,
        'p_lines': null,
        'p_bike_facts': const [],
        'p_header': {
          'image_urls': {
            'value': [...current, ...urls],
            'expected': seen,
          },
        },
        'p_job_bikes': null,
        'p_invoice': false,
      },
      label: label,
    );
  }

  /// El guardado de líneas [operationKey] que quedó sin respuesta: si sigue
  /// en la bandeja, lo reenvía tal como se respaldó; si ya salió (lo resolvió
  /// la reanudación), su recibo dice si se escribió. Devuelve el recibo, o
  /// null si no se escribió y ya no está pendiente. Lanza
  /// [JobLineSavePendingException] si sigue sin respuesta, y lo que el
  /// servidor rechazó igual que [saveJobLines].
  Future<JobLineSaveResult?> settleJobLineSave(String operationKey) async {
    final scope = await workshopCommandScope();
    final WorkshopCommandRun run;
    try {
      run = await WorkshopCommandOutbox.shared.run(
        scope,
        operationKey,
        trigger: WorkshopCommandTrigger.retry,
      );
    } on StateError {
      final Object? receipt;
      try {
        receipt = await Supabase.instance.client.rpc(
          'get_mechanic_job_line_save_v1',
          params: {'p_operation_key': operationKey},
        );
      } catch (error) {
        if (classifyWorkshopCommandError(error) ==
            WorkshopCommandOutcome.offline) {
          throw const JobLineSavePendingException();
        }
        rethrow;
      }
      if (receipt is! Map) return null;
      final result =
          JobLineSaveResult.fromJson(Map<String, dynamic>.from(receipt));
      // El recibo no dice de qué trabajo es: se botan las listas.
      await _afterJobLineWrite(null);
      return result;
    }
    return await _jobLineSaveResult(run);
  }

  /// Los guardados de líneas de [jobId] que siguen en la bandeja del equipo,
  /// del más viejo al más nuevo (llamar después de reanudar).
  Future<List<String>> pendingJobLineSaves(String jobId) async {
    final pending = await WorkshopCommandOutbox.shared
        .pending(await workshopCommandScope(), jobId: jobId);
    return [
      for (final command in pending)
        if (command.kind == WorkshopCommandKind.jobLineSave)
          command.operationKey,
    ];
  }

  Future<JobLineSaveResult> _jobLineSaveResult(WorkshopCommandRun run) async {
    final response = run.response;
    if (run.outcome.wrote && response != null) {
      final result = JobLineSaveResult.fromJson(response);
      await _afterJobLineWrite(run.command.jobId);
      return result;
    }
    if (run.outcome == WorkshopCommandOutcome.offline) {
      throw JobLineSavePendingException(
        queued: run.error is WorkshopCommandQueuedException,
        busy: run.error is WorkshopCommandBusyException,
      );
    }
    throw classifyJobLineSaveError(
      run.error ??
          StateError('El comando ${run.command.operationKey} no escribió.'),
    );
  }

  /// Lo que un guardado de líneas de [jobId] dejó viejo se lee de nuevo antes
  /// de que el guardado vuelva: ese trabajo y sus bicis.
  ///
  /// **Por qué (2026-12-04).** Aquí se botaban las tres listas —664 trabajos,
  /// 575 bicis y 614 bicis de trabajos, 2,3 MB de JSON ese día, con 20
  /// trabajos activos— para enterarse de lo que le pasó a uno, y la tabla las
  /// bajaba de nuevo en cada guardado. Con la lista botada, además, el cambio
  /// de estado que seguía tampoco podía aplicarse sobre ella y la volvía a
  /// botar a media carga.
  ///
  /// Lo que no se puede leer de nuevo se bota como antes: no queda como
  /// verdad una lista que no se confirmó. Sin [jobId] se botan las tres.
  ///
  /// Una carga completa que venía en camino pudo leer antes de este guardado
  /// y publicar después, encima de lo que aquí se relee: deja de poder
  /// publicar, igual que cuando se botaban las listas. Quien la esperaba la
  /// pide de nuevo.
  Future<void> _afterJobLineWrite(String? jobId) async {
    final lease = _cacheScope.capture();
    if (jobId == null || jobId.isEmpty || lease == null) {
      invalidateBikesCache();
      invalidateJobsCache();
      invalidateJobBikesCache();
      if (!_isDisposed) notifyListeners();
      return;
    }
    _jobsLoad.detach();
    _bikesLoad.detach();
    _jobBikesLoad.detach();
    await Future.wait([
      _rereadJobAfterWrite(jobId, lease),
      // El comando también escribe las bicis del trabajo y su ficha.
      _rereadJobBikesAfterWrite(jobId, lease),
    ]);
    if (!_isDisposed) notifyListeners();
  }

  Future<void> _rereadJobAfterWrite(
    String jobId,
    AuthorityCacheLease lease,
  ) async {
    // Nadie tiene la lista: quien la pida la lee entera.
    if (_cachedJobs == null) return;
    try {
      // Por la misma lectura que piden los avisos: los de este guardado
      // llegan en este instante y se juntan con ella.
      await _jobRefreshes.request(jobId);
    } catch (_) {
      if (_cacheScope.owns(lease)) invalidateJobsCache();
    }
  }

  /// [jobId] cambió por un comando de este equipo que sí tiene recibo: se
  /// relee ese trabajo por la misma lectura que pide el aviso de la base (que
  /// llega en el mismo instante y se junta con ella), en vez de botar la
  /// lista.
  ///
  /// **Por qué (2026-12-06).** El alta, el descuento, editar y la boleta
  /// botaban la lista entera. En los 26 segundos que siguieron a una alta del
  /// sábado, el Mac del taller pidió unas 66 veces garantías, insumos,
  /// trabajos y tiempos de los 683 trabajos, para mostrar uno nuevo.
  ///
  /// Sin lista no hay nada que releer: se anota para una carga completa que
  /// venga en camino, que lo pide de nuevo al publicar. Sin [jobId] se bota
  /// la lista, como antes.
  void _rereadJobAfterCommand(String? jobId) {
    if (jobId == null || jobId.isEmpty) {
      invalidateJobsCache();
      return;
    }
    if (_cachedJobs == null) {
      _jobsChangedDuringLoad.note(jobId);
      return;
    }
    _refreshJobOnNotice(jobId);
  }

  Future<void> _rereadJobBikesAfterWrite(
    String jobId,
    AuthorityCacheLease lease,
  ) async {
    if (_cachedAllJobBikes == null && _cachedBikes == null) return;
    try {
      final data = await Supabase.instance.client
          .from('mechanic_job_bikes')
          .select('''
            *,
            bike:bikes(*),
            status:job_statuses(*)
          ''')
          .eq('tenant_id', lease.scope.tenantId)
          .eq('job_id', jobId)
          .order('order_index');
      if (!_cacheScope.owns(lease)) return;

      final jobBikes = [
        for (final row in data as List)
          MechanicJobBike.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
      if (jobBikes.any((jobBike) => jobBike.tenantId != lease.scope.tenantId)) {
        throw StateError(
          'Job bike query returned data outside the authority tenant',
        );
      }

      final cachedJobBikes = _cachedAllJobBikes;
      if (cachedJobBikes != null) {
        if (jobBikes.isEmpty) {
          cachedJobBikes.remove(jobId);
        } else {
          cachedJobBikes[jobId] = jobBikes;
        }
      }

      final cachedBikes = _cachedBikes;
      if (cachedBikes != null) {
        final bikes = List<Bike>.of(cachedBikes);
        for (final jobBike in jobBikes) {
          final bike = jobBike.bike;
          if (bike == null || bike.id == null) continue;
          final index = bikes.indexWhere((cached) => cached.id == bike.id);
          if (index >= 0) {
            bikes[index] = bike;
          } else {
            bikes.add(bike);
          }
        }
        bikes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _cachedBikes = bikes;
      }
    } catch (error) {
      debugPrint(
        '⚠️ [BikeshopService] Could not re-read the bikes of job $jobId: '
        '$error',
      );
      if (_cacheScope.owns(lease)) {
        invalidateJobBikesCache();
        invalidateBikesCache();
      }
    }
  }

  Future<BikeAggregateSaveResult?> getBikeAggregateSaveOperation(
    String operationKey,
  ) async {
    try {
      if (operationKey.trim().isEmpty) return null;
      final data = await Supabase.instance.client.rpc(
        'get_bike_aggregate_save_operation',
        params: {'p_operation_key': operationKey.trim()},
      );
      if (data == null) return null;
      if (data is! Map) {
        throw const FormatException('Invalid bicycle save receipt response');
      }
      final result = BikeAggregateSaveResult.fromJson(
        Map<String, dynamic>.from(data),
      );
      invalidateBikesCache();
      notifyListeners();
      return result;
    } catch (e) {
      if (kDebugMode) print('Error fetching bike save receipt: $e');
      rethrow;
    }
  }

  Future<Bike> createBike(Bike bike) async {
    try {
      final data = await _db.insert('bikes', bike.toJson());
      final createdBike = Bike.fromJson(data);
      await _logBikeRegisteredEvent(createdBike);
      invalidateBikesCache();
      notifyListeners();
      return createdBike;
    } catch (e) {
      if (kDebugMode) print('Error creating bike: $e');
      rethrow;
    }
  }

  Future<Bike> updateBike(Bike bike) async {
    try {
      if (bike.id == null || bike.id!.isEmpty) {
        throw Exception('ID de bicicleta inválido');
      }
      final data = await _db.update('bikes', bike.id!, bike.toJson());
      invalidateBikesCache();
      notifyListeners();
      return Bike.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating bike: $e');
      rethrow;
    }
  }

  Future<void> deleteBike(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de bicicleta inválido');
      await _db.delete('bikes', id);
      invalidateBikesCache();
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting bike: $e');
      rethrow;
    }
  }

  Future<BikeProfile?> getBikeProfile(String bikeId) async {
    try {
      if (bikeId.isEmpty) return null;
      final data = await Supabase.instance.client
          .from('bike_profiles')
          .select()
          .eq('bike_id', bikeId)
          .maybeSingle();

      return data != null ? BikeProfile.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching bike profile: $e');
      rethrow;
    }
  }

  Future<BikeRecordSnapshot?> getBikeRecordSnapshot(String bikeId) async {
    try {
      if (bikeId.isEmpty) return null;

      final bike = await getBikeById(bikeId);
      if (bike == null) return null;

      final profile = await getBikeProfile(bikeId);
      return BikeRecordSnapshot.fromBikeAndProfile(
        bike: bike,
        profile: profile,
      );
    } catch (e) {
      if (kDebugMode) print('Error fetching bike record snapshot: $e');
      rethrow;
    }
  }

  Future<List<BikeEvent>> getBikeEvents(String bikeId) async {
    try {
      if (bikeId.isEmpty) return const [];

      final response = await Supabase.instance.client
          .from('bike_events')
          .select()
          .eq('bike_id', bikeId)
          .order('event_date', ascending: false)
          .order('created_at', ascending: false);

      return (response as List)
          .map((json) => BikeEvent.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching bike events: $e');
      rethrow;
    }
  }

  Future<BikeEvent> createBikeEvent(BikeEvent event) async {
    try {
      final data = await _db.insert('bike_events', event.toJson());
      notifyListeners();
      return BikeEvent.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike event: $e');
      rethrow;
    }
  }

  Future<List<BikeSystemState>> getBikeSystemStates(String bikeId) async {
    try {
      if (bikeId.isEmpty) return const [];

      final response = await Supabase.instance.client
          .from('bike_system_states')
          .select()
          .eq('bike_id', bikeId)
          .order('system_key')
          .order('location_key');

      return (response as List)
          .map((json) => BikeSystemState.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching bike system states: $e');
      rethrow;
    }
  }

  Future<BikeSystemState> upsertBikeSystemState(BikeSystemState state) async {
    try {
      final response = await Supabase.instance.client
          .from('bike_system_states')
          .upsert(
            state.toJson(),
            onConflict: 'tenant_id,bike_id,system_key,location_key',
          )
          .select()
          .single();

      notifyListeners();
      return BikeSystemState.fromJson(response);
    } catch (e) {
      if (kDebugMode) print('Error upserting bike system state: $e');
      rethrow;
    }
  }

  Future<List<BikeComponentLifecycle>> getBikeComponentLifecycles(
    String bikeId, {
    bool activeOnly = false,
  }) async {
    try {
      if (bikeId.isEmpty) return const [];

      var query = Supabase.instance.client
          .from('bike_component_lifecycles')
          .select()
          .eq('bike_id', bikeId);

      if (activeOnly) {
        query = query.eq('status', 'installed');
      }

      final response = await query
          .order('installed_at', ascending: false)
          .order('created_at', ascending: false);

      return (response as List)
          .map((json) =>
              BikeComponentLifecycle.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching bike component lifecycles: $e');
      rethrow;
    }
  }

  Future<BikeComponentLifecycle> createBikeComponentLifecycle(
    BikeComponentLifecycle lifecycle,
  ) async {
    try {
      final data =
          await _db.insert('bike_component_lifecycles', lifecycle.toJson());
      notifyListeners();
      return BikeComponentLifecycle.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike component lifecycle: $e');
      rethrow;
    }
  }

  Future<List<BikeObservation>> getBikeObservations(
    String bikeId, {
    String? systemKey,
    String? componentSlotKey,
  }) async {
    try {
      if (bikeId.isEmpty) return const [];

      var query = Supabase.instance.client
          .from('bike_observations')
          .select()
          .eq('bike_id', bikeId);

      if (systemKey != null && systemKey.isNotEmpty) {
        query = query.eq('system_key', systemKey);
      }

      if (componentSlotKey != null && componentSlotKey.isNotEmpty) {
        query = query.eq('component_slot_key', componentSlotKey);
      }

      final response = await query
          .order('observed_at', ascending: false)
          .order('created_at', ascending: false);

      return (response as List)
          .map((json) => BikeObservation.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching bike observations: $e');
      rethrow;
    }
  }

  Future<BikeObservation> createBikeObservation(
      BikeObservation observation) async {
    try {
      final data = await _db.insert('bike_observations', observation.toJson());
      notifyListeners();
      return BikeObservation.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike observation: $e');
      rethrow;
    }
  }

  Future<List<BikeIntervention>> getBikeInterventions(
    String bikeId, {
    String? systemKey,
    String? componentSlotKey,
  }) async {
    try {
      if (bikeId.isEmpty) return const [];

      var query = Supabase.instance.client
          .from('bike_interventions')
          .select()
          .eq('bike_id', bikeId);

      if (systemKey != null && systemKey.isNotEmpty) {
        query = query.eq('system_key', systemKey);
      }

      if (componentSlotKey != null && componentSlotKey.isNotEmpty) {
        query = query.eq('component_slot_key', componentSlotKey);
      }

      final response = await query
          .order('performed_at', ascending: false)
          .order('created_at', ascending: false);

      return (response as List)
          .map(
              (json) => BikeIntervention.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching bike interventions: $e');
      rethrow;
    }
  }

  Future<BikeIntervention> createBikeIntervention(
    BikeIntervention intervention,
  ) async {
    try {
      final data =
          await _db.insert('bike_interventions', intervention.toJson());
      notifyListeners();
      return BikeIntervention.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike intervention: $e');
      rethrow;
    }
  }

  /// Devuelve, en palabras de taller, lo instalado que la ficha no tomó; la
  /// próxima sincronización del trabajo lo reintenta. Vacío si no hubo nada.
  /// Lo instalado lo escribe el servidor (`sync_job_installed_bike_facts_v1`);
  /// sin [applyInstalledFacts] no se pide, porque la transición que terminó
  /// el trabajo ya lo escribió en su misma transacción (ítem 4).
  Future<List<String>> syncBikeMemoryFromJob(
    String jobId, {
    bool swallowErrors = true,
    bool applyInstalledFacts = true,
  }) async {
    final installedProblems = <String>[];
    var completedJob = false;
    try {
      if (jobId.isEmpty) return installedProblems;

      final job = await getJobById(jobId);
      if (job == null || job.id == null) return installedProblems;
      completedJob =
          {JobStatus.finalizado, JobStatus.entregado}.contains(job.status);
      if (completedJob && applyInstalledFacts) {
        installedProblems.addAll(await _syncInstalledBikeFacts(job));
      }

      final jobBikes = await getJobBikes(jobId);
      final staleTargets = await _clearDerivedBikeMemoryForJob(
        jobId,
        tenantId: job.tenantId,
      );

      if (jobBikes.isEmpty) {
        await _refreshDerivedSystemStates(staleTargets.values);
        return installedProblems;
      }

      final jobItems = await getJobItems(jobId);
      final itemsByJobBikeId = <String?, List<MechanicJobItem>>{};
      for (final item in jobItems) {
        itemsByJobBikeId.putIfAbsent(item.jobBikeId, () => []).add(item);
      }
      final isCompleted = {
        JobStatus.finalizado,
        JobStatus.entregado,
      }.contains(job.status);

      for (final jobBike in jobBikes) {
        final bikeItems =
            itemsByJobBikeId[jobBike.id] ?? const <MechanicJobItem>[];
        await _syncJobBikeDiagnosisMemory(
            job: job, jobBike: jobBike, items: bikeItems);

        if (isCompleted) {
          await _syncCompletedJobBikeItems(
            job: job,
            jobBike: jobBike,
            items: bikeItems,
          );
        }
      }

      // Las líneas de General no entran en la memoria de ninguna bici:
      // General es lo que el cliente compra aparte, también con una sola bici
      // (dueño, 2026-10-01). Lo que antes se anotó desde General
      // (`job_general_item_sync`) se borra al volver a sincronizar el trabajo.

      await _refreshDerivedSystemStates(staleTargets.values);
    } catch (e) {
      if (kDebugMode) {
        print(
            '⚠️ [BikeshopService] Could not sync bike memory from job $jobId: $e');
      }
      if (!swallowErrors) rethrow;
      // Un fallo antes del parche (leer las líneas, la memoria) tampoco
      // aplicó lo instalado: se dice, en vez de devolver «sin problemas».
      if (completedJob) {
        installedProblems.add(
          'La ficha de la bici no se revisó contra lo instalado en este '
          'trabajo; se reintenta al guardarlo o volver a cambiar su estado.',
        );
      }
    }
    return installedProblems;
  }

  /// Lo que un servicio terminado dejó instalado cambia la ficha (hoy, las
  /// perforaciones de la rueda que armó el Enrayado). La regla y la escritura
  /// son del servidor (ítem 4, 2026-09-28): la app ya no calcula lo instalado
  /// ni busca recibos, sólo pide reaplicarlo y cuenta lo que no entró. Una
  /// línea de General no instala en ninguna bici (20261001195000).
  Future<List<String>> _syncInstalledBikeFacts(MechanicJob job) async {
    final jobId = job.id;
    if (jobId == null) return const [];
    try {
      final result = await _db.rpc(
        'sync_job_installed_bike_facts_v1',
        params: {'p_job_id': jobId},
      );
      return installedBikeFactProblemMessages(result);
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Installed facts of $jobId pending: $e');
      }
      return [
        'La ficha de la bici no se revisó contra lo instalado en '
            '${job.jobNumber ?? 'este trabajo'}; se reintenta al guardarlo o '
            'volver a cambiar su estado.',
      ];
    }
  }

  Future<List<String>> _safeSyncBikeMemoryForJob(
    String? jobId, {
    bool applyInstalledFacts = true,
  }) async {
    if (jobId == null || jobId.isEmpty) return const [];

    try {
      return await syncBikeMemoryFromJob(
        jobId,
        applyInstalledFacts: applyInstalledFacts,
      );
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Could not sync bike memory for $jobId: $e');
      }
      return const [
        'La ficha de la bici no se revisó contra lo instalado en este '
            'trabajo; se reintenta al guardarlo o volver a cambiar su estado.',
      ];
    }
  }

  Future<bool> _jobShouldSyncCompletedItemMemory(String? jobId) async {
    if (jobId == null || jobId.isEmpty) return false;

    try {
      final job = await getJobById(jobId);
      if (job == null) return false;

      return {
        JobStatus.finalizado,
        JobStatus.entregado,
      }.contains(job.status);
    } catch (e) {
      if (kDebugMode) {
        print(
            '⚠️ [BikeshopService] Could not determine bike sync status for $jobId: $e');
      }
      return false;
    }
  }

  Future<void> _syncJobBikeDiagnosisMemory({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required List<MechanicJobItem> items,
  }) async {
    final diagnosisSheet = jobBike.diagnosisSheet;
    final observedAt = _resolveJobBikeDiagnosisObservedAt(job, jobBike);
    final combinedText = [
      jobBike.workRequested,
      jobBike.diagnosis,
      jobBike.workPerformed,
      jobBike.technicianNotes,
    ]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' | ');

    if (diagnosisSheet.hasMeaningfulData) {
      await _syncDiagnosisSheetMemory(
        job: job,
        jobBike: jobBike,
        diagnosisSheet: diagnosisSheet,
        observedAt: observedAt,
      );

      if (combinedText.isNotEmpty) {
        await createBikeObservation(
          BikeObservation(
            tenantId: job.tenantId,
            bikeId: jobBike.bikeId,
            jobId: job.id,
            jobBikeId: jobBike.id,
            systemKey: 'general',
            location: BikeMemoryLocation.none,
            observationKind: BikeObservationKind.diagnosisSnapshot,
            observationKey: 'job_diagnosis_note',
            title: 'Notas del diagnóstico',
            summary: combinedText,
            severity: _inferSeverityFromText(combinedText),
            observedAt: observedAt,
            source: 'job_diagnosis_sync',
            sourceField: 'diagnosis',
            payload: {
              'job_number': job.jobNumber,
              'status': job.status.name,
              'template_key': diagnosisSheet.templateKey,
            },
          ),
        );
      }

      return;
    }

    if (combinedText.isEmpty) return;

    final inferredTargets = {
      for (final target in [
        ..._inferTargetsFromText(combinedText),
        ...items.expand(_inferTargetsFromItem),
      ])
        target.key: target,
    }.values.toList();

    final targets = inferredTargets.isEmpty
        ? <_BikeMemoryTarget>[
            const _BikeMemoryTarget(
              systemKey: 'general',
              componentSlotKey: null,
              location: BikeMemoryLocation.none,
              interventionType: BikeInterventionType.inspection,
              createsLifecycle: false,
            ),
          ]
        : inferredTargets;

    final severity = _inferSeverityFromText(combinedText);

    for (final target in targets) {
      final observation = BikeObservation(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: target.systemKey,
        componentSlotKey: target.componentSlotKey,
        location: target.location,
        observationKind: BikeObservationKind.diagnosisSnapshot,
        observationKey: 'job_diagnosis',
        title: 'Diagnóstico registrado',
        summary: combinedText,
        severity: severity,
        observedAt: observedAt,
        source: 'job_diagnosis_sync',
        sourceField: 'diagnosis',
        payload: {
          'job_number': job.jobNumber,
          'status': job.status.name,
          'client_request': jobBike.workRequested,
          'diagnosis': jobBike.diagnosis,
          'work_performed': jobBike.workPerformed,
          'technician_notes': jobBike.technicianNotes,
        },
      );
      await createBikeObservation(observation);

      if (target.systemKey != 'general') {
        await upsertBikeSystemState(
          BikeSystemState(
            tenantId: job.tenantId,
            bikeId: jobBike.bikeId,
            jobId: job.id,
            jobBikeId: jobBike.id,
            systemKey: target.systemKey,
            location: target.location,
            overallStatus: severity == BikeMemorySeverity.critical
                ? BikeSystemOverallStatus.critical
                : BikeSystemOverallStatus.attention,
            statusNote: _truncateForStateNote(combinedText),
            lastReviewedAt: observedAt,
            payload: {
              'source': 'job_diagnosis_sync',
              'job_number': job.jobNumber,
            },
          ),
        );
      }
    }
  }

  Future<void> _syncDiagnosisSheetMemory({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required MechanicJobDiagnosisSheet diagnosisSheet,
    required DateTime observedAt,
  }) async {
    await _syncDrivetrainDiagnosisSection(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      section: diagnosisSheet.drivetrain,
    );
    await _syncBrakeDiagnosisSection(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      systemKey: 'front_brake',
      title: 'Diagnóstico freno delantero',
      location: BikeMemoryLocation.front,
      section: diagnosisSheet.frontBrake,
    );
    await _syncBrakeDiagnosisSection(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      systemKey: 'rear_brake',
      title: 'Diagnóstico freno trasero',
      location: BikeMemoryLocation.rear,
      section: diagnosisSheet.rearBrake,
    );
  }

  Future<void> _syncDrivetrainDiagnosisSection({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required MechanicJobDiagnosisSheet diagnosisSheet,
    required DateTime observedAt,
    required DrivetrainDiagnosisSheet section,
  }) async {
    if (!section.hasMeaningfulData) return;

    final noteParts = <String>[];
    if (section.chainWearPercent != null) {
      noteParts.add(
        'Cadena ${_formatChainWearGaugeSummary(section.chainWearPercent!)}',
      );
    }
    _appendDiagnosisSummaryPart(
      noteParts,
      'Lubricación cadena',
      _diagnosisConditionLabel(section.chainLubricationStatus),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Cassette',
      _diagnosisConditionLabel(section.cassetteCondition),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Plato',
      _diagnosisConditionLabel(section.chainringCondition),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Cambio trasero',
      _diagnosisConditionLabel(section.rearDerailleurCondition),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Cambio delantero',
      _diagnosisConditionLabel(section.frontDerailleurCondition),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Shifter',
      _diagnosisConditionLabel(section.shifterCondition),
    );
    if (section.notes != null && section.notes!.trim().isNotEmpty) {
      noteParts.add(section.notes!.trim());
    }
    final summary = noteParts.join(' | ');

    await createBikeObservation(
      BikeObservation(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: 'drivetrain',
        location: BikeMemoryLocation.center,
        observationKind: BikeObservationKind.conditionAssessment,
        observationKey: 'diagnosis_sheet_drivetrain',
        title: 'Diagnóstico tren motriz',
        summary: summary.isEmpty ? null : summary,
        statusValue: section.overallStatus.dbValue,
        severity: _severityFromSystemStatus(section.overallStatus),
        observedAt: observedAt,
        source: 'job_diagnosis_sync',
        sourceField: 'diagnosis_sheet',
        payload: {
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
          'section': 'drivetrain',
          ...section.toJson(),
        },
      ),
    );

    await upsertBikeSystemState(
      BikeSystemState(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: 'drivetrain',
        location: BikeMemoryLocation.center,
        overallStatus: section.overallStatus,
        statusNote: summary.isEmpty ? null : _truncateForStateNote(summary),
        lastReviewedAt: observedAt,
        payload: {
          'source': 'diagnosis_sheet',
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
        },
      ),
    );

    if (section.chainWearPercent != null) {
      await createBikeObservation(
        BikeObservation(
          tenantId: job.tenantId,
          bikeId: jobBike.bikeId,
          jobId: job.id,
          jobBikeId: jobBike.id,
          systemKey: 'drivetrain',
          componentSlotKey: 'chain',
          location: BikeMemoryLocation.center,
          observationKind: BikeObservationKind.measurement,
          observationKey: 'chain_wear_percent',
          title: 'Medición desgaste de cadena',
          valueNumeric: section.chainWearPercent,
          unit: '%',
          severity: _severityFromWearPercent(section.chainWearPercent),
          observedAt: observedAt,
          source: 'job_diagnosis_sync',
          sourceField: 'diagnosis_sheet',
          payload: {
            'job_number': job.jobNumber,
            'template_key': diagnosisSheet.templateKey,
          },
        ),
      );
    }

    if (section.cassetteCondition != null &&
        section.cassetteCondition!.isNotEmpty) {
      await createBikeObservation(
        BikeObservation(
          tenantId: job.tenantId,
          bikeId: jobBike.bikeId,
          jobId: job.id,
          jobBikeId: jobBike.id,
          systemKey: 'drivetrain',
          componentSlotKey: 'cassette',
          location: BikeMemoryLocation.center,
          observationKind: BikeObservationKind.conditionAssessment,
          observationKey: 'cassette_condition',
          title: 'Estado del cassette',
          statusValue: section.cassetteCondition,
          summary: section.notes,
          severity: section.cassetteCondition == 'replace'
              ? BikeMemorySeverity.critical
              : (section.cassetteCondition == 'attention'
                  ? BikeMemorySeverity.warning
                  : null),
          observedAt: observedAt,
          source: 'job_diagnosis_sync',
          sourceField: 'diagnosis_sheet',
          payload: {
            'job_number': job.jobNumber,
            'template_key': diagnosisSheet.templateKey,
          },
        ),
      );
    }

    await _createDrivetrainConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      componentSlotKey: 'chain',
      observationKey: 'chain_lubrication_status',
      title: 'Estado lubricación de cadena',
      statusValue: section.chainLubricationStatus,
    );

    await _createDrivetrainConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      componentSlotKey: 'chainring',
      observationKey: 'chainring_condition',
      title: 'Estado del plato',
      statusValue: section.chainringCondition,
    );

    await _createDrivetrainConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      componentSlotKey: 'rear_derailleur',
      observationKey: 'rear_derailleur_condition',
      title: 'Estado cambio trasero',
      statusValue: section.rearDerailleurCondition,
    );

    await _createDrivetrainConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      componentSlotKey: 'front_derailleur',
      observationKey: 'front_derailleur_condition',
      title: 'Estado cambio delantero',
      statusValue: section.frontDerailleurCondition,
    );

    await _createDrivetrainConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      componentSlotKey: 'shifter',
      observationKey: 'shifter_condition',
      title: 'Estado shifter',
      statusValue: section.shifterCondition,
    );
  }

  Future<void> _syncBrakeDiagnosisSection({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required MechanicJobDiagnosisSheet diagnosisSheet,
    required DateTime observedAt,
    required String systemKey,
    required String title,
    required BikeMemoryLocation location,
    required BrakeDiagnosisSheet section,
  }) async {
    if (!section.hasMeaningfulData) return;

    final noteParts = <String>[];
    if (section.padWearPercent != null) {
      noteParts.add(
        'Desgaste pastillas ${section.padWearPercent!.toStringAsFixed(1)}%',
      );
    }
    _appendDiagnosisSummaryPart(
      noteParts,
      'Contaminacion pastillas',
      _diagnosisConditionLabel(section.padContaminationStatus),
    );
    if (section.rotorThicknessMm != null) {
      noteParts.add(
        'Rotor ${section.rotorThicknessMm!.toStringAsFixed(2)} mm',
      );
    }
    _appendDiagnosisSummaryPart(
      noteParts,
      'Alineacion rotor',
      _diagnosisConditionLabel(section.rotorTruenessStatus),
    );
    _appendDiagnosisSummaryPart(
      noteParts,
      'Contaminacion rotor',
      _diagnosisConditionLabel(section.rotorContaminationStatus),
    );
    if (section.symptomKeys.isNotEmpty) {
      noteParts.add(
        'Sintomas ${section.symptomKeys.map(_diagnosisSymptomLabel).whereType<String>().join(', ')}',
      );
    }
    if (section.notes != null && section.notes!.trim().isNotEmpty) {
      noteParts.add(section.notes!.trim());
    }
    final summary = noteParts.join(' | ');

    await createBikeObservation(
      BikeObservation(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: systemKey,
        location: location,
        observationKind: BikeObservationKind.conditionAssessment,
        observationKey: 'diagnosis_sheet_$systemKey',
        title: title,
        summary: summary.isEmpty ? null : summary,
        statusValue: section.overallStatus.dbValue,
        severity: _severityFromSystemStatus(section.overallStatus),
        observedAt: observedAt,
        source: 'job_diagnosis_sync',
        sourceField: 'diagnosis_sheet',
        payload: {
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
          'section': systemKey,
          ...section.toJson(),
        },
      ),
    );

    await upsertBikeSystemState(
      BikeSystemState(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: systemKey,
        location: location,
        overallStatus: section.overallStatus,
        statusNote: summary.isEmpty ? null : _truncateForStateNote(summary),
        lastReviewedAt: observedAt,
        payload: {
          'source': 'diagnosis_sheet',
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
        },
      ),
    );

    if (section.padWearPercent != null) {
      await createBikeObservation(
        BikeObservation(
          tenantId: job.tenantId,
          bikeId: jobBike.bikeId,
          jobId: job.id,
          jobBikeId: jobBike.id,
          systemKey: systemKey,
          componentSlotKey: 'brake_pad',
          location: location,
          observationKind: BikeObservationKind.measurement,
          observationKey: 'pad_wear_percent',
          title: 'Medición desgaste de pastillas',
          valueNumeric: section.padWearPercent,
          unit: '%',
          severity: _severityFromWearPercent(section.padWearPercent),
          observedAt: observedAt,
          source: 'job_diagnosis_sync',
          sourceField: 'diagnosis_sheet',
          payload: {
            'job_number': job.jobNumber,
            'template_key': diagnosisSheet.templateKey,
          },
        ),
      );
    }

    await _createBrakeConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      systemKey: systemKey,
      location: location,
      componentSlotKey: 'brake_pad',
      observationKey: 'pad_contamination_status',
      title: 'Contaminacion de pastillas',
      statusValue: section.padContaminationStatus,
    );

    if (section.rotorThicknessMm != null) {
      await createBikeObservation(
        BikeObservation(
          tenantId: job.tenantId,
          bikeId: jobBike.bikeId,
          jobId: job.id,
          jobBikeId: jobBike.id,
          systemKey: systemKey,
          componentSlotKey: 'rotor',
          location: location,
          observationKind: BikeObservationKind.measurement,
          observationKey: 'rotor_thickness_mm',
          title: 'Medición espesor de rotor',
          valueNumeric: section.rotorThicknessMm,
          unit: 'mm',
          severity: _severityFromRotorThickness(section.rotorThicknessMm),
          observedAt: observedAt,
          source: 'job_diagnosis_sync',
          sourceField: 'diagnosis_sheet',
          payload: {
            'job_number': job.jobNumber,
            'template_key': diagnosisSheet.templateKey,
          },
        ),
      );
    }

    await _createBrakeConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      systemKey: systemKey,
      location: location,
      componentSlotKey: 'rotor',
      observationKey: 'rotor_trueness_status',
      title: 'Alineacion del rotor',
      statusValue: section.rotorTruenessStatus,
    );

    await _createBrakeConditionObservation(
      job: job,
      jobBike: jobBike,
      diagnosisSheet: diagnosisSheet,
      observedAt: observedAt,
      systemKey: systemKey,
      location: location,
      componentSlotKey: 'rotor',
      observationKey: 'rotor_contamination_status',
      title: 'Contaminacion del rotor',
      statusValue: section.rotorContaminationStatus,
    );

    if (section.symptomKeys.isNotEmpty) {
      final symptomLabels = section.symptomKeys
          .map(_diagnosisSymptomLabel)
          .whereType<String>()
          .toList();
      await createBikeObservation(
        BikeObservation(
          tenantId: job.tenantId,
          bikeId: jobBike.bikeId,
          jobId: job.id,
          jobBikeId: jobBike.id,
          systemKey: systemKey,
          location: location,
          observationKind: BikeObservationKind.conditionAssessment,
          observationKey: 'brake_symptoms',
          title: 'Sintomas del freno',
          summary: symptomLabels.join(', '),
          severity: BikeMemorySeverity.warning,
          observedAt: observedAt,
          source: 'job_diagnosis_sync',
          sourceField: 'diagnosis_sheet',
          payload: {
            'job_number': job.jobNumber,
            'template_key': diagnosisSheet.templateKey,
            'symptom_keys': section.symptomKeys,
          },
        ),
      );
    }
  }

  Future<void> _createBrakeConditionObservation({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required MechanicJobDiagnosisSheet diagnosisSheet,
    required DateTime observedAt,
    required String systemKey,
    required BikeMemoryLocation location,
    required String componentSlotKey,
    required String observationKey,
    required String title,
    required String? statusValue,
  }) async {
    if (statusValue == null || statusValue.trim().isEmpty) return;

    await createBikeObservation(
      BikeObservation(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: systemKey,
        componentSlotKey: componentSlotKey,
        location: location,
        observationKind: BikeObservationKind.conditionAssessment,
        observationKey: observationKey,
        title: title,
        statusValue: statusValue,
        summary: _diagnosisConditionLabel(statusValue),
        severity: _severityFromDiagnosisCondition(statusValue),
        observedAt: observedAt,
        source: 'job_diagnosis_sync',
        sourceField: 'diagnosis_sheet',
        payload: {
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
        },
      ),
    );
  }

  Future<void> _createDrivetrainConditionObservation({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required MechanicJobDiagnosisSheet diagnosisSheet,
    required DateTime observedAt,
    required String componentSlotKey,
    required String observationKey,
    required String title,
    required String? statusValue,
  }) async {
    if (statusValue == null || statusValue.trim().isEmpty) return;

    await createBikeObservation(
      BikeObservation(
        tenantId: job.tenantId,
        bikeId: jobBike.bikeId,
        jobId: job.id,
        jobBikeId: jobBike.id,
        systemKey: 'drivetrain',
        componentSlotKey: componentSlotKey,
        location: BikeMemoryLocation.center,
        observationKind: BikeObservationKind.conditionAssessment,
        observationKey: observationKey,
        title: title,
        statusValue: statusValue,
        summary: _diagnosisConditionLabel(statusValue),
        severity: _severityFromDiagnosisCondition(statusValue),
        observedAt: observedAt,
        source: 'job_diagnosis_sync',
        sourceField: 'diagnosis_sheet',
        payload: {
          'job_number': job.jobNumber,
          'template_key': diagnosisSheet.templateKey,
        },
      ),
    );
  }

  BikeMemorySeverity? _severityFromSystemStatus(
    BikeSystemOverallStatus status,
  ) {
    switch (status) {
      case BikeSystemOverallStatus.ok:
      case BikeSystemOverallStatus.unknown:
        return null;
      case BikeSystemOverallStatus.attention:
        return BikeMemorySeverity.warning;
      case BikeSystemOverallStatus.critical:
        return BikeMemorySeverity.critical;
    }
  }

  BikeMemorySeverity? _severityFromWearPercent(double? value) {
    final normalized = normalizeDiagnosisWearPercent(value);
    if (normalized == null) return null;
    if (normalized >= 75) return BikeMemorySeverity.critical;
    if (normalized >= 50) return BikeMemorySeverity.warning;
    return null;
  }

  BikeMemorySeverity? _severityFromDiagnosisCondition(String? value) {
    switch (value) {
      case 'contaminated':
      case 'replace':
      case 'worn_out':
      case 'failing':
      case 'broken':
        return BikeMemorySeverity.critical;
      case 'dry':
      case 'dirty':
      case 'attention':
      case 'worn':
      case 'misaligned':
      case 'slow':
      case 'sticky':
        return BikeMemorySeverity.warning;
      default:
        return null;
    }
  }

  BikeMemorySeverity? _severityFromRotorThickness(double? value) {
    if (value == null) return null;
    if (value <= 1.5) return BikeMemorySeverity.critical;
    if (value <= 1.7) return BikeMemorySeverity.warning;
    return null;
  }

  void _appendDiagnosisSummaryPart(
    List<String> parts,
    String label,
    String? value,
  ) {
    if (value == null || value.trim().isEmpty) return;
    parts.add('$label $value');
  }

  String _formatChainWearGaugeSummary(double storedPercent) {
    final gaugeValue = storedPercent / 100;
    return gaugeValue.toStringAsFixed(gaugeValue >= 1 ? 1 : 2);
  }

  String? _diagnosisConditionLabel(String? value) {
    switch (value) {
      case 'ok':
        return 'OK';
      case 'light':
        return 'Leve';
      case 'moderate':
        return 'Moderado';
      case 'replace':
        return 'Reemplazar';
      case 'dry':
        return 'Seca';
      case 'dirty':
        return 'Sucio';
      case 'contaminated':
        return 'Contaminado';
      case 'attention':
        return 'Con atención';
      case 'worn':
        return 'Desgastado';
      case 'worn_out':
        return 'Muy desgastado';
      case 'misaligned':
        return 'Desalineado';
      case 'failing':
        return 'Con falla';
      case 'slow':
        return 'Lento';
      case 'sticky':
        return 'Pegado';
      case 'broken':
        return 'Roto';
      default:
        return null;
    }
  }

  String? _diagnosisSymptomLabel(String key) {
    switch (key) {
      case 'noise':
        return 'Ruido';
      case 'vibration':
        return 'Vibracion';
      case 'rubbing':
        return 'Roce constante';
      case 'low_power':
        return 'Poca potencia';
      case 'spongy_lever':
        return 'Manilla esponjosa';
      case 'intermittent':
        return 'Frenado intermitente';
      default:
        return null;
    }
  }

  Future<void> _syncCompletedJobBikeItems({
    required MechanicJob job,
    required MechanicJobBike jobBike,
    required List<MechanicJobItem> items,
  }) async {
    const source = 'job_item_sync';
    final performedAt = _resolveJobItemPerformedAt(job);

    for (final item in items) {
      final targets = _inferTargetsFromItem(item);
      if (targets.isEmpty) continue;

      for (final target in targets) {
        final existingIntervention = await _findExistingDerivedIntervention(
          jobId: job.id!,
          bikeId: jobBike.bikeId,
          target: target,
          item: item,
          source: source,
        );

        String? fromLifecycleId;
        String? toLifecycleId;

        if (target.createsLifecycle && target.componentSlotKey != null) {
          final currentLifecycle = await _findCurrentLifecycle(
            bikeId: jobBike.bikeId,
            componentSlotKey: target.componentSlotKey!,
            location: target.location,
          );

          final currentMatchesThisJob = currentLifecycle != null &&
              currentLifecycle.jobId == job.id &&
              currentLifecycle.productId == item.productId &&
              currentLifecycle.serviceProductId == item.serviceProductId &&
              currentLifecycle.componentLabel == item.productName;

          if (currentLifecycle != null) {
            fromLifecycleId = currentLifecycle.id;
          }

          if (!currentMatchesThisJob) {
            if (currentLifecycle != null && currentLifecycle.id != null) {
              await Supabase.instance.client
                  .from('bike_component_lifecycles')
                  .update({
                    'status': BikeComponentLifecycleStatus.superseded.dbValue,
                    'removed_at': performedAt.toUtc().toIso8601String(),
                    'removal_reason': 'replaced',
                  })
                  .eq('id', currentLifecycle.id!)
                  .eq('tenant_id', job.tenantId);
            }

            final newLifecycle = await createBikeComponentLifecycle(
              BikeComponentLifecycle(
                tenantId: job.tenantId,
                bikeId: jobBike.bikeId,
                jobId: job.id,
                jobBikeId: jobBike.id,
                mechanicJobItemId: item.id,
                productId: item.productId,
                serviceProductId: item.serviceProductId,
                systemKey: target.systemKey,
                componentSlotKey: target.componentSlotKey!,
                location: target.location,
                componentLabel: item.productName,
                status: BikeComponentLifecycleStatus.installed,
                installedAt: performedAt,
                source: source,
                notes: item.notes,
                payload: {
                  'job_number': job.jobNumber,
                  'item_type': item.itemType,
                },
              ),
            );
            toLifecycleId = newLifecycle.id;
          } else {
            toLifecycleId = currentLifecycle.id;
          }
        }

        final interventionPayload = {
          'job_number': job.jobNumber,
          'item_type': item.itemType,
          'product_name': item.productName,
          'quantity': item.quantity,
          'unit_price': item.unitPrice,
          'total_price': item.totalPrice,
          'notes': item.notes,
        };

        if (existingIntervention == null) {
          await createBikeIntervention(
            BikeIntervention(
              tenantId: job.tenantId,
              bikeId: jobBike.bikeId,
              jobId: job.id,
              jobBikeId: jobBike.id,
              mechanicJobItemId: item.id,
              productId: item.productId,
              serviceProductId: item.serviceProductId,
              fromLifecycleId: fromLifecycleId,
              toLifecycleId: toLifecycleId,
              systemKey: target.systemKey,
              componentSlotKey: target.componentSlotKey,
              location: target.location,
              interventionType: target.interventionType,
              title: _buildInterventionTitle(target, item),
              summary: _buildInterventionSummary(item),
              performedAt: performedAt,
              source: source,
              payload: interventionPayload,
            ),
          );
        } else if (existingIntervention.id != null) {
          await Supabase.instance.client
              .from('bike_interventions')
              .update({
                'mechanic_job_item_id': item.id,
                'product_id': item.productId,
                'service_product_id': item.serviceProductId,
                'from_lifecycle_id': fromLifecycleId,
                'to_lifecycle_id': toLifecycleId,
                'summary': _buildInterventionSummary(item),
                'performed_at': performedAt.toUtc().toIso8601String(),
                'payload': interventionPayload,
              })
              .eq('id', existingIntervention.id!)
              .eq('tenant_id', job.tenantId);
        }

        await upsertBikeSystemState(
          BikeSystemState(
            tenantId: job.tenantId,
            bikeId: jobBike.bikeId,
            jobId: job.id,
            jobBikeId: jobBike.id,
            systemKey: target.systemKey,
            location: target.location,
            overallStatus: BikeSystemOverallStatus.ok,
            statusNote:
                _truncateForStateNote(_buildInterventionTitle(target, item)),
            lastReviewedAt: performedAt,
            payload: {
              'source': source,
              'job_number': job.jobNumber,
            },
          ),
        );
      }
    }
  }

  DateTime _resolveJobBikeDiagnosisObservedAt(
    MechanicJob job,
    MechanicJobBike jobBike,
  ) {
    return jobBike.diagnosisSheetUpdatedAt ??
        job.statusUpdatedAt ??
        job.diagnosticSentAt ??
        job.startedAt ??
        job.arrivalDate;
  }

  DateTime _resolveJobItemPerformedAt(MechanicJob job) {
    return job.completedAt ??
        job.deliveredAt ??
        job.statusUpdatedAt ??
        job.startedAt ??
        job.arrivalDate;
  }

  DateTime _resolveJobCompletionEventAt(MechanicJob job) {
    if (job.status == JobStatus.entregado) {
      return job.deliveredAt ??
          job.completedAt ??
          job.statusUpdatedAt ??
          job.arrivalDate;
    }

    return job.completedAt ??
        job.statusUpdatedAt ??
        job.deliveredAt ??
        job.arrivalDate;
  }

  Future<Map<String, _BikeSystemStateTarget>> _clearDerivedBikeMemoryForJob(
    String jobId, {
    required String tenantId,
  }) async {
    final targets = <String, _BikeSystemStateTarget>{};

    void registerTarget({
      String? bikeId,
      String? systemKey,
      String? locationKey,
    }) {
      if (bikeId == null || bikeId.isEmpty) return;
      if (systemKey == null || systemKey.isEmpty) return;

      final target = _BikeSystemStateTarget(
        tenantId: tenantId,
        bikeId: bikeId,
        systemKey: systemKey,
        location: BikeMemoryLocation.fromDbValue(locationKey),
      );
      targets[target.key] = target;
    }

    try {
      final observationRows = await Supabase.instance.client
          .from('bike_observations')
          .select('id,bike_id,system_key,location_key')
          .eq('job_id', jobId)
          .inFilter('source', _derivedJobObservationSources);

      for (final row in observationRows as List) {
        final json = row as Map<String, dynamic>;
        registerTarget(
          bikeId: json['bike_id']?.toString(),
          systemKey: json['system_key']?.toString(),
          locationKey: json['location_key']?.toString(),
        );
      }

      if ((observationRows as List).isNotEmpty) {
        await Supabase.instance.client
            .from('bike_observations')
            .delete()
            .eq('job_id', jobId)
            .eq('tenant_id', tenantId)
            .inFilter('source', _derivedJobObservationSources);
      }

      final stateRows = await Supabase.instance.client
          .from('bike_system_states')
          .select('id,bike_id,system_key,location_key,payload')
          .eq('job_id', jobId);

      final derivedStateIds = <String>[];
      for (final row in stateRows as List) {
        final json = row as Map<String, dynamic>;
        final payload = json['payload'] is Map
            ? Map<String, dynamic>.from(json['payload'] as Map)
            : const <String, dynamic>{};
        final source = payload['source']?.toString();
        if (!_derivedJobStateSources.contains(source)) continue;

        final id = json['id']?.toString();
        if (id != null && id.isNotEmpty) {
          derivedStateIds.add(id);
        }

        registerTarget(
          bikeId: json['bike_id']?.toString(),
          systemKey: json['system_key']?.toString(),
          locationKey: json['location_key']?.toString(),
        );
      }

      if (derivedStateIds.isNotEmpty) {
        await Supabase.instance.client
            .from('bike_system_states')
            .delete()
            .eq('tenant_id', tenantId)
            .inFilter('id', derivedStateIds);
      }

      final interventionRows = await Supabase.instance.client
          .from('bike_interventions')
          .select(
              'id,bike_id,system_key,location_key,from_lifecycle_id,to_lifecycle_id')
          .eq('job_id', jobId)
          .inFilter('source', _derivedJobItemSources);

      final interventionIds = <String>[];
      final previousLifecycleIds = <String>{};
      final deletedLifecycleIds = <String>{};

      for (final row in interventionRows as List) {
        final json = row as Map<String, dynamic>;
        final id = json['id']?.toString();
        if (id != null && id.isNotEmpty) {
          interventionIds.add(id);
        }

        final fromLifecycleId = json['from_lifecycle_id']?.toString();
        if (fromLifecycleId != null && fromLifecycleId.isNotEmpty) {
          previousLifecycleIds.add(fromLifecycleId);
        }

        final toLifecycleId = json['to_lifecycle_id']?.toString();
        if (toLifecycleId != null && toLifecycleId.isNotEmpty) {
          deletedLifecycleIds.add(toLifecycleId);
        }

        registerTarget(
          bikeId: json['bike_id']?.toString(),
          systemKey: json['system_key']?.toString(),
          locationKey: json['location_key']?.toString(),
        );
      }

      if (interventionIds.isNotEmpty) {
        await Supabase.instance.client
            .from('bike_interventions')
            .delete()
            .eq('tenant_id', tenantId)
            .inFilter('id', interventionIds);
      }

      final lifecycleRows = await Supabase.instance.client
          .from('bike_component_lifecycles')
          .select('id,bike_id,system_key,component_slot_key,location_key')
          .eq('job_id', jobId)
          .inFilter('source', _derivedJobItemSources);

      for (final row in lifecycleRows as List) {
        final json = row as Map<String, dynamic>;
        final id = json['id']?.toString();
        if (id != null && id.isNotEmpty) {
          deletedLifecycleIds.add(id);
        }

        registerTarget(
          bikeId: json['bike_id']?.toString(),
          systemKey: json['system_key']?.toString(),
          locationKey: json['location_key']?.toString(),
        );
      }

      if (deletedLifecycleIds.isNotEmpty) {
        await Supabase.instance.client
            .from('bike_component_lifecycles')
            .delete()
            .eq('tenant_id', tenantId)
            .inFilter('id', deletedLifecycleIds.toList());
      }

      await _restoreSupersededLifecycles(
        tenantId: tenantId,
        previousLifecycleIds: previousLifecycleIds,
        deletedLifecycleIds: deletedLifecycleIds,
      );
    } catch (e) {
      if (kDebugMode) {
        print(
            '⚠️ [BikeshopService] Could not clear derived bike memory for job $jobId: $e');
      }
    }

    return targets;
  }

  Future<void> _restoreSupersededLifecycles({
    required String tenantId,
    required Set<String> previousLifecycleIds,
    required Set<String> deletedLifecycleIds,
  }) async {
    if (previousLifecycleIds.isEmpty) return;

    try {
      final previousRows = await Supabase.instance.client
          .from('bike_component_lifecycles')
          .select('id,bike_id,component_slot_key,location_key,status')
          .inFilter('id', previousLifecycleIds.toList())
          .eq('tenant_id', tenantId);

      for (final row in previousRows as List) {
        final json = row as Map<String, dynamic>;
        final lifecycleId = json['id']?.toString();
        if (lifecycleId == null || lifecycleId.isEmpty) continue;
        if (deletedLifecycleIds.contains(lifecycleId)) continue;

        final bikeId = json['bike_id']?.toString();
        final componentSlotKey = json['component_slot_key']?.toString();
        final locationKey = json['location_key']?.toString();

        if (bikeId == null ||
            bikeId.isEmpty ||
            componentSlotKey == null ||
            componentSlotKey.isEmpty) {
          continue;
        }

        final installedRows = await Supabase.instance.client
            .from('bike_component_lifecycles')
            .select('id')
            .eq('bike_id', bikeId)
            .eq('component_slot_key', componentSlotKey)
            .eq('location_key', locationKey ?? BikeMemoryLocation.none.dbValue)
            .eq('status', BikeComponentLifecycleStatus.installed.dbValue)
            .not('id', 'eq', lifecycleId)
            .limit(1);

        if ((installedRows as List).isNotEmpty) continue;

        await Supabase.instance.client
            .from('bike_component_lifecycles')
            .update({
              'status': BikeComponentLifecycleStatus.installed.dbValue,
              'removed_at': null,
              'removal_reason': null,
            })
            .eq('id', lifecycleId)
            .eq('tenant_id', tenantId);
      }
    } catch (e) {
      if (kDebugMode) {
        print(
            '⚠️ [BikeshopService] Could not restore superseded lifecycles: $e');
      }
    }
  }

  Future<void> _refreshDerivedSystemStates(
    Iterable<_BikeSystemStateTarget> targets,
  ) async {
    for (final target in targets) {
      await _refreshDerivedSystemState(target);
    }
  }

  Future<void> _refreshDerivedSystemState(
    _BikeSystemStateTarget target,
  ) async {
    try {
      final observationRows = await Supabase.instance.client
          .from('bike_observations')
          .select()
          .eq('bike_id', target.bikeId)
          .eq('system_key', target.systemKey)
          .eq('location_key', target.location.dbValue)
          .eq('tenant_id', target.tenantId)
          .order('observed_at', ascending: false)
          .order('created_at', ascending: false)
          .limit(12);

      final observations = (observationRows as List)
          .map((row) => BikeObservation.fromJson(row as Map<String, dynamic>))
          .toList();

      final interventionRows = await Supabase.instance.client
          .from('bike_interventions')
          .select()
          .eq('bike_id', target.bikeId)
          .eq('system_key', target.systemKey)
          .eq('location_key', target.location.dbValue)
          .eq('tenant_id', target.tenantId)
          .order('performed_at', ascending: false)
          .order('created_at', ascending: false)
          .limit(1);

      final observationState =
          _buildDerivedSystemStateFromObservations(observations);
      final interventionState = (interventionRows as List).isNotEmpty
          ? _buildDerivedSystemStateFromIntervention(
              BikeIntervention.fromJson(
                interventionRows.first,
              ),
            )
          : null;

      BikeSystemState? nextState;
      if (observationState != null && interventionState != null) {
        final observationAt = observationState.lastReviewedAt;
        final interventionAt = interventionState.lastReviewedAt;
        if (observationAt == null) {
          nextState = interventionState;
        } else if (interventionAt == null ||
            observationAt.isAfter(interventionAt)) {
          nextState = observationState;
        } else {
          nextState = interventionState;
        }
      } else {
        nextState = observationState ?? interventionState;
      }

      if (nextState == null) {
        await Supabase.instance.client
            .from('bike_system_states')
            .delete()
            .eq('bike_id', target.bikeId)
            .eq('system_key', target.systemKey)
            .eq('location_key', target.location.dbValue)
            .eq('tenant_id', target.tenantId);
        return;
      }

      await upsertBikeSystemState(nextState);
    } catch (e) {
      if (kDebugMode) {
        print(
            '⚠️ [BikeshopService] Could not refresh derived state for ${target.key}: $e');
      }
    }
  }

  BikeSystemState? _buildDerivedSystemStateFromObservations(
    List<BikeObservation> observations,
  ) {
    for (final observation in observations) {
      final status = _deriveSystemStatusFromObservation(observation);
      if (status == null) continue;

      final noteSource = observation.summary?.trim().isNotEmpty == true
          ? observation.summary!.trim()
          : observation.title;

      return BikeSystemState(
        tenantId: observation.tenantId,
        bikeId: observation.bikeId,
        jobId: observation.jobId,
        jobBikeId: observation.jobBikeId,
        systemKey: observation.systemKey,
        location: observation.location,
        overallStatus: status,
        statusNote: _truncateForStateNote(noteSource),
        lastReviewedAt: observation.observedAt,
        payload: {
          'source': observation.source,
          'job_number': observation.payload['job_number'],
          'derived_from': 'observation',
          'observation_key': observation.observationKey,
        },
      );
    }

    return null;
  }

  BikeSystemState _buildDerivedSystemStateFromIntervention(
    BikeIntervention intervention,
  ) {
    final noteSource = intervention.summary?.trim().isNotEmpty == true
        ? intervention.summary!.trim()
        : intervention.title;

    return BikeSystemState(
      tenantId: intervention.tenantId,
      bikeId: intervention.bikeId,
      jobId: intervention.jobId,
      jobBikeId: intervention.jobBikeId,
      systemKey: intervention.systemKey,
      location: intervention.location,
      overallStatus: BikeSystemOverallStatus.ok,
      statusNote: _truncateForStateNote(noteSource),
      lastReviewedAt: intervention.performedAt,
      payload: {
        'source': intervention.source,
        'job_number': intervention.payload['job_number'],
        'derived_from': 'intervention',
        'intervention_type': intervention.interventionType.dbValue,
      },
    );
  }

  BikeSystemOverallStatus? _deriveSystemStatusFromObservation(
    BikeObservation observation,
  ) {
    final explicitStatus = observation.statusValue?.trim();
    if (explicitStatus != null && explicitStatus.isNotEmpty) {
      for (final status in BikeSystemOverallStatus.values) {
        if (status.dbValue == explicitStatus) {
          return status;
        }
      }
    }

    switch (observation.severity) {
      case BikeMemorySeverity.critical:
        return BikeSystemOverallStatus.critical;
      case BikeMemorySeverity.warning:
        return BikeSystemOverallStatus.attention;
      case BikeMemorySeverity.info:
        return BikeSystemOverallStatus.ok;
      case null:
        break;
    }

    if (observation.observationKind == BikeObservationKind.confirmation) {
      return BikeSystemOverallStatus.ok;
    }

    return null;
  }

  Future<BikeIntervention?> _findExistingDerivedIntervention({
    required String jobId,
    required String bikeId,
    required _BikeMemoryTarget target,
    required MechanicJobItem item,
    required String source,
  }) async {
    try {
      var query = Supabase.instance.client
          .from('bike_interventions')
          .select()
          .eq('job_id', jobId)
          .eq('bike_id', bikeId)
          .eq('system_key', target.systemKey)
          .eq('location_key', target.location.dbValue)
          .eq('source', source);

      if (target.componentSlotKey != null) {
        query = query.eq('component_slot_key', target.componentSlotKey!);
      } else {
        query = query.eq('title', _buildInterventionTitle(target, item));
      }

      final data = await query.limit(1);
      if (data.isNotEmpty) {
        return BikeIntervention.fromJson(data.first);
      }
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Could not fetch existing intervention: $e');
      }
    }
    return null;
  }

  Future<BikeComponentLifecycle?> _findCurrentLifecycle({
    required String bikeId,
    required String componentSlotKey,
    required BikeMemoryLocation location,
  }) async {
    try {
      final data = await Supabase.instance.client
          .from('bike_component_lifecycles')
          .select()
          .eq('bike_id', bikeId)
          .eq('component_slot_key', componentSlotKey)
          .eq('location_key', location.dbValue)
          .eq('status', BikeComponentLifecycleStatus.installed.dbValue)
          .limit(1);

      if (data.isNotEmpty) {
        return BikeComponentLifecycle.fromJson(data.first);
      }
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Could not fetch current lifecycle: $e');
      }
    }
    return null;
  }

  static const Map<String, Map<BikeMemoryLocation, String>>
      _kPerWheelSystemKeys = {
    'wheels': {
      BikeMemoryLocation.front: 'front_wheel',
      BikeMemoryLocation.rear: 'rear_wheel',
    },
    'brakes': {
      BikeMemoryLocation.front: 'front_brake',
      BikeMemoryLocation.rear: 'rear_brake',
    },
  };

  List<_BikeMemoryTarget> _inferTargetsFromItem(
    MechanicJobItem item, {
    bool preferStoredMetadata = true,
  }) {
    if (preferStoredMetadata &&
        item.systemKey != null &&
        item.systemKey!.isNotEmpty) {
      // Una línea de «ambas ruedas» no se divide: queda en el sistema de la
      // bici completa (`wheels`, `brakes`) con `none`, y la memoria la lleva a
      // cada rueda con el mismo resolvedor que la ficha y el diagnóstico.
      final perPosition = _kPerWheelSystemKeys[item.systemKey];
      final positions =
          perPosition != null && item.location == BikeMemoryLocation.none
              ? serviceWheelPositions(
                  BikeMemoryLocation.none,
                  item.serviceConfigurationData ?? const <String, dynamic>{},
                )
              : const <BikeMemoryLocation>{};
      if (perPosition != null && positions.length == 2) {
        return [
          for (final position in const [
            BikeMemoryLocation.front,
            BikeMemoryLocation.rear,
          ])
            _BikeMemoryTarget(
              systemKey: perPosition[position]!,
              componentSlotKey: item.componentSlotKey,
              location: position,
              interventionType: _defaultInterventionTypeForStoredTarget(item),
              createsLifecycle: _defaultCreatesLifecycleForStoredTarget(item),
            ),
        ];
      }
      return [
        _BikeMemoryTarget(
          systemKey: item.systemKey!,
          componentSlotKey: item.componentSlotKey,
          location: item.location,
          interventionType: _defaultInterventionTypeForStoredTarget(item),
          createsLifecycle: _defaultCreatesLifecycleForStoredTarget(item),
        ),
      ];
    }

    final fullText = _normalizeText('${item.productName} ${item.notes ?? ''}');
    final location = item.location != BikeMemoryLocation.none
        ? item.location
        : _inferLocationFromText(fullText);
    final isServiceItem =
        item.itemType == 'service' || item.serviceProductId != null;

    // El nombre de la línea dice qué se hizo. Las notas de un servicio con
    // asistente son sus respuestas, que describen la bici: «Tipo de freno:
    // Disco hidráulico» llevaba un Enrayado de rueda al freno trasero
    // (recorrido C1/C4 nativo, 2026-09-30). Las notas cuentan sólo si el
    // nombre no dice nada.
    final byName = _inferTargetsFromHaystack(
      _normalizeText(item.productName),
      location: location,
      isServiceItem: isServiceItem,
    );
    if (byName.isNotEmpty) return byName;
    return _inferTargetsFromHaystack(
      fullText,
      location: location,
      isServiceItem: isServiceItem,
    );
  }

  List<_BikeMemoryTarget> _inferTargetsFromHaystack(
    String haystack, {
    required BikeMemoryLocation location,
    required bool isServiceItem,
  }) {
    if (_containsAny(haystack, ['cadena', 'chain'])) {
      return [
        _BikeMemoryTarget(
          systemKey: 'drivetrain',
          componentSlotKey: isServiceItem ? null : 'chain',
          location: BikeMemoryLocation.none,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['cassette', 'piñon', 'pinon'])) {
      return [
        _BikeMemoryTarget(
          systemKey: 'drivetrain',
          componentSlotKey: isServiceItem ? null : 'cassette',
          location: BikeMemoryLocation.none,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['plato', 'chainring', 'corona'])) {
      return [
        _BikeMemoryTarget(
          systemKey: 'drivetrain',
          componentSlotKey: isServiceItem ? null : 'chainring',
          location: BikeMemoryLocation.none,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['hanger', 'patilla'])) {
      return [
        _BikeMemoryTarget(
          systemKey: 'drivetrain',
          componentSlotKey: isServiceItem ? null : 'derailleur_hanger',
          location: BikeMemoryLocation.none,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['rotor', 'disco'])) {
      final brakeSystem = _brakeSystemForLocation(location);
      return [
        _BikeMemoryTarget(
          systemKey: brakeSystem,
          componentSlotKey:
              isServiceItem ? null : _slotForLocation(location, 'rotor'),
          location: location,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['pastilla', 'pad'])) {
      final brakeSystem = _brakeSystemForLocation(location);
      return [
        _BikeMemoryTarget(
          systemKey: brakeSystem,
          componentSlotKey:
              isServiceItem ? null : _slotForLocation(location, 'pads'),
          location: location,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(haystack, ['freno', 'brake', 'sangrado', 'bleed'])) {
      return [
        _BikeMemoryTarget(
          systemKey: _brakeSystemForLocation(location),
          componentSlotKey: null,
          location: location,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.adjustment,
          createsLifecycle: false,
        ),
      ];
    }

    if (_containsAny(haystack, ['cubierta', 'neumatic', 'tire', 'tyre'])) {
      return [
        _BikeMemoryTarget(
          systemKey: _wheelSystemForLocation(location),
          componentSlotKey:
              isServiceItem ? null : _slotForLocation(location, 'tire'),
          location: location,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.replacement,
          createsLifecycle: !isServiceItem,
        ),
      ];
    }

    if (_containsAny(
        haystack, ['rueda', 'wheel', 'centrado', 'rayo', 'aro', 'llanta'])) {
      return [
        _BikeMemoryTarget(
          systemKey: _wheelSystemForLocation(location),
          componentSlotKey: null,
          location: location,
          interventionType: isServiceItem
              ? BikeInterventionType.service
              : BikeInterventionType.adjustment,
          createsLifecycle: false,
        ),
      ];
    }

    return const [];
  }

  List<_BikeMemoryTarget> _inferTargetsFromText(String text) {
    final normalized = _normalizeText(text);
    final targets = <String, _BikeMemoryTarget>{};

    void add(_BikeMemoryTarget target) {
      targets[target.key] = target;
    }

    if (_containsAny(normalized, [
      'cadena',
      'cassette',
      'desviador',
      'cambio',
      'transmision',
      'transmisión',
      'drivetrain'
    ])) {
      add(const _BikeMemoryTarget(
        systemKey: 'drivetrain',
        componentSlotKey: null,
        location: BikeMemoryLocation.none,
        interventionType: BikeInterventionType.inspection,
        createsLifecycle: false,
      ));
    }

    if (_containsAny(
        normalized, ['freno', 'rotor', 'disco', 'pastilla', 'brake'])) {
      final location = _inferLocationFromText(normalized);
      add(_BikeMemoryTarget(
        systemKey: _brakeSystemForLocation(location),
        componentSlotKey: null,
        location: location,
        interventionType: BikeInterventionType.inspection,
        createsLifecycle: false,
      ));
    }

    if (_containsAny(normalized,
        ['rueda', 'aro', 'llanta', 'rayo', 'neumatic', 'cubierta', 'wheel'])) {
      final location = _inferLocationFromText(normalized);
      add(_BikeMemoryTarget(
        systemKey: _wheelSystemForLocation(location),
        componentSlotKey: null,
        location: location,
        interventionType: BikeInterventionType.inspection,
        createsLifecycle: false,
      ));
    }

    return targets.values.toList();
  }

  BikeMemorySeverity _inferSeverityFromText(String text) {
    final normalized = _normalizeText(text);
    if (_containsAny(normalized, [
      'quebrad',
      'roto',
      'critico',
      'crítico',
      'urgente',
      'peligro',
      'sin freno',
    ])) {
      return BikeMemorySeverity.critical;
    }
    return BikeMemorySeverity.warning;
  }

  BikeMemoryLocation _inferLocationFromText(String text) {
    if (_containsAny(text, ['delanter', 'front'])) {
      return BikeMemoryLocation.front;
    }
    if (_containsAny(text, ['traser', 'rear'])) {
      return BikeMemoryLocation.rear;
    }
    if (_containsAny(text, ['izquierd', 'left'])) {
      return BikeMemoryLocation.left;
    }
    if (_containsAny(text, ['derech', 'right'])) {
      return BikeMemoryLocation.right;
    }
    if (_containsAny(text, ['centro', 'center'])) {
      return BikeMemoryLocation.center;
    }
    return BikeMemoryLocation.none;
  }

  String _brakeSystemForLocation(BikeMemoryLocation location) {
    switch (location) {
      case BikeMemoryLocation.front:
        return 'front_brake';
      case BikeMemoryLocation.rear:
        return 'rear_brake';
      default:
        return 'brakes';
    }
  }

  String _wheelSystemForLocation(BikeMemoryLocation location) {
    switch (location) {
      case BikeMemoryLocation.front:
        return 'front_wheel';
      case BikeMemoryLocation.rear:
        return 'rear_wheel';
      default:
        return 'wheels';
    }
  }

  String _slotForLocation(BikeMemoryLocation location, String baseKey) {
    switch (location) {
      case BikeMemoryLocation.front:
        return 'front_$baseKey';
      case BikeMemoryLocation.rear:
        return 'rear_$baseKey';
      default:
        return baseKey;
    }
  }

  String _buildInterventionTitle(
      _BikeMemoryTarget target, MechanicJobItem item) {
    switch (target.interventionType) {
      case BikeInterventionType.replacement:
        return 'Reemplazo: ${item.productName}';
      case BikeInterventionType.service:
        return 'Servicio: ${item.productName}';
      case BikeInterventionType.adjustment:
        return 'Ajuste: ${item.productName}';
      case BikeInterventionType.installation:
        return 'Instalación: ${item.productName}';
      case BikeInterventionType.removal:
        return 'Retiro: ${item.productName}';
      case BikeInterventionType.inspection:
        return 'Inspección: ${item.productName}';
    }
  }

  String _buildInterventionSummary(MechanicJobItem item) {
    final parts = <String>[];
    parts.add(
        'Cantidad: ${item.quantity.toStringAsFixed(item.quantity == item.quantity.roundToDouble() ? 0 : 2)}');
    if (item.notes != null && item.notes!.trim().isNotEmpty) {
      parts.add(item.notes!.trim());
    }
    return parts.join(' · ');
  }

  String _truncateForStateNote(String text) {
    final normalized = text.trim();
    if (normalized.length <= 180) return normalized;
    return '${normalized.substring(0, 177)}...';
  }

  String _normalizeText(String text) {
    return text
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n');
  }

  bool _containsAny(String text, List<String> needles) {
    for (final needle in needles) {
      if (text.contains(_normalizeText(needle))) {
        return true;
      }
    }
    return false;
  }

  // ============================================================
  // BIKE BRAND OPERATIONS
  // ============================================================

  Future<List<BikeBrand>> getBikeBrands({bool activeOnly = true}) async {
    try {
      final query = activeOnly ? 'is_active=true' : null;
      final data = await _db.select('bike_brands', where: query);
      return data.map((json) => BikeBrand.fromJson(json)).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (e) {
      if (kDebugMode) print('Error fetching bike brands: $e');
      rethrow;
    }
  }

  Future<BikeBrand?> getBikeBrandById(String id) async {
    try {
      if (id.isEmpty) return null;
      final data = await _db.selectById('bike_brands', id);
      return data != null ? BikeBrand.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching bike brand: $e');
      rethrow;
    }
  }

  Future<BikeBrand> createBikeBrand(BikeBrand brand) async {
    try {
      final data = await _db.insert('bike_brands', brand.toJson());
      notifyListeners();
      return BikeBrand.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike brand: $e');
      rethrow;
    }
  }

  Future<BikeBrand> updateBikeBrand(BikeBrand brand) async {
    try {
      if (brand.id == null || brand.id!.isEmpty) {
        throw Exception('ID de marca inválido');
      }
      final data = await _db.update('bike_brands', brand.id!, brand.toJson());
      notifyListeners();
      return BikeBrand.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating bike brand: $e');
      rethrow;
    }
  }

  Future<void> deleteBikeBrand(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de marca inválido');
      await _db.delete('bike_brands', id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting bike brand: $e');
      rethrow;
    }
  }

  // ============================================================
  // BIKE MODEL OPERATIONS
  // ============================================================

  Future<List<BikeModel>> getBikeModels({
    String? brandId,
    bool activeOnly = true,
  }) async {
    try {
      final client = Supabase.instance.client;
      dynamic query = client.from('bike_models').select();

      if (brandId != null && brandId.isNotEmpty) {
        query = query.eq('brand_id', brandId);
      }

      if (activeOnly) {
        query = query.eq('is_active', true);
      }

      final data = await query as List;
      return data
          .map((json) => BikeModel.fromJson(json as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (e) {
      if (kDebugMode) print('Error fetching bike models: $e');
      rethrow;
    }
  }

  Future<BikeModel?> getBikeModelById(String id) async {
    try {
      if (id.isEmpty) return null;
      final data = await _db.selectById('bike_models', id);
      return data != null ? BikeModel.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching bike model: $e');
      rethrow;
    }
  }

  Future<BikeModel> createBikeModel(BikeModel model) async {
    try {
      final data = await _db.insert('bike_models', model.toJson());
      notifyListeners();
      return BikeModel.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating bike model: $e');
      rethrow;
    }
  }

  Future<BikeModel> updateBikeModel(BikeModel model) async {
    try {
      if (model.id == null || model.id!.isEmpty) {
        throw Exception('ID de modelo inválido');
      }
      final data = await _db.update('bike_models', model.id!, model.toJson());
      notifyListeners();
      return BikeModel.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating bike model: $e');
      rethrow;
    }
  }

  Future<void> deleteBikeModel(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de modelo inválido');
      await _db.delete('bike_models', id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting bike model: $e');
      rethrow;
    }
  }

  // ============================================================
  // PEGA (MECHANIC JOB) OPERATIONS
  // ✅ UNIFIED ARCHITECTURE (Nov 18, 2025): Now queries sales_invoices
  // ============================================================

  /// Get jobs with caching. Use forceRefresh=true to bypass cache.
  Future<List<MechanicJob>> getJobs({
    String? customerId,
    String? bikeId,
    JobStatus? status,
    String? searchTerm,
    bool includeCompleted = true,
    bool includeDeleted = false,
    bool forceRefresh = false,
  }) async {
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    // Check if this is a filtered query
    final isFilteredQuery = (customerId != null && customerId.isNotEmpty) ||
        (bikeId != null && bikeId.isNotEmpty) ||
        status != null ||
        (searchTerm != null && searchTerm.isNotEmpty) ||
        !includeCompleted ||
        includeDeleted;

    // Return cached data if valid and not a filtered query
    if (!forceRefresh &&
        !isFilteredQuery &&
        _isCacheValid(_jobsCacheTime) &&
        _cachedJobs != null) {
      debugPrint(
          '📦 [BikeshopService] Using cached jobs (${_cachedJobs!.length} items)');
      return _cachedJobs!;
    }

    if (isFilteredQuery) {
      final lease = _cacheScope.capture();
      if (lease == null) throw const AuthorityScopeChangedException();
      final jobs = await _loadJobs(
        customerId: customerId,
        bikeId: bikeId,
        status: status,
        searchTerm: searchTerm,
        includeCompleted: includeCompleted,
        includeDeleted: includeDeleted,
        expectedTenantId: lease.scope.tenantId,
      );
      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      return jobs;
    }

    var began = false;
    final load = _jobsLoad.run(
      load: (lease) {
        began = true;
        _jobsChangedDuringLoad.begin();
        return _loadJobs(
          expectedTenantId: lease.scope.tenantId,
        );
      },
      publish: (jobs, _) {
        _cachedJobs = jobs;
        _jobsCacheTime = DateTime.now();
        debugPrint('✅ [BikeshopService] Cached ${jobs.length} jobs');
        // Lo que cambió mientras esta carga venía en camino pudo quedar
        // pisado por la fila que ella leyó antes: se pide de nuevo.
        for (final jobId in _jobsChangedDuringLoad.take()) {
          _refreshJobOnNotice(jobId);
        }
      },
    );
    if (began) _jobsChangedDuringLoad.endWith(load);
    return load;
  }

  Future<List<MechanicJob>> _loadJobs({
    String? customerId,
    String? bikeId,
    JobStatus? status,
    String? searchTerm,
    bool includeCompleted = true,
    bool includeDeleted = false,
    required String expectedTenantId,
  }) async {
    try {
      // Join with job_statuses only. Subject data is hydrated separately so
      // the app does not depend on a deployed PostgREST relationship cache.
      var query = Supabase.instance.client.from('mechanic_jobs').select('''
        *,
        job_status:job_statuses(*)
      ''');

      // Filter out soft-deleted jobs by default
      if (!includeDeleted) {
        query = query.isFilter('deleted_at', null);
      }

      if (customerId != null && customerId.isNotEmpty) {
        query = query.eq('customer_id', customerId);
      }

      if (bikeId != null && bikeId.isNotEmpty) {
        query = query.eq('bike_id', bikeId);
      }

      if (status != null) {
        query = query.eq('status', status.name);
      }

      if (!includeCompleted) {
        query = query.not('status', 'in', '(FINALIZADO,ENTREGADO,CANCELADO)');
      }

      final data = await query as List<dynamic>;

      var jobs = data
          .map((json) => MechanicJob.fromJson(json as Map<String, dynamic>))
          .toList();
      if (jobs.any((job) => job.tenantId != expectedTenantId)) {
        throw StateError(
          'Mechanic job query returned data outside the authority tenant',
        );
      }

      jobs = await _hydrateJobOperationalProjections(jobs);

      if (searchTerm != null && searchTerm.isNotEmpty) {
        final searchLower = searchTerm.toLowerCase();
        jobs = jobs.where((job) {
          final jobNumber = (job.jobNumber ?? '').toLowerCase();
          final diagnosis = job.diagnosis?.toLowerCase() ?? '';
          final clientRequest = job.clientRequest?.toLowerCase() ?? '';
          return jobNumber.contains(searchLower) ||
              diagnosis.contains(searchLower) ||
              clientRequest.contains(searchLower);
        }).toList();
      }

      jobs.sort((a, b) => b.arrivalDate.compareTo(a.arrivalDate));
      return jobs;
    } catch (e) {
      if (kDebugMode) print('Error fetching jobs: $e');
      rethrow;
    }
  }

  Future<MechanicJob?> getJobById(
    String id, {
    bool includeOperationalProjections = true,
  }) async {
    try {
      if (id.isEmpty) return null;

      // Join with job_statuses only. Subject data is hydrated separately so
      // the app works before the FK relationship is deployed/refreshed.
      final data = await Supabase.instance.client
          .from('mechanic_jobs')
          .select('''
            *,
            job_status:job_statuses(*)
          ''')
          .eq('id', id)
          .isFilter('deleted_at', null) // Filter out soft-deleted
          .maybeSingle();

      if (data == null) return null;
      final job = MechanicJob.fromJson(data);
      if (!includeOperationalProjections) {
        return (await _hydrateJobSubjects([job])).first;
      }
      return (await _hydrateJobOperationalProjections([job])).first;
    } catch (e) {
      if (kDebugMode) print('Error fetching job: $e');
      rethrow;
    }
  }

  Future<List<MechanicJob>> _hydrateJobSubjects(List<MechanicJob> jobs) async {
    final subjectIds = jobs
        .map((job) => job.subjectId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final tenantIds = jobs
        .map((job) => job.tenantId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (subjectIds.isEmpty || tenantIds.isEmpty) return jobs;

    try {
      final subjectRows = await Supabase.instance.client
          .from('job_subjects')
          .select()
          .inFilter('id', subjectIds)
          .inFilter('tenant_id', tenantIds) as List<dynamic>;

      final subjectById = {
        for (final row in subjectRows)
          (JobSubject.fromJson(row)).id!: JobSubject.fromJson(row)
      };

      return jobs
          .map((job) => job.copyWith(
                subjectData:
                    job.subjectId != null ? subjectById[job.subjectId!] : null,
              ))
          .toList();
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Could not hydrate job subjects: $e');
      }
      return jobs;
    }
  }

  /// The three read-only job projections have independent server owners.
  /// Hydrating them concurrently keeps a cold Jobs load to one projection
  /// round-trip instead of three, while each owner retains its own fallback.
  Future<List<MechanicJob>> _hydrateJobOperationalProjections(
    List<MechanicJob> jobs,
  ) async {
    if (jobs.isEmpty) return jobs;
    final hydratedSlices = await Future.wait<List<MechanicJob>>([
      _hydrateJobSubjects(jobs),
      _hydrateServiceWarranties(jobs),
      _hydrateJobTimeMetrics(jobs),
    ]);

    return List<MechanicJob>.generate(
      jobs.length,
      (index) => jobs[index].copyWith(
        subjectData: hydratedSlices[0][index].subjectData,
        serviceWarranty: hydratedSlices[1][index].serviceWarranty,
        timeMetrics: hydratedSlices[2][index].timeMetrics,
      ),
      growable: false,
    );
  }

  /// The jobs list asked for every job's warranty in one `in.(…)`: ~560 ids
  /// made a 26 kB URL that the gateway refused with 400 (35 times a day on
  /// the workshop computer), and the list showed no warranty at all
  /// (2026-10-31). The ids now go in pages that fit a URL.
  static const int _warrantyJobIdsPerRead = 100;

  /// What the list and the calendar show of a warranty («Garantía 12d»,
  /// «Venció 03/10») and filter by: ~19 kB compressed for 590 jobs instead
  /// of ~74 kB with every column. A warranty claim reads its full source by
  /// id ([getServiceWarrantySourceByJobId]).
  static const String _listWarrantyColumns =
      'job_id, warranty_state, warranty_started_at, warranty_expires_at, '
      'warranty_days_remaining';

  Future<List<MechanicJob>> _hydrateServiceWarranties(
    List<MechanicJob> jobs,
  ) async {
    final jobIds = jobs.map((job) => job.id).whereType<String>().toList();
    final tenantIds = jobs
        .map((job) => job.tenantId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (jobIds.isEmpty || tenantIds.isEmpty) return jobs;

    try {
      final pages = await Future.wait([
        for (var start = 0;
            start < jobIds.length;
            start += _warrantyJobIdsPerRead)
          Supabase.instance.client
              .from('mechanic_job_service_warranty_view')
              .select(_listWarrantyColumns)
              .inFilter('tenant_id', tenantIds)
              .inFilter(
                'job_id',
                jobIds.sublist(
                  start,
                  start + _warrantyJobIdsPerRead > jobIds.length
                      ? jobIds.length
                      : start + _warrantyJobIdsPerRead,
                ),
              ),
      ]);
      final byJobId = <String, MechanicJobServiceWarranty>{
        for (final data in pages)
          for (final raw in data as List<dynamic>)
            if ((raw as Map<String, dynamic>)['job_id'] != null)
              raw['job_id'].toString():
                  MechanicJobServiceWarranty.fromJson(raw),
      };

      return jobs
          .map((job) => job.copyWith(serviceWarranty: byJobId[job.id]))
          .toList();
    } catch (error) {
      if (kDebugMode) {
        print('⚠️ Service-warranty projection unavailable: $error');
      }
      return jobs;
    }
  }

  /// Hydrates the canonical read-only lifecycle projection in one batch.
  ///
  /// The UI must never fall back to recomputing the legacy timers from mutable
  /// job columns when this projection is unavailable: that would silently
  /// reintroduce the same false durations this read model replaces.
  Future<List<MechanicJob>> _hydrateJobTimeMetrics(
    List<MechanicJob> jobs,
  ) async {
    final jobIds = jobs
        .map((job) => job.id)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (jobIds.isEmpty) return jobs;

    try {
      final raw = await _db.rpc(
        'get_mechanic_job_time_metrics',
        params: {'p_job_ids': jobIds},
      );
      final rows = raw as List<dynamic>? ?? const [];
      final byJobId = <String, MechanicJobTimeMetrics>{};
      for (final rawRow in rows) {
        final metrics = MechanicJobTimeMetrics.fromJson(
          Map<String, dynamic>.from(rawRow as Map),
        );
        if (metrics.jobId.isNotEmpty) {
          byJobId[metrics.jobId] = metrics;
        }
      }

      return jobs
          .map((job) => job.copyWith(timeMetrics: byJobId[job.id]))
          .toList(growable: false);
    } catch (error) {
      if (kDebugMode) {
        print('⚠️ Canonical job-time projection unavailable: $error');
      }
      return jobs;
    }
  }

  Future<List<MechanicJobServiceWarranty>> getServiceWarrantySources(
    String customerId,
  ) async {
    if (customerId.isEmpty) return const [];

    final data = await Supabase.instance.client
        .from('mechanic_job_service_warranty_view')
        .select()
        .eq('customer_id', customerId)
        .not('last_delivered_at', 'is', null)
        .order('last_delivered_at', ascending: false)
        .limit(50);

    return (data as List<dynamic>)
        .map((raw) => MechanicJobServiceWarranty.fromJson(
              raw as Map<String, dynamic>,
            ))
        // New claims must never be linked to an ambiguous legacy intake. An
        // already-linked historical source is loaded separately by id below
        // so it can still be displayed without becoming selectable.
        .where((source) =>
            !source.modeNeedsReview && source.physicalObject.isValid)
        .toList();
  }

  /// Loads the exact source row referenced by an existing warranty claim.
  ///
  /// This intentionally bypasses the normal delivered-date filter and result
  /// limit. Historical claims must remain traceable even when their source is
  /// old, inactive, or still needs legacy intake review.
  Future<MechanicJobServiceWarranty?> getServiceWarrantySourceByJobId(
    String jobId,
  ) async {
    final normalizedJobId = jobId.trim();
    if (normalizedJobId.isEmpty) return null;

    final data = await Supabase.instance.client
        .from('mechanic_job_service_warranty_view')
        .select()
        .eq('job_id', normalizedJobId)
        .maybeSingle();
    if (data == null) return null;
    return MechanicJobServiceWarranty.fromJson(data);
  }

  Future<MechanicJobWarrantyClaim?> getWarrantyClaim(
      String warrantyJobId) async {
    if (warrantyJobId.isEmpty) return null;

    final data = await Supabase.instance.client
        .from('mechanic_job_warranty_claims_view')
        .select()
        .eq('warranty_job_id', warrantyJobId)
        .maybeSingle();
    if (data == null) return null;
    return MechanicJobWarrantyClaim.fromJson(data);
  }

  Future<Map<String, dynamic>> registerWarrantyClaim({
    required String warrantyJobId,
    required String sourceJobId,
    required String operationKey,
  }) async {
    final request = MechanicJobWarrantyCommandRequest.registration(
      warrantyJobId: warrantyJobId,
      sourceJobId: sourceJobId,
      operationKey: operationKey,
    );
    return _executeWarrantyCommand(request);
  }

  /// La decisión de garantía como comando de la bandeja
  /// (`decide_mechanic_job_warranty_claim`), con los mismos parámetros que
  /// el RPC. [label] nombra el trabajo en los avisos.
  PendingWorkshopCommand warrantyDecisionCommand({
    required String warrantyJobId,
    required WarrantyOutcome outcome,
    required String operationKey,
    String? reason,
    String? label,
  }) {
    final request = MechanicJobWarrantyCommandRequest.decision(
      warrantyJobId: warrantyJobId,
      outcome: outcome.dbValue,
      reason: reason,
      operationKey: operationKey,
    );
    return PendingWorkshopCommand(
      operationKey: request.operationKey,
      kind: WorkshopCommandKind.jobWarrantyDecision,
      params: request.toRpcParams(),
      createdAt: DateTime.now().toUtc(),
      jobId: request.warrantyJobId,
      label: label ?? _cachedJobLabel(request.warrantyJobId),
    );
  }

  /// El cambio de estado como comando de la bandeja, con los mismos
  /// parámetros que arma [transitionJobStatus].
  PendingWorkshopCommand statusTransitionCommand({
    required String jobId,
    required String statusId,
    required String operationKey,
    String? label,
  }) {
    final request = MechanicJobStatusTransitionRequest(
      jobId: jobId,
      statusId: statusId,
      operationKey: operationKey,
    );
    return PendingWorkshopCommand(
      operationKey: request.operationKey,
      kind: WorkshopCommandKind.jobStatusTransition,
      params: request.toRpcParams(),
      createdAt: DateTime.now().toUtc(),
      jobId: request.jobId,
      label: label ?? _cachedJobLabel(request.jobId),
    );
  }

  String? _cachedJobLabel(String jobId) {
    final number = _cachedJobById(jobId)?.jobNumber;
    return number == null ? null : 'Trabajo $number';
  }

  /// Decide la garantía de [warrantyJobId] por la bandeja del equipo, en la
  /// cola del trabajo: el comando y su llave se respaldan antes de enviarse,
  /// va detrás de un guardado del mismo trabajo que siga sin respuesta, una
  /// respuesta perdida la cierra el evento inmutable de la decisión (por
  /// taller, trabajo y llave) y sólo sale el evento que dice esta decisión.
  /// Reusa el RPC, su seguridad y sus eventos.
  ///
  /// Si la última decisión pendiente de ese trabajo en la bandeja es la misma
  /// (resultado y motivo), se reusa su llave: volver a elegirla, también
  /// después de reiniciar la app, no hace otra decisión. Sin respuesta lanza
  /// [MechanicJobWarrantyDecisionPending] con la llave que quedó: la decisión
  /// no está aplicada.
  Future<Map<String, dynamic>> decideWarrantyClaim({
    required String warrantyJobId,
    required WarrantyOutcome outcome,
    required String operationKey,
    String? reason,
    String? label,
  }) async {
    final scope = await workshopCommandScope();
    final outbox = WorkshopCommandOutbox.shared;
    // Si ya había una igual pendiente en ese trabajo, la bandeja la reusa con
    // su llave (bajo su candado): la llave que vale es la de la corrida.
    final command = warrantyDecisionCommand(
      warrantyJobId: warrantyJobId,
      outcome: outcome,
      reason: reason,
      operationKey: operationKey,
      label: label,
    );
    final WorkshopCommandRun run;
    try {
      run = await outbox.submit(scope, command);
    } finally {
      // Una respuesta pudo perderse después de escribir: la lista no queda
      // como verdad hasta releerla.
      invalidateJobsCache();
      invalidateJobBikesCache();
      _debouncedNotify();
    }
    final response = run.response;
    if (run.outcome.wrote && response != null) return response;
    if (run.outcome == WorkshopCommandOutcome.offline) {
      throw MechanicJobWarrantyDecisionPending(
        operationKey: run.command.operationKey,
        queued: run.error is WorkshopCommandQueuedException,
        busy: run.error is WorkshopCommandBusyException,
      );
    }
    throw run.error ??
        StateError('El servidor no aplicó la decisión de garantía.');
  }

  /// La última decisión de garantía de cada trabajo que sigue en la bandeja
  /// del equipo, para que la tabla la muestre como pendiente.
  Future<Map<String, WarrantyOutcome>> pendingWarrantyDecisions() async {
    final pending = await WorkshopCommandOutbox.shared
        .pending(await workshopCommandScope());
    return {
      for (final command in pending)
        if (command.kind == WorkshopCommandKind.jobWarrantyDecision &&
            command.jobId != null)
          command.jobId!:
              WarrantyOutcome.fromDbValue('${command.params['p_outcome']}'),
    };
  }

  /// La última decisión de garantía de [jobId] que sigue en la bandeja del
  /// equipo (llamar después de reanudar): quien muestra la cobertura la dice
  /// como pendiente, no como aplicada.
  Future<({WarrantyOutcome outcome, String? reason, String operationKey})?>
      pendingWarrantyDecision(String jobId) async {
    final pending = await WorkshopCommandOutbox.shared
        .pending(await workshopCommandScope(), jobId: jobId);
    final command = pending
        .where((command) =>
            command.kind == WorkshopCommandKind.jobWarrantyDecision)
        .lastOrNull;
    if (command == null) return null;
    final reason = '${command.params['p_reason'] ?? ''}'.trim();
    return (
      outcome: WarrantyOutcome.fromDbValue('${command.params['p_outcome']}'),
      reason: reason.isEmpty ? null : reason,
      operationKey: command.operationKey,
    );
  }

  Future<Map<String, dynamic>> _executeWarrantyCommand(
    MechanicJobWarrantyCommandRequest request,
  ) async {
    final coordinator = MechanicJobWarrantyCommandCoordinator(
      send: (functionName, params) => _db.rpc(
        functionName,
        params: params,
      ),
      readback: _getWarrantyCommandEvent,
      isOutcomeAmbiguous: _isWorkshopCommandOutcomeAmbiguous,
    );

    try {
      final result = await coordinator.execute(request);
      return result.event;
    } finally {
      // An ACK can be lost after PostgreSQL commits. Never leave an in-memory
      // projection authoritative after an uncertain warranty command.
      invalidateJobsCache();
      invalidateJobBikesCache();
      _debouncedNotify();
    }
  }

  Future<Map<String, dynamic>?> _getWarrantyCommandEvent(
    String operationKey,
  ) async {
    // Por taller: la llave es única dentro de cada taller, no entre talleres.
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) return null;
    final data = await Supabase.instance.client
        .from('mechanic_job_warranty_claim_events')
        .select()
        .eq('tenant_id', tenantId)
        .eq('operation_key', operationKey)
        .maybeSingle();
    return data == null ? null : Map<String, dynamic>.from(data);
  }

  /// El alta de [job] como comando de la bandeja (`create_mechanic_job_v1`):
  /// su llave es el id que el formulario eligió una vez, así que el reenvío
  /// de la misma alta —otra pestaña, la reanudación, otro Guardar— no crea
  /// otro trabajo, y la misma llave nunca lleva otro contenido. La hora de
  /// creación y de cambio las pone el servidor.
  PendingWorkshopCommand jobCreationCommand(MechanicJob job, {String? label}) {
    final jobId = job.id;
    if (jobId == null || jobId.isEmpty) {
      throw ArgumentError.value(job.id, 'job.id', 'El alta lleva su id');
    }
    final row = job.toJson()
      ..remove('created_at')
      ..remove('updated_at');
    return PendingWorkshopCommand(
      operationKey: jobId,
      kind: WorkshopCommandKind.jobCreate,
      params: {'p_operation_key': jobId, 'p_job': row},
      createdAt: DateTime.now().toUtc(),
      jobId: jobId,
      label: label,
    );
  }

  /// El registro de la garantía de un trabajo nuevo como comando de la
  /// bandeja, con los mismos parámetros que el RPC.
  PendingWorkshopCommand warrantyRegistrationCommand({
    required String warrantyJobId,
    required String sourceJobId,
    required String operationKey,
    String? label,
  }) {
    final request = MechanicJobWarrantyCommandRequest.registration(
      warrantyJobId: warrantyJobId,
      sourceJobId: sourceJobId,
      operationKey: operationKey,
    );
    return PendingWorkshopCommand(
      operationKey: request.operationKey,
      kind: WorkshopCommandKind.jobWarrantyRegistration,
      params: request.toRpcParams(),
      createdAt: DateTime.now().toUtc(),
      jobId: request.warrantyJobId,
      label: label,
    );
  }

  /// Crea el trabajo de [creation] y guarda sus líneas ([lineParams], como
  /// [saveJobLines]). Los dos, y [followUps] detrás (el registro de una
  /// garantía nueva, su decisión, su estado), se respaldan en la bandeja del
  /// equipo en una escritura, antes del primer envío: un cierre entre el
  /// alta y su respuesta, o entre el alta y las líneas, no deja un trabajo
  /// sin líneas; al volver salen en orden, una vez cada uno. [onCreated] se
  /// llama con el trabajo apenas su alta tiene recibo, antes de las líneas.
  ///
  /// Lanza [JobCreationPendingException] si el alta sigue sin respuesta (el
  /// trabajo no está creado), [JobCreationRejectedException] si el servidor
  /// no la aceptó (lo que la seguía sale sin enviarse), y lo mismo que
  /// [saveJobLines] si el alta llegó y las líneas no.
  Future<({MechanicJob job, JobLineSaveResult lines})> createJobWithLines({
    required PendingWorkshopCommand creation,
    required String lineOperationKey,
    required Map<String, dynamic> lineParams,
    String? label,
    List<PendingWorkshopCommand> followUps = const [],
    void Function(MechanicJob job)? onCreated,
  }) async {
    final scope = await workshopCommandScope();
    final lines = PendingWorkshopCommand(
      operationKey: lineOperationKey,
      kind: WorkshopCommandKind.jobLineSave,
      params: {...lineParams, 'p_operation_key': lineOperationKey},
      createdAt: DateTime.now().toUtc(),
      jobId: creation.jobId,
      label: label,
    );
    final WorkshopCommandRun created;
    try {
      created = await WorkshopCommandOutbox.shared.submit(
        scope,
        creation,
        followUps: [lines, ...followUps],
      );
    } catch (_) {
      // Sin recibo no se sabe si el alta se escribió: la lista no queda como
      // verdad. Con recibo, [_createdJobOf] relee sólo el trabajo nuevo.
      invalidateJobsCache();
      rethrow;
    }
    final job = _createdJobOf(created);
    onCreated?.call(job);
    final result = await settleJobLineSave(lineOperationKey);
    if (result == null) {
      throw StateError(
        'Las líneas del trabajo ${job.jobNumber} no se guardaron.',
      );
    }
    return (job: job, lines: result);
  }

  /// El alta [creation] que quedó sin respuesta: si sigue en la bandeja, la
  /// reenvía tal como se respaldó; si ya salió (la resolvió la reanudación u
  /// otra pestaña), su recibo —consultado con su contenido— dice si se
  /// escribió. Devuelve el trabajo creado, o null si no se creó y ya no está
  /// pendiente.
  Future<MechanicJob?> settleJobCreation(
    PendingWorkshopCommand creation,
  ) async {
    final scope = await workshopCommandScope();
    final run = await WorkshopCommandOutbox.shared.runOrReconcile(
      scope,
      creation,
      trigger: WorkshopCommandTrigger.retry,
    );
    if (run.outcome == WorkshopCommandOutcome.discarded &&
        run.error is WorkshopCommandNotPendingError) {
      return null;
    }
    return _createdJobOf(run);
  }

  /// Envía el registro de garantía [operationKey] que quedó en la bandeja
  /// detrás de las líneas de un trabajo nuevo. Lanza
  /// [MechanicJobWarrantyRegistrationPending] si sigue sin respuesta, y el
  /// error del servidor si no lo aceptó. Si ya salió (lo resolvió la
  /// reanudación), su evento dice si se escribió.
  Future<void> settleWarrantyRegistration(String operationKey) async {
    final scope = await workshopCommandScope();
    final WorkshopCommandRun run;
    try {
      run = await WorkshopCommandOutbox.shared.run(
        scope,
        operationKey,
        trigger: WorkshopCommandTrigger.save,
      );
    } on StateError {
      final Map<String, dynamic>? event;
      try {
        event = await _getWarrantyCommandEvent(operationKey);
      } catch (error) {
        if (classifyWorkshopCommandError(error) ==
            WorkshopCommandOutcome.offline) {
          throw const MechanicJobWarrantyRegistrationPending();
        }
        rethrow;
      }
      if (event == null || event['event_type'] != 'registration') {
        throw StateError('El registro de la garantía no se aplicó.');
      }
      return;
    } finally {
      invalidateJobsCache();
      invalidateJobBikesCache();
    }
    if (run.outcome.wrote) return;
    if (run.outcome == WorkshopCommandOutcome.offline) {
      throw MechanicJobWarrantyRegistrationPending(
        busy: run.error is WorkshopCommandBusyException,
      );
    }
    throw run.error ?? StateError('El servidor no registró la garantía.');
  }

  MechanicJob _createdJobOf(WorkshopCommandRun run) {
    final response = run.response;
    final job = response?['job'];
    if (run.outcome.wrote && job is Map) {
      final created = MechanicJob.fromJson(Map<String, dynamic>.from(job));
      _rereadJobAfterCommand(created.id);
      if (!_isDisposed) notifyListeners();
      return created;
    }
    if (run.outcome == WorkshopCommandOutcome.offline) {
      throw JobCreationPendingException(
        queued: run.error is WorkshopCommandQueuedException,
        busy: run.error is WorkshopCommandBusyException,
      );
    }
    throw JobCreationRejectedException(
      run.error is WorkshopCommandNotPendingError
          ? StateError('lo envió otra ventana de este equipo y el servidor no '
              'lo creó; su aviso dice por qué')
          : run.error ?? StateError('El servidor no creó el trabajo.'),
    );
  }

  /// Crea [job] sin pasar por la bandeja, con el mismo comando del alta
  /// (el arnés «Prueba rápida» de depuración). «Trabajo creado» lo anota el
  /// servidor.
  Future<MechanicJob> createJob(MechanicJob job) async {
    final withId = job.id == null || job.id!.isEmpty
        ? job.copyWith(id: const Uuid().v4())
        : job;
    final command = jobCreationCommand(withId);
    final data = await Supabase.instance.client.rpc(
      'create_mechanic_job_v1',
      params: command.params,
    );
    final created = data is Map ? data['job'] : null;
    if (created is! Map) {
      throw const FormatException('Respuesta inválida del alta del trabajo');
    }
    final createdJob = MechanicJob.fromJson(Map<String, dynamic>.from(created));
    _rereadJobAfterCommand(createdJob.id);
    notifyListeners();
    return createdJob;
  }

  Future<MechanicJob> updateJob(
    MechanicJob job, {
    bool syncBikeMemory = true,
    bool protectCommercialSnapshot = false,
  }) async {
    try {
      if (job.id == null || job.id!.isEmpty) {
        throw Exception('ID de trabajo inválido');
      }

      final previousJob = await getJobById(job.id!);

      // Payment-protected saves omit lifecycle/commercial columns entirely.
      // Sending their existing values would still fire PostgreSQL UPDATE OF
      // triggers and could post/reverse invoice, stock or journal effects.
      final fullPayload = job.toJson(forUpdate: true);
      final updatePayload = protectCommercialSnapshot
          ? mechanicJobPaymentProtectedUpdatePayload(fullPayload)
          : fullPayload;
      final data = await _db.update('mechanic_jobs', job.id!, updatePayload);
      final updatedJob = MechanicJob.fromJson(data);
      await _logJobCompletionBikeEvent(
        previousJob: previousJob,
        updatedJob: updatedJob,
      );
      if (syncBikeMemory) {
        await _safeSyncBikeMemoryForJob(updatedJob.id);
      }
      _rereadJobAfterCommand(updatedJob.id);
      notifyListeners();
      return updatedJob;
    } catch (e) {
      if (kDebugMode) print('Error updating job: $e');
      rethrow;
    }
  }

  /// Applies the final job discount after all line mutations have completed.
  ///
  /// The workshop form persists lines across several requests. Staging the
  /// discount last prevents a valid whole-job discount from making an
  /// intermediate first-line subtotal negative. Database guards remain the
  /// authority for the final range and quotation total.
  Future<MechanicJob> updateJobDiscount(
    String jobId,
    double discountAmount,
  ) async {
    if (jobId.isEmpty) throw Exception('ID de trabajo inválido');

    final data = await _db.update(
      'mechanic_jobs',
      jobId,
      {'discount_amount': discountAmount},
    );
    final updatedJob = MechanicJob.fromJson(data);
    _rereadJobAfterCommand(jobId);
    _debouncedNotify();
    return updatedJob;
  }

  Future<void> deleteJob(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de trabajo inválido');
      await _db.delete('mechanic_jobs', id);
      // La base decide si se fue: la lectura que no lo encuentra (borrado o
      // archivado) lo saca de la lista; si la base no lo dejó ir, se queda.
      _rereadJobAfterCommand(id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting job: $e');
      rethrow;
    }
  }

  Future<void> _logBikeRegisteredEvent(Bike bike) async {
    await _safeCreateBikeEvent(
      BikeEvent(
        tenantId: bike.tenantId,
        bikeId: bike.id ?? '',
        eventType: BikeEventType.bikeRegistered,
        eventCategory: BikeEventCategory.state,
        eventDate: bike.createdAt,
        title: 'Bicicleta registrada',
        summary: BikeProfileSummaryBuilder.buildIdentityLine(bike),
        source: 'manual',
        payload: {
          'brand': bike.brand,
          'model': bike.model,
          'year': bike.year,
        },
      ),
    );
  }

  Future<void> _logJobCompletionBikeEvent({
    required MechanicJob? previousJob,
    required MechanicJob updatedJob,
    JobStatus? previousStatus,
  }) async {
    final bikeId = updatedJob.bikeId;
    if (bikeId == null || bikeId.isEmpty) return;
    final effectivePreviousStatus = previousStatus ?? previousJob?.status;
    final newStatus = updatedJob.status;
    final completionStatuses = {
      JobStatus.finalizado,
      JobStatus.entregado,
    };

    if (!completionStatuses.contains(newStatus) ||
        completionStatuses.contains(effectivePreviousStatus)) {
      return;
    }

    await _safeCreateBikeEvent(
      BikeEvent(
        tenantId: updatedJob.tenantId,
        bikeId: bikeId,
        jobId: updatedJob.id,
        eventType: BikeEventType.jobCompleted,
        eventCategory: BikeEventCategory.visit,
        eventDate: _resolveJobCompletionEventAt(updatedJob),
        title: 'Trabajo completado',
        summary: updatedJob.workPerformed?.trim().isNotEmpty == true
            ? updatedJob.workPerformed!.trim()
            : 'Se completó la orden ${updatedJob.jobNumber}.',
        source: 'job_lifecycle',
        referenceNumber: updatedJob.jobNumber,
        payload: {
          'status': updatedJob.status.name,
          'totalCost': updatedJob.totalCost,
        },
      ),
    );
  }

  Future<void> _safeCreateBikeEvent(BikeEvent event) async {
    if (event.bikeId.isEmpty || event.tenantId.isEmpty) return;

    try {
      await createBikeEvent(event);
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ [BikeshopService] Could not create bike event: $e');
      }
    }
  }

  /// Applies one audited, replay-safe lifecycle transition.
  ///
  /// The database derives the legacy status mirror and lifecycle timestamps,
  /// appends the immutable receipt and serializes any linked invoice before the
  /// job. [operationKey] belongs to the caller's semantic attempt and must be
  /// retained while an uncertain outcome is being reconciled.
  Future<MechanicJob> transitionJobStatus(
    String jobId,
    String statusId, {
    required String operationKey,
    JobStatusCustom? targetStatus,
    bool syncBikeMemoryOnCompletion = true,
    void Function(List<String> problems)? onBikeFactProblems,
  }) async {
    final request = MechanicJobStatusTransitionRequest(
      jobId: jobId,
      statusId: statusId,
      operationKey: operationKey,
    );
    final cacheLease = _cacheScope.capture();
    final cachedPreviousJob = _cachedJobById(request.jobId);

    try {
      // Por la bandeja del equipo, en la cola del trabajo: el comando y su
      // llave se respaldan antes de enviarse, un guardado del mismo trabajo
      // sin respuesta va primero, y una respuesta perdida se resuelve con el
      // comprobante (`mechanic_job_status_transition_events`). Sin respuesta,
      // queda ahí y se aplica solo, también después de cerrar la app
      // (checkpoint del cierre, 2026-09-28).
      final run = await WorkshopCommandOutbox.shared.submit(
        await workshopCommandScope(),
        statusTransitionCommand(
          jobId: request.jobId,
          statusId: request.statusId,
          operationKey: request.operationKey,
        ),
      );
      if (!run.outcome.wrote) {
        if (run.outcome == WorkshopCommandOutcome.offline) {
          throw MechanicJobStatusTransitionPending(
            queued: run.error is WorkshopCommandQueuedException,
          );
        }
        throw jobCompletionBlockFrom(run.error) ??
            run.error ??
            StateError('El servidor no aplicó el cambio de estado.');
      }
      final result = MechanicJobStatusTransitionResult(
        request: request,
        receipt: run.response!,
        confirmation: run.outcome == WorkshopCommandOutcome.reconciled
            ? MechanicJobStatusTransitionConfirmation.reconciledFromReadback
            : MechanicJobStatusTransitionConfirmation.acknowledged,
        replayAttempted: false,
      );
      final authoritativeJob = MechanicJob.fromJson(
        result.authoritativeJobSnapshot,
      );
      final updatedJob = reconcileMechanicJobCacheProjection(
        authoritative: authoritativeJob,
        cached: cachedPreviousJob,
        targetStatus: targetStatus,
      );

      final canPublishToCache = cacheLease != null &&
          _cacheScope.owns(cacheLease) &&
          authoritativeJob.tenantId == cacheLease.scope.tenantId &&
          _cachedJobs != null;
      if (canPublishToCache) {
        _surgicalUpdateJob(updatedJob);
        if (mounted) notifyListeners();
        if (result.changed) {
          unawaited(_refreshJobTimeMetricsAfterTransition(
            updatedJob,
            cacheLease,
          ));
        }
      } else {
        // No eligible list projection exists. Consumers can use the returned
        // row immediately, while cache listeners take the documented full-load
        // fallback instead of publishing into an unknown authority scope.
        invalidateJobsCache();
        _debouncedNotify();
      }

      if (result.changed) {
        final receiptStatus = result.receipt['from_legacy_status']?.toString();
        await _logJobCompletionBikeEvent(
          previousJob: cachedPreviousJob,
          previousStatus: cachedPreviousJob == null && receiptStatus != null
              ? JobStatus.fromDbValue(receiptStatus)
              : null,
          updatedJob: updatedJob,
        );
      }
      // Lo instalado lo escribió el servidor en esta misma transición (ítem
      // 4); lo que no entró se le dice a quien cambió el estado. Terminar un
      // trabajo desde cualquier pantalla deja además en la memoria de la bici
      // las piezas. Un servidor sin el ítem 4 no devuelve
      // `installed_bike_facts`: entonces se pide aparte.
      final problems = [
        ...installedBikeFactProblemMessages(result.installedBikeFacts),
      ];
      if (syncBikeMemoryOnCompletion &&
          {JobStatus.finalizado, JobStatus.entregado}
              .contains(updatedJob.status)) {
        problems.addAll(await _safeSyncBikeMemoryForJob(
          updatedJob.id,
          applyInstalledFacts: result.installedBikeFacts == null,
        ));
      }
      if (problems.isNotEmpty) onBikeFactProblems?.call(problems);
      return updatedJob;
    } catch (_) {
      // The server may have committed even when the acknowledgement was lost.
      // An unresolved or rejected attempt therefore cannot leave the prior
      // list projection claiming authority.
      invalidateJobsCache();
      _debouncedNotify();
      rethrow;
    }
  }

  /// El estado activo del taller para [status] (el que usa
  /// [transitionJobStatusByLegacyStatus]). Lanza si el taller no lo tiene.
  Future<JobStatusCustom> activeStatusForLegacyStatus(JobStatus status) async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No tenant context for job status transition');
    }
    final row = await Supabase.instance.client
        .from('job_statuses')
        .select()
        .eq('tenant_id', tenantId)
        .eq('code', status.dbValue)
        .eq('is_active', true)
        .maybeSingle();
    final targetStatus = row == null ? null : JobStatusCustom.fromJson(row);
    final statusId = targetStatus?.id;
    if (targetStatus == null || statusId == null || statusId.isEmpty) {
      throw StateError(
        'No existe un estado activo para ${status.displayName}.',
      );
    }
    return targetStatus;
  }

  /// Compatibility adapter for the remaining detail widgets that still expose
  /// the legacy enum. It resolves the tenant's active custom status first and
  /// then delegates to the same canonical transition command.
  Future<MechanicJob> transitionJobStatusByLegacyStatus(
    String jobId,
    JobStatus status, {
    required String operationKey,
    bool syncBikeMemoryOnCompletion = true,
    void Function(List<String> problems)? onBikeFactProblems,
  }) async {
    final targetStatus = await activeStatusForLegacyStatus(status);
    final statusId = targetStatus.id!;
    return transitionJobStatus(
      jobId,
      statusId,
      operationKey: operationKey,
      targetStatus: targetStatus,
      syncBikeMemoryOnCompletion: syncBikeMemoryOnCompletion,
      onBikeFactProblems: onBikeFactProblems,
    );
  }

  // ============================================================
  // PEGA LINE ITEMS OPERATIONS (Parts & Labor)
  // ✅ Uses mechanic_job_items table
  // ============================================================

  Future<List<MechanicJobItem>> getJobItems(String jobId) async {
    try {
      final data = await Supabase.instance.client
          .from('mechanic_job_items')
          .select()
          .eq('job_id', jobId);

      return (data as List)
          .map((json) => MechanicJobItem.fromJson(json))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching job items: $e');
      rethrow;
    }
  }

  /// Loads product summaries for a set of jobs in one query.
  Future<Map<String, List<MechanicJobItem>>> getJobItemsForJobs(
    Iterable<String> jobIds,
  ) async {
    final ids =
        jobIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (ids.isEmpty) return const <String, List<MechanicJobItem>>{};

    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      final lease = _cacheScope.capture();
      if (lease == null) throw const AuthorityScopeChangedException();
      final data = await Supabase.instance.client
          .from('mechanic_job_items')
          .select()
          .eq('tenant_id', lease.scope.tenantId)
          .inFilter('job_id', ids.toList());
      // Una respuesta que llega después de cambiar de cuenta no se publica.
      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      final result = <String, List<MechanicJobItem>>{};
      for (final json in data as List) {
        final item = MechanicJobItem.fromJson(json);
        if (item.tenantId != lease.scope.tenantId) {
          throw StateError(
            'Job item query returned data outside the authority tenant',
          );
        }
        result.putIfAbsent(item.jobId, () => <MechanicJobItem>[]).add(item);
      }
      return result;
    } catch (e) {
      if (kDebugMode) print('Error fetching job item summaries: $e');
      rethrow;
    }
  }

  Future<MechanicJobItem> createJobItem(
    MechanicJobItem item, {
    bool syncBikeMemory = true,
  }) async {
    try {
      final resolvedItem = _withResolvedTargetMetadata(item);
      final data =
          await _db.insert('mechanic_job_items', resolvedItem.toJson());
      final createdItem = MechanicJobItem.fromJson(data);
      if (syncBikeMemory &&
          await _jobShouldSyncCompletedItemMemory(createdItem.jobId)) {
        await _safeSyncBikeMemoryForJob(createdItem.jobId);
      }
      notifyListeners();
      return createdItem;
    } catch (e) {
      if (kDebugMode) print('Error creating job item: $e');
      rethrow;
    }
  }

  Future<MechanicJobItem> updateJobItem(
    MechanicJobItem item, {
    bool syncBikeMemory = true,
  }) async {
    try {
      if (item.id == null || item.id!.isEmpty) {
        throw Exception('ID de ítem inválido');
      }

      final resolvedItem = _withResolvedTargetMetadata(item);
      final data = await _db.update(
        'mechanic_job_items',
        item.id!,
        resolvedItem.toJson(),
      );
      final updatedItem = MechanicJobItem.fromJson(data);
      if (syncBikeMemory &&
          await _jobShouldSyncCompletedItemMemory(updatedItem.jobId)) {
        await _safeSyncBikeMemoryForJob(updatedItem.jobId);
      }
      notifyListeners();
      return updatedItem;
    } catch (e) {
      if (kDebugMode) print('Error updating job item: $e');
      rethrow;
    }
  }

  Future<void> deleteJobItem(
    String id, {
    bool syncBikeMemory = true,
  }) async {
    try {
      if (id.isEmpty) throw Exception('ID de ítem inválido');

      String? jobId;
      if (syncBikeMemory) {
        final tenantId = await _tenantService.getTenantId();
        if (tenantId == null || tenantId.isEmpty) {
          throw StateError('No tenant context for job item deletion');
        }
        final existing = await Supabase.instance.client
            .from('mechanic_job_items')
            .select('job_id')
            .eq('id', id)
            .eq('tenant_id', tenantId)
            .maybeSingle();
        jobId = existing?['job_id']?.toString();
      }

      await _db.delete('mechanic_job_items', id);
      if (syncBikeMemory && await _jobShouldSyncCompletedItemMemory(jobId)) {
        await _safeSyncBikeMemoryForJob(jobId);
      }
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting job item: $e');
      rethrow;
    }
  }

  MechanicJobItem _withResolvedTargetMetadata(MechanicJobItem item) {
    if (item.systemKey != null && item.systemKey!.isNotEmpty) {
      final explicitInterventionType = item.interventionType ??
          _defaultInterventionTypeForStoredTarget(item);
      final explicitCreatesLifecycle = item.createsLifecycle ||
          _defaultCreatesLifecycleForStoredTarget(item);

      return item.copyWith(
        location: item.location,
        interventionType: explicitInterventionType,
        createsLifecycle: explicitCreatesLifecycle,
      );
    }

    final inferredTargets =
        _inferTargetsFromItem(item, preferStoredMetadata: false);
    if (inferredTargets.isEmpty) {
      return item.copyWith(location: item.location);
    }

    final primaryTarget = inferredTargets.first;
    return item.copyWith(
      systemKey: primaryTarget.systemKey,
      componentSlotKey: primaryTarget.componentSlotKey,
      location: primaryTarget.location,
      interventionType: primaryTarget.interventionType,
      createsLifecycle: primaryTarget.createsLifecycle,
    );
  }

  BikeInterventionType _defaultInterventionTypeForStoredTarget(
    MechanicJobItem item,
  ) {
    final isServiceItem =
        item.itemType == 'service' || item.serviceProductId != null;
    if (item.interventionType != null) return item.interventionType!;
    if (isServiceItem) return BikeInterventionType.service;
    if (item.componentSlotKey != null && item.componentSlotKey!.isNotEmpty) {
      return BikeInterventionType.replacement;
    }
    return BikeInterventionType.adjustment;
  }

  bool _defaultCreatesLifecycleForStoredTarget(MechanicJobItem item) {
    if (item.createsLifecycle) return true;
    final isServiceItem =
        item.itemType == 'service' || item.serviceProductId != null;
    return !isServiceItem &&
        item.componentSlotKey != null &&
        item.componentSlotKey!.isNotEmpty;
  }

  // ============================================================
  // JOB BIKES OPERATIONS (Multi-bike support)
  // ============================================================

  /// Get all bikes for a job (multi-bike support)
  Future<List<MechanicJobBike>> getJobBikes(
    String jobId, {
    bool forceRefresh = false,
  }) async {
    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      if (!forceRefresh && isJobBikesCacheFresh && _cachedAllJobBikes != null) {
        return List<MechanicJobBike>.from(
            _cachedAllJobBikes![jobId] ?? const []);
      }

      final lease = _cacheScope.capture();
      if (lease == null) throw const AuthorityScopeChangedException();

      final data = await Supabase.instance.client
          .from('mechanic_job_bikes')
          .select('''
            *,
            bike:bikes(*),
            status:job_statuses(*)
          ''')
          .eq('tenant_id', lease.scope.tenantId)
          .eq('job_id', jobId)
          .order('order_index');

      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      final jobBikes =
          (data as List).map((json) => MechanicJobBike.fromJson(json)).toList();
      if (jobBikes.any(
        (jobBike) => jobBike.tenantId != lease.scope.tenantId,
      )) {
        throw StateError(
          'Job bike query returned data outside the authority tenant',
        );
      }
      return jobBikes;
    } catch (e) {
      if (kDebugMode) print('Error fetching job bikes: $e');
      rethrow;
    }
  }

  /// Get all job bikes (for list views - single query optimization)
  ///
  /// By default a failed read returns an empty map, as the list views always
  /// did. A reader that treats «no rows» as meaning something — the bicycle
  /// directory and history attribute a job without rows to its header bike —
  /// passes [rethrowErrors] so a failure is shown as a failure.
  Future<Map<String, List<MechanicJobBike>>> getAllJobBikes({
    bool forceRefresh = false,
    bool rethrowErrors = false,
  }) async {
    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      if (!forceRefresh && isJobBikesCacheFresh && _cachedAllJobBikes != null) {
        return _cloneJobBikesMap(_cachedAllJobBikes!);
      }

      var began = false;
      final load = _jobBikesLoad.run(
        load: (lease) async {
          began = true;
          _jobBikesChangedDuringLoad.begin();
          final data = await Supabase.instance.client
              .from('mechanic_job_bikes')
              .select('''
                *,
                bike:bikes(*),
                status:job_statuses(*)
              ''')
              .eq('tenant_id', lease.scope.tenantId)
              .order('order_index');

          final allJobBikes = (data as List)
              .map((json) => MechanicJobBike.fromJson(json))
              .toList();
          if (allJobBikes.any(
            (jobBike) => jobBike.tenantId != lease.scope.tenantId,
          )) {
            throw StateError(
              'Job bike query returned data outside the authority tenant',
            );
          }
          final grouped = <String, List<MechanicJobBike>>{};
          for (final jobBike in allJobBikes) {
            grouped.putIfAbsent(jobBike.jobId, () => []).add(jobBike);
          }
          return grouped;
        },
        publish: (jobBikes, _) {
          _cacheAllJobBikes(jobBikes);
          // Igual que la lista de trabajos: lo que cambió mientras esta
          // carga venía en camino se pide de nuevo.
          for (final jobBikeId in _jobBikesChangedDuringLoad.take()) {
            unawaited(_jobBikeRefreshes.request(jobBikeId));
          }
        },
      );
      if (began) _jobBikesChangedDuringLoad.endWith(load);
      final result = await load;
      return _cloneJobBikesMap(result);
    } on AuthorityScopeChangedException {
      rethrow;
    } catch (e) {
      if (kDebugMode) print('Error fetching all job bikes: $e');
      if (rethrowErrors) rethrow;
      return {};
    }
  }

  /// Add a bike to a job
  Future<MechanicJobBike> addBikeToJob(
    MechanicJobBike jobBike, {
    bool syncBikeMemory = true,
  }) async {
    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      final lease = _cacheScope.capture()!;
      final data = await _db.insert('mechanic_job_bikes', jobBike.toJson());
      final createdJobBike = MechanicJobBike.fromJson(data);
      if (_cacheScope.owns(lease)) {
        _upsertJobBikeInCache(createdJobBike);
      }
      if (syncBikeMemory) {
        await _safeSyncBikeMemoryForJob(createdJobBike.jobId);
      }
      if (_cacheScope.owns(lease)) notifyListeners();
      return createdJobBike;
    } catch (e) {
      if (kDebugMode) print('Error adding bike to job: $e');
      rethrow;
    }
  }

  /// Update a job bike entry
  Future<MechanicJobBike> updateJobBike(
    MechanicJobBike jobBike, {
    bool syncBikeMemory = true,
  }) async {
    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      final lease = _cacheScope.capture()!;
      if (jobBike.id == null || jobBike.id!.isEmpty) {
        throw Exception('ID de bicicleta de trabajo inválido');
      }
      final data = await _db.update(
        'mechanic_job_bikes',
        jobBike.id!,
        jobBike.toJson(forUpdate: true),
      );
      final updatedJobBike = MechanicJobBike.fromJson(data);
      if (_cacheScope.owns(lease)) {
        _upsertJobBikeInCache(updatedJobBike);
      }
      if (syncBikeMemory) {
        await _safeSyncBikeMemoryForJob(updatedJobBike.jobId);
      }
      if (_cacheScope.owns(lease)) notifyListeners();
      return updatedJobBike;
    } catch (e) {
      if (kDebugMode) print('Error updating job bike: $e');
      rethrow;
    }
  }

  /// Remove a bike from a job
  Future<void> removeBikeFromJob(
    String jobBikeId, {
    bool syncBikeMemory = true,
  }) async {
    try {
      if (!await _ensureAuthorityScope()) {
        throw const AuthorityScopeChangedException();
      }
      final lease = _cacheScope.capture()!;
      if (jobBikeId.isEmpty) throw Exception('ID inválido');

      String? jobId;
      if (syncBikeMemory) {
        final existing = await Supabase.instance.client
            .from('mechanic_job_bikes')
            .select('job_id')
            .eq('id', jobBikeId)
            .eq('tenant_id', lease.scope.tenantId)
            .maybeSingle();
        jobId = existing?['job_id']?.toString();
      }

      await _db.delete('mechanic_job_bikes', jobBikeId);
      if (_cacheScope.owns(lease)) {
        _removeJobBikeFromCache(jobBikeId, jobId: jobId);
      }
      if (syncBikeMemory) {
        await _safeSyncBikeMemoryForJob(jobId);
      }
      if (_cacheScope.owns(lease)) notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error removing bike from job: $e');
      rethrow;
    }
  }

  /// Get items for a specific bike in a job
  Future<List<MechanicJobItem>> getJobBikeItems(String jobBikeId) async {
    try {
      final data = await Supabase.instance.client
          .from('mechanic_job_items')
          .select()
          .eq('job_bike_id', jobBikeId);

      return (data as List)
          .map((json) => MechanicJobItem.fromJson(json))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching job bike items: $e');
      rethrow;
    }
  }

  // ============================================================
  // TIMELINE OPERATIONS
  // ============================================================

  Future<List<MechanicJobTimeline>> getJobTimeline(String jobId) async {
    try {
      // Use Supabase client directly to ensure RLS policies work correctly
      final response = await Supabase.instance.client
          .from('mechanic_job_timeline')
          .select()
          .eq('job_id', jobId)
          .order('created_at', ascending: false);

      if (kDebugMode) {
        print(
            '📋 Timeline query result for job $jobId: ${response.length} events');
      }

      return (response as List)
          .map((json) => MechanicJobTimeline.fromJson(json))
          .toList();
    } catch (e) {
      if (kDebugMode) print('❌ Error fetching job timeline: $e');
      rethrow;
    }
  }

  // Timeline events are created automatically by database triggers,
  // but we can also create manual events if needed
  Future<MechanicJobTimeline> createTimelineEvent(
      MechanicJobTimeline event) async {
    try {
      final data = await _db.insert('mechanic_job_timeline', event.toJson());
      notifyListeners();
      return MechanicJobTimeline.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating timeline event: $e');
      rethrow;
    }
  }

  // ============================================================
  // SERVICE PACKAGE OPERATIONS
  // ============================================================

  Future<List<ServicePackage>> getServicePackages({String? searchTerm}) async {
    try {
      List<Map<String, dynamic>> data;

      if (searchTerm != null && searchTerm.isNotEmpty) {
        data = await _db.searchRecords('service_packages', 'name', searchTerm);
      } else {
        data = await _db.select('service_packages', where: 'is_active=true');
      }

      return data.map((json) => ServicePackage.fromJson(json)).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
    } catch (e) {
      if (kDebugMode) print('Error fetching service packages: $e');
      rethrow;
    }
  }

  Future<ServicePackage?> getServicePackageById(String id) async {
    try {
      if (id.isEmpty) return null;
      final data = await _db.selectById('service_packages', id);
      return data != null ? ServicePackage.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching service package: $e');
      rethrow;
    }
  }

  Future<ServicePackage> createServicePackage(ServicePackage package) async {
    try {
      final data = await _db.insert('service_packages', package.toJson());
      notifyListeners();
      return ServicePackage.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating service package: $e');
      rethrow;
    }
  }

  Future<ServicePackage> updateServicePackage(ServicePackage package) async {
    try {
      if (package.id == null || package.id!.isEmpty) {
        throw Exception('ID de paquete de servicio inválido');
      }
      final data =
          await _db.update('service_packages', package.id!, package.toJson());
      notifyListeners();
      return ServicePackage.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating service package: $e');
      rethrow;
    }
  }

  Future<void> deleteServicePackage(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de paquete de servicio inválido');
      await _db.delete('service_packages', id);
      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error deleting service package: $e');
      rethrow;
    }
  }

  // ============================================================
  // COMPOSITE/HELPER OPERATIONS
  // ============================================================

  /// Get complete job details with items and timeline
  Future<Map<String, dynamic>> getJobDetails(String jobId) async {
    try {
      final job = await getJobById(jobId);
      if (job == null) throw Exception('Trabajo no encontrado');

      final items = await getJobItems(jobId);
      final timeline = await getJobTimeline(jobId);

      return {
        'job': job,
        'items': items,
        'timeline': timeline,
      };
    } catch (e) {
      if (kDebugMode) print('Error fetching job details: $e');
      rethrow;
    }
  }

  /// Get all bikes and jobs for a customer (for logbook view)
  Future<Map<String, dynamic>> getCustomerBikeshopData(
      String customerId) async {
    try {
      final bikes = await getBikes(customerId: customerId);
      final jobs = await getJobs(customerId: customerId);

      return {
        'bikes': bikes,
        'jobs': jobs,
      };
    } catch (e) {
      if (kDebugMode) print('Error fetching customer bikeshop data: $e');
      rethrow;
    }
  }

  /// Get all jobs for a specific bike
  Future<List<MechanicJob>> getBikeHistory(String bikeId) async {
    try {
      return await getJobs(bikeId: bikeId);
    } catch (e) {
      if (kDebugMode) print('Error fetching bike history: $e');
      rethrow;
    }
  }

  /// Apply a service package to a job (creates product + service items)
  Future<void> applyServicePackage(String jobId, String packageId) async {
    try {
      final package = await getServicePackageById(packageId);
      if (package == null) throw Exception('Paquete de servicio no encontrado');

      // Get tenant_id from parent job
      final jobData = await _db.selectById('mechanic_jobs', jobId);
      if (jobData == null) throw Exception('Trabajo mecánico no encontrado');
      final tenantId = jobData['tenant_id']?.toString() ?? '';

      // Create items from package
      for (final item in package.items) {
        final productId = item['product_id']?.toString();
        final quantity =
            double.tryParse(item['quantity']?.toString() ?? '1') ?? 1;

        if (productId != null) {
          // Fetch product details
          final productData = await _db.selectById('products', productId);
          if (productData != null) {
            final unitPrice =
                double.tryParse(productData['price']?.toString() ?? '0') ?? 0;
            final jobItem = MechanicJobItem(
              jobId: jobId,
              tenantId: tenantId,
              productId: productId,
              productName: productData['name']?.toString() ?? '',
              productSku: productData['sku']?.toString(),
              quantity: quantity,
              unitPrice: unitPrice,
              totalPrice: quantity * unitPrice,
            );
            await createJobItem(jobItem);
          }
        }
      }

      // Create labor-as-item entry so services live in mechanic_job_items
      if (package.baseLaborCost > 0) {
        final hours = package.estimatedDurationHours <= 0
            ? 1.0
            : package.estimatedDurationHours;
        final hourlyRate = package.baseLaborCost / hours;

        final laborItem = MechanicJobItem(
          tenantId: tenantId,
          jobId: jobId,
          productName: package.name,
          productSku: null,
          quantity: hours,
          unitPrice: hourlyRate,
          totalPrice: package.baseLaborCost,
          notes: '${package.description} - ${hours}h labor',
        );

        await createJobItem(laborItem);
      }

      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error applying service package: $e');
      rethrow;
    }
  }

  /// Get dashboard statistics
  Future<Map<String, int>> getDashboardStats() async {
    try {
      final allJobs = await getJobs(includeCompleted: true);

      return {
        'total': allJobs.length,
        'pendiente':
            allJobs.where((j) => j.status == JobStatus.pendiente).length,
        'en_curso': allJobs.where((j) => j.status == JobStatus.enCurso).length,
        'esperando_repuestos': allJobs
            .where((j) => j.status == JobStatus.esperandoRepuestos)
            .length,
        'finalizado':
            allJobs.where((j) => j.status == JobStatus.finalizado).length,
        'entregado':
            allJobs.where((j) => j.status == JobStatus.entregado).length,
        'overdue': allJobs.where((j) => j.isOverdue && j.isActive).length,
      };
    } catch (e) {
      if (kDebugMode) print('Error fetching dashboard stats: $e');
      return {};
    }
  }

  /// Creates (or returns) the invoice owned by a billable workshop job.
  ///
  /// The guarded server command rejects quotations and incomplete/misclassified
  /// intake records before they can leak into accounting or inventory. Errors
  /// intentionally propagate so callers never report a financial document as
  /// created when the server refused it.
  Future<String> createInvoiceFromJob(String jobId) async {
    if (jobId.trim().isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Must not be empty');
    }

    final result = await _db.rpc(
      'create_billable_invoice_from_mechanic_job',
      params: {'p_job_id': jobId.trim()},
    );
    final invoiceId = result?.toString().trim() ?? '';
    if (invoiceId.isEmpty) {
      throw const FormatException(
        'Billable invoice command returned no invoice id',
      );
    }

    _rereadJobAfterCommand(jobId.trim());
    _debouncedNotify();
    if (kDebugMode) print('✅ Invoice created from job: $invoiceId');
    return invoiceId;
  }

  /// Sync a mechanic job to its linked invoice
  /// Called after updating job items to ensure invoice totals are fresh
  Future<void> syncJobToInvoice(String jobId) async {
    try {
      if (jobId.isEmpty) return;

      // Call the database function to sync job to invoice
      await _db.rpc(
        'sync_job_to_invoice',
        params: {'p_job_id': jobId},
      );

      // Wait briefly to ensure database transaction commits
      // This prevents race condition where UI fetches stale data
      await Future.delayed(const Duration(milliseconds: 100));

      notifyListeners();
      if (kDebugMode) print('✅ Job synced to invoice: $jobId');
    } catch (e) {
      if (kDebugMode) print('❌ Error syncing job to invoice: $e');
      rethrow;
    }
  }

  // Realtime subscription for mechanic jobs
  // Uses SURGICAL UPDATES - only updates the specific changed record in cache
  // instead of triggering full page rebuilds
  void _detachRealtimeChannels() {
    final jobsChannel = _mechanicJobsChannel;
    final jobBikesChannel = _jobBikesChannel;
    final salesInvoicesChannel = _salesInvoicesChannel;
    _mechanicJobsChannel = null;
    _jobBikesChannel = null;
    _salesInvoicesChannel = null;
    _realtimeSetupSerial++;
    _notifyDebounceTimer?.cancel();
    _invoiceNotifyDebounceTimer?.cancel();
    // Lo que se estaba leyendo era de la autoridad anterior: termina, pero
    // no publica (cada lectura comprueba su autoridad al volver).
    _jobRefreshes.clear();
    _jobBikeRefreshes.clear();
    _jobsChangedDuringLoad.clear();
    _jobBikesChangedDuringLoad.clear();

    if (jobsChannel != null) {
      unawaited(jobsChannel.unsubscribe());
    }
    if (jobBikesChannel != null) {
      unawaited(jobBikesChannel.unsubscribe());
    }
    if (salesInvoicesChannel != null) {
      unawaited(salesInvoicesChannel.unsubscribe());
    }
  }

  Future<void> _setupMechanicJobsRealtime(
    AuthorityCacheLease lease,
  ) async {
    try {
      if (!_cacheScope.owns(lease)) return;
      final tenantId = lease.scope.tenantId;
      final serial = _realtimeSetupSerial;

      // La base avisa qué trabajo cambió por el tema privado de la tienda
      // (`tenant_table_changes.dart`); el manejador lo vuelve a leer entero
      // por id, así que sólo necesita saber cuál fue.
      late final TenantTableChangeSubscription channel;
      channel = await TenantTableChanges.instance.listen(
        client: Supabase.instance.client,
        tenantId: tenantId,
        table: 'mechanic_jobs',
        readRows: false,
        onChange: (payload) =>
            _handleMechanicJobChange(channel, lease, payload),
        onReload: () => _reloadJobsAfterBulkChange(channel, lease),
      );

      if (serial != _realtimeSetupSerial || !_cacheScope.owns(lease)) {
        await channel.unsubscribe();
        return;
      }
      _mechanicJobsChannel = channel;

      if (!kReleaseMode) {
        debugPrint(
            '✅ [BikeshopService] Realtime subscription active (surgical mode)');
      }
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('❌ [BikeshopService] Failed to setup realtime: $e');
      }
    }
  }

  Future<void> _setupMechanicJobBikesRealtime(
    AuthorityCacheLease lease,
  ) async {
    try {
      if (!_cacheScope.owns(lease)) return;
      final tenantId = lease.scope.tenantId;
      final serial = _realtimeSetupSerial;

      late final TenantTableChangeSubscription channel;
      channel = await TenantTableChanges.instance.listen(
        client: Supabase.instance.client,
        tenantId: tenantId,
        table: 'mechanic_job_bikes',
        readRows: false,
        onChange: (payload) =>
            _handleMechanicJobBikeChange(channel, lease, payload),
        onReload: () => _reloadJobsAfterBulkChange(channel, lease),
      );

      if (serial != _realtimeSetupSerial || !_cacheScope.owns(lease)) {
        await channel.unsubscribe();
        return;
      }
      _jobBikesChannel = channel;

      if (!kReleaseMode) {
        debugPrint('✅ [BikeshopService] Job bike realtime subscription active');
      }
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('❌ [BikeshopService] Failed to setup job bike realtime: $e');
      }
    }
  }

  /// A statement changed more rows than a message names, or the topic came
  /// back after a gap: what is cached stops being trusted and whoever shows
  /// it asks again.
  void _reloadJobsAfterBulkChange(
    TenantTableChangeSubscription channel,
    AuthorityCacheLease lease,
  ) {
    if (!_cacheScope.owns(lease)) return;
    if (!identical(channel, _mechanicJobsChannel) &&
        !identical(channel, _jobBikesChannel)) {
      return;
    }
    invalidateJobsCache();
    invalidateJobBikesCache();
    if (!mounted) return;
    notifyListeners();
  }

  void _handleMechanicJobBikeChange(
    TenantTableChangeSubscription channel,
    AuthorityCacheLease lease,
    PostgresChangePayload payload,
  ) {
    if (!_cacheScope.owns(lease) || !identical(channel, _jobBikesChannel)) {
      return;
    }

    try {
      switch (payload.eventType) {
        case PostgresChangeEvent.insert:
        case PostgresChangeEvent.update:
          final rawNew = payload.newRecord;
          if (!_recordMatchesLease(rawNew, lease)) return;
          final jobBikeId = rawNew['id']?.toString();
          if (jobBikeId != null && jobBikeId.isNotEmpty) {
            unawaited(_jobBikeRefreshes.request(jobBikeId));
          }
          break;
        case PostgresChangeEvent.delete:
          final rawOld = payload.oldRecord;
          if (!_recordMatchesLease(rawOld, lease)) return;
          final jobBikeId = rawOld['id']?.toString();
          if (jobBikeId != null && jobBikeId.isNotEmpty) {
            _removeJobBikeFromCache(
              jobBikeId,
              jobId: rawOld['job_id']?.toString(),
            );
            if (!mounted) return;
            _debouncedNotify();
          }
          break;
        default:
          break;
      }
    } catch (e) {
      debugPrint(
          '⚠️ [BikeshopService] Error handling job bike realtime change: $e');
      _debouncedNotify();
    }
  }

  Future<void> _fetchAndUpdateJobBike(
    String jobBikeId,
    AuthorityCacheLease lease,
  ) async {
    _jobBikesChangedDuringLoad.note(jobBikeId);
    try {
      final data = await Supabase.instance.client
          .from('mechanic_job_bikes')
          .select('''
            *,
            bike:bikes(*),
            status:job_statuses(*)
          ''')
          .eq('id', jobBikeId)
          .eq(
            'tenant_id',
            lease.scope.tenantId,
          )
          .maybeSingle();

      if (!_cacheScope.owns(lease)) return;
      if (data == null) {
        // Ya no existe: si una carga completa la trajo de vuelta, sale.
        final cached = _cachedAllJobBikes?.values.any(
              (jobBikes) => jobBikes.any((entry) => entry.id == jobBikeId),
            ) ??
            false;
        if (!cached) return;
        _removeJobBikeFromCache(jobBikeId);
        if (mounted) _debouncedNotify();
        return;
      }
      if (data['tenant_id']?.toString() != lease.scope.tenantId) return;

      final jobBike = MechanicJobBike.fromJson(data);
      _upsertJobBikeInCache(jobBike);
      if (!mounted) return;
      _debouncedNotify();
    } catch (e) {
      debugPrint(
          '⚠️ [BikeshopService] Error fetching job bike for surgical update: $e');
    }
  }

  /// Handle realtime change for mechanic_jobs with SURGICAL UPDATE
  /// Fetches the complete record with joins to ensure all data is available
  void _handleMechanicJobChange(
    TenantTableChangeSubscription channel,
    AuthorityCacheLease lease,
    PostgresChangePayload payload,
  ) {
    if (!_cacheScope.owns(lease) || !identical(channel, _mechanicJobsChannel)) {
      return;
    }

    try {
      switch (payload.eventType) {
        case PostgresChangeEvent.insert:
        case PostgresChangeEvent.update:
          final rawNew = payload.newRecord;
          if (!_recordMatchesLease(rawNew, lease)) return;
          final jobId = rawNew['id']?.toString();
          if (jobId != null && jobId.isNotEmpty) {
            // Se lee el trabajo completo, de a una lectura por trabajo.
            _refreshJobOnNotice(jobId);
          }
          break;
        case PostgresChangeEvent.delete:
          final rawOld = payload.oldRecord;
          if (!_recordMatchesLease(rawOld, lease)) return;
          final id = rawOld['id']?.toString();
          if (id != null) {
            _surgicalRemoveJob(id);
            debugPrint('🔧 [BikeshopService] Surgical remove: $id');
            if (!mounted) return;
            notifyListeners();
          }
          break;
        default:
          break;
      }
    } catch (e) {
      debugPrint('⚠️ [BikeshopService] Error handling realtime change: $e');
      // Fallback to debounced notify on error
      _debouncedNotify();
    }
  }

  /// Lee de nuevo un trabajo con sus proyecciones y lo deja en la lista.
  /// Devuelve false sólo si no se pudo leer: la lista sigue con lo que tenía.
  ///
  /// Un trabajo que ya no se encuentra (archivado, borrado) sale de la
  /// lista. Archivar es un cambio de la fila, no un borrado: antes llegaba el
  /// aviso, la lectura no devolvía nada y el trabajo archivado seguía a la
  /// vista en los otros equipos hasta su próxima carga completa.
  Future<bool> _fetchAndUpdateJob(
    String jobId,
    AuthorityCacheLease lease,
  ) async {
    _jobsChangedDuringLoad.note(jobId);
    try {
      // Fetch with job_status join only. Subject data is hydrated separately.
      final data = await Supabase.instance.client
          .from('mechanic_jobs')
          .select('''
            *,
            job_status:job_statuses(*)
          ''')
          .eq('id', jobId)
          .eq(
            'tenant_id',
            lease.scope.tenantId,
          )
          .isFilter('deleted_at', null)
          .maybeSingle();

      if (!_cacheScope.owns(lease)) return true;
      if (data == null) {
        if (_cachedJobById(jobId) == null) return true;
        _surgicalRemoveJob(jobId);
        debugPrint('🔧 [BikeshopService] Surgical remove (gone): $jobId');
        if (mounted) notifyListeners();
        return true;
      }
      if (data['tenant_id']?.toString() != lease.scope.tenantId) return true;

      final hydrated = await _hydrateJobOperationalProjections([
        MechanicJob.fromJson(data),
      ]);
      if (!_cacheScope.owns(lease)) return true;
      final job = hydrated.first;
      _surgicalUpdateJob(job);
      debugPrint('🔧 [BikeshopService] Surgical update: ${job.jobNumber}');

      if (mounted) notifyListeners();
      return true;
    } catch (e) {
      debugPrint(
          '⚠️ [BikeshopService] Error fetching job for surgical update: $e');
      return false;
    }
  }

  /// Surgically update or add a job in the cache without invalidating it
  void _surgicalUpdateJob(MechanicJob job) {
    _jobsChangedDuringLoad.note(job.id);
    final cachedJobs = _cachedJobs;
    if (cachedJobs == null) return;

    _cachedJobs = upsertMechanicJobCacheProjection(
      cachedJobs: cachedJobs,
      authoritative: job,
    );
  }

  MechanicJob? _cachedJobById(String jobId) {
    final jobs = _cachedJobs;
    if (jobs == null) return null;
    for (final job in jobs) {
      if (job.id == jobId) return job;
    }
    return null;
  }

  /// Refreshes only the lifecycle projection after the acknowledged row has
  /// already reached the UI. The generation/status guards prevent a slower
  /// projection request from overwriting a newer status transition.
  Future<void> _refreshJobTimeMetricsAfterTransition(
    MechanicJob authoritativeJob,
    AuthorityCacheLease lease,
  ) async {
    final withoutMetrics = authoritativeJob.copyWith(timeMetrics: null);
    final hydrated = (await _hydrateJobTimeMetrics([withoutMetrics])).first;
    final metrics = hydrated.timeMetrics;
    if (metrics == null || !_cacheScope.owns(lease)) return;

    final current = _cachedJobById(authoritativeJob.id ?? '');
    if (current == null ||
        current.statusId != authoritativeJob.statusId ||
        current.updatedAt != authoritativeJob.updatedAt) {
      return;
    }

    _surgicalUpdateJob(current.copyWith(timeMetrics: metrics));
    if (mounted) notifyListeners();
  }

  /// Surgically remove a job from the cache
  void _surgicalRemoveJob(String jobId) {
    _jobsChangedDuringLoad.note(jobId);
    final cachedJobs = _cachedJobs;
    if (cachedJobs == null) return;
    _cachedJobs = removeMechanicJobCacheProjection(
      cachedJobs: cachedJobs,
      jobId: jobId,
    );
  }

  /// Setup realtime subscription for sales_invoices (for invoice status updates)
  /// Uses lighter-weight notification since we don't cache invoices here
  Future<void> _setupSalesInvoicesRealtime(
    AuthorityCacheLease lease,
  ) async {
    try {
      if (!_cacheScope.owns(lease)) return;
      final tenantId = lease.scope.tenantId;
      final serial = _realtimeSetupSerial;

      late final TenantTableChangeSubscription channel;
      channel = await TenantTableChanges.instance.listen(
        client: Supabase.instance.client,
        tenantId: tenantId,
        table: 'sales_invoices',
        // Only care about updates (status changes)
        event: PostgresChangeEvent.update,
        readRows: false,
        onChange: (payload) =>
            _handleSalesInvoiceChange(channel, lease, payload),
      );

      if (serial != _realtimeSetupSerial || !_cacheScope.owns(lease)) {
        await channel.unsubscribe();
        return;
      }
      _salesInvoicesChannel = channel;

      if (!kReleaseMode) {
        debugPrint(
            '✅ [BikeshopService] Sales invoices realtime subscription active');
      }
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint(
            '❌ [BikeshopService] Failed to setup sales invoices realtime: $e');
      }
    }
  }

  void _handleSalesInvoiceChange(
    TenantTableChangeSubscription channel,
    AuthorityCacheLease lease,
    PostgresChangePayload payload,
  ) {
    if (!_cacheScope.owns(lease) ||
        !identical(channel, _salesInvoicesChannel) ||
        !_recordMatchesLease(payload.newRecord, lease)) {
      return;
    }

    // Try to find whether this invoice serves a cached job and update only it.
    try {
      final invoiceId = payload.newRecord['id']?.toString();
      if (_cachedJobs != null && invoiceId != null) {
        final jobIndex =
            _cachedJobs!.indexWhere((job) => job.invoiceId == invoiceId);
        if (jobIndex != -1) {
          final jobId = _cachedJobs![jobIndex].id;
          if (jobId != null) {
            debugPrint(
                '🔗 [BikeshopService] Invoice update linked to job $jobId - refreshing job...');
            _refreshJobOnNotice(jobId);
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ [BikeshopService] Error linking invoice to job: $e');
    }

    _debouncedNotifyInvoiceChange(lease);
  }

  bool _recordMatchesLease(
    Map<String, dynamic> record,
    AuthorityCacheLease lease,
  ) {
    final tenantId = record['tenant_id']?.toString();
    return tenantId == null ||
        tenantId.isEmpty ||
        tenantId == lease.scope.tenantId;
  }

  Timer? _invoiceNotifyDebounceTimer;

  /// Longer debounce for invoice changes (3 seconds) - less disruptive
  void _debouncedNotifyInvoiceChange(AuthorityCacheLease lease) {
    _invoiceNotifyDebounceTimer?.cancel();
    _invoiceNotifyDebounceTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_cacheScope.owns(lease)) return;
      debugPrint(
          '🔔 [BikeshopService] Invoice change notification (3s debounce)');
      notifyListeners();
    });
  }

  /// Debounced notifyListeners - prevents excessive reloads
  void _debouncedNotify() {
    _notifyDebounceTimer?.cancel();
    _notifyDebounceTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return; // Don't notify if disposed
      notifyListeners();
    });
  }

  bool get mounted => !_isDisposed;
  bool _isDisposed = false;

  // ========== SOFT DELETE METHODS ==========

  /// Archives a workshop job through the audited, replay-safe DB command.
  Future<Map<String, dynamic>> softDeleteJob(
    String jobId, {
    required String reason,
    required String operationKey,
  }) =>
      _setJobArchived(
        jobId,
        archived: true,
        reason: reason,
        operationKey: operationKey,
      );

  /// Restores a workshop job through the same audited command.
  Future<Map<String, dynamic>> restoreJob(
    String jobId, {
    required String reason,
    required String operationKey,
  }) =>
      _setJobArchived(
        jobId,
        archived: false,
        reason: reason,
        operationKey: operationKey,
      );

  Future<Map<String, dynamic>> _setJobArchived(
    String jobId, {
    required bool archived,
    required String reason,
    required String operationKey,
  }) async {
    try {
      final response = await Supabase.instance.client.rpc(
        'set_mechanic_job_archived',
        params: {
          'p_job_id': jobId,
          'p_archived': archived,
          'p_reason': reason,
          'p_idempotency_key': operationKey,
        },
      );
      if (response is! Map) {
        throw StateError('La base de datos no confirmó la acción.');
      }
      final result = Map<String, dynamic>.from(response);
      if (result['job_id']?.toString() != jobId ||
          result['archived'] != archived ||
          result['operation_id'] == null ||
          result['event_id'] == null) {
        throw StateError('La confirmación de la base de datos no coincide.');
      }

      invalidateJobsCache();
      _debouncedNotify();
      debugPrint('${archived ? '🗑️' : '♻️'} Audited job archive: $jobId');
      return result;
    } catch (e) {
      if (kDebugMode) print('Error changing job archive state: $e');
      rethrow;
    }
  }

  /// Get only soft-deleted jobs (for "Eliminados" view)
  Future<List<MechanicJob>> getDeletedJobs() async {
    try {
      final data = await Supabase.instance.client
          .from('mechanic_jobs')
          .select()
          .not('deleted_at', 'is', null)
          .order('deleted_at', ascending: false);

      return (data as List<dynamic>)
          .map((json) => MechanicJob.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching deleted jobs: $e');
      rethrow;
    }
  }

  /// Hard deletion is intentionally unavailable: operational and financial
  /// evidence must remain restorable and traceable.
  Future<void> permanentlyDeleteJob(String jobId) async {
    throw UnsupportedError(
      'Los trabajos se archivan; no se eliminan físicamente.',
    );
  }

  // ============================================================
  // JOB SUBJECTS CRUD (per-tenant component catalog)
  // ============================================================

  List<JobSubject>? _cachedSubjects;

  List<JobSubject> get cachedSubjects => _cachedSubjects ?? [];

  void invalidateSubjectsCache() {
    _cachedSubjects = null;
  }

  Future<List<JobSubject>> getJobSubjects({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedSubjects != null) return _cachedSubjects!;
    try {
      final data = await Supabase.instance.client
          .from('job_subjects')
          .select()
          .eq('is_active', true)
          .order('category')
          .order('sort_order')
          .order('name') as List<dynamic>;
      _cachedSubjects = data
          .map((j) => JobSubject.fromJson(j as Map<String, dynamic>))
          .toList();
      return _cachedSubjects!;
    } catch (e) {
      if (kDebugMode) print('Error fetching job subjects: $e');
      rethrow;
    }
  }

  Future<List<JobSubject>> getAllJobSubjects() async {
    try {
      final data = await Supabase.instance.client
          .from('job_subjects')
          .select()
          .order('category')
          .order('sort_order')
          .order('name') as List<dynamic>;
      return data
          .map((j) => JobSubject.fromJson(j as Map<String, dynamic>))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching all job subjects: $e');
      rethrow;
    }
  }

  Future<JobSubject?> getJobSubjectById(String subjectId) async {
    if (subjectId.trim().isEmpty) return null;
    try {
      final data = await _db.selectById('job_subjects', subjectId.trim());
      return data == null ? null : JobSubject.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error fetching job subject: $e');
      rethrow;
    }
  }

  Future<JobSubject> createJobSubject(JobSubject subject) async {
    try {
      final payload = subject.toJson();
      if ((payload['tenant_id'] as String?)?.isEmpty ?? false) {
        payload.remove('tenant_id');
      }
      final data = await _db.insert('job_subjects', payload);
      invalidateSubjectsCache();
      return JobSubject.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating job subject: $e');
      rethrow;
    }
  }

  Future<JobSubject> updateJobSubject(JobSubject subject) async {
    try {
      final payload = subject.toJson(forUpdate: true);
      if ((payload['tenant_id'] as String?)?.isEmpty ?? false) {
        payload.remove('tenant_id');
      }
      final data = await _db.update('job_subjects', subject.id!, payload);
      invalidateSubjectsCache();
      return JobSubject.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating job subject: $e');
      rethrow;
    }
  }

  Future<void> deleteJobSubject(String subjectId) async {
    try {
      await _db.delete('job_subjects', subjectId);
      invalidateSubjectsCache();
    } catch (e) {
      if (kDebugMode) print('Error deleting job subject: $e');
      rethrow;
    }
  }

  /// Resolves a job's ambiguous physical intake through the canonical,
  /// append-only classification command.
  ///
  /// The server validates tenant/customer ownership, rewires the physical
  /// bike/component anchor atomically and clears `mode_needs_review` only when
  /// the requested evidence is valid. [operationKey] is mandatory so every
  /// retry after an uncertain response replays the same semantic command.
  Future<MechanicJobIntakeClassificationResult> classifyMechanicJobIntake(
    String jobId, {
    required JobIntakeKind intakeKind,
    required String operationKey,
    String? bikeId,
    String? subjectId,
    String? subjectNotes,
    String? reason,
  }) async {
    final request = MechanicJobIntakeClassificationRequest(
      jobId: jobId,
      intakeKind: intakeKind,
      operationKey: operationKey,
      bikeId: bikeId,
      subjectId: subjectId,
      subjectNotes: subjectNotes,
      reason: reason,
    );
    final coordinator = MechanicJobIntakeClassificationCoordinator(
      send: (params) => _db.rpc(
        'classify_mechanic_job_intake',
        params: params,
      ),
      readback: getJobById,
      isOutcomeAmbiguous: _isWorkshopCommandOutcomeAmbiguous,
    );

    try {
      return await coordinator.execute(request);
    } finally {
      // An uncertain response may still have committed. Always invalidate the
      // projections so realtime or the next explicit load cannot reuse stale
      // mode/bicycle counts.
      invalidateJobsCache();
      invalidateJobBikesCache();
      _debouncedNotify();
    }
  }

  /// Reclassifies an audited legacy row as a sale without inventing a physical
  /// workshop intake. The server owns the atomic mode/event update.
  Future<MechanicJobSaleClassificationResult> classifyMechanicJobAsSale(
    String jobId, {
    required String operationKey,
    String? reason,
  }) async {
    final request = MechanicJobSaleClassificationRequest(
      jobId: jobId,
      operationKey: operationKey,
      reason: reason,
    );
    final coordinator = MechanicJobSaleClassificationCoordinator(
      send: (params) => _db.rpc(
        'classify_mechanic_job_as_sale',
        params: params,
      ),
      readback: getJobById,
      isOutcomeAmbiguous: _isWorkshopCommandOutcomeAmbiguous,
    );

    try {
      return await coordinator.execute(request);
    } finally {
      invalidateJobsCache();
      invalidateJobBikesCache();
      _debouncedNotify();
    }
  }

  bool _isWorkshopCommandOutcomeAmbiguous(Object error) {
    return error is! PostgrestException ||
        error.code == null ||
        error.code!.isEmpty;
  }

  // ============================================================
  // JOB TYPE CONVERSION METHODS
  // ============================================================

  /// Atomically converts an approved quotation into a billable bicycle
  /// service, component service, or product-only sale. The server appends the
  /// audit event and creates the invoice in the same transaction.
  /// [operationKey] belongs to the caller and must be reused until the exact
  /// outcome is confirmed.
  Future<MechanicJobQuotationCommandResult> convertToBillableJob(
    String jobId, {
    required JobType targetType,
    required String operationKey,
    String? reason,
    bool createInvoice = true,
    String? bikeId,
    String? subjectId,
  }) async {
    final normalizedJobId = jobId.trim();
    if (normalizedJobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Must not be empty');
    }
    if (targetType != JobType.service &&
        targetType != JobType.itemService &&
        targetType != JobType.sale) {
      throw ArgumentError.value(
        targetType,
        'targetType',
        'Only service, itemService and sale are billable conversion targets',
      );
    }

    final request = MechanicJobQuotationCommandRequest.conversion(
      jobId: normalizedJobId,
      targetJobType: targetType == JobType.sale ? 'sale' : targetType.dbValue,
      reason: reason,
      createInvoice: createInvoice,
      bikeId: bikeId,
      subjectId: subjectId,
      operationKey: operationKey,
    );
    try {
      return await _quotationCommandCoordinator.execute(request);
    } finally {
      // A lost response can happen after PostgreSQL committed the conversion.
      // Never leave list/bicycle projections authoritative after any attempt.
      invalidateJobsCache();
      invalidateJobBikesCache();
      _debouncedNotify();
    }
  }

  /// Backwards-compatible bicycle-service shortcut used by existing table
  /// actions. New conversion UI should call [convertToBillableJob] explicitly
  /// so component intake cannot be mistaken for a bicycle.
  Future<MechanicJobQuotationCommandResult> convertToServiceJob(
    String jobId, {
    required String operationKey,
    String? reason,
    bool createInvoice = true,
    String? bikeId,
  }) {
    return convertToBillableJob(
      jobId,
      targetType: JobType.service,
      operationKey: operationKey,
      reason: reason,
      createInvoice: createInvoice,
      bikeId: bikeId,
    );
  }

  /// Updates quotation state through the append-only audited command.
  /// [operationKey] belongs to the caller and must survive every retry of the
  /// same status/reason request.
  Future<MechanicJobQuotationCommandResult> updateQuotationStatus(
    String jobId,
    QuotationStatus status, {
    required String operationKey,
    String? reason,
  }) async {
    final normalizedJobId = jobId.trim();
    if (normalizedJobId.isEmpty) {
      throw ArgumentError.value(jobId, 'jobId', 'Must not be empty');
    }

    final request = MechanicJobQuotationCommandRequest.transition(
      jobId: normalizedJobId,
      status: status.dbValue,
      reason: reason,
      operationKey: operationKey,
    );
    try {
      return await _quotationCommandCoordinator.execute(request);
    } finally {
      // The exact event receipt is authoritative. Invalidate cached rows even
      // when acknowledgement is uncertain so a later refresh reads truth.
      invalidateJobsCache();
      _debouncedNotify();
    }
  }

  MechanicJobQuotationCommandCoordinator get _quotationCommandCoordinator =>
      MechanicJobQuotationCommandCoordinator(
        send: (functionName, params) => _db.rpc(
          functionName,
          params: params,
        ),
        readback: _getQuotationCommandEvent,
        readInvariant: _quotationTransitionInvariantMatches,
        isOutcomeAmbiguous: _isWorkshopCommandOutcomeAmbiguous,
      );

  Future<Map<String, dynamic>?> _getQuotationCommandEvent(
    String operationKey,
    String jobId,
  ) async {
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No tenant context for quotation receipt readback');
    }
    final data = await Supabase.instance.client
        .from('mechanic_job_mode_events')
        .select()
        .eq('tenant_id', tenantId)
        .eq('job_id', jobId)
        .eq('operation_key', operationKey)
        .maybeSingle();
    return data == null ? null : Map<String, dynamic>.from(data);
  }

  Future<bool> _quotationTransitionInvariantMatches(
    MechanicJobQuotationCommandRequest request,
  ) async {
    if (request.kind != MechanicJobQuotationCommandKind.transition) {
      return false;
    }
    final tenantId = await _tenantService.getTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No tenant context for quotation invariant readback');
    }
    final data = await Supabase.instance.client
        .from('mechanic_jobs')
        .select('id, job_type, workflow_kind, quotation_status')
        .eq('tenant_id', tenantId)
        .eq('id', request.jobId)
        .isFilter('deleted_at', null)
        .maybeSingle();
    return data != null &&
        data['job_type']?.toString() == 'quotation' &&
        data['workflow_kind']?.toString() == 'quotation' &&
        data['quotation_status']?.toString() == request.status;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _outboxRunsSubscription?.cancel();
    _detachRealtimeChannels();
    super.dispose();
  }
}

/// La lectura de un trabajo no se pudo hacer: quien la esperaba decide.
class _JobNotReadException implements Exception {
  const _JobNotReadException();
}

/// Las filas de una lista que cambiaron por otro camino mientras una carga
/// completa de esa lista venía en camino.
///
/// La carga completa lee todo en un instante y publica uno o dos segundos
/// después. Una fila que en ese rato se releyó sola —un aviso de la base, el
/// recibo de un comando— puede ser más nueva que la que trae la carga. Quien
/// publica la carga pide de nuevo las que [take] devuelve.
class _RowsChangedDuringLoad {
  int _loads = 0;
  final Set<String> _ids = <String>{};

  /// Empieza una carga completa.
  void begin() {
    if (_loads == 0) _ids.clear();
    _loads++;
  }

  /// La carga [load] deja de estar en camino cuando termina, publique o no.
  void endWith(Future<Object?> load) {
    unawaited(
      load.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        if (_loads > 0) _loads--;
      }),
    );
  }

  /// La fila [id] cambió ahora: se anota si hay una carga en camino.
  void note(String? id) {
    if (id == null || id.isEmpty || _loads == 0) return;
    _ids.add(id);
  }

  /// Las anotadas, que quedan olvidadas.
  List<String> take() {
    final ids = _ids.toList(growable: false);
    _ids.clear();
    return ids;
  }

  /// Olvida las anotadas: cambió quién mira.
  void clear() => _ids.clear();
}
