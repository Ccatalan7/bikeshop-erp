import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/browser_url.dart';
import '../utils/web_url.dart';

/// Qué versión corre la página del ERP y cuál está publicada.
///
/// Cada publicación deja `/release.json` al lado de la página, con el mismo
/// commit que la página lleva adentro
/// (`.github/workflows/firebase-hosting-merge.yml`).
class WebRelease {
  const WebRelease();

  static const _triedKey = 'vinabike_web_release_tried';

  /// La versión de esta página. Vacía fuera de la web y en una compilación de
  /// prueba: ahí no hay nada que comparar.
  String get running =>
      kIsWeb ? const String.fromEnvironment('VINABIKE_BUILD_TAG') : '';

  /// La publicada, o `null` si no se pudo saber.
  Future<String?> published() async {
    try {
      final response = await http
          .get(
            // El archivo se guarda una hora en el camino: la hora en la dirección
            // pide siempre el último.
            Uri.base.resolve('/release.json').replace(queryParameters: {
              't': '${DateTime.now().millisecondsSinceEpoch}',
            }),
          )
          .timeout(const Duration(seconds: 15));
      return response.statusCode == 200 ? parse(response.body) : null;
    } catch (error) {
      debugPrint('No se pudo leer la versión publicada: $error');
      return null;
    }
  }

  /// El commit de un `release.json` del ERP. Una dirección que no existe
  /// contesta con la página misma, y la tienda tiene el suyo.
  @visibleForTesting
  static String? parse(String body) {
    try {
      final data = jsonDecode(body);
      if (data is! Map || data['target'] != 'erp') return null;
      final commit = data['commit'];
      return commit is String && commit.isNotEmpty ? commit : null;
    } on FormatException {
      return null;
    }
  }

  /// La última versión por la que la página se recargó sola: si igual sigue la
  /// de antes, no se recarga en círculos.
  String? get tried => getSessionStorageValue(_triedKey);
  void rememberTried(String commit) =>
      setSessionStorageValue(_triedKey, commit);

  void reload() => reloadBrowserPage();
}
