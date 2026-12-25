import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/models/hr_models.dart';
import 'package:vinabike_erp/modules/hr/pages/employee_list_page.dart';

/// La tarjeta de Trabajadores en un celular: con un nombre o un correo largo se
/// salía por la derecha, debajo de los botones (2026-12-25).
void main() {
  for (final width in [320.0, 412.0, 1200.0]) {
    testWidgets('cabe entera en ${width.round()}', (tester) async {
      tester.view
        ..physicalSize = Size(width, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EmployeeListCard(
            employee: Employee(
              id: 'e-1',
              tenantId: 't-1',
              employeeNumber: 'EMP001',
              firstName: 'Persona Inventada',
              lastName: 'De Apellido Bastante Largo',
              rut: '11.111.111-1',
              email: 'una.persona.con.correo.muy.largo@example.invalid',
              jobTitle: 'Mecánica',
              status: EmployeeStatus.onLeave,
            ),
            departments: const [],
            onEdit: () {},
            onRetire: () {},
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(find.text('Con licencia'), findsOneWidget);
      expect(find.byTooltip('Editar'), findsOneWidget);
    });
  }
}
