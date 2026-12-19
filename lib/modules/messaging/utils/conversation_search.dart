import 'package:vinabike_erp/shared/utils/row_search.dart';

/// Shared search semantics for every employee messaging inbox surface.
///
/// Queries are accent-insensitive, punctuation-insensitive and use AND
/// semantics: every non-empty token must be present somewhere in the indexed
/// values. Numeric tokens also match a compact digits-only projection so a
/// formatted Chilean phone can be found with or without spaces and `+`.
abstract final class ConversationSearch {
  static final _punctuation = RegExp(r'[^a-z0-9]+');

  static String normalize(String? value) =>
      foldSearchText(value).replaceAll(_punctuation, ' ').trim();

  static bool matches(
    String normalizedQuery,
    Iterable<Object?> values,
  ) =>
      RowSearch(normalizedQuery).matches(values);
}
