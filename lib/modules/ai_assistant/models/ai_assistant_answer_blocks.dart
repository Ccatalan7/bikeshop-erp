/// La respuesta del asistente separada en lo que se dibuja distinto: texto en
/// Markdown y tablas (R-86, 2026-12-14).
///
/// La tabla se separa antes de llegar a `MarkdownBody` por dos razones. Su
/// dibujo reparte el ancho en partes iguales, y en la columna del chat dejaba
/// una letra por línea (2026-08-23). Y mientras la respuesta se escribe, una
/// tabla a medias todavía no es una tabla: se verían las barras y los guiones.
library;

import 'package:flutter/foundation.dart';

@immutable
sealed class AIAssistantAnswerBlock {
  const AIAssistantAnswerBlock();
}

class AIAssistantAnswerText extends AIAssistantAnswerBlock {
  const AIAssistantAnswerText(this.markdown);

  final String markdown;
}

class AIAssistantAnswerTable extends AIAssistantAnswerBlock {
  const AIAssistantAnswerTable({required this.columns, required this.rows});

  final List<AIAssistantTableColumn> columns;

  /// Una celda por columna, siempre.
  final List<List<AIAssistantTableCell>> rows;
}

@immutable
class AIAssistantTableColumn {
  const AIAssistantTableColumn({required this.label, this.alignEnd = false});

  final String label;

  /// Las cifras van a la derecha, para compararlas de un vistazo.
  final bool alignEnd;
}

@immutable
class AIAssistantTableCell {
  const AIAssistantTableCell(this.spans);

  final List<AIAssistantTableSpan> spans;

  String get text => spans.map((span) => span.text).join();

  /// Un dato que no está: «—», «-», «n/d» o nada.
  bool get isMissing => _missing.hasMatch(text.trim());

  /// Una cifra: «$1.790», «1.738», «12,5 %», «48 mm».
  bool get isFigure => _figure.hasMatch(text.trim());

  bool get isStrong =>
      spans.isNotEmpty &&
      spans.every((span) => span.strong || span.text.trim().isEmpty);
}

final RegExp _missing =
    RegExp(r'^(?:[-–—]|n/?[da]|s/?i)?$', caseSensitive: false);
final RegExp _figure = RegExp(
  r'^[~≈<>+\-−]?\s?(?:US)?\$?\s?[0-9][0-9.,]*'
  r'(?:\s?(?:%|un\.?|u\.?|uds?\.?|mm|cm|kg|g|h|min|s|días?|meses|años?|x))?$',
  caseSensitive: false,
);

@immutable
class AIAssistantTableSpan {
  const AIAssistantTableSpan(this.text, {this.strong = false, this.href});

  final String text;
  final bool strong;
  final String? href;
}

/// Separa [text]. Con [live], la respuesta todavía se está escribiendo: una
/// tabla muestra sólo sus filas completas, y lo que parece el comienzo de una
/// espera a tener su línea de guiones.
List<AIAssistantAnswerBlock> parseAIAssistantAnswer(
  String text, {
  bool live = false,
}) {
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  // En vivo, la última línea puede estar a medio escribir.
  final pending = live && !text.endsWith('\n') ? lines.length - 1 : -1;
  final blocks = <AIAssistantAnswerBlock>[];
  final prose = <String>[];
  void closeProse() {
    final markdown = prose.join('\n').trim();
    if (markdown.isNotEmpty) blocks.add(AIAssistantAnswerText(markdown));
    prose.clear();
  }

  var fenced = false;
  var index = 0;
  while (index < lines.length) {
    final line = lines[index];
    if (line.trimLeft().startsWith('```')) fenced = !fenced;
    if (!fenced && _looksLikeRow(line)) {
      final next = index + 1;
      if (next < lines.length &&
          _delimiter.hasMatch(lines[next]) &&
          _cells(lines[next]).length == _cells(line).length &&
          next != pending) {
        var end = next + 1;
        while (end < lines.length && _looksLikeRow(lines[end])) {
          end += 1;
        }
        closeProse();
        blocks.add(_table(line, lines[next], <String>[
          for (var row = next + 1; row < end; row += 1)
            if (row != pending || _isWholeRow(lines[row], line)) lines[row],
        ]));
        index = end;
        continue;
      }
      // En vivo, una línea con barras al final del texto puede ser un
      // encabezado que todavía no tiene sus guiones.
      final isTail = lines.skip(next).every(
            (later) => later.trim().isEmpty || _delimiterStart.hasMatch(later),
          );
      if (live && line.trimLeft().startsWith('|') && isTail) break;
    }
    prose.add(line);
    index += 1;
  }
  closeProse();
  return blocks;
}

final RegExp _delimiter =
    RegExp(r'^\s*\|?\s*:?-{1,}:?\s*(?:\|\s*:?-{1,}:?\s*)+\|?\s*$');
final RegExp _delimiterStart = RegExp(r'^[\s|:\-]*$');

bool _looksLikeRow(String line) => line.contains('|') && line.trim().isNotEmpty;

bool _isWholeRow(String line, String header) =>
    line.trimRight().endsWith('|') &&
    _cells(line).length >= _cells(header).length;

/// Las celdas de una línea: sin las barras de los bordes, y una barra escapada
/// es una barra.
List<String> _cells(String line) {
  var row = line.trim();
  if (row.startsWith('|')) row = row.substring(1);
  if (row.endsWith('|') && !row.endsWith(r'\|')) {
    row = row.substring(0, row.length - 1);
  }
  final cells = <String>[];
  final current = StringBuffer();
  for (var at = 0; at < row.length; at += 1) {
    final char = row[at];
    if (char == r'\' && at + 1 < row.length && row[at + 1] == '|') {
      current.write('|');
      at += 1;
    } else if (char == '|') {
      cells.add(current.toString().trim());
      current.clear();
    } else {
      current.write(char);
    }
  }
  cells.add(current.toString().trim());
  return cells;
}

AIAssistantAnswerTable _table(
  String header,
  String delimiter,
  List<String> body,
) {
  final labels = _cells(header);
  final marks = _cells(delimiter);
  final rows = <List<AIAssistantTableCell>>[
    for (final line in body)
      <AIAssistantTableCell>[
        for (final (index, cell) in _cells(line).indexed)
          if (index < labels.length) AIAssistantTableCell(_spans(cell)),
      ],
  ];
  for (final row in rows) {
    while (row.length < labels.length) {
      row.add(const AIAssistantTableCell(<AIAssistantTableSpan>[]));
    }
  }
  bool figures(int column) {
    final cells = rows.map((row) => row[column]);
    return cells.any((cell) => cell.isFigure) &&
        cells.every((cell) =>
            cell.isFigure || cell.isMissing || cell.text.trim().length <= 3);
  }

  return AIAssistantAnswerTable(
    columns: <AIAssistantTableColumn>[
      for (var column = 0; column < labels.length; column += 1)
        AIAssistantTableColumn(
          label: _spans(labels[column]).map((span) => span.text).join(),
          // La primera nombra la opción. En las demás manda lo que el modelo
          // marcó («---:») o, si no marcó nada, que sean cifras.
          alignEnd: column > 0 &&
              (marks[column].endsWith(':') && !marks[column].startsWith(':') ||
                  !marks[column].contains(':') && figures(column)),
        ),
    ],
    rows: rows,
  );
}

final RegExp _inline = RegExp(
  r'\*\*(.+?)\*\*|__(.+?)__|\[([^\]]+)\]\((https?://[^)\s]+)\)',
);

/// El texto de una celda: negrita y enlaces. Lo demás de Markdown se lee como
/// texto, sin sus marcas.
List<AIAssistantTableSpan> _spans(String cell) {
  final text = cell.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ');
  String plain(String value) =>
      value.replaceAll(RegExp(r'[*`]'), '').replaceAll(RegExp(r'\s+'), ' ');
  final spans = <AIAssistantTableSpan>[];
  var from = 0;
  for (final match in _inline.allMatches(text)) {
    if (match.start > from) {
      spans.add(AIAssistantTableSpan(plain(text.substring(from, match.start))));
    }
    final strong = match.group(1) ?? match.group(2);
    spans.add(strong != null
        ? AIAssistantTableSpan(plain(strong), strong: true)
        : AIAssistantTableSpan(plain(match.group(3)!), href: match.group(4)));
    from = match.end;
  }
  if (from < text.length) {
    spans.add(AIAssistantTableSpan(plain(text.substring(from))));
  }
  return spans.where((span) => span.text.isNotEmpty).toList(growable: false);
}
