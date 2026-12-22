import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bike_memory.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_save.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_systems.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// Lo que la bici recuerda lo calcula la base desde sus trabajos
/// (`supabase/tests/the_bike_remembers_its_parts.sql`); aquí, que la app lo lea bien y que
/// guardar un trabajo ya no escriba nada de eso (R-173, 2026-12-22).
const _tenant = 'tenant-1';

Map<String, dynamic> _item({
  required String id,
  required String name,
  required String type,
  required String createdAt,
  String? productId,
  String? serviceProductId,
}) =>
    {
      'id': id,
      'job_id': 'job-1',
      'tenant_id': _tenant,
      'job_bike_id': 'jb-1',
      'product_name': name,
      'item_type': type,
      'product_id': productId,
      'service_product_id': serviceProductId,
      'quantity': 1,
      'unit_price': 10000,
      'total_price': 10000,
      'created_at': createdAt,
      'updated_at': createdAt,
    };

void main() {
  final asked = <http.Request>[];
  Object answer = const [];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient((request) async {
        asked.add(request);
        return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
            request: request);
      }),
    );
  });

  late BikeshopService service;
  setUp(() {
    asked.clear();
    service = BikeshopService(
      DatabaseService(),
      tenantService: TenantService.testing(
        currentUserId: () => null,
        profileLookup: (_) async => const <Map<String, dynamic>>[],
      ),
    );
  });
  tearDown(() => service.dispose());

  test('lee lo que tiene puesto, cómo está, lo medido y lo visto', () async {
    answer = {
      'parts': [
        {
          'name': 'Cámara 29 ',
          'quantity': 2,
          'system': 'wheels',
          'slot': 'tube',
          'since': '2026-03-10T15:00:00+00:00',
          'job_number': 'PG-00001',
        },
        {
          'name': 'Cadena KMC X11',
          'quantity': 1,
          'system': 'drivetrain',
          'slot': 'chain',
          'since': '2026-02-10T15:00:00+00:00',
          'job_number': null,
        },
      ],
      'systems': [
        {
          'system': 'front_brake',
          'status': 'critical',
          'note': 'Pastillas: cambio urgente, 80 %',
          'seen_at': '2026-04-01T15:00:00+00:00',
          'job_number': 'PG-00002',
        },
        {
          'system': 'drivetrain',
          'status': 'ok',
          'note': null,
          'seen_at': '2026-04-01T15:00:00+00:00',
          'job_number': 'PG-00002',
        },
      ],
      'measures': [
        for (final (at, value) in [('2026-01-05', 25), ('2026-04-01', 90.5)])
          {
            'key': 'chain_wear_percent',
            'system': 'drivetrain',
            'value': value,
            'at': '${at}T15:00:00+00:00',
            'job_number': 'PG-00002',
          },
        {
          'key': 'rotor_thickness_mm',
          'system': 'front_brake',
          'value': 1.65,
          'at': '2026-04-01T15:00:00+00:00',
          'job_number': 'PG-00002',
        },
      ],
      'looks': [
        {
          'kind': 'sheet',
          'systems': ['cockpit'],
          'said': 'Dirección: con juego',
          'note': 'Golpea al frenar',
          'at': '2026-05-01T15:00:00+00:00',
          'job_number': 'PG-00003',
        },
        {
          'kind': 'asked',
          'systems': [
            'drivetrain',
            'general',
            'algo que esta versión no conoce'
          ],
          'said': 'Cambio de cadena',
          'note': null,
          'at': '2026-06-01T15:00:00+00:00',
          'job_number': 'PG-00004',
        },
      ],
    };
    final memory = await service.getBikeMemory('bike-1');

    expect(asked.single.url.path, endsWith('/rpc/bike_memory_v1'));
    expect(jsonDecode(asked.single.body), {'p_bike_id': 'bike-1'});
    expect(memory.parts.map((part) => part.label),
        ['Cámara 29 × 2', 'Cadena KMC X11']);
    expect(memory.parts.first.system, JobLineSystem.wheels);
    expect(memory.states.map((state) => (state.system, state.level.label)), [
      (JobLineSystem.frontBrake, 'Crítico'),
      (JobLineSystem.drivetrain, 'Sin problemas'),
    ]);
    final [chain, rotor] = memory.measures;
    expect(
        chain.points.map((point) => chain.text(point.value)), ['0,25', '0,91'],
        reason: 'como en el medidor');
    expect(rotor.text(rotor.points.single.value), '1,65 mm');
    expect(memory.looks.first.note, 'Golpea al frenar');
    expect(memory.looks.last.systems,
        {JobLineSystem.drivetrain, JobLineSystem.general});

    // Un sistema se busca por lo que se le vio o se le puso; pedir algo no es mirarlo.
    expect(memory.lastSeen, {
      JobLineSystem.wheels: DateTime.utc(2026, 3, 10, 15),
      JobLineSystem.drivetrain: DateTime.utc(2026, 4, 1, 15),
      JobLineSystem.frontBrake: DateTime.utc(2026, 4, 1, 15),
      JobLineSystem.cockpit: DateTime.utc(2026, 5, 1, 15),
    });
  });

  test('una bici sin trabajos no recuerda nada', () {
    expect(BikeMemory.fromJson(const {}).isEmpty, isTrue);
  });

  test('lo que la ficha no tomó se dice en palabras de taller', () async {
    answer = {
      'job_id': 'job-1',
      'finished': true,
      'applied': [],
      'problems': []
    };
    expect(await service.syncInstalledBikeFacts('job-1'), isEmpty);
    expect(asked.single.url.path,
        endsWith('/rpc/sync_job_installed_bike_facts_v1'));
  });

  test('un repuesto guarda el lado que nombra, no una pieza adivinada', () {
    // «Pastilla Freno Disco» quedaba como rotor, y un mando como «Frenos»
    // (R-173).
    final params = service.buildJobLineSaveParams(
      jobId: 'job-1',
      seenLines: const [],
      lines: [
        for (final item in [
          _item(
            id: 'item-pads',
            name: 'Pastilla Freno Disco Trasero',
            type: 'product',
            productId: 'prod-3',
            createdAt: '2026-12-05T16:00:00Z',
          ),
          _item(
            id: 'item-bleed',
            name: 'Sangrado de freno trasero',
            type: 'service',
            serviceProductId: 'svc-3',
            createdAt: '2026-12-05T16:01:00Z',
          ),
        ])
          JobLineToSave(
            clientKey: item['id'] as String,
            item: MechanicJobItem.fromJson(item),
            persisted: false,
          ),
      ],
      bikeFacts: const {},
    );
    final [pads, bleed] = (params['p_lines'] as List).cast<Map>();
    expect(pads['location_key'], 'rear');
    expect(pads['system_key'], isNull);
    expect(pads['component_slot_key'], isNull);
    expect(pads['creates_lifecycle'], isNot(isTrue));
    expect(bleed['system_key'], 'rear_brake');
    expect(bleed['location_key'], 'rear');
  });
}
