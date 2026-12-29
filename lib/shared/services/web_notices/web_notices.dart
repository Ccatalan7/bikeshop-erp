import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../device_identity.dart';
import 'notices_browser.dart';

/// En qué están los avisos en este navegador.
enum WebNoticesState {
  /// No es la página, o este navegador no los tiene.
  unavailable,
  off,
  on,

  /// La persona los negó: sólo se cambia en los ajustes del aparato.
  blocked,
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

  /// Le manda el primero, «Avisos activados».
  Future<void> confirm(String endpoint) async => _client
      .rpc('confirm_web_push_device_v1', params: {'p_endpoint': endpoint});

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
  WebNotices({NoticesBrowser? browser, WebNoticesServer? server})
      : _browser = browser ?? NoticesBrowser(),
        _server = server ?? const WebNoticesServer();

  static final WebNotices instance = WebNotices();

  static const _wantedKey = 'web_notices_wanted';
  static const _laterKey = 'web_notices_later';

  final NoticesBrowser _browser;
  final WebNoticesServer _server;

  WebNoticesState _state = WebNoticesState.unavailable;
  bool _busy = false;
  bool _failed = false;
  bool _later = true;

  WebNoticesState get state => _state;
  bool get busy => _busy;

  /// El último intento de activarlos no resultó.
  bool get failed => _failed;

  /// Ofrecerlos: abierta como una app, sin haber contestado todavía.
  bool get offers =>
      _state == WebNoticesState.off &&
      !_later &&
      _browser.onHomeScreen &&
      _browser.permission == NoticesPermission.ask;

  /// Una vez, al partir. [open] recibe la ruta de un aviso que tocaron con la
  /// página abierta.
  void start(void Function(String route) open) {
    if (!_browser.supported) return;
    _browser.onOpened(open);
  }

  /// Al entrar con una cuenta y al volver: este navegador queda anotado para
  /// quien está ahora.
  Future<void> sync() async {
    if (!_browser.supported || !_server.signedIn) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _later = prefs.getBool(_laterKey) ?? false;
      switch (_browser.permission) {
        case NoticesPermission.denied:
          _show(WebNoticesState.blocked);
        case NoticesPermission.ask:
          _show(WebNoticesState.off);
        case NoticesPermission.granted:
          var address = await _browser.current();
          // Safari suelta la dirección por su cuenta; si la persona los quería,
          // se pide otra.
          if (address == null && (prefs.getBool(_wantedKey) ?? false)) {
            final key = await _server.publicKey();
            if (key != null) address = await _browser.subscribe(key);
          }
          if (address != null) await _server.save(address, _browser.origin);
          _show(address == null ? WebNoticesState.off : WebNoticesState.on);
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
        return false;
      }
      final key = await _server.publicKey();
      if (key == null) throw StateError('El servidor no tiene su firma');
      final address = await _browser.subscribe(key);
      await _server.save(address, _browser.origin);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wantedKey, true);
      _state = WebNoticesState.on;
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
    } catch (error) {
      debugPrint('No se apagaron los avisos del navegador: $error');
      _failed = true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// «Ahora no»: quedan en Configuración › Notificaciones.
  Future<void> notNow() async {
    _later = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_laterKey, true);
  }

  /// Al cerrar la sesión: este navegador ya no es de esa cuenta. El permiso
  /// queda, y la próxima que entre lo anota a su nombre.
  Future<void> leave() async {
    if (_state != WebNoticesState.on) return;
    try {
      final address = await _browser.current();
      if (address != null) await _server.forget(address.endpoint);
    } catch (error) {
      debugPrint('Este navegador no se borró de los avisos: $error');
    }
  }

  void _show(WebNoticesState next) {
    _state = next;
    notifyListeners();
  }
}
