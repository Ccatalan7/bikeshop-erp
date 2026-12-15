import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_model_draft.dart';
import 'package:vinabike_erp/modules/inventory/models/product_size_guide.dart';
import 'package:vinabike_erp/modules/inventory/services/product_model_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_model_section.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// «Modelo y variantes» en la ficha del producto (20261120230000): se lee y
/// se arma en la misma sección, sin diálogos; al agrupar, los nombres
/// sugieren el modelo, el color y la talla.
class _FakeService implements ProductModelService {
  _FakeService({this.model, this.candidateList = const []});

  ProductModel? model;
  List<ProductModelCandidate> candidateList;
  ProductModelDraft? saved;
  Object? failSave;
  String? deleted;
  ProductSizeGuideDraft? savedGuide;
  ProductModel? modelAfterGuide;
  Object? failGuide;

  @override
  Future<ProductModel?> fetchForProduct(String productId) async => model;

  @override
  Future<List<ProductModelCandidate>> candidates(
    String productId, {
    String? query,
    int limit = 12,
  }) async =>
      [
        for (final candidate in candidateList)
          if ((query ?? '').isEmpty ||
              candidate.name.toLowerCase().contains(query!.toLowerCase()))
            candidate,
      ];

  @override
  Future<ProductModel?> save(ProductModelDraft draft) async {
    final failure = failSave;
    if (failure != null) throw failure;
    saved = draft;
    return ProductModel(
      id: draft.id ?? 'm-new',
      name: draft.name,
      axes: draft.axes,
      members: draft.members,
      updatedAt: '2026-11-20T23:30:00+00:00',
    );
  }

  @override
  Future<({ProductModel? model, List<ProductSheetChange> sheets})>
      saveSizeGuide(ProductModel model, ProductSizeGuideDraft draft) async {
    final failure = failGuide;
    if (failure != null) throw failure;
    savedGuide = draft;
    return (
      model: modelAfterGuide ?? model,
      sheets: const [
        ProductSheetChange(productId: 'b', revisionBefore: 1, revisionAfter: 3),
      ],
    );
  }

  @override
  Future<void> delete(String modelId) async => deleted = modelId;
}

const _self = ProductModelMember(
  productId: 'b',
  name: 'Rodillera Leatt 3DF 5.0 Blanco/Negro S/M',
  sku: '6009699059461',
  price: 65990,
  stock: 0,
  onWebsite: true,
  options: {},
);

ProductModelCandidate _candidate(String id, String name, {String? taken}) =>
    ProductModelCandidate(
      productId: id,
      name: name,
      sku: 'SKU-$id',
      price: 65990,
      modelId: taken == null ? null : 'other',
      modelName: taken,
    );

Future<void> _pump(
  WidgetTester tester,
  _FakeService service, {
  List<String>? opened,
  List<ProductSheetChange>? sheets,
  Brightness brightness = Brightness.light,
  double width = 1100,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ProductModelSection(
            product: _self,
            service: service,
            onOpenProduct: (id) => opened?.add(id),
            onSheetsChanged: (changes) => sheets?.addAll(changes),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a loose product offers to group its sizes and colors', (
    tester,
  ) async {
    final service = _FakeService(
      candidateList: [
        _candidate('a', 'Rodillera Leatt 3DF 5.0 Blanco/Negro L/XL'),
        _candidate('c', 'Rodillera Leatt 3DF 5.0 Blanco/Negro XXL'),
        _candidate('d', 'Rodillera Leatt 3DF 5.0 Negra XXL'),
        _candidate('x', 'Rodillera Leatt AirFlex Pro Negra XL',
            taken: 'Rodillera Leatt AirFlex Pro Negra'),
      ],
    );
    await _pump(tester, service);

    expect(find.text('Agrupar tallas y colores'), findsOneWidget);
    await tester.tap(find.text('Agrupar tallas y colores'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Parecidos por nombre'), findsOneWidget);
    expect(
        find.textContaining('Ya está en «Rodillera Leatt AirFlex Pro Negra»'),
        findsOneWidget);
    expect(find.text('Crear modelo'), findsOneWidget);

    for (final name in const [
      'Rodillera Leatt 3DF 5.0 Blanco/Negro L/XL',
      'Rodillera Leatt 3DF 5.0 Blanco/Negro XXL',
      'Rodillera Leatt 3DF 5.0 Negra XXL',
    ]) {
      final row = find.ancestor(
        of: find.text(name),
        matching: find.byType(Row),
      );
      await tester
          .tap(find.descendant(of: row.first, matching: find.text('Agregar')));
      await tester.pumpAndSettle();
    }

    // Los nombres armaron el modelo solos.
    final name = tester.widget<TextField>(
      find.byKey(const ValueKey('product-model-name')),
    );
    expect(name.controller!.text, 'Rodillera Leatt 3DF 5.0');
    expect(find.text('Color'), findsWidgets);
    expect(find.text('Talla'), findsWidgets);

    await tester.tap(find.text('Crear modelo'));
    await tester.pumpAndSettle();

    final saved = service.saved!;
    expect(saved.name, 'Rodillera Leatt 3DF 5.0');
    expect([for (final m in saved.members) m.productId], ['b', 'a', 'c', 'd']);
    expect(
        saved.members.first.options, {'Color': 'Blanco/Negro', 'Talla': 'S/M'});
    // Guardado, la sección vuelve a leerse con sus variantes.
    expect(find.text('Rodillera Leatt 3DF 5.0'), findsOneWidget);
    expect(find.text('Esta ficha'), findsOneWidget);
    expect(find.textContaining('2 colores · 3 tallas'), findsOneWidget);
  });

  testWidgets('a grouped product lists its variants and opens the others', (
    tester,
  ) async {
    final opened = <String>[];
    final service = _FakeService(
      model: const ProductModel(
        id: 'm1',
        name: 'Rodillera Leatt 3DF 5.0',
        updatedAt: '2026-11-20T23:10:00+00:00',
        axes: [
          ProductModelAxis(name: 'Color', values: ['Blanco/Negro', 'Negra']),
          ProductModelAxis(name: 'Talla', values: ['S/M', 'XXL']),
        ],
        members: [
          ProductModelMember(
            productId: 'b',
            name: 'Rodillera Leatt 3DF 5.0 Blanco/Negro S/M',
            options: {'Color': 'Blanco/Negro', 'Talla': 'S/M'},
            onWebsite: true,
          ),
          ProductModelMember(
            productId: 'd',
            name: 'Rodillera Leatt 3DF 5.0 Negra XXL',
            options: {'Color': 'Negra', 'Talla': 'XXL'},
            stock: 2,
          ),
        ],
      ),
    );
    await _pump(tester, service, opened: opened);

    expect(find.text('Blanco/Negro · S/M'), findsOneWidget);
    expect(find.text('Esta ficha'), findsOneWidget);
    expect(find.textContaining('Fuera de la tienda'), findsOneWidget);
    await tester.tap(find.text('Negra · XXL'));
    expect(opened, ['d']);

    // Editar pone la misma sección en edición; un error se dice en palabras
    // del taller y no se pierde lo editado.
    await tester.tap(find.text('Editar'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    service.failSave = const ProductModelException(
      'product_model_stale',
      'Otra persona cambió este modelo mientras lo editabas. Vuelve a '
          'abrirlo para ver lo último.',
    );
    await tester.tap(find.text('Guardar modelo'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Otra persona cambió este modelo'), findsOneWidget);
    expect(find.text('Guardar modelo'), findsOneWidget);

    // Desarmar pide confirmación en el mismo lugar.
    await tester.tap(find.text('Desarmar modelo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('quedan sueltos'), findsOneWidget);
    await tester.tap(find.text('Desarmar'));
    await tester.pumpAndSettle();
    expect(service.deleted, 'm1');
    expect(find.text('Agrupar tallas y colores'), findsOneWidget);
  });

  // La guía de tallas (20261215201743): el dueño preguntó si un cuadro que se
  // vende por tallas tenía guía, y una persona tiene que poder escribirla
  // aquí, una vez por talla.
  group('its size guide', () {
    ProductModelMember variant(
      String id,
      String color,
      String size, [
      Map<String, Object?>? fit,
    ]) =>
        ProductModelMember.fromJson({
          'product_id': id,
          'name': 'Rodillera $color $size',
          'options': {'Color': color, 'Talla': size},
          'on_website': true,
          'fit': fit,
        });
    ProductModel model(
      List<ProductModelMember> members, {
      bool reachApplies = false,
      String updatedAt = '2026-12-15T12:00:00+00:00',
      String axis = 'Talla',
    }) =>
        ProductModel(
          id: 'm1',
          name: 'Rodillera Leatt 3DF 5.0',
          updatedAt: updatedAt,
          reachApplies: reachApplies,
          axes: [
            const ProductModelAxis(
                name: 'Color', values: ['Blanco/Negro', 'Negra']),
            ProductModelAxis(name: axis, values: const ['S/M', 'XXL']),
          ],
          members: members,
        );
    Finder field(String size, ProductSizeGuideField field) =>
        find.byKey(ValueKey('size-guide-$size-${field.name}'));

    testWidgets('is read as the store shows it, with what is missing', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeService(
          model: model([
            variant('b', 'Blanco/Negro', 'S/M',
                {'height_min_cm': 160, 'height_max_cm': 175, 'reach_mm': 440}),
            variant('d', 'Negra', 'XXL'),
          ]),
        ),
      );
      expect(find.text('GUÍA DE TALLAS'), findsOneWidget);
      expect(find.text('1,60 a 1,75 m'), findsOneWidget);
      expect(find.text('440 mm'), findsOneWidget);
      expect(find.text('Sin estatura: XXL'), findsOneWidget);
      expect(find.text('Editar guía'), findsOneWidget);
    });

    testWidgets('is written once per size and kept in every colour', (
      tester,
    ) async {
      final sheets = <ProductSheetChange>[];
      final service = _FakeService(
        model: model([
          variant('b', 'Blanco/Negro', 'S/M'),
          variant('c', 'Negra', 'S/M'),
          variant('d', 'Negra', 'XXL'),
        ]),
      )..modelAfterGuide = model([
          variant('b', 'Blanco/Negro', 'S/M',
              {'height_min_cm': 160, 'height_max_cm': 175}),
          variant('c', 'Negra', 'S/M',
              {'height_min_cm': 160, 'height_max_cm': 175}),
          variant('d', 'Negra', 'XXL', {'height_min_cm': 175}),
        ]);
      await _pump(tester, service, sheets: sheets);
      expect(find.text('Sin estaturas'), findsOneWidget);
      await tester.tap(find.text('Agregar guía'));
      await tester.pumpAndSettle();

      // Una rodillera no tiene reach: se puede pedir.
      expect(field('S/M', ProductSizeGuideField.reach), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Reach'), findsOneWidget);
      expect(find.text('Se aplica a todos los colores'), findsOneWidget);

      await tester.enterText(
          field('S/M', ProductSizeGuideField.heightMin), '1,60');
      await tester.enterText(
          field('S/M', ProductSizeGuideField.heightMax), '150');
      await tester.pumpAndSettle();
      // Al revés: lo dice en su campo y no se guarda.
      expect(find.text('Menor que desde'), findsOneWidget);
      await tester.tap(find.text('Guardar guía'));
      await tester.pumpAndSettle();
      expect(service.savedGuide, isNull);

      await tester.enterText(
          field('S/M', ProductSizeGuideField.heightMax), '175');
      await tester.enterText(
          field('XXL', ProductSizeGuideField.heightMin), '175');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar guía'));
      await tester.pumpAndSettle();
      expect(service.savedGuide!.changes, [
        {'value': 'S/M', 'height_min_cm': 160, 'height_max_cm': 175},
        {'value': 'XXL', 'height_min_cm': 175},
      ]);
      // Guardada, se lee; y la ficha abierta sabe que su versión avanzó.
      expect(find.text('Guardar guía'), findsNothing);
      expect(find.text('1,60 a 1,75 m'), findsOneWidget);
      expect(find.text('desde 1,75 m'), findsOneWidget);
      expect(sheets.single.revisionAfter, 3);
    });

    testWidgets(
        'a frame asks for its reach; someone else’s change does not '
        'lose what was written', (tester) async {
      final service = _FakeService(
        model: model(
          [
            variant('b', 'Blanco/Negro', 'S/M', {'height_min_cm': 160}),
            variant('d', 'Negra', 'XXL'),
          ],
          reachApplies: true,
        ),
      );
      await _pump(tester, service);
      await tester.tap(find.text('Editar guía'));
      await tester.pumpAndSettle();
      await tester.enterText(field('XXL', ProductSizeGuideField.reach), '490');
      service.failGuide = const ProductModelException(
        'product_model_stale',
        'Otra persona cambió este modelo mientras tanto.',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar guía'));
      await tester.pumpAndSettle();
      expect(find.text('Otra persona cambió este modelo mientras tanto.'),
          findsOneWidget);

      service
        ..failGuide = null
        ..model = model(
          [
            variant('b', 'Blanco/Negro', 'S/M', {'height_min_cm': 158}),
            variant('d', 'Negra', 'XXL'),
          ],
          reachApplies: true,
          updatedAt: '2026-12-15T13:00:00+00:00',
        );
      await tester.tap(find.text('Ver lo último'));
      await tester.pumpAndSettle();
      expect(find.text('158'), findsOneWidget);
      expect(find.text('490'), findsOneWidget);
      await tester.tap(find.text('Guardar guía'));
      await tester.pumpAndSettle();
      expect(service.savedGuide!.changes, [
        {'value': 'XXL', 'reach_mm': 490},
      ]);
    });

    testWidgets('colours that differ are said, not chosen', (tester) async {
      await _pump(
        tester,
        _FakeService(
          model: model([
            variant('b', 'Blanco/Negro', 'S/M', {'height_min_cm': 160}),
            variant('c', 'Negra', 'S/M', {'height_min_cm': 162}),
            variant('d', 'Negra', 'XXL', {'height_min_cm': 175}),
          ]),
        ),
      );
      expect(find.text('Distinto por color'), findsOneWidget);
      await tester.tap(find.text('Editar guía'));
      await tester.pumpAndSettle();
      expect(find.text('Distintos'), findsOneWidget);
    });

    testWidgets('a model without sizes has none', (tester) async {
      await _pump(
        tester,
        _FakeService(
          model: model(
            [
              ProductModelMember.fromJson(const {
                'product_id': 'b',
                'name': 'Rueda negra',
                'options': {'Color': 'Blanco/Negro', 'Núcleo': 'S/M'},
              }),
              ProductModelMember.fromJson(const {
                'product_id': 'd',
                'name': 'Rueda negra XD',
                'options': {'Color': 'Negra', 'Núcleo': 'XXL'},
              }),
            ],
            axis: 'Núcleo',
          ),
        ),
      );
      expect(find.text('GUÍA DE TALLAS'), findsNothing);
      expect(find.text('Agregar guía'), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('fits a phone, written and read (${brightness.name})', (
        tester,
      ) async {
        final service = _FakeService(
          model: model(
            [
              variant('b', 'Blanco/Negro', 'S/M', {
                'height_min_cm': 160,
                'height_max_cm': 175,
                'reach_mm': 440,
              }),
              variant('d', 'Negra', 'XXL', {
                'height_min_cm': 172.5,
                'height_max_cm': 187.5,
                'reach_mm': 472.5,
              }),
            ],
            reachApplies: true,
          ),
        );
        await _pump(tester, service, width: 360, brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(find.text('1,725 a 1,875 m'), findsOneWidget);
        await tester.tap(find.text('Editar guía'));
        await tester.pumpAndSettle();
        await tester.enterText(field('XXL', ProductSizeGuideField.reach), '9');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('100 a 1000 mm'), findsOneWidget);
        // Cada campo se toca con un dedo.
        for (final wanted in ProductSizeGuideField.values) {
          expect(
            tester.getSize(field('S/M', wanted)).height,
            greaterThanOrEqualTo(48),
          );
        }
      });
    }
  });

  testWidgets('the section reads in dark too', (tester) async {
    final service = _FakeService();
    await _pump(tester, service, brightness: Brightness.dark);
    expect(find.text('Agrupar tallas y colores'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
