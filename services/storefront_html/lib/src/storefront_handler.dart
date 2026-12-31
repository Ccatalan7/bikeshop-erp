import 'android_download_page.dart';
import 'block_product_picks.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:shelf/shelf.dart' show Middleware;
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_query.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/documents/store_document_style.dart'
    show storeDocumentLogoSource;
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';
import 'package:vinabike_public_core/public_store/utils/product_url.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'cart_page_model.dart';
import 'cart_page_view.dart';
import 'checkout_page_view.dart';
import 'order_page_view.dart';
import 'quote_page_model.dart';
import 'quote_page_view.dart';
import 'order_summary_pdf_route.dart';
import 'machine_turns.dart';
import 'page_copies.dart';
import 'phone_menu_view.dart';
import 'quote_offer_pdf_route.dart';
import 'claim_page_view.dart';
import 'reception_sign_route.dart';
import 'reception_sign_view.dart';
import 'delivery_document_pdf_route.dart';
import 'workshop_notice_document_route.dart';
import 'login_page_view.dart';
import 'portal_page_route.dart';
import 'portal_page_view.dart';
import 'catalog_page_model.dart';
import 'catalog_page_view.dart';
import 'catalog_price_list_view.dart';
import 'flutter_shell.dart';
import 'home_page_model.dart';
import 'editor_draft_route.dart';
import 'guides_index_model.dart';
import 'editor_page_model.dart';
import 'editor_page_view.dart';
import 'home_page_view.dart';
import 'policy_page_model.dart';
import 'policy_page_view.dart';
import 'product_page_model.dart';
import 'product_page_view.dart';
import 'public_reads.dart';
import 'retired_product_view.dart';
import 'search_suggestions.dart';
import 'shared_files.dart';
import 'site_layout.dart';
import 'storefront_config.dart';
import 'storefront_shell.dart';

/// The prefix Firebase Hosting forwards to this service for the hidden copy
/// of the store. Pages under it are never indexed nor measured; the same
/// pages answer without it once the public routes point here.
const hiddenRoutePrefix = '/_html';

/// The first segments of an editor page's address (`/pagina/<slug>`, a
/// guide's `/guias/<slug>` and the guides' index).
const _pagePrefixes = {'pagina', 'guias'};

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Adds `x-storefront-source` to every response when the build knows its
/// source ([StorefrontConfig.source]).
Middleware storefrontSourceHeader(String? source) =>
    (Handler inner) => (Request request) async {
      final response = await inner(request);
      if (source == null) return response;
      return response.change(headers: {'x-storefront-source': source});
    };

/// Serves the public store: the home, `/productos`, its categories and
/// searches, product pages, the site's own pages, the cart, the checkout and
/// the customer's account, each built from the public reads.
///
/// Pages are `private, no-cache`: the CDN never keeps a copy and the browser
/// asks again on every visit, while the back button can still restore the
/// page from memory. With [copies] this server keeps the pages that read
/// the same for every visitor and answers them from memory until the
/// database says something they show changed ([PageCopies]): price and stock
/// stay as fresh as the base without reading it on every visit.
///
/// [flutterShell] answers an opened editor page that has a block the HTML
/// does not draw yet ([FlutterShell]); without it such a page is drawn
/// without that block.
Handler storefrontHandler({
  required StorefrontConfig config,
  required PublicReads reads,

  /// Where the editor's drafts read what is saved; [reads] without it.
  PublicReads? editorReads,
  FlutterShell? flutterShell,
  OrderSummaryFonts? orderSummaryFonts,

  /// The editor's draft ([editorDraftResponse]): pages are drawn even with
  /// the site unpublished, and each block names its id.
  bool draft = false,

  /// In the draft, while the operator edits: blocks the store hides are
  /// drawn veiled and every part says what it is
  /// ([PageContext.showsHidden]); «Ver como cliente» shows the store alone.
  bool draftShowsHidden = false,

  /// The public pages already built ([PageCopies]): a page that reads the
  /// same for every visitor is answered from memory while nothing it shows
  /// has changed. Without it every page is built per visit. Never the
  /// editor's draft nor the hidden copy.
  PageCopies? copies,

  /// The turns of the pages built for programs ([MachineTurns]): a crawler's
  /// page is built one at a time and not at all while the database is
  /// strained; it is told to come back instead. A person's page never waits
  /// here, and a kept page is handed to anyone. Without it every page is
  /// built as it is asked.
  MachineTurns? machines,

  /// The clock the pages read the blocks' dates against (R-42); a test
  /// sets its own.
  DateTime Function() clock = DateTime.now,
}) {
  final fonts = orderSummaryFonts ?? OrderSummaryFonts.forConfig(config);
  return (Request request) async {
    final requested = request.requestedUri;
    var path = requested.path;
    final hidden =
        path == hiddenRoutePrefix || path.startsWith('$hiddenRoutePrefix/');
    if (hidden) {
      path = path.substring(hiddenRoutePrefix.length);
      if (path.isEmpty) path = '/';
    }
    if (path == orderSummaryPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return orderSummaryPdf(request, reads: reads, fonts: fonts);
    }
    if (path == quoteOfferPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return quoteOfferPdf(request, reads: reads, fonts: fonts);
    }
    if (path == deliveryDocumentPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return deliveryDocumentPdf(request, reads: reads, fonts: fonts);
    }
    if (path == receptionDocumentPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return receptionDocumentPdf(request, reads: reads, fonts: fonts);
    }
    if (path == workshopNoticeDocumentPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return workshopNoticeDocumentPdf(request, reads: reads, fonts: fonts);
    }
    if (path == receptionSignPdfPath) {
      if (request.method != 'POST') {
        return Response(405, headers: {'allow': 'POST'});
      }
      return receptionSignPdf(request, reads: reads, fonts: fonts);
    }
    // The page answers a GET like any other; the reception, only its code.
    if (path == receptionSignPath && request.method == 'POST') {
      return receptionSignAnswer(request, reads: reads);
    }
    if (path == editorDraftPath) {
      return editorDraftResponse(
        request,
        reads: editorReads ?? reads,
        config: config,
        fonts: fonts,
      );
    }
    if (path == portalViewPath ||
        path == portalFilePath ||
        path == portalActionPath ||
        path == androidReleasePath) {
      if (request.method != 'POST') {
        return Response(
          405,
          headers: {
            'allow': 'POST',
            'cache-control': 'no-store',
            'x-robots-tag': 'noindex',
          },
        );
      }
      return switch (path) {
        portalViewPath => portalViewResponse(request, reads: reads),
        portalFilePath => portalFileResponse(request, reads: reads),
        androidReleasePath => androidReleaseResponse(
          request,
          reads: reads,
          tenantId: config.tenantId,
        ),
        _ => portalActionResponse(request, reads: reads),
      };
    }
    if (path == searchMissPath) {
      if (request.method != 'POST') {
        return Response(
          405,
          headers: {'allow': 'POST', 'cache-control': 'no-store'},
        );
      }
      return searchMissResponse(request, reads: reads);
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, headers: {'allow': 'GET, HEAD'});
    }
    if (path == '/healthz') return Response.ok('ok');
    if (path.startsWith(sharedFilePrefix)) {
      final known = sharedFileResponse(request, path);
      if (known != null) return known;
      // A site's stylesheet or phone menu another server drew the page
      // with: draw them from the site's settings and menu, as the page did.
      try {
        final read = await reads.shell();
        final shell = StorefrontShell.fromJson(
          read.shell,
          checkoutCapabilities: read.payments,
        );
        drawSiteStylesheets(WebsiteThemeRoles.resolve(shell.setting));
        final phone = PhoneMenu(
          shell,
          storeUrl: shell.storeOrigin(config.storeOrigin),
        );
        if (phone.levels.isNotEmpty) await phone.levelsFile();
      } on Object {
        return Response(
          503,
          headers: {'cache-control': 'no-store', 'retry-after': '5'},
        );
      }
      return sharedFileResponse(request, path, drawn: true)!;
    }
    // What a browser or a crawler asks without reading the page's icons.
    if (path == '/favicon.ico') {
      return Response(
        301,
        headers: {
          'location': storeIconPath,
          'cache-control': 'public, max-age=86400',
        },
      );
    }
    if (path.startsWith('/assets/') && config.assetsDir != null) {
      // Flutter publishes the asset key `assets/fonts/x.ttf` at
      // `/assets/assets/fonts/x.ttf`; the key is a path in the repository.
      return _localAsset(config.assetsDir!, path.substring('/assets/'.length));
    }
    if (path.startsWith('/fonts/') && config.assetsDir != null) {
      // Hosting serves `web/` at the root: the fonts' Latin subsets.
      return _localAsset(config.assetsDir!, 'web$path');
    }

    final List<String> segments;
    try {
      segments = Uri(
        path: path,
      ).pathSegments.where((segment) => segment.isNotEmpty).toList();
    } on Object {
      return _plainNotFound();
    }
    final route = _Route(
      config: config,
      reads: reads,
      request: request,
      path: path,
      hidden: hidden,
      flutterShell: flutterShell,
      now: clock(),
      draft: draft,
      showsHidden: draft && draftShowsHidden,
    );
    // The box reads `/buscar` from the store's pages, another origin: a
    // busy database's 503 without the header reached them as a CORS
    // failure, not as the answer it is (2026-10-29).
    final origin = request.headers['origin'] ?? '';
    final searchOrigin =
        segments.length == 1 &&
            segments.single == 'buscar' &&
            config.allowsSearchFrom(origin)
        ? origin
        : null;
    Future<Response> page() async => switch (segments) {
      [] => await route.home(),
      ['productos'] => await route.catalog(null),
      ['productos', 'categoria', final slug] => await route.catalog(slug),
      ['productos', 'categoria', final slug, final landing] =>
        await route.catalog(slug, landingSlug: landing),
      ['servicios'] => await route.catalog(null, services: true),
      ['servicios', 'categoria', final slug] => await route.catalog(
        slug,
        services: true,
      ),
      ['productos', final slug, final sku] => await route.product(slug, sku),
      ['productos', final id] => await route.legacyProduct(id),
      ['producto', final id] => await route.legacyProduct(id),
      [final slug] when publicPolicySlugs.contains(slug) => await route.policy(
        slug,
      ),
      ['contacto'] => await route.contact(),
      ['pagina', final slug] => await route.editorPage(slug),
      ['guias'] => await route.guides(),
      ['guias', final slug] => await route.guide(slug),
      ['buscar'] => await route.searchSuggestions(),
      // `/Guias/Frenos`, `/PAGINA/x`: an editor page's address in lower
      // case, as its slug already is.
      [final first, ...]
          when first != first.toLowerCase() &&
              _pagePrefixes.contains(first.toLowerCase()) =>
        route.lowerCasePath(segments),
      ['carrito'] => await route.cart(),
      ['carrito', 'lineas'] => await route.cartLines(),
      ['checkout'] => await route.checkout(),
      ['checkout', 'lineas'] => await route.checkoutLines(),
      ['cotizacion'] => await route.quote(),
      ['cotizacion', 'lineas'] => await route.quoteLines(),
      ['pedido', final id] when _orderIdPattern.hasMatch(id) =>
        await route.order(id),
      ['cuenta', 'login'] => await route.login(),
      ['cuenta', 'vincular'] => await route.claim(),
      ['cuenta', 'firmar'] => await route.signReception(),
      ['auth', 'callback'] => await route.login(callback: true),
      ['cuenta', 'descargas', 'android'] => await route.androidDownload(),
      ['cuenta'] ||
      [
        'cuenta',
        'pedidos' ||
            'cotizaciones' ||
            'servicios' ||
            'bicicletas' ||
            'perfil' ||
            'direcciones',
      ] => await route.portal(PortalPage.ofPath('/${segments.join('/')}')!),
      // «Soporte» (4h): the list and each conversation.
      ['cuenta', 'chats'] => await route.portal(PortalPage.chats),
      ['cuenta', 'chats', final id] when _uuid.hasMatch(id) =>
        await route.portal(PortalPage.chats),
      // Old addresses, answered with a permanent redirect as Flutter did
      // in the browser: Hosting hands this server every path no other rule
      // claims, so they and an unknown path get a real status.
      ['tienda', 'producto' || 'productos', final id] when _uuid.hasMatch(id) =>
        await route.legacyProduct(id),
      ['tienda', ...final rest] => route.legacyStorePath(rest),
      ['cuenta', 'mensajes'] => route.oldChats(null),
      ['cuenta', 'mensajes', final id] => route.oldChats(id),
      _ => await route.notFound(),
    };
    final keeps = draft || hidden || request.method != 'GET' ? null : copies;
    final kept = keeps == null ? null : _keptPage(segments, path, request);
    // A program's page takes its turn; the draft is the operator's own.
    final turns = !draft && isMachineAgent(request.headers['user-agent'])
        ? machines
        : null;
    Future<Response> build() => turns == null ? page() : turns.run(page);
    try {
      return keeps == null || kept == null
          ? withoutPageValidUntil(await build())
          : await keeps.answer(
              kept.key,
              store: kept.store,
              build: build,
              // Nobody waits for a page that is itself waiting its turn.
              shared: turns == null,
            );
    } on SlowDown catch (wait) {
      return _slowDown(wait);
    } on PublicReadException catch (error) {
      stderr.writeln('read failed for $path: $error');
      return _readFailed(allowOrigin: searchOrigin);
    } on TimeoutException catch (error) {
      stderr.writeln('read timed out for $path: $error');
      return _readFailed(allowOrigin: searchOrigin);
    } on SocketException catch (error) {
      stderr.writeln('read failed for $path: $error');
      return _readFailed(allowOrigin: searchOrigin);
    } on HttpException catch (error) {
      // A connection the other side closed, even after one retry.
      stderr.writeln('read failed for $path: $error');
      return _readFailed(allowOrigin: searchOrigin);
    }
  };
}

/// Where this request's page is kept ([pageCopyKey]): the pages that read the
/// same for every visitor. `null` for the rest, which are built per visit.
PageCopyKey? _keptPage(List<String> segments, String path, Request request) {
  final catalog = switch (segments) {
    ['productos'] ||
    ['servicios'] ||
    ['productos', 'categoria', _] ||
    ['productos', 'categoria', _, _] ||
    ['servicios', 'categoria', _] => true,
    _ => false,
  };
  final single =
      !catalog &&
      switch (segments) {
        [] || ['contacto'] || ['guias'] => true,
        ['productos', _, _] || ['pagina', _] || ['guias', _] => true,
        [final slug] => publicPolicySlugs.contains(slug),
        _ => false,
      };
  if (!catalog && !single) return null;
  return pageCopyKey(
    path: path,
    query: request.requestedUri.query,
    catalog: catalog,
    gzip: _acceptsGzip(request),
    part: request.headers['x-vinabike-part'] == 'product',
  );
}

/// The shell the search box's suggestions read, kept half a minute per
/// server: every keystroke read it again (one of the four reads a server
/// takes at the database at once), and a suggestion only needs the
/// categories' names and paths. A page keeps reading it fresh.
final _searchShells = Expando<({DateTime at, Future<ShellReads> read})>();

Future<ShellReads> _searchShell(PublicReads reads) {
  final kept = _searchShells[reads];
  if (kept != null &&
      DateTime.now().difference(kept.at) < const Duration(seconds: 30)) {
    return kept.read;
  }
  final read = reads.shell();
  _searchShells[reads] = (at: DateTime.now(), read: read);
  // A failed read is not kept (and its error is the caller's to answer).
  read.then<void>(
    (_) {},
    onError: (Object _) {
      if (identical(_searchShells[reads]?.read, read)) {
        _searchShells[reads] = null;
      }
    },
  );
  return read;
}

typedef _SearchAnswer = ({Map<String, Object?> json, bool whole});

/// The box's answers, kept five minutes per server (2026-10-29). Since the
/// box asks the service directly (2026-10-25) nothing in between keeps them,
/// although the answer lets a shared cache do so (`s-maxage=300`): every
/// keystroke of every visitor read the database four or five times, and on
/// 2026-10-29 one search in six answered 503. «ca», «cam», «cad» are what
/// everyone types first. A failed answer, or one missing a read it can do
/// without, is not kept: the next keystroke asks again.
final _searchAnswers =
    Expando<Map<String, ({DateTime at, Future<_SearchAnswer> answer})>>();
const _searchAnswerAge = Duration(minutes: 5);
const _searchAnswersKept = 500;

Future<_SearchAnswer> _keptSearchAnswer(
  PublicReads reads,
  String key,
  Future<_SearchAnswer> Function() read,
) {
  final kept = _searchAnswers[reads] ??= {};
  final hit = kept[key];
  if (hit != null && DateTime.now().difference(hit.at) < _searchAnswerAge) {
    return hit.answer;
  }
  final answer = read();
  // Last in, last out: the map lets the oldest go first.
  kept
    ..remove(key)
    ..[key] = (at: DateTime.now(), answer: answer);
  while (kept.length > _searchAnswersKept) {
    kept.remove(kept.keys.first);
  }
  void drop() {
    if (identical(kept[key]?.answer, answer)) kept.remove(key);
  }

  answer.then<void>((value) {
    if (!value.whole) drop();
  }, onError: (Object _) => drop());
  return answer;
}

class _Route {
  _Route({
    required this.config,
    required this.reads,
    required this.request,
    required this.path,
    required this.hidden,
    required this.flutterShell,
    required this.now,
    this.draft = false,
    this.showsHidden = false,
  });

  final StorefrontConfig config;

  /// When this visit is served ([PageContext.now]).
  final DateTime now;
  final PublicReads reads;
  final Request request;
  final String path;
  final bool hidden;
  final FlutterShell? flutterShell;
  final bool draft;
  final bool showsHidden;

  /// The site is unpublished: the visitor gets the notice, the editor's
  /// draft the page it is editing.
  bool _closed(PageContext context) => !draft && !context.shell.sitePublished;
  final _watch = Stopwatch()..start();

  Uri get _uri => request.requestedUri;

  /// [response] marked with the moment its blocks' dates change it
  /// ([pageValidUntilHeader]): a kept copy of it is built again then, not
  /// when the half hour of [PageCopies.keptFor] runs out (R-42).
  Response _validUntil(Response response, DateTime? change) =>
      change == null || draft
      ? response
      : response.change(
          headers: {pageValidUntilHeader: change.toUtc().toIso8601String()},
        );

  PageContext _context(ShellReads read) => PageContext(
    shell: StorefrontShell.fromJson(
      read.shell,
      checkoutCapabilities: read.payments,
    ),
    tenantId: config.tenantId,
    fallbackOrigin: config.storeOrigin,
    path: path,
    query: _uri.query,
    hidden: hidden,
    supabaseUrl: config.supabaseUrl,
    publishableKey: config.publishableKey,
    draft: draft,
    showsHidden: showsHidden,
    // The editor's draft asks its own origin.
    searchOrigin: draft || hidden ? '' : config.searchOrigin,
    now: now,
  );

  /// `/productos` or a category, with the visitor's search and filters.
  /// `/productos` or, with [services], `/servicios`: the same catalog for the
  /// workshop's services, as Flutter's `_defaultProductTypeForRoute`.
  /// [landingSlug] is a category's page for a measure or a brand
  /// (`/productos/categoria/camaras/aro-26`).
  Future<Response> catalog(
    String? slug, {
    bool services = false,
    String? landingSlug,
  }) async {
    final parsed = parseCatalogQuery(_uri);
    final legacy = slug == null ? _legacyCategoryValue() : null;
    if (legacy != null) {
      return _legacyCategoryCatalog(legacy, parsed, services: services);
    }
    if (slug == null && services) {
      // `/servicios` may be a price list, which lists every service: its
      // first hundred rows, without filters, are read with the shell, the
      // rest once the shell says so. A grid reads its own page instead, and
      // that first read (rows only) is the one wasted.
      final firstPage = reads.catalog(_listingPage(0));
      // Listened to at once: a failure while the shell is read would
      // otherwise be an unhandled error; awaiting it below still throws.
      firstPage.ignore();
      final context = _context(await reads.shell());
      final priceList =
          context.shell.sitePublished &&
          context.shell.presentations
                  .forCatalogRoot(WebsiteCatalogRoot.services)
                  ?.isPriceList ==
              true;
      if (_closed(context)) return _unpublished(context);
      return _catalogPage(
        context,
        null,
        parsed,
        priceList
            ? await _wholeListing(await firstPage)
            : await reads.catalog(
                catalogRequestFor(
                  shell: null,
                  categoryId: null,
                  query: parsed.query,
                  services: true,
                ),
              ),
        dataMs: _watch.elapsedMilliseconds,
        services: true,
      );
    }
    if (slug == null) {
      // The listing does not depend on the shell: read both at once.
      final results = await Future.wait<Object>([
        reads.shell(),
        reads.catalog(
          catalogRequestFor(
            shell: null,
            categoryId: null,
            query: parsed.query,
            services: services,
          ),
        ),
      ]);
      final context = _context(results[0] as ShellReads);
      if (_closed(context)) return _unpublished(context);
      return _catalogPage(
        context,
        null,
        parsed,
        results[1] as CatalogReads,
        dataMs: _watch.elapsedMilliseconds,
        services: services,
      );
    }

    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    final shell = context.shell;
    final resolved = shell.resolveCategorySlug(slug);
    if (resolved == null) {
      return _render(
        unavailableCategoryDocument(context, services: services),
        status: 404,
      );
    }
    final canonical = shell.categoryPath(resolved.id, services: services);
    final presentation = shell.presentationFor(resolved.id);
    final landing = landingSlug == null
        ? null
        : presentation.landingFor(landingSlug);
    if (landingSlug != null) {
      // A page the editor removed or renamed leaves its visitors, and what
      // Google had of it, on its category.
      if (landing == null) return _redirect(canonical);
      final landingPath = publicCategoryLandingPath(
        presentation: presentation,
        landing: landing,
      );
      if (resolved.alias || landingPath != path) {
        return _redirect(landingPath, query: _uri.query);
      }
    } else {
      if (resolved.alias || canonical != path) {
        return _redirect(canonical, query: _uri.query);
      }
      // The category filtered by exactly what one of its pages lists is that
      // page: the clean address, its own title and text.
      if (!services && parsed.error == null) {
        for (final candidate in presentation.landings) {
          if (candidate.matchesQuery(parsed.query)) {
            return _redirect(
              publicCategoryLandingPath(
                presentation: presentation,
                landing: candidate,
              ),
            );
          }
        }
      }
    }
    final catalog = await reads.catalog(
      catalogRequestFor(
        shell: shell,
        categoryId: resolved.id,
        query: parsed.query,
        services: services,
        landing: landing,
      ),
    );
    return _catalogPage(
      context,
      resolved.id,
      parsed,
      catalog,
      dataMs: _watch.elapsedMilliseconds,
      services: services,
      landing: landing,
    );
  }

  /// One page of 100 (the read's ceiling) of every published service, in
  /// name order and without the URL's filters: a price list shows them all
  /// and its search only hides rows (`?q=` included), so clearing it brings
  /// them back.
  CatalogRequest _listingPage(int offset) => CatalogRequest(
    categoryIds: null,
    searchQuery: '',
    brandIds: const [],
    specFilters: null,
    minPrice: null,
    maxPrice: null,
    onlyInStock: false,
    sortBy: 'name',
    limit: 100,
    offset: offset,
    services: true,
    facets: false,
  );

  /// Every row of the services listing, from its [first] page on.
  Future<CatalogReads> _wholeListing(CatalogReads first) async {
    final products = [...first.products];
    final thumbnails = [...first.thumbnails];
    int total(List<Object?> rows) => rows.isNotEmpty && rows.first is Map
        ? ((rows.first as Map)['total_count'] as num?)?.toInt() ?? rows.length
        : 0;
    final all = total(first.products);
    // Up to the listing's own total; fifty pages only guard against a
    // total that never ends.
    for (var offset = 100; offset < all && offset < 5000; offset += 100) {
      final next = await reads.catalog(_listingPage(offset));
      if (next.products.isEmpty) break;
      products.addAll(next.products);
      thumbnails.addAll(next.thumbnails);
    }
    return (
      products: products,
      brandRows: first.brandRows,
      thumbnails: thumbnails,
      facets: first.facets,
      optionLabels: first.optionLabels,
    );
  }

  Future<Response> _catalogPage(
    PageContext context,
    String? categoryId,
    ParsedCatalogQuery parsed,
    CatalogReads catalog, {
    required int dataMs,
    bool services = false,
    WebsiteCatalogLanding? landing,
  }) {
    final model = CatalogPageModel.build(
      page: context,
      uri: _uri,
      query: parsed.query,
      queryError: parsed.error,
      categoryId: categoryId,
      reads: catalog,
      services: services,
      landing: landing,
    );
    return _render(
      model.priceList != null
          ? catalogPriceListDocument(model)
          : catalogPageDocument(model),
      indexable: model.meta.indexable,
      dataMs: dataMs,
    );
  }

  /// `/productos/<slug>/<sku>`. Another slug for the same SKU, or an old path
  /// kept in `product_url_aliases`, answers with a permanent redirect; a
  /// product the store no longer shows, with its retired page.
  Future<Response> product(String slug, String sku) async =>
      _productPage(await reads.productPage(sku: sku), sku: sku);

  Future<Response> _productPage(ProductPageReads data, {String? sku}) async {
    final context = _context((shell: data.shell, payments: data.payments));
    if (_closed(context)) return _unpublished(context);
    final read = data.page;
    if (read == null || read['product'] is! Map) {
      final target = await _aliasTarget(path);
      if (target != null) return _redirect(target, query: _uri.query);
      // Hidden on purpose, 410 with like products for sale; failing another
      // step of the rule, 404 with them (20261211201500).
      final retired = sku == null ? null : await reads.retiredProduct(sku);
      if (retired != null) {
        final model = RetiredProductPageModel.build(
          page: context,
          read: retired,
        );
        return _render(retiredProductDocument(model), status: model.status);
      }
      return _productNotFound(context);
    }
    final model = ProductPageModel.build(page: context, read: read);
    if (!_samePath(model.path, path)) {
      return _redirect(model.path, query: _uri.query);
    }
    // The page script asks for the product part alone when the visitor
    // changes size or color (2026-11-21): same reads, same components.
    final part = request.headers['x-vinabike-part'] == 'product';
    return _render(
      part ? productPagePart(model) : productPageDocument(model),
      indexable: !part && model.meta.indexable,
      dataMs: _watch.elapsedMilliseconds,
      vary: 'accept-encoding, x-vinabike-part',
    );
  }

  /// `/productos/<uuid>` and `/producto/<uuid>`, the product routes before
  /// the SKU one, and any old path in `product_url_aliases`.
  Future<Response> legacyProduct(String id) async {
    String? target;
    if (_uuid.hasMatch(id)) {
      target = await _productPath(id);
      // A product without a SKU lives at its UUID route: it is drawn here.
      if (target != null && _samePath(target, path)) {
        return _productPage(await reads.productPage(productId: id));
      }
    }
    target ??= await _aliasTarget(path);
    if (target != null && !_samePath(target, path)) {
      return _redirect(target, query: _uri.query);
    }
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _productNotFound(context);
  }

  /// `/tienda/...`, where the store lived inside the ERP's web app: the
  /// same path without the prefix, with its query.
  Response legacyStorePath(List<String> rest) => _redirect(
    '/${rest.map(Uri.encodeComponent).join('/')}',
    query: _uri.query,
  );

  /// An editor page's address written with capitals, in lower case.
  Response lowerCasePath(List<String> segments) => _redirect(
    '/${segments.map((segment) => Uri.encodeComponent(segment.toLowerCase())).join('/')}',
    query: _uri.query,
  );

  /// `/cuenta/mensajes[/<id>]`, the chats' old address.
  Response oldChats(String? id) => _redirect(
    id == null ? '/cuenta/chats' : '/cuenta/chats/${Uri.encodeComponent(id)}',
    query: _uri.query,
  );

  /// `/nosotros`, `/envios`, `/devoluciones`, `/terminos`, `/privacidad`:
  /// the editor page and its blocks. A page without public content answers
  /// 404 with the same message Flutter shows.
  Future<Response> policy(String slug) async {
    final data = await reads.policyPages();
    final context = _context((shell: data.shell, payments: data.payments));
    if (_closed(context)) return _unpublished(context);
    final row = PolicyPageModel.rowOf(data, slug);
    final model = PolicyPageModel.build(
      page: context,
      slug: slug,
      reads: data,
      catalog: row == null || pagePicks(row).isEmpty
          ? null
          : await reads.draftPage(row, pagePicks),
    );
    if (model.available) {
      if (await _flutterFallback(
            context,
            model.uncoveredTypes,
            meta: model.meta,
            document: policyPageDocument(model),
          )
          case final fallback?) {
        return fallback;
      }
    }
    final response = _validUntil(
      await _render(
        policyPageDocument(model),
        status: model.available ? 200 : 404,
        indexable: model.meta.indexable,
        dataMs: _watch.elapsedMilliseconds,
      ),
      model.scheduleChange,
    );
    if (model.uncoveredTypes.isEmpty) return response;
    return response.change(
      headers: {'x-storefront-uncovered': model.uncoveredTypes.join(',')},
    );
  }

  /// `/contacto`: the editor page of that name, under its title.
  Future<Response> contact() =>
      _editorPageOf(websiteContactSlug, asGuide: false);

  /// `/carrito`: the frame of the cart; its lines come from [cartLines].
  Future<Response> cart() async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _render(cartPageDocument(context));
  }

  /// `/carrito/lineas?l=<id>:<q>,…`: the visitor's saved lines, re-read
  /// and drawn, as JSON for the cart page. Never stored by a cache: it is
  /// this visitor's basket at this moment.
  /// `/buscar?q=`: what the header's search suggests while the visitor
  /// types (2026-10-24), as JSON ([searchSuggestionsJson]). The catalog's
  /// own search reads it with the catalog's defaults, so «Ver todos» counts
  /// what `/productos?q=` lists. The same letters typed again, or by the next
  /// visitor, are answered from [_keptSearchAnswer] and do not read again.
  Future<Response> searchSuggestions() async {
    var term = (_uri.queryParameters['q'] ?? '').trim();
    // «Incluir agotados»: the database lets it through when the store offers
    // it (20261024050000).
    final withOutOfStock = _uri.queryParameters['stock'] == 'all';
    if (term.length > searchTermMaxLength) {
      term = term.substring(0, searchTermMaxLength);
    }
    if (term.length < 2) {
      return _json(
        searchSuggestionsJson(
          term,
          null,
          tenantId: config.tenantId,
          withOutOfStock: withOutOfStock,
        ),
        cache: 'public, max-age=60',
        crossOrigin: true,
      );
    }
    final answer = draft
        ? await _suggestionsFor(term, withOutOfStock: withOutOfStock)
        : await _keptSearchAnswer(
            reads,
            '${withOutOfStock ? 'all' : 'stock'} $term',
            () => _suggestionsFor(term, withOutOfStock: withOutOfStock),
          );
    return _json(
      answer.json,
      cache: draft ? 'no-store' : 'public, max-age=60, s-maxage=300',
      crossOrigin: true,
    );
  }

  /// What the box suggests for [term]. `whole` is false when a read the
  /// answer can do without failed (the categories, the out-of-stock count,
  /// the correction): such an answer is shown but not kept.
  Future<_SearchAnswer> _suggestionsFor(
    String term, {
    required bool withOutOfStock,
  }) async {
    var whole = true;
    final query = parseCatalogQuery(
      Uri(path: '/productos', queryParameters: {'q': term}),
    ).query;
    CatalogRequest suggest({
      required bool services,
      required int limit,
      bool outOfStock = false,
      bool facets = true,
      bool complete = true,
    }) {
      final base = catalogRequestFor(
        shell: null,
        categoryId: null,
        query: query,
        services: services,
      );
      return CatalogRequest(
        categoryIds: null,
        searchQuery: base.searchQuery,
        brandIds: const [],
        specFilters: null,
        minPrice: null,
        maxPrice: null,
        onlyInStock: base.onlyInStock,
        sortBy: base.sortBy,
        limit: limit,
        offset: 0,
        services: services,
        facets: facets && !services,
        optionLabels: false,
        includeOutOfStock: (withOutOfStock || outOfStock) && !services,
        complete: complete,
      );
    }

    final results = await Future.wait<Object?>([
      draft ? reads.shell() : _searchShell(reads),
      reads.catalog(
        suggest(services: false, limit: searchSuggestedProducts, facets: false),
      ),
      reads.catalog(suggest(services: true, limit: searchSuggestedServices)),
      // What was searched instead of a misspelt word (2026-10-28): never the
      // reason a suggestion fails.
      reads
          .searchCorrection(term)
          .then<String?>(
            (fixed) => fixed,
            onError: (Object _) {
              whole = false;
              return null;
            },
          ),
      // Where the products are and whose: only the category and brand counts
      // (2026-10-29, the brands since 2026-12-04), not the catalog's facets,
      // which also compute prices and every technical value. If they fail,
      // the products come without categories nor brands.
      reads
          .searchFacetCounts(term, includeOutOfStock: withOutOfStock)
          .then<List<Object?>?>(
            (rows) => rows,
            onError: (Object _) {
              whole = false;
              return null;
            },
          ),
    ]);
    final context = _context(results[0] as ShellReads);
    final open = !_closed(context);
    final listed = results[1] as CatalogReads;
    final CatalogReads products = (
      products: listed.products,
      brandRows: listed.brandRows,
      thumbnails: listed.thumbnails,
      facets: results[4] as List<Object?>?,
      optionLabels: listed.optionLabels,
    );
    // Less than a full list in stock: how many more are out of stock, so the
    // box offers them instead of a dead end («casco» showed nothing of 11).
    // Only the total is read: until 2026-10-29 this count also read the
    // category facets, the slowest read the catalog has, and completed its
    // one row with three more reads, for nothing.
    var outOfStock = 0;
    if (open && !withOutOfStock) {
      final shown = searchSuggestionsTotal(products);
      if (shown < searchSuggestedProducts) {
        outOfStock = await reads
            .catalog(
              suggest(
                services: false,
                limit: 1,
                outOfStock: true,
                facets: false,
                complete: false,
              ),
            )
            .then(
              (all) => searchSuggestionsTotal(all) - shown,
              onError: (Object _) {
                whole = false;
                return 0;
              },
            );
      }
    }
    return (
      json: searchSuggestionsJson(
        term,
        open
            ? (
                shell: context.shell,
                products: products,
                services: results[2] as CatalogReads,
              )
            : null,
        tenantId: config.tenantId,
        withOutOfStock: withOutOfStock,
        fixed: results[3] as String?,
        outOfStock: outOfStock < 0 ? 0 : outOfStock,
      ),
      whole: whole,
    );
  }

  Future<Response> cartLines() async =>
      _json(cartLinesJson(await _savedLines(withFits: true)));

  /// `/checkout`: the form, the same for everyone, with the payment methods
  /// the store accepts now; the lines come from [checkoutLines].
  Future<Response> checkout() async {
    final read = await reads.shell();
    final context = _context(read);
    if (_closed(context)) return _unpublished(context);
    final capabilities = CheckoutPageData.capabilitiesOf(read.payments);
    return _render(
      checkoutPageDocument(
        CheckoutPageData(
          page: context,
          methods: capabilities?.availableMethods ?? const [],
          methodsKnown: capabilities != null,
          transferNotice: capabilities?.transferNotice,
          supabaseUrl: config.supabaseUrl,
          publishableKey: config.publishableKey,
        ),
      ),
    );
  }

  /// `/pedido/<id>`: the frame of the order page; the order comes from the
  /// access this tab keeps, so the script reads it.
  Future<Response> order(String id) async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _render(
      orderPageDocument(
        OrderPageData(
          page: context,
          orderId: id,
          supabaseUrl: config.supabaseUrl,
          publishableKey: config.publishableKey,
        ),
      ),
    );
  }

  /// `/cotizacion`: the frame of the quote page; the lines come from
  /// [quoteLines] and a sent quote from the database with its link.
  Future<Response> quote() async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _render(
      quotePageDocument(
        QuotePageData(
          page: context,
          supabaseUrl: config.supabaseUrl,
          publishableKey: config.publishableKey,
        ),
      ),
    );
  }

  /// `/cotizacion/lineas?l=<id>:<q>,…`: the visitor's quote lines re-read,
  /// sold-out ones too (a quote is for what is not on the shelf). Never
  /// stored by a cache: it is this visitor's list now.
  Future<Response> quoteLines() async {
    final saved = parseSavedCartLines(
      request.requestedUri.queryParameters['l'] ?? '',
    );
    final products = await reads.cartProducts([
      for (final line in saved) line.id,
    ]);
    return _json(
      quoteLinesJson(
        QuoteLinesModel.build(
          saved: saved,
          reads: products,
          tenantId: config.tenantId,
        ),
      ),
    );
  }

  /// `/cuenta/**` (4a, 4b): the frame; the customer's page comes from
  /// [portalViewResponse] with the session this browser keeps.
  Future<Response> portal(PortalPage which) async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _render(portalPageDocument(context, which));
  }

  /// `/cuenta/login` (4c): the way in, and `/auth/callback` ([callback]),
  /// where Google returns. The page redeems every link back from Auth; the
  /// editor's own Google return ([loginAnsweredByFlutter]) is answered with
  /// the Flutter store, with the login's head; when that page cannot be read
  /// the visitor is asked to try again rather than shown a page that would
  /// drop the link.
  Future<Response> login({bool callback = false}) async {
    final context = _context(await reads.shell());
    final document = loginPageDocument(
      context,
      entering: callback || _uri.queryParameters.containsKey('code'),
    );
    if (_closed(context)) {
      // A closed store has no login, but Google still returns the editor's
      // own link to /auth/callback, which Flutter redeems as it always did.
      return callback && !hidden
          ? _loginWithFlutter(context, document)
          : _unpublished(context);
    }
    if (hidden || !loginAnsweredByFlutter(_uri.queryParameters.keys)) {
      return _render(document);
    }
    return _loginWithFlutter(context, document);
  }

  /// `/cuenta/vincular` (2026-11-04): where the QR of a reception or a
  /// delivery takes the customer to create the account, greeted by name; the
  /// code stays in the fragment ([claimPageDocument]).
  Future<Response> claim() async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    return _render(claimPageDocument(context));
  }

  /// `/cuenta/firmar` (2026-12-24): where the customer signs the reception of
  /// its bike, with the code of its WhatsApp message
  /// ([receptionSignDocument]). It answers with the store closed too: the
  /// workshop's papers do not depend on it.
  Future<Response> signReception() async {
    final context = _context(await reads.shell());
    return _render(
      receptionSignDocument(
        context,
        logo: storeDocumentLogoSource(
          identityLogoUrl: context.shell.settings['logo_url'],
          tenantId: context.tenantId,
        ),
      ),
    );
  }

  /// `/cuenta/descargas/android`: the team's Android download. It answers
  /// with the store closed too, as Flutter did: the team installs the app
  /// whatever the site's state.
  Future<Response> androidDownload() async =>
      _render(androidDownloadDocument(_context(await reads.shell())));

  Future<Response> _loginWithFlutter(
    PageContext context,
    Component document,
  ) async {
    final shell = await flutterShell?.html(context.storeUrl);
    if (shell == null) return _readFailed();
    final rendered = await renderComponent(document, request: request);
    final html = adaptFlutterShell(
      shell,
      loginPageMeta(context),
      main: mainContentOf(utf8.decode(rendered.body)),
    );
    final gzipped = _acceptsGzip(request)
        ? gzip.encode(utf8.encode(html))
        : null;
    return Response(
      200,
      body: gzipped ?? html,
      headers: {
        ..._pageHeaders(noindex: true),
        'vary': 'accept-encoding',
        'content-encoding': ?(gzipped == null ? null : 'gzip'),
        'x-storefront-fallback': 'flutter',
      },
    );
  }

  /// `/checkout/lineas?l=<id>:<q>,…`: the cart's lines with what the order
  /// states of each one.
  Future<Response> checkoutLines() async =>
      _json(checkoutLinesJson(await _savedLines()));

  /// [withFits]: also what fits the cart («Te puede faltar»), read with
  /// the lines; a cart never fails for it.
  Future<CartLinesModel> _savedLines({bool withFits = false}) async {
    final saved = parseSavedCartLines(
      request.requestedUri.queryParameters['l'] ?? '',
    );
    final ids = [for (final line in saved) line.id];
    final fits = withFits && ids.isNotEmpty
        ? reads
              .cartFits(ids)
              .then<CartFitsReads?>(
                (read) => read,
                onError: (Object error) {
                  stderr.writeln('cart fits unavailable: $error');
                  return null;
                },
              )
        : Future<CartFitsReads?>.value();
    final products = await reads.cartProducts(ids);
    return CartLinesModel.build(
      saved: saved,
      reads: products,
      tenantId: config.tenantId,
      fits: await fits,
    );
  }

  /// [crossOrigin]: the store's pages may read it from this service's own
  /// origin (`StorefrontConfig.searchOrigin`, the search box).
  Response _json(
    Map<String, Object?> value, {
    String cache = 'no-store',
    bool crossOrigin = false,
  }) {
    final body = utf8.encode(jsonEncode(value));
    final gzipped = _acceptsGzip(request) ? gzip.encode(body) : null;
    final origin = request.headers['origin'] ?? '';
    final allowed = crossOrigin && config.allowsSearchFrom(origin);
    return Response.ok(
      gzipped ?? body,
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': cache,
        'x-robots-tag': 'noindex',
        'vary': crossOrigin ? 'accept-encoding, origin' : 'accept-encoding',
        'content-encoding': ?(gzipped == null ? null : 'gzip'),
        'access-control-allow-origin': ?(allowed ? origin : null),
      },
    );
  }

  /// `/`: the editor's home page and its blocks.
  Future<Response> home() async {
    final data = await reads.homePage(pagePicks);
    final context = _context((shell: data.shell, payments: data.payments));
    if (_closed(context)) return _unpublished(context);
    if (data.page == null) return notFound();
    final model = HomePageModel.build(
      page: context,
      reads: data,
      draft: showsHidden,
    );
    if (await _flutterFallback(
          context,
          model.uncoveredTypes,
          meta: model.meta,
          document: homePageDocument(model),
        )
        case final fallback?) {
      return fallback;
    }
    final response = _validUntil(
      await _render(
        homePageDocument(model),
        indexable: model.meta.indexable,
        dataMs: _watch.elapsedMilliseconds,
      ),
      model.scheduleChange,
    );
    if (model.uncoveredTypes.isEmpty) return response;
    return response.change(
      headers: {'x-storefront-uncovered': model.uncoveredTypes.join(',')},
    );
  }

  /// `/pagina/<slug>`: a page the editor creates and its blocks
  /// (`DynamicWebsitePage`, which reads the slug in lower case). A guide
  /// moved to `/guias/<slug>` and the guides' index page to `/guias`.
  Future<Response> editorPage(String requested) async {
    final slug = requested.trim().toLowerCase();
    if (slug.isEmpty || slug.length > 200) return notFound();
    if (slug != requested) {
      return _redirect(
        '/${Uri(pathSegments: ['pagina', slug])}',
        query: _uri.query,
      );
    }
    if (slug == websiteGuidesIndexSlug) {
      // The editor draws the index as the store does: the list, and the
      // page's own blocks after it, as it has them.
      return draft
          ? guides()
          : _redirect(websiteGuidesIndexPath, query: _uri.query);
    }
    if (slug == websiteContactSlug) {
      return draft
          ? contact()
          : _redirect('/$websiteContactSlug', query: _uri.query);
    }
    return _editorPageOf(slug, asGuide: false);
  }

  /// `/guias/<slug>`: a guide, an editor page with the «Guía» template
  /// (2026-10-08).
  Future<Response> guide(String requested) async {
    final slug = requested.trim().toLowerCase();
    if (slug.isEmpty || slug.length > 200) return notFound();
    if (slug != requested) {
      return _redirect(websiteGuidePath(slug), query: _uri.query);
    }
    if (slug == websiteGuidesIndexSlug) {
      return _redirect(websiteGuidesIndexPath, query: _uri.query);
    }
    return _editorPageOf(slug, asGuide: true);
  }

  /// `/guias`: the index page's blocks and every published guide. Flutter
  /// has no such route, so a block the HTML does not draw is left out
  /// rather than handing the page to Flutter.
  Future<Response> guides() async {
    final data = await reads.websitePage(websiteGuidesIndexSlug, pagePicks);
    final context = _context((shell: data.shell, payments: data.payments));
    if (_closed(context)) return _unpublished(context);
    final model = GuidesIndexModel.build(
      page: context,
      reads: data,
      guides: await reads.guides(),
      draft: showsHidden,
    );
    return _render(
      guidesIndexDocument(model),
      indexable: model.meta.indexable,
      dataMs: _watch.elapsedMilliseconds,
    );
  }

  /// The page [slug], at the path its template gives it: a guide asked at
  /// `/pagina/` (or another page at `/guias/`) moves permanently, except in
  /// the editor's draft, which draws it where the editor asks.
  Future<Response> _editorPageOf(String slug, {required bool asGuide}) async {
    final data = await reads.websitePage(slug, pagePicks);
    final context = _context((shell: data.shell, payments: data.payments));
    if (_closed(context)) return _unpublished(context);
    final row = data.page;
    if (row == null) return notFound();
    final isGuide = isWebsiteGuidePageRow(row);
    if (!draft && isGuide != asGuide) {
      return _redirect(
        isGuide
            ? websiteGuidePath(slug)
            : '/${Uri(pathSegments: ['pagina', slug])}',
        query: _uri.query,
      );
    }
    final model = EditorPageModel.build(
      page: context,
      slug: slug,
      reads: data,
      draft: showsHidden,
      guides: isGuide ? await reads.guides() : const [],
      guidesIndexPage: isGuide ? _guidesIndexRow(data.shell) : null,
    );
    // Flutter has no `/guias`: a guide never falls back to it.
    if (!isGuide) {
      if (await _flutterFallback(
            context,
            model.uncoveredTypes,
            meta: model.meta,
            document: editorPageDocument(model),
          )
          case final fallback?) {
        return fallback;
      }
    }
    final response = _validUntil(
      await _render(
        editorPageDocument(model),
        indexable: model.meta.indexable,
        dataMs: _watch.elapsedMilliseconds,
      ),
      model.scheduleChange,
    );
    if (model.uncoveredTypes.isEmpty) return response;
    return response.change(
      headers: {'x-storefront-uncovered': model.uncoveredTypes.join(',')},
    );
  }

  /// The guides' index page as the shell lists published pages, for its
  /// title in a guide's trail.
  static Map<String, dynamic>? _guidesIndexRow(Map<String, dynamic> shell) {
    if (shell['pages'] case final List<Object?> pages) {
      for (final page in pages) {
        if (page is Map && page['slug'] == websiteGuidesIndexSlug) {
          return Map<String, dynamic>.from(page);
        }
      }
    }
    return null;
  }

  Future<Response> notFound() async {
    final context = _context(await reads.shell());
    return _render(
      _messagePage(
        context,
        title: 'No encontramos esta página',
        text: 'Puede que el enlace haya cambiado.',
      ),
      status: 404,
    );
  }

  /// The canonical path of a published product, by id.
  Future<String?> _productPath(String id) async {
    final row = await reads.productById(id);
    if (row == null) return null;
    final target = publicProductPath(Product.fromJson(row));
    return target == '/productos' ? null : target;
  }

  Future<String?> _aliasTarget(String aliasPath) async {
    final id = await reads.productIdForAlias(aliasPath);
    return id == null ? null : _productPath(id);
  }

  /// A category the old `?category=`, `?category_id=` or `?cat=` names, by
  /// id or slug, when it is published.
  /// The old `?category=`, `?category_id=` or `?cat=`, in the Flutter
  /// catalog's order of precedence (the first present wins, even empty).
  String? _legacyCategoryValue() {
    final parameters = _uri.queryParameters;
    final value =
        (parameters['category'] ??
                parameters['category_id'] ??
                parameters['cat'] ??
                '')
            .trim();
    return value.isEmpty ? null : value;
  }

  /// `/productos?category=<value>`: a published category opens at its own
  /// path; anything else that is not a UUID is searched for, unless the URL
  /// already searches, as the Flutter catalog does.
  Future<Response> _legacyCategoryCatalog(
    String value,
    ParsedCatalogQuery parsed, {
    bool services = false,
  }) async {
    final context = _context(await reads.shell());
    if (_closed(context)) return _unpublished(context);
    final id = context.shell.resolveCategorySlug(value)?.id;
    if (id != null) {
      return _redirect(
        context.shell.categoryPath(id, services: services),
        query: _withoutKeys(_uri, const {'category', 'category_id', 'cat'}),
      );
    }
    final query = !_uuid.hasMatch(value) && parsed.query.searchQuery.isEmpty
        ? (query: _withSearch(parsed.query, value), error: parsed.error)
        : parsed;
    final catalog = await reads.catalog(
      catalogRequestFor(
        shell: null,
        categoryId: null,
        query: query.query,
        services: services,
      ),
    );
    return _catalogPage(
      context,
      null,
      query,
      catalog,
      dataMs: _watch.elapsedMilliseconds,
      services: services,
    );
  }

  Future<Response> _productNotFound(PageContext context) => _render(
    _messagePage(
      context,
      title: 'Producto no encontrado',
      text: 'Puede que ya no esté a la venta o que el enlace haya cambiado.',
    ),
    status: 404,
  );

  Future<Response> _unpublished(PageContext context) =>
      _render(unpublishedPage(context), indexable: false);

  Response _redirect(String target, {String query = ''}) {
    final location =
        '${hidden ? hiddenRoutePrefix : ''}$target'
        '${query.isEmpty ? '' : '?$query'}';
    return Response(
      301,
      headers: {
        'location': location,
        'cache-control': 'public, max-age=300',
        if (hidden) 'x-robots-tag': 'noindex',
      },
    );
  }

  /// On a public path, a page with blocks the HTML does not draw yet is
  /// answered with the Flutter store, which draws it whole, carrying this
  /// page's head and words for crawlers ([adaptFlutterShell]); the hidden
  /// copy shows what the HTML draws, to measure it.
  Future<Response?> _flutterFallback(
    PageContext context,
    Set<String> uncovered, {
    required PageMeta meta,
    required Component document,
  }) async {
    if (uncovered.isEmpty || hidden) return null;
    final shell = await flutterShell?.html(context.storeUrl);
    if (shell == null) return null;
    final rendered = await renderComponent(document, request: request);
    final html = adaptFlutterShell(
      shell,
      meta,
      main: mainContentOf(utf8.decode(rendered.body)),
    );
    final gzipped = _acceptsGzip(request)
        ? gzip.encode(utf8.encode(html))
        : null;
    return Response(
      200,
      body: gzipped ?? html,
      headers: {
        ..._pageHeaders(noindex: !meta.indexable),
        'vary': 'accept-encoding',
        'content-encoding': ?(gzipped == null ? null : 'gzip'),
        'x-storefront-uncovered': uncovered.join(','),
        'x-storefront-fallback': 'flutter',
      },
    );
  }

  Future<Response> _render(
    Component document, {
    int status = 200,
    bool indexable = false,
    int? dataMs,
    String vary = 'accept-encoding',
  }) async {
    final data = dataMs ?? _watch.elapsedMilliseconds;
    final rendered = await renderComponent(document, request: request);
    final html = rendered.body;
    // Neither Cloud Run nor Firebase Hosting compresses a proxied page
    // (measured 2026-10-05: 64 KB sent as is), so it is compressed here:
    // ~5× less to send to a slow phone and out of Cloud Run.
    final gzipped = _acceptsGzip(request) ? gzip.encode(html) : null;
    final renderMs = _watch.elapsedMilliseconds - data;
    return Response(
      status,
      body: gzipped ?? html,
      headers: {
        ..._pageHeaders(noindex: hidden || !indexable || status != 200),
        'vary': vary,
        'content-encoding': ?(gzipped == null ? null : 'gzip'),
        'server-timing': 'data;dur=$data, render;dur=$renderMs',
      },
    );
  }
}

/// A catalog URL's query, read the way the Flutter catalog reads it, plus
/// what a plain HTML form sends: a checkbox list repeats its name
/// (`brand=a&brand=b`) and an empty field still sends `min_price=`.
typedef ParsedCatalogQuery = ({WebsiteCatalogQuery query, String? error});

ParsedCatalogQuery parseCatalogQuery(Uri uri) {
  final merged = <String, String>{};
  uri.queryParametersAll.forEach((key, values) {
    final present = values
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    if (present.isEmpty) return;
    final listed =
        WebsiteCatalogQuery.specFilterKeyFromParameter(key) != null ||
        const {
          'brand',
          'brands',
          'brand_id',
          'brand_ids',
          'marca',
          'marcas',
        }.contains(key);
    merged[key] = listed ? present.join(',') : present.last;
  });
  // Old links used `?categoria=mtb` as a collection; Flutter searches it.
  final legacy = merged.remove('categoria');
  if (legacy != null && !merged.containsKey('q')) merged['q'] = legacy;

  final query = WebsiteCatalogQuery.tryParse(
    Uri(path: uri.path, queryParameters: merged),
  );
  if (query == null) {
    return (
      query: WebsiteCatalogQuery(),
      error: 'La URL contiene filtros de catálogo inválidos.',
    );
  }
  if (query.stock == WebsiteCatalogStockFilter.unavailable) {
    return (
      query: _withoutStock(query),
      error:
          'El filtro exclusivo de productos agotados todavía no está disponible.',
    );
  }
  return (query: query, error: null);
}

WebsiteCatalogQuery _withSearch(WebsiteCatalogQuery q, String search) =>
    WebsiteCatalogQuery(
      searchQuery: search,
      productType: q.productType,
      categoryScope: q.categoryScope,
      brandIds: q.brandIds,
      specFilters: q.specFilters,
      minPrice: q.minPrice,
      maxPrice: q.maxPrice,
      stock: q.stock,
      sort: q.sort,
      page: q.page,
      pageSize: q.pageSize,
    );

WebsiteCatalogQuery _withoutStock(WebsiteCatalogQuery q) => WebsiteCatalogQuery(
  searchQuery: q.searchQuery,
  productType: q.productType,
  categoryScope: q.categoryScope,
  brandIds: q.brandIds,
  specFilters: q.specFilters,
  minPrice: q.minPrice,
  maxPrice: q.maxPrice,
  sort: q.sort,
  page: q.page,
  pageSize: q.pageSize,
);

String _withoutKeys(Uri uri, Set<String> keys) {
  final kept = [
    for (final entry in uri.queryParametersAll.entries)
      if (!keys.contains(entry.key))
        for (final value in entry.value)
          '${Uri.encodeQueryComponent(entry.key)}='
              '${Uri.encodeQueryComponent(value)}',
  ];
  return kept.join('&');
}

/// The same product page whatever the encoding of its SKU.
bool _samePath(String canonical, String requested) {
  try {
    return _listEquals(
      Uri(path: canonical).pathSegments,
      Uri(path: requested).pathSegments,
    );
  } on Object {
    return false;
  }
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Component _messagePage(
  PageContext context, {
  required String title,
  required String text,
}) => sitePage(
  context: context,
  meta: PageMeta(
    title: '$title · ${context.shell.storeName}',
    description: text,
    canonicalUrl: '${context.storeUrl}/productos',
    indexable: false,
  ),
  content: [
    div(classes: 'wrap notfound', [
      h1([.text(title)]),
      p([.text(text)]),
      a(classes: 'primary-link', href: '/productos', [
        .text('Ver todos los productos'),
      ]),
    ]),
  ],
);

/// `Accept-Encoding` names gzip with a weight above zero (`gzip;q=0` refuses
/// it).
bool _acceptsGzip(Request request) {
  for (final part in (request.headers['accept-encoding'] ?? '').split(',')) {
    final pieces = part.split(';');
    if (pieces.first.trim().toLowerCase() != 'gzip') continue;
    for (final parameter in pieces.skip(1)) {
      final pair = parameter.split('=');
      if (pair.length == 2 && pair.first.trim().toLowerCase() == 'q') {
        return (double.tryParse(pair.last.trim()) ?? 0) > 0;
      }
    }
    return true;
  }
  return false;
}

Map<String, String> _pageHeaders({
  required bool noindex,
  String contentType = 'text/html; charset=utf-8',
}) => {
  'content-type': contentType,
  'cache-control': 'private, no-cache',
  if (noindex) 'x-robots-tag': 'noindex',
};

/// [allowOrigin]: the store's page that may read the answer (the search
/// box).
Response _readFailed({String? allowOrigin}) => Response(
  503,
  body: utf8.encode(
    '<!DOCTYPE html><html lang="es-CL"><meta charset="utf-8">'
    '<meta name="robots" content="noindex"><title>Intenta de nuevo</title>'
    '<p>La tienda no pudo leer esta página. Intenta de nuevo en un momento.</p>',
  ),
  headers: {
    ..._pageHeaders(noindex: true),
    'retry-after': '5',
    if (allowOrigin != null) ...{
      'access-control-allow-origin': allowOrigin,
      'vary': 'origin',
    },
  },
);

/// «Come back later» to a program ([MachineTurns]): the lane for programs
/// is full (429) or the database is resting (503). `retry-after` is what a
/// crawler reads; search engines slow down on either and keep the page.
Response _slowDown(SlowDown wait) => Response(
  wait.status,
  body: utf8.encode(
    '<!DOCTYPE html><html lang="es-CL"><meta charset="utf-8">'
    '<meta name="robots" content="noindex"><title>Vuelve en un momento</title>'
    '<p>La tienda está atendiendo otras visitas. Vuelve a pedir esta página '
    'en ${wait.retryAfter.inSeconds} segundos.</p>',
  ),
  headers: {
    ..._pageHeaders(noindex: true),
    'retry-after': '${wait.retryAfter.inSeconds}',
  },
);

Response _plainNotFound() => Response.notFound(
  utf8.encode(
    '<!DOCTYPE html><html lang="es-CL"><meta charset="utf-8">'
    '<meta name="robots" content="noindex"><title>No encontrado</title>'
    '<p>No encontramos esta página. <a href="/productos">Ver productos</a></p>',
  ),
  headers: _pageHeaders(noindex: true),
);

Future<Response> _localAsset(String root, String relative) async {
  if (relative.contains('..')) return Response.notFound(null);
  // A package's asset (`packages/font_awesome_flutter/lib/fonts/x.ttf`) is in
  // that package's folder, which the repository's package config names.
  var path = '$root/$relative';
  final package = RegExp(r'^packages/([^/]+)/(.+)$').firstMatch(relative);
  if (package != null) {
    final packageRoot = await _packageRoot(root, package.group(1)!);
    if (packageRoot == null) return Response.notFound(null);
    path = '$packageRoot/${package.group(2)}';
  }
  final file = File(path);
  if (!await file.exists()) return Response.notFound(null);
  final type = switch (relative.split('.').last) {
    'ttf' => 'font/ttf',
    'woff2' => 'font/woff2',
    'otf' => 'font/otf',
    'webp' => 'image/webp',
    'png' => 'image/png',
    'svg' => 'image/svg+xml',
    _ => 'application/octet-stream',
  };
  return Response.ok(
    file.openRead(),
    headers: {
      'content-type': type,
      'cache-control': 'public, max-age=31536000, immutable',
      // As Firebase Hosting serves them (`firebase.json`, R-49): a font is
      // asked with CORS, and the editor's draft on the web is a frame of
      // another origin.
      if (type.startsWith('font/')) 'access-control-allow-origin': '*',
    },
  );
}

Future<String?> _packageRoot(String repository, String name) async {
  final config = File('$repository/.dart_tool/package_config.json');
  if (!await config.exists()) return null;
  final packages =
      (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
  for (final entry in packages.cast<Map>()) {
    if (entry['name'] != name) continue;
    final uri = Uri.parse(entry['rootUri'] as String);
    return uri.isAbsolute
        ? uri.toFilePath()
        : Uri.file('$repository/.dart_tool/').resolveUri(uri).toFilePath();
  }
  return null;
}

/// An order id as the store issues them (a UUID); anything else is a page
/// that is not there.
final _orderIdPattern = RegExp(r'^[0-9A-Za-z-]{1,64}$');
