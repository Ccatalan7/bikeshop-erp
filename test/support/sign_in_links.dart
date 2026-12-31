import 'dart:async';
import 'dart:convert';

import 'package:app_links_platform_interface/app_links_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'silent_realtime.dart';

/// Los enlaces que abren la app, y un servidor de cuentas con Ana, mecánica del
/// taller.
///
/// Reemplaza el complemento que los entrega en Android y en el Mac: un enlace
/// pasa primero por Supabase, que lo cambia por una sesión, y después por
/// `DeepLinkHandler`, los dos de verdad.
class SignInLinks extends AppLinksPlatform {
  final _taps = StreamController<Uri>.broadcast();
  Uri? _opened;

  /// El servidor no reconoce el código: venció o ya se usó.
  bool codesAreSpent = false;

  /// Ana es del equipo.
  bool isStaff = true;

  /// La cuenta entra, y el servidor no alcanza a decir quién es.
  bool isBroken = false;

  /// Lo que se demora el servidor en cambiar un código por la sesión.
  Future<void>? wait;

  Future<void> start() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    AppLinksPlatform.instance = this;
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
      httpClient: MockClient(_server),
    );
  }

  /// Alguien toca [link] en su correo o en el navegador. Con [opens], la app
  /// estaba cerrada: es con el que parte.
  void tap(String link, {bool opens = false}) {
    if (opens) _opened = Uri.parse(link);
    _taps.add(Uri.parse(link));
  }

  /// Como al partir: la app se abre sola y el servidor contesta al tiro.
  void reset() {
    _opened = null;
    wait = null;
    codesAreSpent = isBroken = false;
    isStaff = true;
  }

  @override
  Future<Uri?> getInitialLink() async => _opened;

  @override
  Stream<Uri> get uriLinkStream => _taps.stream;

  Future<http.Response> _server(http.Request request) async {
    final path = request.url.path;
    if (path == '/auth/v1/token') await wait;
    if (path == '/auth/v1/token' && codesAreSpent) {
      return _json(
        request,
        {
          'code': 'flow_state_not_found',
          'message': 'invalid flow state, no valid flow state found',
        },
        404,
      );
    }
    if (isBroken && path.startsWith('/rest/')) {
      return _json(request, {'code': 'XX000', 'message': 'internal'}, 500);
    }
    return _json(
      request,
      switch (path) {
        '/auth/v1/recover' => const <String, Object?>{},
        '/auth/v1/token' => _session(),
        '/rest/v1/user_profiles' => [
            if (isStaff)
              {'user_id': ana, 'role': 'mechanic', 'is_active': true},
          ],
        _ => null,
      },
    );
  }
}

const ana = '0e000000-0000-4000-8000-0000000000a1';

const spentLink = 'vinabike://app/reset-password?error=access_denied'
    '&error_code=otp_expired'
    '&error_description=Email+link+is+invalid+or+has+expired';

http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );

Map<String, Object?> _session() {
  final now = DateTime.now().toUtc();
  String part(Object? json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return {
    'access_token': [
      part({'alg': 'HS256', 'typ': 'JWT'}),
      part({
        'sub': ana,
        'exp': now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
      }),
      'firma',
    ].join('.'),
    'refresh_token': 'otra',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': {
      'id': ana,
      'aud': 'authenticated',
      'email': 'ana@example.com',
      'app_metadata': const <String, Object?>{},
      'user_metadata': const <String, Object?>{},
      'created_at': '2026-12-30T12:00:00Z',
      'recovery_sent_at': now.toIso8601String(),
    },
  };
}
