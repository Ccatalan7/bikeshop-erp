/// Local text filter. Prepare the query once, outside the loop over rows.
/// Pass only fields the operator is allowed to search on this surface.
///
/// A word with four digits or more is also compared without separators: that
/// is a phone, a RUT, a folio or an amount («pg02659» finds PG-02659). With
/// fewer it would be a measure, and «24» must not find a 29x2.4 tire.
class RowSearch {
  RowSearch(String? input)
      : _words = foldSearchText(input)
            .split(_spaces)
            .where((s) => s.isNotEmpty)
            .map(_word)
            .toList(growable: false);

  /// Preprocessed catalog terms. A measure such as 16 must not match 160.
  /// Specs that were searchable by fragments can opt out of that boundary.
  RowSearch.terms(Iterable<String> terms, {bool wholeNumbers = true})
      : _words = [
          for (final term in terms)
            (
              literal: wholeNumbers && _digits.hasMatch(term)
                  ? RegExp('(?:^|[^0-9])$term(?![0-9])')
                  : term,
              code: null
            ),
        ];

  final List<({Pattern literal, String? code})> _words;
  bool get isEmpty => _words.isEmpty;
  bool get isNotEmpty => _words.isNotEmpty;

  static final _spaces = RegExp(r'\s+');
  static final _separators = RegExp(r'[\s().+$,/:–-]+');
  static final _digits = RegExp(r'^\d+$');
  static final _longCode = RegExp(r'^(?:[^0-9]*[0-9]){4}');
  // «+56», «(9)», «#2659», «ltda.»: what surrounds a word is not part of it.
  static final _wrapping =
      RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

  static ({String literal, String? code}) _word(String typed) {
    final bare = typed.replaceAll(_wrapping, '');
    final literal = bare.isEmpty ? typed : bare;
    return (
      literal: literal,
      code: _longCode.hasMatch(literal)
          ? literal.replaceAll(_separators, '')
          : null
    );
  }

  // Between two characters of a code, what [_separators] ignores.
  static const _betweenCode = r'[ \t().+$,/:–-]*';

  /// The same question for the database: one regular expression per word, over
  /// the row's `search_text` (folded there, one field per line). All of them
  /// must match. See `DatabaseService.searchRows`.
  List<String> get patterns => [
        for (final (:literal, :code) in _words)
          if (literal is RegExp)
            literal.pattern
          else if (code != null)
            code.runes
                .map((rune) => RegExp.escape(String.fromCharCode(rune)))
                .join(_betweenCode)
          else
            RegExp.escape('$literal'),
      ];

  bool matches(Iterable<Object?> fields) {
    if (isEmpty) return true;
    // A field boundary cannot disappear when compacting a phone or RUT.
    final text = foldSearchText(fields.whereType<Object>().join('\u0000'));
    String? compact;
    for (final word in _words) {
      if (text.contains(word.literal)) continue;
      final code = word.code;
      if (code == null) return false;
      compact ??= text.replaceAll(_separators, '');
      if (!compact.contains(code)) return false;
    }
    return true;
  }

  /// How well [name] answers, to show the best first: 2 when it has every word
  /// from its start («29» in «29 X 1.75», «cadena» in «cadenas»), 1 when some
  /// word is inside another, 0 when what answered was a code or another field.
  int strengthIn(Object? name) {
    final text = foldSearchText(name?.toString());
    if (_wholeWords.every((word) => word.hasMatch(text))) return 2;
    return _words.every((word) => text.contains(word.literal)) ? 1 : 0;
  }

  // In «29x2.25» the «2.25» starts after a letter, and it is whole.
  late final List<RegExp> _wholeWords = [
    for (final (:literal, code: _) in _words)
      if (literal is RegExp)
        literal
      else
        RegExp('(?<![${_startsInDigit.hasMatch('$literal') ? '' : 'a-z'}0-9])'
            '${RegExp.escape('$literal')}'
            '${_endsInDigit.hasMatch('$literal') ? '(?![0-9])' : ''}'),
  ];
  static final _startsInDigit = RegExp(r'^[0-9]');
  static final _endsInDigit = RegExp(r'[0-9]$');
}

/// Shared by local filters and the global and bicycle search engines. Keep
/// punctuation (including folios and email addresses) and fold composed and
/// decomposed spellings alike.
String foldSearchText(String? value) {
  final text = (value ?? '').toLowerCase();
  if (!_accents.hasMatch(text)) return text;
  return text.replaceAllMapped(_accents, (match) => _plain[match[0]] ?? '');
}

const _letters = {
  'a': 'áàäâãåā',
  'e': 'éèëêē',
  'i': 'íìïîī',
  'o': 'óòöôõøō',
  'u': 'úùüûū',
  'n': 'ñ',
  'c': 'ç',
  'y': 'ýÿ',
};
final _plain = {
  for (final entry in _letters.entries)
    for (final letter in entry.value.split('')) letter: entry.key,
};
final _accents = RegExp('[${_letters.values.join()}\u0300-\u036f]');
