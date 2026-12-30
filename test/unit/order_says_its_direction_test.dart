import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// En Dart, `.order('x')` sin más ordena de **mayor a menor**: al revés de SQL y
/// de la misma librería en JavaScript. El 2026-12-30 había 104 lecturas así y
/// ninguna lo quería: el reembolso a un cliente proponía el último medio de
/// pago, los clientes de una tarea partían por la Z, y las subcategorías que el
/// editor agregó al menú de la tienda quedaron guardadas de la Z a la A.
///
/// Toda consulta que ordena dice su sentido: `ascending: true` o `false`.
void main() {
  test('toda consulta que ordena dice en qué sentido', () {
    var found = 0;
    final silent = <String>[];
    for (final root in const ['lib', 'packages']) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        if (file.path.contains('/.dart_tool/')) continue;
        for (final (line, saysDirection)
            in _orderedQueries(file.readAsStringSync())) {
          found++;
          if (!saysDirection) silent.add('${file.path}:$line');
        }
      }
    }
    // El 2026-12-30 eran 294: con muchas menos, la búsqueda dejó de reconocer
    // las consultas y la prueba pasaría en blanco.
    expect(found, greaterThan(200),
        reason: 'la búsqueda dejó de encontrar las consultas que ordenan');
    expect(silent, isEmpty,
        reason: 'Sin `ascending`, la librería ordena de mayor a menor. '
            'Escribe ascending: true (A→Z, 1→9, lo más antiguo primero) o '
            'ascending: false.');
  });

  test('reconoce una consulta y no lo que sólo se llama igual', () {
    List<bool> read(String source) =>
        [for (final (_, says) in _orderedQueries(source)) says];

    expect(read("db.from('t').select().order('name');"), [false]);
    expect(read("db.from('t').select().order(column);"), [false]);
    expect(
        read("q.order('name', ascending: true).order('id');"), [true, false]);
    expect(read("q\n    .order(\n  'a',\n  nullsFirst: true,\n);"), [false]);
    expect(read("q.order('a(b', ascending: descending == false);"), [true]);

    expect(read("// q.order('name');"), isEmpty);
    expect(read('CurrentItem.order(order);'), isEmpty,
        reason: 'un constructor');
    expect(read('widget.forms.order(supplierId: id);'), isEmpty,
        reason: 'una función con sus datos por nombre');
  });
}

/// Las consultas que ordenan en [source]: su línea y si dicen el sentido.
Iterable<(int, bool)> _orderedQueries(String source) sync* {
  for (final call in RegExp(r'(\w*)\s*\.order\(').allMatches(source)) {
    final receiver = call[1]!;
    if (receiver.isNotEmpty && receiver[0] != receiver[0].toLowerCase()) {
      continue;
    }
    final at = call.end - '.order('.length;
    final lineStart = source.lastIndexOf('\n', at) + 1;
    if (source.substring(lineStart, at).trimLeft().startsWith('//')) continue;
    final arguments = _argumentsFrom(source, call.end);
    if (RegExp(r'^\s*\w+\s*:').hasMatch(arguments)) continue;
    yield (
      '\n'.allMatches(source.substring(0, at)).length + 1,
      RegExp(r'\bascending\s*:').hasMatch(arguments),
    );
  }
}

/// Lo que va entre el paréntesis que se abrió justo antes de [start] y el suyo.
String _argumentsFrom(String source, int start) {
  var depth = 1;
  String? quote;
  for (var i = start; i < source.length; i++) {
    final char = source[i];
    if (quote != null) {
      if (char == r'\') {
        i++;
      } else if (char == quote) {
        quote = null;
      }
    } else if (char == "'" || char == '"') {
      quote = char;
    } else if (char == '(') {
      depth++;
    } else if (char == ')' && --depth == 0) {
      return source.substring(start, i);
    }
  }
  return source.substring(start);
}
