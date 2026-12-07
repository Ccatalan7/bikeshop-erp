import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_approval_difference_bar.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

// B3.2: «Aprobado · Actual · +$X» arriba de las líneas, con el sí al cambio
// en un toque. Claro, oscuro y teléfono.

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 900,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ));
}

void main() {
  test('sólo aparece cuando lo de hoy supera lo aprobado', () {
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 40000),
      isTrue,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 28000),
      isFalse,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 24000),
      isFalse,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: null, currentTotal: 40000),
      isFalse,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'dice lo aprobado, lo de hoy y cuánto sube (${brightness.name})',
        (tester) async {
      JobApprovalChannel? chosen;
      await _pump(
        tester,
        JobApprovalDifferenceBar(
          approvedTotal: 28000,
          currentTotal: 40000,
          onRegister: (channel) => chosen = channel,
        ),
        brightness: brightness,
      );
      expect(
        find.bySemanticsLabel(r'Aprobado $28.000 · Actual $40.000 · +$12.000'),
        findsOneWidget,
      );
      await tester.tap(find.text('Registrar aprobación'));
      await tester.pumpAndSettle();
      expect(find.text('Por teléfono'), findsOneWidget);
      expect(find.text('No aceptó…'), findsNothing);
      await tester.tap(find.text('Por teléfono'));
      await tester.pumpAndSettle();
      expect(chosen, JobApprovalChannel.phone);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cabe en un teléfono, con el botón de 48', (tester) async {
    await _pump(
      tester,
      JobApprovalDifferenceBar(
        approvedTotal: 1280000,
        currentTotal: 1452990,
        onRegister: (_) {},
      ),
      width: 360,
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(VbButton)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      find.bySemanticsLabel(
        r'Aprobado $1.280.000 · Actual $1.452.990 · +$172.990',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sin quien registre, no ofrece el menú', (tester) async {
    await _pump(
      tester,
      const JobApprovalDifferenceBar(approvedTotal: 28000, currentTotal: 40000),
    );
    expect(find.text('Registrar aprobación'), findsNothing);
  });
}
