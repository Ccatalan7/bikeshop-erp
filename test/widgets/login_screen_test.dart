import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/auth/pages/accept_invitation_page.dart';
import 'package:vinabike_erp/modules/worker_portal/pages/worker_login_page.dart';
import 'package:vinabike_erp/modules/worker_portal/pages/worker_password_reset_page.dart';
import 'package:vinabike_erp/shared/screens/login_screen.dart';
import 'package:vinabike_erp/shared/screens/reset_password_screen.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

const _computer = Size(1280, 800);
const _phone = Size(412, 915);

User _user(String email) => User(
      id: 'ana',
      email: email,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-12-30T12:00:00Z',
    );

/// La invitación de Ana, de mecánica.
class _Desk extends InvitationDesk {
  _Desk({this.hasAccount = false, this.signedInEmail});

  final bool hasAccount;
  bool found = true;
  bool offline = false;
  final accepted = <String>[];

  @override
  final String? signedInEmail;

  @override
  Future<Map<String, dynamic>?> lookUp(String token) async {
    if (offline) throw Exception('SocketException: Failed host lookup: x.co');
    if (!found) return null;
    return {
      'email': 'ana@example.com',
      'role': 'mechanic',
      'shop_name': 'Taller Norte',
      'account_exists': hasAccount,
    };
  }

  @override
  Future<void> accept(String token) async => accepted.add(token);
}

/// Entra con esa contraseña y con ninguna otra.
class _Auth extends Fake with ChangeNotifier implements AuthService {
  final asked = <(String, String)>[];
  final links = <String>[];
  final changed = <String>[];
  final created = <(String, String, String)>[];
  int closed = 0;
  int google = 0;
  bool offline = false;
  bool recovering = false;

  @override
  Session? currentSession;

  @override
  bool isStaff = false;

  @override
  Object? accessError;

  @override
  bool get isWorker => false;

  @override
  bool get isAccessProfileLoaded => currentSession != null;

  /// Entró Ana, y todavía no se sabe si es del equipo.
  void someoneEntered({Object? butCouldNotRead}) {
    currentSession = Session(
      accessToken: 'una',
      tokenType: 'bearer',
      user: _user('ana@example.com'),
    );
    accessError = butCouldNotRead;
    notifyListeners();
  }

  @override
  Future<void> refreshStaffProfile() async {
    accessError = null;
    isStaff = true;
    notifyListeners();
  }

  @override
  bool get isPasswordRecovery => recovering;

  void theLinkOpened() {
    recovering = true;
    notifyListeners();
  }

  @override
  Future<User> signInWithEmailAndPassword(String email, String password) async {
    asked.add((email, password));
    if (password != 'la-buena') {
      throw const AuthException('Invalid login credentials');
    }
    return _user(email);
  }

  /// En la app sólo abre el navegador: lo demás pasa allá.
  @override
  Future<bool> signInWithGoogle() async {
    google++;
    return true;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    links.add(email);
    if (offline) {
      throw AuthRetryableFetchException(
        message: 'ClientException with SocketException: Failed host lookup',
      );
    }
    if (email != 'ana@example.com') {
      throw const AuthApiException('User not found', statusCode: '404');
    }
  }

  @override
  Future<AuthResponse> signUpStaffInvitation({
    required String email,
    required String password,
    required String invitationToken,
  }) async {
    created.add((email, password, invitationToken));
    return AuthResponse(user: _user(email));
  }

  @override
  Future<void> signOut() async {
    closed++;
    currentSession = null;
    notifyListeners();
  }

  @override
  Future<void> refreshSession() async {}

  @override
  Future<void> updatePassword(String newPassword) async {
    if (newPassword == 'La-de-antes-2026') {
      throw const AuthException(
        'New password should be different from the old password.',
      );
    }
    changed.add(newPassword);
  }
}

Future<_Auth> _open(
  WidgetTester tester,
  Size size, {
  Brightness brightness = Brightness.light,
  String at = '/login',
  InvitationDesk? desk,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final auth = _Auth();
  final router = GoRouter(initialLocation: at, routes: [
    GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
    GoRoute(
        path: '/reset-password',
        builder: (_, __) => const ResetPasswordScreen()),
    GoRoute(path: '/worker/login', builder: (_, __) => const WorkerLoginPage()),
    GoRoute(
        path: '/worker/password-reset',
        builder: (_, __) => const WorkerPasswordResetPage()),
    if (desk != null)
      GoRoute(
          path: '/accept-invitation',
          builder: (_, __) =>
              AcceptInvitationPage(token: 'una-invitacion', desk: desk)),
    GoRoute(path: '/dashboard', builder: (_, __) => const Text('Inicio')),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthService>.value(
      value: auth,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return auth;
}

Future<void> _write(WidgetTester tester, String key, String text) =>
    tester.enterText(find.byKey(ValueKey(key)), text);

void main() {
  setUpAll(prepareFrameCapture);

  for (final (name, size) in const [
    ('computador', _computer),
    ('celular', _phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('entrar en un $name, ${brightness.name}', (tester) async {
        await _open(tester, size, brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Viñabike'), findsOneWidget);
        expect(find.text('Entrar'), findsNWidgets(2));
        await captureFrame('entrar-$name-${brightness.name}');
      });
    }
  }

  testWidgets('Enter en la contraseña entra', (tester) async {
    final auth = await _open(tester, _computer);
    await _write(tester, 'auth-email', 'ana@example.com');
    await _write(tester, 'login-password', 'la-buena');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(auth.asked, [('ana@example.com', 'la-buena')]);
    expect(find.text('Inicio'), findsOneWidget);
  });

  testWidgets('una contraseña que no es lo dice sobre los campos',
      (tester) async {
    await _open(tester, _phone);
    await _write(tester, 'auth-email', 'ana@example.com');
    await _write(tester, 'login-password', 'otra-cualquiera');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final why = find
        .text('No se pudo entrar: el correo o la contraseña no corresponden');
    expect(why, findsOneWidget);
    expect(tester.getTopLeft(why).dy,
        lessThan(tester.getTopLeft(find.text('Correo')).dy));
    // Lo escrito sigue ahí para corregirlo.
    expect(find.text('ana@example.com'), findsOneWidget);
    await captureFrame('entrar-celular-no-calza');
  });

  testWidgets('una cuenta que no es del equipo lo dice, y se entra con otra',
      (tester) async {
    final auth = await _open(tester, _phone);
    await tester.tap(find.text('Entrar con Google'));
    auth.someoneEntered();
    await tester.pumpAndSettle();
    expect(find.text('Esa cuenta no tiene acceso al ERP'), findsOneWidget);
    expect(auth.closed, 1, reason: 'abierta, volvería a entrar sola');
    await captureFrame('entrar-celular-sin-acceso');

    await _write(tester, 'auth-email', 'ana@example.com');
    await _write(tester, 'login-password', 'la-buena');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Inicio'), findsOneWidget);
  });

  testWidgets('si no se pudo leer quién es, no se la saca', (tester) async {
    final auth = await _open(tester, _phone);
    auth.someoneEntered(
      butCouldNotRead: Exception('SocketException: Failed host lookup: x.co'),
    );
    await tester.pumpAndSettle();
    expect(find.text('No se pudo comprobar la cuenta'), findsOneWidget);
    expect(find.text('Sin conexión con el servidor'), findsOneWidget);
    await captureFrame('entrar-celular-sin-poder-comprobar');

    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    expect(auth.closed, 0);
    expect(auth.isStaff, isTrue);
  });

  testWidgets('quien vuelve de Google sin haber entrado puede seguir',
      (tester) async {
    final auth = await _open(tester, _phone);
    await tester.tap(find.text('Entrar con Google'));
    await tester.pumpAndSettle();
    expect(auth.google, 1);

    // Se arrepintió en el navegador: entra con su contraseña.
    await _write(tester, 'auth-email', 'ana@example.com');
    await _write(tester, 'login-password', 'la-buena');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Inicio'), findsOneWidget);
  });

  testWidgets('la cuenta nueva cabe en un teléfono chico con letra grande',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, const Size(360, 640));
    await tester.ensureVisible(find.text('Crear cuenta'));
    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Crear una cuenta'), findsOneWidget);
    await captureFrame('entrar-celular-cuenta-nueva');
  });

  group('recuperar la contraseña', () {
    Future<_Auth> forgot(WidgetTester tester, String email,
        {bool offline = false}) async {
      final auth = await _open(tester, _phone);
      auth.offline = offline;
      await _write(tester, 'auth-email', email);
      await tester.tap(find.text('Olvidé mi contraseña'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('login-password')), findsNothing);
      // El correo ya escrito no se vuelve a escribir.
      expect(find.text(email), findsOneWidget);
      await tester.tap(find.text('Enviar el enlace'));
      await tester.pumpAndSettle();
      expect(auth.links, [email]);
      return auth;
    }

    testWidgets('con o sin cuenta responde lo mismo', (tester) async {
      for (final email in ['ana@example.com', 'nadie@example.com']) {
        await forgot(tester, email);
        expect(find.text('Enlace enviado'), findsOneWidget);
        expect(find.textContaining('Si existe una cuenta asociada a $email'),
            findsOneWidget);
        expect(find.byKey(const ValueKey('login-password')), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sin conexión lo dice y se puede repetir', (tester) async {
      await forgot(tester, 'ana@example.com', offline: true);
      expect(
        find.text('No se pudo enviar el enlace: sin conexión con el servidor'),
        findsOneWidget,
      );
      expect(find.text('Enviar el enlace'), findsOneWidget);
      await captureFrame('entrar-celular-sin-conexion');
    });
  });

  group('la contraseña nueva', () {
    const good = 'Otra-Clave-2027!';

    testWidgets('irse sin cambiarla cierra la sesión del enlace',
        (tester) async {
      final auth = await _open(tester, _phone, at: '/reset-password');
      auth.theLinkOpened();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Volver a entrar'));
      await tester.pumpAndSettle();
      expect(auth.closed, 1);
      expect(find.text('Entrar con Google'), findsOneWidget);
    });

    testWidgets('sin el enlace no hay formulario', (tester) async {
      final auth = await _open(tester, _phone, at: '/reset-password');
      expect(find.text('Guardar'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('El enlace ya no sirve'), findsOneWidget);
      await captureFrame('contrasena-enlace-vencido');

      // La sesión de recuperación puede llegar tarde: ahí sí.
      auth.theLinkOpened();
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsOneWidget);
    });

    testWidgets('se guarda y abre el ERP', (tester) async {
      final auth = await _open(tester, _computer, at: '/reset-password');
      auth.theLinkOpened();
      await tester.pumpAndSettle();
      await captureFrame('contrasena-nueva');

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, good);
      await tester.enterText(fields.last, 'Otra-Clave-2028!');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(auth.changed, isEmpty);

      await tester.enterText(fields.last, good);
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump();
      expect(auth.changed, [good]);
      expect(find.text('Contraseña cambiada'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
    });

    testWidgets('la misma de antes no sirve, y lo dice', (tester) async {
      final auth = await _open(tester, _phone, at: '/reset-password');
      auth.theLinkOpened();
      await tester.pumpAndSettle();
      for (final field in [0, 1]) {
        await tester.enterText(
            find.byType(TextFormField).at(field), 'La-de-antes-2026');
      }
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo cambiar la contraseña'), findsOneWidget);
      expect(find.textContaining('distinta de la anterior'), findsOneWidget);
    });
  });

  group('la invitación', () {
    Future<_Auth> open(WidgetTester tester, _Desk desk, {Size size = _phone}) =>
        _open(tester, size, at: '/accept-invitation', desk: desk);

    testWidgets('sin cuenta: elige su contraseña y confirma el correo',
        (tester) async {
      final auth = await open(tester, _Desk());
      expect(find.text('Equipo de Taller Norte'), findsOneWidget);
      expect(find.text('Cuenta de mecánico'), findsOneWidget);
      await captureFrame('invitacion-cuenta-nueva');

      await _write(tester, 'invitation-new-password', 'Otra-Clave-2027!');
      await _write(
          tester, 'invitation-password-confirmation', 'Otra-Clave-2027!');
      await tester.tap(find.text('Crear la cuenta'));
      await tester.pumpAndSettle();
      expect(auth.created,
          [('ana@example.com', 'Otra-Clave-2027!', 'una-invitacion')]);
      expect(find.text('Falta confirmar el correo'), findsOneWidget);
      await captureFrame('invitacion-por-confirmar');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('auth-email')), findsOneWidget);
    });

    testWidgets('con cuenta: entra con la que ya tiene', (tester) async {
      final desk = _Desk(hasAccount: true);
      await open(tester, desk, size: _computer);
      expect(
          find.byKey(const ValueKey('invitation-new-password')), findsNothing);
      await captureFrame('invitacion-con-cuenta');

      await _write(tester, 'invitation-password', 'otra-cualquiera');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo entrar: la contraseña no corresponde'),
          findsOneWidget);
      expect(desk.accepted, isEmpty);

      await _write(tester, 'invitation-password', 'la-buena');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(desk.accepted, ['una-invitacion']);
      expect(find.text('Inicio'), findsOneWidget);
    });

    testWidgets('en el equipo de otra persona, primero se cierra esa cuenta',
        (tester) async {
      final auth =
          await open(tester, _Desk(signedInEmail: 'taller@example.com'));
      expect(
          find.text('En este equipo hay otra cuenta abierta'), findsOneWidget);
      await captureFrame('invitacion-otra-cuenta');
      await tester.tap(find.text('Cerrar la otra cuenta'));
      await tester.pumpAndSettle();
      expect(auth.closed, 1);
      // Antes pedía la contraseña de una cuenta que todavía no existe.
      expect(find.text('Crear la cuenta'), findsOneWidget);
    });

    testWidgets('con su cuenta abierta sólo se acepta', (tester) async {
      final desk = _Desk(hasAccount: true, signedInEmail: 'Ana@example.com');
      await open(tester, desk);
      await tester.tap(find.text('Aceptar la invitación'));
      await tester.pumpAndSettle();
      expect(desk.accepted, ['una-invitacion']);
      expect(find.text('Inicio'), findsOneWidget);
    });

    testWidgets('sin conexión se reintenta, y una vencida se pide de nuevo',
        (tester) async {
      final desk = _Desk()..offline = true;
      await open(tester, desk);
      expect(
          find.text('No se pudo leer la invitación: sin conexión con el '
              'servidor'),
          findsOneWidget);
      desk
        ..offline = false
        ..found = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('La invitación ya no sirve'), findsOneWidget);
      await captureFrame('invitacion-vencida');
    });
  });

  for (final (name, size) in const [
    ('computador', _computer),
    ('celular', _phone),
  ]) {
    testWidgets('las del trabajador, en un $name', (tester) async {
      await _open(tester, size, at: '/worker/login');
      expect(tester.takeException(), isNull);
      expect(find.text('Entrar como trabajador'), findsOneWidget);
      await captureFrame('trabajador-entrar-$name');
      await tester.pumpWidget(const SizedBox());

      await _open(tester, size, at: '/worker/password-reset');
      expect(tester.takeException(), isNull);
      expect(find.text('Contraseña nueva'), findsOneWidget);
      await captureFrame('trabajador-contrasena-$name');
    });
  }
}
