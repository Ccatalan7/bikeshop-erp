import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_duplicate_group.dart';
import 'package:vinabike_erp/modules/inventory/pages/product_duplicates_page.dart';
import 'package:vinabike_erp/modules/inventory/services/product_merge_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/app_button.dart';

import '../support/real_fonts.dart';

/// «Fichas repetidas» y «Unir» (dueño, 2026-12-11): en «Por revisar» ninguna
/// ficha viene marcada para archivar, y una unión se puede separar.
class _FakeMergeService extends ProductMergeService {
  _FakeMergeService(this.data);

  ProductDuplicateGroups data;
  final List<List<String>> previews = [];

  /// Lo que hace otra pantalla al unir, separar o descartar.
  void announceChange() => ProductMergeService.notifyChanged();
  final List<Map<String, Object?>> unmerges = [];
  int loads = 0;

  @override
  Future<ProductDuplicateGroups> loadDuplicateGroups() async {
    loads++;
    return data;
  }

  @override
  Future<ProductMergePreview> preview({
    required String survivorId,
    required List<String> memberIds,
  }) async {
    previews.add(List.of(memberIds));
    return ProductMergePreview.fromJson({
      'survivor_id': survivorId,
      'member_ids': memberIds,
      'products': const [],
      'stock': 0,
      'average_cost': 9000,
      'url_aliases': memberIds.length,
      'supplier_aliases': 0,
      'history': {'sales': 0, 'purchases': 0, 'counts': 0},
    });
  }

  @override
  Future<ProductUnmergeResult> unmerge({
    required String mergeId,
    required List<String>? memberIds,
    required bool dismiss,
    required String operationKey,
    String? missing,
  }) async {
    unmerges.add({
      'merge_id': mergeId,
      'member_ids': memberIds,
      'dismiss': dismiss,
      'missing': missing,
      'key': operationKey,
    });
    ProductMergeService.notifyChanged();
    return ProductUnmergeResult.fromJson({
      'member_ids': memberIds ?? const ['x'],
      'stock_moved': const [],
      'decision': dismiss ? 'dismiss' : 'review',
    });
  }
}

Map<String, dynamic> _member(String id, String sku, {String? mergedInto}) => {
      'id': id,
      'sku': sku,
      'name': 'Cadena KMC X9 $sku',
      'brand': 'KMC',
      'supplier_name': 'Proveedor $sku',
      'stock': 0,
      'cost': 9000,
      'price': 24990,
      'merged_into_product_id': mergedInto,
      'sold_units': 0,
    };

ProductDuplicateGroups _groups() => ProductDuplicateGroups.fromJson({
      'counts': {'sure': 1, 'review': 1, 'merged': 2, 'dismissed': 0},
      'groups': [
        {
          'id': 'g-sure',
          'confidence': 'sure',
          'status': 'pending',
          'products': [_member('s1', 'A1'), _member('s2', 'A2')],
        },
        {
          'id': 'g-review',
          'confidence': 'review',
          'status': 'pending',
          'missing': 'Color de 19007 y AE0186',
          'products': [
            _member('keep', '4715575890579'),
            _member('m1', '19007'),
            _member('m2', 'AE0186'),
          ],
        },
        {
          'id': 'g-merged-one',
          'confidence': 'sure',
          'status': 'merged',
          'merge_id': 'merge-1',
          'products': [
            _member('v1', 'V004695'),
            _member('v2', '4695', mergedInto: 'v1'),
          ],
        },
        {
          'id': 'g-merged-two',
          'confidence': 'sure',
          'status': 'merged',
          'merge_id': 'merge-2',
          'products': [
            _member('c1', 'S61433'),
            _member('c2', '23309', mergedInto: 'c1'),
            _member('c3', 'NNV33', mergedInto: 'c1'),
          ],
        },
      ],
    });

Widget _host(Widget child) => MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.light,
      ),
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(loadRealFonts);

  Future<void> wide(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('Por revisar: ninguna ficha viene marcada para archivar',
      (tester) async {
    await wide(tester);
    final service = _FakeMergeService(_groups());
    await tester.pumpWidget(_host(ProductMergePage(
      groupId: 'g-review',
      service: service,
      includeWorkspaceShell: false,
    )));
    await tester.pumpAndSettle();

    expect(find.text('Queda'), findsOneWidget);
    expect(find.text('Fuera'), findsNWidgets(2));
    expect(find.text('Archivar'), findsNothing);
    expect(service.previews.last, isEmpty);
    expect(find.text('0 fichas'), findsOneWidget);
    final confirm =
        tester.widget<AppButton>(find.byKey(ProductMergePage.confirmKey));
    expect(confirm.onPressed, isNull);
    expect(confirm.text, 'Unir');

    // Incluir una a mano la pasa a «Archivar» y habilita unir.
    await tester.tap(find.byKey(const Key('product-merge-exclude-m1')));
    await tester.pumpAndSettle();
    expect(find.text('Archivar'), findsOneWidget);
    expect(find.text('Fuera'), findsOneWidget);
    expect(service.previews.last, ['m1']);
    final enabled =
        tester.widget<AppButton>(find.byKey(ProductMergePage.confirmKey));
    expect(enabled.onPressed, isNotNull);
    expect(enabled.text, 'Unir 2 fichas');

    // Cambiar la que queda no archiva sola a la anterior.
    await tester.tap(find.byKey(ProductMergePage.survivorKey('m2')));
    await tester.pumpAndSettle();
    expect(service.previews.last, ['m1']);
  });

  testWidgets('Seguros: las fichas revisadas vienen incluidas', (tester) async {
    await wide(tester);
    final service = _FakeMergeService(_groups());
    await tester.pumpWidget(_host(ProductMergePage(
      groupId: 'g-sure',
      service: service,
      includeWorkspaceShell: false,
    )));
    await tester.pumpAndSettle();

    expect(find.text('Archivar'), findsOneWidget);
    expect(find.text('Fuera'), findsNothing);
    expect(service.previews.last, ['s2']);
  });

  testWidgets('Unidos: «Separar» una ficha la marca como otro producto',
      (tester) async {
    await wide(tester);
    final service = _FakeMergeService(_groups());
    await tester.pumpWidget(_host(ProductDuplicatesPage(
      service: service,
      includeWorkspaceShell: false,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Unidos 2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('quedó V004695'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('product-duplicates-separate-g-merged-one')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Separar fichas'), findsOneWidget);
    // Una sola ficha: sin casilla.
    expect(find.byType(CheckboxListTile), findsNothing);

    final loadsBefore = service.loads;
    await tester.tap(find.byKey(const Key('product-separate-dismiss')));
    await tester.pumpAndSettle();

    expect(service.unmerges, hasLength(1));
    expect(service.unmerges.single['merge_id'], 'merge-1');
    expect(service.unmerges.single['member_ids'], isNull);
    expect(service.unmerges.single['dismiss'], isTrue);
    expect(service.unmerges.single['missing'], isNull);
    expect(
      service.unmerges.single['key'] as String,
      startsWith('erp_unmerge:'),
    );
    expect(service.loads, greaterThan(loadsBefore));
  });

  testWidgets('Separar parte de una unión la manda a «Por revisar»',
      (tester) async {
    await wide(tester);
    final service = _FakeMergeService(_groups());
    await tester.pumpWidget(_host(ProductDuplicatesPage(
      service: service,
      includeWorkspaceShell: false,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Unidos 2'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('product-duplicates-separate-g-merged-two')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.tap(find.text('Cadena KMC X9 NNV33'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('product-separate-missing')),
      'Rango de 23309',
    );
    await tester.tap(find.byKey(const Key('product-separate-review')));
    await tester.pumpAndSettle();

    expect(service.unmerges.single['merge_id'], 'merge-2');
    expect(service.unmerges.single['member_ids'], ['c2']);
    expect(service.unmerges.single['dismiss'], isFalse);
    expect(service.unmerges.single['missing'], 'Rango de 23309');
  });

  testWidgets('la franja de la lista se recarga cuando se une o se separa',
      (tester) async {
    await wide(tester);
    final service = _FakeMergeService(_groups());
    await tester.pumpWidget(_host(Column(
      children: [ProductDuplicatesStrip(service: service)],
    )));
    await tester.pumpAndSettle();
    expect(find.text('1 segura · 1 por revisar'), findsOneWidget);

    // Otra pantalla separa una unión: la franja no depende de la navegación.
    service.data = ProductDuplicateGroups.fromJson({
      'counts': {'sure': 0, 'review': 3, 'merged': 1, 'dismissed': 1},
      'groups': const [],
    });
    service.announceChange();
    await tester.pumpAndSettle();
    expect(find.text('3 por revisar'), findsOneWidget);
  });
}
