import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_diagnosis_gaps.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_pending_work_block.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_line_row.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// Lo que quedó pendiente en la bicicleta, en el trabajo: la franja, sus filas
// con el botón y el monto en columna, y el teléfono. Todo inventado.

BikePendingWork _work(
  String id,
  String name, {
  num quantity = 1,
  num price = 16000,
  bool sameJob = false,
  String basis = 'sent',
  String? reason,
  bool service = false,
}) =>
    BikePendingWork.fromMap({
      'declined_id': id,
      'item_id': 'linea-$id',
      'job_id': 'trabajo',
      'job_number': 'PG-00901',
      'bike_id': 'bici',
      'same_job': sameJob,
      'basis': basis,
      'name': name,
      'quantity': quantity,
      'unit_price': price,
      'offered_unit_price': price,
      'total': quantity * price,
      'reason': reason,
      'left_at': '2026-11-18T14:24:35Z',
      'item': {'item_type': service ? 'service' : 'product'},
    })!;

BikePendingWork _gap(
        {String? jobBikeId = 'union', bool sameJob = true, num? install}) =>
    BikePendingWork.fromMap({
      'job_id': 'trabajo',
      'job_number': 'PG-00901',
      'same_job': sameJob,
      'basis': 'sheet',
      'name': 'Patines de freno',
      'detail': 'Adelante y atrás',
      'quantity': 2,
      'reason': 'Gastados',
      'left_at': '2026-11-18T14:24:35Z',
      'item': {
        'gap': {
          'key': 'pads:brakes',
          'job_bike_id': jobBikeId,
          'search': 'patin freno',
          'side': 'none',
          'install': install,
        },
      },
    })!;

const _options = [
  JobDiagnosisOption(
    productId: 'corto',
    name: 'Patín de 50 mm',
    price: 3500,
    stock: 5,
  ),
  JobDiagnosisOption(
    productId: 'largo',
    name: 'Patín de 70 mm con tuerca y golilla, par',
    price: 8000,
    stock: 0,
  ),
];

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 800,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 900),
          textScaler: TextScaler.linear(textScale),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  ));
}

void main() {
  final now = DateTime.utc(2026, 12, 17, 12);
  final before = BikePendingGroup([
    _work('a', 'Purgado de frenos', quantity: 2, price: 18000, service: true),
    _work('b', 'Cadena 8 velocidades', reason: 'Muy gastada'),
    _work('c', 'Disco de 160 mm', price: 22000, basis: 'job'),
  ]);

  for (final brightness in Brightness.values) {
    testWidgets('lo de antes se ofrece abierto (${brightness.name})',
        (tester) async {
      final added = <String>[];
      await _pump(
        tester,
        BikePendingWorkBlock(
          group: before,
          now: now,
          onAdd: (item) => added.add(item.key),
          onDismiss: (_) {},
          onOpenJob: (_) {},
        ),
        brightness: brightness,
      );
      expect(
        find.text('Sin hacer del 18 nov  ·  3  ·  PG-00901',
            findRichText: true),
        findsOneWidget,
      );
      expect(find.text(r'$74.000'), findsOneWidget);
      expect(find.text(r'2 × $18.000'), findsOneWidget);
      expect(find.text(r'$36.000'), findsOneWidget);
      expect(find.text('Muy gastada'), findsOneWidget);
      expect(find.text('No se ofreció'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bike-pending-add-b')));
      expect(added, ['b']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('los botones, los montos y los menús quedan en su columna',
      (tester) async {
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        onAdd: (_) {},
        onDismiss: (_) {},
        addedKeys: const {'b'},
      ),
    );
    for (final prefix in ['bike-pending-add-', 'bike-pending-menu-']) {
      final rects = [
        for (final id in ['a', 'b', 'c'])
          tester.getRect(find.byKey(ValueKey('$prefix$id'))),
      ];
      expect({for (final rect in rects) rect.left}, hasLength(1));
      expect({for (final rect in rects) rect.width}, hasLength(1));
    }
    final amounts = [r'$36.000', r'$16.000', r'$22.000'];
    expect(
      {for (final text in amounts) tester.getRect(find.text(text)).right},
      hasLength(1),
    );
  });

  testWidgets('lo que salió de este trabajo parte en una franja',
      (tester) async {
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: BikePendingGroup([_work('a', 'Cadena', sameJob: true)]),
        now: now,
        onAdd: (_) {},
        onOpenJob: (_) {},
      ),
    );
    expect(
      find.text('Quedó fuera  ·  1', findRichText: true),
      findsOneWidget,
      reason: 'es de este mismo: no dice el número',
    );
    expect(find.text('Cadena'), findsNothing);
    await tester.tap(find.textContaining('Quedó fuera'));
    await tester.pumpAndSettle();
    expect(find.text('Cadena'), findsOneWidget);
  });

  testWidgets('si nada se ofreció, lo dice el encabezado una vez',
      (tester) async {
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: BikePendingGroup([
          _work('a', 'Cadena', sameJob: true, basis: 'job'),
          _work(
            'b',
            'Mantención de cambio',
            sameJob: true,
            basis: 'job',
            reason: 'Piola deshilachada',
          ),
        ]),
        now: now,
        initiallyOpen: true,
        onAdd: (_) {},
      ),
    );
    expect(
      find.text('Quedó fuera  ·  2  ·  no se ofreció', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('No se ofreció'), findsNothing);
    expect(find.text('Piola deshilachada'), findsOneWidget);
  });

  testWidgets('la que ya se puso dice Agregado y no se toca otra vez',
      (tester) async {
    var taps = 0;
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        addedKeys: const {'a'},
        onAdd: (_) => taps++,
      ),
    );
    expect(find.text('Agregado'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bike-pending-add-a')));
    expect(taps, 0);
    // El encabezado cuenta lo que falta: la otra ya suma en el trabajo.
    expect(
      find.text('Sin hacer del 18 nov  ·  2  ·  PG-00901', findRichText: true),
      findsOneWidget,
    );
    expect(find.text(r'$38.000'), findsOneWidget);
  });

  testWidgets('todas puestas: el encabezado lo dice', (tester) async {
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        initiallyOpen: false,
        addedKeys: const {'a', 'b', 'c'},
        onAdd: (_) {},
      ),
    );
    expect(
      find.text('Sin hacer del 18 nov  ·  PG-00901', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Agregado'), findsOneWidget);
  });

  testWidgets('mientras una se agrega, las demás se pueden tocar',
      (tester) async {
    final taps = <String>[];
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        busyKeys: const {'a'},
        onAdd: (item) => taps.add(item.key),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('bike-pending-add-a')));
    await tester.tap(find.byKey(const ValueKey('bike-pending-add-b')));
    expect(taps, ['b']);
  });

  testWidgets('mientras el trabajo se vuelve a leer, ninguna se toca',
      (tester) async {
    var taps = 0;
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        enabled: false,
        onAdd: (_) => taps++,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('bike-pending-add-b')));
    expect(taps, 0);
  });

  testWidgets('son muchas: se ven cinco y el resto con un toque',
      (tester) async {
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: BikePendingGroup([
          for (var i = 0; i < 9; i++) _work('$i', 'Servicio número $i'),
        ]),
        now: now,
        onAdd: (_) {},
      ),
    );
    expect(find.textContaining('Servicio número'), findsNWidgets(5));
    await tester.tap(find.text('Ver 4 más'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Servicio número'), findsNWidgets(9));
  });

  testWidgets('abre su trabajo o ya no corre, desde su menú', (tester) async {
    final gone = <String>[];
    final opened = <String>[];
    await _pump(
      tester,
      BikePendingWorkBlock(
        group: before,
        now: now,
        onAdd: (_) {},
        onDismiss: (item) => gone.add(item.key),
        onOpenJob: (item) => opened.add(item.jobId),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('bike-pending-menu-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir PG-00901'));
    await tester.pumpAndSettle();
    expect(opened, ['trabajo']);
    await tester.tap(find.byKey(const ValueKey('bike-pending-menu-c')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya no corre'));
    await tester.pumpAndSettle();
    expect(gone, ['c']);
  });

  testWidgets('el monto y los tres puntos, en la columna de la tabla',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      Column(
        children: [
          // La tabla del trabajo va dentro de un borde de 1, como el bloque.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: JobLineRow(
              thumb: const SizedBox(),
              body: const Text('Línea del trabajo'),
              quantity: const Text('1'),
              price: const Text('9000'),
              total: const Text(r'$9.000'),
              semanticLabel: 'Línea 1',
              actions: [
                JobLineAction(
                  icon: Icons.delete_outline,
                  label: 'Quitar',
                  onSelected: () {},
                ),
              ],
            ),
          ),
          BikePendingWorkBlock(
            group: before,
            now: now,
            onAdd: (_) {},
            onDismiss: (_) {},
          ),
        ],
      ),
    );
    final dots = find.byIcon(Icons.more_horiz);
    expect(dots, findsNWidgets(4));
    expect(
      {for (var i = 0; i < 4; i++) tester.getRect(dots.at(i)).left},
      hasLength(1),
    );
    expect(
        {for (var i = 0; i < 4; i++) tester.getSize(dots.at(i))}, hasLength(1));
    expect(
      tester.getRect(find.text(r'$36.000')).right,
      tester.getRect(find.text(r'$9.000')).right,
    );
    expect(
      find.bySemanticsLabel('Acciones de Purgado de frenos'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('sólo para mirar: sin botones ni menús', (tester) async {
    await _pump(tester, BikePendingWorkBlock(group: before, now: now));
    expect(find.text('Agregar'), findsNothing);
    expect(find.byType(PopupMenuButton<int>), findsNothing);
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('cabe en un teléfono, con el dedo (letra ×$scale)',
        (tester) async {
      await _pump(
        tester,
        BikePendingWorkBlock(
          group: BikePendingGroup([
            _work(
              'a',
              'Neumático Maxxis Ardent 29 x 2.40 EXO TR plegable negro',
              quantity: 2,
              price: 38990,
              reason: 'Gastado atrás',
            ),
            _work('b', 'Cadena'),
          ]),
          now: now,
          compact: true,
          onAdd: (_) {},
          onDismiss: (_) {},
          onOpenJob: (_) {},
        ),
        width: 360,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text(r'2 × $38.990 · $77.980 · Gastado atrás'),
        findsOneWidget,
      );
      for (final key in ['bike-pending-add-a', 'bike-pending-menu-a']) {
        expect(
          tester.getSize(find.byKey(ValueKey(key))).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  }

  // Lo que pide el diagnóstico (20261217160000): se elige con qué se resuelve.
  group('lo que pide el diagnóstico', () {
    final picked = <String>[];
    final searched = <String>[];
    setUp(() {
      picked.clear();
      searched.clear();
    });
    BikePendingWorkBlock block({
      bool compact = false,
      BikePendingWork? gap,
      List<JobDiagnosisOption> options = _options,
      Set<String> busy = const {},
    }) =>
        BikePendingWorkBlock(
          group: BikePendingGroup([gap ?? _gap()]),
          heading: 'El diagnóstico pide',
          dismissLabel: 'No hace falta',
          compact: compact,
          busyKeys: busy,
          loadOptions: (_) async => options,
          onPick: (item, option) => picked.add(option.productId),
          onSearch: (item) => searched.add(item.gap!.search!),
          onDismiss: (_) {},
        );
    final choose =
        find.byKey(const ValueKey('bike-pending-add-gap:union:pads:brakes'));

    testWidgets('abierto, sin un monto que nadie ha elegido', (tester) async {
      await _pump(tester, block());
      expect(
        find.text('El diagnóstico pide  ·  1', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Patines de freno'), findsOneWidget);
      expect(find.text('Adelante y atrás · Gastados'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
      expect(find.text('Elegir'), findsOneWidget);
    });

    testWidgets('el monto lleva la instalación si nadie más la hace',
        (tester) async {
      await _pump(tester, block(gap: _gap(install: 4000)));
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(find.text(r'2 × $7.500 · con instalación · quedan 5'),
          findsOneWidget);
      expect(find.text(r'$15.000'), findsOneWidget);
    });

    testWidgets('«Elegir» muestra lo que hay, con el monto por las dos ruedas',
        (tester) async {
      await _pump(tester, block());
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(find.text('Cerrar'), findsOneWidget);
      expect(find.text(r'2 × $3.500 · quedan 5'), findsOneWidget);
      expect(find.text(r'$7.000'), findsOneWidget);
      expect(find.text(r'2 × $8.000 · sin stock'), findsOneWidget);
      // «Elegir» y cada «Agregar», en la misma columna.
      final buttons = [
        choose,
        for (final option in _options)
          find.byKey(ValueKey('bike-pending-pick-${option.productId}')),
      ];
      expect({for (final button in buttons) tester.getRect(button).left},
          hasLength(1));
      expect({for (final button in buttons) tester.getRect(button).width},
          {BikePendingWorkBlock.buttonWidth});
      await tester.tap(find.byKey(const ValueKey('bike-pending-pick-corto')));
      expect(picked, ['corto']);

      await tester.tap(choose);
      await tester.pump();
      expect(find.text('Buscar otro'), findsNothing);
    });

    testWidgets('«Buscar otro» lleva al buscador con lo que falta',
        (tester) async {
      await _pump(tester, block(options: const []));
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(find.text('Sin opciones en el catálogo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bike-pending-search')));
      await tester.pump();
      expect(searched, ['patin freno']);
      expect(find.text('Buscar otro'), findsNothing);
    });

    testWidgets('si no se pudo leer, no dice que no hay', (tester) async {
      var fails = true;
      await _pump(
        tester,
        BikePendingWorkBlock(
          group: BikePendingGroup([_gap()]),
          heading: 'El diagnóstico pide',
          loadOptions: (_) async => fails
              ? throw StateError('sin red')
              : const [
                  JobDiagnosisOption(
                    productId: 'uno',
                    name: 'Patín corto',
                    price: 3500,
                    stock: 1,
                  ),
                ],
          onPick: (_, __) {},
          onSearch: (_) {},
        ),
      );
      await tester.tap(choose);
      await tester.pumpAndSettle();
      expect(find.text('No se pudo leer el catálogo'), findsOneWidget);
      expect(find.text('Sin opciones en el catálogo'), findsNothing);
      expect(find.text('Buscar otro'), findsOneWidget);
      fails = false;
      await tester.tap(find.byKey(const ValueKey('bike-pending-retry')));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo leer el catálogo'), findsNothing);
      expect(find.text(r'2 × $3.500 · queda 1'), findsOneWidget);
    });

    testWidgets('«No hace falta», sólo si el trabajo está guardado',
        (tester) async {
      await _pump(tester, block());
      await tester.tap(find
          .byKey(const ValueKey('bike-pending-menu-gap:union:pads:brakes')));
      await tester.pumpAndSettle();
      expect(find.text('No hace falta'), findsOneWidget);

      await _pump(tester, block(gap: _gap(jobBikeId: null)));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>)
                .value
                .startsWith('bike-pending-menu-')),
        findsNothing,
      );
    });

    testWidgets('mientras se pone, no se toca otra vez', (tester) async {
      await _pump(tester, block());
      await tester.tap(choose);
      await tester.pumpAndSettle();
      await _pump(tester, block(busy: {'gap:union:pads:brakes'}));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('bike-pending-pick-corto')));
      expect(picked, isEmpty);
    });

    testWidgets('de otro trabajo, va con lo que quedó sin hacer',
        (tester) async {
      await _pump(
        tester,
        BikePendingWorkBlock(
          group: BikePendingGroup([
            _work('a', 'Cadena 8 velocidades'),
            _gap(sameJob: false),
          ]),
          now: now,
        ),
      );
      expect(
        find.text('Sin hacer del 18 nov  ·  2  ·  PG-00901',
            findRichText: true),
        findsOneWidget,
      );
      expect(find.text(r'$16.000'), findsOneWidget);
      expect(find.text(r'desde $16.000'), findsOneWidget,
          reason: 'los patines no tienen precio hasta elegirlos');
      expect(
        find.text('Adelante y atrás · Gastados · No se ofreció'),
        findsOneWidget,
      );
      expect(find.text('Elegir'), findsNothing, reason: 'ahí sólo se mira');
    });

    for (final brightness in Brightness.values) {
      testWidgets('cabe en un teléfono con letra grande (${brightness.name})',
          (tester) async {
        await _pump(
          tester,
          block(compact: true),
          width: 360,
          textScale: 1.6,
          brightness: brightness,
        );
        await tester.tap(choose);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final key in [
          'bike-pending-add-gap:union:pads:brakes',
          'bike-pending-pick-largo',
          'bike-pending-search',
        ]) {
          expect(
            tester.getSize(find.byKey(ValueKey(key))).height,
            greaterThanOrEqualTo(48),
            reason: key,
          );
        }
        expect(find.text(r'2 × $3.500 · $7.000 · quedan 5'), findsOneWidget);
      });
    }

    // «Lo que pidió» (20261223190000): el servicio que nombra se agrega de un
    // toque y el repuesto por elegir dice cuánto cuesta, más o menos.
    group('y lo que pidió el cliente', () {
      BikePendingWork asked(
        String key,
        String name, {
        Map<String, dynamic>? best,
        num? about,
        num? install,
        num quantity = 1,
        String detail = 'Atrás',
      }) =>
          BikePendingWork.fromMap({
            'job_id': 'trabajo',
            'same_job': true,
            'basis': 'sheet',
            'name': name,
            'detail': detail,
            'reason': best == null ? 'Cambio pedido' : 'Servicio pedido',
            'quantity': quantity,
            'item': {
              'gap': {
                'key': key,
                'job_bike_id': 'union',
                'asked': best == null ? 'change' : 'service',
                'best': best,
                'about': about,
                'install': install,
              },
            },
          })!;
      final brakes = asked(
        'brake:brakes',
        'Freno',
        quantity: 2,
        detail: 'Adelante y atrás',
        best: {
          'product_id': 'regular',
          'name': 'Regulación de frenos',
          'price': 4000,
          'service': true,
        },
      );
      final tube = asked('tube:tubes', 'Cámara', about: 7500, install: 2000);
      BikePendingWorkBlock askedBlock({
        bool compact = false,
        Set<String> added = const {},
      }) =>
          BikePendingWorkBlock(
            group: BikePendingGroup([brakes, tube]),
            heading: 'Lo que pidió',
            dismissLabel: 'No hace falta',
            compact: compact,
            addedKeys: added,
            loadOptions: (_) async => _options,
            onPick: (item, option) => picked.add(option.productId),
            onDismiss: (_) {},
          );

      for (final compact in [false, true]) {
        testWidgets(
            'el servicio, de un toque; el repuesto, con su precio aproximado '
            '(${compact ? 'teléfono' : 'mesón'})', (tester) async {
          await _pump(tester, askedBlock(compact: compact),
              width: compact ? 360 : 800);
          expect(find.text('Lo que pidió  ·  2', findRichText: true),
              findsOneWidget);
          expect(find.text(r'≈ $17.500'), findsOneWidget);
          expect(find.text('Regulación de frenos'), findsOneWidget);
          expect(find.text('Cámara'), findsOneWidget);
          expect(find.textContaining('pedido'), findsNothing);
          if (compact) {
            expect(find.text(r'2 × $4.000 · $8.000 · Adelante y atrás'),
                findsOneWidget);
            expect(find.text(r'≈ $9.500 · Atrás · con instalación'),
                findsOneWidget);
          } else {
            expect(find.text(r'2 × $4.000 · Adelante y atrás'), findsOneWidget);
            expect(find.text(r'$8.000'), findsOneWidget);
            expect(find.text(r'≈ $9.500'), findsOneWidget);
          }
          final add = find
              .byKey(const ValueKey('bike-pending-add-gap:union:brake:brakes'));
          final pick = find
              .byKey(const ValueKey('bike-pending-add-gap:union:tube:tubes'));
          expect(tester.getRect(add).left, tester.getRect(pick).left);
          expect(tester.getSize(add), tester.getSize(pick));
          await tester.tap(add);
          expect(picked, ['regular']);
          expect(find.text('Elegir'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('con otra cosa se resuelve desde su menú', (tester) async {
        await _pump(tester, askedBlock());
        Future<void> menu(String label) async {
          await tester.tap(find.byKey(
              const ValueKey('bike-pending-menu-gap:union:brake:brakes')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        await menu('Otras opciones');
        await tester.tap(find.byKey(const ValueKey('bike-pending-pick-corto')));
        expect(picked, ['corto']);
        await menu('Cerrar opciones');
        expect(find.byKey(const ValueKey('bike-pending-pick-corto')),
            findsNothing);
      });

      testWidgets('la que ya se puso dice Agregado y no suma', (tester) async {
        await _pump(tester, askedBlock(added: {brakes.key}));
        expect(find.text('Agregado'), findsOneWidget);
        expect(find.text(r'≈ $9.500'), findsNWidgets(2));
        await tester.tap(find
            .byKey(const ValueKey('bike-pending-add-gap:union:brake:brakes')));
        expect(picked, isEmpty);
      });

      testWidgets('cabe en un teléfono con letra grande', (tester) async {
        await _pump(tester, askedBlock(compact: true),
            width: 360, textScale: 1.6);
        expect(tester.takeException(), isNull);
      });
    });

    for (final saved in [true, false]) {
      testWidgets(
          'en el teléfono, «Elegir» y «Agregar» en una sola columna '
          '(${saved ? 'guardado' : 'sin guardar'})', (tester) async {
        await _pump(
          tester,
          block(compact: true, gap: _gap(jobBikeId: saved ? 'union' : null)),
          width: 360,
        );
        final button = find.byWidgetPredicate((widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>)
                .value
                .startsWith('bike-pending-add-'));
        await tester.tap(button);
        await tester.pumpAndSettle();
        final rects = [
          tester.getRect(button),
          for (final option in _options)
            tester.getRect(
                find.byKey(ValueKey('bike-pending-pick-${option.productId}'))),
        ];
        expect({for (final rect in rects) rect.left}, hasLength(1));
        expect({for (final rect in rects) rect.width}, hasLength(1));
      });
    }
  });
}
