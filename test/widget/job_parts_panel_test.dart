import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_parts_forms.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_parts_panel.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// El pedido y lo anotado, sin la base.
class _Forms extends JobPartsForms {
  _Forms(this.parts);

  final JobPartsService parts;
  final noted = <String>[];
  late final StockNeedsController stock = StockNeedsController(
    service: FakeStockNeedsService(),
    parts: parts,
  );

  @override
  Widget order({
    required String supplierId,
    required bool touch,
    required VoidCallback onDone,
  }) =>
      JobPartsOrder(
        supplierId: supplierId,
        touch: touch,
        onDone: onDone,
        controller: stock,
      );

  @override
  Widget elsewhere({
    required JobPart part,
    required bool touch,
    required bool busy,
    required bool failed,
    required void Function(String? supplierId, DateTime? on) onSave,
  }) =>
      JobPartsElsewhere(
        part: part,
        touch: touch,
        busy: busy,
        failed: failed,
        onSave: onSave,
        suppliers: const [],
      );

  @override
  Widget note({
    required String jobId,
    required String? jobBikeId,
    required JobParts? job,
    required bool touch,
    required String changeLabel,
    required VoidCallback? onChangeStatus,
    required Future<void> Function() onNoted,
  }) =>
      JobPartsNote(
        jobId: jobId,
        job: job,
        touch: touch,
        onChangeStatus: onChangeStatus,
        onNoted: onNoted,
        onSearch: (text) async => [
          const SupplierBoxProduct(id: 'p9', name: 'PEDAL ALUMINIO', stock: 2),
        ],
        onSave: (name, productId, quantity) async =>
            noted.add('$name $productId $quantity'),
      );
}

/// El panel de los repuestos de un trabajo.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeJobPartsGateway gateway;
  late JobPartsService service;
  late _Forms forms;
  late List<String> opened;
  late int closed;
  late int toStatuses;

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> job, {
    bool touch = false,
    bool dark = false,
    DateTime? now,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = touch ? const Size(402, 860) : const Size(520, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    gateway = FakeJobPartsGateway([job]);
    service = JobPartsService(gateway: gateway);
    addTearDown(service.dispose);
    await service.load();
    forms = _Forms(service);
    addTearDown(forms.stock.dispose);
    opened = [];
    closed = 0;
    toStatuses = 0;
    final panel = JobPartsPanel(
      jobId: 'j1',
      touch: touch,
      service: service,
      forms: forms,
      clock: () => now ?? DateTime.utc(2026, 11, 26, 15),
      onClose: () => closed++,
      onChangeStatus: () => toStatuses++,
    );
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => Scaffold(
          body: touch
              ? SafeArea(child: panel)
              : Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 700),
                      child: VbPopoverSurface(width: 396, child: panel),
                    ),
                  ),
                ),
        ),
      ),
      GoRoute(
        path: '/purchases/:rest(.*)',
        builder: (_, state) {
          opened.add(state.uri.toString());
          return const Scaffold();
        },
      ),
    ]);
    addTearDown(router.dispose);
    final theme = AppTheme.resolve(
      preset: AppearancePresets.vinabike,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
  }

  final missing = partsJob('j1', parts: [
    jobPart('v', 'VOLANTE RUTA / FIXI 1V 46/170MM', buy: partBuy()),
  ]);
  final coming = partsJob('j1', parts: [
    jobPart('v', 'VOLANTE RUTA / FIXI 1V 46/170MM',
        step: 'coming',
        order: partOrder(
          shippedAt: '2026-11-26T12:00:00Z',
          carrier: 'Transporte Sur',
          freight: 'Guía 88912',
          on: '2026-11-27',
          latest: '2026-11-30',
          units: 3,
        )),
  ]);

  testWidgets('por pedir: a quién, a cuánto, y se pide de ahí mismo',
      (tester) async {
    await pump(tester, missing, now: DateTime.utc(2026, 11, 20, 15));
    expect(find.text('Repuestos de Marina'), findsOneWidget);
    expect(find.textContaining('6 días sin pedir', findRichText: true),
        findsOneWidget);
    expect(find.text('Distribuidora Norte'), findsOneWidget);
    expect(find.text('Llega en 1 a 5 días'), findsOneWidget);
    expect(find.textContaining('12.970', findRichText: true), findsOneWidget);
    await captureFrame('repuesto-1-por-pedir');

    await tester.tap(find.text('Pedirlo'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido a Distribuidora Norte'), findsOneWidget);
    expect(find.text('Para trabajos'), findsOneWidget);
    expect(find.textContaining('Marina · desde'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    await captureFrame('repuesto-2-pedido');
    await tester.tap(find.byKey(const ValueKey('job-parts-back')));
    await tester.pumpAndSettle();
    expect(find.text('Pedirlo'), findsOneWidget);
  });

  testWidgets('en camino: el recorrido y para cuándo avisarle', (tester) async {
    await pump(tester, coming);
    for (final text in [
      'No hay en el taller',
      'Pedido a Distribuidora Norte',
      '3 unidades, una es de Marina',
      'Despachado por Transporte Sur',
      'Llega al taller',
      'Puesto en la bici',
      'Marina no sabe para cuándo',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await captureFrame('repuesto-3-en-camino');
    await tester.tap(find.text('Ver el pedido'));
    await tester.pumpAndSettle();
    expect(opened, ['/purchases/box/pedido-1']);
    expect(closed, 1);
  });

  testWidgets('oscuro y teléfono', (tester) async {
    await pump(tester, coming, dark: true);
    await captureFrame('repuesto-4-oscuro');
    await pump(tester, coming, touch: true);
    expect(tester.takeException(), isNull);
    await captureFrame('repuesto-5-telefono');
    await pump(tester, missing, touch: true, textScale: 1.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo que ya se le dijo, y cuando esa fecha se corrió',
      (tester) async {
    Map<String, Object?> told(String on) => {
          ...coming,
          'told': {'at': '2026-11-25T15:00:00Z', 'on': on},
        };
    await pump(tester, told('2026-11-30'));
    expect(find.text('Marina lo sabe'), findsOneWidget);
    expect(find.text('Se le dijo el mié 25: a más tardar el lun 30'),
        findsOneWidget);
    expect(find.text('Avisarle'), findsNothing);
    await pump(tester, told('2026-11-27'));
    expect(find.text('Avisarle'), findsOneWidget);
  });

  testWidgets('atrasado se pregunta, y la caja se ingresa', (tester) async {
    await pump(
      tester,
      partsJob('j1', parts: [
        jobPart('h', 'HORQUILLA 27.5',
            step: 'coming',
            order: partOrder(
                shippedAt: '2026-11-20T12:00:00Z',
                on: '2026-11-23',
                lateDays: 3)),
        jobPart('m', 'MANILLA CAMBIO 3V',
            step: 'coming',
            order: partOrder(
                shippedAt: '2026-11-20T12:00:00Z',
                on: '2026-11-23',
                lateDays: 3)),
      ]),
    );
    expect(find.text('Debía llegar'), findsOneWidget, reason: 'vienen juntos');
    expect(find.text('Atrasado 3 días'), findsOneWidget);
    expect(find.text('Preguntar'), findsOneWidget);
    expect(find.text('Ya están aquí'), findsOneWidget);
    await captureFrame('repuesto-6-atrasado');

    await pump(
      tester,
      partsJob('j1', parts: [
        jobPart('h', 'HORQUILLA 27.5',
            step: 'arrived',
            order: partOrder(arrivedAt: '2026-11-26T12:00:00Z')),
      ]),
    );
    await tester.tap(find.text('Ingresar la caja'));
    await tester.pumpAndSettle();
    expect(opened, ['/purchases/box/pedido-1']);
  });

  testWidgets('«Ya está aquí» se guarda y se deshace', (tester) async {
    await pump(tester, coming);
    gateway.after = [
      partsJob('j1', parts: [
        jobPart('v', 'VOLANTE RUTA',
            step: 'here', hereAt: '2026-11-26T15:00:00Z', said: true),
      ]),
    ];
    await tester.tap(find.text('Ya está aquí'));
    await tester.pumpAndSettle();
    expect(gateway.commands.single, startsWith('here v'));
    expect(find.text('En el taller'), findsOneWidget);
    expect(find.text('Volante: ya está aquí'), findsOneWidget);
    await captureFrame('repuesto-7-ya-esta');
    gateway.after = [coming];
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(gateway.commands.last, startsWith('back v'));
    expect(find.text('Llega al taller'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('si no se guardó, se dice y nada cambia', (tester) async {
    await pump(tester, coming);
    gateway.error = StateError('sin conexión');
    await tester.tap(find.text('Ya está aquí'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('Llega al taller'), findsOneWidget);
  });

  testWidgets('no viene ahí, o ya no hace falta', (tester) async {
    await pump(tester, coming);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('Ya no hace falta'), findsOneWidget);
    await tester.tap(find.text('No viene en ese pedido'));
    await tester.pumpAndSettle();
    expect(gateway.commands.single, startsWith('not_there v'));
  });

  testWidgets('en REPUESTOS sin decir cuál: se elige de lo que lleva',
      (tester) async {
    await pump(
      tester,
      partsJob('j1', unknown: true, lines: [
        {'id': 'p1', 'name': 'CADENA 1/2 X 3/32', 'stock': 4, 'quantity': 1},
        {'id': 'p2', 'name': 'PEDAL MTB RESINA', 'stock': 0, 'quantity': 2},
      ]),
    );
    expect(find.text('Qué repuesto falta'), findsOneWidget);
    expect(find.text('De este trabajo'), findsOneWidget);
    expect(find.text('El ERP tiene 4'), findsOneWidget);
    await captureFrame('repuesto-8-cual-falta');
    await tester.tap(find.text('Falta').last);
    await tester.pumpAndSettle();
    expect(forms.noted, ['PEDAL MTB RESINA p2 2.0']);

    await tester.enterText(
        find.byKey(const ValueKey('job-part-search')), 'pata claris');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('job-part-choice-words')),
      matching: find.text('Falta'),
    ));
    await tester.pumpAndSettle();
    expect(forms.noted.last, 'pata claris null 1.0');
    await tester.tap(find.text('Cambiar estado'));
    expect(toStatuses, 1);
  });

  testWidgets('a quien se le compraba ya no trae esa marca', (tester) async {
    final left = partsJob('j1', parts: [
      jobPart('v', 'VOLANTE RUTA / FIXI 1V 46/170MM', left: const {
        'supplier': 'Distribuidora Norte',
        'brand': 'Andina',
      }),
    ]);
    await pump(tester, left, now: DateTime.utc(2026, 11, 20, 15));
    expect(find.text('Distribuidora Norte'), findsOneWidget);
    expect(find.text('Ya no trae Andina'), findsOneWidget);
    // Pedírselo no sirve: se anota a quién se le pidió.
    expect(find.text('Pedirlo'), findsNothing);
    expect(find.text('Ya se pidió'), findsOneWidget);
    await captureFrame('repuesto-9-ya-no-trae');
    await pump(tester, left, touch: true, dark: true, textScale: 1.3);
    expect(find.text('Ya no trae Andina'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureFrame('repuesto-9-ya-no-trae-telefono-oscuro');
  });

  testWidgets('uno que nunca se ha comprado busca quién lo tiene',
      (tester) async {
    await pump(
      tester,
      partsJob('j1', parts: [
        jobPart('c', 'Una pata Claris', byHand: true, inCatalog: false),
      ]),
    );
    expect(find.text('Pedirlo'), findsNothing);
    await tester.tap(find.text('Ya se pidió'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(gateway.commands.single, 'ordered c {}');
    await tester.tap(find.text('Buscar quién lo tiene'));
    await tester.pumpAndSettle();
    expect(opened, ['/purchases/assistant?need=c&job=j1']);
  });
}
