import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

void main() {
  test('las pantallas encendidas se leen por su nombre', () {
    expect(NewScreens.parse(null), isEmpty);
    expect(NewScreens.parse(''), isEmpty);
    expect(NewScreens.parse('cobrar, gastos,'), {'cobrar', 'gastos'});
  });

  test('cobrar y pagar una compra tienen su nombre en la pestaña', () {
    // Decía «Payment»: sin su nombre, la pestaña toma el último pedazo de la
    // dirección.
    expect(getRouteTitle('/sales/invoices/x/payment'), 'Cobrar');
    expect(getRouteTitle('/purchases/invoices/x/payment'), 'Pagar compra');
  });
}
