import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_intake.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_intake_parts.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
}) async {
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
  testWidgets('un chip dice si está elegido y mide 48 en pantalla táctil',
      (tester) async {
    var taps = 0;
    await _pump(
      tester,
      Row(
        children: [
          JobIntakeChip(
            key: const ValueKey('touch'),
            label: 'Trek 820',
            selected: true,
            touch: true,
            onTap: () => taps++,
          ),
          const SizedBox(width: 8),
          JobIntakeChip(
            key: const ValueKey('desk'),
            label: 'Otra bicicleta',
            selected: false,
            onTap: () => taps++,
          ),
          const SizedBox(width: 8),
          const JobIntakeChip(
            key: ValueKey('off'),
            label: 'Aprobó en el mesón',
            selected: false,
            onTap: null,
          ),
        ],
      ),
    );

    expect(tester.getSize(find.byKey(const ValueKey('touch'))).height,
        greaterThanOrEqualTo(48));
    expect(tester.getSize(find.byKey(const ValueKey('desk'))).height,
        greaterThanOrEqualTo(38));

    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byKey(const ValueKey('touch'))),
      matchesSemantics(
        label: 'Trek 820',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('off'))),
      matchesSemantics(
        label: 'Aprobó en el mesón',
        isButton: true,
        hasSelectedState: true,
        hasEnabledState: true,
      ),
    );
    handle.dispose();

    await tester.tap(find.text('Otra bicicleta'));
    await tester.tap(find.text('Aprobó en el mesón'));
    expect(taps, 1, reason: 'Un chip sin acción no responde.');
  });

  testWidgets('las pestañas de «Deja» cambian lo que deja el cliente',
      (tester) async {
    var selected = JobIntakeLeaves.bike;
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => JobIntakeTabs<JobIntakeLeaves>(
          values: JobIntakeLeaves.values,
          selected: selected,
          labelOf: (value) => value.label,
          keyOf: (value) => ValueKey('leaves-${value.name}'),
          onSelected: (value) => setState(() => selected = value),
        ),
      ),
    );

    for (final leaves in JobIntakeLeaves.values) {
      expect(find.text(leaves.label), findsOneWidget);
    }
    await tester.tap(find.text('Sólo cotiza'));
    await tester.pump();
    expect(selected, JobIntakeLeaves.quoteOnly);

    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byKey(const ValueKey('leaves-quoteOnly'))),
      matchesSemantics(
        label: 'Sólo cotiza',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('la sección lleva su rótulo como encabezado, también en oscuro',
      (tester) async {
    for (final brightness in Brightness.values) {
      await _pump(
        tester,
        const JobIntakeSection(
          label: 'Presupuesto',
          trailing: Text(r'$25.000'),
          children: [Text('líneas')],
        ),
        brightness: brightness,
      );
      expect(find.text('PRESUPUESTO'), findsOneWidget);
      expect(find.text(r'$25.000'), findsOneWidget);
      expect(find.text('líneas'), findsOneWidget);
    }
  });
}
