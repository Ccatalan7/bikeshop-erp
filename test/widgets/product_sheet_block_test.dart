import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vinabike_erp/modules/inventory/services/product_sheet_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_sheet_block.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_sheet_reading_bar.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/widgets/vb_skeleton.dart';

/// Lo que contesta `product_sheet_v1` por el adaptador que nadie sabía si era
/// IS: qué recibe, qué falta y lo demás.
ProductSheet adapter({String? mount = 'IS'}) => ProductSheet.fromJson({
      'family': 'brake_mount_adapter',
      'family_name': 'Adaptador de cáliper',
      'rows': [
        {
          'section_key': 'primary',
          'spec_key': 'rear_rotor',
          'spec_label': 'Disco atrás',
          'display_value': '160',
          'unit': 'mm',
          'data_type': 'number',
          'highlight_rank': 3,
        },
        {
          'section_key': 'primary',
          'spec_key': 'caliper_mount',
          'spec_label': 'Recibe cáliper',
          'display_value': null,
          'data_type': 'single_select',
          'highlight_rank': 2,
        },
        {
          'section_key': 'primary',
          'spec_key': 'frame_mount',
          'spec_label': 'Se aperna a',
          'display_value': mount,
          'data_type': 'single_select',
          'highlight_rank': 1,
        },
        {
          'section_key': 'contents',
          'spec_key': 'bolts_included',
          'spec_label': 'Trae pernos',
          'display_value': 'No',
          'data_type': 'boolean',
          'highlight_rank': null,
        },
      ],
    });

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> show(
    WidgetTester tester,
    ProductSheetReader read, {
    Object? version,
    VoidCallback? onComplete,
    Brightness brightness = Brightness.light,
    double width = 400,
  }) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.pacific,
            brightness: brightness,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: ProductSheetBlock(
                  productId: 'p1',
                  version: version,
                  onComplete: onComplete,
                  read: read,
                ),
              ),
            ),
          ),
        ),
      );

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  for (final brightness in Brightness.values) {
    testWidgets('primero lo que decide, con lo que falta (${brightness.name})',
        (tester) async {
      var completed = 0;
      await show(tester, (_) async => adapter(),
          onComplete: () => completed++, brightness: brightness);
      await tester.pumpAndSettle();

      expect(find.text('IS'), findsOneWidget);
      expect(find.text('160 mm'), findsOneWidget);
      expect(find.text('Falta'), findsOneWidget);
      expect(
          top(tester, 'Se aperna a'), lessThan(top(tester, 'Recibe cáliper')));
      expect(
          top(tester, 'Recibe cáliper'), lessThan(top(tester, 'Disco atrás')));
      expect(find.text('Trae pernos'), findsNothing);

      await tester.tap(find.text('Ver todo (4)'));
      await tester.pump();
      expect(find.text('Trae pernos'), findsOneWidget);
      expect(find.text('Ver menos'), findsOneWidget);

      await tester.tap(find.text('Falta 1 dato'));
      expect(completed, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('se vuelve a leer al guardar el producto, sin parpadear',
      (tester) async {
    await show(tester, (_) async => adapter(mount: null), version: 1);
    await tester.pumpAndSettle();
    expect(find.text('Falta'), findsNWidgets(2));

    final answer = Completer<ProductSheet>();
    await show(tester, (_) => answer.future, version: 2);
    await tester.pump();
    expect(find.byType(VbSkeleton), findsNothing);
    expect(find.text('160 mm'), findsOneWidget);
    answer.complete(adapter());
    await tester.pumpAndSettle();
    expect(find.text('IS'), findsOneWidget);
  });

  testWidgets('si no se pudo leer, lo dice y se reintenta', (tester) async {
    var tries = 0;
    await show(tester, (_) async {
      if (++tries == 1) throw Exception('sin red');
      return adapter();
    });
    await tester.pumpAndSettle();
    expect(find.text('No se pudo leer la ficha'), findsOneWidget);
    await tester.tap(find.byKey(ProductSheetBlock.retryKey));
    await tester.pumpAndSettle();
    expect(find.text('IS'), findsOneWidget);
    expect(find.text('No se pudo leer la ficha'), findsNothing);
  });

  testWidgets('sin clase de pieza no ocupa lugar', (tester) async {
    await show(tester, (_) async => ProductSheet.fromJson({'rows': []}));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ProductSheetBlock)).height, 0);
  });

  testWidgets('un producto recién creado muestra sus datos cuando se leen',
      (tester) async {
    var looks = 0;
    await show(tester, (_) async {
      final done = ++looks > 1;
      final sheet = adapter(mount: done ? 'IS' : null);
      return ProductSheet(
        familyName: sheet.familyName,
        rows: sheet.rows,
        reading: ProductSheetReading(state: done ? 'done' : 'reading'),
      );
    }, onComplete: () {});
    await tester.pump();
    expect(find.text('Leyendo…'), findsOneWidget);
    expect(find.textContaining('Faltan'), findsNothing);

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.text('Leyendo…'), findsNothing);
    expect(find.text('IS'), findsOneWidget);
    expect(find.text('Falta 1 dato'), findsOneWidget);
    expect(looks, 2);
  });

  testWidgets('lo que no calzó se mira y queda listo', (tester) async {
    final seen = <String>[];
    const doubt = 'La foto muestra eje de 115 mm; el nombre dice 122,5 mm.';
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: Brightness.light),
      home: Scaffold(
        body: ProductSheetBlock(
          productId: 'p1',
          markSeen: (id) async => seen.add(id),
          read: (_) async => ProductSheet(
            familyName: 'Motor',
            rows: adapter().rows,
            reading: const ProductSheetReading(state: 'done', doubts: [doubt]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text(doubt), findsOneWidget);

    await tester.tap(find.text('Listo'));
    await tester.pump();
    expect(find.text(doubt), findsNothing);
    expect(seen, ['p1']);
  });

  testWidgets('en el editor se pide leer y se toman los datos', (tester) async {
    var taken = 0;
    var state = 'done';
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: Brightness.dark),
      home: Scaffold(
        body: ProductSheetReadingBar(
          title: const Text('Adaptador'),
          productId: 'p1',
          onRead: (_) async => taken++,
          status: (_) async => ProductSheetReading(
              state: state, written: state == 'done' ? 3 : 0),
          ask: (_) async {
            state = 'queued';
            return const ProductSheetReading(state: 'queued');
          },
        ),
      ),
    ));
    await tester.pump();
    expect(taken, 0, reason: 'abrir el producto no es pedir una lectura');

    await tester.tap(find.text('Leer ficha'));
    await tester.pump();
    expect(find.text('Leyendo…'), findsOneWidget);
    state = 'done';
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('3 datos leídos'), findsOneWidget);
    expect(taken, 1);
  });

  testWidgets('si la tienda no usa la lectura, no se ofrece', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ProductSheetReadingBar(
          title: const Text('Adaptador'),
          productId: 'p1',
          onRead: (_) async {},
          status: (_) async => null,
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Leer ficha'), findsNothing);
    expect(find.text('Adaptador'), findsOneWidget);
  });
}
