import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/client_data_draft.dart';

// El lápiz de «Seleccionar Cliente», en el trabajo, partía de la lista, que no
// trae la dirección: guardar el teléfono la borraba, y vaciar un dato no lo
// borraba (2026-12-23).

final _row = {
  'id': 'cliente-1',
  'tenant_id': 'taller-1',
  'name': 'Ana Pérez',
  'phone': '+56 9 1111 2222',
  'email': 'ana@example.invalid',
  'address': 'Calle Uno 123',
  'created_at': '2026-01-02T12:00:00Z',
  'updated_at': '2026-02-03T12:00:00Z',
};

void main() {
  test('the list row does not know the address', () {
    expect(Customer.listPreviewSelect.split(','), isNot(contains('address')));
  });

  test('editing one field writes only that field, and an emptied one clears',
      () {
    final draft = ClientDataDraft(ClientRecord.fromRow(_row))
      ..set(ClientDataField.name, 'Ana Pérez')
      ..set(ClientDataField.phone, '+56 9 3333 4444')
      ..set(ClientDataField.email, '')
      ..set(ClientDataField.address, 'Calle Uno 123');

    expect(draft.changes, {'phone': '+56 9 3333 4444', 'email': null});
  });

  test('the saved record becomes the customer of the job', () {
    final customer = Customer.fromRecord(ClientRecord.fromRow(_row));

    expect(customer.id, 'cliente-1');
    expect(customer.address, 'Calle Uno 123');
    expect(customer.createdAt.toUtc(), DateTime.utc(2026, 1, 2, 12));
  });

  test('the job editor opens the record and no screen rewrites the whole row',
      () {
    final form = File('lib/modules/bikeshop/pages/mechanic_job_form_page.dart')
        .readAsStringSync();
    final start = form.indexOf('Future<void> _startEditCustomer(');
    expect(start, greaterThan(0));
    expect(form.substring(start, start + 500), contains('getClientRecord(id)'));
    final service = File('lib/modules/crm/services/customer_service.dart')
        .readAsStringSync();
    expect(service, isNot(contains('updateCustomer(')));
  });
}
