import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_declined_lines.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// B3.1: lo que el cliente no aceptó, bajo las líneas del trabajo, con
// «Deshacer»; y el diálogo que lo registra. Claro, oscuro y teléfono.

JobLineApproval _declined(String id, String name, double price,
        {String? note}) =>
    JobLineApproval.fromMap({
      'item_id': 'item-$id',
      'state': 'declined',
      'product_name': name,
      'quantity': 1,
      'unit_price': price,
      'total_price': price,
      'declined_id': id,
      'declined_at': '2026-12-07T13:32:00Z',
      'note': note,
    })!;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 700);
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
  final lines = [
    _declined('d1', 'Eje trasero', 12000, note: 'Lo cambia después'),
    _declined('d2', 'Cámara 29', 7000),
  ];

  for (final brightness in Brightness.values) {
    testWidgets('dice cuántas, cuánto y cada una (${brightness.name})',
        (tester) async {
      JobLineApproval? restored;
      await _pump(
        tester,
        JobDeclinedLines(lines: lines, onRestore: (line) => restored = line),
        brightness: brightness,
      );
      expect(find.text('No aceptó · 2'), findsOneWidget);
      expect(find.text(r'$19.000'), findsOneWidget);
      expect(find.text(r'1 × $12.000 · lun 07-12, 10:32'), findsOneWidget);
      expect(find.text('Lo cambia después'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          r'No aceptó · Eje trasero · 1 × $12.000 · lun 07-12, 10:32 · '
          'Lo cambia después',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('job-declined-restore-d2')));
      expect(restored?.declinedId, 'd2');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mientras una vuelve, ninguna otra se toca', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      JobDeclinedLines(lines: lines, busyId: 'd1', onRestore: (_) => taps++),
    );
    await tester.tap(find.byKey(const ValueKey('job-declined-restore-d2')));
    expect(taps, 0);
  });

  testWidgets('sin nada que no aceptó, no ocupa lugar', (tester) async {
    await _pump(tester, const JobDeclinedLines(lines: []));
    expect(find.byKey(const ValueKey('job-declined-lines')), findsNothing);
  });

  testWidgets('cabe en un teléfono, con «Deshacer» de 48', (tester) async {
    await _pump(
      tester,
      JobDeclinedLines(
        lines: [
          _declined(
            'd3',
            'Neumático Maxxis Ardent 29 x 2.40 EXO TR plegable negro',
            38990,
            note: 'Prefiere esperar a que se gaste el que tiene puesto',
          ),
        ],
        onRestore: (_) {},
      ),
      width: 360,
    );
    expect(tester.takeException(), isNull);
    final button =
        tester.getSize(find.byKey(const ValueKey('job-declined-restore-d3')));
    expect(button.height, greaterThanOrEqualTo(48));
  });

  testWidgets('el diálogo devuelve el motivo, o nada si se cancela',
      (tester) async {
    String? result = 'sin abrir';
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showJobLineDeclineDialog(
              context,
              lineName: 'Eje trasero',
              quantity: 1,
              unitPrice: 12000,
            );
          },
          child: const Text('abrir'),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('No aceptó · Eje trasero'), findsOneWidget);
    expect(find.text(r'1 × $12.000 · $12.000'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('job-line-decline-note')),
      '  Lo cambia después  ',
    );
    await tester.tap(find.byKey(const ValueKey('job-line-decline-confirm')));
    await tester.pumpAndSettle();
    expect(result, 'Lo cambia después');

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
