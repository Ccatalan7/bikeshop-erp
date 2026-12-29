import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice_draft_seed.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/pages/supplier_box_page.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_controller.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_change_history_service.dart';
import '../support/fake_supplier_box_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Llegó la caja: se marca lo que viene y entra todo de una vez.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeSupplierBoxService service;
  final now = DateTime.utc(2026, 12, 17, 15);
  Object? formSeed;
  String? purchaseOpened;
  String? jobOpened;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FormDrafts.store = SharedPreferencesFormDraftStore();
    FormDrafts.currentUserId = () => 'persona-prueba';
    service = FakeSupplierBoxService();
    formSeed = null;
    purchaseOpened = null;
    jobOpened = null;
  });
  tearDown(() => FormDrafts.currentUserId = () => null);

  Future<void> pump(
    WidgetTester tester, {
    String order = FakeSupplierBoxService.first,
    Size size = const Size(1180, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller =
        SupplierBoxController(service: service, clock: () => now);
    addTearDown(controller.dispose);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(SupplierBoxPage.routeOf(order)),
              child: const Text('Abrir'),
            ),
          ),
        ),
        GoRoute(
          path: '${SupplierBoxPage.route}/:orderId',
          builder: (context, state) => SupplierBoxPage(
            orderId: state.pathParameters['orderId']!,
            controller: controller,
            includeWorkspaceShell: false,
          ),
        ),
        GoRoute(
          path: '/purchases/new',
          builder: (context, state) {
            formSeed = state.extra;
            return const Scaffold(body: Text('Formulario'));
          },
        ),
        GoRoute(
          path: '/taller/pegas/:id',
          builder: (context, state) {
            jobOpened = state.pathParameters['id'];
            return const Scaffold(body: Text('El trabajo'));
          },
        ),
        GoRoute(
          path: '/purchases/:id',
          builder: (context, state) {
            purchaseOpened = state.pathParameters['id'];
            return const Scaffold(body: Text('La compra'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Finder mark(String id) => find.byKey(ValueKey('box-mark-$id'));
  Finder count(String id) => find.byKey(ValueKey('box-count-$id'));
  Finder choose(String id) => find.byKey(ValueKey('box-choose-$id'));
  final save = find.byKey(const ValueKey('box-save'));
  final number = find.byKey(const ValueKey('box-number'));

  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    // El borrador se escribe un poco después.
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> write(WidgetTester tester, Finder target, String text) async {
    await tester.ensureVisible(target);
    await tester.enterText(target, text);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 450));
  }

  testWidgets('se marca lo que viene, se copia el papel y entra todo',
      (tester) async {
    await pump(tester);
    expect(find.textContaining('Caja de Repuestos Uno', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('0 de 3', findRichText: true), findsOneWidget);
    expect(find.text('Pedida el 10 de diciembre'), findsOneWidget);
    expect(find.text('62 unidades'), findsOneWidget);
    expect(find.text('Igual a lo pagado el 14 de diciembre'), findsOneWidget);
    await captureFrame('caja-escritorio');

    for (final id in ['l1', 'l2', 'l3']) {
      await press(tester, mark(id));
    }
    expect(find.textContaining('3 de 3', findRichText: true), findsOneWidget);
    await press(tester, choose('l3'));
    expect(find.text('CABLE CAMBIO SOLO 1.90MT M.T.B.'), findsWidgets);
    expect(find.text('50 unidades · \$109 neto cada una · código 10648'),
        findsOneWidget,
        reason: 'el precio ya trae el descuento del proveedor');
    await press(tester, find.text('Es éste'));
    expect(find.text('Piola de cambio MTB 1,90 m'), findsOneWidget);
    await write(tester, number, '676901');
    await press(tester, save);

    final sent = service.sent.single;
    expect(sent.order, FakeSupplierBoxService.first);
    expect(sent.lines, {
      'l1': (10, 10, 'p-camara-26'),
      'l2': (2, 2, 'p-cadena-9'),
      'l3': (50, 50, 'p-piola'),
    });
    expect(sent.paper,
        (number: '676901', on: DateTime.utc(2026, 12, 17), total: 43316));
    expect(find.text('Ingresada'), findsOneWidget);
    expect(find.textContaining('62 unidades en el taller', findRichText: true),
        findsOneWidget);
    expect(find.text('Factura 676901 · \$43.316 · pagada'), findsOneWidget);
    expect(find.text('Había −1'), findsOneWidget);
    expect(find.text('Cobradas que no venían'), findsNothing);
    expect(find.text('Esperaban esto'), findsOneWidget);
    await captureFrame('caja-ingresada');
    await press(tester, find.byKey(const ValueKey('box-job-trabajo-1')));
    expect(jobOpened, 'trabajo-1');
  });

  testWidgets('lo que falta se pregunta al ingresar, con su salida al lado',
      (tester) async {
    await pump(tester);
    await press(tester, mark('l1'));
    await write(tester, count('l2'), '1');
    expect(find.text('Pedidas 2'), findsOneWidget);
    await press(tester, save);
    expect(service.sent, isEmpty);
    expect(find.text('1 sin marcar'), findsOneWidget);
    expect(save, findsNothing);
    await captureFrame('caja-sin-marcar');

    await press(tester, find.byKey(const ValueKey('box-rest-came')));
    expect(find.text('Elegir producto · 1'), findsOneWidget,
        reason: 'sigue con lo próximo que falta, sin otro toque');
    await press(tester, save);
    expect(find.text('Puede ser'), findsOneWidget);
    await captureFrame('caja-elegir');
    await press(tester, find.text('Es éste'));

    await press(tester, save);
    expect(service.sent, isEmpty);
    expect(find.text('Sin número de factura'), findsOneWidget);
    await captureFrame('caja-papel');
    await press(tester, find.text('Ingresar igual'));
    expect(service.sent.single.paper.number, isNull);
    expect(service.sent.single.lines['l2'], (2, 1, 'p-cadena-9'),
        reason: 'si se pagó el pedido entero, la que falta la cobraron');
    expect(find.text('Cobradas que no venían'), findsOneWidget);
  });

  testWidgets('lo que no cobraron baja el total', (tester) async {
    await pump(tester);
    await write(tester, count('l2'), '1');
    expect(find.text('43.316'), findsOneWidget);
    await press(tester, find.text('No la cobraron'));
    // (10 × 1.500 + 9.500 + 50 × 120) × 0,91 × 1,19.
    expect(find.text('33.028'), findsOneWidget);
    // Lo que se pagó de más queda a favor (20261229020000).
    expect(
        find.text(
            '\$43.316 pagados el 14 de diciembre · quedan \$10.288 a favor'),
        findsOneWidget);
    await press(tester, find.text('La cobraron'));
    expect(find.text('43.316'), findsOneWidget);
  });

  testWidgets('el total del papel manda, y si está muy lejos pide otro toque',
      (tester) async {
    await pump(tester, order: FakeSupplierBoxService.second);
    expect(find.text('5551'), findsOneWidget,
        reason: 'el número llegó por correo');
    await press(tester, mark('m1'));
    final total = find.byKey(const ValueKey('box-total'));
    await write(tester, total, '119000');
    await press(tester, save);
    expect(service.sent, isEmpty);
    expect(find.text('Las líneas suman \$11.900'), findsOneWidget);
    await write(tester, total, '11305');
    expect(find.text('Las líneas suman \$11.900'), findsNothing);
    await press(tester, save);
    expect(service.sent.single.paper,
        (number: '5551', on: DateTime.utc(2026, 12, 15), total: 11305));
    expect(find.text('Factura 5551 · \$11.305 · por pagar'), findsOneWidget);
  });

  testWidgets('el total no nombra un IVA que no se cobra', (tester) async {
    await pump(tester, order: FakeSupplierBoxService.second);
    expect(find.text('Total con IVA'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final box = service.box2;
    service.box2 = SupplierBox(
        id: box.id,
        supplier: 'Importadora Tres',
        orderedAt: box.orderedAt,
        net: 10000,
        total: 10000,
        noTax: true,
        isReady: true,
        lines: box.lines);
    await pump(tester, order: FakeSupplierBoxService.second);
    expect(find.text('Total con IVA'), findsNothing);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('10.000'), findsOneWidget);
  });

  testWidgets('se busca en el catálogo, o entra como insumo sin ficha',
      (tester) async {
    await pump(tester);
    await press(tester, choose('l3'));
    await tester.enterText(
        find.byKey(const ValueKey('box-product-search')), 'aro 29');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Puede ser'), findsNothing);
    expect(find.text('Hay 3 · costaba \$1.600'), findsOneWidget);
    await captureFrame('caja-buscar');
    await tester.enterText(
        find.byKey(const ValueKey('box-product-search')), 'nada que ver');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('No está en el catálogo'), findsOneWidget);
    await press(tester, find.byKey(const ValueKey('box-product-loose')));
    expect(find.text('Insumo, sin ficha'), findsOneWidget);
    for (final id in ['l1', 'l2', 'l3']) {
      await press(tester, mark(id));
    }
    await write(tester, number, '1');
    await press(tester, save);
    expect(service.sent.single.lines['l3'], (50, 50, null));
  });

  testWidgets('una compra en línea dice qué se compró y qué trae cada paquete',
      (tester) async {
    await pump(tester, order: FakeSupplierBoxService.online);
    expect(find.text('Pedida el 13 de diciembre'), findsOneWidget);
    expect(find.text('MS-01B-4 Pairs · 6 paquetes de 4'), findsOneWidget);
    expect(find.text('Todavía en camino'), findsOneWidget,
        reason: 'la compra llega en dos bultos y uno falta');
    expect(find.text('La compra'), findsOneWidget);
    expect(find.text('Lo que dice el papel'), findsNothing);
    expect(find.text('Compra'), findsOneWidget);
    expect(find.text('AE131226'), findsWidgets);
    expect(find.text('Total'), findsOneWidget, reason: 'sin IVA aparte');
    await captureFrame('compra-en-linea');

    Future<void> look(String text) async {
      await tester.enterText(
          find.byKey(const ValueKey('box-product-search')), text);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await press(tester, find.text('Es éste'));
    }

    // Lo que no se había comprado: primero su producto…
    await press(tester, choose('a2'));
    expect(find.text('Bicycle brake caliper set'), findsWidgets);
    expect(find.text('Black · 2 paquetes a \$20.000'), findsOneWidget);
    await captureFrame('compra-en-linea-elegir');
    await look('Epsilon delantero');
    expect(service.packed.single.parts, [('p-freno-delantero', 1)]);
    expect(find.text('Freno de disco Epsilon delantero'), findsOneWidget);

    // … y como venía el juego, el otro.
    final photo = find.byKey(const ValueKey('box-photo-paquete-frenos-1-0'));
    await press(tester, photo);
    expect(find.text('En cada paquete'), findsOneWidget);
    expect(find.text('2 unidades · \$20.000 cada una'), findsOneWidget);
    await press(tester, find.byKey(const ValueKey('pack-add')));
    await look('Epsilon trasero');
    expect(find.text('2 unidades · \$10.000 cada una'), findsNWidgets(2),
        reason: 'el precio del juego va por mitades');
    await captureFrame('compra-en-linea-paquete');
    await press(tester, find.byKey(const ValueKey('pack-save')));
    expect(service.packed.last.parts,
        [('p-freno-delantero', 1), ('p-freno-trasero', 1)]);
    expect(find.text('Freno de disco Epsilon trasero'), findsOneWidget);

    for (final id in ['a1', 'paquete-frenos-2-0', 'paquete-frenos-2-1']) {
      await press(tester, mark(id));
    }
    await press(tester, save);
    final sent = service.sent.single;
    expect(sent.lines, {
      'a1': (24, 24, 'p-pastilla'),
      'paquete-frenos-2-0': (2, 2, 'p-freno-delantero'),
      'paquete-frenos-2-1': (2, 2, 'p-freno-trasero'),
    });
    expect(sent.paper,
        (number: 'AE131226', on: DateTime.utc(2026, 12, 13), total: 64000));
    expect(find.text('Compra AE131226 · \$64.000 · por pagar'), findsOneWidget);
    await captureFrame('compra-en-linea-ingresada');
  });

  testWidgets('lo que traía el paquete se corrige sin perder lo marcado',
      (tester) async {
    await pump(tester,
        order: FakeSupplierBoxService.online, size: const Size(393, 852));
    await press(tester, mark('a1'));
    IconData box(String id) => tester
        .widget<Icon>(
            find.descendant(of: mark(id), matching: find.byType(Icon)))
        .icon!;
    final marked = box('a1');
    expect(box('a2'), isNot(marked));
    await press(tester, find.byKey(const ValueKey('box-photo-a1')));
    expect(find.text('24 unidades · \$1.000 cada una'), findsOneWidget);
    await captureFrame('compra-en-linea-paquete-tel');
    await press(
        tester,
        find.descendant(
            of: find.byKey(const ValueKey('pack-units-0')),
            matching: find.byIcon(Icons.remove)));
    expect(find.text('18 unidades · \$1.333 cada una'), findsOneWidget);
    await press(tester, find.byKey(const ValueKey('pack-save')));
    expect(service.packed.single.line, 'a1');
    expect(service.packed.single.parts, [('p-pastilla', 3)]);
    expect(find.text('MS-01B-4 Pairs · 6 paquetes de 3'), findsOneWidget);
    expect(box('paquete-pastillas-1-0'), marked, reason: 'ya estaba marcada');

    service.packFailure = StateError('sin red');
    await press(
        tester, find.byKey(const ValueKey('box-photo-paquete-pastillas-1-0')));
    await press(tester, find.byKey(const ValueKey('pack-save')));
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('MS-01B-4 Pairs · 6 paquetes de 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo que reconoció Claude se confirma al marcarlo',
      (tester) async {
    final box = service.boxOnline;
    service.boxOnline = SupplierBox(
      id: box.id,
      supplier: box.supplier,
      ref: box.ref,
      orderedAt: box.orderedAt,
      arrivesOn: DateTime.utc(2026, 12, 18),
      net: box.net,
      total: box.total,
      noTax: true,
      isReady: true,
      lines: const [
        SupplierBoxLine(
          id: 'g1',
          description: 'Bicycle brake · Color: LF RR',
          quantity: 2,
          unit: 20000,
          product: FakeSupplierBoxService.front,
          variant: 'Color: LF RR',
          packs: 2,
          units: 1,
          pack: 'paquete-g1',
          isGuess: true,
        ),
        SupplierBoxLine(
          id: 'g2',
          description: 'Auriculares CNC · Color: 4444S',
          name: 'Juego de dirección Zeta 44/44 mm',
          quantity: 2,
          unit: 12000,
          variant: 'Color: 4444S',
          packs: 2,
          units: 1,
          pack: 'paquete-g2',
        ),
      ],
    );
    await pump(tester, order: FakeSupplierBoxService.online);
    expect(
        find.text('Pedida el 13 de diciembre · Llega mañana'), findsOneWidget);
    expect(find.text('Freno de disco Epsilon delantero'), findsOneWidget);
    expect(find.text('Por confirmar'), findsOneWidget);
    expect(find.text('Juego de dirección Zeta 44/44 mm'), findsOneWidget,
        reason: 'con el nombre del taller, no con el que tradujo AliExpress');
    expect(find.textContaining('Auriculares'), findsNothing);
    await captureFrame('compra-en-linea-por-confirmar');
    await press(tester, mark('g1'));
    expect(find.text('Por confirmar'), findsNothing);
    expect(find.text('LF RR'), findsOneWidget);
  });

  testWidgets('la foto dice qué producto es, y deja cambiarlo', (tester) async {
    await pump(tester);
    await press(tester, find.byKey(const ValueKey('box-photo-l1')));
    expect(find.text('CAMARA 26 X 1.95/2.20 A/V 48MM'), findsOneWidget,
        reason: 'como la escribió el proveedor');
    expect(find.text('Ahora'), findsOneWidget);
    await captureFrame('caja-cambiar');
    await tester.enterText(
        find.byKey(const ValueKey('box-product-search')), 'aro 29');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await press(tester, find.text('Es éste'));
    expect(find.text('Cámara Alfa aro 29 x 1.75-2.35 válvula auto 48 mm'),
        findsOneWidget);
    expect(find.text('Cámara Alfa aro 26 x 1.95-2.20 válvula auto 48 mm'),
        findsNothing);
  });

  testWidgets('la que ya entró lo dice, y la que no trae detalle va al papel',
      (tester) async {
    service.box1 = SupplierBox(
      id: FakeSupplierBoxService.first,
      supplier: 'Repuestos Uno',
      orderedAt: DateTime.utc(2026, 12, 10, 18),
      total: 43316,
      isReady: true,
      purchaseId: 'compra-9',
    );
    await pump(tester);
    expect(find.text('Ya está ingresada'), findsOneWidget);
    expect(save, findsNothing);
    await press(tester, find.byKey(const ValueKey('box-purchase')));
    expect(purchaseOpened, 'compra-9');
  });

  testWidgets('dice quién la ingresó, recién y después', (tester) async {
    final history = FakeChangeHistoryService(changes: {
      FakeSupplierBoxService.first: changesFrom([
        changeMap('received', now, actor: personActor('Beto Ejemplo')),
        changeMap('shipment', now.subtract(const Duration(days: 1)),
            what: 'delivered', actor: {'kind': 'supplier', 'source': 'mail'}),
      ]),
    });
    FakeChangeHistoryService.use(history, addTearDown);
    await pump(tester);
    expect(history.asked, isEmpty, reason: 'la que no ha entrado no pregunta');
    for (final id in ['l1', 'l2', 'l3']) {
      await press(tester, mark(id));
    }
    await press(tester, choose('l3'));
    await press(tester, find.text('Es éste'));
    await write(tester, number, '7');
    await press(tester, save);
    expect(find.text('Ingresada'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Ingresada, Beto,')), findsOneWidget);
    await captureFrame('caja-ingresada-por');

    service.box1 = SupplierBox(
      id: FakeSupplierBoxService.first,
      supplier: 'Repuestos Uno',
      orderedAt: DateTime.utc(2026, 12, 10, 18),
      total: 43316,
      isReady: true,
      purchaseId: 'compra-9',
    );
    await pump(tester, size: const Size(412, 860));
    expect(find.text('Ya está ingresada'), findsOneWidget);
    await press(
      tester,
      find.bySemanticsLabel(RegExp('^Ingresada, Beto,')),
    );
    expect(find.text('Beto'), findsOneWidget);
    await captureFrame('caja-ya-ingresada-por');
  });

  testWidgets('un pedido sin detalle abre el formulario con su proveedor',
      (tester) async {
    await pump(tester, order: FakeSupplierBoxService.bare);
    expect(find.text('Sin el detalle del pedido'), findsOneWidget);
    expect(find.text('Pedida el 9 de diciembre · \$59.000'), findsOneWidget);
    await press(tester, find.byKey(const ValueKey('box-form')));
    expect((formSeed! as PurchaseInvoiceDraftSeed).supplierId, 'proveedor-uno');
  });

  testWidgets('después sigue la otra caja, o se vuelve', (tester) async {
    await pump(tester);
    for (final id in ['l1', 'l2', 'l3']) {
      await press(tester, mark(id));
    }
    await press(tester, choose('l3'));
    await press(tester, find.text('Es éste'));
    await write(tester, number, '7');
    await press(tester, save);
    await press(tester, find.text('Seguir · Caja de Comercial Dos'));
    expect(service.opened,
        [FakeSupplierBoxService.first, FakeSupplierBoxService.second]);
    expect(find.textContaining('Caja de Comercial Dos', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('0 de 1', findRichText: true), findsOneWidget);
    await press(tester, mark('m1'));
    await press(tester, save);
    await press(tester, find.byKey(const ValueKey('box-done')));
    expect(find.text('Abrir'), findsOneWidget,
        reason: 'vuelve a quien la abrió');
  });

  testWidgets('si no se guarda, queda todo en la pantalla y en el equipo',
      (tester) async {
    await pump(tester, order: FakeSupplierBoxService.second);
    await press(tester, mark('m1'));
    service.saveFailure = const PostgrestException(
        message: 'supplier_order_number_used', code: '23505');
    await press(tester, save);
    expect(
        find.text('No se ingresó la caja: ese número ya está en otra compra de '
            'Comercial Dos'),
        findsOneWidget);
    await write(tester, number, '5552');
    expect(find.textContaining('No se ingresó'), findsNothing);
    service.saveFailure = null;
    await press(tester, save);
    expect(service.sent.last.paper.number, '5552');
    expect(find.text('Ingresada'), findsOneWidget);
  });

  testWidgets('si no se sabe quién esperaba, la caja entró igual',
      (tester) async {
    service.jobsFailure = StateError('sin red');
    await pump(tester, order: FakeSupplierBoxService.second);
    await press(tester, mark('m1'));
    await press(tester, save);
    expect(find.text('Ingresada'), findsOneWidget);
    expect(find.text('Esperaban esto'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('si no carga, se reintenta', (tester) async {
    service.readFailure = StateError('sin red');
    await pump(tester);
    expect(find.text('No cargó'), findsOneWidget);
    service.readFailure = null;
    await press(tester, find.text('Reintentar'));
    expect(find.text('Pedida el 10 de diciembre'), findsOneWidget);
  });

  testWidgets('lo que no facturaron se lee aparte, y no se marca ni se cuenta',
      (tester) async {
    service.box2 = SupplierBox(
      id: FakeSupplierBoxService.second,
      supplierId: 'proveedor-dos',
      supplier: 'Comercial Dos',
      orderedAt: DateTime.utc(2026, 12, 12, 18),
      net: 35500,
      total: 42245,
      isReady: true,
      documentNumber: '5551',
      documentOn: DateTime.utc(2026, 12, 15),
      lines: const [
        SupplierBoxLine(
            id: 'm1',
            code: '10011',
            description: 'CAMARA 26 A/V',
            quantity: 10,
            unit: 1500,
            product: FakeSupplierBoxService.tube26),
        SupplierBoxLine(
            id: 'm2',
            code: '10012',
            description: 'CADENA 9 VEL 116L',
            quantity: 2,
            unit: 10250,
            product: FakeSupplierBoxService.chain),
      ],
      unbilled: const [
        (
          name: 'Cámara Alfa aro 29 x 1.75-2.35 válvula auto 48 mm',
          quantity: 4
        ),
        (name: 'Piola de cambio MTB 1,90 m', quantity: 1),
      ],
    );
    await pump(tester, order: FakeSupplierBoxService.second);
    expect(find.text('No facturado'), findsOneWidget);
    expect(find.text('5 unidades'), findsOneWidget);
    expect(find.text('12 unidades'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsNWidgets(2));
    await captureFrame('caja-no-facturado');
    await press(tester, mark('m1'));
    await press(tester, mark('m2'));
    await press(tester, save);
    expect(service.sent.single.lines.keys, ['m1', 'm2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo que no facturaron, en el teléfono y en oscuro',
      (tester) async {
    service.box2 = SupplierBox(
      id: FakeSupplierBoxService.second,
      supplier: 'Comercial Dos',
      orderedAt: DateTime.utc(2026, 12, 12, 18),
      net: 15000,
      total: 17850,
      isReady: true,
      lines: const [
        SupplierBoxLine(
            id: 'm1',
            description: 'CAMARA 26 A/V',
            quantity: 10,
            unit: 1500,
            product: FakeSupplierBoxService.tube26),
      ],
      unbilled: const [
        (
          name: 'Cámara Alfa aro 29 x 1.75-2.35 válvula auto 48 mm',
          quantity: 4
        ),
        (name: 'Piola de cambio MTB 1,90 m', quantity: 1),
      ],
    );
    await pump(tester,
        order: FakeSupplierBoxService.second,
        size: const Size(393, 852),
        brightness: Brightness.dark);
    await captureFrame('caja-no-facturado-tel');
    expect(find.text('No facturado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo que debía de antes se marca si viene en esta caja',
      (tester) async {
    final before = SupplierDuesService.shared;
    final gateway = FakeSupplierDuesGateway([
      dueMoney('plata'),
      duePiece('biela', 'Biela izquierda'),
    ]);
    SupplierDuesService.shared = SupplierDuesService(gateway: gateway);
    addTearDown(() => SupplierDuesService.shared = before);
    final box = service.box2;
    service.box2 = SupplierBox(
      id: box.id,
      supplierId: 'norte',
      supplier: 'Distribuidora Norte',
      orderedAt: box.orderedAt,
      arrivedAt: DateTime.utc(2026, 12, 16, 15),
      net: 10000,
      total: 11900,
      isReady: true,
      documentNumber: '5551',
      documentOn: box.documentOn,
      paid: (on: DateTime.utc(2026, 12, 14), amount: 5900),
      lines: box.lines,
      dues: SupplierDue.listFrom(gateway.rows),
    );
    await pump(tester, order: FakeSupplierBoxService.second);
    expect(find.text('Pendiente de antes'), findsOneWidget);
    expect(find.text('1 biela izquierda'), findsOneWidget);
    expect(find.text('Factura 9002 · 5 dic'), findsOneWidget);
    expect(find.text('\$5.900 pagados el 14 de diciembre + \$6.000 a favor'),
        findsOneWidget);
    await captureFrame('caja-debia');
    await press(tester, find.byKey(const ValueKey('box-due-biela')));
    expect(gateway.ended, ['biela arrived']);
    expect(find.text('Llegó'), findsOneWidget);
    await captureFrame('caja-debia-llego');
    await press(tester, find.byKey(const ValueKey('box-due-undo-biela')));
    expect(gateway.ended.last, 'biela open');
    expect(find.byKey(const ValueKey('box-due-biela')), findsOneWidget);
    // Sin red, la caja sigue y la pieza también.
    gateway.failure = StateError('sin red');
    await press(tester, find.byKey(const ValueKey('box-due-biela')));
    expect(find.text('No se guardó'), findsOneWidget);
    await press(tester, mark('m1'));
    await press(tester, save);
    expect(service.sent.single.order, FakeSupplierBoxService.second);
  });

  testWidgets('en el teléfono el botón va al pie y el papel debajo',
      (tester) async {
    await pump(tester, size: const Size(393, 852));
    await captureFrame('caja-tel');
    await write(tester, count('l1'), '7');
    await captureFrame('caja-tel-falta');
    expect(tester.getSize(mark('l1')), const Size(48, 48));
    expect(tester.getBottomLeft(save).dy, greaterThan(800));
    await press(tester, save);
    expect(find.text('2 sin marcar'), findsOneWidget);
    await captureFrame('caja-tel-sin-marcar');
    await press(tester, find.byKey(const ValueKey('box-rest-came')));
    await press(tester, save);
    await captureFrame('caja-tel-elegir');
    await press(tester, find.text('Es éste'));
    await press(tester, save);
    await captureFrame('caja-tel-papel');
    await press(tester, save);
    await captureFrame('caja-tel-ingresada');
    expect(tester.takeException(), isNull);
  });

  testWidgets('con letra grande y en oscuro no se corta', (tester) async {
    await pump(tester,
        size: const Size(360, 780),
        brightness: Brightness.dark,
        textScale: 1.6);
    await write(tester, count('l1'), '7');
    await captureFrame('caja-grande');
    await press(tester, choose('l3'));
    expect(tester.takeException(), isNull);
    await press(tester, find.byKey(const ValueKey('box-product-close')));
    await press(tester, save);
    expect(tester.takeException(), isNull);
  });

  testWidgets('en oscuro', (tester) async {
    await pump(tester, brightness: Brightness.dark);
    await press(tester, mark('l1'));
    await write(tester, count('l2'), '0');
    await press(tester, save);
    await captureFrame('caja-oscuro');
    expect(
        tester
            .widget<Icon>(
                find.descendant(of: mark('l2'), matching: find.byType(Icon)))
            .icon,
        Icons.indeterminate_check_box_outlined);
  });
}
