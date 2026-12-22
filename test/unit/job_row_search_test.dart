import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/bikeshop/utils/job_row_search.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_directory.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

void main() {
  final job = MechanicJob(
    id: 'j',
    tenantId: 't',
    customerId: 'c',
    bikeId: 'a',
    jobNumber: 'PG-020',
    clientRequest: 'Revisar transmisión',
    diagnosis: 'Dirección suelta',
  );
  final customer = Customer(
    id: 'c',
    tenantId: 't',
    name: 'José Pérez',
    rut: '00.000.000-K',
    phone: '+56 9 0000 0000',
  );
  final bikes = {
    'a': Bike(id: 'a', tenantId: 't', customerId: 'c', brand: 'Oxford'),
  };
  final extra = MechanicJobBike(
    tenantId: 't',
    jobId: 'j',
    bikeId: 'b',
    workRequested: 'Ajustar piñón',
  )..bike = Bike(id: 'b', tenantId: 't', customerId: 'c', brand: 'Azul');
  final item = MechanicJobItem(
    tenantId: 't',
    jobId: 'j',
    productName: 'Cámara de ruta',
  );
  bool finds(String text) => RowSearch(text).matchesJob(
        job,
        customer: customer,
        bikes: bikes,
        links: [extra],
        items: [item],
      );

  test('Cruza cliente, bici, solicitud y folio en una misma fila', () {
    expect(finds('jose'), isTrue);
    expect(finds('perez oxford'), isTrue);
    expect(finds('OXFORD transmision pg-020 PEREZ'), isTrue);
    expect(finds('oxford 900000000'), isTrue);
    expect(finds('00000000k jose'), isTrue);
    expect(finds('perez oxford ausente'), isFalse);
  });

  test('La ficha sin bicicleta conserva teléfono, RUT y datos de la solicitud',
      () {
    final component = MechanicJob(
      tenantId: 't',
      customerId: 'c',
      subjectNotes: 'Reparar maza',
    );
    bool matches(String query) =>
        RowSearch(query).matchesJob(component, customer: customer);

    expect(matches('9 0000 maza perez'), isTrue);
    expect(matches('maza 00000000k'), isTrue);
    expect(matches('maza oxford'), isFalse);
    expect(matches('900000001'), isFalse);
  });

  test('Incluye la bici adicional y los productos sólo si están cargados', () {
    expect(finds('azul pinon camara'), isTrue);
    expect(RowSearch('camara').matchesJob(job), isFalse);
    expect(RowSearch('direccion pg-020').matchesJob(job), isTrue);
    expect(RowSearch('   ').matchesJob(job), isTrue);
  });

  test('Trabajos, Clientes y Bicicletas encuentran la misma relación', () {
    final owner = buildCustomerDirectory(
      customers: [customer],
      bikes: bikes.values.toList(),
      jobs: [job],
      jobBikesByJobId: const {},
      invoices: const [],
    ).single;
    final bike = buildBikeDirectoryEntries(
      bikes: bikes.values.toList(),
      customersById: {'c': customer},
      jobs: [job],
      jobBikesByJobId: const {},
    ).single;

    for (final query in [
      'OXFORD jose perez',
      '00000000k oxford',
      '900000000 perez'
    ]) {
      expect(finds(query), isTrue, reason: query);
      expect(customerDirectorySearchScore(owner, query), greaterThan(0),
          reason: query);
      expect(selectDirectoryRows([bike], query: query), hasLength(1),
          reason: query);
    }
  });
}
