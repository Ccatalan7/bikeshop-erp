import 'dart:convert';
import 'dart:io' show gzip;

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import 'cart_page_css.dart';
import 'cart_page_view.dart';
import 'checkout_page_css.dart';
import 'checkout_page_script.dart';
import 'checkout_records_script.dart';
import 'mega_menu_view.dart';
import 'photos_script.dart';
import 'places_script.dart';
import 'search_overlay_view.dart';
import 'storefront_css.dart';
import 'storefront_script.dart';
import 'website_page_css.dart';

/// Where the files every public page shares are served.
const sharedFilePrefix = '/_a/';

/// The store's rules and scripts, the same on every page and every site.
///
/// Until 2026-12-04 each page carried them inline: 200 of a category page's
/// 391 KB (49 of its 75 KB compressed), brought again on every click through
/// the menu across the trip from São Paulo, where the size alone cost about
/// 0.3 s (a 75 KB page took 0.75 s to its first byte; a tiny answer from the
/// same server, 0.36 s). Now a page links them as files named after their
/// content: the browser and Firebase Hosting's CDN keep each for a year, a
/// changed file is a new name, and a page carries only what is its own and
/// the theme's values ([storefrontThemeCss], [headerMenuThemeCss]).
///
/// The scripts stay three files, as they were three elements: one failing
/// does not stop the others.
class SharedFile {
  SharedFile._(this.name, this.extension, this.text)
    : bytes = utf8.encode(text);

  /// What the file is, the same in every version: `store-menu-light`.
  final String name;

  /// `css`, `js` or, for the phone menu's levels, `html`.
  final String extension;

  final String text;
  final List<int> bytes;
  late final List<int> gzipped = gzip.encode(bytes);

  /// The first 16 hex digits of the content's SHA-256.
  late final String version = sha256.convert(bytes).toString().substring(0, 16);

  /// Where a page links it: `/_a/store-menu-light.<version>.css`.
  String get path => '$sharedFilePrefix$name.$version.$extension';

  String get contentType => switch (extension) {
    'css' => 'text/css; charset=utf-8',
    'html' => 'text/html; charset=utf-8',
    _ => 'text/javascript; charset=utf-8',
  };
}

/// The store's stylesheet: its rules, the wide menu's when the header has
/// one ([menus]), and the search box's. Only the header's words on an open
/// menu change with the site ([lightMenuSurface], white on a dark surface).
SharedFile sharedStylesheet({
  required bool lightMenuSurface,
  required bool menus,
}) =>
    _files['store${menus ? '-menu' : ''}${lightMenuSurface ? '-light' : ''}']!;

/// The page's scripts in the order a page runs them: the store's, the
/// search box's and, when the header has a wide menu ([menus]), the menu's.
List<SharedFile> sharedScripts({required bool menus}) => [
  _files['store-script']!,
  _files['search-script']!,
  if (menus) _files['menu-script']!,
];

/// A page's own script that is the same on every site ([pageScriptNames]):
/// the cart's and the checkout's, 70 KB the checkout carried inline
/// (2026-12-05). The page links it where the script was, so it still runs
/// after the shared ones and before nothing else.
SharedFile sharedPageScript(String name) {
  assert(pageScriptNames.contains(name), name);
  return _files[name]!;
}

/// The page scripts served as files: the cart's, the checkout's records and
/// page, and the address finder (the checkout and the portal).
const pageScriptNames = {
  'cart-script',
  'checkout-records-script',
  'places-script',
  'checkout-script',
};

/// A page's own rules that change only with the site's theme: the blocks of
/// the home, the editor's pages and the guides (95 KB, 18 KB compressed on
/// every home until 2026-12-05), the cart's and the checkout's. Every page
/// of a site draws the same text, so it is a file named after its content
/// like the others; a new theme is a new name. [name] is one of
/// [siteStylesheetNames].
SharedFile siteStylesheet(String name, WebsiteThemeRoles theme) {
  final text = switch (name) {
    'blocks' => homePageCss(theme),
    'cart' => cartPageCss(theme),
    'checkout' => checkoutPageCss(theme),
    _ => throw ArgumentError.value(name, 'name', 'not a site stylesheet'),
  };
  return _siteFile(name, 'css', text);
}

const siteStylesheetNames = {'blocks', 'cart', 'checkout'};

/// The phone menu's levels as [html] (`PhoneMenu.levelsFile`): the panes its
/// rows open, the same on every page of a site. A file named after its
/// content like the site's stylesheets; the script puts it in the drawer.
SharedFile phoneMenuLevelsFile(String html) =>
    _siteFile(phoneMenuLevelsName, 'html', html);

const phoneMenuLevelsName = 'menu-levels';

/// The extension of each file that changes with the site
/// ([siteStylesheet], [phoneMenuLevelsFile]).
final _siteFileExtensions = {
  for (final name in siteStylesheetNames) name: 'css',
  phoneMenuLevelsName: 'html',
};

SharedFile _siteFile(String name, String extension, String text) {
  final kept = _siteFilesByText[text];
  if (kept != null) {
    // The newest stays last: the first one out is the theme drawn longest
    // ago.
    _siteFiles
      ..remove(kept.path)
      ..[kept.path] = kept;
    return kept;
  }
  final file = SharedFile._(name, extension, text);
  _siteFilesByText[text] = file;
  _siteFiles[file.path] = file;
  // A server keeps the last few themes and menus it drew: a page drawn
  // before the owner changed one still finds its file for a while.
  while (_siteFiles.length > _keptSiteFiles) {
    final oldest = _siteFiles.values.first;
    _siteFiles.remove(oldest.path);
    _siteFilesByText.remove(oldest.text);
  }
  return file;
}

/// Draws every site stylesheet of [theme]: what a server that has not drawn
/// the page does when the browser asks for one of them (the phone menu's
/// levels: `PhoneMenu.levelsFile`).
void drawSiteStylesheets(WebsiteThemeRoles theme) {
  for (final name in siteStylesheetNames) {
    siteStylesheet(name, theme);
  }
}

const _keptSiteFiles = 24;
final Map<String, SharedFile> _siteFiles = {};
final Map<String, SharedFile> _siteFilesByText = {};

final Map<String, SharedFile> _files = {
  for (final file in [
    for (final menus in const [true, false])
      for (final light in const [true, false])
        SharedFile._(
          'store${menus ? '-menu' : ''}${light ? '-light' : ''}',
          'css',
          [
            storefrontRulesCss(lightMenuSurface: light),
            if (menus) headerMenuRulesCss,
            searchOverlayCss,
            photosCss,
          ].join('\n'),
        ),
    SharedFile._('store-script', 'js', '$storefrontScript$photosScript'),
    SharedFile._('search-script', 'js', searchOverlayScript),
    SharedFile._('menu-script', 'js', headerMenuScript),
    SharedFile._('cart-script', 'js', cartPageScript),
    SharedFile._('checkout-records-script', 'js', checkoutRecordsScript),
    SharedFile._('places-script', 'js', placesScript),
    SharedFile._('checkout-script', 'js', checkoutPageScript),
  ])
    file.name: file,
};

/// Answers [path] under [sharedFilePrefix]: the file it names, kept a year
/// by the browser and the CDN. A version this server no longer has (a page
/// built before the last deploy) gets today's file, kept by no one, rather
/// than a page without its styles.
///
/// A site's file ([siteStylesheet], [phoneMenuLevelsFile]) this server has
/// not drawn answers `null`: another server drew the page, and the caller
/// draws the site's files ([drawSiteStylesheets], `PhoneMenu.levelsFile`)
/// and asks again with [drawn], which gives the one just drawn, kept by no
/// one, when the theme or the menu changed between the two.
Response? sharedFileResponse(
  Request request,
  String path, {
  bool drawn = false,
}) {
  final match = RegExp(
    r'^/_a/([a-z-]+)\.([0-9a-f]{16})\.(css|js|html)$',
  ).firstMatch(path);
  final name = match?.group(1);
  if (match != null && _siteFileExtensions.containsKey(name)) {
    if (match.group(3) != _siteFileExtensions[name]) {
      return Response.notFound(null, headers: {'cache-control': 'no-store'});
    }
    final exact = _siteFiles[path];
    if (exact != null) return _fileResponse(request, exact, current: true);
    if (!drawn) return null;
    final latest = _siteFiles.values.where((file) => file.name == name);
    if (latest.isEmpty) {
      return Response.notFound(null, headers: {'cache-control': 'no-store'});
    }
    return _fileResponse(request, latest.last, current: false);
  }
  final file = match == null ? null : _files[name];
  if (file == null || file.extension != match!.group(3)) {
    return Response.notFound(null, headers: {'cache-control': 'no-store'});
  }
  return _fileResponse(request, file, current: match.group(2) == file.version);
}

Response _fileResponse(
  Request request,
  SharedFile file, {
  required bool current,
}) {
  final gzipped = (request.headers['accept-encoding'] ?? '').contains('gzip');
  return Response.ok(
    gzipped ? file.gzipped : file.bytes,
    headers: {
      'content-type': file.contentType,
      'cache-control': current
          ? 'public, max-age=31536000, immutable'
          : 'no-store',
      'content-encoding': ?(gzipped ? 'gzip' : null),
      'vary': 'accept-encoding',
      // A piece of every page, never a page of its own in a search.
      'x-robots-tag': ?(file.extension == 'html' ? 'noindex' : null),
    },
  );
}
