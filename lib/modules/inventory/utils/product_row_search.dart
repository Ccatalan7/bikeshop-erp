import '../../../shared/utils/row_search.dart';

/// Keep the same terms in the product preview request and its local fallback.
List<String> productSearchTerms(String query) => foldSearchText(query)
    .split(RegExp(r'\s+'))
    .where((word) => word.isNotEmpty)
    .map(stemProductTerm)
    .toList(growable: false);

/// Existing catalog plural rule, also used when reading product evidence.
String stemProductTerm(String word) {
  if (word.length <= 3 || word == 'tres') return word;
  if (word.endsWith('es') && 'ldrn'.contains(word[word.length - 3])) {
    return word.substring(0, word.length - 2);
  }
  return word.endsWith('s') ? word.substring(0, word.length - 1) : word;
}
