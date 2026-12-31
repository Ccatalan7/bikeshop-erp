import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  for (final (name, width, letters) in const [
    ('celular', 352.0, 1.0),
    ('celular angosto', 328.0, 1.0),
    ('letra grande', 352.0, 1.3),
    ('letra muy grande', 328.0, 2.0),
    ('computador', 900.0, 1.0),
  ]) {
    testWidgets('las cuatro de «Deja» se ven enteras: $name', (tester) async {
      await _pump(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(letters)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: JobIntakeTabs<JobIntakeLeaves>(
                values: JobIntakeLeaves.values,
                selected: JobIntakeLeaves.bike,
                labelOf: (value) => value.label,
                touch: true,
                keyOf: (value) => ValueKey(value),
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final edge =
          tester.getTopLeft(find.byType(JobIntakeTabs<JobIntakeLeaves>));
      Rect? before;
      for (final value in JobIntakeLeaves.values) {
        final word = tester.getRect(find.text(value.label));
        expect(word.right, lessThanOrEqualTo(edge.dx + width + .5),
            reason: value.label);
        expect(
            tester
                .renderObject<RenderParagraph>(find.text(value.label))
                .didExceedMaxLines,
            isFalse,
            reason: 'la palabra entera: ${value.label}');
        if (before != null) {
          expect(word.left - before.right, inInclusiveRange(9.5, 22.5),
              reason: 'separada de la anterior: ${value.label}');
        }
        expect(tester.getSize(find.byKey(ValueKey(value))).height,
            greaterThanOrEqualTo(48));
        before = word;
      }
    });
  }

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

  group('el cierre de «Recibir»', () {
    testWidgets('sin nada pedido por agregar, el de siempre', (tester) async {
      for (final compact in [false, true]) {
        await _pump(
          tester,
          JobIntakeSubmit(
              label: 'Recibir', total: 0, compact: compact, onSubmit: () {}),
        );
        expect(find.text('Recibir'), findsOneWidget);
        expect(find.text('Cancelar'), compact ? findsNothing : findsOneWidget);
        expect(find.text(r'$0'), compact ? findsOneWidget : findsNothing);
      }
    });

    testWidgets('dice lo que entra y lo que falta', (tester) async {
      final taps = <String>[];
      Widget submit({double total = 0, bool approximate = false}) =>
          JobIntakeSubmit(
            label: 'Recibir',
            total: total,
            asked: 8000,
            approximate: approximate,
            onSubmit: () => taps.add('solo'),
            onWithAsked: () => taps.add('con lo pedido'),
          );
      await _pump(tester, submit());
      await tester.tap(find.text('Recibir sin precio'));
      await tester.tap(find.text(r'Recibir · $8.000'));
      expect(taps, ['solo', 'con lo pedido']);

      await _pump(tester, submit(total: 4000, approximate: true));
      expect(find.text(r'Recibir con $4.000'), findsOneWidget);
      expect(find.text(r'Recibir · ≈ $12.000'), findsOneWidget);
    });

    testWidgets('en un celular angosto y con la letra grande cabe entero',
        (tester) async {
      tester.view
        ..physicalSize = const Size(360, 780)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        MediaQuery(
          data: const MediaQueryData(
              size: Size(360, 780), textScaler: TextScaler.linear(1.4)),
          child: JobIntakeSubmit(
            label: 'Recibir',
            total: 118000,
            asked: 28000,
            approximate: true,
            compact: true,
            onSubmit: () {},
            onWithAsked: () {},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final key in ['job-intake-submit', 'job-intake-submit-asked']) {
        final box = tester.getRect(find.byKey(ValueKey(key)));
        expect(box.left, greaterThanOrEqualTo(0));
        expect(box.right, lessThanOrEqualTo(360));
        expect(box.height, greaterThanOrEqualTo(48));
      }
    });
  });
}
