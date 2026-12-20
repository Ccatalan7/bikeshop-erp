import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/crm/widgets/customer_picker.dart';

class _Customers extends Fake with ChangeNotifier implements CustomerService {
  final searches = <String>[];
  final lateResult = Completer<List<Customer>>();
  bool fail = false;
  bool expectedActive = true;

  @override
  Future<List<Customer>> searchCustomers(String term,
      {bool activeOnly = false, int limit = 50, int offset = 0}) async {
    expect(activeOnly, expectedActive);
    searches.add(term);
    if (fail) throw Exception('desconectado');
    if (term == 'an') return lateResult.future;
    return [
      Customer(
          id: '1',
          tenantId: 't',
          name: term.isEmpty ? 'Ficha inicial' : 'Ficha encontrada',
          rut: '')
    ];
  }
}

void main() {
  testWidgets(
      'sólo al abrir, agrupa teclas y descarta una búsqueda vieja sin teléfono',
      (tester) async {
    final service = _Customers();
    final chosen = <String?>[];
    await tester.pumpWidget(ChangeNotifierProvider<CustomerService>.value(
      value: service,
      child: MaterialApp(
          home: Scaffold(
              body: CustomerPickerField(
        label: 'Cliente',
        value: 'Preseleccionado',
        activeOnly: true,
        onChanged: (customer) => chosen.add(customer?.id),
      ))),
    ));
    expect(service.searches, isEmpty);
    await tester.tap(find.text('Preseleccionado'));
    await tester.pumpAndSettle();
    expect(service.searches, ['']);
    expect(find.text('Ficha inicial'), findsOneWidget);
    final input = find.byType(TextField);
    await tester.enterText(input, 'an');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(input, 'ana');
    await tester.pump();
    await tester.enterText(input, 'anab');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    service.lateResult.complete([]);
    await tester.pumpAndSettle();
    expect(service.searches, ['', 'an', 'anab']);
    expect(find.text('Ficha inicial'), findsNothing);
    await tester.tap(find.text('Ficha encontrada'));
    await tester.pumpAndSettle();
    expect(chosen, ['1']);
    await tester.tap(find.byTooltip('Quitar cliente'));
    await tester.pumpAndSettle();
    expect(chosen, ['1', null]);
  });

  testWidgets('una falla permite reintentar y salir sin cambiar al cliente',
      (tester) async {
    final service = _Customers()..fail = true;
    await tester.pumpWidget(ChangeNotifierProvider<CustomerService>.value(
      value: service,
      child: MaterialApp(
          home: Scaffold(
              body: CustomerPickerField(
        label: 'Simulación',
        value: 'Actual',
        activeOnly: true,
        onChanged: (_) => fail('el selector se cerró sin elegir'),
      ))),
    ));
    await tester.tap(find.text('Actual'));
    await tester.pumpAndSettle();
    service.fail = false;
    await tester.tap(find.text('Reintentar la búsqueda de clientes'));
    await tester.pumpAndSettle();
    expect(find.text('Ficha inicial'), findsOneWidget);
    expect(service.searches, ['', '']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Actual'), findsOneWidget);
  });

  testWidgets(
      'la venta elige la ficha creada aunque no esté en los primeros resultados',
      (tester) async {
    final service = _Customers()..expectedActive = false;
    Customer? selected;
    await tester.pumpWidget(ChangeNotifierProvider<CustomerService>.value(
      value: service,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected =
                    await showCustomerPicker(context, onCreate: (name) async {
                  return Customer(
                      id: 'alta', name: name, tenantId: 't', rut: '');
                });
              },
              child: const Text('Elegir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).last, '  Alta sin teléfono  ');
    await tester.tap(find.byTooltip('Crear cliente'));
    await tester.pumpAndSettle();
    expect(selected?.id, 'alta');
    expect(selected?.name, 'Alta sin teléfono');
    expect(service.searches, ['']);
  });
}
