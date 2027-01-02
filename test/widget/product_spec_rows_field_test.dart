import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:vinabike_erp/modules/inventory/models/product_spec_coherence.dart';
import 'package:vinabike_erp/shared/widgets/vb_searchable_select.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_spec_rows.dart';
import 'package:vinabike_erp/modules/inventory/models/product_spec_row_conditions.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_spec_rows_field.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_spec_boolean_field.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

final schema = ProductSpecRowSchema.fromJson({
  'version': 1,
  'columns': [
    {'key': 'bsd', 'label': 'Asiento nominal', 'type': 'integer', 'unit': 'mm'},
    {'key': 'min', 'label': 'Ancho mínimo', 'type': 'decimal', 'unit': 'mm'},
    {'key': 'max', 'label': 'Ancho máximo', 'type': 'decimal', 'unit': 'mm'},
    {'key': 'adapter', 'label': 'Incluye adaptador', 'type': 'boolean'},
  ],
  'ordered_pairs': [
    ['min', 'max']
  ],
});
Map<String, dynamic> observations() => {
      'schema_version': 1,
      'rows': [
        {
          'id': 'a',
          'values': {'bsd': '622', 'min': '28', 'max': '47', 'adapter': false},
          'sources': ['https://example.test/a']
        },
        {
          'id': 'b',
          'values': {'bsd': '584', 'min': '40', 'max': '62'},
          'sources': ['https://example.test/b']
        },
      ]
    };

Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: Scaffold(
          body: SingleChildScrollView(
              child: Padding(padding: const EdgeInsets.all(16), child: child))),
    );

void main() {
  testWidgets('every item is listed with what it holds; one opens at a time',
      (tester) async {
    // Before 2026-10-01 one item showed at a time behind a «Configuración 1»
    // dropdown, as a column of full-width boxes.
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? value = observations();
    await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, setState) => ProductSpecRowsField(
            fieldKey: 'fits',
            label: 'Medidas admitidas',
            schema: schema,
            value: value,
            showLabel: false,
            onChanged: (next) => setState(() => value = next)))));
    Finder inRow(String id, String text) => find.descendant(
        of: find.byKey(ValueKey('fits-row-$id')), matching: find.text(text));
    expect(inRow('a', '622 mm · 28 mm · 47 mm · Incluye adaptador: No'),
        findsOneWidget);
    expect(inRow('b', '584 mm · 40 mm · 62 mm'), findsOneWidget);
    // The first item is open, with its data side by side.
    expect(find.byKey(const ValueKey('fits-a-min')), findsOneWidget);
    expect(find.byKey(const ValueKey('fits-b-min')), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('fits-a-max'))).dy,
        tester.getTopLeft(find.byKey(const ValueKey('fits-a-min'))).dy);
    await tester.tap(find.byKey(const ValueKey('fits-row-b')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fits-a-min')), findsNothing);
    expect(find.byKey(const ValueKey('fits-b-min')), findsOneWidget);
    // And it closes.
    await tester.tap(find.byKey(const ValueKey('fits-row-b')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fits-b-min')), findsNothing);
    expect(value, observations(), reason: 'opening and closing edits nothing');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a measure with a list is picked, and a bounded one says its reach',
      (tester) async {
    // «Una cámara no puede ser 27.6» (dueño, 2027-01-01).
    Map<String, dynamic>? value = observations();
    await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, setState) => ProductSpecRowsField(
            fieldKey: 'fits',
            label: 'Medidas admitidas',
            schema: schema,
            value: value,
            cellRules: const {
              'bsd': {
                'one_of': ['559', '622'],
                'reads': {'622': '622 · aro 29 y 700C'}
              },
              'min': {'min': '15', 'max': '125'},
            },
            onChanged: (next) => setState(() => value = next)))));
    final bsd = find.byKey(const ValueKey('fits-a-bsd'));
    final control = tester.widget<VbSearchableSelect<String>>(bsd);
    expect(control.options.map((o) => o.label), ['559', '622 · aro 29 y 700C']);
    expect(control.value, '622');
    control.onChanged!('559');
    await tester.pumpAndSettle();
    expect(((value!['rows'] as List).first as Map)['values']['bsd'], '559');

    await tester.enterText(find.byKey(const ValueKey('fits-a-min')), '4');
    await tester.pumpAndSettle();
    expect(find.text('Va de 15 a 125'), findsOneWidget);

    // What was written before the list stays readable.
    await tester.tap(find.byKey(const ValueKey('fits-row-b')));
    await tester.pumpAndSettle();
    expect(find.text('584 · no existe'), findsOneWidget);
  });

  testWidgets('missing family names never remove an allowed or stored choice',
      (tester) async {
    final rowSchema = ProductSpecRowSchema.fromJson({
      'version': 1,
      'columns': [
        {
          'key': 'family',
          'label': 'Familia técnica',
          'type': 'token',
          'allowed_values': ['pump', 'accessory_mount']
        },
      ],
    });
    Map<String, dynamic>? value = {
      'schema_version': 1,
      'rows': [
        {
          'id': 'piece-a',
          'values': {'family': 'pump'},
          'sources': ['https://example.test/pack']
        },
      ]
    };
    await tester.pumpWidget(host(StatefulBuilder(
      builder: (context, setState) => ProductSpecRowsField(
        fieldKey: 'kit_members',
        label: 'Piezas',
        schema: rowSchema,
        value: value,
        tokenLabels: const {
          'family': {'accessory_mount': 'Soporte de accesorio'}
        },
        onChanged: (next) => setState(() => value = next),
      ),
    )));
    final field = find.byKey(const ValueKey('kit_members-piece-a-family'));
    final control = tester.widget<VbSearchableSelect<String>>(field);
    expect(control.value, 'pump');
    expect(control.options.map((o) => o.value), ['pump', 'accessory_mount']);
    expect(control.options.first.label, 'Nombre no disponible · pump');
    // Every item is listed with what it holds.
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('kit_members-row-piece-a')),
            matching: find.text('Nombre no disponible · pump')),
        findsOneWidget);
    // Inside the box, as a person taps it: the line under it is help text.
    final box = tester.getTopLeft(field) + const Offset(24, 20);
    await tester.tapAt(box);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soporte de accesorio').last);
    await tester.pumpAndSettle();
    await tester.tapAt(box);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nombre no disponible · pump').last);
    await tester.pumpAndSettle();
    expect(value!['rows'][0], {
      'id': 'piece-a',
      'values': {'family': 'pump'},
      'sources': ['https://example.test/pack'],
    });
  });

  testWidgets('family names preserve keys, row scope and forbidden options',
      (tester) async {
    final rowSchema = ProductSpecRowSchema.fromJson({
      'version': 1,
      'columns': [
        {
          'key': 'family',
          'label': 'Familia técnica',
          'type': 'token',
          'allowed_values': ['accessory_mount', 'helmet', 'light']
        },
      ],
    });
    final conditions = ProductSpecRowConditions.fromContract({
      'rules_version': 2,
      'row_conditions': {
        'version': 1,
        'fields': {
          'kit_members': {
            'allowed_options': {
              'family': ['accessory_mount', 'helmet']
            },
          }
        }
      },
    }, {
      'kit_members': rowSchema
    });
    Map<String, dynamic>? value = {
      'schema_version': 1,
      'rows': [
        {
          'id': 'piece-a',
          'values': {'family': 'accessory_mount'},
          'sources': ['https://example.test/a']
        },
        {
          'id': 'piece-b',
          'values': {'family': 'helmet'},
          'sources': ['https://example.test/b']
        },
      ]
    };
    final second = jsonEncode(value['rows'][1]);
    await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, setState) => ProductSpecRowsField(
            fieldKey: 'kit_members',
            label: 'Piezas',
            schema: rowSchema,
            value: value,
            conditions: conditions.fields['kit_members'],
            tokenLabels: const {
              'family': {
                'accessory_mount': 'Soporte de accesorio',
                'helmet': 'Casco',
                'light': 'Luz'
              }
            },
            onChanged: (next) => setState(() => value = next)))));
    final field = find.byKey(const ValueKey('kit_members-piece-a-family'));
    final control = tester.widget<VbSearchableSelect<String>>(field);
    expect(
        control.options.map((o) => o.label), ['Soporte de accesorio', 'Casco']);
    expect(control.options.map((o) => o.value), ['accessory_mount', 'helmet']);
    expect(find.text('accessory_mount'), findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('kit_members-row-piece-a')),
            matching: find.text('Soporte de accesorio')),
        findsOneWidget);
    // The closed item still says what it holds.
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('kit_members-row-piece-b')),
            matching: find.text('Casco')),
        findsOneWidget);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casco').last);
    await tester.pumpAndSettle();
    expect(value!['rows'][0]['values'], {'family': 'helmet'});
    expect(value!['rows'][0]['id'], 'piece-a');
    expect(value!['rows'][0]['sources'], ['https://example.test/a']);
    expect(jsonEncode(value!['rows'][1]), second);
  });

  for (final width in [390.0, 768.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'conditional values stay local and never fill at $width / $brightness',
          (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final rowSchema = ProductSpecRowSchema.fromJson({
          'version': 1,
          'columns': [
            {
              'key': 'state',
              'label': 'Presentación',
              'type': 'token',
              'allowed_values': ['Con kit incluido', 'Con kit opcional']
            },
            {
              'key': 'included',
              'label': 'Incluye abrazadera',
              'type': 'boolean'
            },
            {
              'key': 'standard',
              'label': 'Interfaz',
              'type': 'token',
              'allowed_values': ['Directa', 'Adaptada']
            },
            {
              'key': 'torque',
              'label': 'Torque de prueba',
              'type': 'decimal',
              'unit': 'Nm'
            },
          ]
        });
        Map<String, dynamic> rule(String type, Object value) => {
              'when': {
                'kind': 'when',
                'rows': [
                  [
                    {
                      'field': 'state',
                      'operator': 'eq',
                      'value_type': 'token',
                      'value': 'Con kit incluido'
                    }
                  ]
                ]
              },
              'expected': {'value_type': type, 'value': value}
            };
        final conditions = ProductSpecRowConditions.fromContract({
          'rules_version': 2,
          'row_conditions': {
            'version': 1,
            'fields': {
              'config': {
                'value_when': {
                  'included': [rule('boolean', true)],
                  'standard': [rule('token', 'Adaptada')],
                  'torque': [rule('decimal', '5')],
                }
              }
            }
          }
        }, {
          'config': rowSchema
        });
        Map<String, dynamic>? value = {
          'schema_version': 1,
          'rows': [
            {
              'id': 'a',
              'values': {
                'state': 'Con kit incluido',
                'included': false,
                'standard': 'Directa',
                'torque': '4'
              },
              'sources': ['https://example.test/a']
            },
            {
              'id': 'b',
              'values': {'state': 'Con kit opcional', 'included': false},
              'sources': ['https://example.test/b']
            }
          ]
        };
        final second = jsonEncode(value['rows'][1]);
        var changes = 0;
        await tester.pumpWidget(host(
            StatefulBuilder(
                builder: (context, setState) => ProductSpecRowsField(
                    fieldKey: 'config',
                    label: 'Configuraciones',
                    schema: rowSchema,
                    conditions: conditions.fields['config'],
                    value: value,
                    onChanged: (next) => setState(() {
                          changes++;
                          value = next;
                        }))),
            brightness: brightness));
        final included = find.byKey(const ValueKey('config-a-included'));
        ProductSpecBooleanField boolean() =>
            tester.widget<ProductSpecBooleanField>(included);
        expect(boolean().value, false);
        expect(boolean().allowedValues, {true});
        expect(boolean().errorText, isNotNull);
        expect(changes, 0);
        final standard = tester.widget<VbSearchableSelect<String>>(
            find.byKey(const ValueKey('config-a-standard')));
        expect(standard.options.map((o) => o.value), ['Adaptada']);
        expect(standard.value, 'Directa');
        expect(standard.errorText, isNotNull);
        final torque = tester.widget<TextField>(find.descendant(
            of: find.byKey(const ValueKey('config-a-torque')),
            matching: find.byType(TextField)));
        expect(torque.decoration!.errorText, isNotNull);
        await tester.ensureVisible(included);
        await tester
            .tap(find.descendant(of: included, matching: find.text('Sí')));
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values']['included'], true);
        expect(boolean().errorText, isNull);
        await tester.tap(
            find.descendant(of: included, matching: find.text('Sin dato')));
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values'].containsKey('included'), false);
        expect(boolean().helperText, isNotNull);
        // Use the shared select's domain callback; its popup behaviour is
        // covered by the canonical S-06 tests, independently of these rules.
        tester
            .widget<VbSearchableSelect<String>>(
                find.byKey(const ValueKey('config-a-state')))
            .onChanged!('Con kit opcional');
        await tester.pumpAndSettle();
        expect(boolean().allowedValues, isNull);
        expect(boolean().value, isNull);
        expect(boolean().helperText, isNull);
        await tester
            .tap(find.descendant(of: included, matching: find.text('No')));
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values']['included'], false);
        expect(jsonEncode(value!['rows'][1]), second);
        expect(value!['rows'][0]['sources'], ['https://example.test/a']);
        value!['rows'][0]['values']['state'] = 'Con kit incluido';
        final changesBeforeReadOnly = changes;
        await tester.pumpWidget(host(
            ProductSpecRowsField(
                fieldKey: 'config',
                label: 'Configuraciones',
                schema: rowSchema,
                conditions: conditions.fields['config'],
                value: value,
                onChanged: null),
            brightness: brightness));
        expect(boolean().value, false);
        expect(boolean().onChanged, isNull);
        expect(boolean().errorText, isNotNull);
        expect(changes, changesBeforeReadOnly);
        expect(jsonEncode(value!['rows'][1]), second);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final width in [390.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'same-row upstream preserves conflicting data at $width / $brightness',
          (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final fixture = jsonDecode(
            File('test/fixtures/product_spec_row_conditions.json')
                .readAsStringSync()) as Map;
        final rowSchema = ProductSpecRowSchema.fromJson(
            Map<String, dynamic>.from(
                fixture['fields']['configurations']['schema'] as Map));
        final conditions = ProductSpecRowConditions.fromContract(
            Map<String, dynamic>.from(fixture['contract'] as Map),
            {'configurations': rowSchema});
        Map<String, dynamic>? value = Map<String, dynamic>.from(
            (fixture['cases'] as List).firstWhere((c) =>
                    c['id'] == 'two_rows_own_different_answers')['values']
                ['configurations'] as Map);
        final otherRow = jsonEncode(value['rows'][1]);
        await tester.pumpWidget(host(
            StatefulBuilder(
                builder: (context, setState) => ProductSpecRowsField(
                    fieldKey: 'configurations',
                    label: 'Configuraciones',
                    schema: rowSchema,
                    conditions: conditions.fields['configurations'],
                    value: value,
                    onChanged: (next) => setState(() => value = next))),
            brightness: brightness));
        final boolean =
            find.byKey(const ValueKey('configurations-a-adapter_required'));
        final model =
            find.byKey(const ValueKey('configurations-a-adapter_model'));
        await tester.ensureVisible(boolean);
        await tester
            .tap(find.descendant(of: boolean, matching: find.text('No')));
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values']['adapter_model'], 'Adapter A');
        expect(tester.widget<TextFormField>(model).enabled, false);
        expect(
            conditions.validate({'configurations': value}).any(
                (i) => i.code == 'row_field_applicability'),
            true);
        final clear =
            find.byKey(const ValueKey('configurations-a-adapter_model-clear'));
        await tester.ensureVisible(clear);
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values'].containsKey('adapter_model'), false);
        expect(model, findsNothing);
        await tester.ensureVisible(boolean);
        await tester
            .tap(find.descendant(of: boolean, matching: find.text('Sin dato')));
        await tester.pumpAndSettle();
        expect(tester.widget<TextFormField>(model).enabled, false);
        expect(
            find.textContaining(
                'Se habilita cuando completes «Requiere adaptador»'),
            findsOneWidget);
        await tester
            .tap(find.descendant(of: boolean, matching: find.text('Sí')));
        await tester.pumpAndSettle();
        expect(tester.widget<TextFormField>(model).enabled, true);
        await tester.enterText(model, 'Adapter C');
        await tester.pumpAndSettle();
        expect(value!['rows'][0]['values']['adapter_model'], 'Adapter C');
        expect(jsonEncode(value!['rows'][1]), otherRow);
        final role = tester.widget<VbSearchableSelect<String>>(
            find.byKey(const ValueKey('configurations-a-member_role')));
        expect(
            role.options.map((option) => option.value), ['soporte', 'cable']);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final width in [390.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'linked row preserves ID and exposes removed target at $width / $brightness',
          (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final fixture = jsonDecode(
            File('test/fixtures/product_spec_coherence.json')
                .readAsStringSync()) as Map;
        final values =
            Map<String, dynamic>.from(fixture['cases'][0]['values'] as Map);
        final schemas = {
          for (final e in (fixture['schemas'] as Map).entries)
            e.key as String: ProductSpecRowSchema.fromJson(
                Map<String, dynamic>.from(e.value as Map))
        };
        final coherence = ProductSpecCoherence.fromContract(
            Map<String, dynamic>.from(fixture['contract'] as Map),
            Map<String, String>.from(fixture['types'] as Map),
            schemas, {});
        late StateSetter redraw;
        var changes = 0;
        await tester
            .pumpWidget(host(StatefulBuilder(builder: (context, setState) {
          redraw = setState;
          return ProductSpecRowsField(
              fieldKey: 'allocations',
              label: 'Asignaciones',
              schema: schemas['allocations']!,
              value: values['allocations'],
              referenceOptions:
                  coherence.optionsFor('allocations', values, (_) => 'Puertos'),
              onChanged: (next) => setState(() {
                    values['allocations'] = next;
                    changes++;
                  }));
        }), brightness: brightness));
        final select = find.byKey(const ValueKey('allocations-c1-port_row_id'));
        expect(tester.widget<VbSearchableSelect<String>>(select).value, 'p1');
        expect(find.text('USB-C 1'), findsWidgets);
        final before = jsonEncode(values['allocations']);
        redraw(() =>
            values['ports']['rows'][0]['values']['name'] = 'Puerto frontal');
        await tester.pumpAndSettle();
        expect(find.text('Puerto frontal'), findsWidgets);
        expect(jsonEncode(values['allocations']), before);
        expect(changes, 0);
        redraw(() => values['ports']['rows'].removeAt(0));
        await tester.pumpAndSettle();
        expect(find.text('Vínculo sin resolver'), findsWidgets);
        expect(find.text('La configuración vinculada no existe en esta ficha.'),
            findsWidgets);
        expect(jsonEncode(values['allocations']), before);
        expect(coherence.validate(values).any((i) => i.blocking), true);
        // The box, not the error line under it.
        await tester.tap(find.descendant(
            of: select, matching: find.text('Vínculo sin resolver')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('USB-C 2').last);
        await tester.pumpAndSettle();
        expect(values['allocations']['rows'][0]['values']['port_row_id'], 'p2');
        expect(coherence.validate(values).any((i) => i.blocking), false);
        expect(changes, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('editing a row preserves its paired values and other row sources',
      (tester) async {
    Map<String, dynamic>? value = observations();
    await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, setState) => ProductSpecRowsField(
            fieldKey: 'fits',
            label: 'Medidas admitidas',
            schema: schema,
            value: value,
            onChanged: (next) => setState(() => value = next)))));
    await tester.enterText(find.byKey(const ValueKey('fits-a-min')), '28,5');
    await tester.pumpAndSettle();
    final rows = schema.parse(value).rows;
    expect(rows[0].values['min'], '28.5');
    expect(rows[0].values['bsd'], '622');
    expect(rows[0].values['max'], '47');
    expect(rows[0].values['adapter'], false);
    expect(rows[0].sources, ['https://example.test/a']);
    expect(rows[1].values, {'bsd': '584', 'min': '40', 'max': '62'});
    expect(rows[1].sources, ['https://example.test/b']);
    await tester.tap(find.byKey(const ValueKey('fits-row-b')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fits-b-min')), findsOneWidget);
    expect(
        tester
            .widget<ProductSpecBooleanField>(
                find.byKey(const ValueKey('fits-b-adapter')))
            .value,
        isNull,
        reason: 'an absent boolean in the second row does not inherit false');
    expect(value!['rows'][1]['values'].containsKey('adapter'), false);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'adding and removing a configuration preserves existing identities',
      (tester) async {
    Map<String, dynamic>? value = observations();
    await tester.pumpWidget(host(StatefulBuilder(
        builder: (context, setState) => ProductSpecRowsField(
            fieldKey: 'fits',
            label: 'Medidas admitidas',
            schema: schema,
            value: value,
            onChanged: (next) => setState(() => value = next)))));
    await tester.ensureVisible(find.byKey(const ValueKey('fits-add-row')));
    await tester.tap(find.byKey(const ValueKey('fits-add-row')));
    await tester.pumpAndSettle();
    expect(value!['rows'], hasLength(3));
    expect(value!['rows'][2]['values'], isEmpty);
    expect(value!['rows'][2]['sources'], isEmpty);
    expect(value!['rows'][0]['id'], 'a');
    expect(value!['rows'][1]['id'], 'b');
    await tester.ensureVisible(find.byKey(const ValueKey('fits-remove-row')));
    await tester.tap(find.byKey(const ValueKey('fits-remove-row')));
    await tester.pumpAndSettle();
    expect(value, observations());
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 768.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'reference rows are readable without mutation at $width / $brightness',
          (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final value = observations();
        await tester.pumpWidget(host(
            ProductSpecRowsField(
                fieldKey: 'reference',
                label: 'Medidas documentadas',
                schema: schema,
                value: value,
                onChanged: null),
            brightness: brightness));
        expect(find.byKey(const ValueKey('reference-add-row')), findsNothing);
        expect(
            find.byKey(const ValueKey('reference-remove-row')), findsNothing);
        expect(
            tester
                .widget<TextFormField>(
                    find.byKey(const ValueKey('reference-a-min')))
                .enabled,
            false);
        await tester
            .ensureVisible(find.byKey(const ValueKey('reference-row-b')));
        await tester.tap(find.byKey(const ValueKey('reference-row-b')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('reference-b-min')), findsOneWidget);
        expect(value, observations());
        expect(find.textContaining('schema_version'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
