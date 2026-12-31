import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/public_router_app.dart';
import 'package:vinabike_erp/shared/screens/sign_in_frame.dart'
    show SignInButton;
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/services/barcode_scanner_service.dart';
import 'package:vinabike_erp/shared/services/deep_link_handler.dart';
import 'package:vinabike_erp/shared/services/remote_scanner_service.dart';
import 'package:vinabike_erp/shared/services/window_zoom_service.dart';

import '../support/frame_capture.dart';
import '../support/sign_in_links.dart';

/// Alguien que no ha entrado toca el enlace de «Olvidé mi contraseña» en su
/// teléfono o en su Mac. La app de la entrada, con su router y con quien recibe
/// los enlaces de verdad: Flutter ya no los sigue por su cuenta (2026-12-30), y
/// uno vencido dejaba en «Entrar» sin decir nada.
void main() {
  final links = SignInLinks();
  setUpAll(() async {
    await prepareFrameCapture();
    await links.start();
    await RemoteScannerService().startListening();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<AuthService> open(WidgetTester tester, {String? withLink}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    if (withLink != null) links.tap(withLink, opens: true);
    await tester.runAsync(DeepLinkHandler.instance.initialize);
    final auth = AuthService();
    final appearance = AppearanceService();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: appearance),
        ChangeNotifierProvider(create: (_) => WindowZoomService()),
        ChangeNotifierProvider(create: (_) => BarcodeScannerService()),
        Provider(create: (_) => RemoteScannerService()),
      ],
      child: VinabikePublicRouterApp(
        authService: auth,
        appearanceService: appearance,
        isPublicStoreHost: false,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
      appearance.dispose();
      DeepLinkHandler.instance.dispose();
      links.reset();
      await tester.pump(const Duration(minutes: 1));
    });
    await settle(tester);
    return auth;
  }

  testWidgets('uno vencido lo dice, con la app abierta', (tester) async {
    await open(tester);
    expect(find.text('Entrar con Google'), findsOneWidget);
    links.tap(spentLink);
    await settle(tester);
    expect(find.text('El enlace ya no sirve'), findsOneWidget);
    await captureFrame('enlace-vencido-celular');

    await tester.tap(find.text('Pedir otro'));
    await settle(tester);
    expect(find.text('Enviar el enlace'), findsOneWidget);
  });

  testWidgets('uno vencido lo dice, con la app cerrada', (tester) async {
    await open(tester, withLink: spentLink);
    expect(find.text('El enlace ya no sirve'), findsOneWidget);
  });

  testWidgets('el que sirve pide la contraseña, también tras uno vencido',
      (tester) async {
    final auth = await open(tester);
    links.tap(spentLink);
    await settle(tester);
    expect(find.text('El enlace ya no sirve'), findsOneWidget);
    await tester.runAsync(() => auth.sendPasswordResetEmail('ana@example.com'));

    final server = Completer<void>();
    links.wait = server.future;
    links.tap('vinabike://app/reset-password?code=bueno');
    await settle(tester);
    expect(find.text('El enlace ya no sirve'), findsNothing);
    expect(find.bySemanticsLabel('Revisando el enlace'), findsOneWidget);
    server.complete();
    await settle(tester);
    expect(find.text('Contraseña nueva'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
    await captureFrame('enlace-contrasena-nueva-celular');

    // Se arrepiente: sale, y la sesión del enlace queda cerrada.
    await tester.tap(find.text('Volver a entrar'));
    await settle(tester);
    expect(find.text('Entrar con Google'), findsOneWidget);
    expect(auth.isAuthenticated, isFalse);
  });

  void expectItSays(String text) {
    expect(find.text(text), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  }

  Future<void> enter(WidgetTester tester) async {
    await tester.enterText(
        find.byKey(const ValueKey('auth-email')), 'ana@example.com');
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'una-cualquiera-2026');
    await tester.tap(find.widgetWithText(SignInButton, 'Entrar'));
    await settle(tester);
  }

  testWidgets('una cuenta que no es del equipo no se queda girando',
      (tester) async {
    links.isStaff = false;
    final auth = await open(tester);
    await enter(tester);
    expectItSays('Esa cuenta no tiene acceso al ERP');
    expect(auth.isAuthenticated, isFalse);
  });

  testWidgets('sin poder leer quién es, se dice y se puede reintentar',
      (tester) async {
    links.isBroken = true;
    final auth = await open(tester);
    await enter(tester);
    expectItSays('No se pudo comprobar la cuenta');
    await tester.tap(find.text('Reintentar'));
    await settle(tester);
    expectItSays('No se pudo comprobar la cuenta');
    expect(auth.isAuthenticated, isTrue);

    unawaited(auth.signOut());
    await settle(tester);
  });

  testWidgets('el de un chat espera a que alguien entre', (tester) async {
    await open(tester);
    links.tap('vinabike://app/open?route=%2Fchat%3Fconversation%3Duna');
    await settle(tester);
    expect(find.text('Entrar con Google'), findsOneWidget);
    expect(DeepLinkHandler.instance.takePasswordReset(), isNull);
    expect(
        DeepLinkHandler.instance.takePendingRoute(), '/chat?conversation=una');
  });
}
