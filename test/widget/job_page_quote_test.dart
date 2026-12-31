import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_text.dart';

import '../support/fake_job_lines_gateway.dart';
import '../support/frame_capture.dart';
import '../support/job_page_bench.dart';
import '../support/job_page_samples.dart';

/// El presupuesto en la página de un trabajo (R-375, tercera parte): qué va y qué
/// espera, lo que falta agregar y lo que quedó para después.
void main() {
  setUpAll(prepareFrameCapture);

  Finder key(String name) => find.byKey(ValueKey('job-page-$name'));
  Finder line(String id) => key('line-$id');
  Finder need(String gap, [String side = 'none']) => key('need-b-1:$gap:$side');

  final lines = [
    jobLine('l-cadena',
        name: 'CADENA KMC X11 C/U', price: 24000, productId: 'p-kmc'),
    jobLine('l-limpieza',
        name: 'Limpieza de transmisión',
        price: 10000,
        isService: true,
        productId: 's-limpieza'),
    jobLine('l-maza',
        name: 'Mantención de maza',
        price: 13000,
        isService: true,
        productId: 's-maza',
        side: BikeMemoryLocation.rear),
  ];
  const needs = {
    'l-cadena': (need: 'soon', why: 'Muy gastada'),
    'l-limpieza': (need: 'asked', why: null),
    'l-maza': (need: 'later', why: 'Gira áspero'),
    's-freno': (need: 'vital', why: 'Frena poco'),
    'p-pastilla': (need: 'soon', why: 'Gastadas'),
    'p-cassette': (need: 'soon', why: 'Gastados'),
  };
  final brake = jobMissing(
    'Regulación de freno, atrás',
    key: 'brake:brakes',
    need: 'vital',
    why: 'Frena poco',
    side: 'rear',
    amount: 6000,
    covers: ['s-freno'],
    best: {
      'product_id': 's-freno',
      'name': 'Regulación de freno',
      'price': 6000,
      'service': true,
    },
  );
  final pads = jobMissing(
    'Pastillas de freno, adelante',
    key: 'pads:brakes',
    why: 'Gastadas',
    side: 'front',
    amount: 13000,
    install: 4000,
    covers: ['p-pastilla'],
    best: {
      'product_id': 'p-pastilla',
      'name': 'PASTILLA SHIMANO B05S RESINA',
      'price': 9000,
      'stock': 6,
      'offer': true,
    },
  );
  final sprockets = jobMissing(
    'Piñones',
    key: 'sprockets:sprockets',
    why: 'Gastados',
    amount: 32000,
    isAbout: true,
    search: 'cassette',
    covers: ['p-cassette', 'p-otro'],
  );
  final catalog = [
    jobPageProduct('s-freno',
        name: 'Regulación de freno', price: 6000, isService: true),
    jobPageProduct('p-pastilla',
        name: 'PASTILLA SHIMANO B05S RESINA', price: 9000),
    jobPageProduct('p-cassette', name: 'CASSETTE SHIMANO HG400', price: 32000),
    jobPageProduct('p-otro', name: 'CASSETTE SUNRACE 11-42', price: 41000),
    jobPageProduct('p-kmc', name: 'CADENA KMC X11', price: 26000),
  ];

  JobPageBench bench({
    List<MechanicJobItem>? of,
    List<Map<String, Object?>> missing = const [],
    List<Map<String, Object?>> before = const [],
    Map<String, Object?>? plan,
  }) =>
      JobPageBench(
        lines: of ?? lines,
        needs: needs,
        missing: missing,
        before: before,
        plan: plan,
      )
        ..base.catalog = catalog
        ..options['sprockets:sprockets'] = const [
          JobDiagnosisOption(
              productId: 'p-cassette',
              name: 'CASSETTE SHIMANO HG400',
              price: 32000,
              stock: 2),
          JobDiagnosisOption(
              productId: 'p-otro',
              name: 'CASSETTE SUNRACE 11-42',
              price: 41000,
              stock: 1),
        ];

  String sum(WidgetTester tester) => tester.widget<Text>(key('sum')).data!;
  Future<void> touch(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  JobPageRow rowOf(WidgetTester tester, Finder tile) =>
      tester.widget<JobPageRow>(jobRow(tile));

  /// Lo que se lee, de arriba abajo.
  List<String> read(WidgetTester tester) => [
        for (final row
            in tester.widgetList<JobPageRow>(find.byType(JobPageRow)))
          row.name,
      ];

  testWidgets('va en tres grupos, con su porqué y lo que falta al final',
      (tester) async {
    final page = bench(missing: [sprockets, pads, brake]);
    await page.show(tester);
    expect(read(tester), [
      'Limpieza de transmisión',
      'Regulación de freno, atrás',
      'Cadena KMC X11',
      'Piñones',
      'Pastilla Shimano B05S Resina',
      'Mantención de maza',
    ]);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Lo que pidió'), lessThan(top('Limpieza de transmisión')));
    expect(top('Recomendado'), greaterThan(top('Regulación de freno, atrás')));
    expect(top('Puede esperar'), lessThan(top('Mantención de maza')));
    expect(find.text('Muy gastada'), findsOneWidget);
    expect(find.text('Atrás · Gira áspero'), findsOneWidget);
    // Lo que falta: apagado, con lo que sumaría.
    expect(rowOf(tester, need('brake:brakes', 'rear')).isQuiet, isTrue);
    expect(find.text(r'+ $6.000'), findsOneWidget);
    expect(find.text(r'≈ $32.000'), findsOneWidget);
    expect(find.text('Adelante · Gastadas · con instalación'), findsOneWidget);
    // No suma hasta agregarlo.
    expect(sum(tester), r'$47.000');
    await page.close(tester);
  });

  testWidgets('con una sola línea, o todas del mismo grupo, no hay qué elegir',
      (tester) async {
    for (final of in [
      [lines.first],
      [lines.first, jobLine('l-otra', name: 'Cambio de piola', price: 5000)],
    ]) {
      final page = bench(of: of, missing: [brake]);
      await page.show(tester);
      expect(find.text('Recomendado'), findsNothing);
      expect(find.text('Lo que pidió'), findsNothing);
      expect(jobLead(line('l-cadena')), findsNothing);
      // Lo que falta va al final.
      expect(read(tester).last, 'Regulación de freno, atrás');
      await page.close(tester);
    }
  });

  // Salían solas y se ordenaban un segundo después, justo cuando alguien iba a
  // tocar una (2026-12-31).
  group('las líneas salen ya en sus grupos', () {
    testWidgets('mientras llegan guardan su lugar, y lo demás sale al tiro',
        (tester) async {
      final page = bench(missing: [brake])..holdWorks = Completer<void>();
      await page.show(tester);
      expect(key('lines-place'), findsOneWidget);
      expect(read(tester), isEmpty);
      expect(find.text('Cambiar la cadena'), findsOneWidget);
      expect(key('step-send_quote'), findsOneWidget);
      page.holdWorks!.complete();
      await tester.pump();
      await tester.pump();
      expect(key('lines-place'), findsNothing);
      expect(read(tester), hasLength(4));
      expect(find.text('Recomendado'), findsOneWidget);
      final place = tester.getTopLeft(line('l-cadena'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(line('l-cadena')), place,
          reason: 'ya no se corre');
      await page.close(tester);
    });

    testWidgets('si se demoran salen solas, y se ordenan al llegar',
        (tester) async {
      final page = bench(missing: [brake])..holdWorks = Completer<void>();
      await page.show(tester);
      await tester.pump(const Duration(milliseconds: 900));
      expect(read(tester), isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      expect(read(tester), hasLength(3));
      expect(find.text('Recomendado'), findsNothing);
      expect(jobLead(line('l-cadena')), findsNothing);
      page.holdWorks!.complete();
      await tester.pumpAndSettle();
      expect(read(tester), hasLength(4));
      expect(jobLead(line('l-cadena')), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('si la lectura falla salen solas, sin esperar', (tester) async {
      final page = bench()..worksError = StateError('sin red');
      await page.show(tester);
      expect(key('lines-place'), findsNothing);
      expect(read(tester), hasLength(3));
      await page.close(tester);
    });

    testWidgets('aprobado no lleva grupos: no espera', (tester) async {
      final page = bench(
        plan: JobPageBench.quoting(
            stage: 'taller', status: 'approved', steps: const ['finish']),
      )..holdWorks = Completer<void>();
      await page.show(tester);
      expect(key('lines-place'), findsNothing);
      expect(read(tester), hasLength(3));
      page.holdWorks!.complete();
      await page.close(tester);
    });

    testWidgets('al volver a abrirlo, o al releer, no se espera nada',
        (tester) async {
      final page = bench(missing: [brake]);
      await page.show(tester);
      final first = read(tester);
      await page.close(tester);

      page.holdWorks = Completer<void>();
      await page.show(tester);
      expect(key('lines-place'), findsNothing);
      expect(read(tester), first);
      expect(find.text('Recomendado'), findsOneWidget);
      unawaited(page.page.load());
      await tester.pump(const Duration(milliseconds: 50));
      expect(key('lines-place'), findsNothing);
      expect(read(tester), first);
      page.holdWorks!.complete();
      await tester.pumpAndSettle();
      expect(read(tester), first);
      await page.close(tester);
    });
  });

  testWidgets('si la base la pone en otro grupo, se cambia ahí',
      (tester) async {
    final page = bench();
    await page.show(tester);
    expect(read(tester).first, 'Limpieza de transmisión');
    page.needs['l-maza'] = (need: 'vital', why: 'Trabada');
    await page.page.load();
    await tester.pumpAndSettle();
    expect(read(tester),
        ['Limpieza de transmisión', 'Mantención de maza', 'Cadena KMC X11']);
    expect(find.text('Puede esperar'), findsNothing, reason: 'quedó vacío');
    expect(find.text('Atrás · Trabada'), findsOneWidget);
    await page.close(tester);
  });

  testWidgets('con dos bicis, cada una con sus grupos', (tester) async {
    final page = JobPageBench(
      job: jobPageRow(second: true, lines: const []),
      lines: [
        ...lines,
        jobLine('l-otra',
            name: 'Regulación de cambios',
            price: 8000,
            isService: true,
            bikeId: 'b-2'),
        jobLine('l-general',
            name: 'Candado', price: 12000, productId: 'p-c', bikeId: null),
      ],
      needs: {...needs, 'l-otra': (need: 'soon', why: 'Desajustados')},
      missing: [brake],
    );
    await page.show(tester);
    double top(Finder what) => tester.getTopLeft(what).dy;
    expect(top(find.text('Trek Marlin 5')), greaterThan(top(line('l-maza'))));
    expect(top(line('l-otra')), greaterThan(top(find.text('Trek Marlin 5'))));
    expect(top(need('brake:brakes', 'rear')),
        lessThan(top(find.text('Trek Marlin 5'))),
        reason: 'cada cosa en su bici');
    expect(find.text('Recomendado'), findsNWidgets(3));
    await captureFrame('dos-bicis-celular');
    await tester.tap(jobLead(line('l-otra')));
    await tester.pumpAndSettle();
    expect(top(line('l-otra')), greaterThan(top(find.text('Trek Marlin 5'))),
        reason: 'espera en la suya');
    await page.close(tester);
  });

  group('La casilla', () {
    testWidgets(
        'sin marcar, la línea queda en su lugar y el total baja al tiro',
        (tester) async {
      final page = bench();
      await page.show(tester);
      final before = read(tester);
      expect(sum(tester), r'$47.000');
      // La base todavía no contesta.
      page.base.hold = Completer<void>();
      await tester.tap(jobLead(line('l-cadena')));
      await tester.pump();
      expect(sum(tester), r'$23.000');
      expect(rowOf(tester, line('l-cadena')).isQuiet, isTrue);
      expect(find.text('Para después: Cadena KMC X11'), findsOneWidget);
      expect(
          find.descendant(
              of: key('sum-later'), matching: find.text(r'$24.000')),
          findsOneWidget);
      page.base.hold!.complete();
      page.base.hold = null;
      await tester.pumpAndSettle();
      expect(page.base.left, [
        ['l-cadena']
      ]);
      expect(read(tester), before);
      expect(sum(tester), r'$23.000');
      expect(find.text('Muy gastada'), findsOneWidget, reason: 'y su porqué');

      // Marcada otra vez, vuelve la misma.
      await tester.tap(jobLead(line('l-cadena')));
      await tester.pumpAndSettle();
      expect(read(tester), before);
      expect(sum(tester), r'$47.000');
      expect(page.base.row('l-cadena').unitPrice, 24000);
      expect(page.base.declined, isEmpty);
      await page.close(tester);
    });

    testWidgets('la que vuelve no cambia de lugar en su grupo', (tester) async {
      final page = bench(of: [
        ...lines,
        jobLine('l-funda', name: 'Funda', price: 3000),
        jobLine('l-piola', name: 'Piola', price: 4000),
      ]);
      await page.show(tester);
      final before = read(tester);
      expect(before.sublist(1, 4), ['Cadena KMC X11', 'Funda', 'Piola']);
      for (var times = 0; times < 2; times++) {
        await tester.tap(jobLead(line('l-cadena')));
        await tester.pumpAndSettle();
        expect(read(tester), before);
      }
      await page.close(tester);
    });

    testWidgets('«Deshacer» la devuelve', (tester) async {
      final page = bench();
      await page.show(tester);
      await tester.tap(jobLead(line('l-maza')));
      await tester.pumpAndSettle();
      expect(sum(tester), r'$34.000');
      await tester.tap(key('notice-action'));
      await tester.pumpAndSettle();
      expect(sum(tester), r'$47.000');
      expect(page.base.declined, isEmpty);
      await page.close(tester);
    });

    testWidgets('si no se guarda, vuelve sola y lo dice', (tester) async {
      final page = bench();
      await page.show(tester);
      page.base.errors.add(StateError('sin red'));
      await tester.tap(jobLead(line('l-cadena')));
      await tester.pumpAndSettle();
      expect(sum(tester), r'$47.000');
      expect(rowOf(tester, line('l-cadena')).isQuiet, isFalse);
      expect(find.text('No se guardó'), findsOneWidget);
      expect(page.base.declined, isEmpty);
      await page.close(tester);
    });

    testWidgets('varias seguidas salen juntas y ninguna se pierde',
        (tester) async {
      final page = bench();
      await page.show(tester);
      page.base.hold = Completer<void>();
      await tester.tap(jobLead(line('l-cadena')));
      await tester.pump();
      await tester.tap(jobLead(line('l-maza')));
      await tester.pump();
      expect(sum(tester), r'$10.000');
      page.base.hold!.complete();
      page.base.hold = null;
      await tester.pumpAndSettle();
      expect(page.base.rows.map((row) => row.id), ['l-limpieza']);
      expect(page.base.mostAtOnce, 1, reason: 'de a uno');
      expect(sum(tester), r'$10.000');
      await page.close(tester);
    });

    testWidgets('algo tiene que quedar en el presupuesto', (tester) async {
      final page = bench();
      await page.show(tester);
      for (final id in ['l-cadena', 'l-maza', 'l-limpieza']) {
        await tester.tap(jobLead(line(id)));
        await tester.pumpAndSettle();
      }
      expect(find.text('Falta dejar algo en el presupuesto'), findsOneWidget);
      expect(sum(tester), r'$10.000');
      expect(page.base.rows, hasLength(1));
      await page.close(tester);
    });

    testWidgets(
        'abierta fuera del presupuesto ofrece volver, o que ya no corra',
        (tester) async {
      final page = bench();
      await page.show(tester);
      await tester.tap(jobLead(line('l-cadena')));
      await tester.pumpAndSettle();
      await touch(tester, jobRow(line('l-cadena')));
      expect(find.byKey(const ValueKey('job-line-price')), findsNothing,
          reason: 'no está en el trabajo: no se cambia');
      await touch(tester, key('dismiss'));
      expect(line('l-cadena'), findsNothing);
      expect(page.dismissed, hasLength(1));
      expect(find.text('Ya no corre: Cadena KMC X11'), findsOneWidget);
      expect(key('sum-later'), findsNothing);
      await tester.tap(key('notice-action'));
      await tester.pumpAndSettle();
      expect(page.dismissed, isEmpty);
      expect(line('l-cadena'), findsOneWidget);
      await page.close(tester);
    });
  });

  group('Encontrado y sin agregar', () {
    testWidgets('un toque lo agrega, de su lado y con lo que cuesta ponerlo',
        (tester) async {
      final page = bench(missing: [pads, brake]);
      await page.show(tester);
      page.base.holdProduct = Completer<void>();
      await tester.tap(jobLead(need('pads:brakes', 'front')));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      page.base.holdProduct!.complete();
      page.base.holdProduct = null;
      await tester.pumpAndSettle();
      final added =
          page.base.rows.singleWhere((row) => row.productId == 'p-pastilla');
      expect(
          (added.unitPrice, added.location), (13000, BikeMemoryLocation.front));
      expect(need('pads:brakes', 'front'), findsNothing);
      expect(sum(tester), r'$60.000');
      // Queda donde la pedían, con su casilla.
      final now = read(tester);
      expect(now.indexOf('Pastilla Shimano B05S Resina'),
          greaterThan(now.indexOf('Cadena KMC X11')));
      expect(now.indexOf('Pastilla Shimano B05S Resina'),
          lessThan(now.indexOf('Mantención de maza')));
      expect(
          find.text('Agregado: Pastilla Shimano B05S Resina'), findsOneWidget);

      await tester.tap(key('notice-action'));
      await tester.pumpAndSettle();
      expect(sum(tester), r'$47.000');
      expect(need('pads:brakes', 'front'), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('con dos o más, todas de una vez', (tester) async {
      final page = bench(missing: [pads, brake, sprockets]);
      await page.show(tester);
      expect(find.text(r'Agregar las 2 · $19.000'), findsOneWidget,
          reason: 'la que hay que elegir no va');
      await touch(tester, key('add-all'));
      expect(sum(tester), r'$66.000');
      expect(page.base.saves, hasLength(1), reason: 'un solo guardado');
      expect(find.text('Agregadas: 2'), findsOneWidget);
      expect(key('add-all'), findsNothing);
      await page.close(tester);
    });

    testWidgets('si hay que elegir con qué, se elige en su fila',
        (tester) async {
      final page = bench(missing: [sprockets]);
      await page.show(tester);
      await tester.tap(jobLead(need('sprockets:sprockets')));
      await tester.pumpAndSettle();
      expect(find.text('Quedan 2'), findsOneWidget);
      expect(find.text(r'$41.000'), findsOneWidget);
      await touch(tester, key('option-p-otro'));
      expect(page.base.rows.last.productId, 'p-otro');
      expect(sum(tester), r'$88.000');
      expect(need('sprockets:sprockets'), findsNothing);
      await page.close(tester);
    });

    testWidgets('«Buscar otro» parte buscando lo que falta', (tester) async {
      final page = bench(missing: [sprockets]);
      await page.show(tester);
      await touch(tester, jobRow(need('sprockets:sprockets')));
      await touch(tester, key('seek'));
      expect(page.base.searches, ['cassette']);
      await touch(tester, key('found-p-cassette'));
      expect(page.base.rows.last.productId, 'p-cassette');
      expect(key('search'), findsNothing, reason: 'era para eso');
      await page.close(tester);
    });

    testWidgets('sin precio lo dice', (tester) async {
      final page = bench(missing: [
        jobMissing('Horquilla', key: 'fork:suspension', why: 'Con juego'),
      ]);
      await page.show(tester);
      expect(find.text('Por cotizar'), findsOneWidget);
      await tester.tap(jobLead(need('fork:suspension')));
      await tester.pumpAndSettle();
      expect(find.text('No hay en el catálogo'), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('si no se pudo leer con qué, se reintenta', (tester) async {
      final page = bench(missing: [sprockets])
        ..optionsError = StateError('sin red');
      await page.show(tester);
      await touch(tester, jobRow(need('sprockets:sprockets')));
      expect(find.text('No se pudo leer el catálogo'), findsOneWidget);
      page.optionsError = null;
      await touch(tester, key('options-again'));
      expect(key('option-p-cassette'), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('«No hace falta» lo saca, se deshace, y vuelve si no se guardó',
        (tester) async {
      final asked = jobMissing('Cadena, atrás',
          key: 'chain:chain',
          why: 'Lo pidió',
          reason: 'Cambio pedido',
          asked: 'change',
          amount: 18000,
          isAbout: true);
      final page = bench(missing: [asked]);
      await page.show(tester);
      await touch(tester, jobRow(need('chain:chain')));
      await touch(tester, key('dismiss'));
      expect(need('chain:chain'), findsNothing);
      // Con el motivo de la base, no con el que se lee.
      expect(page.dismissed, ['chain:chain Cambio pedido']);
      expect(find.text('No hace falta: Cadena, atrás'), findsOneWidget);
      await tester.tap(key('notice-action'));
      await tester.pumpAndSettle();
      expect(need('chain:chain'), findsOneWidget);
      expect(page.dismissed, isEmpty);

      page.dismissError = StateError('sin red');
      await touch(tester, jobRow(need('chain:chain')));
      await touch(tester, key('dismiss'));
      expect(need('chain:chain'), findsOneWidget);
      expect(find.text('No se guardó'), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('las dos ruedas con lo mismo se descartan juntas',
        (tester) async {
      Map<String, Object?> hub(String side) => jobMissing(
          'Mantención de maza, ${side == 'front' ? 'adelante' : 'atrás'}',
          key: 'bearing:hubs',
          why: 'Gira áspero',
          side: side,
          amount: 12000,
          isAbout: true);
      final page = bench(missing: [hub('front'), hub('rear')]);
      await page.show(tester);
      await touch(tester, jobRow(need('bearing:hubs', 'front')));
      await touch(tester, key('dismiss'));
      expect(need('bearing:hubs', 'front'), findsNothing);
      expect(need('bearing:hubs', 'rear'), findsNothing);
      expect(find.text('No hace falta: Mantención de maza, adelante y atrás'),
          findsOneWidget);
      await page.close(tester);
    });

    testWidgets('si no se pudo agregar, sigue ahí y se dice', (tester) async {
      final page = bench(missing: [brake])..base.catalog = const [];
      await page.show(tester);
      await tester.tap(jobLead(need('brake:brakes', 'rear')));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo agregar'), findsOneWidget);
      expect(need('brake:brakes', 'rear'), findsOneWidget);
      expect(page.base.saves, isEmpty);
      await page.close(tester);
    });
  });

  group('Para después', () {
    final approved = JobPageBench.quoting(
        stage: 'taller', status: 'approved', steps: const ['finish']);
    final visit = {
      'declined_id': 'd-9',
      'item_id': 'l-vieja',
      'job_id': 'j-7',
      'job_number': 'PG-00007',
      'bike_id': 'bici-1',
      'same_job': false,
      'basis': 'sent',
      'name': 'Cadena KMC X11',
      'quantity': 1,
      'unit_price': 26000,
      'offered_unit_price': 24000,
      'total': 26000,
      'reason': 'Gastada',
      'left_at': '2026-11-18T14:00:00Z',
      'item': {
        'product_id': 'p-kmc',
        'product_name': 'CADENA KMC X11',
        'item_type': 'product',
        'quantity': 1,
        'unit_price': 24000,
        'total_price': 24000,
      },
    };

    testWidgets('aprobado, la lista es una sola y lo que esperó va aparte',
        (tester) async {
      final page = bench(plan: approved);
      page.base.declined['d-1'] = jobLine('l-piola',
          name: 'Cambio de piola', price: 5000, isService: true);
      await page.show(tester);
      expect(jobLead(line('l-cadena')), findsNothing);
      expect(find.text('Recomendado'), findsNothing);
      expect(line('l-piola'), findsNothing);
      expect(find.text(r'1 · $5.000'), findsOneWidget);
      await touch(tester, key('later'));
      await touch(tester, key('later-add'));
      expect(page.base.rows.last.id, 'l-piola');
      expect(line('l-piola'), findsOneWidget);
      expect(key('later'), findsNothing, reason: 'ya no queda nada');
      await page.close(tester);
    });

    testWidgets('lo de otra visita dice de cuál, y entra al precio de hoy',
        (tester) async {
      final page = bench(plan: approved, before: [visit]);
      await page.show(tester);
      expect(find.text('De antes'), findsOneWidget);
      await touch(tester, key('later'));
      expect(
          find.text(
              r'$26.000 · Gastada · se ofreció en $24.000 · PG-00007 · 18 nov'),
          findsOneWidget);
      await touch(tester, find.text('Cadena KMC X11').last);
      await touch(tester, key('later-job'));
      expect(page.touched, ['trabajo j-7']);
      await touch(tester, key('later-add'));
      expect(page.base.rows.last.unitPrice, 26000);
      expect(key('later'), findsNothing);
      await page.close(tester);
    });

    testWidgets('armando el presupuesto, ahí va sólo lo de otras visitas',
        (tester) async {
      final page = bench(before: [visit]);
      page.base.declined['d-1'] = jobLine('l-piola',
          name: 'Cambio de piola', price: 5000, isService: true);
      await page.show(tester);
      expect(line('l-piola'), findsOneWidget, reason: 'está en la lista');
      expect(find.text(r'1 · $26.000'), findsOneWidget);
      expect(find.text('De antes'), findsOneWidget);
      await page.close(tester);
    });

    testWidgets('para retirar parte abierta, con lo que nadie ofreció',
        (tester) async {
      final page = bench(
        missing: [brake],
        plan: JobPageBench.quoting(
            stage: 'para_retirar',
            status: 'approved',
            steps: const ['deliver']),
      );
      page.base.declined['d-1'] = jobLine('l-piola',
          name: 'Cambio de piola', price: 5000, isService: true);
      await page.show(tester);
      expect(find.text(r'2 · $11.000'), findsOneWidget);
      expect(find.text('Regulación de freno, atrás'), findsOneWidget);
      expect(find.text('Cambio de piola'), findsOneWidget);
      expect(need('brake:brakes', 'rear'), findsNothing,
          reason: 'el trabajo ya está hecho: no va con sus líneas');
      await page.close(tester);
    });

    testWidgets('con la factura confirmada sólo se mira', (tester) async {
      final page = bench(
        missing: [brake],
        plan: {
          ...JobPageBench.quoting(
              stage: 'para_retirar', status: 'approved', steps: const []),
          'facts': {
            'workflow_kind': 'quotation',
            'quotation_status': 'approved',
            'invoice': {
              'number': 'FV-1',
              'status': 'confirmed',
              'total': 47000,
              'paid': 0,
            },
          },
        },
      );
      await page.show(tester);
      expect(jobLead(line('l-cadena')), findsNothing);
      expect(find.text('Regulación de freno, atrás'), findsOneWidget);
      expect(key('later-add'), findsNothing);
      await page.close(tester);
    });
  });

  testWidgets('con el presupuesto rechazado o vencido no hay casillas',
      (tester) async {
    for (final status in ['rejected', 'expired']) {
      final page = bench(
          missing: [brake],
          plan: JobPageBench.quoting(stage: 'con_cliente', status: status));
      await page.show(tester);
      expect(jobLead(line('l-cadena')), findsNothing);
      expect(need('brake:brakes', 'rear'), findsNothing);
      await page.close(tester);
    }
  });

  testWidgets('todo se toca con el dedo: 48 o más', (tester) async {
    final page = bench(missing: [brake, pads, sprockets]);
    await page.show(tester);
    for (final tile in [
      line('l-cadena'),
      need('brake:brakes', 'rear'),
      need('sprockets:sprockets'),
    ]) {
      final size = tester.getSize(jobLead(tile));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    await page.close(tester);
  });

  for (final (name, size, dark, letters) in const [
    ('celular', Size(384, 832), false, 1.0),
    ('celular-oscuro', Size(384, 832), true, 1.0),
    ('celular-letra-grande', Size(360, 740), false, 1.3),
    ('tableta', Size(820, 1100), false, 1.0),
    ('computador', Size(1280, 860), false, 1.0),
    ('computador-oscuro', Size(1280, 860), true, 1.0),
  ]) {
    testWidgets('entra entero: $name', (tester) async {
      final page = bench(missing: [brake, pads, sprockets]);
      await page.show(tester, size: size, dark: dark, letters: letters);
      await tester.ensureVisible(line('l-maza'));
      await tester.pumpAndSettle();
      await tester.tap(jobLead(line('l-maza')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lo que pidió'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await captureFrame('presupuesto-$name');
      await touch(tester, jobRow(need('sprockets:sprockets')));
      expect(tester.takeException(), isNull);
      await captureFrame('elegir-$name');
      await page.close(tester);
    });

    testWidgets('una sola línea y lo que falta entran enteras: $name',
        (tester) async {
      final page = bench(of: [lines.first], missing: [brake, pads, sprockets]);
      await page.show(tester, size: size, dark: dark, letters: letters);
      expect(tester.takeException(), isNull);
      await captureFrame('una-linea-$name');
      await page.close(tester);
    });

    testWidgets('para retirar entra entero: $name', (tester) async {
      final page = bench(
        missing: [brake, sprockets],
        plan: JobPageBench.quoting(
            stage: 'para_retirar',
            status: 'approved',
            steps: const ['deliver']),
      );
      page.base.declined['d-1'] = jobLine('l-piola',
          name: 'Cambio de piola y funda', price: 5000, isService: true);
      await page.show(tester, size: size, dark: dark, letters: letters);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(key('later'));
      await tester.pumpAndSettle();
      await captureFrame('para-retirar-$name');
      await page.close(tester);
    });
  }
}
