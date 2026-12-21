import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// Lo que un trabajo deja en la ficha de sus bicis lo escribe el servidor en
/// una sola operación (2026-12-06, R-02 del plan de raíz).
///
/// Antes la app borraba lo que el trabajo había dejado y lo volvía a escribir
/// fila por fila: unos 51 de los 92 pedidos de un guardado con diagnóstico, y
/// un corte a la mitad dejaba la ficha a medias. Ahora la app arma el plan
/// (lo que dice el trabajo) y `apply_job_bike_memory_v1` lo escribe todo o
/// nada. Antes de cambiarlo se aplicó el plan de 74 trabajos reales en una
/// transacción deshecha: aplicarlo dos veces dio las mismas 846 filas, y cada
/// diferencia con la ficha anterior tenía su causa (ficha atrasada, primer
/// guardado contra re-guardado, orden de las líneas).
const _tenant = 'tenant-1';

Map<String, dynamic> _job({required String status}) => {
      'id': 'job-1',
      'tenant_id': _tenant,
      'customer_id': 'customer-1',
      'job_number': 'PG-00001',
      'job_type': 'service',
      'status': status,
      'arrival_date': '2026-12-05T12:00:00Z',
      'completed_at': '2026-12-05T18:00:00Z',
      'created_at': '2026-12-05T12:00:00Z',
      'updated_at': '2026-12-05T18:00:00Z',
    };

final _jobBike = {
  'id': 'jb-1',
  'tenant_id': _tenant,
  'job_id': 'job-1',
  'bike_id': 'bike-1',
  'order_index': 0,
  'diagnosis': 'Cadena gastada y freno trasero sin fuerza',
  'created_at': '2026-12-05T12:00:00Z',
  'updated_at': '2026-12-05T12:00:00Z',
};

Map<String, dynamic> _item({
  required String id,
  required String name,
  required String type,
  required String createdAt,
  String? jobBikeId = 'jb-1',
  String? productId,
  String? serviceProductId,
  String? locationKey,
}) =>
    {
      'id': id,
      'job_id': 'job-1',
      'tenant_id': _tenant,
      'job_bike_id': jobBikeId,
      'product_name': name,
      'item_type': type,
      'product_id': productId,
      'service_product_id': serviceProductId,
      'location_key': locationKey,
      'quantity': 1,
      'unit_price': 10000,
      'total_price': 10000,
      'created_at': createdAt,
      'updated_at': createdAt,
    };

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient((request) async => http.Response('[]', 200)),
    );
  });

  late BikeshopService service;
  setUp(() {
    service = BikeshopService(
      DatabaseService(),
      tenantService: TenantService.testing(
        currentUserId: () => null,
        profileLookup: (_) async => const <Map<String, dynamic>>[],
      ),
    );
  });
  tearDown(() => service.dispose());

  Map<String, dynamic> plan({required String status}) =>
      service.planBikeMemoryForJob(
        job: MechanicJob.fromJson(_job(status: status)),
        jobBikes: [MechanicJobBike.fromJson(_jobBike)],
        items: [
          // Listed out of order on purpose: the plan follows creation order.
          MechanicJobItem.fromJson(_item(
            id: 'item-brake',
            name: 'Mantención de freno',
            type: 'service',
            serviceProductId: 'svc-1',
            locationKey: 'rear',
            createdAt: '2026-12-05T17:00:00Z',
          )),
          MechanicJobItem.fromJson(_item(
            id: 'item-chain',
            name: 'Cadena KMC X11',
            type: 'product',
            productId: 'prod-1',
            createdAt: '2026-12-05T16:00:00Z',
          )),
          // General: what the customer buys apart never enters a bike's
          // record.
          MechanicJobItem.fromJson(_item(
            id: 'item-general',
            name: 'Botella',
            type: 'product',
            productId: 'prod-2',
            jobBikeId: null,
            createdAt: '2026-12-05T15:00:00Z',
          )),
        ],
      );

  test('una revisión sin síntomas no deja alertas ni desgaste inventado', () {
    final result = service.planBikeMemoryForJob(
      job: MechanicJob.fromJson(_job(status: 'ENTREGADO')),
      jobBikes: [
        MechanicJobBike.fromJson({
          ..._jobBike,
          'diagnosis': null,
          'diagnosis_sheet_data': {
            'front_brake': {
              'symptom_keys': ['none']
            },
            'drivetrain': {
              'chain_wear_band': 'below_50',
              'shifting_condition': 'ok',
            },
          },
        })
      ],
      items: const [],
    );
    final observations =
        ((result['bikes'] as List).single['observations'] as List).cast<Map>();
    expect(
        observations.map((o) => o['observation_key']),
        unorderedEquals([
          'diagnosis_sheet_drivetrain',
          'diagnosis_sheet_front_brake',
        ]));
    expect(observations.map((o) => o['severity']), everyElement(isNull));
    expect(observations.map((o) => o['summary']), contains('Sin síntomas'));
  });

  test('a finished job sends its diagnosis and its lines, in creation order',
      () {
    final result = plan(status: 'ENTREGADO');
    expect(
      DateTime.parse(result['performed_at'] as String)
          .isAtSameMomentAs(DateTime.utc(2026, 12, 5, 18)),
      isTrue,
      reason: 'the lines happened when the job was finished',
    );
    final bikes = result['bikes'] as List;
    expect(bikes, hasLength(1));
    final bike = bikes.single as Map<String, dynamic>;
    expect(bike['job_bike_id'], 'jb-1');
    expect(bike['bike_id'], 'bike-1');

    final observations = (bike['observations'] as List).cast<Map>();
    expect(observations, isNotEmpty);
    expect(
      observations.map((o) => o['source']).toSet(),
      {'job_diagnosis_sync'},
    );
    expect(
      observations.map((o) => o['system_key']).toSet(),
      containsAll(['drivetrain', 'rear_brake']),
    );

    final states = (bike['states'] as List).cast<Map>();
    expect(states, isNotEmpty);
    for (final state in states) {
      expect(state['overall_status'], 'attention');
      expect((state['payload'] as Map)['source'], 'job_diagnosis_sync');
    }

    final items = (bike['items'] as List).cast<Map>();
    expect(
      items.map((i) => i['id']),
      ['item-chain', 'item-brake'],
      reason: 'creation order; General stays out',
    );
    final chain = (items.first['targets'] as List).single as Map;
    expect(chain['system_key'], 'drivetrain');
    expect(chain['component_slot_key'], 'chain');
    expect(chain['intervention_type'], 'replacement');
    expect(chain['creates_lifecycle'], isTrue);
    expect(chain['title'], 'Reemplazo: Cadena KMC X11');
    final brake = (items.last['targets'] as List).single as Map;
    expect(brake['system_key'], 'rear_brake');
    expect(brake['location_key'], 'rear');
    expect(brake['intervention_type'], 'service');
    expect(brake['creates_lifecycle'], isFalse);
    expect(items.last['summary'], 'Cantidad: 1');
  });

  test('a job that is not finished sends no lines', () {
    final bike = (plan(status: 'EN_CURSO')['bikes'] as List).single as Map;
    expect(bike['items'], isEmpty);
    expect(bike['observations'], isNotEmpty);
  });

  test('the sync is one server operation, not row-by-row writes', () {
    final source = File(
      'lib/modules/bikeshop/services/bikeshop_service.dart',
    ).readAsStringSync();
    final sync = source.substring(
      source.indexOf('Future<List<String>> syncBikeMemoryFromJob('),
      source.indexOf('Map<String, dynamic> planBikeMemoryForJob('),
    );
    expect(sync, contains("'apply_job_bike_memory_v1'"));
    expect(sync, isNot(contains('createBikeObservation(')));
    expect(sync, isNot(contains('upsertBikeSystemState(')));
    // Deleting and recomputing what depends on the rest of the bike is the
    // server's, inside the same transaction.
    expect(source, isNot(contains('_clearDerivedBikeMemoryForJob')));
    expect(source, isNot(contains('_refreshDerivedSystemState')));
    expect(source, isNot(contains('_restoreSupersededLifecycles')));

    final migration = File(
      'supabase/migrations/20261206093000_apply_job_bike_memory.sql',
    ).readAsStringSync();
    expect(migration, contains('security invoker'));
    expect(migration, contains('j.tenant_id = public.user_tenant_id()'));
  });
}
