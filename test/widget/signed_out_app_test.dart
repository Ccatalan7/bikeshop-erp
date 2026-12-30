import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/public_router_app.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/services/barcode_scanner_service.dart';
import 'package:vinabike_erp/shared/services/remote_scanner_service.dart';
import 'package:vinabike_erp/shared/services/window_zoom_service.dart';

import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// Lo que se ve sin sesión, dentro de la app de verdad y no de una prestada: el
/// 2026-12-30 la entrada nueva pasaba todas sus pruebas y en la app decía «Algo
/// salió mal», porque ésta se abría con un tema al que le faltaban colores.
void main() {
  setUpAll(() async {
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
      httpClient: MockClient((request) async => http.Response(
            jsonEncode(null),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
            request: request,
          )),
    );
    // Uno para toda la app, y deja un reloj andando: parte aquí, fuera del reloj
    // de cada prueba.
    await RemoteScannerService().startListening();
  });

  for (final (name, address, seen) in const [
    ('entrar', '/login', 'Entrar con Google'),
    ('otra-contrasena', '/reset-password', 'El enlace ya no sirve'),
    ('invitacion', '/accept-invitation?token=inventado', null),
    ('trabajador', '/worker/login', null),
    ('trabajador-otra-contrasena', '/worker/password-reset', null),
  ]) {
    testWidgets('sin sesión se abre $address', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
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
          initialUrl: address,
        ),
      ));
      // Lo que se queda esperando un enlace se rinde a los pocos segundos.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      if (seen != null) expect(find.text(seen), findsOneWidget);
      expect(find.bySemanticsLabel('Viñabike'), findsWidgets);
      await captureFrame('sin-sesion-$name');
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
      appearance.dispose();
      await tester.pump(const Duration(minutes: 1));
    });
  }
}
