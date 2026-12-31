import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/supabase_config.dart';

/// Qué aparato es éste, para el resto del taller: el número de esta instalación de la
/// app, que no cambia con la cuenta, y cómo se llama.
class DeviceIdentity {
  const DeviceIdentity._();

  static const _stored = 'device_installation_key';

  /// Un teléfono o una tableta, con la app o con el ERP en su navegador: un iPhone
  /// entra por la página. Un computador no recibe tareas de otro.
  static bool get isPhone => const [TargetPlatform.android, TargetPlatform.iOS]
      .contains(defaultTargetPlatform);

  /// El ERP en el navegador de un teléfono: el iPhone de un mecánico.
  static bool get isPhoneBrowser => debugIsPhoneBrowser ?? (kIsWeb && isPhone);
  @visibleForTesting
  static bool? debugIsPhoneBrowser;

  /// Sólo Android deja que una app se abra por sí misma. Un navegador, nunca.
  static bool get opensByItself =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<String>? _key;
  static Future<String> key() => _key ??= () async {
        final prefs = await SharedPreferences.getInstance();
        final known = prefs.getString(_stored);
        if (known != null) return known;
        final made = const Uuid().v4();
        await prefs.setString(_stored, made);
        return made;
      }();

  @visibleForTesting
  static void forget() => _key = null;

  /// Como está en sus ajustes: «Galaxy S23 Ultra», «Mac de Vicente».
  static Future<String> name() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iPhone';
    // Un navegador no dice qué aparato es.
    if (kIsWeb) return isPhone ? 'Android' : 'Navegador';
    try {
      final name = defaultTargetPlatform == TargetPlatform.android
          ? await const MethodChannel('com.vinabike.erp/android_update')
              .invokeMethod<String>('getDeviceName')
          : computerName(io.Platform.localHostname);
      final clean = name?.trim() ?? '';
      if (clean.isNotEmpty) {
        return clean.substring(0, clean.length.clamp(0, 60));
      }
    } on Object catch (error) {
      debugPrint('Sin el nombre del aparato: $error');
    }
    return isPhone ? 'Android' : 'Computador';
  }

  /// Con qué servidor contesta el botón de un aviso sin abrir la app
  /// (`ErpServer.kt`). En las demás plataformas un aviso no trae botones.
  static Future<void> rememberServer() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await const MethodChannel('com.vinabike.erp/android_update')
        .invokeMethod<void>('rememberServer', {
      'url': SupabaseConfig.url,
      'apiKey': SupabaseConfig.anonKey,
    });
  }

  /// El nombre en la red sin lo que le agrega la red: «iMac-del-taller.local»,
  /// «MacBookPro.lan».
  static String computerName(String host) => host
      .replaceFirst(RegExp(r'\.(local|lan|home|attlocal\.net)\.?$'), '')
      .replaceAll('-', ' ')
      .replaceFirst(RegExp(r'MacBook(?=[A-Z])'), 'MacBook ')
      .trim();
}
