import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un pedazo del programa que se baja cuando hace falta.
///
/// En la web, lo que cuelga de un `import … deferred as x` viaja en sus propios
/// archivos; en el Mac, en Android y en las pruebas ya viene con la app, y
/// cargarlo es inmediato. Hasta el 2026-12-30 todas las pantallas del ERP eran
/// un solo pedazo, y para ver «Entrar» un teléfono bajaba también la
/// contabilidad, los sueldos, la tienda y su editor.
///
/// Un pedazo es uno solo por import: `loadLibrary()` devuelve un `Future` nuevo
/// en cada llamada, y quien lo usa necesita saber sin esperar si ya está.
class ProgramPart {
  ProgramPart(this.name, this._fetch);

  /// Con qué nombre recuerda este equipo que lo usó.
  final String name;
  final Future<void> Function() _fetch;

  Future<void>? _loading;
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;

  /// Una sola bajada, la pidan cuantos la pidan. Si falla, el próximo que la
  /// pida la intenta de nuevo.
  Future<void> load() => _loading ??= _fetch().then<void>((_) {
        _isLoaded = true;
      }).onError((Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      });

  /// Los que vinieron con la app, antes de mostrarla: Dart deja `loadLibrary()`
  /// siempre para una vuelta después, y sin esperarlos la primera pantalla se
  /// armaba con el marco vacío. Si uno fallara, la app parte igual y la pantalla
  /// que lo usa lo pide de nuevo.
  static Future<void> loadBundled(Iterable<ProgramPart> parts) async {
    try {
      await Future.wait([for (final part in parts) part.load()])
          .timeout(const Duration(seconds: 2));
    } catch (error) {
      debugPrint('Un pedazo del programa no estaba al partir: $error');
    }
  }

  /// Si se puede salir de una pantalla de este pedazo, que lo dice [ask]. Sin
  /// bajarlo no hay pantalla ni nada escrito en ella: se sale. Esperarlo dejaba
  /// a la persona encerrada en el aviso de que no se pudo bajar (2026-12-30).
  Future<bool> mayLeave(Future<bool> Function() ask) async =>
      !_isLoaded || await ask();

  static const _usedKey = 'program_parts_used';

  /// Recuerda que en este equipo se usa, para [loadUsed].
  Future<void> rememberUse() async {
    if (!kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final used = prefs.getStringList(_usedKey) ?? const [];
      if (used.isNotEmpty && used.first == name) return;
      await prefs.setStringList(
        _usedKey,
        [name, ...used.where((other) => other != name)],
      );
    } catch (error) {
      // Un navegador que no guarda nada: la próxima vez baja al abrirla.
      debugPrint('No se recordó «$name»: $error');
    }
  }

  /// Baja de a uno los de [parts] que este equipo ya usó, el último primero:
  /// cada versión nueva trae pedazos nuevos, y quien trabaja en el taller no
  /// espera de nuevo por el suyo al tocarlo. Lo que nunca abrió, no se baja.
  ///
  /// Los de [always] bajan igual, después: los abre todo el que trabaja aquí.
  static Future<void> loadUsed(
    Iterable<ProgramPart> parts, {
    List<String> always = const [],
  }) async {
    final byName = {for (final part in parts) part.name: part};
    for (final name in {...await _used(), ...always}) {
      try {
        await byName[name]?.load();
      } catch (error) {
        // Sin conexión, o la página es de una versión anterior: lo dice la
        // pantalla cuando alguien la abra.
        debugPrint('No se adelantó «$name»: $error');
        return;
      }
    }
  }

  static Future<List<String>> _used() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_usedKey) ?? const [];
    } catch (error) {
      // Un navegador que no guarda nada baja igual lo que abren todos.
      debugPrint('No se sabe qué usó este equipo: $error');
      return const [];
    }
  }
}
