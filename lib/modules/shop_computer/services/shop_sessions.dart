import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/config/supabase_config.dart';
import 'shop_computer_vault.dart';

/// La clave no era ésa.
class ShopWrongPassword implements Exception {
  const ShopWrongPassword();
}

/// Las sesiones del computador del taller: consigue la de quien entra sin tocar la que
/// está abierta, y después cambia una por otra.
///
/// **Por qué dos clientes.** El de la app tiene una sola sesión. Retomar ahí una que ya
/// no sirve bota la de quien está usando el computador (`GoTrueClient` la borra cuando
/// el servidor rechaza el refresco), y pedir la de otra persona en medio de un guardado
/// lo mandaría con otra cuenta. La nueva se consigue aparte, y la app cambia recién
/// cuando ya la tiene en la mano.
abstract class ShopSessions {
  /// La sesión abierta en la app.
  Session? get current;

  /// La de quien confirmó en su teléfono: el ingreso de un solo uso que cobró este
  /// computador.
  Future<Session> fromPhone(String tokenHash);

  /// Lanza [ShopWrongPassword].
  Future<Session> fromPassword(String email, String password);

  /// La de quien ya entró hoy aquí. Nula si ya no sirve: hay que confirmarse de nuevo.
  Future<Session?> kept(String userId);

  /// Deja la app con [next]. La sesión anterior sigue viva en el servidor, y con [keep]
  /// queda guardada para volver con un toque.
  Future<void> put(Session next, {required bool keep});
}

class SupabaseShopSessions implements ShopSessions {
  SupabaseShopSessions({
    required this.vault,
    SupabaseClient? client,
    String? authUrl,
  })  : _given = client,
        _authUrl = authUrl ?? '${SupabaseConfig.url}/auth/v1';

  final ShopVault vault;
  final SupabaseClient? _given;
  final String _authUrl;

  GoTrueClient get _app => (_given ?? Supabase.instance.client).auth;

  @override
  Session? get current => _app.currentSession;

  static bool _isEnding(Session session) {
    final at = session.expiresAt;
    return at == null ||
        at - DateTime.now().millisecondsSinceEpoch ~/ 1000 < 120;
  }

  Future<Session> _aside(
      Future<AuthResponse> Function(GoTrueClient auth) enter) async {
    final web = http.Client();
    final auth = GoTrueClient(
      url: _authUrl,
      headers: const {
        'apikey': SupabaseConfig.anonKey,
        'Authorization': 'Bearer ${SupabaseConfig.anonKey}',
      },
      autoRefreshToken: false,
      httpClient: web,
      flowType: AuthFlowType.implicit,
    );
    // Sin esto, un corte de internet se cuenta como un error sin dueño.
    final silent = auth.onAuthStateChange.listen((_) {}, onError: (_) {});
    try {
      final session = (await enter(auth)).session;
      if (session?.refreshToken == null) throw const ShopWrongPassword();
      // Al retomarla, la llave guardada deja de servir: la nueva se guarda al tiro.
      await vault.keepSession(session!.user.id, session.refreshToken!);
      return session;
    } finally {
      await silent.cancel();
      auth.dispose();
      web.close();
    }
  }

  @override
  Future<Session> fromPhone(String tokenHash) => _aside(
      (auth) => auth.verifyOTP(tokenHash: tokenHash, type: OtpType.magiclink));

  @override
  Future<Session> fromPassword(String email, String password) async {
    try {
      return await _aside(
          (auth) => auth.signInWithPassword(email: email, password: password));
    } on AuthApiException catch (error) {
      if (error.statusCode == '400') throw const ShopWrongPassword();
      rethrow;
    }
  }

  @override
  Future<Session?> kept(String userId) async {
    if (current case final open? when open.user.id == userId) return open;
    final token = await vault.session(userId);
    if (token == null) return null;
    try {
      return await _aside((auth) => auth.setSession(token));
    } on AuthApiException catch (error) {
      // El servidor dijo que ya no existe. Con otra falla no se sabe, y la llave
      // guardada puede seguir sirviendo.
      if (!const {'400', '401', '403'}.contains(error.statusCode)) rethrow;
      await vault.forgetSession(userId);
      return null;
    }
  }

  @override
  Future<void> put(Session next, {required bool keep}) async {
    final auth = _app;
    // Mientras cambia, la de antes no se renueva sola: la llave que se guarda es la
    // última.
    auth.stopAutoRefresh();
    try {
      // Una renovación que ya salió, o a la que le quedan segundos, se espera: si
      // termina después, la llave que se guardó aquí es la que ella dejó sin valor.
      if (auth.currentSession case final last? when _isEnding(last)) {
        try {
          await auth.refreshSession();
        } on AuthException {
          // Se guarda la que haya.
        }
      }
      final before = auth.currentSession;
      if (before != null && before.user.id != next.user.id) {
        final token = before.refreshToken;
        if (keep && token != null) {
          await vault.keepSession(before.user.id, token);
        } else {
          await vault.forgetSession(before.user.id);
        }
      }
      await auth.setSession(next.refreshToken!, accessToken: next.accessToken);
    } finally {
      auth.startAutoRefresh();
    }
  }
}
