import 'dart:collection';

/// The letters of some texts (a text's formatting, as a block keeps its
/// own), each by its text's name: how the texts of a part of the site that
/// is not made of blocks (a page of the catalog, the product page) take the
/// size, the color and the rest a person gives them in the editor.
typedef WebsiteTextLetters = Map<String, Map<String, dynamic>>;

/// The texts of the pages that are not made of blocks which a person writes
/// in the editor, each by the name it goes by: in [WebsiteTextLetters] and on
/// the page the editor shows (`data-edit-text`).
enum WebsitePartText {
  /// A page of the catalog: its portada, its closing and its guide.
  heroEyebrow,
  heroTitle,
  heroDescription,
  closingTitle,
  closingText,
  guideTitle,

  /// The product page.
  taxNote,
  sheetTitle,
  helpTitle,
  helpText,
  fitsTitle,
  relatedTitle;

  /// Whether its words take more than one line.
  bool get hasLines => switch (this) {
    heroDescription || closingText || helpText => true,
    _ => false,
  };

  static WebsitePartText? of(String name) {
    for (final text in values) {
      if (text.name == name) return text;
    }
    return null;
  }
}

/// What [raw] holds of them, in one order whatever order it was stored in;
/// a text without any is left out.
WebsiteTextLetters websiteTextLetters(Object? raw) {
  final letters = SplayTreeMap<String, Map<String, dynamic>>();
  if (raw is Map) {
    for (final MapEntry(:key, :value) in raw.entries) {
      if (value is! Map || value.isEmpty) continue;
      letters[key.toString()] = Map<String, dynamic>.unmodifiable(
        SplayTreeMap<String, dynamic>.of({
          for (final MapEntry(:key, :value) in value.entries)
            key.toString(): ?value,
        }),
      );
    }
  }
  return Map<String, Map<String, dynamic>>.unmodifiable(letters);
}

/// [letters] with the ones of the text [name] as [own] (none: the design's).
WebsiteTextLetters websiteTextLettersWith(
  WebsiteTextLetters letters,
  String name,
  Map<String, Object?> own,
) => websiteTextLetters({...letters, name: own});
