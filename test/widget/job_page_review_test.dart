import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_text.dart';

import '../support/fake_job_lines_gateway.dart';
import '../support/frame_capture.dart';
import '../support/job_page_bench.dart';
import '../support/job_page_samples.dart';

/// El diagnóstico de una bici en la página de su trabajo (R-375, tercera parte).
void main() {
  setUpAll(prepareFrameCapture);

  Finder key(String name) => find.byKey(ValueKey('job-page-$name'));
  Finder quick(String name) => find.byKey(ValueKey('quick-$name'));

  QuickReviewTask task(int missing, {String bike = 'b-1', int total = 4}) =>
      QuickReviewTask(
        jobId: 'j-1',
        jobBikeId: bike,
        bikeName: 'Oxford Orion',
        missing: missing,
        total: total,
        arrivedAt: jobPageNow,
      );
  final chain = jobMissing('Cadena',
      key: 'chain:chain',
      amount: 18000,
      search: 'cadena',
      covers: [
        'p-kmc'
      ],
      best: {
        'product_id': 'p-kmc',
        'name': 'CADENA KMC X11',
        'price': 18000,
        'stock': 4,
      });
  final line = jobLine('l-limpieza',
      name: 'Limpieza de transmisión',
      price: 10000,
      isService: true,
      productId: 's-limpieza');

  Future<void> touch(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> answer(WidgetTester tester, String code) async {
    await touch(tester, quick('answer-$code'));
    // Se guarda solo, y después se relee lo que falta.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  String said(WidgetTester tester, [String bike = 'b-1']) => tester
      .widgetList<Text>(
          find.descendant(of: key('review-$bike'), matching: find.byType(Text)))
      .last
      .data!;

  testWidgets('recién llegada y sin líneas, mirarla es lo primero',
      (tester) async {
    final page = JobPageBench(toReview: [task(4)]);
    await page.show(tester);
    expect(said(tester), 'Sin revisar');
    expect(quick('section-drive'), findsOneWidget, reason: 'ya abierta');
    expect(tester.getTopLeft(quick('section-drive')).dy,
        lessThan(tester.getTopLeft(key('add')).dy));
    await page.close(tester);
  });

  testWidgets('en el computador va en la columna ancha, con sus partes al lado',
      (tester) async {
    final page = JobPageBench(toReview: [task(4)]);
    await page.show(tester, size: const Size(1280, 860));
    expect(quick('tab-drive'), findsOneWidget);
    expect(tester.getTopLeft(quick('tab-drive')).dx, greaterThan(430));
    await page.close(tester);
  });

  testWidgets('lo que se contesta aparece al tiro entre lo que falta',
      (tester) async {
    final page = JobPageBench(toReview: [task(4)]);
    page.store.onSave = (sheet) => page.missing = [
          if (sheet.marks('chain').contains('m100')) chain,
        ];
    await page.show(tester);
    await answer(tester, 'drive--ok');
    expect(said(tester), 'Faltan 3 de 4');
    await touch(tester, quick('section-chain'));
    await answer(tester, 'chain--m100');
    expect(said(tester), 'Faltan 2 de 4');
    expect(key('need-b-1:chain:chain:none'), findsOneWidget);
    expect(find.text('Cadena KMC X11'), findsOneWidget);

    // Agregarla no mueve el diagnóstico de donde se está contestando.
    page.base.catalog = [
      jobPageProduct('p-kmc', name: 'CADENA KMC X11', price: 18000),
    ];
    await touch(tester, jobLead(key('need-b-1:chain:chain:none')));
    expect(page.base.rows.single.productId, 'p-kmc');
    expect(quick('section-brake'), findsOneWidget);
    expect(tester.getTopLeft(quick('section-brake')).dy,
        lessThan(tester.getTopLeft(key('add')).dy));

    await touch(tester, key('review-undo'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(said(tester), 'Faltan 3 de 4');
    await page.close(tester);
  });

  testWidgets('listo, dice qué hay; sin nada, que no encontró', (tester) async {
    for (final (code, value) in [
      ('m100', '1 por atender'),
      ('below', 'Sin hallazgos'),
    ]) {
      final page =
          JobPageBench(toReview: [task(1, total: 1)], parts: ['chain']);
      page.store.onSave = (sheet) {
        page.missing = [
          if (sheet.marks('chain').contains('m100')) chain,
        ];
        page.toReview = const [];
      };
      await page.show(tester);
      await answer(tester, 'chain--$code');
      expect(said(tester), value);
      await page.close(tester);
    }
  });

  testWidgets('con líneas es una fila más, y se abre ahí mismo',
      (tester) async {
    final page = JobPageBench(lines: [line], toReview: [task(2)]);
    await page.show(tester);
    expect(said(tester), 'Faltan 2 de 4');
    expect(quick('section-drive'), findsNothing);
    expect(page.store.reads, 0, reason: 'cerrado no lee nada');
    await touch(tester, key('review-b-1'));
    expect(quick('section-drive'), findsOneWidget);
    expect(tester.getTopLeft(quick('section-drive')).dy,
        greaterThan(tester.getTopLeft(key('add')).dy));
    await touch(tester, key('review-b-1'));
    expect(quick('section-drive'), findsNothing);
    await page.close(tester);
  });

  testWidgets(
      'nadie la miró y no hay que mirarla: no dice que no encontró nada',
      (tester) async {
    final page = JobPageBench(lines: [line]);
    await page.show(tester);
    expect(said(tester), 'Sin revisar');
    await page.close(tester);
  });

  testWidgets('sin diagnóstico por partes lleva al completo', (tester) async {
    final page = JobPageBench(lines: [line], parts: const []);
    await page.show(tester);
    await touch(tester, key('review-b-1'));
    await touch(tester, key('review-sheet'));
    expect(page.touched, ['hoja']);
    // Y siempre está en «⋯».
    await touch(tester, find.byTooltip('Más opciones'));
    await touch(tester, find.text('Diagnóstico completo'));
    expect(page.touched, ['hoja', 'hoja']);
    await page.close(tester);
  });

  testWidgets('si no carga se reintenta', (tester) async {
    final page = JobPageBench(lines: [line], toReview: [task(2)])
      ..store.readError = StateError('sin red');
    await page.show(tester);
    await touch(tester, key('review-b-1'));
    expect(find.text('No cargó el diagnóstico'), findsOneWidget);
    page.store.readError = null;
    await touch(tester, find.text('Reintentar'));
    expect(quick('section-drive'), findsOneWidget);
    await page.close(tester);
  });

  testWidgets('una respuesta que no se guardó se dice, también cerrado',
      (tester) async {
    final page = JobPageBench(lines: [line], toReview: [task(4)]);
    await page.show(tester);
    await touch(tester, key('review-b-1'));
    page.store.saveError = StateError('sin red');
    await answer(tester, 'drive--dirty');
    expect(find.text('Sin guardar'), findsNWidgets(2));
    expect(await page.page.canLeave(), isFalse, reason: 'se perdería');
    await touch(tester, key('review-b-1'));
    expect(said(tester), 'Sin guardar');
    page.store.saveError = null;
    await touch(tester, key('review-b-1'));
    await touch(tester, find.text('Reintentar'));
    expect(page.store.saved.marks('drive'), ['dirty']);
    expect(await page.page.canLeave(), isTrue);
    await page.close(tester);
  });

  testWidgets('cerrar la página recién contestada alcanza a guardar',
      (tester) async {
    final page = JobPageBench(toReview: [task(4)]);
    await page.show(tester);
    await tester.tap(quick('answer-drive--ok'));
    await tester.pump();
    expect(page.store.saved.marks('drive'), isEmpty);
    await page.close(tester);
    expect(page.store.saved.marks('drive'), ['ok']);
  });

  testWidgets('con dos bicis, cada una lo suyo', (tester) async {
    final page = JobPageBench(
      job: jobPageRow(second: true, lines: const []),
      lines: [line],
      toReview: [task(4), task(4, bike: 'b-2')],
    );
    await page.show(tester);
    // La primera ya lleva algo: su diagnóstico es una fila. A la otra, mirarla.
    expect(said(tester), 'Oxford Orion · Sin revisar');
    expect(said(tester, 'b-2'), 'Sin revisar',
        reason: 'va bajo su nombre: no se repite');
    expect(tester.getTopLeft(key('review-b-2')).dy,
        lessThan(tester.getTopLeft(key('review-b-1')).dy));
    await page.close(tester);
  });

  testWidgets('«Armar presupuesto» abre lo que falta mirar, o «Agregar»',
      (tester) async {
    final page = JobPageBench(lines: [line], toReview: [task(2)]);
    await page.show(tester);
    page.view.startQuote();
    await tester.pumpAndSettle();
    expect(quick('section-drive'), findsOneWidget);
    expect(key('search'), findsNothing);
    await page.close(tester);

    final done = JobPageBench(lines: [line]);
    await done.show(tester);
    done.view.startQuote();
    await tester.pumpAndSettle();
    expect(key('search'), findsOneWidget);
    await done.close(tester);
  });

  for (final (name, size, dark, letters) in const [
    ('celular', Size(384, 832), false, 1.0),
    ('celular-oscuro', Size(384, 832), true, 1.0),
    ('celular-letra-grande', Size(360, 740), false, 1.3),
    ('tableta', Size(820, 1100), false, 1.0),
    ('computador', Size(1280, 860), false, 1.0),
    ('computador-oscuro', Size(1280, 860), true, 1.0),
    ('computador-angosto', Size(900, 760), false, 1.0),
  ]) {
    testWidgets('el diagnóstico entra entero: $name', (tester) async {
      final page = JobPageBench(toReview: [task(4)]);
      page.store.onSave = (sheet) => page.missing = [
            if (sheet.marks('brake', 'rear').contains('low_power'))
              jobMissing('Regulación de freno, atrás',
                  key: 'brake:brakes',
                  need: 'vital',
                  why: 'Frena poco',
                  side: 'rear',
                  amount: 6000,
                  best: {
                    'product_id': 's-freno',
                    'name': 'Regulación de freno',
                    'price': 6000,
                    'service': true,
                  }),
          ];
      await page.show(tester, size: size, dark: dark, letters: letters);
      expect(tester.takeException(), isNull);
      await captureFrame('diagnostico-$name');
      await answer(tester, 'drive--ok');
      await answer(tester, 'brake-rear-low_power');
      expect(tester.takeException(), isNull);
      await captureFrame('diagnostico-contestado-$name');
      await page.close(tester);
    });

    testWidgets('abierto como una fila más entra entero: $name',
        (tester) async {
      final page = JobPageBench(lines: [line], toReview: [task(4)]);
      await page.show(tester, size: size, dark: dark, letters: letters);
      await touch(tester, key('review-b-1'));
      expect(tester.takeException(), isNull);
      await captureFrame('diagnostico-fila-$name');
      await page.close(tester);
      // La letra de prueba mide el doble: ahí la columna angosta no es ésta.
    }, skip: name == 'computador-angosto' && frameCaptureDir == null);
  }

  testWidgets('todo se toca con el dedo: 48 o más', (tester) async {
    final page = JobPageBench(toReview: [task(4)]);
    await page.show(tester);
    for (final what in [
      key('review-b-1'),
      quick('section-drive'),
      quick('answer-drive--ok'),
    ]) {
      expect(tester.getSize(what).height, greaterThanOrEqualTo(48));
    }
    expect(find.byType(JobPageAct), findsNothing);
    await page.close(tester);
  });
}
