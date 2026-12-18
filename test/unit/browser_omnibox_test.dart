import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/browser_omnibox.dart';

void main() {
  test('visited supplier domains rank from a short prefix', () {
    expect(
      browserSiteMatchRank(
        query: 'comer',
        host: 'comercialciclo.cl',
        title: 'Comercial Ciclo',
        url: 'https://comercialciclo.cl',
      ),
      1,
    );
    expect(
      browserSiteMatchRank(
        query: 'comercialciclo.cl',
        host: 'www.comercialciclo.cl',
        title: 'Comercial Ciclo',
        url: 'https://www.comercialciclo.cl',
      ),
      0,
    );
  });

  test('title and URL matches remain available without false positives', () {
    expect(
      browserSiteMatchRank(
        query: 'comercial',
        host: 'proveedor.example',
        title: 'Comercial Ciclo',
        url: 'https://proveedor.example/catalogo',
      ),
      2,
    );
    expect(
      browserSiteMatchRank(
        query: 'shimano',
        host: 'comercialciclo.cl',
        title: 'Comercial Ciclo',
        url: 'https://comercialciclo.cl',
      ),
      -1,
    );
  });

  test('inline completion selects only the untyped domain suffix', () {
    final completion = browserInlineHostCompletion(
      query: 'com',
      rankedHosts: const [
        'google.com',
        'www.comercialciclo.cl',
        'comercialotro.cl',
      ],
    );

    expect(completion, isNotNull);
    expect(completion!.value, 'comercialciclo.cl');
    expect(completion.selectionStart, 3);
    expect(completion.selectionEnd, 'comercialciclo.cl'.length);
  });

  test('inline completion preserves an explicitly typed www prefix', () {
    final completion = browserInlineHostCompletion(
      query: 'www.com',
      rankedHosts: const ['www.comercialciclo.cl'],
    );

    expect(completion?.value, 'www.comercialciclo.cl');
    expect(completion?.selectionStart, 'www.com'.length);
  });

  test('inline completion ignores searches and completed domains', () {
    expect(
      browserInlineHostCompletion(
        query: 'comercial ciclo',
        rankedHosts: const ['comercialciclo.cl'],
      ),
      isNull,
    );
    expect(
      browserInlineHostCompletion(
        query: 'comercialciclo.cl',
        rankedHosts: const ['comercialciclo.cl'],
      ),
      isNull,
    );
  });

  // La navegación por teclado calca el contrato de Chrome: null representa el
  // texto libre del usuario; ↓ entra a la lista, ↑ desde la primera fila
  // vuelve al texto libre, y los extremos no ciclan para que una tecla
  // sostenida no dé vueltas sorpresivas.
  test('el resaltado entra con ↓ y vuelve al texto libre con ↑', () {
    expect(nextOmniboxHighlight(current: null, count: 5, delta: 1), 0);
    expect(nextOmniboxHighlight(current: 0, count: 5, delta: 1), 1);
    expect(nextOmniboxHighlight(current: 1, count: 5, delta: -1), 0);
    expect(nextOmniboxHighlight(current: 0, count: 5, delta: -1), isNull);
    expect(nextOmniboxHighlight(current: null, count: 5, delta: -1), isNull);
  });

  test('los extremos no ciclan y una lista vacía nunca resalta', () {
    expect(nextOmniboxHighlight(current: 4, count: 5, delta: 1), 4);
    expect(nextOmniboxHighlight(current: null, count: 0, delta: 1), isNull);
    expect(nextOmniboxHighlight(current: 2, count: 0, delta: 1), isNull);
    expect(nextOmniboxHighlight(current: 2, count: 5, delta: 0), isNull);
  });

  // El buscador del ERP abre en el navegador lo que es una página, y sólo
  // eso: la misma caja recibe montos, medidas, códigos, correos y archivos.
  group('typedWebAddress', () {
    String? opened(String text) => typedWebAddress(text)?.toString();

    test('un dominio escrito a secas se abre con https', () {
      expect(opened('vinabike.cl'), 'https://vinabike.cl');
      expect(opened('  Ejemplo.CL  '), 'https://ejemplo.cl');
      expect(opened('tienda.ejemplo.com/productos?x=1'),
          'https://tienda.ejemplo.com/productos?x=1');
      expect(opened('ejemplo.de'), 'https://ejemplo.de');
      expect(opened('ejemplo.app'), 'https://ejemplo.app');
      expect(opened('ejemplo.cl:8080/panel'), 'https://ejemplo.cl:8080/panel');
    });

    test('con www o con el esquema escrito basta la forma de dominio', () {
      expect(opened('www.ejemplo.museo'), 'https://www.ejemplo.museo');
      expect(opened('https://ejemplo.bike'), 'https://ejemplo.bike');
      expect(opened('http://192.168.1.10/admin'), 'http://192.168.1.10/admin');
      expect(opened('HTTPS://Ejemplo.cl/Ruta'), 'https://ejemplo.cl/Ruta');
    });

    test('lo que se busca en el ERP no abre ninguna página', () {
      for (final text in <String>[
        '1.234.567', // un monto
        '27.5', // una medida
        'v1.2',
        '2.35x29',
        'CN-HG601.11', // un código de repuesto
        'factura.pdf', // un archivo
        'cartola.xlsx',
        'respaldo.zip', // dominio real, pero aquí es un archivo
        'dr.bike', // palabra de bicicletas, no un dominio que se abra solo
        'sr.lopez',
        'ana@correo.cl', // un correo
        'mailto:ana@correo.cl',
        'javascript:alert(1)',
        'ftp://ejemplo.cl',
        'www.ejemplo', // todavía se está escribiendo
        'ejemplo.c',
        'ejemplo.',
        's.a.',
        'ir a ejemplo.cl', // una frase
        'ejemplo',
        '',
      ]) {
        expect(opened(text), isNull, reason: text);
      }
    });
  });
}
