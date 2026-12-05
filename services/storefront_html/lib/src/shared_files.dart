import 'dart:convert';
import 'dart:io' show gzip;

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';

import 'mega_menu_view.dart';
import 'search_overlay_view.dart';
import 'storefront_css.dart';
import 'storefront_script.dart';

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

  /// `css` or `js`.
  final String extension;

  final String text;
  final List<int> bytes;
  late final List<int> gzipped = gzip.encode(bytes);

  /// The first 16 hex digits of the content's SHA-256.
  late final String version = sha256.convert(bytes).toString().substring(0, 16);

  /// Where a page links it: `/_a/store-menu-light.<version>.css`.
  String get path => '$sharedFilePrefix$name.$version.$extension';

  String get contentType => extension == 'css'
      ? 'text/css; charset=utf-8'
      : 'text/javascript; charset=utf-8';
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
          ].join('\n'),
        ),
    SharedFile._('store-script', 'js', storefrontScript),
    SharedFile._('search-script', 'js', searchOverlayScript),
    SharedFile._('menu-script', 'js', headerMenuScript),
  ])
    file.name: file,
};

/// Answers [path] under [sharedFilePrefix]: the file it names, kept a year
/// by the browser and the CDN. A version this server no longer has (a page
/// built before the last deploy) gets today's file, kept by no one, rather
/// than a page without its styles.
Response sharedFileResponse(Request request, String path) {
  final match = RegExp(
    r'^/_a/([a-z-]+)\.([0-9a-f]{16})\.(css|js)$',
  ).firstMatch(path);
  final file = match == null ? null : _files[match.group(1)];
  if (file == null || file.extension != match!.group(3)) {
    return Response.notFound(null, headers: {'cache-control': 'no-store'});
  }
  final current = match.group(2) == file.version;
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
    },
  );
}
