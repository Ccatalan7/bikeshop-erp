import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/brake_canonical_data.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bikeshop_multi_select_picker_field.dart';

void main() {
  testWidgets('Sin síntomas reemplaza todas las marcas y se puede retirar',
      (tester) async {
    var selection = <String>['noise', 'rubbing'];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => BikeshopMultiSelectPickerField(
            options:
                serviceQuestionOptionsFromMap(kBrakeDiagnosisSymptomLabels),
            selectedValues: selection,
            exclusiveValue: kBrakeNoSymptoms,
            dialogTitle: 'Freno delantero',
            onChanged: (v) =>
                setState(() => selection = brakeDiagnosisSymptoms(v)),
          ),
        ),
      ),
    ));

    Future<void> apply(List<String> choices) async {
      await tester.tap(find.byType(BikeshopMultiSelectPickerField));
      await tester.pumpAndSettle();
      for (final label in choices) {
        await tester.tap(find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(label),
        ));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Aplicar'));
      await tester.pumpAndSettle();
    }

    await apply(['Sin síntomas']);
    expect(selection, ['none']);
    await apply(['Ruido', 'Poca potencia']);
    expect(selection, ['noise', 'low_power']);
    await apply(['Sin síntomas', 'Sin síntomas']);
    expect(selection, isEmpty);
  });
}
