/// The same PDF layout for embedded Flutter text and the server reader.
/// Coordinates are points from the upper-left corner, before rendering.
List<StatementTextBand> statementTextBands(List<StatementTextBand> lines) {
  lines.sort((a, b) {
    final top = a.top.compareTo(b.top);
    return top != 0 ? top : a.tokens.first.left.compareTo(b.tokens.first.left);
  });
  final bands = <StatementTextBand>[];
  for (final line in lines) {
    if (bands.isNotEmpty &&
        line.top < bands.last.bottom - 0.5 &&
        line.bottom > bands.last.top + 0.5) {
      bands.last.add(top: line.top, bottom: line.bottom, tokens: line.tokens);
    } else {
      bands.add(line);
    }
  }
  return bands;
}

String renderStatementPage(List<StatementTextBand> bands) => bands
    .map((band) => band.render())
    .where((line) => line.trim().isNotEmpty)
    .join('\n');

int repairStatementRows(List<List<StatementTextBand>> pages) {
  var repaired = 0;
  for (var pageIndex = 0; pageIndex + 1 < pages.length; pageIndex++) {
    final current = pages[pageIndex];
    final next = pages[pageIndex + 1];
    final orphanIndex = current.lastIndexWhere(
      (band) => band.isNumericOnlyMovementTail,
    );
    final nextRowIndex = next.indexWhere((band) => band.hasLeadingDate);
    if (orphanIndex < 0 || nextRowIndex < 0) continue;

    final nextRow = next[nextRowIndex];
    if (nextRow.hasMovementAmount) continue;

    final orphan = current.removeAt(orphanIndex);
    nextRow.absorbTokens(orphan.tokens);
    repaired += 1;
  }
  return repaired;
}

class StatementTextToken {
  const StatementTextToken({
    required this.text,
    required this.left,
  });

  final String text;
  final double left;
}

class StatementTextBand {
  StatementTextBand({
    required this.top,
    required this.bottom,
    required List<StatementTextToken> tokens,
  }) : tokens = List<StatementTextToken>.from(tokens);

  double top;
  double bottom;
  final List<StatementTextToken> tokens;

  bool get hasLeadingDate {
    return RegExp(r'^\s*\d{1,2}\s*[/.-]\s*\d{1,2}\s*[/.-]\s*\d{2,4}')
        .hasMatch(render());
  }

  bool get hasMovementAmount {
    return tokens.any(
      (token) => token.left >= 350 && _looksLikePositionedAmount(token.text),
    );
  }

  bool get isNumericOnlyMovementTail {
    final visible = tokens.where((token) => token.text.trim().isNotEmpty);
    return visible.length >= 2 &&
        visible.every(
          (token) =>
              token.left >= 350 && _looksLikePositionedAmount(token.text),
        );
  }

  void add({
    required double top,
    required double bottom,
    required List<StatementTextToken> tokens,
  }) {
    if (top < this.top) this.top = top;
    if (bottom > this.bottom) this.bottom = bottom;
    this.tokens.addAll(tokens);
  }

  void absorbTokens(Iterable<StatementTextToken> other) {
    tokens.addAll(other);
  }

  String render() {
    tokens.sort((left, right) => left.left.compareTo(right.left));
    const pointsPerColumn = 2.0;
    final characters = <String>[];
    var occupiedThrough = -1;

    for (final token in tokens) {
      var start = (token.left / pointsPerColumn).round();
      if (start <= occupiedThrough) start = occupiedThrough + 1;
      while (characters.length < start) {
        characters.add(' ');
      }
      for (final character in token.text.runes) {
        characters.add(String.fromCharCode(character));
      }
      occupiedThrough = characters.length - 1;
    }
    return characters.join().trimRight();
  }
}

bool _looksLikePositionedAmount(String value) {
  return RegExp(r'^(?:-|\d{1,3}(?:\.\d{3})*|\d+)$').hasMatch(value.trim());
}
