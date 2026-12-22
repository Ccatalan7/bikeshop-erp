import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_color_field.dart';

/// Elige colores como una persona: abre el campo, toca y cierra. Tocar uno que ya estaba
/// lo saca. No espera a que todo se quede quieto: la foto puede estar leyéndose al lado.
Future<void> pickBikeColor(WidgetTester tester, List<String> names) async {
  Future<void> settle() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  await tester.ensureVisible(find.byType(BikeColorField));
  await settle();
  await tester.tap(find.byType(BikeColorField));
  await settle();
  for (final name in names) {
    await tester.tap(find.byKey(ValueKey('bike-color-$name')));
    await settle();
  }
  await tester.tap(find.byKey(const ValueKey('bike-color-done')));
  await settle();
}
