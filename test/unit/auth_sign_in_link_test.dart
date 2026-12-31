import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';

import '../support/sign_in_links.dart';

/// La app muestra «Cargando…» mientras no sepa si hay sesión, y con sesión,
/// mientras no sepa de quién es. Las dos esperas se quedaban para siempre al
/// entrar por un enlace (2026-12-30): «Olvidé mi contraseña» no pedía otra en
/// Android ni en el Mac, y uno vencido no abría nada, tampoco en la web.
void main() {
  final links = SignInLinks();
  setUpAll(links.start);
  tearDown(links.reset);

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('un enlace vencido que abre la app la deja en la entrada', () async {
    links.tap(spentLink);
    await settle();
    final auth = AuthService();
    addTearDown(auth.dispose);
    var told = 0;
    auth.addListener(() => told++);
    await settle();
    expect(auth.isInitializing, isFalse);
    expect(auth.isAuthenticated, isFalse);
    expect(told, greaterThan(0), reason: 'sin aviso, la pantalla no cambia');
  });

  test('uno pedido en otro equipo también', () async {
    // Este equipo no tiene la llave con que se pidió.
    links.tap('vinabike://app/reset-password?code=de-otro');
    await settle();
    final auth = AuthService();
    addTearDown(auth.dispose);
    await settle();
    expect(auth.isInitializing, isFalse);
    expect(auth.isAuthenticated, isFalse);
  });

  test('un enlace bueno pide otra contraseña sabiendo quién es', () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await settle();
    await auth.sendPasswordResetEmail('ana@example.com');

    links.tap('vinabike://app/reset-password?code=bueno');
    await settle();
    expect(auth.isPasswordRecovery, isTrue);
    expect(auth.currentUser?.id, ana);
    expect(auth.isStaff, isTrue);
    expect(auth.isAccessProfileLoaded, isTrue);
  });

  test('si volver a leer quién es falla, sigue siendo del equipo', () async {
    // Queda la sesión de la prueba anterior.
    final auth = AuthService();
    addTearDown(auth.dispose);
    await settle();
    expect(auth.isStaff, isTrue);
    links.isBroken = true;
    await auth.refreshStaffProfile();
    expect(auth.accessError, isNotNull);
    expect(auth.isStaff, isTrue);
  });

  test('en la web el código ya viene cambiado por la sesión', () async {
    // Queda la sesión de la prueba anterior: la web parte con ella.
    expect(Supabase.instance.client.auth.currentSession, isNotNull);
    AuthService.captureInitialUrl(
      'https://taller.example/reset-password?code=bueno',
    );
    final auth = AuthService();
    addTearDown(auth.dispose);
    await settle();
    expect(auth.isPasswordRecovery, isTrue);
    expect(auth.isAccessProfileLoaded, isTrue);
  });
}
