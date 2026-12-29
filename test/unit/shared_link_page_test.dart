// La página que abre un enlace compartido y el código de un celular. La sirven la
// tienda (`app-open.html`) y el ERP (`index.html`), y el índice de la tienda sale de
// un guion con su propia copia.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final pages = {
    for (final name in const [
      'web/app-open.html',
      'web/index.html',
      'scripts/sync_seo_index.sh'
    ])
      name: File(name).readAsStringSync()
  };

  // Un iPhone no tiene la app: el esquema vinabike:// ahí es un error, y quien leía
  // el código se quedaba fuera (2026-12-29).
  test('un iPhone o un iPad entra directo por la página', () {
    final phone = RegExp(r'/iPhone\|iPad\|iPod/\.test\(agent\) \|\|\s*'
        r'\(/Macintosh/\.test\(agent\) && navigator\.maxTouchPoints > 1\)');
    pages.forEach((name, page) {
      final found = phone.firstMatch(page);
      expect(found, isNotNull, reason: name);
      expect(found!.start,
          lessThan(page.indexOf('vinabike://app/open', found.start)),
          reason: '$name: antes de intentar la app');
    });
  });

  test('el índice y el guion que lo rehace dicen lo mismo', () {
    String bridge(String page) {
      final start = page.indexOf("if (path !== '/app/open') return;");
      return page.substring(start, page.indexOf('</script>', start));
    }

    expect(bridge(pages['web/index.html']!),
        bridge(pages['scripts/sync_seo_index.sh']!));
  });
}
