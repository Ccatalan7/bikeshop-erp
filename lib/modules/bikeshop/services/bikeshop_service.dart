import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/coalesced_read.dart';
import '../models/bike_memory.dart';
import '../models/bikeshop_models.dart';
import '../utils/job_row_search.dart';
import '../models/job_stage.dart';
import '../models/workshop_operation_metrics.dart';
import 'bike_search.dart';
import 'bike_technical_fact_patch.dart';
import 'bike_type_review.dart';
import 'job_attachments.dart';
import 'job_line_save.dart';
import 'job_completion_blocked.dart';
import 'job_next_step_service.dart';
import 'job_quote_versions_service.dart';
import 'workshop_command_outbox.dart';
import 'wheel_service_facts.dart';
import 'mechanic_job_form_persistence_policy.dart';
import 'mechanic_job_cache_reconciler.dart';
import 'mechanic_job_intake_classification_coordinator.dart';
import 'mechanic_job_quotation_command_coordinator.dart';
import 'mechanic_job_sale_classification_coordinator.dart';
import 'mechanic_job_status_transition_coordinator.dart';
import 'mechanic_job_warranty_command_coordinator.dart';

/// Lo que dejó un cambio de estado (B4.2): el trabajo como quedó y lo que
/// hace falta para deshacerlo.
class JobStatusChange {
  const JobStatusChange({
    required this.job,
    required this.changed,
    this.transitionId,
    this.fromStatusId,
    this.nextSteps,
    this.usedAnswers = false,
  });

  final MechanicJob job;

  /// Falso cuando el trabajo ya estaba en ese estado.
  final bool changed;

  /// La fila del registro que dejó el cambio; nula si el comprobante se
  /// releyó después de perder la respuesta.
  final String? transitionId;

  /// El estado de antes del cambio.
  final String? fromStatusId;

  /// Lo que sigue ahora, tal como lo devolvió la base (`next_steps`): lo lee
  /// [JobNextStepService.applyTransitionResponse].
  final Object? nextSteps;
  final bool usedAnswers;

  bool get canUndo =>
      changed &&
      transitionId != null &&
      fromStatusId != null &&
      (usedAnswers || fromStatusId != job.statusId);
}

class BikeshopService extends ChangeNotifier {
  final DatabaseService _db;
  final TenantService _tenantService;

  TenantTableChangeSubscription? _mechanicJobsChannel;
  TenantTableChangeSubscription? _jobBikesChannel;
  TenantTableChangeSubscription?
      _salesInvoicesChannel; // For invoice status updates

  /// El sí del cliente a las condiciones de su recepción: no toca la fila del
  /// trabajo, así que avisa aparte.
  TenantTableChangeSubscription? _receptionsChannel;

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
  ///
  /// Relee la fila y, aparte, lo que sigue en ese trabajo.
  void _refreshJobOnNotice(String jobId) =>
      unawaited(_rereadJobOnNotice(jobId));

  Future<void> _rereadJobOnNotice(String jobId) {
    JobNextStepService.shared.rereadOnNotice(jobId);
    return _jobRefreshes.request(jobId).catchError((Object _) {});
  }

  /// Los vuelve a leer: la base los movió en la lectura de sus repuestos.
  void rereadJobs(Iterable<String> jobIds) =>
      jobIds.forEach(_refreshJobOnNotice);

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
      _rereadJobOnNotice(jobId);

  /// Lo mismo para el aviso de una bici de un trabajo.
  @visibleForTesting
  Future<void> refreshJobBikeAsANoticeWould(String jobBikeId) =>
      _jobBikeRefreshes.request(jobBikeId);

  /// Relee sólo el trabajo afectado tras un comando de presupuesto que
  /// escribió líneas fuera del guardado del formulario.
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
  Map<String, BikeSearchFacts>? _cachedBikeFacts;
  DateTime? _bikeFactsCacheTime;
  late final AuthorityScopedLoad<Map<String, BikeSearchFacts>> _bikeFactsLoad =
      AuthorityScopedLoad<Map<String, BikeSearchFacts>>(_cacheScope);
  late final AuthorityScopedLoad<Map<String, List<MechanicJobBike>>>
      _jobBikesLoad =
      AuthorityScopedLoad<Map<String, List<MechanicJobBike>>>(_cacheScope);

  // Public getters for cached data (instant access)
  List<MechanicJob> get cachedJobs => _cachedJobs ?? [];
  List<Bike> get cachedBikes => _cachedBikes ?? [];
  Map<String, List<MechanicJobBike>> get cachedAllJobBikes => _cloneJobBikesMap(
      _cachedAllJobBikes ?? const <String, List<MechanicJobBike>>{});
  Map<String, BikeSearchFacts> get cachedBikeSearchFacts =>
      _cachedBikeFacts ?? const {};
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
    _bikeFactsLoad.detach();
    _cachedBikeFacts = null;
    _bikeFactsCacheTime = null;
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
  /// de una transición —la historia de la bici al terminar— también corre, como
  /// si se hubiera aplicado con ella abierta.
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
    _bikeFactsLoad.detach();
    _jobBikesLoad.detach();
    _cachedJobs = null;
    _cachedBikes = null;
    _cachedBikeFacts = null;
    _cachedAllJobBikes = null;
    _jobsCacheTime = null;
    _bikesCacheTime = null;
    _bikeFactsCacheTime = null;
    _jobBikesCacheTime = null;
    _detachRealtimeChannels();
    final lease = _cacheScope.capture();
    if (lease != null) {
      unawaited(_setupMechanicJobsRealtime(lease));
      unawaited(_setupMechanicJobBikesRealtime(lease));
      unawaited(_setupSalesInvoicesRealtime(lease));
      unawaited(_setupReceptionsRealtime(lease));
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

  /// Lo que se sabe de cada bici, sólo para encontrarla: lo que dice su ficha
  /// (frenos, velocidades, suspensión, lo que se vio en su foto) y lo que el
  /// taller le puso en cada trabajo. Dos lecturas para todas (36 y 115 kB el
  /// 2026-12-21).
  Future<Map<String, BikeSearchFacts>> getBikeSearchFacts({
    bool forceRefresh = false,
  }) async {
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    if (!forceRefresh &&
        _cachedBikeFacts != null &&
        _isCacheValid(_bikeFactsCacheTime)) {
      return _cachedBikeFacts!;
    }
    return _bikeFactsLoad.run(
      load: (lease) async {
        final parts = _readBikeJobParts();
        final sheets = await _readBikeSheets(lease.scope.tenantId);
        return joinBikeSearchFacts(sheets, await parts);
      },
      publish: (facts, _) {
        _cachedBikeFacts = facts;
        _bikeFactsCacheTime = DateTime.now();
      },
    );
  }

  Future<Map<String, Map<String, dynamic>>> _readBikeSheets(
      String tenantId) async {
    const page = 1000;
    final sheets = <String, Map<String, dynamic>>{};
    for (var from = 0;; from += page) {
      final rows = await Supabase.instance.client
          .from('bike_profiles')
          .select('bike_id, values:technical_profile->values, '
              'photo:technical_profile->photoObservations')
          .eq('tenant_id', tenantId)
          .order('bike_id', ascending: true)
          .range(from, from + page - 1);
      for (final row in rows) {
        final found = bikeSearchFacts(row['values'], row['photo']);
        if (found.isNotEmpty) sheets['${row['bike_id']}'] = found;
      }
      if (rows.length < page) return sheets;
    }
  }

  /// Sin esto se busca igual, menos por lo que el taller le puso.
  Future<Object?> _readBikeJobParts() async {
    try {
      return await Supabase.instance.client.rpc('bike_job_parts_v1');
    } catch (error) {
      debugPrint('Bike job parts load failed: $error');
      return null;
    }
  }

  /// Las fichas cuyo tipo no calza con su nombre o su aro, menos las que una
  /// persona ya confirmó. Una lectura para todas, sin bajar fichas técnicas.
  Future<Map<String, BikeTypeDoubt>> pendingTypeReviews(
      List<Bike> bikes) async {
    final candidates = <String, BikeTypeDoubt>{
      for (final bike in bikes)
        if (bikeTypeDoubt(bike) case final doubt?) bike.id!: doubt,
    };
    if (candidates.isEmpty) return candidates;
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    final lease = _cacheScope.capture();
    if (lease == null || bikes.any((b) => b.tenantId != lease.scope.tenantId)) {
      throw const AuthorityScopeChangedException();
    }
    final confirmed = await Supabase.instance.client
        .from('bike_profiles')
        .select('bike_id')
        .eq('tenant_id', lease.scope.tenantId)
        .inFilter('bike_id', candidates.keys.toList())
        .eq('technical_profile->confirmed->>bikeType', 'true');
    if (!_cacheScope.owns(lease)) throw const AuthorityScopeChangedException();
    for (final row in confirmed) {
      candidates.remove(row['bike_id']);
    }
    return candidates;
  }

  /// Sólo por acción expresa del taller. Vuelve a leer antes de confirmar y
  /// deja que el comando atómico compruebe ambas versiones al escribir.
  Future<Bike> confirmBikeType(Bike seen, BikeType chosen) async {
    if (bikeTypeDoubt(seen) == null) {
      throw StateError('Nothing to review');
    }
    final id = seen.id!;
    final pending = await pendingBikeSaveState(id);
    if (pending.pendingSaveKey != null || pending.unreadable) {
      throw StateError('Pending bike save');
    }
    final current = await getBikeAggregate(id);
    final bike = current.bike;
    if (bike.id != id ||
        bike.tenantId != seen.tenantId ||
        bike.customerId != seen.customerId ||
        !bike.isActive ||
        bike.bikeType != seen.bikeType ||
        !bike.updatedAt.isAtSameMomentAs(seen.updatedAt)) {
      throw StateError('Bike changed');
    }
    if (current.profile?.technicalConfirmed['bikeType'] == true) return bike;
    final profile = confirmTypeProfile(bike, current.profile, chosen: chosen);
    final saved = await _submitBikeAggregate(
      bike: bike,
      operationKey: const Uuid().v4(),
      bikePayload: {'bike_type': chosen.dbValue},
      profilePayload: {'technical_profile': profile.technicalProfile},
      expectedBikeUpdatedAt: bike.updatedAt,
      expectedProfileUpdatedAt: current.profile?.updatedAt,
    );
    if (saved.bike.bikeType != chosen ||
        saved.profile?.technicalConfirmed['bikeType'] != true) {
      throw StateError('Missing type confirmation');
    }
    return saved.bike;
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
    return _submitBikeAggregate(
      bike: bike,
      operationKey: operationKey,
      trigger: trigger,
      acknowledgedPendingCreations: acknowledgedPendingCreations,
      expectedBikeUpdatedAt: expectedBikeUpdatedAt,
      expectedProfileUpdatedAt: expectedProfileUpdatedAt,
      bikePayload:
          bikeAggregatePayload(bike, clearCatalogLinks: clearCatalogLinks),
      profilePayload: profile == null
          ? null
          : (Map<String, dynamic>.from(profile.toJson())
            ..remove('tenant_id')
            ..remove('bike_id')
            ..remove('created_at')
            ..remove('updated_at')),
    );
  }

  Future<BikeAggregateSaveResult> _submitBikeAggregate({
    required Bike bike,
    required String operationKey,
    required Map<String, dynamic> bikePayload,
    required Map<String, dynamic>? profilePayload,
    required DateTime? expectedBikeUpdatedAt,
    required DateTime? expectedProfileUpdatedAt,
    WorkshopCommandTrigger trigger = WorkshopCommandTrigger.save,
    Set<String>? acknowledgedPendingCreations,
  }) async {
    try {
      final bikeId = bike.id;
      if (bikeId == null || bikeId.isEmpty) {
        throw ArgumentError('Atomic bicycle save requires a stable bike id');
      }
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

  /// Registrar o deshacer una aprobación abre o cierra en la base la puerta
  /// de facturar el presupuesto (`mechanic_job_approval_open_gate_internal`):
  /// el estado del trabajo cambia sin pasar por este servicio. Se relee por
  /// la misma lectura que pide el aviso de la base y se devuelve como quedó,
  /// para que la pantalla que registró el sí lo muestre al tiro.
  ///
  /// **Por qué (2026-12-12).** Tras «Aprobado · En persona» en PG-00752 la
  /// etiqueta «Presupuesto» siguió como pendiente, y «Facturar presupuesto»
  /// no aparecía: el aviso de la base llegó dentro de los 3 s en que la tabla
  /// ignora avisos por su propia operación, y la carga que siguió leyó la
  /// copia de hasta 5 minutos.
  Future<MechanicJob?> rereadJobAfterApproval(String jobId) async {
    final id = jobId.trim();
    if (id.isEmpty) return null;
    if (_cachedJobs != null) {
      try {
        await _jobRefreshes.request(id);
        final cached = _cachedJobById(id);
        if (cached != null) return cached;
      } catch (_) {
        // La lectura directa de abajo dice cómo quedó.
      }
    } else {
      _jobsChangedDuringLoad.note(id);
    }
    return getJobById(id);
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
          .order('order_index', ascending: true);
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

  /// Lo que la bici recuerda, calculado por la base desde sus trabajos.
  Future<BikeMemory> getBikeMemory(String bikeId) async =>
      BikeMemory.fromJson(Map<String, dynamic>.from(
        await _db.rpc('bike_memory_v1', params: {'p_bike_id': bikeId}) as Map,
      ));

  /// Anota en la ficha de la bici lo que puso un trabajo terminado y devuelve, en palabras de
  /// taller, lo que la ficha no tomó. Terminar el trabajo y cambiar sus líneas ya lo hacen en
  /// la base; esto es para cuando el trabajo cambia de bici y para decirlo al guardar.
  Future<List<String>> syncInstalledBikeFacts(String jobId) async {
    try {
      return installedBikeFactProblemMessages(
        await _db.rpc('sync_job_installed_bike_facts_v1',
            params: {'p_job_id': jobId}),
      );
    } catch (error) {
      debugPrint('Lo instalado en $jobId quedó pendiente: $error');
      return const [
        'La ficha de la bici no se revisó contra lo instalado en este '
            'trabajo; se reintenta al guardarlo o volver a cambiar su estado.',
      ];
    }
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

  /// El sistema y el lado que nombra una línea sin sistema guardado. Las notas de un servicio
  /// con asistente son sus respuestas, que describen la bici («Tipo de freno: Disco
  /// hidráulico» llevaba un Enrayado al freno trasero, 2026-09-30): cuentan sólo si el nombre
  /// no dice nada.
  ({String system, BikeMemoryLocation side})? _systemNamedBy(
      MechanicJobItem item) {
    final name = foldSearchText(item.productName);
    final all = foldSearchText('${item.productName} ${item.notes ?? ''}');
    final side = item.location != BikeMemoryLocation.none
        ? item.location
        : _sideWords.entries
                .where((words) => words.value.any(all.contains))
                .firstOrNull
                ?.key ??
            BikeMemoryLocation.none;
    for (final text in [name, all]) {
      for (final MapEntry(key: system, value: words) in _systemWords.entries) {
        if (!words.any(text.contains)) continue;
        if (system == 'drivetrain') {
          return (system: system, side: BikeMemoryLocation.none);
        }
        return switch (side) {
          BikeMemoryLocation.front || BikeMemoryLocation.rear => (
              system: '${side.dbValue}_$system',
              side: side
            ),
          _ => (system: '${system}s', side: side),
        };
      }
    }
    return null;
  }

  static const _systemWords = {
    'drivetrain': [
      'cadena',
      'chain',
      'cassette',
      'pinon',
      'plato',
      'corona',
      'hanger',
      'patilla',
    ],
    'brake': [
      'rotor',
      'disco',
      'pastilla',
      'pad',
      'freno',
      'brake',
      'sangrado',
      'bleed',
    ],
    'wheel': [
      'cubierta',
      'neumatic',
      'tire',
      'tyre',
      'rueda',
      'wheel',
      'centrado',
      'rayo',
      'aro',
      'llanta',
    ],
  };

  static const _sideWords = {
    BikeMemoryLocation.front: ['delanter', 'front'],
    BikeMemoryLocation.rear: ['traser', 'rear'],
    BikeMemoryLocation.left: ['izquierd', 'left'],
    BikeMemoryLocation.right: ['derech', 'right'],
    BikeMemoryLocation.center: ['centro', 'center'],
  };

  // ============================================================
  // BIKE BRAND OPERATIONS
  // ============================================================

  Future<List<Map<String, dynamic>>> _readBikeCatalog(String table,
      {required bool activeOnly, String? brandId}) async {
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    final lease = _cacheScope.capture();
    if (lease == null) throw const AuthorityScopeChangedException();
    final rows = <Map<String, dynamic>>[];
    const page = 500;
    while (true) {
      var query = Supabase.instance.client
          .from(table)
          .select()
          .eq('tenant_id', lease.scope.tenantId);
      if (activeOnly) query = query.eq('is_active', true);
      if (brandId != null && brandId.isNotEmpty) {
        query = query.eq('brand_id', brandId);
      }
      final batch = await query
          .order('id', ascending: true)
          .range(rows.length, rows.length + page - 1);
      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      rows.addAll(batch);
      if (batch.length < page) return rows;
    }
  }

  Future<List<BikeBrand>> getBikeBrands({bool activeOnly = true}) async {
    try {
      final data =
          await _readBikeCatalog('bike_brands', activeOnly: activeOnly);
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
      final data = await _readBikeCatalog('bike_models',
          activeOnly: activeOnly, brandId: brandId);
      return data.map(BikeModel.fromJson).toList()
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

  /// Todas las filas de una lectura, de a mil: la base no entrega más por
  /// pedido y lo que sobra no llega ni avisa. Al 2026-12-30 el taller iba en 736
  /// trabajos y 664 bicis de trabajos, unas 60 más al mes. [read] ordena por
  /// una clave única, para que ninguna fila se repita ni se salte entre páginas.
  static Future<List<Map<String, dynamic>>> _readEveryPage(
    Future<List<Map<String, dynamic>>> Function(int from, int to) read,
  ) async {
    const page = 1000;
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final batch = await read(rows.length, rows.length + page - 1);
      rows.addAll(batch);
      if (batch.length < page) return rows;
    }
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

      final data = await _readEveryPage(
          (from, to) => query.order('id', ascending: true).range(from, to));

      var jobs = data.map(MechanicJob.fromJson).toList();
      if (jobs.any((job) => job.tenantId != expectedTenantId)) {
        throw StateError(
          'Mechanic job query returned data outside the authority tenant',
        );
      }

      jobs = await _hydrateJobOperationalProjections(jobs);

      final search = RowSearch(searchTerm);
      if (search.isNotEmpty) {
        jobs = jobs.where((job) => search.matchesJob(job)).toList();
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
  /// The third one is the open jobs' tramo (métricas del taller): a full load
  /// asks only for the open jobs, never every job (R-04).
  Future<List<MechanicJob>> _hydrateJobOperationalProjections(
    List<MechanicJob> jobs,
  ) async {
    if (jobs.isEmpty) return jobs;
    final hydratedSlices = await Future.wait<List<MechanicJob>>([
      _hydrateJobSubjects(jobs),
      _hydrateServiceWarranties(jobs),
      _hydrateJobTramos(jobs),
    ]);

    return List<MechanicJob>.generate(
      jobs.length,
      (index) => jobs[index].copyWith(
        subjectData: hydratedSlices[0][index].subjectData,
        serviceWarranty: hydratedSlices[1][index].serviceWarranty,
        tramo: hydratedSlices[2][index].tramo,
      ),
      growable: false,
    );
  }

  /// The jobs list asked for every job's warranty in one `in.(…)`: ~560 ids
  /// made a 26 kB URL that the gateway refused with 400 (35 times a day on
  /// the workshop computer), and the list showed no warranty at all
  /// (2026-10-31). Up to this many go by id; a bigger list is a full load and
  /// reads the workshop's, by pages: as pages of ids it was eight reads at
  /// once, every time the ERP opened (2026-12-30, R-331).
  static const int _warrantyJobIdsPerRead = 100;

  /// The rows the API answers at most in one read.
  static const int _warrantyRowsPerRead = 1000;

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
      final rows = <dynamic>[];
      if (jobIds.length <= _warrantyJobIdsPerRead) {
        rows.addAll(
          await Supabase.instance.client
              .from('mechanic_job_service_warranty_view')
              .select(_listWarrantyColumns)
              .inFilter('tenant_id', tenantIds)
              .inFilter('job_id', jobIds),
        );
      } else {
        for (var from = 0;; from += _warrantyRowsPerRead) {
          final page = await Supabase.instance.client
              .from('mechanic_job_service_warranty_view')
              .select(_listWarrantyColumns)
              .inFilter('tenant_id', tenantIds)
              .order('job_id', ascending: true)
              .range(from, from + _warrantyRowsPerRead - 1);
          rows.addAll(page);
          if (page.length < _warrantyRowsPerRead) break;
        }
      }
      final byJobId = <String, MechanicJobServiceWarranty>{
        for (final raw in rows)
          if ((raw as Map<String, dynamic>)['job_id'] != null)
            raw['job_id'].toString(): MechanicJobServiceWarranty.fromJson(raw),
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

  /// Up to this many jobs are asked by id; a bigger list is a full load, and
  /// the tramos come for the tenant's open jobs alone.
  static const int _tramoJobIdsPerRead = 50;

  /// El tramo en curso de cada trabajo abierto (`workshop_job_tramos_v1`,
  /// 20261210081853): lo que dice la celda «Etapa» y la tarjeta del teléfono.
  /// Una carga entera pide sólo los abiertos del taller, sin ids (20 de 671
  /// el 2026-12-10, R-04); un trabajo suelto, el suyo. Un cerrado no tiene
  /// tramo. Sin la lectura, la tabla sigue sin la línea del tramo: nunca la
  /// calcula la app.
  Future<List<MechanicJob>> _hydrateJobTramos(List<MechanicJob> jobs) async {
    final jobIds = jobs
        .map((job) => job.id)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (jobIds.isEmpty) return jobs;

    try {
      final raw = await _db.rpc(
        'workshop_job_tramos_v1',
        params: {
          'p_job_ids': jobIds.length > _tramoJobIdsPerRead ? null : jobIds,
        },
      );
      final rows = raw as List<dynamic>? ?? const [];
      final byJobId = <String, JobTramo>{};
      for (final rawRow in rows) {
        final tramo = JobTramo.fromJson(
          Map<String, dynamic>.from(rawRow as Map),
        );
        if (tramo.jobId.isNotEmpty) byJobId[tramo.jobId] = tramo;
      }

      return jobs
          .map((job) => job.copyWith(tramo: byJobId[job.id]))
          .toList(growable: false);
    } catch (error) {
      if (kDebugMode) {
        print('⚠️ Workshop tramo projection unavailable: $error');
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
    JobStageMoveReason? reason,
    String? undoesTransitionId,
    String? step,
    String? approvalChannel,
    String? seenStatusId,
    Map<String, dynamic>? answers,
    num? seenTotal,
  }) {
    final request = MechanicJobStatusTransitionRequest(
      jobId: jobId,
      statusId: statusId,
      operationKey: operationKey,
      reasonCode: reason?.code.code,
      reasonNote: reason?.note,
      undoesTransitionId: undoesTransitionId,
      step: step,
      approvalChannel: approvalChannel,
      seenStatusId: seenStatusId,
      answers: answers,
      seenTotal: seenTotal,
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
    void Function(List<String> problems)? onBikeFactProblems,
    JobStageMoveReason? reason,
  }) async =>
      (await changeJobStatus(
        jobId,
        statusId,
        operationKey: operationKey,
        targetStatus: targetStatus,
        onBikeFactProblems: onBikeFactProblems,
        reason: reason,
      ))
          .job;

  /// [transitionJobStatus], con lo que hace falta para deshacerlo (B4.2):
  /// el estado de antes y la fila del registro. [reason] es el motivo de
  /// volver atrás, cancelar o reabrir; [undoesTransitionId], el cambio que
  /// éste deshace (la base lo acepta si sigue siendo el último y tiene menos
  /// de diez minutos; si no, `job_status_undo_expired`).
  ///
  /// El botón del siguiente paso manda además [step], el canal del sí que
  /// anota el mismo toque ([approvalChannel]) y el estado que veía la persona
  /// ([seenStatusId]; si otro equipo ya movió el trabajo,
  /// `job_status_moved`).
  Future<JobStatusChange> changeJobStatus(
    String jobId,
    String statusId, {
    required String operationKey,
    JobStatusCustom? targetStatus,
    void Function(List<String> problems)? onBikeFactProblems,
    JobStageMoveReason? reason,
    String? undoesTransitionId,
    String? step,
    String? approvalChannel,
    String? seenStatusId,
    Map<String, dynamic>? answers,
    num? seenTotal,
  }) async {
    final request = MechanicJobStatusTransitionRequest(
      jobId: jobId,
      statusId: statusId,
      operationKey: operationKey,
      reasonCode: reason?.code.code,
      reasonNote: reason?.note,
      undoesTransitionId: undoesTransitionId,
      step: step,
      approvalChannel: approvalChannel,
      seenStatusId: seenStatusId,
      answers: answers,
      seenTotal: seenTotal,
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
          reason: reason,
          undoesTransitionId: request.undoesTransitionId,
          step: request.step,
          approvalChannel: request.approvalChannel,
          seenStatusId: request.seenStatusId,
          answers: request.answers,
          seenTotal: request.seenTotal,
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
        targetStatus:
            authoritativeJob.statusId == targetStatus?.id ? targetStatus : null,
      );

      final canPublishToCache = cacheLease != null &&
          _cacheScope.owns(cacheLease) &&
          authoritativeJob.tenantId == cacheLease.scope.tenantId &&
          _cachedJobs != null;
      if (canPublishToCache) {
        _surgicalUpdateJob(updatedJob);
        if (mounted) notifyListeners();
        if (result.changed) {
          unawaited(_refreshJobTramoAfterTransition(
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
      // Lo instalado lo escribió el servidor en esta misma transición; lo que no
      // entró se le dice a quien cambió el estado.
      final problems =
          installedBikeFactProblemMessages(result.installedBikeFacts);
      if (problems.isNotEmpty) onBikeFactProblems?.call(problems);
      return JobStatusChange(
        job: updatedJob,
        changed: result.changed,
        transitionId: result.transitionId,
        fromStatusId: result.fromStatusId,
        nextSteps: result.nextSteps,
        usedAnswers: answers != null,
      );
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
    void Function(List<String> problems)? onBikeFactProblems,
  }) async {
    final targetStatus = await activeStatusForLegacyStatus(status);
    final statusId = targetStatus.id!;
    return transitionJobStatus(
      jobId,
      statusId,
      operationKey: operationKey,
      targetStatus: targetStatus,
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

  Future<MechanicJobItem> createJobItem(MechanicJobItem item) async {
    try {
      final resolvedItem = _withResolvedTargetMetadata(item);
      final data =
          await _db.insert('mechanic_job_items', resolvedItem.toJson());
      final createdItem = MechanicJobItem.fromJson(data);
      notifyListeners();
      return createdItem;
    } catch (e) {
      if (kDebugMode) print('Error creating job item: $e');
      rethrow;
    }
  }

  Future<MechanicJobItem> updateJobItem(MechanicJobItem item) async {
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
      notifyListeners();
      return updatedItem;
    } catch (e) {
      if (kDebugMode) print('Error updating job item: $e');
      rethrow;
    }
  }

  Future<void> deleteJobItem(String id) async {
    try {
      if (id.isEmpty) throw Exception('ID de ítem inválido');

      await _db.delete('mechanic_job_items', id);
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

    final named = _systemNamedBy(item);
    if (named == null) return item;
    // Qué pieza es un repuesto lo dice su ficha técnica, no su nombre (R-173).
    if (_isPart(item)) return item.copyWith(location: named.side);
    return item.copyWith(
      systemKey: named.system,
      location: named.side,
      interventionType:
          item.itemType == 'service' || item.serviceProductId != null
              ? BikeInterventionType.service
              : BikeInterventionType.adjustment,
      createsLifecycle: false,
    );
  }

  /// Un repuesto del inventario: tiene ficha, y la ficha dice qué pieza es.
  bool _isPart(MechanicJobItem item) =>
      (item.productId ?? '').isNotEmpty &&
      item.itemType != 'service' &&
      item.serviceProductId == null;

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
          .order('order_index', ascending: true);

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
          final data = await _readEveryPage(
            (from, to) => Supabase.instance.client
                .from('mechanic_job_bikes')
                .select('''
                *,
                bike:bikes(*),
                status:job_statuses(*)
              ''')
                .eq('tenant_id', lease.scope.tenantId)
                .order('order_index', ascending: true)
                .order('id', ascending: true)
                .range(from, to),
          );

          final allJobBikes = data.map(MechanicJobBike.fromJson).toList();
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
  Future<MechanicJobBike> addBikeToJob(MechanicJobBike jobBike) async {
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
      if (_cacheScope.owns(lease)) notifyListeners();
      return createdJobBike;
    } catch (e) {
      if (kDebugMode) print('Error adding bike to job: $e');
      rethrow;
    }
  }

  /// Update a job bike entry
  Future<MechanicJobBike> updateJobBike(MechanicJobBike jobBike) async {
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
      if (_cacheScope.owns(lease)) notifyListeners();
      return updatedJobBike;
    } catch (e) {
      if (kDebugMode) print('Error updating job bike: $e');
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
    final receptionsChannel = _receptionsChannel;
    _mechanicJobsChannel = null;
    _jobBikesChannel = null;
    _salesInvoicesChannel = null;
    _receptionsChannel = null;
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
    if (receptionsChannel != null) {
      unawaited(receptionsChannel.unsubscribe());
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
      if (job.isQuotationWorkflow &&
          job.quotationStatus == QuotationStatus.pending) {
        JobQuoteVersionsService.shared.rereadOnNotice(jobId);
      }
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

  /// Refreshes only the job's tramo after the acknowledged row has already
  /// reached the UI: the tramo depends on the status, so the cache dropped the
  /// old one. The generation/status guards prevent a slower read from
  /// overwriting a newer status transition.
  Future<void> _refreshJobTramoAfterTransition(
    MechanicJob authoritativeJob,
    AuthorityCacheLease lease,
  ) async {
    final withoutTramo = authoritativeJob.copyWith(tramo: null);
    final hydrated = (await _hydrateJobTramos([withoutTramo])).first;
    final tramo = hydrated.tramo;
    if (tramo == null || !_cacheScope.owns(lease)) return;

    final current = _cachedJobById(authoritativeJob.id ?? '');
    if (current == null ||
        current.statusId != authoritativeJob.statusId ||
        current.updatedAt != authoritativeJob.updatedAt) {
      return;
    }

    _surgicalUpdateJob(current.copyWith(tramo: tramo));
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

  /// El cliente acepta con el botón o firma por WhatsApp, o firma en el
  /// mesón desde otro equipo: el panel de la etapa deja de decir «Recepción
  /// sin aceptar» en todas las pantallas (2026-12-24).
  Future<void> _setupReceptionsRealtime(AuthorityCacheLease lease) async {
    try {
      if (!_cacheScope.owns(lease)) return;
      final serial = _realtimeSetupSerial;

      final channel = await TenantTableChanges.instance.listen(
        client: Supabase.instance.client,
        tenantId: lease.scope.tenantId,
        table: 'mechanic_job_reception_acceptances',
        event: PostgresChangeEvent.insert,
        readRows: false,
        onChange: (payload) => JobNextStepService.shared
            .rereadOnNotice(payload.newRecord['job_id']?.toString()),
        onReload: JobNextStepService.shared.rereadOpenOnNotice,
      );

      if (serial != _realtimeSetupSerial || !_cacheScope.owns(lease)) {
        await channel.unsubscribe();
        return;
      }
      _receptionsChannel = channel;
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('❌ [BikeshopService] Failed to hear receptions: $e');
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
      // El catálogo es del taller: se filtra aunque RLS ya lo haga.
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null || tenantId.isEmpty) return const [];
      final data = await Supabase.instance.client
          .from('job_subjects')
          .select()
          .eq('tenant_id', tenantId)
          .eq('is_active', true)
          .order('category', ascending: true)
          .order('sort_order', ascending: true)
          .order('name', ascending: true) as List<dynamic>;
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
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null || tenantId.isEmpty) return const [];
      final data = await Supabase.instance.client
          .from('job_subjects')
          .select()
          .eq('tenant_id', tenantId)
          .order('category', ascending: true)
          .order('sort_order', ascending: true)
          .order('name', ascending: true) as List<dynamic>;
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
