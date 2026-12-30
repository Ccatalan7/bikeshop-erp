import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/utils/product_row_search.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

void main() {
  test('catálogo conserva plurales y números completos en todos los campos',
      () {
    expect(
        productSearchTerms('Pedales TREs  ANCHOS'), ['pedal', 'tres', 'ancho']);
    final search = RowSearch.terms(productSearchTerms('16 cámaras'));
    expect(search.matches(['Cámara', '16x1.75']), isTrue);
    expect(search.matches(['Camara', 'X-16']), isTrue);
    expect(search.matches(['Cámara', '160']), isFalse);
    expect(search.matches(['Cámaras', '216']), isFalse);
    expect(search.matches(['Cámaras', '1', '6']), isFalse);
    expect(search.matches(['16']), isFalse);
    expect(
        RowSearch.terms(['16'], wholeNumbers: false).matches(['160']), isTrue);
  });

  test('qué tan bien lo dice el nombre: entero, dentro de otra palabra o no',
      () {
    final tube = RowSearch('cámara 29');
    expect(tube.strengthIn('CAMARA 29 X 1.75/2.35'), 2);
    expect(tube.strengthIn('Cámaras 29x2.10'), 2);
    expect(tube.strengthIn('CAMARA 20 X 2.30'), 0);
    expect(tube.strengthIn('CAMARA 700 X 295'), 1);
    expect(RowSearch('piola').strengthIn('Portapiola'), 1);
    expect(RowSearch('2.25').strengthIn('Neumático 29x2.25'), 2);
    expect(RowSearch('6927116100292').strengthIn('CAMARA 20'), 0);
    expect(RowSearch('piola').strengthIn(null), 0);
  });

  test('vacío no exige ni recorre campos', () {
    for (final input in [null, '', ' \n\t ']) {
      final search = RowSearch(input);
      expect(search.isEmpty, isTrue);
      expect(search.matches(const []), isTrue);
    }
  });

  test('todas las palabras, en cualquier orden y campo de la misma fila', () {
    final search = RowSearch('  OxF\t perez  joSe ');
    expect(search.matches(['José Pérez', null, 'Oxford']), isTrue);
    expect(search.matches(['Raúl Pérez', 'Oxford']), isFalse);
    expect(search.matches(['José', 'Pérez']), isFalse);
    expect(RowSearch('null').matches([null]), isFalse);
    expect(RowSearch('oxford').matches(['ox', 'ford']), isFalse);
  });

  test('pliega en ambas direcciones, también con tildes descompuestas', () {
    expect(RowSearch('múñoz nandu').matches(['MUNOZ Ñandú']), isTrue);
    expect(RowSearch('pinguino').matches(['PINGÜINO']), isTrue);
    expect(RowSearch('pe\u0301rez').matches(['Pe\u0301rez']), isTrue);
    expect(RowSearch('jose').matches(['Jose\u0301']), isTrue);
    expect(RowSearch('pén\u0303a').matches(['PENA']), isTrue);
  });

  test('teléfono con prefijo y separadores en la consulta o el registro', () {
    for (final input in ['9 8765', '987654321', '+56 (9) 8765-4321']) {
      final search = RowSearch(input);
      expect(search.matches(['+56 9 8765 4321']), isTrue);
      expect(search.matches([56987654321]), isTrue);
    }
    expect(RowSearch('98765').matches(['+56 9', '8765']), isFalse);
    expect(RowSearch('98765').matches(['+56 9 87X65']), isFalse);
  });

  test('RUT conserva el dígito verificador y acepta K', () {
    expect(RowSearch('12345678k').matches(['12.345.678-K']), isTrue);
    expect(RowSearch('12.345.678-K').matches(['12345678k']), isTrue);
    expect(RowSearch('12345678k').matches(['12.345.678-0']), isFalse);
    expect(RowSearch('123456780').matches(['12.345.678-0']), isTrue);
  });

  test('un código largo se encuentra sin sus separadores', () {
    expect(RowSearch('pg02659').matches(['PG-02659']), isTrue);
    expect(RowSearch('PG-02659').matches(['PG02659']), isTrue);
    expect(RowSearch('700x25c').matches(['Neumático 700 x 25C']), isTrue);
    expect(RowSearch('pg02659').matches(['FV-02659']), isFalse);
  });

  test('los signos que rodean una palabra no cuentan', () {
    expect(
        RowSearch('ltda., #02659').matches(['Ciclo Ltda', 'PG-02659']), isTrue);
    expect(RowSearch('(usada)').matches(['Bicicleta usada']), isTrue);
    // Lo que es sólo un signo se busca tal cual.
    expect(RowSearch('🚲').matches(['🚲 Taller']), isTrue);
    expect(RowSearch('🚲').matches(['Taller']), isFalse);
  });

  test('una medida no cruza un punto, un guion ni un espacio', () {
    expect(RowSearch('neumatico 24').matches(['Neumático 29x2.4']), isFalse);
    expect(RowSearch('21').matches(['Neumático 29x2.1']), isFalse);
    expect(RowSearch('2.1').matches(['Cambio 21 velocidades']), isFalse);
    expect(RowSearch('13').matches(['Cassette 11-34']), isFalse);
    expect(RowSearch('10.5').matches(['Shimano 105']), isFalse);
    expect(RowSearch('29 2.4').matches(['Neumático 29x2.40']), isTrue);
  });

  test('fechas, horas y montos compactos sin alterar texto alfanumérico', () {
    expect(
        RowSearch('21042025 1145 12345').matches([
          '21/04/2025',
          '11:45',
          r'$12.345',
        ]),
        isTrue);
    expect(RowSearch('PG-123').matches(['PG-123']), isTrue);
    expect(RowSearch('a+b').matches(['a+b']), isTrue);
    expect(RowSearch('.*').matches(['abc']), isFalse);
  });

  group('la misma consulta, para la base', () {
    // Como la arma `search_text`: plegado y con un dato por línea.
    bool server(RowSearch search, List<Object?> fields) {
      final row = foldSearchText(fields.whereType<Object>().join('\n'));
      return search.patterns.every((pattern) => RegExp(pattern).hasMatch(row));
    }

    const rows = [
      ['José Pérez', '12.345.678-K', '+56 9 8765 4321', 'Oxford'],
      ['Neumático 29x2.4', 'PG-02659', r'$12.345', 'a.b(c)'],
      ['Cámara 16x1.75', 'Cassette 11-34', '700 x 25C', null],
    ];

    test('contesta igual que la lista ya cargada', () {
      var found = 0;
      for (final row in rows) {
        for (final query in [
          'jose oxford',
          '12345678k',
          '98765',
          '+56 (9) 8765-4321',
          'pg02659',
          '#02659',
          '24',
          '2.4',
          '13',
          '700x25c',
          '12345',
          'a.b(c)',
          '.*',
          '[',
          '  ',
        ]) {
          final search = RowSearch(query);
          final here = search.matches(row);
          expect(server(search, row), here, reason: '$query · $row');
          if (here) found++;
        }
        for (final query in ['16 camaras', '160', 'neumaticos 29', '24']) {
          final search = RowSearch.terms(productSearchTerms(query));
          final here = search.matches(row);
          expect(server(search, row), here, reason: '$query · $row');
          if (here) found++;
        }
      }
      expect(found, greaterThan(10));
    });

    test('la base pliega las mismas letras', () {
      final sql = File('supabase/migrations/'
              '20261219110000_server_lists_search_without_accents.sql')
          .readAsStringSync();
      final letters =
          RegExp(r"'NFC'\)\),\s*'([^']+)',\s*'([^']+)'").firstMatch(sql)!;
      final from = letters[1]!;
      final to = letters[2]!;
      expect(from, hasLength(to.length));
      for (var i = 0; i < from.length; i++) {
        expect(foldSearchText(from[i]), to[i]);
      }
      for (var code = 0xc0; code < 0x180; code++) {
        final letter = String.fromCharCode(code).toLowerCase();
        if (letter.length == 1 && foldSearchText(letter) != letter) {
          expect(from, contains(letter));
        }
      }
    });
  });
}
