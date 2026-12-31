import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_list_header.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:vinabike_erp/modules/inventory/models/brand_models.dart';
import 'package:vinabike_erp/modules/inventory/models/catalog_page.dart';
import 'package:vinabike_erp/modules/inventory/models/category_models.dart';
import 'package:vinabike_erp/modules/inventory/models/inventory_models.dart';
import 'package:vinabike_erp/modules/inventory/pages/product_list_page.dart';
import 'package:vinabike_erp/modules/inventory/services/brand_service.dart';
import 'package:vinabike_erp/modules/inventory/services/category_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_phone_list.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/models/supplier.dart';
import 'package:vinabike_erp/shared/services/barcode_scanner_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_more_menu.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

class _Database extends Fake implements DatabaseService {}

class _Tenant extends Fake implements TenantService {}

class _Categories extends Fake with ChangeNotifier implements CategoryService {
  @override
  List<Category> get cachedCategories => const [];

  @override
  Future<List<Category>> getCategories({
    String? searchTerm,
    bool? activeOnly,
    bool forceRefresh = false,
  }) async =>
      const [];
}

class _Brands extends Fake with ChangeNotifier implements BrandService {
  @override
  Future<List<ProductBrand>> getBrands({
    String? searchTerm,
    bool? activeOnly,
    bool forceRefresh = false,
  }) async =>
      const [];
}

class _Purchases extends Fake with ChangeNotifier implements PurchaseService {
  @override
  Future<List<Supplier>> getSuppliers({
    bool forceRefresh = false,
    bool activeOnly = false,
  }) async =>
      const [];
}

Product _row(int n, String label) => Product(
      id: 'row-$n',
      tenantId: 't',
      name: '$label $n',
      sku: 'P-$n',
      cost: 1,
      price: 2,
      inventoryQty: 3,
    );

class _Request {
  _Request(this.query, this.page);
  final CatalogQuery query;
  final int page;
  final result = Completer<CatalogPage>();

  Future<void> reply(WidgetTester tester,
      {String label = 'Fila', int total = 103}) async {
    final offset = (page - 1) * CatalogQuery.size;
    result.complete(CatalogPage(
      page: page,
      total: total,
      rows: [
        for (var i = offset; i < total && i < offset + CatalogQuery.size; i++)
          _row(i + 1, label),
      ],
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }
}

// Retain the real saved state and external-search behavior. Control only the
// boundary where queries leave the device and table notifications arrive.
class _Inventory extends InventoryService {
  _Inventory() : super(_Database(), _Tenant());

  final requests = <_Request>[];
  final changes = StreamController<String>.broadcast(sync: true);
  final selections = <CatalogQuery>[];
  int fullReads = 0;

  @override
  Stream<String> watchCatalog() => changes.stream;

  @override
  Future<CatalogPage> getCatalogPage(CatalogQuery query, {required int page}) {
    final request = _Request(query, page);
    requests.add(request);
    return request.result.future;
  }

  @override
  Future<List<Product>> getProductsForList({bool forceRefresh = false}) async {
    fullReads++;
    return [_row(1, 'Respaldo')];
  }

  @override
  Future<Set<String>> getCatalogIds(CatalogQuery query) async {
    selections.add(query);
    return {for (var i = 1; i <= 103; i++) 'row-$i'};
  }

  @override
  void dispose() {
    changes.close();
    super.dispose();
  }
}

Future<_Inventory> _open(
  WidgetTester tester, {
  bool phone = false,
  Size? size,
  Brightness brightness = Brightness.light,
  ValueNotifier<int>? tab,
  _Inventory? inventory,

  /// La página entera, con la barra del ERP.
  bool shell = false,
  double text = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize =
      size ?? (phone ? const Size(412, 915) : const Size(1720, 1000));
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final service = inventory ?? _Inventory();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<InventoryService>(create: (_) => service),
      ChangeNotifierProvider<CategoryService>(create: (_) => _Categories()),
      ChangeNotifierProvider<BrandService>(create: (_) => _Brands()),
      ChangeNotifierProvider<PurchaseService>(create: (_) => _Purchases()),
      ChangeNotifierProvider(create: (_) => BarcodeScannerService()),
      if (shell) ...[
        ChangeNotifierProvider(create: (_) => NavigationService()),
        ChangeNotifierProvider(
            create: (_) => WorkspaceManager(sessionIdentity: 'productos')),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
      ],
    ],
    child: MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike, brightness: brightness),
      builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: app!),
      home: shell
          ? const ProductListPage()
          : Scaffold(
              body: tab == null
                  ? const ProductListPage(embedded: true)
                  : ValueListenableBuilder<int>(
                      valueListenable: tab,
                      builder: (_, index, __) => IndexedStack(
                              index: index,
                              sizing: StackFit.expand,
                              children: const [
                                ProductListPage(embedded: true),
                                SizedBox.expand(),
                              ]))),
    ),
  ));
  await tester.pump();
  expect(service.fullReads, 0);
  return service;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'test');
    await loadRealFonts();
    await prepareFrameCapture();
  });

  final field = find.byKey(const ValueKey('inventory-search-field'));

  testWidgets(
      '200 avisos de una importación hacen una lectura al empezar y una al terminar',
      (tester) async {
    final inventory = await _open(tester);
    await inventory.requests.single.reply(tester);
    inventory.changes.add('products');
    expect(inventory.requests, hasLength(2));
    await inventory.requests.last.reply(tester, label: 'Primera');
    for (var i = 1; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      inventory.changes.add('products');
    }
    await tester.pump(const Duration(milliseconds: 1900));
    expect(inventory.requests, hasLength(2));
    await tester.pump(const Duration(milliseconds: 100));
    expect(inventory.requests, hasLength(3));
    await inventory.requests.last.reply(tester, label: 'Última');
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Última 1'), findsOneWidget);
    expect(inventory.requests, hasLength(3));
  });

  testWidgets(
      'una lectura lenta termina antes de repetir por avisos posteriores',
      (tester) async {
    final inventory = await _open(tester);
    await inventory.requests.single.reply(tester);
    inventory.changes
      ..add('products')
      ..add('product_set_components');
    await tester.pump(const Duration(seconds: 4));
    expect(inventory.requests, hasLength(2));
    await inventory.requests.last.reply(tester);
    expect(inventory.requests, hasLength(3));
    await inventory.requests.last.reply(tester, label: 'Final');
    expect(find.text('Final 1'), findsOneWidget);
  });

  testWidgets(
      'una pestaña oculta no lee al crearse ni al recibir avisos y al volver actualiza una vez',
      (tester) async {
    final tab = ValueNotifier(1);
    addTearDown(tab.dispose);
    final inventory = await _open(tester, tab: tab);
    expect(inventory.requests, isEmpty);
    tab.value = 0;
    await tester.pump();
    await inventory.requests.single.reply(tester);
    await tester.enterText(field, 'cámara');
    tab.value = 1;
    await tester.pump();
    for (var i = 0; i < 200; i++) {
      inventory.changes.add('products');
    }
    await tester.pump(const Duration(seconds: 6));
    expect(inventory.requests, hasLength(1));
    tab.value = 0;
    await tester.pump();
    expect(inventory.requests, hasLength(2));
    expect(inventory.requests.last.query.search, 'cámara');
    await inventory.requests.last.reply(tester, label: 'Nueva');
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Nueva 1'), findsOneWidget);
    expect(inventory.requests, hasLength(2));
    tab.value = 1;
    await tester.pump();
    tab.value = 0;
    await tester.pump();
    expect(inventory.requests, hasLength(2));
  });

  testWidgets(
      'ocultar mientras llega un error aplaza también el respaldo y los avisos',
      (tester) async {
    final tab = ValueNotifier(0);
    addTearDown(tab.dispose);
    final inventory = await _open(tester, tab: tab);
    await inventory.requests.single.reply(tester);
    inventory.changes.add('products');
    inventory.changes.add('products');
    expect(inventory.requests, hasLength(2));
    tab.value = 1;
    await tester.pump();
    inventory.requests.last.result.completeError(StateError('RPC antigua'));
    await tester.pump(const Duration(seconds: 5));
    expect(inventory.requests, hasLength(2));
    expect(inventory.fullReads, 0);
    tab.value = 0;
    await tester.pump();
    expect(inventory.requests, hasLength(3));
    await inventory.requests.last.reply(tester, label: 'Reciente');
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Reciente 1'), findsOneWidget);
    expect(inventory.requests, hasLength(3));
  });

  testWidgets(
      'la tabla pide sólo la página visible y agrupa avisos sin perder la selección',
      (tester) async {
    final inventory = await _open(tester);
    expect(inventory.requests.single.page, 1);
    await inventory.requests.single.reply(tester);
    expect(find.text('Fila 1'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(inventory.selections, isEmpty);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    expect(inventory.requests.map((r) => r.page), [1, 2]);
    await inventory.requests.last.reply(tester);
    expect(find.text('Fila 101'), findsOneWidget);
    expect(find.text('Fila 1'), findsNothing);
    final firstRow = find.byType(Checkbox).at(1);
    await tester.tap(firstRow);
    await tester.pump();
    expect(tester.widget<Checkbox>(firstRow).value, isTrue);

    inventory.changes
      ..add('products')
      ..add('product_set_components');
    await tester.pump(const Duration(milliseconds: 150));
    expect(inventory.requests.map((r) => r.page), [1, 2, 2]);
    await inventory.requests.last.reply(tester, label: 'Actualizada');
    expect(find.text('Actualizada 101'), findsOneWidget);
    expect(tester.widget<Checkbox>(firstRow).value, isTrue);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(inventory.fullReads, 0);
  });

  testWidgets(
      'se conserva la tabla y una respuesta vieja nunca pisa la búsqueda nueva',
      (tester) async {
    final inventory = await _open(tester);
    await inventory.requests.single.reply(tester);
    await tester.enterText(field, 'p');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'pi');
    await tester.pump(const Duration(milliseconds: 100));
    expect(inventory.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 140));
    final lateRequest = inventory.requests.last;
    expect(lateRequest.query.search, 'pi');
    await tester.enterText(field, 'piñón');
    await tester.pump(const Duration(milliseconds: 240));
    expect(inventory.requests.map((r) => r.query.search), ['', 'pi', 'piñón']);
    expect(find.text('Fila 1'), findsOneWidget);

    await inventory.requests.last.reply(tester, label: 'Vigente', total: 1);
    await lateRequest.reply(tester, label: 'Anterior', total: 1);
    expect(find.text('Vigente 1'), findsOneWidget);
    expect(find.text('Anterior 1'), findsNothing);
    inventory.changes.add('products');
    await tester.pump(const Duration(milliseconds: 150));
    expect(inventory.requests, hasLength(4));
    expect(inventory.requests.last.query.search, 'piñón');
    await inventory.requests.last.reply(tester, label: 'Nueva', total: 1);
    expect(tester.widget<TextField>(field).controller!.text, 'piñón');
    expect(find.text('Nueva 1'), findsOneWidget);
    expect(inventory.fullReads, 0);
  });

  testWidgets(
      'marcar todo pide los identificadores del filtro, incluidas las filas de otra página',
      (tester) async {
    final service = _Inventory()
      ..saveListState(searchTerm: 'filtro', currentPage: 2);
    final inventory = await _open(tester, inventory: service);
    expect(inventory.requests.single.page, 2);
    expect(inventory.requests.single.query.search, 'filtro');
    await inventory.requests.single.reply(tester);
    expect(inventory.selections, isEmpty);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    await tester.pump();
    expect(inventory.selections.single.search, 'filtro');
    expect(find.textContaining('103 seleccionados'), findsOneWidget);
    expect(inventory.fullReads, 0);
  });

  testWidgets(
      'en teléfono el desplazamiento añade la siguiente página sin perder la primera',
      (tester) async {
    final inventory = await _open(tester, phone: true);
    await inventory.requests.single.reply(tester);
    expect(find.text('Fila 1'), findsOneWidget);
    expect(inventory.requests, hasLength(1));
    final list = find
        .byKey(const PageStorageKey<String>('inventory-compact-product-list'));
    final controller = tester.widget<ListView>(list).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(inventory.requests.map((r) => r.page), [1, 2]);
    await inventory.requests.last.reply(tester);
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('Fila 103'), findsOneWidget);
    controller.jumpTo(0);
    await tester.pump();
    expect(find.text('Fila 1'), findsOneWidget);
    expect(inventory.requests, hasLength(2));
    expect(inventory.fullReads, 0);
  });

  testWidgets(
      'al volver en teléfono se pide la página guardada y al buscar se vuelve arriba',
      (tester) async {
    final service = _Inventory()
      ..saveListState(currentPage: 2, scrollOffset: 12800);
    final inventory = await _open(tester, phone: true, inventory: service);
    expect(inventory.requests.single.page, 2);
    await inventory.requests.single.reply(tester, total: 300);
    await tester.pumpAndSettle();
    final list = find
        .byKey(const PageStorageKey<String>('inventory-compact-product-list'));
    final controller = tester.widget<ListView>(list).controller!;
    expect(controller.offset, greaterThan(0));
    expect(inventory.requests, hasLength(1));
    await tester.enterText(find.byType(TextField).first, 'rueda');
    await tester.pump(const Duration(milliseconds: 250));
    expect(inventory.requests.last.query.search, 'rueda');
    expect(inventory.requests.last.page, 1);
    await inventory.requests.last.reply(tester, label: 'Rueda', total: 230);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(find.text('Rueda 1'), findsOneWidget);
    expect(inventory.requests, hasLength(2));
  });

  testWidgets(
      'el pie de filtros en teléfono recibe el total sin cerrar el panel',
      (tester) async {
    final inventory = await _open(tester, phone: true);
    await inventory.requests.single.reply(tester);
    await tester.tap(find.byKey(const ValueKey('inventory-compact-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Ver 103 productos'), findsOneWidget);
    await tester.tap(find.text('Bajo'));
    await tester.pump();
    expect(inventory.requests.last.query.stock, StockFilter.lowStock);
    await inventory.requests.last.reply(tester, total: 4);
    await tester.pumpAndSettle();
    expect(find.text('Ver 4 productos'), findsOneWidget);
    expect(inventory.fullReads, 0);
  });

  testWidgets('la cuadrícula pide las fichas de la parte que se ve',
      (tester) async {
    final service = _Inventory()..saveListState(cards: true);
    final inventory = await _open(tester, inventory: service);
    await inventory.requests.single.reply(tester, total: 5000);
    final controller =
        tester.widget<GridView>(find.byType(GridView)).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(inventory.requests.map((r) => r.page), [1, 50]);
    await inventory.requests.last.reply(tester, total: 5000);
    await tester.pumpAndSettle();
    expect(find.text('Fila 5000'), findsOneWidget);
    expect(inventory.fullReads, 0);
  });

  testWidgets('si falta la función se puede seguir buscando en la copia local',
      (tester) async {
    final inventory = await _open(tester);
    inventory.requests.single.result.completeError(StateError('RPC ausente'));
    await tester.pump();
    await tester.pump();
    expect(inventory.fullReads, 1);
    expect(find.text('Respaldo 1'), findsOneWidget);
  });

  final filters = find.byKey(const ValueKey('product-list-filters'));
  final more = find.byKey(const ValueKey('product-list-more'));

  for (final brightness in Brightness.values) {
    testWidgets(
        'arriba van buscar, filtrar, crear y «⋯»; el resto adentro · ${brightness.name}',
        (tester) async {
      final inventory = await _open(tester,
          size: const Size(1104, 760), brightness: brightness);
      await inventory.requests.single.reply(tester, label: 'Cámara');
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(find.text('Nuevo producto'), findsOneWidget);
      for (final hidden in const [
        'Importar',
        'Creación masiva',
        'Columnas',
        'Marca'
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      await captureFrame('productos-1-computador-${brightness.name}');

      await tester.tap(more);
      await tester.pumpAndSettle();
      for (final action in const [
        'Importar un archivo',
        'Crear varios',
        'Editar varios',
        'Columnas',
        'Ver en tarjetas',
        'Lector de códigos',
      ]) {
        expect(find.text(action), findsOneWidget, reason: action);
      }
      await captureFrame('productos-2-opciones-${brightness.name}');
      await tester.tapAt(const Offset(5, 700));
      await tester.pumpAndSettle();

      await tester.tap(filters);
      await tester.pumpAndSettle();
      expect(find.text('Marca'), findsOneWidget);
      await captureFrame('productos-3-filtros-${brightness.name}');
      await tester.tap(filters);
      await tester.pumpAndSettle();
      expect(find.text('Marca'), findsNothing);
    });
  }

  testWidgets('con un panel abierto al lado no se corta nada', (tester) async {
    final inventory = await _open(tester, size: const Size(920, 760));
    await inventory.requests.single.reply(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final width in const [560.0, 700.0]) {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(
              preset: AppearancePresets.vinabike, brightness: Brightness.light),
          home: Scaffold(
              body: Center(
                  child: SizedBox(
                      width: width,
                      child: ProductListHeader(
                        title: 'Productos',
                        count: '1.734 · \$4.577.154 en bodega',
                        search: const TextField(),
                        filters: 2,
                        showsFilters: true,
                        onFilters: null,
                        newLabel: 'Nuevo producto',
                        onNew: () {},
                        more: [VbMoreAction('Columnas', () {})],
                      ))))));
      expect(tester.takeException(), isNull, reason: '$width');
      expect(find.text('Filtros · 2'), findsOneWidget);
    }
  });

  testWidgets('con el interruptor apagado sale el encabezado de siempre',
      (tester) async {
    NewScreens.showsNew = false;
    addTearDown(() => NewScreens.showsNew = true);
    final inventory = await _open(tester);
    await inventory.requests.single.reply(tester);
    await tester.pumpAndSettle();
    expect(find.text('Edición masiva'), findsOneWidget);
    expect(more, findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'en un teléfono el primer producto queda bajo la barra · ${brightness.name}',
        (tester) async {
      final inventory = await _open(tester,
          shell: true, size: const Size(384, 832), brightness: brightness);
      await inventory.requests.single.reply(tester, label: 'Cámara');
      await tester.pumpAndSettle();
      // Eran cinco franjas: empezaba a los 394 de 832.
      final first = tester.getTopLeft(find.byType(ProductPhoneRow).first).dy;
      expect(first, lessThan(130));
      expect(find.byType(ProductPhoneRow), findsAtLeast(6));
      expect(find.text('Viñabike ERP'), findsNothing);
      expect(find.text('Productos'), findsOneWidget);
      expect(find.text('103'), findsOneWidget);
      expect(find.text('3 en stock'), findsAtLeast(6));
      await captureFrame('productos-4-telefono-${brightness.name}');

      // Tocar la fila la abre: no hay otro botón que haga lo mismo.
      expect(
          find.descendant(
              of: find.byType(ProductPhoneRow).first,
              matching: find.byType(IconButton)),
          findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Importar un archivo'), findsOneWidget);
      expect(find.text('Columnas'), findsNothing);
      await captureFrame('productos-5-telefono-opciones-${brightness.name}');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('en un teléfono se ve qué se filtró y se quita ahí mismo',
      (tester) async {
    final inventory =
        await _open(tester, shell: true, size: const Size(384, 832));
    await inventory.requests.single.reply(tester);
    await tester.pumpAndSettle();
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bajo'));
    await tester.pump();
    await inventory.requests.last.reply(tester, total: 4);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver 4 productos'));
    await tester.pumpAndSettle();
    expect(find.text('1 filtro'), findsOneWidget);
    await captureFrame('productos-6-telefono-filtrado-light');
    await tester.tap(find.text('Quitar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(inventory.requests.last.query.stock, StockFilter.all);
    await inventory.requests.last.reply(tester);
    await tester.pumpAndSettle();
    expect(find.text('1 filtro'), findsNothing);
  });

  testWidgets('con letra grande una fila del teléfono no corta el precio',
      (tester) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final text in const [1.0, 1.3, 1.6]) {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: Brightness.light),
        builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: app!),
        home: Scaffold(
            body: ListView(children: [
          ProductPhoneRow(
            name: 'Cadena de once velocidades con un nombre muy largo',
            about: 'SKU-0001 · Marca · Cadenas',
            photo: const ColoredBox(color: Color(0xFFE7EEF7)),
            price: r'$124.990',
            stock: '12 + parcial',
            cost: r'$87.450',
            onOpen: () {},
            more: [VbMoreAction('Abrir ficha', () {})],
          ),
        ])),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$text');
      for (final said in const [
        r'$124.990',
        '12 + parcial',
        r'Costo $87.450'
      ]) {
        expect(find.text(said), findsOneWidget, reason: '$said · $text');
        expect(tester.getRect(find.text(said)).right, lessThanOrEqualTo(360));
      }
    }
  });
}
