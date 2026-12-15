import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/inventory/models/product_model_draft.dart';
import 'package:vinabike_erp/modules/inventory/models/product_size_guide.dart';
import 'package:vinabike_erp/modules/inventory/services/product_model_service.dart';

/// La guía de tallas como el equipo la escribe (20261215201743): una vez por
/// talla, para todos sus colores, y sólo viaja lo que cambió.
void main() {
  const min = ProductSizeGuideField.heightMin;
  const max = ProductSizeGuideField.heightMax;
  const reach = ProductSizeGuideField.reach;

  Map<String, Object?> member(
    String id,
    String color,
    String size, [
    Map<String, Object?>? fit,
  ]) =>
      {
        'product_id': id,
        'name': 'Cuadro $color $size',
        'options': {'Color': color, 'Talla': size},
        'fit': fit,
      };
  ProductModel model(
    List<Map<String, Object?>> members, {
    bool reachApplies = true,
    String axis = 'Talla',
  }) =>
      ProductModel.fromJson({
        'id': 'm1',
        'name': 'Cuadro',
        'updated_at': '2026-12-15T12:00:00+00:00',
        'reach_applies': reachApplies,
        'axes': [
          {
            'name': 'Color',
            'values': ['Negro', 'Azul'],
          },
          {
            'name': axis,
            'values': ['S1', 'S2', 'S3'],
          },
        ],
        'members': members,
      })!;
  final frame = model([
    member('n1', 'Negro', 'S1',
        {'height_min_cm': 160, 'height_max_cm': 165, 'reach_mm': 440}),
    member('n2', 'Negro', 'S2',
        {'height_min_cm': 165, 'height_max_cm': 185, 'reach_mm': 470}),
    member('a2', 'Azul', 'S2',
        {'height_min_cm': 165, 'height_max_cm': 185, 'reach_mm': 470}),
    member('a3', 'Azul', 'S3'),
  ]);

  group('la guía guardada', () {
    test('una fila por talla, con lo que dicen sus variantes', () {
      final guide = ProductSizeGuide.of(frame)!;
      expect(guide.axis, 'Talla');
      expect([for (final row in guide.rows) row.size], ['S1', 'S2', 'S3']);
      expect(guide.rowOf('S2')!.fit.heightLabel, '1,65 a 1,85 m');
      expect(guide.rowOf('S2')!.fit.reachLabel, '470 mm');
      expect(guide.withoutHeight, ['S3']);
      expect(guide.reachApplies, isTrue);
      expect(guide.isEmpty, isFalse);
    });

    test('dos colores que no dicen lo mismo se notan, no se elige uno', () {
      final guide = ProductSizeGuide.of(model([
        member('n2', 'Negro', 'S2', {'height_min_cm': 165}),
        member('a2', 'Azul', 'S2', {'height_min_cm': 168, 'reach_mm': 470}),
      ]))!;
      expect(guide.rows.single.mixed, {min, reach});
      expect(guide.rows.single.fit.heightMinCm, isNull);
      expect(guide.withoutHeight, isEmpty);
      expect(guide.hasReach, isTrue);
    });

    test('sin un eje de talla no hay guía, y sin datos está vacía', () {
      expect(
        ProductSizeGuide.of(model(
          [
            {
              'product_id': 'x',
              'name': 'Rueda 29',
              'options': {'Color': 'Negro', 'Aro': 'S1'},
            },
          ],
          axis: 'Aro',
        )),
        isNull,
      );
      final empty = ProductSizeGuide.of(model([
        member('n1', 'Negro', 'S1'),
        member('n2', 'Negro', 'S2'),
      ]))!;
      expect(empty.isEmpty, isTrue);
      expect(empty.withoutHeight, ['S1', 'S2']);
    });
  });

  group('lo que se escribe', () {
    ProductSizeGuideEntry read(ProductSizeGuideField field, String text) =>
        ProductSizeGuideDraft.read(field, text);

    test('una estatura se dice en metros o en centímetros', () {
      expect(read(min, '165').value, 165);
      expect(read(min, '1,65').value, 165);
      expect(read(max, ' 1.85 m').value, 185);
      expect(read(max, '187,5 cm').value, 187.5);
      expect(read(reach, '470').value, 470);
      expect(read(reach, '47').value, 470);
      expect(read(reach, '472,5 mm').value, 472.5);
    });

    test('vacío quita el dato; lo que no puede ser dice por qué', () {
      expect(read(min, '  '), (value: null, problem: null));
      expect(read(min, '16'), (value: null, problem: '50 a 250 cm'));
      expect(read(max, '300'), (value: null, problem: '50 a 250 cm'));
      expect(read(reach, '9'), (value: null, problem: '100 a 1000 mm'));
      expect(read(min, '1,6,5'), (value: null, problem: 'Sólo números'));
    });

    test('sólo viaja lo que cambió', () {
      final draft = ProductSizeGuideDraft(ProductSizeGuide.of(frame)!);
      expect(draft.textOf('S2', min), '165');
      expect(draft.textOf('S3', min), '');
      expect(draft.hasChanges, isFalse);
      // Escribir lo mismo, de otra forma, no es un cambio.
      expect(draft.withText('S2', min, '1,65').hasChanges, isFalse);
      final edited = draft
          .withText('S3', min, '1,80')
          .withText('S3', max, '190')
          .withText('S3', reach, '490')
          .withText('S1', reach, '')
          .withText('S2', max, '186,5');
      expect(edited.changes, [
        {'value': 'S1', 'reach_mm': null},
        {'value': 'S2', 'height_max_cm': 186.5},
        {
          'value': 'S3',
          'height_min_cm': 180,
          'height_max_cm': 190,
          'reach_mm': 490,
        },
      ]);
      expect(edited.canSave, isTrue);
    });

    test('un rango al revés no se guarda, y lo dice en su campo', () {
      final draft = ProductSizeGuideDraft(ProductSizeGuide.of(frame)!)
          .withText('S2', max, '160');
      expect(draft.problems, {('S2', max): 'Menor que desde'});
      expect(draft.canSave, isFalse);
      expect(
        ProductSizeGuideDraft(ProductSizeGuide.of(frame)!)
            .withText('S2', reach, '5')
            .canSave,
        isFalse,
      );
    });

    test('colores distintos: sin tocar siguen; escrito, queda en todos', () {
      final uneven = ProductSizeGuide.of(model([
        member('n2', 'Negro', 'S2', {'height_min_cm': 165}),
        member('a2', 'Azul', 'S2', {'height_min_cm': 168}),
      ]))!;
      final draft = ProductSizeGuideDraft(uneven);
      expect(draft.textOf('S2', min), '');
      expect(draft.withText('S2', max, '185').changes, [
        {'value': 'S2', 'height_max_cm': 185},
      ]);
      expect(draft.withText('S2', min, '165').changes, [
        {'value': 'S2', 'height_min_cm': 165},
      ]);
    });

    test('sobre una guía más nueva, lo escrito sigue', () {
      final draft = ProductSizeGuideDraft(ProductSizeGuide.of(frame)!)
          .withText('S3', min, '180');
      final now = ProductSizeGuide.of(model([
        member('n1', 'Negro', 'S1', {'height_min_cm': 158}),
        member('a3', 'Azul', 'S3', {'height_max_cm': 190}),
      ]))!;
      final next = draft.over(now);
      expect(next.textOf('S1', min), '158');
      expect(next.textOf('S3', min), '180');
      expect(next.textOf('S3', max), '190');
      expect(next.changes, [
        {'value': 'S3', 'height_min_cm': 180},
      ]);
    });
  });

  group('lo que queda en la ficha de cada variante', () {
    Map<String, dynamic> row(String id, String measure, String value) => {
          'id': id,
          'values': {'measure': measure, 'value': value, 'unit': 'mm'},
          'sources': <String>[],
        };
    ProductSheetChange change(List<Map<String, dynamic>> rows) =>
        ProductSheetChange.listOf([
          {
            'product_id': 'n1',
            'revision_before': 4,
            'revision_after': 7,
            'geometry':
                rows.isEmpty ? null : {'schema_version': 1, 'rows': rows},
          },
        ], frame)
            .single;

    test('su versión, para quién es y su geometría', () {
      final sheet = change([row('reach', 'Alcance (reach)', '440')]);
      expect(sheet.productId, 'n1');
      expect((sheet.revisionBefore, sheet.revisionAfter), (4, 7));
      expect(sheet.fit!.heightLabel, '1,60 a 1,65 m');
      expect((sheet.geometry!['rows'] as List), hasLength(1));
    });

    test('la geometría a medio escribir recibe el reach y conserva el resto',
        () {
      final sheet = change([
        row('stack', 'Altura (stack)', '620'),
        row('reach', 'Alcance (reach)', '440'),
      ]);
      final merged = sheet.geometryOver({
        'schema_version': 1,
        'rows': [
          row('stack', 'Altura (stack)', '625'),
          row('viejo', 'Alcance (reach)', '430'),
          row('reach', 'Tubo superior', '600'),
        ],
      })!;
      expect(
        [
          for (final row in merged['rows'] as List)
            '${row['id']} ${row['values']['value']}',
        ],
        ['stack 625', 'reach 600', 'reach_2 440'],
      );
      expect(merged['schema_version'], 1);
    });

    test('sin reach ni otra medida no queda geometría', () {
      expect(
        change(const []).geometryOver({
          'schema_version': 1,
          'rows': [row('reach', 'Alcance (reach)', '440')],
        }),
        isNull,
      );
      expect(change(const []).geometryOver(null), isNull);
    });
  });

  test('el rechazo de la base se dice en palabras del taller', () {
    ProductModelException said(String message, [String? details]) =>
        ProductModelService.explainSizeGuide(
          PostgrestException(message: message, details: details),
        );
    expect(said('product_model_stale').message,
        'Otra persona cambió este modelo mientras tanto.');
    expect(said('product_model_guide_invalid', 'S2').message,
        'Talla S2: revisa sus medidas.');
    expect(said('product_model_guide_invalid', 'sizes').message,
        'Las tallas de este modelo cambiaron.');
    expect(said('catalog_edit_forbidden').message,
        'Tu usuario no puede cambiar el catálogo.');
    expect(said('timeout').message, contains('No se pudo guardar la guía'));
  });
}
