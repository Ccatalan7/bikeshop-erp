import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';
import 'package:vinabike_erp/shared/screens/dashboard_screen.dart';

CurrentUserProfile _who(String role) => CurrentUserProfile(
      userId: 'user-1',
      email: 'user@example.com',
      emailVerified: true,
      displayName: 'Usuario',
      tenantId: 'tenant-1',
      tenantName: 'Taller',
      tenantSubdomain: 'taller',
      role: role,
      permissions: const {},
      employeeLinkState: EmployeeLinkState.unlinked,
      employee: null,
    );

void main() {
  test('mientras no se sabe quién abrió, no hay vista que pedir', () {
    expect(homeViewsFor(null, arriving: true), isNull);
  });

  test('a quien no ve la plata no le parte en Finanzas', () {
    expect(homeViewsFor(_who('mechanic'), arriving: false),
        [HomeView.shop, HomeView.products]);
    expect(homeViewsFor(_who('admin'), arriving: false),
        [HomeView.finance, HomeView.shop, HomeView.products]);
  });

  test('volver a leer el perfil no vacía el Inicio', () {
    expect(homeViewsFor(_who('admin'), arriving: true),
        [HomeView.finance, HomeView.shop, HomeView.products]);
  });

  test('si no se pudo saber, se ofrece todo y la base decide', () {
    expect(homeViewsFor(null, arriving: false), hasLength(3));
  });
}
