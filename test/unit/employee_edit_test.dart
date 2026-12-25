import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/models/hr_models.dart';

/// Lo que se escribe al editar a un trabajador, y con qué estado se filtra.
void main() {
  Map<String, dynamic> row([Map<String, dynamic> changes = const {}]) => {
        'id': 'e-1',
        'tenant_id': 't-1',
        'user_id': 'u-1',
        'employee_number': 'EMP001',
        'first_name': 'Persona',
        'last_name': 'Prueba',
        'phone': '+56 9 0000 0000',
        'job_title': 'Mecánica',
        'employment_type': 'part_time',
        'status': 'active',
        'hire_date': '2026-01-05',
        'termination_date': null,
        'hourly_rate': 3000,
        'notes': 'Prefiere la mañana',
        'created_at': '2026-01-05T12:00:00Z',
        'updated_at': '2026-01-05T12:00:00Z',
        ...changes,
      };

  test('guardar sin cambios no escribe nada', () {
    expect(
        Employee.fromMap(row()).changesFrom(Employee.fromMap(row())), isEmpty);
  });

  test('sólo viaja lo que cambió, y nunca la fecha de creación', () {
    final after = Employee.fromMap(row({
      'hourly_rate': 3500,
      'created_at': '2026-12-25T06:00:00Z',
      'updated_at': '2026-12-25T06:00:00Z',
      'user_id': null,
    }));
    expect(after.changesFrom(Employee.fromMap(row())), {'hourly_rate': 3500.0});
  });

  test('un dato que se vacía se borra', () {
    final after = Employee.fromMap(row({'phone': null, 'notes': null}));
    expect(after.changesFrom(Employee.fromMap(row())),
        {'phone': null, 'notes': null});
  });

  test('el estado se filtra con el valor que guarda la base', () {
    expect(EmployeeStatus.values.map((status) => status.storageValue),
        ['active', 'inactive', 'on_leave', 'terminated']);
    for (final status in EmployeeStatus.values) {
      final employee = Employee.fromMap(row({'status': status.storageValue}));
      expect(employee.status, status);
      expect(employee.toMap()['status'], status.storageValue);
    }
  });

  test('las horas trabajadas no traen puntualidad ni horas extra', () {
    final summary = EmployeeHoursSummary.fromMap({
      'total_days_worked': 4,
      'total_hours': 26.5,
      'average_hours_per_day': 6.63,
      'total_overtime': 3,
      'late_arrivals': 4,
    });
    expect(summary.totalHours, 26.5);
    expect(summary.averageHoursPerDay, 6.63);
    expect(summary.estimatedEarnings(3000), 79500);
  });
}
