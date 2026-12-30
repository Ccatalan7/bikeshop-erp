import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/ai_assistant/services/ai_supplier_store_browser_tool.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/supplier_store_daily_reads.dart';
import 'package:vinabike_erp/shared/services/app_activity.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reader.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// Lo que falta comprar se lee en la tienda de su proveedor una vez al día,
/// desde el computador del taller y sin que nadie lo note (R-301). Qué se lee
/// y cuándo lo decide la base; aquí se prueba que este computador obedezca.

const _tenant = '11111111-1111-4111-8111-111111111111';
const _supplier = '33333333-3333-4333-8333-333333333331';
const _read = '55555555-5555-4555-8555-555555555551';
const _origin = 'https://tienda.proveedor.cl';

Map<String, Object?> _asked({String tenant = _tenant, String? website}) =>
    <String, Object?>{
      'authorityTenantId': tenant,
      'wait': null,
      'read': <String, Object?>{
        'readId': _read,
        'supplierId': _supplier,
        'supplierName': 'Proveedor',
        'website': website ?? '$_origin/',
        'browserMethod': 'page_cards',
        'code': ' ABC-12 ',
        'productName': 'Cadena 9v',
      },
    };

Map<String, Object?> _wait(int seconds) => <String, Object?>{
      'authorityTenantId': _tenant,
      'read': null,
      'wait': seconds,
    };

SupplierStoreBrowserReading _price(double price) =>
    SupplierStoreBrowserReading.read(
      method: SupplierStoreBrowserMethod.pageCards,
      offers: <SupplierStoreBrowserOffer>[
        SupplierStoreBrowserOffer(name: 'Cadena', sku: 'ABC-12', price: price),
      ],
    );

void main() {
  late List<String> log;
  late Duration idle;
  late List<Object?> answers;
  late SupplierStoreBrowserReading? result;

  setUp(() {
    log = <String>[];
    idle = const Duration(hours: 1);
    answers = <Object?>[_asked()];
    result = _price(2500);
  });

  SupplierStoreDailyReads reads() => SupplierStoreDailyReads(
        tenantId: _tenant,
        device: () async => 'computador-del-taller',
        idleFor: () => idle,
        next: ({required device, required idleSeconds}) async {
          log.add('pregunta $device $idleSeconds');
          final answer = answers.isEmpty ? _wait(21600) : answers.removeAt(0);
          if (answer is Exception) throw answer;
          return answer;
        },
        read: (target, code, {required name, required stillQuiet}) async {
          log.add('lee ${target.origin} $code «$name» '
              'clave ${target.signInMayBeTried}');
          return (reading: result, origin: target.origin);
        },
        done: ({required readId, required reading, required origin}) async {
          log.add('anota ${reading?.status.wireName ?? 'left'} '
              '${reading?.offers.firstOrNull?.price}');
          return <String, Object?>{'authorityTenantId': _tenant, 'wait': 100};
        },
      );

  test('pregunta, lee sin clave, anota y sigue cuando la base dice', () {
    fakeAsync((async) {
      final daily = reads()..start();
      async.elapse(const Duration(minutes: 4));
      expect(log, isEmpty);
      async.elapse(const Duration(minutes: 1));
      expect(log, <String>[
        'pregunta computador-del-taller 3600',
        'lee $_origin ABC-12 «Cadena 9v» clave false',
        'anota ok 2500.0',
      ]);
      async.elapse(const Duration(seconds: 99));
      expect(log.length, 3);
      async.elapse(const Duration(seconds: 1));
      expect(log.last, startsWith('pregunta'));
      // Nada que leer: calla las horas que le dijeron.
      async.elapse(const Duration(hours: 5, minutes: 59));
      expect(log.length, 4);
      async.elapse(const Duration(minutes: 1));
      expect(log.length, 5);
      daily.close();
      async.elapse(const Duration(days: 1));
      expect(log.length, 5);
    });
  });

  test('con alguien trabajando no pregunta nada', () {
    fakeAsync((async) {
      idle = const Duration(seconds: 20);
      final daily = reads()..start();
      async.elapse(const Duration(minutes: 5));
      expect(log, isEmpty);
      idle = const Duration(minutes: 2);
      async.elapse(const Duration(seconds: 105));
      expect(log.first, startsWith('pregunta'));
      daily.close();
    });
  });

  test('si alguien vuelve a medio leer, se suelta y se dice', () {
    fakeAsync((async) {
      result = null;
      final daily = reads()..start();
      async.elapse(const Duration(minutes: 5));
      expect(log.last, 'anota left null');
      daily.close();
    });
  });

  test('un corte espera media hora; sin permiso o sin esa función, no insiste',
      () {
    fakeAsync((async) {
      answers = <Object?>[Exception('sin red'), _asked()];
      final daily = reads()..start();
      async.elapse(const Duration(minutes: 34));
      expect(log.length, 1);
      async.elapse(const Duration(minutes: 1));
      expect(log.last, startsWith('anota'));
      daily.close();
    });
    for (final code in <String>['42501', 'PGRST202']) {
      fakeAsync((async) {
        log.clear();
        answers = <Object?>[PostgrestException(message: 'no', code: code)];
        reads().start();
        async.elapse(const Duration(days: 2));
        expect(log.length, 1);
      });
    }
  });

  test('lo de otro taller o sin un sitio no se lee', () {
    for (final answer in <Object?>[
      _asked(tenant: '22222222-2222-4222-8222-222222222222'),
      _asked(website: 'http://192.168.0.10/'),
      null,
      'x',
    ]) {
      fakeAsync((async) {
        log.clear();
        answers = <Object?>[answer];
        final daily = reads()..start();
        async.elapse(const Duration(minutes: 6));
        expect(log.length, 1, reason: '$answer');
        daily.close();
      });
    }
  });

  test('navegar en una pestaña del ERP también es estar usándolo', () {
    var now = DateTime(2026, 12, 30, 3);
    final activity = AppActivity(now: () => now);
    now = now.add(const Duration(hours: 1));
    expect(activity.quietFor, const Duration(hours: 1));
    activity.noteBrowsing();
    now = now.add(const Duration(minutes: 1));
    expect(activity.quietFor, const Duration(minutes: 1));
    // No es un toque: lo que espera a que una persona vuelva sigue esperando.
    expect(activity.idleFor, const Duration(hours: 1, minutes: 1));
    expect(activity.touched, isFalse);
    activity.noteInput(pressed: true);
    expect(activity.quietFor, Duration.zero);
  });

  group('la herramienta que lee', () {
    SupplierStoreBrowserClientTool tool({
      bool opens = true,
      String? registered = _origin,
      String? account,
    }) =>
        SupplierStoreBrowserClientTool(
          read: (target, query, {otherNames = const <String>[]}) async =>
              throw StateError('la lectura del día no pregunta por frases'),
          record: ({
            required requestId,
            required target,
            required query,
            required reading,
          }) async =>
              throw StateError('la anota quien la pidió'),
          registeredOrigin: (_) async => registered,
          accountOrigin: (_) async => account,
          opensFromHere: (_) async => opens,
          readCode: (target, code, {required name, required stillQuiet}) async {
            log.add('${target.origin} $code');
            return result;
          },
        );
    const target = SupplierStoreBrowserTarget(
      supplierId: _supplier,
      supplierName: 'Proveedor',
      origin: _origin,
      hasAccount: true,
    );
    Future<({SupplierStoreBrowserReading? reading, String origin})> ask(
      SupplierStoreBrowserClientTool tool,
    ) =>
        tool.readCode(target, 'ABC-12', name: 'x', stillQuiet: () => true);

    test('lee el sitio de la cuenta del taller', () async {
      final read = await ask(tool(account: 'https://mayorista.cl'));
      expect(log, <String>['https://mayorista.cl ABC-12']);
      expect(read.origin, 'https://mayorista.cl');
      expect(read.reading!.status, SupplierStoreBrowserStatus.ok);
    });

    test(
        'un sitio que no abre desde aquí, o que cambió en la ficha, no se abre',
        () async {
      final far = await ask(tool(opens: false));
      expect(far.reading!.status, SupplierStoreBrowserStatus.unreachable);
      final moved = await ask(tool(registered: 'https://otro.cl'));
      expect(moved.reading!.status, SupplierStoreBrowserStatus.unreadable);
      expect(log, isEmpty);
    });
  });
}
