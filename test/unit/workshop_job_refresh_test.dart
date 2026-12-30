import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_quote_versions_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/job_phase_fixtures.dart';

/// Qué vuelve a leer el servicio del taller cuando la base avisa que cambió
/// un trabajo (2026-12-04).
///
/// Un guardado manda varios avisos del mismo trabajo, y cada uno lo releía
/// entero con sus proyecciones: un equipo que sólo miraba leyó el mismo
/// trabajo 42 veces en veinte segundos. Aquí el servicio corre de verdad
/// contra un servidor de mentira que cuenta lo que se le pide.

const _user = 'b0a2d000-0000-4000-8000-0000000000a1';
const _tenant = 'b0a2d000-0000-4000-8000-000000000001';
const _jobA = 'b0a2d000-0000-4000-8000-00000000000a';
const _jobB = 'b0a2d000-0000-4000-8000-00000000000b';
const _jobC = 'b0a2d000-0000-4000-8000-00000000000c';
const _bikeA = 'b0a2d000-0000-4000-8000-0000000000b1';
const _bikeB = 'b0a2d000-0000-4000-8000-0000000000b2';
const _jobBikeA = 'b0a2d000-0000-4000-8000-0000000000e1';
const _jobBikeB = 'b0a2d000-0000-4000-8000-0000000000e2';

Map<String, dynamic> _job(String id, {String number = 'T-1', num total = 0}) =>
    {
      'id': id,
      'tenant_id': _tenant,
      'job_number': number,
      'customer_id': 'b0a2d000-0000-4000-8000-0000000000c1',
      'status': 'PENDIENTE',
      'priority': 'normal',
      'total_cost': total,
      'arrival_date': '2026-12-0${id.codeUnitAt(id.length - 1) - 96}T12:00:00Z',
      'created_at': '2026-12-01T12:00:00Z',
      'updated_at': '2026-12-01T12:00:00Z',
    };

Map<String, dynamic> _bike(String id, {String model = 'Modelo'}) => {
      'id': id,
      'tenant_id': _tenant,
      'customer_id': 'b0a2d000-0000-4000-8000-0000000000c1',
      'brand': 'Marca',
      'model': model,
      'created_at':
          id == _bikeA ? '2026-11-02T12:00:00Z' : '2026-11-01T12:00:00Z',
      'updated_at': '2026-11-02T12:00:00Z',
    };

Map<String, dynamic> _jobBike(
  String id,
  String jobId,
  String bikeId, {
  String model = 'Modelo',
  String? diagnosis,
}) =>
    {
      'id': id,
      'tenant_id': _tenant,
      'job_id': jobId,
      'bike_id': bikeId,
      'order_index': 0,
      'diagnosis': diagnosis,
      'created_at': '2026-12-01T12:00:00Z',
      'updated_at': '2026-12-01T12:00:00Z',
      'bike': _bike(bikeId, model: model),
    };

http.Response _json(Object body, http.Request request, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: const {'content-type': 'application/json'},
      request: request,
    );

/// Lo que responde el servidor de mentira a la lectura de UN trabajo.
typedef _OneJob = FutureOr<http.Response> Function(
    String jobId, http.Request request);

late _OneJob _oneJob;
final List<String> _readsOfOne = [];
final List<String> _otherPaths = [];

/// Lo que responde a la lectura de las bicis de UN trabajo.
late FutureOr<http.Response> Function(String jobId, http.Request request)
    _bikesOfOneJob;

/// Las lecturas de una lista entera: trabajos, bicis y bicis de trabajos.
final List<String> _wholeLists = [];
final List<String> _readsOfJobBikes = [];

/// Lo que responde a la lectura de UNA bici de un trabajo, por su id.
late FutureOr<http.Response> Function(String jobBikeId, http.Request request)
    _oneJobBike;
final List<String> _readsOfOneJobBike = [];

/// Lo que responde cada lista entera; una prueba la puede retener o cambiar.
typedef _WholeList = FutureOr<http.Response> Function(http.Request request);

late _WholeList _allJobs;
late _WholeList _allBikes;
late _WholeList _allJobBikes;

http.Response _allJobsNow(http.Request request) => _json(
      [
        _job(_jobA, number: 'T-A', total: 1000),
        _job(_jobB, number: 'T-B', total: 2000),
        _job(_jobC, number: 'T-C', total: 3000),
      ],
      request,
    );

http.Response _allBikesNow(http.Request request) =>
    _json([_bike(_bikeA), _bike(_bikeB)], request);

http.Response _allJobBikesNow(http.Request request) => _json(
      [
        _jobBike(_jobBikeA, _jobA, _bikeA),
        _jobBike(_jobBikeB, _jobB, _bikeB),
      ],
      request,
    );

/// Lo que sigue en los trabajos pedidos (null: todos los abiertos).
late FutureOr<http.Response> Function(List<String>? ids, http.Request request)
    _nextSteps;
final List<List<String>?> _readsOfNextSteps = [];

/// Los trabajos cuyas versiones del presupuesto se pidieron.
final List<Object?> _readsOfQuotes = [];

Future<http.Response> _server(http.Request request) async {
  final path = request.url.path;
  if (path == '/rest/v1/rpc/mechanic_job_next_steps_v1') {
    final body = request.body.isEmpty ? null : jsonDecode(request.body);
    final ids = (body is Map ? body['p_job_ids'] as List? : null)
        ?.map((id) => '$id')
        .toList();
    _readsOfNextSteps.add(ids);
    return await _nextSteps(ids, request);
  }
  if (path == '/rest/v1/rpc/mechanic_job_quote_versions_v1') {
    _readsOfQuotes.add((jsonDecode(request.body) as Map)['p_job_ids']);
  }
  if (path == '/rest/v1/mechanic_jobs' && request.method == 'GET') {
    final id = request.url.queryParameters['id'];
    if (id == null) {
      _wholeLists.add('mechanic_jobs');
      return await _allJobs(request);
    }
    final jobId = id.replaceFirst('eq.', '');
    _readsOfOne.add(jobId);
    return await _oneJob(jobId, request);
  }
  if (path == '/rest/v1/mechanic_job_bikes' && request.method == 'GET') {
    final idFilter = request.url.queryParameters['id'];
    if (idFilter != null) {
      final jobBikeId = idFilter.replaceFirst('eq.', '');
      _readsOfOneJobBike.add(jobBikeId);
      return await _oneJobBike(jobBikeId, request);
    }
    final jobFilter = request.url.queryParameters['job_id'];
    if (jobFilter == null) {
      _wholeLists.add('mechanic_job_bikes');
      return await _allJobBikes(request);
    }
    final jobId = jobFilter.replaceFirst('eq.', '');
    _readsOfJobBikes.add(jobId);
    return await _bikesOfOneJob(jobId, request);
  }
  if (path == '/rest/v1/bikes' && request.method == 'GET') {
    _wholeLists.add('bikes');
    return await _allBikes(request);
  }
  _otherPaths.add(path);
  // Proyecciones del trabajo, perfil y todo lo demás: sin filas.
  return _json(const <Object>[], request);
}

/// La respuesta de la base con el plan de esos trabajos en [status].
Map<String, dynamic> _plansJson(Iterable<String> ids,
        {String status = 's-1'}) =>
    {
      'mode': 'on',
      'jobs': [
        for (final id in ids)
          waitingJson()..addAll({'job_id': id, 'status_id': status}),
      ],
    };

Future<void> _signIn() async {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final token = '${part({'alg': 'none', 'typ': 'JWT'})}.'
      '${part({'exp': 4102444800, 'sub': _user, 'role': 'authenticated'})}'
      '.firma';
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': token,
    'expires_in': 3600,
    'refresh_token': 'refresco-de-prueba',
    'token_type': 'bearer',
    'user': {
      'id': _user,
      'app_metadata': const <String, dynamic>{},
      'user_metadata': const <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-12-01T00:00:00.000Z',
    },
  }));
}

void main() {
  late BikeshopService service;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'llave-de-prueba',
      httpClient: MockClient(_server),
    );
    await _signIn();
  });

  setUp(() async {
    _readsOfOne.clear();
    _otherPaths.clear();
    _wholeLists.clear();
    _readsOfJobBikes.clear();
    _readsOfOneJobBike.clear();
    _readsOfNextSteps.clear();
    _readsOfQuotes.clear();
    _nextSteps = (ids, request) => _json(_plansJson(ids ?? const []), request);
    _oneJob = (jobId, request) => _json([_job(jobId)], request);
    _bikesOfOneJob = (jobId, request) => _json(const <Object>[], request);
    _oneJobBike = (jobBikeId, request) => _json(const <Object>[], request);
    _allJobs = _allJobsNow;
    _allBikes = _allBikesNow;
    _allJobBikes = _allJobBikesNow;
    service = BikeshopService(
      DatabaseService(),
      tenantService: TenantService.testing(
        currentUserId: () => _user,
        profileLookup: (_) async => [
          {
            'tenant_id': _tenant,
            'role': 'admin',
            'permissions': const <String, dynamic>{},
            'is_active': true,
          },
        ],
      ),
    );
    final jobs = await service.getJobs();
    expect(jobs.map((job) => job.id), containsAll([_jobA, _jobB, _jobC]));
    expect(service.hasJobsCache, isTrue);
  });

  tearDown(() => service.dispose());

  String? numberOf(String jobId) =>
      service.cachedJobs.firstWhere((job) => job.id == jobId).jobNumber;

  test('las bicis de un trabajo llegan en su orden, no al revés', () async {
    // `.order()` ordena de mayor a menor si no se le dice: el trabajo de dos
    // bicis se abría con la segunda primero, y cada guardado las daba vuelta
    // y cambiaba la bici de la cabecera (2026-12-30).
    String? asked;
    _bikesOfOneJob = (jobId, request) {
      asked = request.url.queryParameters['order'];
      return _json([_jobBike(_jobBikeA, _jobA, _bikeA)], request);
    };
    await service.getJobBikes(_jobA, forceRefresh: true);
    expect(asked, startsWith('order_index.asc'));

    _allJobBikes = (request) {
      asked = request.url.queryParameters['order'];
      return _allJobBikesNow(request);
    };
    await service.getAllJobBikes(forceRefresh: true);
    expect(asked, startsWith('order_index.asc'));
    expect(asked, contains(',id.asc'), reason: 'sin empates entre páginas');
  });

  test('las listas del taller siguen después de las mil filas', () async {
    // La base no entrega más de mil por pedido y no avisa de las que faltan.
    http.Response page(
      http.Request request,
      Map<String, dynamic> Function(int index) row,
    ) {
      final query = request.url.queryParameters;
      final from = int.parse(query['offset'] ?? '0');
      final limit = int.parse(query['limit'] ?? '1000').clamp(0, 1000);
      return _json([
        for (var i = from; i < 1003 && i < from + limit; i++) row(i),
      ], request);
    }

    String id(int index) =>
        'b0a2d000-0000-4000-9000-${index.toString().padLeft(12, '0')}';
    _allJobBikes =
        (request) => page(request, (i) => _jobBike(id(i), id(i), _bikeA));
    _allJobs = (request) =>
        page(request, (i) => _job(_jobA, number: 'T-$i')..['id'] = id(i));

    final bikes = await service.getAllJobBikes(forceRefresh: true);
    expect(bikes, hasLength(1003));
    final jobs = await service.getJobs(forceRefresh: true);
    expect(jobs.map((job) => job.id).toSet(), hasLength(1003));
  });

  test('seis avisos del mismo trabajo son dos lecturas, no seis', () async {
    final gates = <Completer<void>>[];
    var version = 0;
    _oneJob = (jobId, request) async {
      final gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      version += 1;
      return _json([_job(jobId, number: 'T-A v$version')], request);
    };

    final notices = [
      for (var i = 0; i < 6; i++) service.refreshJobAsANoticeWould(_jobA),
    ];
    await pumpEventQueue();
    expect(_readsOfOne, [_jobA], reason: 'la primera sale al tiro');

    gates[0].complete();
    await pumpEventQueue();
    expect(_readsOfOne, [_jobA, _jobA],
        reason: 'los otros cinco avisos son una lectura más');

    gates[1].complete();
    await Future.wait(notices);

    expect(_readsOfOne, hasLength(2));
    expect(numberOf(_jobA), 'T-A v2', reason: 'queda lo último que se leyó');
    expect(numberOf(_jobB), 'T-B');
    expect(numberOf(_jobC), 'T-C');
  });

  test('el aviso de otro trabajo no espera al primero', () async {
    final gateA = Completer<void>();
    _oneJob = (jobId, request) async {
      if (jobId == _jobA) await gateA.future;
      return _json([_job(jobId, number: 'nuevo $jobId')], request);
    };

    final first = service.refreshJobAsANoticeWould(_jobA);
    await service.refreshJobAsANoticeWould(_jobB);

    expect(numberOf(_jobB), 'nuevo $_jobB');
    expect(numberOf(_jobA), 'T-A', reason: 'el primero sigue en camino');

    gateA.complete();
    await first;
    expect(numberOf(_jobA), 'nuevo $_jobA');
  });

  test('un trabajo que ya no se encuentra sale de la lista', () async {
    // Archivar es un cambio de la fila: llega el aviso, la lectura ya no la
    // devuelve, y antes el trabajo archivado seguía a la vista.
    var notified = 0;
    service.addListener(() => notified++);
    _oneJob = (jobId, request) => _json(const <Object>[], request);

    await service.refreshJobAsANoticeWould(_jobB);

    expect(service.cachedJobs.map((job) => job.id), [_jobC, _jobA]);
    expect(notified, 1, reason: 'quien muestra la lista se entera');
    expect(service.hasJobsCache, isTrue, reason: 'los demás no se releen');
  });

  test('si no se puede leer, la lista queda como estaba', () async {
    // 400 y no 503: el cliente de PostgREST reintenta solo un 503 durante
    // varios segundos, y aquí interesa qué pasa cuando la lectura falla.
    _oneJob = (jobId, request) => _json(
          {'message': 'no se pudo leer', 'code': 'PGRST000'},
          request,
          status: 400,
        );

    await service.refreshJobAsANoticeWould(_jobA);

    expect(service.cachedJobs.map((job) => job.id), [_jobC, _jobB, _jobA]);
    expect(numberOf(_jobA), 'T-A');
  });

  group('lo que sigue en el trabajo que cambió', () {
    // 2026-12-24: el aviso releía sólo la fila. Con el estado nuevo y el plan
    // viejo, la fila perdía «Sigue» hasta la próxima carga entera.
    final plans = JobNextStepService.shared;
    void watching() {}

    setUp(() {
      plans.debugApply(
          JobNextStepsRead.fromMap(_plansJson([_jobA, _jobB, _jobC]))!);
      plans.addListener(watching);
    });
    tearDown(() {
      plans
        ..removeListener(watching)
        ..clear();
    });

    test('el aviso trae también su plan, y sólo el suyo', () async {
      _nextSteps =
          (ids, request) => _json(_plansJson(ids!, status: 's-2'), request);

      await service.refreshJobAsANoticeWould(_jobA);
      await pumpEventQueue();

      expect(_readsOfNextSteps, [
        [_jobA]
      ]);
      expect(plans.planFor(_jobA)!.statusId, 's-2');
      expect(plans.planFor(_jobB)!.statusId, 's-1');
    });

    test('una ráfaga del mismo trabajo son dos lecturas', () async {
      final gates = <Completer<void>>[];
      _nextSteps = (ids, request) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        return _json(_plansJson(ids!, status: 's-${gates.length}'), request);
      };
      for (var i = 0; i < 6; i++) {
        plans.rereadOnNotice(_jobA);
      }
      await pumpEventQueue();
      expect(gates, hasLength(1));
      gates[0].complete();
      await pumpEventQueue();
      expect(gates, hasLength(2));
      gates[1].complete();
      await pumpEventQueue();
      expect(_readsOfNextSteps, hasLength(2));
      expect(plans.planFor(_jobA)!.statusId, 's-2');
    });

    test('un trabajo que ya no tiene plan lo pierde', () async {
      _nextSteps = (ids, request) => _json(_plansJson(const []), request);
      plans.rereadOnNotice(_jobA);
      await pumpEventQueue();
      expect(plans.planFor(_jobA), isNull);
      expect(plans.planFor(_jobB), isNotNull);
    });

    test('la carga de todos que partió antes no pisa lo que se leyó después',
        () async {
      final all = Completer<void>();
      _nextSteps = (ids, request) async {
        if (ids == null) {
          await all.future;
          return _json(_plansJson([_jobA, _jobB]), request);
        }
        return _json(_plansJson(ids, status: 's-2'), request);
      };
      final whole = plans.loadOpen();
      plans.rereadOnNotice(_jobA);
      await pumpEventQueue();
      expect(plans.planFor(_jobA)!.statusId, 's-2');

      all.complete();
      await whole;
      expect(plans.planFor(_jobA)!.statusId, 's-2', reason: 'es la más nueva');
      expect(plans.planFor(_jobB)!.statusId, 's-1');
      expect(plans.planFor(_jobC), isNull, reason: 'ya no está abierto');
    });

    test('uno cerrado que se pidió aparte no se pierde con los abiertos',
        () async {
      final one = Completer<void>();
      _nextSteps = (ids, request) async {
        if (ids == null) return _json(_plansJson([_jobA]), request);
        await one.future;
        return _json(_plansJson(ids, status: 's-fin'), request);
      };
      final closed = plans.loadJobs([_jobB]);
      await plans.loadOpen();
      expect(plans.planFor(_jobB), isNull);
      one.complete();
      await closed;
      expect(plans.planFor(_jobB)!.statusId, 's-fin');
      expect(plans.planFor(_jobA)!.statusId, 's-1');
    });

    test('lo que se pidió antes de borrar no vuelve', () async {
      final late = Completer<void>();
      _nextSteps = (ids, request) async {
        await late.future;
        return _json(_plansJson([_jobA]), request);
      };
      final whole = plans.loadOpen();
      plans.clear();
      late.complete();
      await whole;
      expect(plans.enabled, isFalse);
      expect(plans.planFor(_jobA), isNull);
    });

    test('su presupuesto se relee sólo si espera el sí', () async {
      final quotes = JobQuoteVersionsService.shared;
      quotes.addListener(watching);
      addTearDown(() => quotes.removeListener(watching));
      await service.refreshJobAsANoticeWould(_jobA);
      await pumpEventQueue();
      expect(_readsOfQuotes, isEmpty, reason: 'no es un presupuesto');

      _oneJob = (jobId, request) => _json([
            _job(jobId)
              ..addAll({
                'workflow_kind': 'quotation',
                'quotation_status': 'pending',
              }),
          ], request);
      await service.refreshJobAsANoticeWould(_jobA);
      await pumpEventQueue();
      expect(_readsOfQuotes, [
        [_jobA]
      ]);
    });

    test('sin nadie mirando, o en sombra, no se lee', () async {
      plans.removeListener(watching);
      plans.rereadOnNotice(_jobA);
      plans.rereadOpenOnNotice();
      plans.addListener(watching);
      plans.debugApply(JobNextStepsRead.fromMap({
        ..._plansJson([_jobA]),
        'mode': 'shadow',
      })!);
      plans.rereadOnNotice(_jobA);
      plans.rereadOpenOnNotice();
      await pumpEventQueue();
      expect(_readsOfNextSteps, isEmpty);
    });
  });

  group('después de guardar las líneas de un trabajo', () {
    // 2026-12-04: aquí se botaban las tres listas —664 trabajos, 575 bicis y
    // 614 bicis de trabajos, 2,3 MB— para enterarse de lo que le pasó a uno,
    // y la tabla las bajaba de nuevo en cada guardado.
    setUp(() async {
      await service.getAllJobBikes();
      await service.getBikes();
      expect(service.hasJobBikesCache, isTrue);
      expect(service.hasBikesCache, isTrue);
      _wholeLists.clear();
    });

    test('se relee ese trabajo y sus bicis, no las tres listas', () async {
      _oneJob = (jobId, request) =>
          _json([_job(jobId, number: 'T-A guardado', total: 9990)], request);
      _bikesOfOneJob = (jobId, request) => _json(
            [
              _jobBike(
                _jobBikeA,
                jobId,
                _bikeA,
                model: 'Modelo con ficha nueva',
                diagnosis: 'Frenos largos',
              ),
            ],
            request,
          );
      var notified = 0;
      service.addListener(() => notified++);

      await service.refreshAfterJobLineWrite(_jobA);

      expect(_wholeLists, isEmpty,
          reason: 'ninguna lista entera se vuelve a bajar');
      expect(_readsOfOne, [_jobA]);
      expect(_readsOfJobBikes, [_jobA]);

      expect(service.hasJobsCache, isTrue);
      expect(service.hasJobBikesCache, isTrue);
      expect(service.hasBikesCache, isTrue);
      expect(numberOf(_jobA), 'T-A guardado');
      expect(numberOf(_jobB), 'T-B', reason: 'los otros quedan como estaban');
      expect(
        service.cachedAllJobBikes[_jobA]!.single.diagnosis,
        'Frenos largos',
      );
      expect(service.cachedAllJobBikes[_jobB], hasLength(1));
      expect(
        service.cachedBikes.firstWhere((bike) => bike.id == _bikeA).model,
        'Modelo con ficha nueva',
        reason: 'la ficha que el guardado escribió queda a la vista',
      );
      expect(
        service.cachedBikes.map((bike) => bike.id),
        [_bikeA, _bikeB],
        reason: 'la lista de bicis conserva su orden',
      );
      expect(notified, greaterThan(0));
    });

    test('un trabajo que quedó sin bicis pierde las que tenía', () async {
      await service.refreshAfterJobLineWrite(_jobA);

      expect(service.cachedAllJobBikes.containsKey(_jobA), isFalse);
      expect(service.cachedAllJobBikes[_jobB], hasLength(1));
      expect(service.hasBikesCache, isTrue);
    });

    test('si el trabajo no se puede releer, se bota la lista de trabajos',
        () async {
      _oneJob = (jobId, request) => _json(
            {'message': 'no se pudo leer', 'code': 'PGRST000'},
            request,
            status: 400,
          );

      await service.refreshAfterJobLineWrite(_jobA);

      expect(service.hasJobsCache, isFalse,
          reason: 'no queda como verdad una lista que no se confirmó');
      expect(service.hasJobBikesCache, isTrue);
      expect(service.hasBikesCache, isTrue);
    });

    test('si sus bicis no se pueden releer, se botan las listas de bicis',
        () async {
      _bikesOfOneJob = (jobId, request) => _json(
            {'message': 'no se pudo leer', 'code': 'PGRST000'},
            request,
            status: 400,
          );

      await service.refreshAfterJobLineWrite(_jobA);

      expect(service.hasJobsCache, isTrue);
      expect(service.hasJobBikesCache, isFalse);
      expect(service.hasBikesCache, isFalse);
    });

    test('sin saber de qué trabajo fue, se botan las tres', () async {
      await service.refreshAfterJobLineWrite(null);

      expect(service.hasJobsCache, isFalse);
      expect(service.hasJobBikesCache, isFalse);
      expect(service.hasBikesCache, isFalse);
      expect(_readsOfOne, isEmpty);
    });

    test('una carga completa que venía en camino no pisa lo guardado',
        () async {
      // Las tres cargas leyeron antes del guardado y responden después.
      final gate = Completer<void>();
      _allJobs = (request) async {
        await gate.future;
        return _allJobsNow(request);
      };
      _allBikes = (request) async {
        await gate.future;
        return _allBikesNow(request);
      };
      _allJobBikes = (request) async {
        await gate.future;
        return _allJobBikesNow(request);
      };
      final stale = isA<AuthorityScopeChangedException>();
      final jobs = expectLater(
        service.getJobs(forceRefresh: true),
        throwsA(stale),
      );
      final bikes = expectLater(
        service.getBikes(forceRefresh: true),
        throwsA(stale),
      );
      final jobBikes = expectLater(
        service.getAllJobBikes(forceRefresh: true),
        throwsA(stale),
      );
      await pumpEventQueue();
      expect(
        _wholeLists,
        unorderedEquals(['mechanic_jobs', 'bikes', 'mechanic_job_bikes']),
        reason: 'las tres venían en camino',
      );

      _oneJob = (jobId, request) =>
          _json([_job(jobId, number: 'T-A guardado')], request);
      _bikesOfOneJob = (jobId, request) => _json(
            [
              _jobBike(
                _jobBikeA,
                jobId,
                _bikeA,
                model: 'Modelo con ficha nueva',
                diagnosis: 'Frenos largos',
              ),
            ],
            request,
          );
      await service.refreshAfterJobLineWrite(_jobA);

      gate.complete();
      await Future.wait([jobs, bikes, jobBikes]);
      await pumpEventQueue();

      expect(numberOf(_jobA), 'T-A guardado',
          reason: 'la carga vieja no publica encima');
      expect(
        service.cachedAllJobBikes[_jobA]!.single.diagnosis,
        'Frenos largos',
      );
      expect(
        service.cachedBikes.firstWhere((bike) => bike.id == _bikeA).model,
        'Modelo con ficha nueva',
      );
    });

    test('los avisos del mismo guardado se juntan con su lectura', () async {
      final gate = Completer<void>();
      _oneJob = (jobId, request) async {
        await gate.future;
        return _json([_job(jobId, number: 'T-A guardado')], request);
      };

      final save = service.refreshAfterJobLineWrite(_jobA);
      await pumpEventQueue();
      final notices = [
        for (var i = 0; i < 6; i++) service.refreshJobAsANoticeWould(_jobA),
      ];
      gate.complete();
      await Future.wait([save, ...notices]);

      expect(_readsOfOne, hasLength(2),
          reason: 'la del guardado y una más por los seis avisos');
      expect(_wholeLists, isEmpty);
    });
  });

  group('una carga completa que venía en camino', () {
    // La carga lee todo en un instante y publica uno o dos segundos después.
    // La fila que un aviso releyó en ese rato es más nueva que la que trae
    // la carga, y antes quedaba pisada hasta su próximo aviso.
    test('lo que avisó la base mientras tanto se pide de nuevo al publicar',
        () async {
      final gate = Completer<void>();
      _allJobs = (request) async {
        await gate.future;
        return _allJobsNow(request); // T-A, como era antes del cambio
      };
      _wholeLists.clear();
      final reload = service.getJobs(forceRefresh: true);
      await pumpEventQueue();
      expect(_wholeLists, ['mechanic_jobs']);

      _oneJob = (jobId, request) =>
          _json([_job(jobId, number: 'T-A nuevo')], request);
      await service.refreshJobAsANoticeWould(_jobA);
      expect(numberOf(_jobA), 'T-A nuevo');
      expect(_readsOfOne, [_jobA]);

      gate.complete();
      await reload;
      await pumpEventQueue();

      expect(_readsOfOne, [_jobA, _jobA],
          reason: 'sólo el trabajo que cambió se lee otra vez');
      expect(numberOf(_jobA), 'T-A nuevo',
          reason: 'la carga no deja la fila vieja a la vista');
      expect(numberOf(_jobB), 'T-B');
    });

    test('un trabajo que salió mientras tanto no vuelve con la carga',
        () async {
      final gate = Completer<void>();
      _allJobs = (request) async {
        await gate.future;
        return _allJobsNow(request); // todavía trae el trabajo B
      };
      final reload = service.getJobs(forceRefresh: true);
      await pumpEventQueue();

      _oneJob = (jobId, request) => _json(const <Object>[], request);
      await service.refreshJobAsANoticeWould(_jobB);
      expect(service.cachedJobs.map((job) => job.id), [_jobC, _jobA]);

      gate.complete();
      await reload;
      await pumpEventQueue();

      expect(service.cachedJobs.map((job) => job.id), [_jobC, _jobA]);
    });

    test('un aviso anterior a la carga no se lee otra vez', () async {
      _oneJob = (jobId, request) =>
          _json([_job(jobId, number: 'T-A nuevo')], request);
      await service.refreshJobAsANoticeWould(_jobA);
      expect(_readsOfOne, [_jobA]);

      await service.getJobs(forceRefresh: true);
      await pumpEventQueue();

      expect(_readsOfOne, [_jobA],
          reason: 'la carga empezó después: ya trae lo nuevo');
    });

    test('lo mismo con las bicis de los trabajos', () async {
      await service.getAllJobBikes();
      _wholeLists.clear();
      final gate = Completer<void>();
      _allJobBikes = (request) async {
        await gate.future;
        return _allJobBikesNow(request); // sin diagnóstico, como era antes
      };
      final reload = service.getAllJobBikes(forceRefresh: true);
      await pumpEventQueue();
      expect(_wholeLists, ['mechanic_job_bikes']);

      _oneJobBike = (jobBikeId, request) => _json(
            [_jobBike(jobBikeId, _jobA, _bikeA, diagnosis: 'Frenos largos')],
            request,
          );
      await service.refreshJobBikeAsANoticeWould(_jobBikeA);
      expect(
        service.cachedAllJobBikes[_jobA]!.single.diagnosis,
        'Frenos largos',
      );
      expect(_readsOfOneJobBike, [_jobBikeA]);

      gate.complete();
      await reload;
      await pumpEventQueue();

      expect(_readsOfOneJobBike, [_jobBikeA, _jobBikeA]);
      expect(
        service.cachedAllJobBikes[_jobA]!.single.diagnosis,
        'Frenos largos',
      );
      expect(service.cachedAllJobBikes[_jobB], hasLength(1));
    });

    test('una bici de un trabajo que ya no existe sale de la lista', () async {
      await service.getAllJobBikes();
      expect(service.cachedAllJobBikes[_jobB], hasLength(1));

      // El aviso llega, la lectura ya no la devuelve.
      await service.refreshJobBikeAsANoticeWould(_jobBikeB);

      expect(service.cachedAllJobBikes.containsKey(_jobB), isFalse);
      expect(service.cachedAllJobBikes[_jobA], hasLength(1));
    });
  });
}
