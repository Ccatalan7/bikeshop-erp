import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// El último paso de cada compilación del ERP para la web
/// (`scripts/erp_web/finish_build.py`).
void main() {
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final loader =
      File('lib/shared/utils/site_fonts_web.dart').readAsStringSync();
  const script = 'scripts/erp_web/finish_build.py';

  /// Los archivos de [family] en `pubspec.yaml`.
  Set<String> filesOf(String family) {
    final start = pubspec.indexOf('- family: $family');
    expect(start, greaterThan(0), reason: '$family ya no está en pubspec.yaml');
    final next = pubspec.indexOf('- family:', start + 1);
    return {
      for (final match in RegExp(r'asset: (assets/fonts/\S+\.ttf)').allMatches(
        pubspec.substring(start, next < 0 ? pubspec.length : next),
      ))
        match[1]!,
    };
  }

  late Directory build;
  setUp(() {
    build = Directory.systemTemp.createTempSync('erp_web');
    addTearDown(() => build.deleteSync(recursive: true));
    final fonts = [
      for (final family in ['Oswald', 'Barlow', 'Manrope'])
        {
          'family': family,
          'fonts': [
            for (final file in filesOf(family)) {'asset': file},
          ],
        },
      {
        'family': 'MaterialIcons',
        'fonts': [
          {'asset': 'fonts/MaterialIcons-Regular.otf'},
        ],
      },
    ];
    File('${build.path}/assets/FontManifest.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(fonts));
    for (final font in fonts) {
      for (final face in font['fonts'] as List) {
        File('${build.path}/assets/${(face as Map)['asset']}')
            .createSync(recursive: true);
      }
    }
    // Flutter escribe su arranque donde la página lo pide.
    File('${build.path}/index.html').writeAsStringSync(
      File('web/index.html').readAsStringSync().replaceFirst(
            '{{flutter_bootstrap_js}}',
            // Uno de sus mensajes nombra la etiqueta.
            "(()=>{warn('add a\\n  <script> tag. Using Promises')})();\n"
                '_flutter.loader.load({});',
          ),
    );
    // Como la deja dart2js 3.10 al final del programa.
    File('${build.path}/main.dart.js').writeAsStringSync(
      'deferredLibraryParts:{home:[0,3],workshop:[0,1,2],entry:[4]},\n'
      'deferredPartUris:[${[
        for (var part = 1; part < 6; part++) '"main.dart.js_$part.part.js"',
      ].join(',')}],\ndeferredPartHashes:["a","b","c","d","e"],',
    );
    // El 1, el 3 y el 5 son grandes; el 2 y el 4, diminutos.
    for (var part = 1; part < 6; part++) {
      File('${build.path}/main.dart.js_$part.part.js').writeAsStringSync(
        'registra($part)${part.isOdd ? ' ' * 12000 : ''}\n'
        '//# sourceMappingURL=main.dart.js_$part.part.js.map\n',
      );
    }
  });

  ProcessResult finish() => Process.runSync('python3', [script, build.path]);
  List<String> families() => [
        for (final font in jsonDecode(
          File('${build.path}/assets/FontManifest.json').readAsStringSync(),
        ) as List)
          (font as Map)['family'] as String,
      ];

  test('las letras del sitio no se bajan antes de la primera pantalla', () {
    final result = finish();
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(families(), ['Manrope', 'MaterialIcons']);
    // Correrlo otra vez no cambia nada.
    expect(finish().exitCode, 0);
    expect(families(), ['Manrope', 'MaterialIcons']);
    expect(
      File('${build.path}/flutter_service_worker.js').readAsStringSync(),
      File('scripts/erp_web/flutter_service_worker.js').readAsStringSync(),
    );
  });

  String page() => File('${build.path}/index.html').readAsStringSync();

  test('la primera pantalla pide sus pedazos junto con el programa', () {
    expect(finish().exitCode, 0);
    final asked = [
      for (final link in RegExp(
        r'<link rel="preload" href="(main\.dart\.js[^"]*)" as="script">',
      ).allMatches(page()))
        link[1],
    ];
    expect(asked, [
      'main.dart.js',
      'main.dart.js_tiny.part.js',
      'main.dart.js_1.part.js',
      'main.dart.js_5.part.js',
    ]);
    final once = page();
    expect(finish().exitCode, 0);
    expect(page(), once);
  });

  test('los diminutos van en uno, que se lee antes de que parta Flutter', () {
    expect(finish().exitCode, 0);
    expect(
      File('${build.path}/main.dart.js_tiny.part.js').readAsStringSync(),
      'registra(2)\nregistra(4)\n',
    );
    // Los sueltos siguen ahí: si el junto no llega, el programa pide ésos.
    for (var part = 1; part < 6; part++) {
      expect(
        File('${build.path}/main.dart.js_$part.part.js').existsSync(),
        isTrue,
      );
    }
    final html = page();
    const tag = '<script src="main.dart.js_tiny.part.js"></script>';
    expect(tag.allMatches(html), hasLength(1));
    expect(html.indexOf(tag), greaterThan(html.indexOf('id="app-shell"')));
    expect(html, contains("'add a\\n  <script> tag. Using Promises'"));
    expect(html, contains('$tag\n  <script>\n    (()=>{warn('));
    expect(
      html.indexOf(tag),
      lessThan(html.indexOf('_flutter.loader.load(')),
    );
  });

  test('sin el pedazo de la entrada, tampoco se publica', () {
    File('${build.path}/main.dart.js').writeAsStringSync(
      'deferredLibraryParts:{home:[0]},deferredPartUris:["x.js"],',
    );
    expect(finish().exitCode, isNot(0));
    final router = File('lib/shared/routes/app_router.dart').readAsStringSync();
    for (final name in ['entry', 'home']) {
      expect(File(script).readAsStringSync(), contains("'$name'"));
      expect(router, contains('deferred as $name'));
    }
  });

  test('si una letra falta, la compilación no se publica', () {
    File('${build.path}/assets/${filesOf('Barlow').first}').deleteSync();
    expect(finish().exitCode, isNot(0));
  });

  test('quien las usa pide las mismas que se sacaron, con todos sus pesos', () {
    for (final family in ['Oswald', 'Barlow']) {
      expect(File(script).readAsStringSync(), contains("'$family'"));
      expect(loader, contains("'$family': ["));
      for (final file in filesOf(family)) {
        final name = file.split('/').last.replaceAll('.ttf', '');
        expect(loader, contains("'$name'"), reason: file);
      }
    }
    // La letra del ERP sí es de la primera pantalla.
    expect(loader, isNot(contains('Manrope')));
  });

  // Pasó el 2026-12-30: el último paso dejó la página en el logo para siempre,
  // con todas las pruebas en verde.
  group('se abre la compilación antes de publicarla', () {
    const check = 'scripts/erp_web/check_it_starts.py';

    test('en la compuerta, y la que sale también', () {
      final gate =
          File('.github/workflows/erp-integrity-gate.yml').readAsStringSync();
      expect(
        gate,
        contains(
          'python3 $script build/web_erp\n'
          '          python3 $check build/web_erp\n',
        ),
      );
      final publish = File('.github/workflows/firebase-hosting-merge.yml')
          .readAsStringSync();
      expect(publish, contains('needs: integrity'));
      expect(
        publish.indexOf('python3 $check build/web_erp'),
        inExclusiveRange(
          publish.indexOf('python3 $script build/web_erp'),
          publish.indexOf('FirebaseExtended/action-hosting-deploy'),
        ),
      );
    });

    /// Un navegador de mentira: [blank] es lo que hace con la página en blanco,
    /// y [entry] con la entrada.
    Future<ProcessResult> open({
      required String blank,
      required String entry,
    }) {
      final browser = File('${build.path}/navegador')
        ..writeAsStringSync(
          '#!/bin/sh\n'
          r'for address; do :; done; site=${address%/*}'
          '\n'
          r'case "$address" in'
          '\n*/__en_blanco) $blank;;\n*) $entry;;\nesac\n',
        );
      Process.runSync('chmod', ['+x', browser.path]);
      return Process.run(
        'python3',
        [check, build.path],
        environment: {'CHROME': browser.path, 'CHROME_SECONDS': '1'},
      );
    }

    /// Lo que cuenta la página de lo que se lee en ella.
    String reads(List<String> texts) =>
        "curl -s -d '${jsonEncode(texts)}' \"\$site/__se_ve\"";
    final opens = reads(['abre']);

    test('parte sólo si se ve la entrada', () async {
      final result =
          await open(blank: opens, entry: reads(['', 'Iniciar Sesión']));
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('parte, y se ve «Iniciar Sesión»'));
      expect(
        File('lib/shared/screens/login_screen.dart').readAsStringSync(),
        contains("'Iniciar Sesión'"),
        reason: 'es lo que busca $check',
      );
    });

    // Con el motor de Flutter andando y nada que mostrar, antes pasaba.
    test('el logo para siempre y el aviso de un pedazo que falta, no',
        () async {
      final stuck = await open(
        blank: opens,
        entry: 'while :; do ${reads([])}; sleep 0.2; done',
      );
      expect(stuck.exitCode, 1);
      expect(stuck.stderr, contains('Se ve: nada, sólo el logo'));

      final missing = await open(
        blank: opens,
        entry: reads(['Esta parte del ERP no se cargó', 'Reintentar']),
      );
      expect(missing.exitCode, 1);
      expect(
        missing.stderr,
        contains('Se ve: Esta parte del ERP no se cargó · Reintentar'),
      );
    });

    // La página se quedaba en el logo si no bajaban dos módulos de Google: con
    // internet, la compuerta no lo veía, y un corte de red la habría frenado.
    test('sin salida a internet: el resultado es sólo del ERP', () async {
      final asked = File('${build.path}/pedido');
      final result = await open(
        blank: 'echo "\$*" > "${asked.path}"; $opens',
        entry: reads(['Iniciar Sesión']),
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        asked.readAsStringSync(),
        contains('--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'),
      );
      expect(
        File(check).readAsStringSync(),
        contains('"useLocalCanvasKit":true'),
        reason: 'el motor sale de la compilación',
      );
    });

    test('un navegador que no abre nada avisa, y no frena la publicación',
        () async {
      for (final broken in ['exit 1', 'sleep 30']) {
        final result =
            await open(blank: broken, entry: reads(['Iniciar Sesión']));
        expect(result.exitCode, 0, reason: broken);
        expect(result.stdout, contains('::warning'), reason: broken);
      }
    });
  });
}
