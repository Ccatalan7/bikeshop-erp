import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts_copy.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_parts_trail.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  // Con la columna de 46 fija, «mar 15» saltaba a una segunda línea que no se
  // ve y en la pantalla quedaba «mar» (2026-12-17, app real).
  for (final scale in [1.0, 1.3]) {
    testWidgets('ningún día del recorrido se corta (letra × $scale)',
        (tester) async {
      final now = DateTime(2026, 12, 17, 15); // jueves
      final moments = [
        JobPartMoment(
          'No hay en el taller',
          JobPartMomentState.done,
          at: DateTime(2026, 12, 17),
        ),
        JobPartMoment(
          'Pedido',
          JobPartMomentState.done,
          at: DateTime(2026, 12, 10),
        ),
        JobPartMoment(
          'Despachado',
          JobPartMomentState.done,
          at: DateTime(2026, 12, 15),
        ),
        JobPartMoment(
          'Llegó la caja',
          JobPartMomentState.now,
          at: DateTime(2026, 12, 16),
        ),
        const JobPartMoment('Puesto en la bici', JobPartMomentState.next),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: Brightness.light,
        ),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SizedBox(
              width: 420,
              child: JobPartsTrail(moments: moments, now: now),
            ),
          ),
        ),
      ));

      for (final day in ['jue 17', '10 dic', 'mar 15', 'mié 16']) {
        final paragraph = tester.renderObject<RenderParagraph>(find.text(day));
        expect(
          paragraph.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width + 0.5),
          reason: '«$day» no cabe en su columna',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
