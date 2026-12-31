import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/service_wizard_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_page_text.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';

import '../support/frame_capture.dart';
import '../support/job_page_host.dart';
import '../support/job_page_samples.dart';

/// Cambiar las líneas de un trabajo donde se leen (R-375, segunda parte).
void main() {
  setUpAll(prepareFrameCapture);

  final page = JobPageHost();
  Finder key(String name) => find.byKey(ValueKey('job-page-$name'));
  Finder field(String name) => find.byKey(ValueKey('job-line-$name'));

  /// El enrayado pregunta por la rueda y va en cualquiera de las dos.
  const known = JobLineProducts(services: {
    's-1': ServiceWizardProfile(
      id: 'pr-1',
      name: 'Enrayado',
      serviceFamily: 'wheels',
      targetPositionMode: 'front_rear',
      questions: [
        ServiceProfileQuestion(
          id: 'q-1',
          key: 'wheel_size',
          label: 'Tamaño de rueda',
          questionType: 'single_choice',
          isRequired: true,
          isAdvanced: false,
          options: [],
          sortOrder: 0,
        ),
      ],
    ),
    's-2': null,
  });
  final catalog = [
    jobPageProduct('s-limpieza',
        name: 'Limpieza de cadena', price: 5000, isService: true),
    jobPageProduct('p-kmc',
        name: 'CADENA KMC X11 118 ESLABONES C/U', price: 24000),
    jobPageProduct('p-sram', name: 'CADENA SRAM NX', price: 27000, stock: 0),
  ];
  final quote = jobPagePlan(
    stage: 'con_cliente',
    steps: const ['approve', 'send_quote'],
    facts: const {'workflow_kind': 'quotation', 'quotation_status': 'pending'},
  );

  Future<void> open(WidgetTester tester, String line) async {
    // La fila: abierta, el centro de la línea son sus campos.
    final row = find.descendant(
        of: key('line-$line'), matching: find.byType(JobPageRow));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  /// Escribe como con el teclado, sin salir del campo.
  Future<void> write(WidgetTester tester, String name, String text) async {
    await tester.ensureVisible(field(name));
    await tester.enterText(field(name), text);
    await tester.pump();
  }

  /// Sale del campo y espera el guardado.
  Future<void> leave(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump();
  }

  String sum(WidgetTester tester) => tester.widget<Text>(key('sum')).data!;

  for (final (name, size, dark, letters) in const [
    ('celular', Size(384, 832), false, 1.0),
    ('celular-oscuro', Size(384, 832), true, 1.0),
    ('celular-letra-grande', Size(360, 740), false, 1.3),
    ('tableta', Size(820, 1100), false, 1.0),
    ('computador', Size(986, 760), false, 1.0),
    ('computador-oscuro', Size(986, 760), true, 1.0),
    ('pantalla-grande', Size(1600, 900), false, 1.0),
  ]) {
    testWidgets('una línea abierta entra entera: $name', (tester) async {
      await page.show(tester, readJobPage(quote),
          size: size, dark: dark, letters: letters, known: known);
      await open(tester, 'l-rueda');
      expect(tester.takeException(), isNull);
      await captureFrame('linea-$name');
      await tester.tap(field('more'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await captureFrame('linea-guardada-$name');
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('«Agregar» entra entero: $name', (tester) async {
      await page.show(tester, readJobPage(quote),
          size: size, dark: dark, letters: letters, known: known);
      page.base.catalog = catalog;
      await tester.ensureVisible(key('add'));
      await tester.tap(key('add'));
      await tester.pumpAndSettle();
      await tester.enterText(key('search'), 'cadena');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('4 en stock'), findsOneWidget);
      await captureFrame('agregar-$name');
    });
  }

  testWidgets('se abre ahí mismo, de a una, y se cierra tocándola',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-pastillas');
    expect(field('price'), findsOneWidget);
    expect(find.text('Precio c/u'), findsOneWidget, reason: 'son dos');
    await open(tester, 'l-maza');
    expect(field('price'), findsOneWidget);
    expect(find.text('Precio'), findsOneWidget);
    await open(tester, 'l-maza');
    expect(field('price'), findsNothing);
    expect(page.touched, isEmpty, reason: 'nadie abrió el formulario');
  });

  testWidgets('«+» cambia la fila y el total al tiro, y se guarda solo',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    expect(sum(tester), r'$51.000');
    await open(tester, 'l-pastillas');
    await tester.tap(field('more'));
    await tester.pump();
    expect(find.textContaining('×3'), findsOneWidget);
    expect(sum(tester), r'$59.000');
    expect(find.text('Descuento'), findsNothing);
    expect(find.text('Ajuste'), findsNothing);
    expect(page.base.saves, isEmpty);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(page.base.row('l-pastillas').quantity, 3);
    expect(find.text('Guardado'), findsOneWidget);
    await tester.tap(key('notice-action'));
    await tester.pump();
    await tester.pump();
    expect(page.base.row('l-pastillas').quantity, 2);
    expect(find.text('Guardado'), findsNothing);
  });

  testWidgets('el precio se ve mientras se escribe y sale al dejar el campo',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-pastillas');
    await write(tester, 'price', '9500');
    expect(find.text(r'$9.500'), findsOneWidget);
    expect(find.text(r'$19.000'), findsOneWidget);
    expect(sum(tester), r'$54.000');
    expect(page.base.saves, isEmpty);
    await leave(tester);
    expect(page.base.row('l-pastillas').unitPrice, 9500);
    await tester.pump(const Duration(seconds: 11));
    expect(key('notice'), findsNothing);
  });

  testWidgets('un campo vacío vuelve a lo que decía', (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-pastillas');
    for (final name in ['price', 'quantity']) {
      await write(tester, name, '');
      await leave(tester);
    }
    expect(find.text(r'$8.000'), findsOneWidget);
    expect(find.descendant(of: field('quantity'), matching: find.text('2')),
        findsOneWidget);
    expect(page.base.saves, isEmpty);
  });

  testWidgets('media hora de trabajo: 1,5', (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-maza');
    await write(tester, 'quantity', '1,5');
    await leave(tester);
    expect(page.base.row('l-maza').quantity, 1.5);
    expect(find.textContaining('×1,5'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('el lado se elige de un toque, y nadie lo marcó antes',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-maza');
    final side = tester.widget<VbSegmented<JobLineSide?>>(field('side'));
    expect(side.value, isNull);
    await tester.tap(find.text('Atrás'));
    await tester.pump();
    await tester.pump();
    expect(page.base.row('l-maza').location, BikeMemoryLocation.rear);
    expect(find.textContaining('Atrás'), findsWidgets);
    await tester.tap(find.text('Las dos'));
    await tester.pump();
    await tester.pump();
    expect(page.base.row('l-maza').location, BikeMemoryLocation.none);
    expect(find.text('Adelante y atrás'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('la indicación no se lleva lo que se contestó al configurar',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-rueda');
    await write(tester, 'note', 'Avisar si el aro está doblado');
    expect(find.textContaining('aro 29" · retiro de óxido'), findsOneWidget,
        reason: 'lo contestado se sigue leyendo en la fila');
    await leave(tester);
    expect(
        page.base.row('l-rueda').notes,
        'Tamaño de rueda: 29" · ¿Retiro de óxido?: Sí · ¿Tubeless?: No\n'
        'Avisar si el aro está doblado');
    await tester.tap(field('configure'));
    expect(page.touched, ['formulario'],
        reason: 'sus preguntas siguen en el formulario');
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('«Quitar» la saca y «Deshacer» la devuelve', (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    await open(tester, 'l-maza');
    await tester.ensureVisible(field('remove'));
    await tester.tap(field('remove'));
    await tester.pump();
    expect(key('line-l-maza'), findsNothing);
    expect(sum(tester), r'$38.000');
    expect(find.text('Quitado: Mantención de maza'), findsOneWidget);
    await tester.tap(key('notice-action'));
    await tester.pump();
    expect(key('line-l-maza'), findsOneWidget);
    expect(sum(tester), r'$51.000');
    await tester.pump(const Duration(seconds: 11));
    expect(page.base.saves, isEmpty);
  });

  group('«El cliente no quiso»', () {
    testWidgets('en un presupuesto sale y queda para la próxima',
        (tester) async {
      await page.show(tester, readJobPage(quote), known: known);
      await open(tester, 'l-maza');
      await tester.ensureVisible(field('decline'));
      await tester.tap(field('decline'));
      await tester.pump();
      await tester.pump();
      expect(page.base.declined.values.single.id, 'l-maza');
      expect(find.text('Queda para la próxima visita'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('no va en lo que ya aprobó ni en un trabajo sin presupuesto',
        (tester) async {
      final approvals = JobLineApprovals.fromRows(const [
        {'item_id': 'l-rueda', 'state': 'approved', 'product_name': 'a'},
        {'item_id': 'l-maza', 'state': 'pending', 'product_name': 'b'},
      ]);
      await page.show(tester, readJobPage(quote, approvals: approvals),
          known: known);
      await open(tester, 'l-rueda');
      expect(field('decline'), findsNothing);
      await open(tester, 'l-maza');
      expect(field('decline'), findsOneWidget);
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await open(tester, 'l-maza');
      expect(field('decline'), findsNothing);
      expect(field('remove'), findsOneWidget);
    });
  });

  group('lo que protege el formulario se protege aquí', () {
    testWidgets('con la factura confirmada se corrige desde ella',
        (tester) async {
      await page.show(
          tester,
          readJobPage(jobPagePlan(
            stage: 'para_retirar',
            steps: const ['collect'],
            facts: const {
              'invoice': {
                'number': 'FV-00001',
                'status': 'confirmed',
                'total': 51000,
                'paid': 0,
              },
            },
          )));
      await open(tester, 'l-pastillas');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Factura FV-00001 confirmada'), findsOneWidget);
      await tester.tap(key('correct'));
      expect(page.touched, ['corregir']);
      await tester.ensureVisible(key('add'));
      await tester.tap(key('add'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Factura FV-00001 confirmada'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('linea-facturada');
    });

    testWidgets('un presupuesto rechazado no se cambia; uno aprobado, sí',
        (tester) async {
      await page.show(
          tester,
          readJobPage(jobPagePlan(facts: const {
            'workflow_kind': 'quotation',
            'quotation_status': 'rejected',
          })));
      await open(tester, 'l-pastillas');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Presupuesto rechazado'), findsOneWidget);
      await page.show(
          tester,
          readJobPage(jobPagePlan(facts: const {
            'workflow_kind': 'quotation',
            'quotation_status': 'approved',
          })));
      await open(tester, 'l-pastillas');
      expect(field('price'), findsOneWidget);
    });
  });

  group('«Agregar»', () {
    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(key('search'), text);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    Future<void> start(WidgetTester tester) async {
      page.base.catalog = catalog;
      await tester.ensureVisible(key('add'));
      await tester.tap(key('add'));
      await tester.pumpAndSettle();
    }

    testWidgets('busca con precio y stock, y agrega de un toque',
        (tester) async {
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await start(tester);
      await search(tester, 'cadena');
      expect(page.base.searches, ['cadena']);
      expect(find.text('Servicio'), findsOneWidget);
      expect(find.text('Sin stock'), findsOneWidget);
      await tester.tap(key('found-p-kmc'));
      await tester.pump();
      expect(find.text('Cadena KMC X11 118 Eslabones'), findsOneWidget,
          reason: 'ya está en la lista, y lo encontrado se cerró');
      expect(sum(tester), r'$75.000');
      expect(find.byType(TextField), findsOneWidget,
          reason: 'sigue abierto para agregar otra cosa');
      await tester.pump();
      final row = page.base.rows.last;
      expect((row.productId, row.unitPrice, row.jobBikeId),
          ('p-kmc', 24000, 'b-1'));
      await tester.tap(key('search-close'));
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('lo que no está en el catálogo se escribe, y falta su precio',
        (tester) async {
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await start(tester);
      await search(tester, 'Soldar soporte');
      expect(find.text('No está en el catálogo · texto libre'), findsOneWidget);
      await tester.tap(key('add-text'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(key('search'), findsNothing);
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: field('price'), matching: find.byType(TextField)))
              .focusNode!
              .hasFocus,
          isTrue);
      await write(tester, 'price', '6000');
      await leave(tester);
      final row = page.base.rows.last;
      expect((row.productName, row.unitPrice, row.itemType),
          ('Soldar soporte', 6000, 'adhoc'));
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('un código leído con la pistola agrega con «Enter»',
        (tester) async {
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await start(tester);
      await search(tester, 'cadena');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(page.base.saves, isEmpty, reason: 'son tres: no adivina');
      // El código y el «Enter» llegan juntos, antes de buscar.
      await tester.enterText(key('search'), 'SKU-p-sram');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      expect(page.base.rows.last.productId, 'p-sram');
      expect(page.base.searches, ['cadena', 'SKU-p-sram']);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('con lo único que hay a la vista, «Enter» lo agrega',
        (tester) async {
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await start(tester);
      await tester.enterText(key('search'), 'sram');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      expect(page.base.saves, isEmpty, reason: 'todavía no se veía');
      expect(key('found-p-sram'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      expect(page.base.rows.last.productId, 'p-sram');
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('si no se pudo buscar lo dice, y lo escrito sigue ahí',
        (tester) async {
      await page.show(tester, readJobPage(jobPagePlan()), known: known);
      await start(tester);
      page.base.errors.add(StateError('sin red'));
      await search(tester, 'cadena');
      expect(find.text('No se pudo buscar'), findsOneWidget);
      await tester.tap(key('search-again'));
      await tester.pump();
      await tester.pump();
      expect(key('found-p-kmc'), findsOneWidget);
    });

    testWidgets('con dos bicis, cada una tiene el suyo', (tester) async {
      await page.show(
          tester, readJobPage(jobPagePlan(), job: jobPageRow(second: true)),
          known: known);
      expect(key('add'), findsNothing);
      page.base.catalog = catalog;
      await tester.ensureVisible(key('add-b-2'));
      await tester.tap(key('add-b-2'));
      await tester.pumpAndSettle();
      await search(tester, 'kmc');
      await tester.tap(key('found-p-kmc'));
      await tester.pump();
      await tester.pump();
      expect(page.base.rows.last.jobBikeId, 'b-2');
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('una venta no ofrece servicios ni texto libre', (tester) async {
      await page.show(tester,
          readJobPage(jobPagePlan(facts: const {'workflow_kind': 'sale'})));
      await start(tester);
      await search(tester, 'cadena');
      expect(find.text('Servicio'), findsNothing);
      expect(key('add-text'), findsNothing);
      await search(tester, 'nada de esto');
      expect(find.text('No está en el catálogo'), findsOneWidget);
    });
  });

  testWidgets('con el teclado arriba el botón le deja el lugar al campo',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()), known: known);
    expect(key('step-finish'), findsOneWidget);
    await open(tester, 'l-pastillas');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.view.physicalSize = const Size(384, 833);
    await tester.pump();
    expect(key('step-finish'), findsNothing);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(384, 832);
    await tester.pump();
    expect(key('step-finish'), findsOneWidget);
  });

  testWidgets('al girar la tableta sigue abierta la misma línea',
      (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()),
        size: const Size(800, 1100), known: known);
    await open(tester, 'l-pastillas');
    await write(tester, 'price', '9100');
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pump();
    expect(field('price'), findsOneWidget);
    expect(find.text(r'$9.100'), findsOneWidget);
    await leave(tester);
    expect(page.base.row('l-pastillas').unitPrice, 9100);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('«Esc» cierra lo que esté abierto, y guarda', (tester) async {
    await page.show(tester, readJobPage(jobPagePlan()),
        size: const Size(986, 760), known: known);
    await open(tester, 'l-pastillas');
    await write(tester, 'price', '9100');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(field('price'), findsNothing);
    expect(page.base.row('l-pastillas').unitPrice, 9100);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('todo se toca con el dedo: 48 o más', (tester) async {
    await page.show(tester, readJobPage(quote), known: known);
    await open(tester, 'l-rueda');
    for (final name in ['less', 'more', 'decline', 'remove', 'configure']) {
      final size = tester.getSize(field(name));
      expect(size.height, greaterThanOrEqualTo(48), reason: name);
      expect(size.width, greaterThanOrEqualTo(48), reason: name);
    }
  });
}
