import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart' as crm;
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/pos/pages/pos_dashboard_page.dart';

class _Customers extends Fake with ChangeNotifier implements CustomerService {
  final searches = <String>[];

  @override
  Future<List<crm.Customer>> searchCustomers(String term,
      {bool activeOnly = false, int limit = 50, int offset = 0}) async {
    expect(activeOnly, isTrue);
    searches.add(term);
    return [
      crm.Customer(
          id: '1',
          tenantId: 't',
          name: term.isEmpty ? 'Ficha inicial' : 'Ficha encontrada',
          rut: '')
    ];
  }
}

void main() {
  testWidgets('al tocar el campo vacío salen los primeros nombres',
      (tester) async {
    final service = _Customers();
    final chosen = <String?>[];
    await tester.pumpWidget(ChangeNotifierProvider<CustomerService>.value(
      value: service,
      child: MaterialApp(
        home: Scaffold(
          body: PosCustomerField(
            value: null,
            onChanged: (customer) async => chosen.add(customer?.id),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(service.searches, isEmpty, reason: 'nada antes de tocarlo');

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('Ficha inicial'), findsOneWidget);
    expect(service.searches, ['']);

    await tester.enterText(find.byType(TextField), 'fi');
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'fich');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(service.searches, ['', 'fich'], reason: 'una por pausa');
    await tester.tap(find.text('Ficha encontrada'));
    await tester.pumpAndSettle();
    expect(chosen, ['1']);
    await tester.pump(const Duration(milliseconds: 300));
  });
}
