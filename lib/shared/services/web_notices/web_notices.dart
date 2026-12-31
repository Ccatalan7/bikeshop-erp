import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/notification_deep_link.dart';
import '../device_identity.dart';
import 'notices_browser.dart';

/// En qué están los avisos en este navegador.
enum WebNoticesState {
  /// No es la página, o este navegador no los tiene.
  unavailable(null),

  /// Un iPhone en Safari o Chrome: Apple sólo deja avisar a la página agregada
  /// a la pantalla de inicio y abierta desde su ícono. El 2026-12-29 a un
  /// mecánico no le sonaba nada por esto, y la app no se lo decía.
  needsIcon('needs_icon'),
  off('off'),
  on('on'),

  /// La persona los negó: sólo se cambia en los ajustes del aparato.
  blocked('blocked');

  const WebNoticesState(this.wire);

  /// Como lo guarda la base (`staff_browser_notices`).
  final String? wire;
}

/// Lo que el servidor guarda de un navegador (20261226200000).
class WebNoticesServer {
  const WebNoticesServer();

  SupabaseClient get _client => Supabase.instance.client;

  bool get signedIn => _client.auth.currentSession != null;

  Future<String?> publicKey() async =>
      await _client.rpc('web_push_public_key_v1') as String?;

  Future<void> save(BrowserAddress address, String origin) async =>
      _client.rpc('save_web_push_device_v1', params: {
        'p_endpoint': address.endpoint,
        'p_p256dh': address.p256dh,
        'p_auth': address.auth,
        'p_origin': origin,
        'p_device_key': await DeviceIdentity.key(),
        // Sólo un teléfono lo dice: a un computador no se le pasan tareas.
        'p_phone_name':
            DeviceIdentity.isPhone ? await DeviceIdentity.name() : null,
      });

  /// En qué está este teléfono, para que quien le escribe a esta persona sepa si
  /// le va a sonar (20261231043000). Contesta si ya le suena otro.
  Future<bool> tell(WebNoticesState state) async {
    final wire = state.wire;
    if (wire == null || !DeviceIdentity.isPhone) return false;
    return await _client.rpc('tell_browser_notices_v1', params: {
          'p_device_key': await DeviceIdentity.key(),
          'p_state': wire,
          'p_phone_name': await DeviceIdentity.name(),
        }) ==
        true;
  }

  /// Le manda uno, «Avisos activados». La base espera diez segundos entre uno y
  /// otro.
  Future<void> confirm(String endpoint) async => _client
      .rpc('confirm_web_push_device_v1', params: {'p_endpoint': endpoint});

  /// La persona tocó un aviso en este navegador: ahí suena.
  Future<void> prove() async => _client.rpc('prove_web_push_device_v1',
      params: {'p_device_key': await DeviceIdentity.key()});

  Future<void> forget(String endpoint) async => _client
      .rpc('forget_web_push_device_v1', params: {'p_endpoint': endpoint});
}

/// Los avisos con la página cerrada: el iPhone que usa el ERP desde la
/// pantalla de inicio, sin instalar la app (dueño, 2026-12-26).
///
/// A quién le suenan y a qué hora lo decide la base (`notice_devices_v1`).
/// Aquí sólo se pide el permiso, se anota este navegador y se abre lo que
/// tocaron.
class WebNotices extends ChangeNotifier {
  WebNotices({
    NoticesBrowser? browser,
    WebNoticesServer? server,
    DateTime Function()? now,
  })  : _browser = browser ?? NoticesBrowser(),
        _server = server ?? const WebNoticesServer(),
        _now = now ?? DateTime.now;

  static final WebNotices instance = WebNotices();

  static const _wantedKey = 'web_notices_wanted';
  static const _laterKey = 'web_notices_later_at';
  static const _shownKey = 'web_notices_shown';
  static const _provedKey = 'web_notices_proved';

  /// Al volver a la página se mira de nuevo: alguien pudo cambiarlos en los
  /// ajustes del teléfono. Si andan, no hace falta a cada rato.
  static const _freshFor = Duration(minutes: 10);

  final NoticesBrowser _browser;
  final WebNoticesServer _server;
  final DateTime Function() _now;

  WebNoticesState _state = WebNoticesState.unavailable;
  bool _busy = false;
  bool _failed = false;
  bool _elsewhere = false;
  bool _shown = true;
  bool _proved = false;

  /// Un aviso abrió la página, y todavía no se sabe quién entró.
  bool _tapped = false;
  DateTime? _laterAt;
  DateTime? _syncedAt;

  WebNoticesState get state => _state;
  bool get busy => _busy;

  /// El último intento de activarlos no resultó.
  bool get failed => _failed;

  /// Alguien tocó un aviso en este navegador. Apple y Google contestan que lo
  /// aceptaron, no que sonó: esto es la única prueba.
  bool get proved => _proved && _state == WebNoticesState.on;

  ShareSpot get shareSpot => _browser.shareSpot;

  /// Ofrecerlos: a esta persona no le suena ningún teléfono y éste puede.
  ///
  /// «Ahora no» los esconde por ese día. Si después alguien del equipo le
  /// escribe ([waitingSince]), vuelven: antes un solo toque los escondía para
  /// siempre, y quien le escribía creía que le sonaba.
  bool offers({DateTime? waitingSince}) {
    if (_elsewhere) return false;
    final missing = switch (_state) {
      WebNoticesState.needsIcon => true,
      WebNoticesState.off =>
        _browser.onHomeScreen && _browser.permission == NoticesPermission.ask,
      WebNoticesState.blocked => waitingSince != null,
      _ => false,
    };
    if (!missing) return false;
    final later = _laterAt;
    if (later == null) return true;
    if (waitingSince != null && waitingSince.isAfter(later)) return true;
    final today = _now();
    return today.isAfter(later) &&
        (today.year, today.month, today.day) !=
            (later.year, later.month, later.day);
  }

  /// La primera vez que se abre desde el ícono: a eso vino, así que se le
  /// muestra de una vez y no como una píldora al pie. `true` una sola vez.
  bool takeFirstOpening() {
    if (_shown || _state != WebNoticesState.off || !offers()) return false;
    _shown = true;
    unawaited(SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(_shownKey, true)));
    return true;
  }

  /// Una vez, al partir. [open] recibe la ruta de un aviso que tocaron con la
  /// página abierta.
  void start(void Function(String route) open) {
    if (!_browser.supported) return;
    _browser.onOpened((route) {
      unawaited(prove());
      open(withoutNoticeMark(route) ?? route);
    });
  }

  /// Tocaron un aviso con la página cerrada (`takeNoticeMark`): se anota al
  /// entrar, que es cuando se sabe de quién es este navegador.
  void openedFromNotice() => _tapped = true;

  /// Al volver a la página.
  Future<void> cameBack() async {
    final synced = _syncedAt;
    if (synced == null) return;
    if (_state == WebNoticesState.on && _now().difference(synced) < _freshFor) {
      return;
    }
    await sync();
  }

  /// Al entrar con una cuenta y al volver: este navegador queda anotado para
  /// quien está ahora.
  Future<void> sync() async {
    if (!_server.signedIn) return;
    if (!_browser.supported && !_browser.needsIcon) return;
    try {
      _syncedAt = _now();
      final prefs = await SharedPreferences.getInstance();
      _laterAt = DateTime.tryParse(prefs.getString(_laterKey) ?? '');
      _shown = prefs.getBool(_shownKey) ?? false;
      _proved = prefs.getBool(_provedKey) ?? false;
      if (!_browser.supported) {
        await _show(WebNoticesState.needsIcon);
        return;
      }
      switch (_browser.permission) {
        case NoticesPermission.denied:
          await _show(WebNoticesState.blocked);
        case NoticesPermission.ask:
          await _show(WebNoticesState.off);
        case NoticesPermission.granted:
          var address = await _browser.current();
          // Safari suelta la dirección por su cuenta; si la persona los quería,
          // se pide otra.
          if (address == null && (prefs.getBool(_wantedKey) ?? false)) {
            final key = await _server.publicKey();
            if (key != null) address = await _browser.subscribe(key);
          }
          if (address != null) await _server.save(address, _browser.origin);
          await _show(
              address == null ? WebNoticesState.off : WebNoticesState.on);
          if (_tapped && address != null) await prove();
      }
    } catch (error) {
      debugPrint('No se revisaron los avisos del navegador: $error');
    }
  }

  /// Desde un toque: el permiso se pide antes que cualquier otra cosa, porque
  /// el navegador sólo lo muestra en respuesta directa.
  Future<bool> turnOn() async {
    if (_busy || !_browser.supported) return false;
    final asked = _browser.ask();
    _busy = true;
    _failed = false;
    notifyListeners();
    try {
      if (await asked != NoticesPermission.granted) {
        _state = _browser.permission == NoticesPermission.denied
            ? WebNoticesState.blocked
            : WebNoticesState.off;
        unawaited(_tell());
        return false;
      }
      final key = await _server.publicKey();
      if (key == null) throw StateError('El servidor no tiene su firma');
      final address = await _browser.subscribe(key);
      await _server.save(address, _browser.origin);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wantedKey, true);
      await prefs.remove(_provedKey);
      _proved = false;
      _state = WebNoticesState.on;
      unawaited(_tell());
      unawaited(_server.confirm(address.endpoint).catchError((Object error) {
        debugPrint('No salió el primer aviso: $error');
      }));
      return true;
    } catch (error) {
      debugPrint('No se activaron los avisos del navegador: $error');
      _failed = true;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Manda otro para probar. `false` si no salió.
  Future<bool> tryOne() async {
    if (_state != WebNoticesState.on) return false;
    try {
      final address = await _browser.current();
      if (address == null) return false;
      await _server.confirm(address.endpoint);
      return true;
    } catch (error) {
      debugPrint('No salió el aviso de prueba: $error');
      return false;
    }
  }

  /// Tocaron un aviso en este navegador. La base se queda con la hora.
  Future<void> prove() async {
    _tapped = false;
    _proved = true;
    if (_state == WebNoticesState.unavailable) _state = WebNoticesState.on;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_provedKey, true);
      await _server.prove();
    } catch (error) {
      debugPrint('No se anotó que el aviso llegó: $error');
    }
  }

  Future<void> turnOff() async {
    if (_busy || !_browser.supported) return;
    _busy = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wantedKey, false);
      final address = await _browser.current();
      if (address != null) await _server.forget(address.endpoint);
      await _browser.unsubscribe();
      _state = WebNoticesState.off;
      unawaited(_tell());
    } catch (error) {
      debugPrint('No se apagaron los avisos del navegador: $error');
      _failed = true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// «Ahora no»: por hoy. Quedan en Configuración › Notificaciones.
  Future<void> notNow() async {
    final at = _laterAt = _now();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_laterKey, at.toIso8601String());
  }

  /// Leyeron ese chat en la página: su aviso ya no va. Un iPhone lo dejaba
  /// puesto hasta que alguien lo borrara a mano.
  Future<void> drop(String conversationId) => _takeAway(conversationId);

  Future<void> _takeAway([String? tag]) async {
    if (!_browser.supported) return;
    try {
      await _browser.takeAway(tag);
    } catch (error) {
      debugPrint('No se sacó un aviso del navegador: $error');
    }
  }

  /// Al cerrar la sesión: este navegador ya no es de esa cuenta, y no quedan
  /// avisos con nombres a la vista. El permiso queda, y la próxima que entre lo
  /// anota a su nombre.
  Future<void> leave() async {
    if (_state != WebNoticesState.on) return;
    await _takeAway();
    try {
      final address = await _browser.current();
      if (address != null) await _server.forget(address.endpoint);
    } catch (error) {
      debugPrint('Este navegador no se borró de los avisos: $error');
    }
  }

  /// Primero se sabe si le suena otro teléfono: si no, la píldora aparecía un
  /// momento a quien no le hacía falta.
  Future<void> _show(WebNoticesState next) async {
    _state = next;
    await _tell();
    notifyListeners();
  }

  Future<void> _tell() async {
    try {
      _elsewhere = await _server.tell(_state);
    } catch (error) {
      _elsewhere = false;
      debugPrint('No se dijo en qué están los avisos: $error');
    }
  }
}
