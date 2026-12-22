import 'row_search.dart';

/// A searchable value that belongs to a bicycle or one of its related records.
class BikeFinderSearchField {
  const BikeFinderSearchField(
    this.value, {
    this.weight = 100,
    this.wordsOnly = false,
    this.evidence,
  });

  final String? value;
  final int weight;

  /// Un texto largo (notas, lo que se pidió) calza sólo por el comienzo de una
  /// palabra: «ana» no encuentra «semana».
  final bool wordsOnly;

  /// Lo que se muestra cuando la fila apareció por un dato que no está a la
  /// vista. Sin esto, el campo ya se ve en la fila.
  final String? evidence;
}

/// Los campos de una fila, normalizados una vez: buscar recorre todas las filas
/// en cada tecla y no los vuelve a preparar.
class BikeFinderDocument {
  BikeFinderDocument(Iterable<BikeFinderSearchField> fields)
      : _fields = [
          for (final field in fields)
            if (_NormalizedBikeFinderField(field) case final prepared
                when prepared.value.isNotEmpty)
              prepared,
        ];

  /// [base] con más campos, sin volver a prepararla.
  BikeFinderDocument.extend(
      BikeFinderDocument base, Iterable<BikeFinderSearchField> fields)
      : _fields = [...base._fields, ...BikeFinderDocument(fields)._fields];

  final List<_NormalizedBikeFinderField> _fields;

  /// Cada palabra tiene que calzar en algún campo. Devuelve nulo si una no
  /// calza en ninguno. Sin [typos], sólo como se escribió.
  BikeFinderMatch? match(String query, {bool typos = true}) {
    final normalizedQuery = normalizeBikeFinderSearch(query);
    if (normalizedQuery.isEmpty || _fields.isEmpty) return null;
    final queryTokens = normalizedQuery
        .split(_notWord)
        .where((token) => token.isNotEmpty)
        .toSet();
    if (queryTokens.isEmpty) return null;

    var score = 0;
    final evidence = <String>{};
    for (final token in queryTokens) {
      var best = 0;
      var bestHidden = 0;
      var shown = false;
      String? hidden;
      for (final field in _fields) {
        final quality = _tokenMatchQuality(token, field, typos: typos);
        final weighted = quality * field.weight ~/ 100;
        if (weighted == 0) continue;
        if (weighted > best) best = weighted;
        final text = field.source.evidence;
        if (text == null) {
          shown = true;
        } else if (weighted > bestHidden) {
          bestHidden = weighted;
          hidden = text;
        }
      }
      if (best == 0) return null;
      if (!shown && hidden != null) evidence.add(hidden);
      score += best;
    }

    for (final field in _fields) {
      if (field.source.wordsOnly) continue;
      if (field.value == normalizedQuery) {
        score += 70 * field.weight ~/ 100;
        break;
      }
      if (field.value.startsWith(normalizedQuery)) {
        score += 45 * field.weight ~/ 100;
        break;
      }
      if (normalizedQuery.length >= 3 &&
          field.value.contains(normalizedQuery)) {
        score += 24 * field.weight ~/ 100;
        break;
      }
    }

    if (queryTokens.length > 1) score += queryTokens.length * 12;
    return BikeFinderMatch(score, List.unmodifiable(evidence));
  }
}

/// Una fila que calzó, y por qué dato si no está a la vista.
class BikeFinderMatch {
  const BikeFinderMatch(this.score, this.evidence);

  final int score;
  final List<String> evidence;
}

/// Scores an AND-style relational search.
///
/// Every query token must match at least one field, but the matches may come
/// from different records. This lets `oxford felipe 5497` combine bicycle,
/// customer, and telephone data. Small spelling mistakes are tolerated only
/// for alphabetic/alphanumeric tokens of four or more characters; numeric
/// identifiers and telephone fragments remain exact.
int bikeFinderRelationalSearchScore({
  required String query,
  required List<BikeFinderSearchField> fields,
}) =>
    BikeFinderDocument(fields).match(query)?.score ?? 0;

String normalizeBikeFinderSearch(String? value) => foldSearchText(value).trim();

final _notWord = RegExp(r'[^a-z0-9]+');

int _tokenMatchQuality(
  String queryToken,
  _NormalizedBikeFinderField field, {
  bool typos = true,
}) {
  final value = field.value;
  final words = field.words;
  final compactValue = field.compact;

  if (field.source.wordsOnly) {
    if (words.contains(queryToken)) return 96;
    return queryToken.length >= 3 &&
            words.any((word) => word.startsWith(queryToken))
        ? 84
        : 0;
  }

  if (value == queryToken || compactValue == queryToken) return 100;
  if (value.startsWith(queryToken) || compactValue.startsWith(queryToken)) {
    return 88;
  }

  // El `contains` sobre el valor completo se evalúa DESPUÉS del recorrido por
  // palabras, no antes.
  //
  // **Causa medida (2026-09-17, reportada por el dueño):** escribir `pos` no
  // encontraba el módulo POS. `Panel POS` contiene «pos», así que el retorno
  // temprano lo cerraba en 68 y nunca llegaba al bucle que ve la palabra `pos`
  // completa y vale 96; `Postiza Padro`, en cambio, *empieza* con «pos» y se
  // llevaba 88. Una palabra escrita entera es una señal más fuerte que ser el
  // principio de otra palabra más larga, y el orden de las comparaciones lo
  // estaba negando.
  var best = 0;
  for (final word in words) {
    if (word == queryToken) return 96;
    if (queryToken.length >= 2 && word.startsWith(queryToken)) {
      best = best < 84 ? 84 : best;
      continue;
    }
    if (queryToken.length >= 3 && word.contains(queryToken)) {
      best = best < 64 ? 64 : best;
      continue;
    }
    if (!typos) continue;
    final fuzzyQuality = _fuzzyWordQuality(queryToken, word);
    if (fuzzyQuality > best) best = fuzzyQuality;
  }

  if (queryToken.length >= 3 &&
      (value.contains(queryToken) || compactValue.contains(queryToken)) &&
      best < 68) {
    return 68;
  }
  return best;
}

int _fuzzyWordQuality(String queryToken, String candidate) {
  if (queryToken.length < 4 || candidate.length < 4) return 0;
  if (!RegExp('[a-z]').hasMatch(queryToken) ||
      !RegExp('[a-z]').hasMatch(candidate)) {
    return 0;
  }

  final maxDistance = queryToken.length >= 8 ? 2 : 1;
  if ((queryToken.length - candidate.length).abs() > maxDistance) return 0;
  final distance = _boundedDamerauLevenshtein(
    queryToken,
    candidate,
    maxDistance: maxDistance,
  );
  if (distance > maxDistance) return 0;
  return switch (distance) {
    0 => 96,
    1 => 58,
    2 => 42,
    _ => 0,
  };
}

int _boundedDamerauLevenshtein(
  String left,
  String right, {
  required int maxDistance,
}) {
  if (left == right) return 0;
  if ((left.length - right.length).abs() > maxDistance) {
    return maxDistance + 1;
  }

  final rows = List.generate(
    left.length + 1,
    (_) => List<int>.filled(right.length + 1, 0),
  );
  for (var i = 0; i <= left.length; i++) {
    rows[i][0] = i;
  }
  for (var j = 0; j <= right.length; j++) {
    rows[0][j] = j;
  }

  for (var i = 1; i <= left.length; i++) {
    var rowMinimum = maxDistance + 1;
    for (var j = 1; j <= right.length; j++) {
      final substitutionCost =
          left.codeUnitAt(i - 1) == right.codeUnitAt(j - 1) ? 0 : 1;
      var distance = _min3(
        rows[i - 1][j] + 1,
        rows[i][j - 1] + 1,
        rows[i - 1][j - 1] + substitutionCost,
      );
      if (i > 1 &&
          j > 1 &&
          left.codeUnitAt(i - 1) == right.codeUnitAt(j - 2) &&
          left.codeUnitAt(i - 2) == right.codeUnitAt(j - 1)) {
        final transposed = rows[i - 2][j - 2] + 1;
        if (transposed < distance) distance = transposed;
      }
      rows[i][j] = distance;
      if (distance < rowMinimum) rowMinimum = distance;
    }
    if (rowMinimum > maxDistance) return maxDistance + 1;
  }
  return rows[left.length][right.length];
}

int _min3(int first, int second, int third) {
  var result = first < second ? first : second;
  if (third < result) result = third;
  return result;
}

class _NormalizedBikeFinderField {
  _NormalizedBikeFinderField(this.source)
      : value = normalizeBikeFinderSearch(source.value),
        weight = source.weight.clamp(1, 200);

  final BikeFinderSearchField source;
  final String value;
  final int weight;

  late final List<String> words =
      value.split(_notWord).where((word) => word.isNotEmpty).toList();
  late final String compact = value.replaceAll(_notWord, '');
}
