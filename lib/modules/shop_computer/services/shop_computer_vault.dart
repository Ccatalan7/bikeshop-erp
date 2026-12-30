import 'package:shared_preferences/shared_preferences.dart';

/// Lo que este computador guarda para el cambio de cuenta: el secreto con que dice que
/// es él, y la sesión de quien ya entró hoy, para volver con un toque.
///
/// Queda en el contenedor de la app, donde la app ya guarda la sesión abierta. No en el
/// llavero: la app del Mac va firmada sin equipo de Apple, y macOS pediría la clave del
/// computador cada vez que sale una versión.
abstract class ShopVault {
  Future<String?> secret();
  Future<void> keepSecret(String? secret);

  /// Con qué se retoma la sesión de esa persona en este equipo.
  Future<String?> session(String userId);
  Future<void> keepSession(String userId, String refreshToken);
  Future<void> forgetSession(String userId);

  /// Borra las sesiones que no son de [userIds].
  Future<void> forgetOthers(Set<String> userIds);

  /// Con la pantalla de entrada puesta la última vez: al abrir se tapa antes de
  /// preguntarle nada a la base.
  Future<bool> wasClosed();
  Future<void> keepClosed(bool closed);
}

class PreferencesShopVault implements ShopVault {
  const PreferencesShopVault();

  static const _secret = 'vb_shop_computer.secret';
  static const _closed = 'vb_shop_computer.closed';
  static const _session = 'vb_shop_computer.session.';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  @override
  Future<String?> secret() async => (await _prefs).getString(_secret);

  @override
  Future<void> keepSecret(String? secret) async {
    final prefs = await _prefs;
    if (secret == null) {
      await prefs.remove(_secret);
    } else {
      await prefs.setString(_secret, secret);
    }
  }

  @override
  Future<String?> session(String userId) async =>
      (await _prefs).getString('$_session$userId');

  @override
  Future<void> keepSession(String userId, String refreshToken) async {
    await (await _prefs).setString('$_session$userId', refreshToken);
  }

  @override
  Future<void> forgetSession(String userId) async {
    await (await _prefs).remove('$_session$userId');
  }

  @override
  Future<void> forgetOthers(Set<String> userIds) async {
    final prefs = await _prefs;
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(_session) &&
          !userIds.contains(key.substring(_session.length))) {
        await prefs.remove(key);
      }
    }
  }

  @override
  Future<bool> wasClosed() async => (await _prefs).getBool(_closed) ?? false;

  @override
  Future<void> keepClosed(bool closed) async {
    await (await _prefs).setBool(_closed, closed);
  }
}
