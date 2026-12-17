import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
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
    _work('b', 'Cadena 8 velocidades', reason: 'Gastada al 85 %'),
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
      expect(find.text('Gastada al 85 %'), findsOneWidget);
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
}
