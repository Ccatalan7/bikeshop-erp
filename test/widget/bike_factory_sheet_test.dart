import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_factory_sheet.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_catalog.dart';
import '../support/frame_capture.dart';

/// La ficha de fábrica que se aprendió de una foto, para leerla.
void main() {
  setUpAll(prepareFrameCapture);
  final model = factorySheet('xtrada', 'Xtrada 6', '2027', brand: 'Polygon', {
    'type': 'mountain_hardtail',
    'wheel': '29"',
    'speeds': '1x12',
    'brakes': 'hydraulic_disc',
    'brake_levers': 'Shimano BL-MT200',
    'groupset': 'Shimano Deore',
    'rear_derailleur': 'Shimano Deore RD-M6100',
    'cassette': 'Shimano CS-M6100 10-51',
    'crankset': 'Samox RAC61C-018S-C55',
    'fork': 'X-Fusion Migo 32',
    'fork_travel_mm': '120',
    'tires': 'WTB Trail Boss 29x2.25',
    'seatpost_diameter_mm': '30.9',
  });

  for (final (name, size, brightness) in [
    ('computador', const Size(1200, 900), Brightness.light),
    ('telefono', const Size(390, 844), Brightness.dark),
  ]) {
    testWidgets('la ficha de fábrica se lee en el $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                  onPressed: () => showBikeFactorySheet(context, model),
                  child: const Text('Abrir')),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Polygon Xtrada 6'), findsOneWidget);
      expect(find.text('Versión de fábrica · 2027'), findsOneWidget);
      expect(find.text('Disco hidráulico'), findsOneWidget);
      expect(find.text('120\u00a0mm'), findsOneWidget);
      expect(find.byKey(const ValueKey('bike-factory-page')), findsNothing,
          reason: 'sin página no se ofrece abrirla');
      await captureFrame('ficha-de-fabrica-$name');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Polygon Xtrada 6'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
