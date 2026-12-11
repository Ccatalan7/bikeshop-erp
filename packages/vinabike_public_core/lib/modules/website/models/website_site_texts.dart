import 'dart:convert';

import 'website_site_measures.dart';
import 'website_text_letters.dart';

/// The texts of the site's header and footer that are settings of the site
/// (`website_settings`), each with the words of its design: what is drawn
/// while it has none of its own.
const websiteSiteTexts = <String, String>{
  'top_banner_text': '',
  'header_login_label': 'Iniciar sesión',
  'store_description': '',
  'contact_address': '',
  'contact_phone': '',
  'contact_email': '',
  'footer_contact_title': 'Contacto',
  'footer_payments_title': 'Medios de pago',
  'footer_follow_title': '¡Síguenos!',
  'footer_legal': '© {año} {tienda}. Todos los derechos reservados.',
};

/// What the footer's last line says ([raw], as its setting or its design
/// holds it): `{año}` is the [year] it is drawn in and `{tienda}` the name
/// of the [store].
String websiteFooterLegal(
  String raw, {
  required int year,
  required String store,
}) => raw
    .replaceAll('{año}', '$year')
    .replaceAll(
      RegExp(store.trim().isEmpty ? r' ?\{tienda\}' : r'\{tienda\}'),
      store.trim(),
    );

/// The same line as a person wrote it ([words]), to be kept: the year goes
/// on changing by itself, and the name with the store's.
String websiteFooterLegalSetting(
  String words, {
  required int year,
  required String store,
}) {
  final kept = words.replaceAll('$year', '{año}');
  return store.trim().isEmpty
      ? kept
      : kept.replaceAll(store.trim(), '{tienda}');
}

/// Where a text of the site's header or footer is kept: a setting of the
/// site ([websiteSiteTexts]) or an entry of one of its menus
/// (`website_navigation`), by its id.
class WebsiteSiteTextPlace {
  const WebsiteSiteTextPlace.setting(this.key) : inMenu = false;
  const WebsiteSiteTextPlace.menu(this.key) : inMenu = true;

  static const _menu = 'menu#';
  static const _setting = 'site#';

  /// The one a page names ([spec]), in the text it draws with it
  /// (`footLink@menu#…`); `null` for a setting that is no text.
  static WebsiteSiteTextPlace? of(String name) {
    final at = name.indexOf('@');
    final spec = at < 0 ? '' : name.substring(at + 1);
    if (spec.startsWith(_menu) && spec.length > _menu.length) {
      return WebsiteSiteTextPlace.menu(spec.substring(_menu.length));
    }
    if (!spec.startsWith(_setting)) return null;
    final key = spec.substring(_setting.length);
    return websiteSiteTexts.containsKey(key)
        ? WebsiteSiteTextPlace.setting(key)
        : null;
  }

  final String key;
  final bool inMenu;

  /// As a page names it.
  String get spec => '${inMenu ? _menu : _setting}$key';

  @override
  bool operator ==(Object other) =>
      other is WebsiteSiteTextPlace &&
      other.key == key &&
      other.inMenu == inMenu;

  @override
  int get hashCode => Object.hash(key, inMenu);
}

/// The site's setting that holds the letters of the texts of [part].
String websiteSiteLettersKey(WebsiteSitePart part) => '${part.id}_letters';

/// The letters of the texts of [part], with what [setting] holds of them.
WebsiteTextLetters websiteSiteLetters(
  WebsiteSitePart part,
  String Function(String key) setting,
) {
  final raw = setting(websiteSiteLettersKey(part)).trim();
  if (raw.isEmpty) return const {};
  try {
    return websiteTextLetters(jsonDecode(raw));
  } on FormatException {
    return const {};
  }
}

/// The same [letters] as the setting holds them: nothing for none.
String websiteSiteLettersSetting(WebsiteTextLetters letters) =>
    letters.isEmpty ? '' : jsonEncode(letters);
