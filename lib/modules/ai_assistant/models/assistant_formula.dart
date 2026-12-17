/// La cuenta de un «¿y si…?»: + − × ÷, paréntesis, `min(…)`, `max(…)` y los
/// supuestos que mueve la persona. Nada más: no es código.
///
/// Es la misma gramática de `parseFormula` en el servidor
/// (`_shared/ai_agent/drawings.ts`), que ya la revisó y la dejó limpia; las dos
/// se prueban con los mismos casos (`test/fixtures/assistant_drawings.json`).
library;

import 'dart:math' as math;

typedef _Node = double Function(Map<String, double> values);

class AssistantFormula {
  const AssistantFormula._(this._tree);

  final _Node _tree;

  /// Puede no ser un número: una división por cero no lo es.
  double evaluate(Map<String, double> values) => _tree(values);

  static AssistantFormula? tryParse(String source, Iterable<String> names) {
    final tokens = _tokens(source, names.toSet());
    if (tokens == null || tokens.isEmpty) return null;
    final reader = _Reader(tokens);
    final tree = reader.expression();
    return tree == null || !reader.isDone ? null : AssistantFormula._(tree);
  }

  static List<String>? _tokens(String source, Set<String> names) {
    final pattern = RegExp(r'\s*(\d+(?:\.\d+)?|[a-z][a-z0-9_]*|[-+*/(),])');
    final text = source.trimRight();
    final tokens = <String>[];
    var at = 0;
    while (at < text.length) {
      final match = pattern.matchAsPrefix(text, at);
      if (match == null) return null;
      final token = match.group(1)!;
      if (RegExp('^[a-z]').hasMatch(token) &&
          !names.contains(token) &&
          !_functions.contains(token)) {
        return null;
      }
      tokens.add(token);
      at = match.end;
    }
    return tokens;
  }
}

const Set<String> _functions = <String>{'min', 'max'};

class _Reader {
  _Reader(this._tokens);

  final List<String> _tokens;
  int _next = 0;

  bool get isDone => _next == _tokens.length;

  String? get _token => isDone ? null : _tokens[_next];

  bool _take(String token) {
    if (_token != token) return false;
    _next += 1;
    return true;
  }

  _Node? expression() {
    var left = _term();
    while (left != null && (_token == '+' || _token == '-')) {
      final plus = _tokens[_next++] == '+';
      final one = left;
      final other = _term();
      if (other == null) return null;
      left = plus
          ? (values) => one(values) + other(values)
          : (values) => one(values) - other(values);
    }
    return left;
  }

  _Node? _term() {
    var left = _factor();
    while (left != null && (_token == '*' || _token == '/')) {
      final times = _tokens[_next++] == '*';
      final one = left;
      final other = _factor();
      if (other == null) return null;
      left = times
          ? (values) => one(values) * other(values)
          : (values) => one(values) / other(values);
    }
    return left;
  }

  _Node? _factor() {
    final token = _token;
    if (token == null) return null;
    if (_take('-')) {
      final one = _factor();
      return one == null ? null : (values) => -one(values);
    }
    if (_take('(')) {
      final one = expression();
      return one != null && _take(')') ? one : null;
    }
    final number = double.tryParse(token);
    if (number != null) {
      _next += 1;
      return (_) => number;
    }
    if (_functions.contains(token)) {
      _next += 1;
      if (!_take('(')) return null;
      final all = <_Node>[];
      do {
        final one = expression();
        if (one == null) return null;
        all.add(one);
      } while (_take(','));
      if (!_take(')')) return null;
      final pick = token == 'min' ? math.min<double> : math.max<double>;
      return (values) => all.map((one) => one(values)).reduce(pick);
    }
    if (RegExp('^[a-z]').hasMatch(token)) {
      _next += 1;
      return (values) => values[token] ?? double.nan;
    }
    return null;
  }
}
