import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Lo que un teléfono baja para ver «Entrar».
///
/// Hasta el 2026-12-30 era el ERP entero: `main.dart.js` traía la tienda, el
/// editor del sitio, los chats y los formularios de compra, y la pantalla de
/// entrada venía en el mismo pedazo que la contabilidad y los sueldos. Bastaba
/// un `import` para que volviera a pasar, y nada lo decía.
void main() {
  final web = _WebProgram('lib/main.dart');

  test('lo que se baja al entrar no trae las pantallas que abren otros', () {
    const onDemand = [
      'lib/public_store/widgets/public_store_layout.dart',
      'lib/modules/website/widgets/website_block_renderer.dart',
      'lib/modules/messaging/widgets/chat_window.dart',
      'lib/modules/ai_assistant/widgets/ai_chat_bubble.dart',
      'lib/modules/purchases/pages/purchase_invoice_form_page.dart',
      'lib/modules/inventory/pages/product_form_page.dart',
      'lib/modules/bikeshop/pages/pegas_table_page.dart',
      'lib/modules/mail/work/mail_work_page.dart',
      'lib/shared/widgets/notifications_panel.dart',
      'lib/shared/widgets/ocr_upload_widget.dart',
      'lib/shared/widgets/quick_sale_panel.dart',
      'lib/shared/screens/dashboard_screen.dart',
      'lib/shared/screens/login_screen.dart',
    ];
    for (final path in onDemand) {
      expect(File(path).existsSync(), isTrue, reason: '$path cambió de lugar');
      expect(
        web.wayTo(path),
        isEmpty,
        reason: 'lo trae este camino: córtalo donde se abre, con un '
            'ProgramPart (AppRouter) o en toolbar_panels.dart',
      );
    }
  });

  // En código fuente, que es lo que se puede medir sin compilar. El 2026-12-30
  // eran 22,8 MB y quedaron 10,8. Un archivo de más no lo pasa; una pantalla
  // con todo lo suyo, sí. Si crece de verdad, se mide la web compilada
  // (docs/development/WEB_PREVIEW.md) antes de subirlo.
  test('lo que se baja al entrar cabe en su tope', () {
    expect(web.megabytes, lessThan(12), reason: web.heaviest);
  });

  group('cada página sale de su pedazo', () {
    // Sin los comentarios: un apóstrofo en uno corta la lectura a medias.
    final router = File('lib/shared/routes/app_router.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'^\s*//.*\n', multiLine: true), '');
    final prefixes = [
      for (final match
          in RegExp(r"^import '[^']+' deferred as (\w+)", multiLine: true)
              .allMatches(router))
        match[1]!,
    ];
    final uses = RegExp('\\b(${prefixes.join('|')})\\.[A-Z]');

    test('los pedazos del enrutador están todos en su lista', () {
      expect(prefixes, hasLength(9));
      final list = router.substring(
        router.indexOf('static final List<ProgramPart> parts = ['),
      );
      for (final prefix in prefixes) {
        expect(router, contains('$prefix.loadLibrary()'));
        expect(
          list.substring(0, list.indexOf('];')),
          contains('${prefix}Part,'),
        );
      }
    });

    // Nombrar algo de un pedazo que no se bajó es «Deferred library … was not
    // loaded», y en el Mac no se nota: ahí están todos.
    test('y sólo nombra cosas de ése', () {
      final helpers = RegExp(
        r'(_buildDeferredPageWithNoTransition|_buildStorePage|_buildShellPage)'
        r'\(',
      );
      final covered = <int>{};
      var pages = 0;
      for (final match in helpers.allMatches(router)) {
        final call = router.substring(
          match.end,
          _closing(router, match.end),
        );
        if (call.contains('BuildContext context') ||
            call.contains('String key')) {
          continue;
        }
        pages++;
        final part = match[1] == '_buildDeferredPageWithNoTransition'
            ? RegExp(r'\b(\w+)Part,').firstMatch(call)![1]!
            : 'store';
        for (final use in uses.allMatches(call)) {
          covered.add(match.end + use.start);
          expect(use[1], part, reason: call.trim());
        }
      }
      expect(pages, greaterThan(200));

      // Lo que no es una página dice de cuál es, unas líneas antes.
      for (final use in uses.allMatches(router)) {
        if (covered.contains(use.start)) continue;
        final before = router.substring(use.start - 260, use.start);
        expect(
          before,
          anyOf(
            contains('${use[1]}Part.mayLeave('),
            contains('part: ${use[1]}Part,'),
          ),
          reason: router.substring(use.start, use.start + 60),
        );
      }
    });
  });

  // Sin el pedazo, esperarlo al salir deja a la persona en el aviso de que no se
  // pudo bajar: go_router no navega si la pregunta de salida falla.
  test('nadie espera un pedazo para poder irse', () {
    final router = File('lib/shared/routes/app_router.dart').readAsStringSync();
    expect(router, isNot(contains('Part.load()')));
  });

  test('la página parte sin esperar a Firebase, que no usa', () {
    final main = File('lib/main.dart').readAsStringSync();
    final starts = main.substring(
      main.indexOf('bool _supportsFirebaseInitialization() {'),
    );
    expect(
      starts.substring(0, starts.indexOf('switch (')),
      contains('if (kIsWeb) return false;'),
    );
    final notices = File('lib/shared/services/notification_service.dart')
        .readAsStringSync();
    final init = notices.substring(notices.indexOf('_initInternal() async {'));
    expect(
      init.indexOf('WebNotices.instance.start('),
      lessThan(init.indexOf('_initMobile()')),
      reason: 'en la web los avisos van por WebNotices, y ahí termina',
    );
  });

  test('en el Mac y en Android están antes de la primera pantalla', () {
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains(
        'if (!kIsWeb) await ProgramPart.loadBundled(AppRouter.parts);\n'
        '    runApp(',
      ),
    );
  });

  test('la web pide los paneles de la barra aparte, y el resto los trae', () {
    final web =
        File('lib/shared/widgets/toolbar_panels_web.dart').readAsStringSync();
    final bundled = File('lib/shared/widgets/toolbar_panels_bundled.dart')
        .readAsStringSync();
    expect(web, contains("'toolbar_panels_bundled.dart' deferred as panels"));
    final functions = RegExp(r'^Widget (\w+)\(', multiLine: true);
    final offered = {
      for (final match in functions.allMatches(bundled)) match[1]!,
    };
    expect(offered, hasLength(greaterThan(4)));
    for (final name in offered) {
      expect(web, contains('panels.$name('), reason: 'falta en la web');
    }
  });

  test('un pedazo de la versión anterior no se queda en el navegador', () {
    final hosting =
        jsonDecode(File('firebase.json').readAsStringSync())['hosting'] as List;
    for (final site in hosting.cast<Map<String, dynamic>>()) {
      final rule = (site['headers'] as List)
          .cast<Map<String, dynamic>>()
          .where((rule) => rule['source'] == '**/*.part.js');
      expect(rule, hasLength(1), reason: '${site['target']}');
      expect(
        ((rule.single['headers'] as List).single as Map)['value'],
        'public, max-age=0, must-revalidate',
      );
    }
  });
}

int _closing(String text, int from) {
  var depth = 1;
  var i = from;
  while (depth > 0) {
    final char = text[i];
    if (char == "'") {
      i = text.indexOf("'", i + 1);
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
    }
    i++;
  }
  return i - 1;
}

/// Los archivos que entran con [entry] en la web: sus imports, sin los
/// `deferred` y con la variante de la web en los condicionales.
class _WebProgram {
  _WebProgram(String entry) : _entry = entry {
    final pending = [entry];
    _cameFrom[entry] = '';
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      final file = File(path);
      if (!file.existsSync()) continue;
      final source = file.readAsStringSync();
      _size[path] = source.length;
      for (final directive in _directive.allMatches(source)) {
        if (directive[3]!.contains(_deferred)) continue;
        var target = directive[1]!;
        for (final variant in _variant.allMatches(directive[2]!)) {
          if (variant[1]!.contains('js_interop') ||
              variant[1]!.contains('html')) {
            target = variant[2]!;
            break;
          }
        }
        final next = _path(path, target);
        if (next == null || _cameFrom.containsKey(next)) continue;
        _cameFrom[next] = path;
        pending.add(next);
      }
    }
  }

  static final _directive = RegExp(
    r"^(?:import|export|part)\s+'([^']+)'"
    r"((?:\s*if\s*\([^)]*\)\s*'[^']+')*)([^;]*);",
    multiLine: true,
  );
  static final _variant = RegExp(r"if\s*\(([^)]*)\)\s*'([^']+)'");
  static final _deferred = RegExp(r'\bdeferred\s+as\b');

  final String _entry;
  final _cameFrom = <String, String>{};
  final _size = <String, int>{};

  static String? _path(String from, String target) {
    const packages = {
      'package:vinabike_erp/': 'lib/',
      'package:vinabike_public_core/': 'packages/vinabike_public_core/lib/',
    };
    for (final MapEntry(:key, :value) in packages.entries) {
      if (target.startsWith(key)) return value + target.substring(key.length);
    }
    if (target.contains(':')) return null;
    return Uri.parse(from).resolve(target).path;
  }

  double get megabytes =>
      _size.values.fold<int>(0, (sum, size) => sum + size) / 1e6;

  /// El camino de imports hasta [path], vacío si no entra.
  List<String> wayTo(String path) {
    if (!_cameFrom.containsKey(path)) return const [];
    final way = [path];
    while (way.last != _entry) {
      way.add(_cameFrom[way.last]!);
    }
    return way.reversed.toList();
  }

  String get heaviest {
    final files = _size.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return 'lo más pesado: ${[
      for (final file in files.take(12))
        '${file.key} (${file.value ~/ 1000} KB)',
    ].join(', ')}';
  }
}
