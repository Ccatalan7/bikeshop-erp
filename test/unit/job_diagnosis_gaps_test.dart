import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_diagnosis_gaps.dart';

// Lo que pide el diagnóstico y ninguna línea resuelve
// (`job_diagnosis_gaps_v1`, 20261217160000): cuándo pregunta la pantalla, qué
// muestra mientras tanto y cómo se deja de pedir. La regla se prueba en
// `supabase/tests/what_the_diagnosis_asks.sql`. Todo inventado.

BikePendingWork _gap(String key, String name, {String? jobBikeId = 'union'}) =>
    BikePendingWork.fromMap({
      'job_id': 'trabajo',
      'same_job': true,
      'basis': 'sheet',
      'name': name,
      'detail': 'Adelante y atrás',
      'quantity': 2,
      'reason': 'Gastados',
      'item': {
        'gap': {
          'key': key,
          'job_bike_id': jobBikeId,
          'search': 'patin freno',
          'service': false,
          'side': 'none',
        },
      },
    })!;

class _Fake extends JobDiagnosisGapService {
  final List<({Map<String, dynamic> sheet, List<String> lines, String? bike})>
      asked = [];
  final List<(String, bool)> dismissed = [];
  Completer<List<BikePendingWork>>? pending;
  List<BikePendingWork> answer = const [];
  Object? fails;

  @override
  Future<List<BikePendingWork>> load({
    required Map<String, dynamic> sheet,
    required List<JobDiagnosisLine> lines,
    String? jobId,
    String? bikeId,
  }) async {
    asked.add((
      sheet: sheet,
      lines: [for (final line in lines) line.name],
      bike: bikeId,
    ));
    if (fails case final error?) throw error;
    final waiting = pending;
    return waiting == null ? answer : await waiting.future;
  }

  @override
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    if (fails case final error?) throw error;
    this.dismissed.add((item.key, dismissed));
  }
}

void main() {
  late _Fake service;
  late JobDiagnosisGapController gaps;
  const worn = {
    'front_brake': {'pad_wear_percent': 60.0},
  };

  setUp(() {
    service = _Fake()
      ..answer = [_gap('pads:brakes', 'Patines de freno')]
      ..pending = null;
    gaps = JobDiagnosisGapController(
      service: service,
      settle: const Duration(milliseconds: 500),
    );
  });
  tearDown(() => gaps.dispose());

  void watch({
    Map<String, dynamic> sheet = worn,
    List<String> lines = const [],
    String bike = 'bici-1',
    bool enabled = true,
  }) =>
      gaps.watch(
        sheet: sheet,
        lines: [for (final name in lines) JobDiagnosisLine(name: name)],
        jobId: 'trabajo',
        bikeId: bike,
        enabled: enabled,
      );

  test('una cosa que pide el diagnóstico no tiene línea ni precio', () {
    final gap = _gap('pads:brakes', 'Patines de freno');
    expect(gap.key, 'gap:union:pads:brakes');
    expect(gap.untold, isTrue);
    expect(gap.amount, 0);
    expect(gap.gap!.search, 'patin freno');
    expect(
        bikePendingFacts(gap), 'Adelante y atrás · Gastados · No se ofreció');
    expect(
      bikePendingFacts(gap, untold: true),
      'Adelante y atrás · Gastados',
    );
    // Sin línea y sin saber de qué pieza, no es nada.
    expect(
      BikePendingWork.fromMap({
        'job_id': 'trabajo',
        'name': 'Algo',
        'item': const <String, dynamic>{},
      }),
      isNull,
    );
  });

  testWidgets('pregunta al abrir, y después cuando se deja de escribir',
      (tester) async {
    watch();
    await tester.pump(Duration.zero);
    expect(service.asked, hasLength(1));
    expect(gaps.items.single.name, 'Patines de freno');
    expect(gaps.answered, isTrue);

    // Se vuelve a dibujar sin cambios: no pregunta otra vez.
    watch();
    await tester.pump(const Duration(seconds: 2));
    expect(service.asked, hasLength(1));

    watch(lines: ['P']);
    await tester.pump(const Duration(milliseconds: 200));
    watch(lines: ['Pat']);
    await tester.pump(const Duration(milliseconds: 200));
    service.answer = const [];
    watch(lines: ['Patines']);
    expect(gaps.items, hasLength(1), reason: 'hasta saber, sigue ahí');
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.asked, hasLength(2));
    expect(service.asked.last.lines, ['Patines']);
    expect(gaps.items, isEmpty);
  });

  testWidgets('con otra bici, lo de antes sale altiro', (tester) async {
    watch();
    await tester.pump(Duration.zero);
    service.pending = Completer();
    watch(bike: 'bici-2');
    expect(gaps.items, isEmpty);
    expect(gaps.answered, isFalse);
    await tester.pump(Duration.zero);
    expect(service.asked.last.bike, 'bici-2');
    service.pending!.complete([_gap('chain:chain', 'Cadena')]);
    await tester.pump(Duration.zero);
    expect(gaps.items.single.name, 'Cadena');
  });

  testWidgets('una respuesta vieja no pisa a la nueva', (tester) async {
    final slow = service.pending = Completer();
    watch();
    await tester.pump(Duration.zero);
    service.pending = null;
    service.answer = const [];
    watch(lines: ['Patines']);
    await tester.pump(const Duration(milliseconds: 500));
    slow.complete([_gap('pads:brakes', 'Patines de freno')]);
    await tester.pump(Duration.zero);
    expect(gaps.items, isEmpty);
  });

  testWidgets('sin hoja, o con el trabajo cerrado, no pregunta nada',
      (tester) async {
    watch(enabled: false);
    await tester.pump(const Duration(seconds: 1));
    expect(service.asked, isEmpty);
    expect(gaps.answered, isTrue);

    watch();
    await tester.pump(Duration.zero);
    expect(gaps.items, hasLength(1));
    watch(enabled: false);
    await tester.pump(Duration.zero);
    expect(gaps.items, isEmpty);
    expect(gaps.answered, isTrue);
  });

  testWidgets('si la base no contesta, no se muestra nada', (tester) async {
    service.fails = StateError('sin red');
    watch();
    await tester.pump(Duration.zero);
    expect(gaps.items, isEmpty);
    expect(gaps.answered, isTrue);
  });

  testWidgets('«No hace falta» sale altiro, se deshace y vuelve si falla',
      (tester) async {
    watch();
    await tester.pump(Duration.zero);
    final gap = gaps.items.single;
    await gaps.dismiss(gap);
    expect(gaps.items, isEmpty);
    await gaps.dismiss(gap, dismissed: false);
    expect(gaps.items, hasLength(1));
    expect(service.dismissed, [(gap.key, true), (gap.key, false)]);

    service.fails = StateError('sin red');
    await expectLater(gaps.dismiss(gap), throwsStateError);
    expect(gaps.items, hasLength(1));
  });

  testWidgets('dos toques en la misma la ponen una vez', (tester) async {
    watch();
    await tester.pump(Duration.zero);
    final gap = gaps.items.single;
    final gate = Completer<void>();
    var built = 0;
    Future<void> build() {
      built++;
      return gate.future;
    }

    unawaited(gaps.add(gap, build));
    unawaited(gaps.add(gap, build));
    expect(gaps.busyKeys, {gap.key});
    gate.complete();
    await tester.pump(Duration.zero);
    expect(built, 1);
    expect(gaps.busyKeys, isEmpty);
  });
}
