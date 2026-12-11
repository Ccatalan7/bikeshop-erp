import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/modules/website/theme/website_section_palette.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_letters.dart';

import '../models/website_drawn_letters.dart';
import '../models/website_canvas_manipulation.dart';
import '../models/website_canvas_responsive_document.dart';
import '../models/website_catalog_canvas.dart';
import '../models/website_product_canvas.dart';
import '../models/website_responsive_authoring.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/website_html_draft_client.dart';
import '../services/website_html_draft_picks.dart';
import '../services/website_media_service.dart';
import '../services/website_part_editing.dart';
import '../services/website_service.dart';
import '../services/website_site_measure_binding.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../public_store/widgets/page_composition.dart'
    show websiteReorderSeamMove;
import '../../../public_store/widgets/website_insertion_host.dart';
import '../models/website_editor_drag_payload.dart';
import '../models/website_block_catalog.dart';
import '../models/website_block_geometry.dart';
import '../models/website_block_surface_style.dart';
import '../models/website_page_composition.dart';
import '../models/website_action.dart';
import '../models/website_block_definition.dart';
import '../models/website_block_type.dart';
import '../theme/website_resolved_theme.dart';
import 'block_action_bar.dart';
import 'website_inline_action_editor.dart';
import 'website_link_value_editor.dart';
import 'website_media_picker.dart';
import 'website_block_content_presenters.dart';
import 'website_inline_field_binding.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_undo.dart';
import '../../../shared/services/window_zoom_service.dart';
import '../../../shared/navigation/open_over_app_watch.dart';
import '../../../dev/agent_web_views.dart';
import 'website_editor_chrome_geometry.dart';

/// The «Vista HTML» of the editor (phase 5c of the move to HTML): the page
/// on screen (the home, a page, the catalog, a category, a product page) as
/// the store's HTML server draws it from the unsaved draft, redrawn a moment
/// after each change of the panel or of the route. A click on a block, the
/// header, the footer or a catalog or product page section selects it in
/// the panel, as on the Flutter canvas; links and forms do nothing.
///
/// It sits over the Flutter canvas, which stays mounted underneath, so the
/// panel, the history and the selection keep their one owner
/// ([WebsiteEditModeProvider]).
class WebsiteHtmlDraftView extends StatefulWidget {
  const WebsiteHtmlDraftView({super.key, this.client});

  /// Whether this device has a web view to draw a page with.
  static bool get available => InAppWebViewPlatform.instance != null;

  @visibleForTesting
  final WebsiteHtmlDraftClient? client;

  @override
  State<WebsiteHtmlDraftView> createState() => _WebsiteHtmlDraftViewState();
}

class _WebsiteHtmlDraftViewState extends State<WebsiteHtmlDraftView> {
  static const _unsupportedKey = ValueKey('editor-html-view-unsupported');

  late final WebsiteHtmlDraftClient _client =
      widget.client ?? WebsiteHtmlDraftClient();
  WebsiteEditModeProvider? _provider;

  /// Tells when the page on screen changes; [GoRouter.state] names it.
  GoRouter? _router;
  InAppWebViewController? _web;
  Timer? _debounce;

  /// The view's frame on the ERP on the web, and whether it takes the
  /// pointer now ([websiteHtmlDraftFramePointer]).
  String? _frameId;
  bool? _frameTakes;
  Timer? _frameBack;

  /// How long the frame waits for the pointer once nothing is open over it.
  /// A touch on a sheet's row or outside it is followed by the browser's own
  /// `click` at the same spot, after Flutter has already closed the sheet:
  /// handed back at once, the frame took that click (iPhone Safari,
  /// 2026-10-08: choosing «Móvil» over the hero's text started writing it).
  /// The wait outlasts the sheet's exit and that click; a touch inside it
  /// lands on the view's own opaque [Listener] and does nothing.
  static const _frameBackDelay = Duration(milliseconds: 400);

  /// The draft on screen and the one wanted.
  final _queue = WebsiteHtmlDraftQueue();
  String? _selected;
  bool _loading = false;

  /// The page is taking its time: only then a line says so, so a change
  /// that lands at once does not blink.
  bool _slow = false;
  Timer? _slowTimer;
  static const _slowAfter = Duration(milliseconds: 1500);
  String? _message;
  String? _html;

  /// The page [_html] draws, and the one the web view shows: a redraw of
  /// the same page keeps the operator's place, another page opens at its
  /// top (it inherited the last page's place, Android 2026-10-08).
  String? _htmlPath;
  String? _shownPath;

  /// The route on screen has a page the server draws.
  bool _supported = true;

  /// How long a change waits for the others of the same act before it is
  /// asked for. After it, they are asked for one by one, each once the one
  /// before is on screen ([_ask]): a slider in hand is seen as it goes.
  static const _settle = Duration(milliseconds: 30);

  /// The draft to ask for next, and how many are on their way.
  ({String body, String path})? _next;
  int _asked = 0;

  /// On the ERP on the web, the page's clicks arrive as messages, signed
  /// with this view's [_nonce].
  StreamSubscription<WebsiteHtmlDraftMessage>? _webPicks;
  final String _nonce = [
    for (var i = 0; i < 16; i++)
      Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// The store's HTML server ([websiteHtmlDraftServer]).
  final Uri? _server = websiteHtmlDraftServer();

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _webPicks = websiteHtmlDraftPicks(_nonce).listen(_received);
      OpenOverAppWatch.instance.open.addListener(_syncFramePointer);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<WebsiteEditModeProvider>();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_changed);
      _router = router?..routerDelegate.addListener(_changed);
    }
    if (!identical(provider, _provider)) {
      _leave();
      _provider = provider
        ..addListener(_changed)
        ..drawnLetters = _drawnLetters;
      _changed(immediately: true);
    }
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _syncFramePointer();
  }

  /// On the ERP on the web the frame takes the pointer only while nothing of
  /// Flutter's is open over it. The view lives in the store's shell, a route
  /// of the workspace's navigator: a sheet, dialog or menu opened there makes
  /// this route not current ([ModalRoute.isCurrentOf] calls this again when
  /// that changes). One opened on the ERP's outer navigator, over the whole
  /// workspace («Ir a página»), leaves it current: [OpenOverAppWatch] says
  /// so (R-50).
  void _syncFramePointer() {
    if (!kIsWeb || !mounted) return;
    _frameBack?.cancel();
    final takes = _routeCurrent() && !OpenOverAppWatch.instance.open.value;
    if (takes && _frameTakes == false) {
      _frameBack = Timer(_frameBackDelay, () {
        if (mounted &&
            _routeCurrent() &&
            !OpenOverAppWatch.instance.open.value) {
          _frameTakesPointer(true);
        }
      });
    } else {
      _frameTakesPointer(takes);
    }
  }

  /// Whether the view's route is the current one of its navigator, as last
  /// told: read (and depended on) while dependencies change, kept for the
  /// outer watch's calls.
  bool _routeIsCurrent = true;
  bool _routeCurrent() => _routeIsCurrent;

  void _frameTakesPointer(bool takes) {
    final id = _frameId;
    if (id == null || takes == _frameTakes) return;
    _frameTakes = takes;
    websiteHtmlDraftFramePointer(id, takes: takes);
  }

  @override
  void dispose() {
    final agentView = _agentView;
    if (agentView != null) unregisterAgentWebView('editor-html', agentView);
    _pageCursor.dispose();
    _stopWriting();
    _stopSizing();
    _stopShifting();
    _keys.dispose();
    _webPicks?.cancel();
    if (kIsWeb) {
      OpenOverAppWatch.instance.open.removeListener(_syncFramePointer);
    }
    _debounce?.cancel();
    _slowTimer?.cancel();
    _frameBack?.cancel();
    _leave();
    _router?.routerDelegate.removeListener(_changed);
    if (widget.client == null) _client.close();
    super.dispose();
  }

  /// The document it shows is not its own any more.
  void _leave() {
    final provider = _provider;
    if (provider == null) return;
    provider.removeListener(_changed);
    if (provider.drawnLetters == _drawnLetters) provider.drawnLetters = null;
  }

  void _changed({bool immediately = false}) {
    final provider = _provider;
    if (provider == null || !mounted) return;
    final document = provider.document;
    final preview = provider.isPreviewMode;
    final unsaved = provider.hasUnsavedChanges;
    if (_unsaved && !unsaved) _saves++;
    _unsaved = unsaved;
    if (preview != _previewing) {
      _previewing = preview;
      // The editor leaves the page at once; the store's own is on its way.
      if (preview) unawaited(_tell('vbDraftLeaving', const [true]));
    }
    final edited = _path(document.pageId, document.pageSlug);
    if (!preview || edited != _walkedFrom) _walkedTo = null;
    _walkedFrom = edited;
    final path = _walkedTo ?? edited;
    final supported = path != null;
    if (supported != _supported) setState(() => _supported = supported);
    final layer = _layerOf(provider, provider.selectedBlockId);
    final layerKey = layer == null ? null : '${layer.slide}/${layer.id}';
    if (provider.selectedBlockId != _selected) {
      _selected = provider.selectedBlockId;
      _looking = null;
      _markedLayer = layerKey;
      _bring = true;
      _markSelection();
    } else if (layerKey != _markedLayer) {
      // A layer picked in the panel (or in the page) is marked where it is.
      _markedLayer = layerKey;
      _markSelection();
    } else if (!preview &&
        _selected != null &&
        _onPage != null &&
        !_held &&
        jsonEncode(_selectionInfo()) != _told) {
      // A number of it changed (a slider of the panel): the page shows it
      // at once, before it is drawn with it.
      _markSelection();
    }
    _showSlides();
    // The operator is writing in the page or dragging a block's height: a
    // redraw would take it from under them, so the view draws what is
    // wanted once they are done; unless the page or the block is gone.
    if (_writing case final writing?
        when writing.path != path || !_holds(provider, writing.blockId)) {
      _stopWriting();
    }
    if (_sizing case final sizing?
        when sizing.path != path || provider.getBlock(sizing.blockId) == null) {
      _stopSizing();
    }
    if (_shifting case final shifting?
        when shifting.path != path ||
            provider.canvasManipulationSession != shifting.session) {
      _stopShifting();
    }
    if (_wording case final wording?
        when wording.path != path || provider.selectedBlockId != wording.id) {
      _wording = null;
    }
    if (path == null || _held) return;
    final body = websiteHtmlDraftBody(
      path: path,
      pageId: document.pageId,
      pageSlug: document.pageSlug,
      blocks: document.blocks,
      settings: _draftSettings(provider),
      footerNavigation: provider.hasFooterChanges
          ? websiteHtmlDraftNavigationRows(
              provider.draftedFooterNavigation(
                context.read<WebsiteService>().footerNavigation,
              ),
            )
          : null,
      preview: preview,
      saved: _saves,
    );
    switch (_queue.want(body)) {
      case WebsiteHtmlDraftNeed.waiting:
        return;
      case WebsiteHtmlDraftNeed.onScreen:
        // What was scheduled or on its way is not wanted any more.
        _next = null;
        _debounce?.cancel();
        _debounce = null;
        if (_loading) setState(() => _loading = false);
      case WebsiteHtmlDraftNeed.ask:
        _next = (body: body, path: path);
        if (immediately) {
          _ask();
        } else if (_asked == 0) {
          _debounce ??= Timer(_settle, _ask);
        }
    }
  }

  /// Whether the part [id] of the page is still there to be changed.
  static bool _holds(WebsiteEditModeProvider provider, String id) =>
      provider.getBlock(id) != null ||
      WebsitePartEditing.of(provider, id) != null;

  /// Asks for the draft wanted now.
  void _ask() {
    _debounce?.cancel();
    _debounce = null;
    final next = _next;
    if (next == null || !mounted) return;
    _next = null;
    if (_held) {
      // It is asked for again once what is in hand is let go.
      _queue.failed();
      return;
    }
    _asked++;
    unawaited(
      _draw(next.body, next.path).whenComplete(() {
        _asked--;
        if (_asked == 0) _ask();
      }),
    );
  }

  /// Whether the operator has something of the page in hand (a text being
  /// written, a handle or a layer being dragged): it is not drawn under
  /// them.
  bool get _held =>
      _writing != null ||
      _sizing != null ||
      _shifting != null ||
      _wording != null;

  /// Whether the view shows «Ver como cliente»: the store's own page, with
  /// nothing of the editor on it.
  bool _previewing = false;

  /// How many times what is saved changed under the draft: the server keeps
  /// what it read of it until the next.
  int _saves = 0;
  bool _unsaved = false;

  /// The page the operator walked to in «Ver como cliente», drawn in place
  /// of the edited one's ([_walkedFrom]); `null` on that page.
  String? _walkedTo;
  String? _walkedFrom;

  /// A link followed in «Ver como cliente»: a page of the store is drawn
  /// here, with what is unsaved and without counting a visit; its cart, its
  /// payment and the customer's account are the store's own, which open in
  /// this same view; anywhere else, in the browser.
  void _visit(String href) {
    final provider = _provider;
    final origin = _server;
    final to = Uri.tryParse(href.trim());
    if (provider == null ||
        !provider.isPreviewMode ||
        origin == null ||
        to == null) {
      return;
    }
    final store = Uri.tryParse(
      context.read<WebsiteService>().getSetting('store_url', ''),
    );
    final hosts = {origin.host, if (store != null) store.host}..remove('');
    final own = const {'http', 'https'}.contains(to.scheme) &&
        hosts.any(
          (host) => to.host == host || to.host == 'www.$host',
        );
    if (!own) {
      unawaited(launchUrl(to, mode: LaunchMode.externalApplication));
      return;
    }
    final path = websiteHtmlDraftPath(
      Uri(
        path: to.path.isEmpty ? '/' : to.path,
        query: to.query.isEmpty ? null : to.query,
      ),
    );
    if (path != null) {
      _walkedTo = path;
      _changed(immediately: true);
      return;
    }
    final page = origin.replace(
      path: to.path,
      query: to.query.isEmpty ? null : to.query,
    );
    if (kIsWeb) {
      unawaited(launchUrl(page, mode: LaunchMode.externalApplication));
    } else {
      unawaited(_web?.loadUrl(urlRequest: URLRequest(url: WebUri.uri(page))));
    }
  }

  /// The public path on screen; without a router (a test), the open
  /// document's own.
  ///
  /// Measured 2026-10-07: a category entered from the catalog is pushed over
  /// it, and only [GoRouter.state] names it; the delegate's configuration and
  /// the route information still said `/tienda/productos`.
  String? _path(String? pageId, String? pageSlug) {
    final router = _router;
    if (router != null) {
      return websiteHtmlDraftPath(router.state.uri);
    }
    if (pageId == null) return '/';
    final slug = (pageSlug ?? '').trim().toLowerCase();
    return slug.isEmpty ? null : '/pagina/$slug';
  }

  /// Every unsaved setting the site's pages read: the site's (the product
  /// page template among them), the header's, the theme's and the footer's,
  /// and the catalog presentations as the registry will hold them once the
  /// draft is saved.
  Map<String, String> _draftSettings(WebsiteEditModeProvider provider) {
    final presentations = provider.pendingCatalogPresentations;
    var registry = presentations.isEmpty
        ? null
        : context.read<WebsiteService>().catalogPresentationRegistry;
    for (final presentation in presentations.values) {
      registry = registry!.put(registry.prepareForSave(presentation));
    }
    return {
      ...provider.pendingSiteSettings,
      ...provider.pendingHeaderSettings,
      ...provider.pendingThemeSettings,
      ...provider.pendingFooterSettings,
      if (registry != null)
        websiteCatalogPresentationsSettingKey: registry.encode(),
    };
  }

  Future<void> _draw(String body, String path) async {
    final ticket = _queue.send();
    final origin = _server;
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (origin == null) {
      _queue.failed();
      setState(() {
        _message = 'Esta versión del ERP no tiene una dirección segura del '
            'servidor de la tienda para dibujar la vista HTML.';
      });
      return;
    }
    if (token == null) {
      _queue.failed();
      setState(() => _message = const WebsiteHtmlDraftAnswer.state(
            WebsiteHtmlDraftState.expired,
          ).message);
      return;
    }
    _loading = true;
    _slowTimer?.cancel();
    _slowTimer = Timer(_slowAfter, () {
      if (mounted && _loading) setState(() => _slow = true);
    });
    final preview = _previewing;
    final answer = await _client.draw(
      storeOrigin: origin,
      accessToken: token,
      body: body,
    );
    if (!mounted) return;
    final html = answer.html;
    if (!_queue.wanted(ticket)) {
      // The draft changed meanwhile. This is the same page a moment ago, on
      // the way to the one that is asked for next; or it is of no use.
      if (html == null ||
          _held ||
          _next?.path != path ||
          _previewing != preview) {
        return;
      }
      _queue.passed(body);
      _html = html;
      _htmlPath = path;
      return _show(html, origin, path);
    }
    // The operator took something of the page meanwhile: it is not changed
    // under them; what is wanted is asked for once they let it go.
    if (_held) {
      _queue.failed();
      setState(() => _loading = false);
      return;
    }
    if (html == null) {
      _queue.failed();
      setState(() {
        _loading = false;
        _slow = false;
        _message = answer.message;
      });
      return;
    }
    _queue.shown(body);
    setState(() {
      _loading = false;
      _slow = false;
      _message = null;
      _html = html;
      _htmlPath = path;
    });
    await _show(html, origin, path);
  }

  Future<void> _show(String html, Uri origin, String? path) async {
    final web = _web;
    if (web == null) return; // Shown by `onWebViewCreated`.
    final turn = ++_showing;
    // The operator keeps their place on the page across redraws; another
    // page opens at its top. A frame of another origin, on the web, cannot
    // be read: there the page tells its place as it scrolls (R-51). While a
    // page is still loading its place is the one it was opened at.
    final scroll = path != _shownPath
        ? 0
        : kIsWeb
            ? _webScroll
            : _pageLoading
                ? _restoreScroll
                : await _pageScroll(web);
    // A newer redraw asked meanwhile, or the view was built again: this one
    // would load over it.
    if (turn != _showing || !identical(web, _web) || !mounted) return;
    // The same page, changed: only what is different goes to the screen, as
    // other editors do; loaded whole, it went blank and came back.
    final before = _onPage;
    if (!kIsWeb &&
        before != null &&
        path == _shownPath &&
        !_pageLoading &&
        before.preview == _previewing) {
      if (await _patch(web, before.html, html)) {
        if (turn != _showing || !mounted) return;
        _onPage = (html: html, preview: _previewing);
        await _markSelection();
        return;
      }
      if (turn != _showing || !identical(web, _web) || !mounted) return;
    }
    _onPage = (html: html, preview: _previewing);
    _restoreScroll = scroll;
    _shownPath = path;
    _pageLoading = true;
    // The new page opens there, on the slides picked in the panel, before
    // it is first painted: a redraw neither jumps from the top nor shows a
    // carousel's first slide for an instant.
    var opened = websiteHtmlDraftOpenedAt(
      html,
      scrollY: _restoreScroll,
      slides: _slidesWanted(),
    );
    // The load it is: an `onLoadStop` of a page this one replaced is
    // not this page's.
    final head = kIsWeb ? -1 : opened.indexOf('<head>');
    if (head >= 0) {
      opened = opened.replaceRange(
        head + 6,
        head + 6,
        '<script>window.vbDraftTurn=$turn;</script>',
      );
    }
    await web.loadData(
      // In a frame (the ERP on the web) the base URL does not reach the
      // page: its fonts, logo and photos are found through `<base>`, which
      // the server leaves out because a public page's anchors need it out.
      data: kIsWeb ? _withBase(opened, origin, _nonce) : opened,
      mimeType: 'text/html',
      encoding: 'utf-8',
      // Relative photos, fonts and icons come from the store itself; in
      // «Ver como cliente» the page is also where it is in the store, as
      // its filters and its links read it.
      baseUrl: WebUri(
        (_previewing && path != null
                ? origin.resolve(path)
                : origin.replace(path: '/'))
            .toString(),
      ),
    );
  }

  /// The server's drawing the web view shows, and whether it is the
  /// customer's view.
  ({String html, bool preview})? _onPage;

  /// Takes the page on screen from the server's drawing [before] to its
  /// drawing [after] by changing only what is different (`vbDraftPatch`);
  /// `false` when it has to be loaded whole.
  Future<bool> _patch(
    InAppWebViewController web,
    String before,
    String after,
  ) async {
    Future<bool?> run(String source) async {
      final done = await web.evaluateJavascript(source: source);
      return done == null ? null : done == true || done == 1;
    }

    try {
      // A page that was changed already keeps its drawing: it is told only
      // what is different in this one.
      final change = websiteHtmlDraftChange(before, after);
      final told = await run(
        'window.vbDraftPatchAt ? window.vbDraftPatchAt(${change.start}, '
        '${change.tail}, ${jsonEncode(change.middle)}, ${before.length}) '
        ': null;',
      );
      if (told != null) return told;
      return await run(
            '!!(window.vbDraftPatch && window.vbDraftPatch('
            '${jsonEncode(before)}, ${jsonEncode(after)}));',
          ) ??
          false;
    } on Object {
      return false;
    }
  }

  int _restoreScroll = 0;

  /// The page's place on the ERP on the web, as it last told it
  /// (`vbDraftScroll`): the editor cannot read a frame of another origin.
  int _webScroll = 0;

  /// Which [_show] is the latest, and whether its page is still loading.
  int _showing = 0;
  bool _pageLoading = false;

  /// The page's place in CSS pixels, the unit it is opened at. The web
  /// view's own `getScrollY` is in device pixels on Android: each redraw
  /// opened 2.6 times lower there and then jumped back (2026-10-08).
  Future<int> _pageScroll(InAppWebViewController web) async {
    try {
      final value = await web.evaluateJavascript(source: 'window.scrollY');
      return value is num ? value.round() : 0;
    } on Object {
      return 0;
    }
  }

  /// Whether [web] is the view on screen.
  ///
  /// The plugin gives its events a wrapper of its own, never the object
  /// `onWebViewCreated` gave (measured on macOS, 2026-12-10; the web and
  /// Android packages do the same): the two are one view when they wrap the
  /// same platform controller. Comparing the wrappers, the editor never
  /// heard a page finish loading: every redraw opened at the page's top and
  /// the picked block lost its mark, its bar and its handles.
  bool _isShown(InAppWebViewController web) {
    final shown = _web;
    return shown != null && identical(web.platform, shown.platform);
  }

  Future<void> _loaded(InAppWebViewController web) async {
    if (!mounted || !_isShown(web)) return;
    if (!kIsWeb) {
      Object? turn;
      try {
        turn = await web.evaluateJavascript(source: 'window.vbDraftTurn');
      } on Object {
        turn = null;
      }
      // A page without its turn (no `<head>`) is taken as the current one.
      if (!mounted || (turn is num && turn.toInt() != _showing)) return;
    }
    _pageLoading = false;
    if (_restoreScroll > 0) {
      try {
        await web.evaluateJavascript(
          source: 'window.scrollTo(0, $_restoreScroll);',
        );
      } on Object {
        // The page is between loads.
      }
    }
    await _markSelection();
    _shownSlides = null;
    _showSlides(instant: true);
  }

  /// The slide picked in the panel for each carousel of the open page, as
  /// last told to the page.
  String? _shownSlides;

  /// Turns the page's carousels to the slides picked in the panel, as the
  /// canvas shows them (`carouselSlideSelection`); at once when the page
  /// has just been drawn.
  void _showSlides({bool instant = false}) {
    final slides = _slidesWanted();
    if (slides == null) return;
    final encoded = jsonEncode(slides);
    if (encoded == _shownSlides) return;
    _shownSlides = encoded;
    unawaited(_tell('vbDraftSlides', [slides, instant]));
  }

  /// The slide picked in the panel for each carousel of the open page.
  Map<String, int>? _slidesWanted() {
    final provider = _provider;
    // A visitor's carousels start at their first slide and turn by
    // themselves.
    if (provider == null || provider.isPreviewMode) return null;
    return {
      for (final block in provider.blocks)
        if ((block['block_type'] ?? block['type']) == 'carousel' &&
            block['id'] is String)
          block['id'] as String: provider.carouselSlideSelection(
            block['id'] as String,
            _slideCount(block),
          ),
    };
  }

  /// How many slides a carousel block has, counted as the canvas counts
  /// them.
  static int _slideCount(Map<String, dynamic>? block) {
    final data = block?['block_data'];
    final slides = data is Map ? data['slides'] : null;
    return slides is List ? slides.whereType<Map>().length : 0;
  }

  /// A selection the page has not shown yet: the page brings it into sight
  /// once it has it (a block picked in the panel, or one just added, which
  /// only the next drawing has). A click in the page is in sight already;
  /// a redraw keeps the operator's place.
  bool _bring = false;

  /// What the page was last told of the selection.
  String? _told;

  Future<void> _markSelection() async {
    final web = _web;
    if (web == null || !mounted) return;
    final info = _selectionInfo();
    final told = jsonEncode(info);
    _told = told;
    if (kIsWeb) {
      // The page answers what it found as a message (`WebsiteHtmlDraftShown`).
      websiteHtmlDraftTell(
        _nonce,
        'vbDraftPicked',
        [_selected, info, _bring],
      );
      return;
    }
    try {
      final found = await web.evaluateJavascript(
        source: 'window.vbDraftPicked && '
            'window.vbDraftPicked(${jsonEncode(_selected)}, $told, $_bring);',
      );
      if (found == true) _bring = false;
    } on Object {
      // The page is between loads; the next load marks it.
    }
  }

  /// The pointer at [position] of a page of [size], or gone (null): told to
  /// the page as fractions of its window, whatever the zoom. One call at a
  /// time; a move while one is on its way waits for it, and only the last
  /// position is sent.
  void _hover(Offset? position, Size size) {
    _hoverAt = position == null || size.isEmpty
        ? null
        : Offset(position.dx / size.width, position.dy / size.height);
    _hoverQueued = true;
    if (_hoverSending) return;
    unawaited(_sendHover());
  }

  Offset? _hoverAt;
  bool _hoverQueued = false;
  bool _hoverSending = false;

  Future<void> _sendHover() async {
    _hoverSending = true;
    while (_hoverQueued && mounted) {
      _hoverQueued = false;
      final at = _hoverAt;
      try {
        final asked = await _web?.evaluateJavascript(
          source: 'window.vbDraftHover && window.vbDraftHover('
              '${at?.dx.toStringAsFixed(4) ?? '-1'}, '
              '${at?.dy.toStringAsFixed(4) ?? '-1'});',
        );
        // The page answers the pointer it wants there (a handle's, a
        // button's, a text's): the native view cannot show it itself.
        _pageCursor.value = at == null
            ? MouseCursor.defer
            : websiteHtmlDraftCursor(asked is String ? asked : '');
      } on Object {
        // The page is between loads; the next move tells the new one.
      }
    }
    _hoverSending = false;
  }

  /// The pointer shown over the page on the desktop app, as the page asks
  /// for it under the editor's pointer ([websiteHtmlDraftCursor]).
  final ValueNotifier<MouseCursor> _pageCursor =
      ValueNotifier<MouseCursor>(MouseCursor.defer);

  // ------------------------------------------- dragged from «Agregar»
  //
  // A section or a layer dragged over the page lands where it is let go
  // (owner, 2026-12-10: «sólo haz lo mismo que hace Wix»). The canvas under
  // this view has its own targets, and the view is opaque to the pointer:
  // since it became the editor's page, what was dragged landed nowhere.

  bool _takesDrop(DragTargetDetails<WebsiteEditorDragPayload> details) {
    final provider = _provider;
    // A frame of the ERP on the web cannot be asked where it is.
    if (kIsWeb || provider == null || !provider.hasBlockCanvas) return false;
    return switch (details.data) {
      NewWebsiteBlockDragPayload() => true,
      // A point of a composition is the desktop's: on the phone's it would
      // place the layer where the phone shows it and the desktop does not.
      CanvasElementDragPayload() =>
        provider.devicePreviewMode == DevicePreviewMode.desktop,
      ExistingWebsiteBlockDragPayload() => false,
    };
  }

  DragTargetDetails<WebsiteEditorDragPayload>? _dragged;
  bool _aimQueued = false;
  bool _aiming = false;

  /// The page shows where it would land, one question at a time; `null`,
  /// it left.
  void _aimDrop(DragTargetDetails<WebsiteEditorDragPayload>? details) {
    _dragged = details;
    _aimQueued = true;
    if (!_aiming) unawaited(_sendAim());
  }

  Future<void> _sendAim() async {
    _aiming = true;
    while (_aimQueued && mounted) {
      _aimQueued = false;
      await _askLanding(_dragged);
    }
    _aiming = false;
  }

  Future<WebsiteHtmlDraftLanding?> _askLanding(
    DragTargetDetails<WebsiteEditorDragPayload>? details,
  ) async {
    final box = _pageKey.currentContext?.findRenderObject();
    var at = const Offset(-1, -1);
    if (details != null && box is RenderBox && box.hasSize) {
      final local = box.globalToLocal(details.offset);
      at = Offset(local.dx / box.size.width, local.dy / box.size.height);
    }
    try {
      return WebsiteHtmlDraftLanding.parse(
        await _web?.evaluateJavascript(
          source: 'window.vbDraftDrop ? window.vbDraftDrop('
              '${at.dx.toStringAsFixed(4)}, ${at.dy.toStringAsFixed(4)}, '
              '${details?.data is CanvasElementDragPayload}) : "";',
        ),
      );
    } on Object {
      // The page is between loads.
      return null;
    }
  }

  Future<void> _drop(
    DragTargetDetails<WebsiteEditorDragPayload> details,
  ) async {
    _dragged = null;
    _aimQueued = false;
    final landing = await _askLanding(details);
    await _askLanding(null);
    final provider = _provider;
    if (!mounted || provider == null || !provider.hasBlockCanvas) return;
    switch ((details.data, landing)) {
      case (NewWebsiteBlockDragPayload(:final blockType), _):
        final ids = [
          for (final block in provider.blocks) (block['id'] ?? '').toString(),
        ];
        provider.addBlock(
          blockType,
          atIndex:
              landing is WebsiteHtmlDraftSeam ? landing.indexIn(ids) : null,
        );
      case (
          CanvasElementDragPayload(:final elementType),
          final WebsiteHtmlDraftPoint point
        ):
        provider.addCanvasElementToCanvasBlock(
          point.id,
          elementType,
          slideIndex: point.slide,
          center: Offset(point.x, point.y),
        );
      default:
    }
  }

  /// The canvas layer marked in the page: `slide/id`, or none.
  String? _markedLayer;

  /// The canvas layer picked for block [id]: the shown slide's (or -1 for a
  /// canvas block's own canvas) and its id; `null` without one.
  ({int slide, String id})? _layerOf(
    WebsiteEditModeProvider provider,
    String? id,
  ) {
    final block = id == null ? null : provider.getBlock(id);
    if (id == null || block == null) return null;
    switch ((block['block_type'] ?? block['type'] ?? '').toString()) {
      case 'carousel':
        final count = _slideCount(block);
        if (count <= 0) return null;
        final slide = provider.carouselSlideSelection(id, count);
        final layer = provider.canvasElementSelection(id, slideIndex: slide);
        return layer == null ? null : (slide: slide, id: layer);
      case 'canvas':
        final layer = provider.canvasElementSelection(id);
        return layer == null ? null : (slide: -1, id: layer);
    }
    return null;
  }

  /// The keyboard of the picked canvas layer while the page is in front.
  /// On macOS a press in the native view never gives it the keys (measured
  /// 2026-10-07: after a click `document.hasFocus()` stays false and no key
  /// reaches the page until a text of it is being written), so the editor
  /// holds them after a press in the page and does what the canvas does
  /// with them ([_key]). In a frame (the ERP on the web) the page has them
  /// and does the same itself.
  final FocusNode _keys = FocusNode(debugLabel: 'Vista HTML');

  void _holdKeys() {
    // On the web the editor taking the keys would take them from the page.
    if (!kIsWeb && !_keys.hasFocus) _keys.requestFocus();
  }

  /// A key on the picked canvas layer, as on the canvas: the arrows nudge
  /// it one unit (ten with Shift), done by the page as its own arrows
  /// (`vbDraftKey`); Escape lets a drag in progress go (the layer's, or a
  /// block's height, padding or space); Delete removes the layer and ⌘D
  /// (Ctrl+D) duplicates it.
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    // Nothing of the editor answers in «Ver como cliente».
    if (_previewing) return KeyEventResult.ignored;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        _sizing != null) {
      unawaited(_tell('vbDraftKey', ['Escape', false]));
      return KeyEventResult.handled;
    }
    // A text picked or being written: its keys are its own, never its
    // block's.
    if (_writing != null || _wording != null || _looking != null) {
      if (event is! KeyDownEvent ||
          event.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      unawaited(_tell('vbDraftKey', ['Escape', false]));
      return KeyEventResult.handled;
    }
    final provider = _provider;
    final target = provider?.selectedCanvasLayerTarget;
    final picked = provider?.selectedBlockId;
    if (target == null && event is KeyDownEvent && picked != null) {
      final action = _blockKey(event.logicalKey);
      if (action == null) return KeyEventResult.ignored;
      if (action == 'delete') {
        removeWebsiteBlock(context, provider: provider!, blockId: picked);
      } else if (action == 'copy') {
        final block = provider?.getBlock(picked);
        copyWebsiteBlockForPaste(
          context,
          blockId: picked,
          blockType: (block?['block_type'] ?? block?['type'] ?? '').toString(),
        );
      } else {
        _acted(picked, action);
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent ||
        provider == null ||
        target == null ||
        target.document.blockId != provider.selectedBlockId) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    // Escape lets a drag go, or the layer.
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) return KeyEventResult.ignored;
      unawaited(_tell('vbDraftKey', ['Escape', false]));
      return KeyEventResult.handled;
    }
    final arrow = switch (key) {
      LogicalKeyboardKey.arrowLeft => 'ArrowLeft',
      LogicalKeyboardKey.arrowRight => 'ArrowRight',
      LogicalKeyboardKey.arrowUp => 'ArrowUp',
      LogicalKeyboardKey.arrowDown => 'ArrowDown',
      _ => null,
    };
    final command = keyboard.isMetaPressed || keyboard.isControlPressed;
    if (arrow != null) {
      if (command || keyboard.isAltPressed) return KeyEventResult.ignored;
      unawaited(_tell('vbDraftKey', [arrow, keyboard.isShiftPressed]));
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent || _shifting != null) {
      return KeyEventResult.ignored;
    }
    final kind = switch (key) {
      LogicalKeyboardKey.delete ||
      LogicalKeyboardKey.backspace when !command =>
        WebsiteHtmlDraftLayerCommandKind.remove,
      LogicalKeyboardKey.keyD when command =>
        WebsiteHtmlDraftLayerCommandKind.duplicate,
      _ => null,
    };
    if (kind == null) return KeyEventResult.ignored;
    _layerCommand(
      target.document.blockId,
      target.document.slideIndex,
      target.layerId,
      kind,
    );
    return KeyEventResult.handled;
  }

  /// The picked block's action a key names where the editor has the keys
  /// (the desktop app), as the page names it where it has them: Supr,
  /// ⌘D, ⌘C, ⌘V, ⌥↑/⌥↓, ↑/↓, Esc, ⌘Z and ⇧⌘Z (Ctrl elsewhere).
  String? _blockKey(LogicalKeyboardKey key) {
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isMetaPressed || keyboard.isControlPressed;
    final alt = keyboard.isAltPressed;
    final shift = keyboard.isShiftPressed;
    if (command && !alt && key == LogicalKeyboardKey.keyZ) {
      return shift ? 'redo' : 'undo';
    }
    if (command && !alt && !shift) {
      return switch (key) {
        LogicalKeyboardKey.keyD => 'duplicate',
        LogicalKeyboardKey.keyC => 'copy',
        LogicalKeyboardKey.keyV => 'paste',
        _ => null,
      };
    }
    if (alt && !command && !shift) {
      return switch (key) {
        LogicalKeyboardKey.arrowUp => 'up',
        LogicalKeyboardKey.arrowDown => 'down',
        _ => null,
      };
    }
    if (command || alt || shift) return null;
    return switch (key) {
      LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace => 'delete',
      LogicalKeyboardKey.arrowUp => 'previous',
      LogicalKeyboardKey.arrowDown => 'next',
      LogicalKeyboardKey.escape => 'unpick',
      _ => null,
    };
  }

  void _layerCommand(
    String id,
    int? slide,
    String layer,
    WebsiteHtmlDraftLayerCommandKind command,
  ) {
    final provider = _provider;
    if (provider == null || _shifting != null) return;
    if (command == WebsiteHtmlDraftLayerCommandKind.photo) {
      unawaited(_layerPhoto(id, slide, layer));
      return;
    }
    websiteHtmlDraftLayerCommand(
      provider,
      WebsiteHtmlDraftLayerCommand(id, slide, layer, command),
    );
  }

  /// Another photo for the picked canvas layer, chosen in the editor's
  /// picker, as the panel's «Imagen» writes it.
  Future<void> _layerPhoto(String id, int? slide, String layerId) async {
    final provider = _provider;
    if (_buttonOpen || provider == null) return;
    final target = provider.selectedCanvasLayerTarget;
    if (target == null ||
        target.document.blockId != id ||
        target.document.slideIndex != slide ||
        target.layerId != layerId) {
      return;
    }
    final layer = _draftLayer(provider, id, slide, layerId);
    if (layer == null || layer.kind != 'image') return;
    final guard = WebsiteAsyncFieldBinding.pageBlock(
      provider: provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: id,
        scopeKey: jsonEncode(<String, Object?>{
          'surface': 'html',
          'kind': 'layer-media',
          'slide': slide,
          'layer': layerId,
          'viewport': layer.viewport.name,
        }),
      ),
    );
    final arm = guard.capture();
    final remoteArm = guard.capture();
    if (arm == null || remoteArm == null) return;
    final current = (layer.data['imageUrl'] ?? '').toString().trim();
    final scope = provider.writeScope;
    _buttonOpen = true;
    try {
      final chosen = (await showWebsiteMediaPicker(
        context: context,
        currentUrl: current.isEmpty ? null : current,
        remoteWriteAuthority: websiteRemoteAuthorityResolver(
          openingBinding: guard,
          remoteArm: remoteArm,
          liveBinding: () => mounted ? guard : null,
          isMounted: () => mounted,
          operation: 'subir una imagen del sitio web',
        ),
      ))
          ?.publicUrl;
      final written = guard.commit(
        arm,
        () => chosen == null || chosen == current
            ? WebsiteInlineMutationResult.unchanged
            : provider.setCanvasLayerProperties(
                id,
                layerId,
                // Its own photo, also for one that showed a product's.
                {'imageUrl': chosen, 'imageSource': 'manual'},
                slideIndex: slide,
                scope: scope,
                viewport: layer.viewport,
              )
                ? WebsiteInlineMutationResult.committed
                : WebsiteInlineMutationResult.rejected,
      );
      if (mounted && written.changed) _changed();
    } finally {
      _buttonOpen = false;
    }
  }

  /// A click on a canvas layer of the picked block in the page: the layer
  /// picked in the panel, as a click on it on the Flutter canvas
  /// (`selectCanvasElement`); a layer the slide or the canvas does not have
  /// is not one.
  void _pickLayer(WebsiteHtmlDraftLayer press) {
    final provider = _provider;
    final block = provider?.getBlock(press.id);
    if (provider == null ||
        block == null ||
        provider.selectedBlockId != press.id) {
      return;
    }
    final place = websiteHtmlDraftLayerPlace(block, press);
    if (place == null) return;
    provider.selectCanvasElement(
      press.id,
      press.layer,
      slideIndex: place.slide,
      slideCount: place.slide == null ? null : place.count,
    );
  }

  /// The picked layer let go in the page: its block stays picked.
  void _leaveLayer(String id, int? slide) {
    final provider = _provider;
    final target = provider?.selectedCanvasLayerTarget;
    if (provider == null ||
        target == null ||
        provider.selectedBlockId != id ||
        target.document.blockId != id ||
        target.document.slideIndex != slide) {
      return;
    }
    final count = _slideCount(provider.getBlock(id));
    provider.selectCanvasElement(
      id,
      null,
      slideIndex: slide,
      slideCount: slide == null ? null : count,
    );
  }

  /// The words of the picked layer being written in the page: the page is
  /// not drawn under them.
  ({String id, String path})? _wording;

  /// What the page's toolbar changes of the picked canvas layer, each one
  /// step of the history ([websiteHtmlDraftLayerSet]); the page puts it
  /// back if it is refused (`vbDraftLayerSet`).
  void _layerSet(WebsiteHtmlDraftLayerSet set) {
    final provider = _provider;
    if (provider == null) return;
    switch (set.step) {
      case WebsiteHtmlDraftLayerSetStep.begin:
        final path =
            _path(provider.document.pageId, provider.document.pageSlug);
        _wording = path == null ? null : (id: set.id, path: path);
      case WebsiteHtmlDraftLayerSetStep.cancel:
        _wording = null;
        _changed();
      case WebsiteHtmlDraftLayerSetStep.commit:
        _wording = null;
        final written = websiteHtmlDraftLayerSet(provider, set);
        unawaited(_tell('vbDraftLayerSet', [written]));
        _changed();
    }
  }

  /// What the page may offer (2026-12-10): the theme's styles, colors and
  /// links in the text's toolbar; a button written where it is.
  static const _pageCan = {
    'styles': true,
    'buttons': true,
    // A button is worked as a text is: picked, with its box's handles.
    'looks': true,
    'photos': true,
    // A text's box, any color of its own, and a canvas layer's words.
    'box': true,
    'colors': true,
    'layers': true,
    // A text at the left of a block that centers it, and one of a bold
    // design let go of it.
    'letters': true,
  };

  /// A size of the picked part as its handle on the page needs it.
  static Map<String, Object?> _measureInfo(
    WebsiteBlockFieldSchema size,
    Object? value, {
    required String? only,
    double? design,
  }) =>
      {
        'label': size.label,
        'var': size.measure!.variable,
        'unit': size.measure!.unit,
        'shown': size.measure!.shownUnit,
        'value': value,
        'def': design ?? size.defaultValue,
        'min': size.min,
        'max': size.max,
        'step': size.step,
        'only': only,
      };

  /// What the page needs to draw the picked part's marks: for a block of
  /// the open page, its bar (`BlockActionBar`: which moves apply, whether it
  /// is shown) in the ERP's selection colours; the sizes of the header and
  /// of the footer; the texts of a page that is not made of blocks.
  Map<String, Object?>? _selectionInfo() {
    final provider = _provider;
    final id = _selected;
    if (provider == null || id == null) return null;
    // The header and the footer: their sizes, as a block's.
    if (WebsiteSitePart.of(id) case final part?) {
      return {
        'measure': {
          for (final size in websiteSitePartFields(part))
            size.key: _measureInfo(
              size,
              WebsiteSiteMeasureBinding.read(provider, part, size),
              only: null,
            ),
        },
        'can': _pageCan,
      };
    }
    if (provider.getBlock(id) == null) {
      // A section of a page of the catalog or of the product page: its
      // texts and its sizes, as a block's.
      final part = WebsitePartEditing.of(provider, id);
      return part == null
          ? null
          : {
              'can': _pageCan,
              'names': {
                for (final MapEntry(:key, :value) in part.names.entries)
                  key.name: value,
              },
              if (part.letters.isNotEmpty) 'letters': part.letters,
              if (part.measures case final sizes when sizes.isNotEmpty)
                'measure': {
                  for (final size in sizes)
                    size.key: _measureInfo(
                      size,
                      part.sizeOf(size),
                      only: null,
                      design: part.designOf(size),
                    ),
                },
            };
    }
    final blocks = provider.blocks;
    final index = blocks.indexWhere((block) => block['id'] == id);
    if (index < 0) return null;
    final host = WebsiteEditorHostTheme.maybeOf(context);
    final theme = host?.theme ?? Theme.of(context);
    final roles = host?.roles ?? VinabikeThemeRoles.maybeOf(context);
    String css(Color color) => 'rgb(${(color.r * 255).round()} '
        '${(color.g * 255).round()} ${(color.b * 255).round()} '
        '/ ${color.a.toStringAsFixed(3)})';
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: id,
      blockType: (blocks[index]['block_type'] ?? blocks[index]['type'] ?? '')
          .toString(),
    );
    final behavior = fields.heightBehavior;
    final height = fields.heightState;
    final scale = fields.scaleState;
    final top = fields.paddingState(WebsiteBlockSurfaceFields.paddingTop);
    final bottom = fields.paddingState(WebsiteBlockSurfaceFields.paddingBottom);
    final left = fields.paddingState(WebsiteBlockSurfaceFields.paddingLeft);
    final right = fields.paddingState(WebsiteBlockSurfaceFields.paddingRight);
    // The last block of the page has no space after it.
    final gap = index == blocks.length - 1
        ? null
        : fields.gapState(sectionSpacing: _sectionSpacing(provider));
    final viewport = provider.renderedBlockViewportFor(id);
    // Where a handle's drag writes: every size, or only this one
    // («Escribe en»); the page says it next to the value.
    String? only(WebsiteWriteScope? scope) =>
        scope != WebsiteWriteScope.viewport
            ? null
            : switch (viewport) {
                WebsiteViewport.mobile => 'Sólo teléfono',
                WebsiteViewport.tablet => 'Sólo tablet',
                _ => null,
              };
    return {
      // The height handle, for a block whose height is authored: its own
      // height there (`null`: its content's, «Auto»).
      if (behavior != WebsitePageBlockHeightBehavior.intrinsic)
        'height': {
          'min': fields.heightRange.min,
          'max': fields.heightRange.max,
          'exact': behavior == WebsitePageBlockHeightBehavior.exact,
          'value': height?.value,
          // A slide or a canvas is composed at a height: its magnet.
          'design': height?.value != null &&
              const {'carousel', 'canvas'}.contains(fields.blockType),
          'only': only(height?.scope),
        },
      // The size of its content, for a block that has one (logos, tiles,
      // photos, the map): its edge enlarges what it shows.
      if (scale != null)
        'scale': {
          'min': fields.scaleRange.min,
          'max': fields.scaleRange.max,
          'value': scale.value,
          'only': only(scale.scope),
        },
      // Its padding, as the panel's «Márgenes» hold it: its top and its
      // bottom have handles.
      if (top != null && bottom != null)
        'padding': {
          'top': top.value,
          'bottom': bottom.value,
          'left': left?.value,
          'right': right?.value,
          'topDefault': top.fallback,
          'bottomDefault': bottom.fallback,
          'leftDefault': left?.fallback,
          'rightDefault': right?.fallback,
          'max': WebsiteBlockSurfaceFields.paddingTop.max,
          'only': only(top.scope),
        },
      // The space after it, as the canvas's spacer holds it.
      if (gap != null)
        'gap': {
          'value': gap.value,
          'default': gap.fallback,
          'max': WebsitePageComposition.maximumSpacing,
          'only': only(gap.scope),
        },
      // The Text's sides (stage 5, 2026-12-10): its «Ancho máximo» there
      // and every size's (`null`: none), as the panel holds it.
      if (fields.widthState case final width?)
        'width': {
          'value': width.value,
          'base': width.base,
          'default': switch (width.field.defaultValue) {
            final num value => value.toDouble(),
            _ => null,
          },
          'min': width.field.min,
          'max': width.field.max,
          'only': only(width.scope),
        },
      // The sizes of its design a person changes (2026-12-10): what each
      // holds there and how the page draws and drags it.
      if (fields.measures case final sizes when sizes.isNotEmpty)
        'measure': {
          for (final size in sizes)
            if (fields.measureState(size.key) case final state?)
              size.key: _measureInfo(
                size,
                state.value,
                only: only(state.scope),
              ),
        },
      // The letters of its texts, as the panel's «Letra» holds them.
      if (fields.letters case final letters when letters.isNotEmpty)
        'letters': letters,
      // The canvas layer picked in the panel, marked in the page.
      if (_layerOf(provider, id) case final layer?)
        'layer': {
          'slide': layer.slide,
          'id': layer.id,
          ...websiteHtmlDraftLayerInfo(
            provider,
            id,
            layer.slide < 0 ? null : layer.slide,
            layer.id,
          ),
        },
      // «Fondo» and «Posición» (stage 4, 2026-12-10): what the panel's own
      // fields of this block hold, and what each offers.
      ...websiteHtmlDraftMenus(
        provider,
        fields,
        slide: fields.blockType == 'carousel'
            ? provider.carouselSlideSelection(id, _slideCount(blocks[index]))
            : null,
        only: only,
      ),
      'bar': {
        'first': index == 0,
        'last': index == blocks.length - 1,
        'visible': blocks[index]['is_visible'] != false,
        'copy': true,
        // A section copied to paste after this one (its context menu's
        // «Pegar», ⌘V).
        'paste': provider.hasSectionClipboard,
      },
      'fill': css(
        roles?.selectionContainer ?? theme.colorScheme.primaryContainer,
      ),
      'onFill': css(
        roles?.onSelectionContainer ?? theme.colorScheme.onPrimaryContainer,
      ),
      'danger': css(roles?.danger.accent ?? theme.colorScheme.error),
      // «Agregar aquí» as the canvas paints it (`WebsiteInsertBlockAffordance`).
      'accent': css(roles?.info.accent ?? theme.colorScheme.primary),
      'onAccent': css(roles?.info.onAccent ?? theme.colorScheme.onPrimary),
      // The editor's own controls over the page (the text's toolbar and
      // menus, the button's card), light or dark as the editor is.
      'surface': css(theme.colorScheme.surfaceContainerLowest),
      'onSurface': css(theme.colorScheme.onSurface),
      'line': css(theme.colorScheme.outlineVariant),
      'can': _pageCan,
      // What the panel calls each field, for the tag under the pointer.
      'names': fields.fieldNames,
    };
  }

  void _received(WebsiteHtmlDraftMessage message) {
    // On its way to «Ver como cliente» the page edited is still on screen:
    // what is pressed there is not a change.
    if (_previewing &&
        message is! WebsiteHtmlDraftReady &&
        message is! WebsiteHtmlDraftVisit &&
        message is! WebsiteHtmlDraftScroll) {
      return;
    }
    switch (message) {
      case WebsiteHtmlDraftReady():
        // The page on the web is drawn and can be told things now.
        _shownSlides = null;
        unawaited(_markSelection());
        _showSlides(instant: true);
      case WebsiteHtmlDraftShown(:final found):
        if (found) _bring = false;
      case WebsiteHtmlDraftPick(:final id):
        _holdKeys();
        _picked(id);
      case WebsiteHtmlDraftAction(:final id, :final action):
        _acted(id, action);
      case final WebsiteHtmlDraftEdit edit:
        _edit(edit);
      case final WebsiteHtmlDraftHeight height:
        _height(height);
      case final WebsiteHtmlDraftScale scale:
        _scale(scale);
      case final WebsiteHtmlDraftPadding padding:
        _padding(padding);
      case final WebsiteHtmlDraftGap gap:
        _gap(gap);
      case final WebsiteHtmlDraftWidth width:
        _width(width);
      case final WebsiteHtmlDraftMeasure measure:
        _measure(measure);
      case WebsiteHtmlDraftVisit(:final href):
        _visit(href);
      case WebsiteHtmlDraftScroll(:final y):
        _webScroll = y;
      case WebsiteHtmlDraftMove(:final id, :final anchor, :final side):
        _move(id, anchor, side);
      case final WebsiteHtmlDraftButton press:
        unawaited(_button(press));
      case final WebsiteHtmlDraftLayer press:
        _holdKeys();
        _pickLayer(press);
      case WebsiteHtmlDraftLayerLeave(:final id, :final slide):
        _leaveLayer(id, slide);
      case final WebsiteHtmlDraftLayerSet set:
        _layerSet(set);
      case final WebsiteHtmlDraftLayerCommand press:
        _layerCommand(press.id, press.slide, press.layer, press.command);
      case final WebsiteHtmlDraftImage press:
        unawaited(_photo(press));
      case final WebsiteHtmlDraftItem press:
        final provider = _provider;
        if (provider == null) return;
        final written = websiteHtmlDraftItem(provider, press);
        if (written.changed) _changed();
        unawaited(_tell('vbDraftListed', [press.token, written.accepted]));
      case final WebsiteHtmlDraftValue press:
        final provider = _provider;
        if (provider == null) return;
        final written = websiteHtmlDraftValue(provider, press);
        if (written.changed) _changed();
        unawaited(_tell('vbDraftValued', [press.token, written.accepted]));
      case final WebsiteHtmlDraftLayerDrag drag:
        if (drag.step == WebsiteHtmlDraftLayerDragStep.begin) _holdKeys();
        _layerDrag(drag);
      case WebsiteHtmlDraftSlide(:final id, :final index):
        final provider = _provider;
        final count = _slideCount(provider?.getBlock(id));
        // Only the picked carousel turns with its arrows in the page.
        if (provider != null && count > 0 && provider.selectedBlockId == id) {
          provider.selectCarouselSlide(id, index, count);
        }
    }
  }

  /// A web view handler for the page's [name] message.
  JavaScriptHandlerCallback _handler(String name) => (arguments) {
        final message = WebsiteHtmlDraftMessage.fromHandler(name, arguments);
        if (message != null) _received(message);
      };

  /// A press on the picked block's bar in the page, its context menu or a
  /// key (stage 4, 2026-12-10): what only writes is [websiteHtmlDraftAct]'s;
  /// copying tells where to paste, deleting offers to take it back and
  /// adding opens the catalog of sections, as the canvas's bar.
  void _acted(String id, String action) {
    final provider = _provider;
    if (provider == null || websiteHtmlDraftAct(provider, id, action)) return;
    final block = provider.getBlock(id);
    // The bar is the picked block's: a press for any other is not one.
    if (block == null || provider.selectedBlockId != id) return;
    switch (action) {
      case 'copy':
        copyWebsiteBlockForPaste(
          context,
          blockId: id,
          blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
        );
      case 'delete':
        removeWebsiteBlock(context, provider: provider, blockId: id);
      case 'insert-before' || 'insert-after':
        unawaited(_insert(provider, id, action));
    }
  }

  /// One button card at a time.
  bool _buttonOpen = false;

  /// The page as the editor draws it: where a button the page names is.
  final GlobalKey _pageKey = GlobalKey(debugLabel: 'editor-html-view-page');

  /// The button written where the page draws it, while it is: the page's
  /// token, its block and the write leased when it began.
  ({String token, String blockId, WebsiteButtonWrite write})? _buttoning;

  /// The editor's picker is open for the page (a button's destination, a
  /// text's link): one at a time.
  bool _choosingLink = false;

  /// The section's buttons (`.sec-btn`), drawn at their own size: medium
  /// unless chosen. The rest take the theme's.
  static const _sectionButtons = {
    WebsiteButtonFields.cta,
    WebsiteButtonFields.ctaSecondary,
    WebsiteButtonFields.plan,
  };

  /// A button of the picked block, written where the page draws it
  /// (2026-12-10): its words on the button and its destination, look and
  /// size in the page's card beside it, through the canvas's action slot
  /// ([WebsiteInlineFieldBinding.beginButton]) — leased when it begins,
  /// written once as one step of the history, refused if the draft changed
  /// meanwhile. A store drawn before it asks for the editor's card instead.
  Future<void> _button(WebsiteHtmlDraftButton press) async {
    final token = press.token;
    switch (press.step) {
      case null:
        await _buttonCard(press);
      case WebsiteHtmlDraftButtonStep.begin:
        _looking = null;
        _beginButton(press, token!);
      case WebsiteHtmlDraftButtonStep.look:
        // Only picked: it is read and lent to nobody.
        _beginButton(press, token!);
        _looking = _buttoning == null ? null : press.id;
        _buttoning = null;
      case WebsiteHtmlDraftButtonStep.set:
        final write = _buttonWrite(press);
        final action = press.action;
        final written = write != null && action != null && write.commit(action);
        unawaited(_tell('vbDraftButtoned', [token, written]));
        _changed();
      case WebsiteHtmlDraftButtonStep.pick:
        final buttoning = _buttoning;
        final picked =
            _looking == press.id && _provider?.selectedBlockId == press.id;
        if (!picked && (buttoning == null || buttoning.token != token)) {
          unawaited(_tell('vbDraftButtonPicked', [token, null, null]));
          return;
        }
        final href = await _pickLink(press.href ?? '');
        if (!mounted) return;
        unawaited(_tell('vbDraftButtonPicked', [
          token,
          href,
          href == null ? null : WebsiteLinkValueEditor.summarize(href),
        ]));
      case WebsiteHtmlDraftButtonStep.commit:
        final buttoning = _buttoning;
        _buttoning = null;
        final action = press.action;
        final written = buttoning != null &&
            buttoning.token == token &&
            buttoning.blockId == press.id &&
            action != null &&
            buttoning.write.commit(action);
        unawaited(_tell('vbDraftButtoned', [token, written]));
        if (written) _changed();
      case WebsiteHtmlDraftButtonStep.cancel:
        _looking = null;
        if (_buttoning?.token == token) _buttoning = null;
        _changed();
      case WebsiteHtmlDraftButtonStep.unknown:
        return;
    }
  }

  /// The fields of the block whose button is pressed: the buttons are the
  /// picked block's, and a press for another is not one.
  WebsiteInlineFieldBinding? _buttonFields(WebsiteHtmlDraftButton press) {
    final provider = _provider;
    final block = provider?.getBlock(press.id);
    return provider == null ||
            block == null ||
            provider.selectedBlockId != press.id
        ? null
        : WebsiteInlineFieldBinding(
            provider: provider,
            blockId: press.id,
            blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
          );
  }

  /// The section of a page that is not made of blocks whose button is
  /// pressed, while it is the one picked.
  WebsitePartEditing? _buttonPart(WebsiteHtmlDraftButton press) {
    final provider = _provider;
    return provider == null ||
            provider.selectedBlockId != press.id ||
            press.fields != WebsiteButtonFields.button
        ? null
        : WebsitePartEditing.of(provider, press.id);
  }

  WebsiteButtonWrite? _buttonWrite(WebsiteHtmlDraftButton press) =>
      _buttonPart(press)?.beginButton() ??
      _buttonFields(press)?.beginButton(press.fields, press.index);

  void _beginButton(WebsiteHtmlDraftButton press, String token) {
    _buttoning = null;
    final write = _buttonWrite(press);
    if (write == null) {
      unawaited(_tell('vbDraftButtoning', [token, null]));
      return;
    }
    _buttoning = (token: token, blockId: press.id, write: write);
    final value = write.value;
    final themeSize = WebsiteResolvedTheme.of(context).buttonSize;
    unawaited(_tell('vbDraftButtoning', [
      token,
      {
        'label': value.label,
        'href': value.href,
        'variant': value.variant.storageValue,
        'size': value.size?.storageValue,
        // What it is drawn at without a size of its own.
        'effectiveSize': value.size?.storageValue ??
            (_sectionButtons.contains(press.fields)
                ? WebsiteActionSize.medium.storageValue
                : WebsiteActionSize.fromStorage(themeSize)?.storageValue ??
                    WebsiteActionSize.medium.storageValue),
        'destination': WebsiteLinkValueEditor.summarize(value.href),
        // Its own size, width and colors; what the design says is not said.
        'look': value.look?.toStorage(),
        'looks': [for (final look in press.fields.looks) look.storageValue],
        'sizes': press.fields.size.isNotEmpty,
        'path': switch (_buttonPart(press)) {
          final part? => [part.label, 'Botón'],
          null => _buttonFields(press)?.pathOf(
              press.fields.collection.isEmpty
                  ? null
                  : WebsiteInlineRepeaterTarget(
                      collectionKeys: press.fields.collection,
                      itemIndex: press.index,
                    ),
              press.fields.label,
              field: 'Botón',
            ),
        },
      },
    ]));
  }

  /// The editor's link picker for the page ([WebsiteLinkValueEditor
  /// .pickLink]: its pages, categories, products, an address), from
  /// [current]; `null` when the operator closed it without choosing.
  Future<String?> _pickLink(String current) async {
    if (_choosingLink) return null;
    _choosingLink = true;
    try {
      return await WebsiteLinkValueEditor.pickLink(
        context: context,
        initialValue: current,
      );
    } finally {
      _choosingLink = false;
    }
  }

  /// A press on one of the picked block's buttons in a page drawn before
  /// the button was written where it is: its label, destination and look
  /// in the button's card under it ([showWebsiteButtonCard], the canvas's
  /// action fields), written as the canvas's action slot writes them — one
  /// step of the history, guarded from when the card opens, so a draft
  /// that changed meanwhile refuses it.
  Future<void> _buttonCard(WebsiteHtmlDraftButton press) async {
    final provider = _provider;
    final block = provider?.getBlock(press.id);
    // The buttons are the picked block's: a press for another is not one.
    if (_buttonOpen ||
        provider == null ||
        block == null ||
        provider.selectedBlockId != press.id) {
      return;
    }
    final write = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: press.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    ).beginButton(press.fields, press.index);
    if (write == null) return;
    _buttonOpen = true;
    try {
      final edited = await showWebsiteButtonCard(
        context,
        action: write.value,
        anchor: _buttonRect(press.where),
        destinationHelp: write.destinationHelp,
      );
      if (!mounted || edited == null) return;
      if (write.commit(edited)) _changed();
    } finally {
      _buttonOpen = false;
    }
  }

  /// The canvas layer being dragged in the page, while it is: the canvas's
  /// own manipulation session, admitted when the drag began, with the
  /// document, epoch and write scope it was admitted against.
  ({
    String path,
    WebsiteCanvasManipulationSession session,
    Map<String, dynamic> document,
    int epoch,
    WebsiteWriteScope scope,
  })? _shifting;

  /// Lets the layer being dragged go, as it was.
  void _stopShifting() {
    final shifting = _shifting;
    _shifting = null;
    if (shifting != null) {
      _provider?.stopCanvasManipulation(expectedSession: shifting.session);
    }
  }

  /// The picked canvas layer dragged in the page to a new place (or, from
  /// its corner grip, a new size; from its handle, a new turn): the canvas's
  /// direct manipulation, started
  /// when the drag begins (`startCanvasManipulation`: the layer picked,
  /// shown, not locked, in the band the canvas is drawn in) and written once
  /// when it ends (`commitCanvasManipulation`, refused if the document or
  /// the write scope changed meanwhile). The page puts the layer back if
  /// either is refused (`vbDraftLayered(false)`).
  void _layerDrag(WebsiteHtmlDraftLayerDrag drag) {
    final provider = _provider;
    if (provider == null) return;
    switch (drag.step) {
      case WebsiteHtmlDraftLayerDragStep.begin:
        _stopShifting();
        final shifting = _beginShifting(provider, drag);
        _shifting = shifting;
        if (shifting == null) unawaited(_tell('vbDraftLayered', [false]));
      case WebsiteHtmlDraftLayerDragStep.commit:
        final shifting = _shifting;
        _shifting = null;
        final values = drag.values;
        final written = shifting != null &&
            values != null &&
            websiteHtmlDraftCommitFits(
              shifting.session,
              shifting.document,
              drag,
            ) &&
            provider.commitCanvasManipulation(
              shifting.session,
              shifting.document,
              shifting.epoch,
              values,
              scope: shifting.scope,
            );
        if (!written && shifting != null) {
          provider.stopCanvasManipulation(expectedSession: shifting.session);
        }
        unawaited(_tell('vbDraftLayered', [written]));
        _changed();
      case WebsiteHtmlDraftLayerDragStep.cancel:
        _stopShifting();
        _changed();
    }
  }

  ({
    String path,
    WebsiteCanvasManipulationSession session,
    Map<String, dynamic> document,
    int epoch,
    WebsiteWriteScope scope,
  })? _beginShifting(
    WebsiteEditModeProvider provider,
    WebsiteHtmlDraftLayerDrag drag,
  ) {
    final path = _path(provider.document.pageId, provider.document.pageSlug);
    final target = provider.selectedCanvasLayerTarget;
    // Only the layer picked in the panel, of the picked block.
    if (path == null ||
        provider.selectedBlockId != drag.id ||
        target == null ||
        target.layerId != drag.layer ||
        target.document.blockId != drag.id ||
        target.document.slideIndex != drag.slide) {
      return null;
    }
    final viewport = provider.renderedCanvasViewport(target.document);
    if (viewport == null ||
        !provider.startCanvasManipulation(
          websiteHtmlDraftManipulationMode(drag.mode),
          target: target,
          viewport: viewport,
        )) {
      return null;
    }
    final session = provider.canvasManipulationSession;
    final document = provider.canvasDocument(
      drag.id,
      slideIndex: drag.slide,
    );
    if (session == null || document == null) {
      if (session != null) {
        provider.stopCanvasManipulation(expectedSession: session);
      }
      return null;
    }
    return (
      path: path,
      session: session,
      document: document,
      epoch: provider.pageDocumentEpoch,
      scope: provider.writeScope,
    );
  }

  /// A click on one of the picked block's photos in the page: the image
  /// picker, as the canvas's media slot opens it, and the chosen photo
  /// written as one step of the history ([WebsiteInlineFieldBinding.beginImage]).
  /// The picker's upload and the write are guarded as the canvas guards
  /// them: an editor that changed meanwhile takes neither.
  /// A photo of the picked block worked where the page draws it: a click
  /// alone (a store drawn before the photo session) opens the picker at
  /// once; otherwise each step of its session, answered with its token.
  /// Every write is one step of the history, by the transaction the panel
  /// uses ([WebsiteInlineFieldBinding]).
  Future<void> _photo(WebsiteHtmlDraftImage press) async {
    switch (press.step) {
      case null:
        await _pickPhoto(press);
      case WebsiteHtmlDraftImageStep.begin:
        final photo = _photoBinding(press)?.photo(press.fields, press.index);
        unawaited(_tell('vbDraftImaging', [
          press.token,
          if (photo == null)
            null
          else
            {
              'url': photo.url,
              'alt': photo.alt,
              'framed': photo.framed,
              'path': [photo.label],
            },
        ]));
      case WebsiteHtmlDraftImageStep.pick:
        final url = await _pickPhoto(press);
        if (!mounted) return;
        unawaited(_tell('vbDraftImagePicked', [press.token, url]));
      case WebsiteHtmlDraftImageStep.focal:
        final focal = press.focal!;
        final written = _photoBinding(press)?.commitImageFocal(
              press.fields,
              press.index,
              focal.x,
              focal.y,
            ) ??
            WebsiteInlineMutationResult.rejected;
        if (written.changed) _changed();
        unawaited(_tell('vbDraftImaged', [press.token, written.accepted]));
      case WebsiteHtmlDraftImageStep.alt:
        final written = _photoBinding(press)?.commitImageAlt(
              press.fields,
              press.index,
              press.alt!,
            ) ??
            WebsiteInlineMutationResult.rejected;
        if (written.changed) _changed();
        unawaited(_tell('vbDraftImaged', [press.token, written.accepted]));
      case WebsiteHtmlDraftImageStep.file:
        final url = await _pickPhoto(press, file: press.file);
        if (!mounted) return;
        unawaited(_tell('vbDraftImagePicked', [press.token, url]));
      case WebsiteHtmlDraftImageStep.end:
      case WebsiteHtmlDraftImageStep.unknown:
        break;
    }
  }

  /// The picked block's fields, for a photo of it; `null` when the block
  /// is not there or not the one picked.
  WebsiteInlineFieldBinding? _photoBinding(WebsiteHtmlDraftImage press) {
    final provider = _provider;
    final block = provider?.getBlock(press.id);
    if (provider == null ||
        block == null ||
        provider.selectedBlockId != press.id) {
      return null;
    }
    return WebsiteInlineFieldBinding(
      provider: provider,
      blockId: press.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
  }

  /// Replaces the photo with one chosen in the editor's picker, or with
  /// [file] (dropped on it), uploaded and prepared as the picker's own
  /// upload does. The address written, or `null` when nothing was.
  Future<String?> _pickPhoto(
    WebsiteHtmlDraftImage press, {
    WebsiteHtmlDraftImageFile? file,
  }) async {
    final provider = _provider;
    if (_buttonOpen || provider == null) return null;
    final write = _photoBinding(press)?.beginImage(press.fields, press.index);
    if (write == null) return null;
    final guard = WebsiteAsyncFieldBinding.pageBlock(
      provider: provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: press.id,
        scopeKey: jsonEncode(<String, Object?>{
          'surface': 'html',
          'kind': 'media',
          'slot': press.fields.spec(press.index),
          'viewport': write.target.viewport.name,
        }),
      ),
    );
    final arm = guard.capture();
    final remoteArm = guard.capture();
    if (arm == null || remoteArm == null) return null;
    final authority = websiteRemoteAuthorityResolver(
      openingBinding: guard,
      remoteArm: remoteArm,
      liveBinding: () => mounted ? guard : null,
      isMounted: () => mounted,
      operation: 'subir una imagen del sitio web',
    );
    _buttonOpen = true;
    try {
      String? chosen;
      if (file == null) {
        chosen = (await showWebsiteMediaPicker(
          context: context,
          currentUrl: write.url.isEmpty ? null : write.url,
          remoteWriteAuthority: authority,
        ))
            ?.publicUrl;
      } else {
        final remote = authority?.call();
        if (authority != null && remote == null) return null;
        final asset = await WebsiteMediaService().uploadImage(
          bytes: file.bytes,
          fileName: file.name,
          tenantId: remote?.tenantId,
          writeGuard: remote?.claimForWrite(),
        );
        remote?.ensureCurrent();
        chosen = asset.publicUrl;
      }
      final written = guard.commit(
        arm,
        () => chosen == null
            ? WebsiteInlineMutationResult.unchanged
            : write.commit(chosen),
      );
      if (mounted && written.changed) _changed();
      return written.accepted ? chosen : null;
    } catch (_) {
      return null;
    } finally {
      _buttonOpen = false;
    }
  }

  /// A box the page gave as fractions of its window, in the root overlay's
  /// coordinates (the button card's), or `null`.
  Rect? _buttonRect(
    ({double left, double top, double width, double height})? where,
  ) {
    final page = _pageKey.currentContext?.findRenderObject();
    final overlay = Navigator.of(context, rootNavigator: true)
        .overlay
        ?.context
        .findRenderObject();
    if (where == null ||
        page is! RenderBox ||
        !page.hasSize ||
        overlay is! RenderBox) {
      return null;
    }
    final size = page.size;
    Offset at(double fx, double fy) => page.localToGlobal(
          Offset(fx * size.width, fy * size.height),
          ancestor: overlay,
        );
    return Rect.fromPoints(
      at(where.left, where.top),
      at(where.left + where.width, where.top + where.height),
    );
  }

  /// The picked block dropped on a seam in the page: the canvas's own move
  /// (`websiteReorderSeamMove`), re-checked against the page as it is now;
  /// the next drawing brings the block into sight where it landed.
  void _move(String id, String anchor, WebsiteHtmlDraftSide side) {
    final provider = _provider;
    if (provider == null ||
        provider.selectedBlockId != id ||
        provider.getBlock(anchor) == null) {
      return;
    }
    final document = provider.document;
    final moved = websiteReorderSeamMove(
      context,
      ExistingWebsiteBlockDragPayload(
        blockId: id,
        sessionRevision: document.sessionRevision,
        pageId: document.pageId,
        pageSlug: document.pageSlug,
      ),
      websiteBlockInsertionIntent(
        provider,
        anchor,
        side == WebsiteHtmlDraftSide.before
            ? WebsiteBlockInsertSide.before
            : WebsiteBlockInsertSide.after,
      ),
    );
    if (moved) _bring = true;
  }

  /// One catalog at a time, as the canvas's insertion host.
  bool _inserting = false;

  /// «Agregar aquí» on a seam of the picked block: the canvas's insertion
  /// (`commitWebsiteInsertion`), the catalog opened at that seam and the
  /// place re-checked against the page when it closes.
  Future<void> _insert(
    WebsiteEditModeProvider provider,
    String id,
    String action,
  ) async {
    if (_inserting || !provider.hasBlockCanvas) return;
    _inserting = true;
    try {
      await commitWebsiteInsertion(
        context: context,
        intent: websiteBlockInsertionIntent(
          provider,
          id,
          action == 'insert-before'
              ? WebsiteBlockInsertSide.before
              : WebsiteBlockInsertSide.after,
        ),
        onAddBlock: provider.addBlock,
      );
    } finally {
      _inserting = false;
    }
  }

  void _picked(String? id) {
    final provider = _provider;
    if (provider == null) return;
    if (id == null) {
      provider.selectBlock(null);
      return;
    }
    final catalog = WebsiteCatalogSectionTarget.parse(id);
    final selectable = provider.getBlock(id) != null ||
        WebsiteEditorChromeTarget.forSelection(id) != null ||
        (catalog != null && provider.isCatalogSectionAvailable(catalog)) ||
        (WebsiteProductSectionTarget.parse(id) != null &&
            provider.productCanvas != null);
    if (selectable) provider.selectBlock(id);
  }

  /// The text the operator is writing in the page, while they write it.
  _Writing? _writing;

  /// One of the page's texts written where it is drawn
  /// (`data-edit-text`), through the same transaction as the canvas's
  /// `InlineEditableTextV2`: the start leases the field (the block picked,
  /// in the band it is drawn in) and answers the page with the text as the
  /// draft holds it for that band (`vbDraftEditing`; `null` refuses); the
  /// end writes the text as one step of the history, or lets the lease go.
  /// The page puts its text back if the write is refused (`vbDraftEdited`).
  void _edit(WebsiteHtmlDraftEdit edit) {
    final provider = _provider;
    if (provider == null) return;
    switch (edit.step) {
      case WebsiteHtmlDraftEditStep.begin:
        _stopWriting();
        _looking = null;
        final writing = _beginWriting(provider, edit);
        _writing = writing;
        _tellText(edit, writing);
      case WebsiteHtmlDraftEditStep.look:
        // Only picked: it is read and lent to nobody.
        final writing = _beginWriting(provider, edit);
        writing?.write.cancel();
        _looking = writing == null ? null : edit.id;
        _tellText(edit, writing);
      case WebsiteHtmlDraftEditStep.set:
        final writing = _beginWriting(provider, edit);
        final changes = edit.formatting ?? const <String, Object?>{};
        final written = writing != null &&
            changes.isNotEmpty &&
            WebsiteInlineTextWrite.acceptsFormattingChanges(changes) &&
            writing.write.commit(
              writing.write.text,
              formatting: writing.write.formattingWith(changes),
            );
        if (!written) writing?.write.cancel();
        unawaited(_tell('vbDraftEdited', [written, edit.token]));
        _changed();
      case WebsiteHtmlDraftEditStep.commit:
        final writing = _writing;
        _writing = null;
        final matches = writing != null &&
            writing.blockId == edit.id &&
            writing.field == edit.field.spec &&
            writing.token == edit.token;
        final changes = edit.formatting ?? const <String, Object?>{};
        final written = matches &&
            WebsiteInlineTextWrite.acceptsFormattingChanges(changes) &&
            writing.write.commit(
              edit.text!,
              formatting: writing.write.formattingWith(changes),
            );
        // Whatever was not written lets its lease go (a no-op once used).
        if (!written) writing?.write.cancel();
        unawaited(_tell('vbDraftEdited', [written, edit.token]));
        _changed();
      case WebsiteHtmlDraftEditStep.cancel:
        _looking = null;
        if (_writing?.token == edit.token) _stopWriting();
        _changed();
      case WebsiteHtmlDraftEditStep.link:
        // The link of the text being written, chosen in the editor's
        // picker; the writing goes on meanwhile.
        unawaited(_textLink(edit));
    }
  }

  /// The text of [edit] as the draft holds it, for the page.
  void _tellText(WebsiteHtmlDraftEdit edit, _Writing? writing) {
    unawaited(_tell('vbDraftEditing', [
      writing?.write.text,
      writing == null ? null : edit.field.spec,
      edit.token,
      // The toolbar starts from the formatting the text has.
      writing?.write.formatting,
      // Where it is, as the panel names it.
      writing?.where,
      // Where its link goes, as the picker names it.
      switch (writing?.write.formatting?['linkUrl']) {
        final String href when href.trim().isNotEmpty =>
          WebsiteLinkValueEditor.summarize(href),
        _ => null,
      },
    ]));
  }

  /// The block one of whose texts is picked in the page without being
  /// written: the keys of the block are not for it.
  String? _looking;

  Future<void> _textLink(WebsiteHtmlDraftEdit edit) async {
    final writing = _writing;
    final picked = _looking == edit.id && _provider?.selectedBlockId == edit.id;
    if (!picked &&
        (writing == null ||
            writing.token != edit.token ||
            writing.blockId != edit.id)) {
      unawaited(_tell('vbDraftLinked', [edit.token, null]));
      return;
    }
    final current = edit.formatting?['linkUrl'];
    final href = await _pickLink(current is String ? current : '');
    if (!mounted) return;
    unawaited(_tell('vbDraftLinked', [
      edit.token,
      href,
      href == null || href.trim().isEmpty
          ? null
          : WebsiteLinkValueEditor.summarize(href),
    ]));
  }

  _Writing? _beginWriting(
    WebsiteEditModeProvider provider,
    WebsiteHtmlDraftEdit edit,
  ) {
    final block = provider.getBlock(edit.id);
    final path = _path(provider.document.pageId, provider.document.pageSlug);
    // Only a text of the picked block: the page asks for no other, and a
    // message for another one is not the operator's.
    if (path == null || provider.selectedBlockId != edit.id) return null;
    if (block == null) {
      // A text of a page that is not made of blocks.
      final part = WebsitePartEditing.of(provider, edit.id);
      final name = edit.field.spec;
      final write = part?.begin(name, drawn: edit.text);
      return write == null
          ? null
          : _Writing(
              blockId: edit.id,
              field: name,
              token: edit.token,
              path: path,
              write: write,
              where: [
                part!.label,
                if (part.names[WebsitePartText.of(name)] case final called?)
                  called,
              ],
            );
    }
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: edit.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    final field = edit.field;
    final write = fields.beginText(
      field.collectionKeys.isEmpty
          ? null
          : WebsiteInlineRepeaterTarget(
              collectionKeys: field.collectionKeys,
              itemIndex: field.index,
            ),
      field.keys,
    );
    if (write == null) return null;
    final item = field.collectionKeys.isEmpty
        ? null
        : WebsiteInlineRepeaterTarget(
            collectionKeys: field.collectionKeys,
            itemIndex: field.index,
          );
    return _Writing(
      blockId: edit.id,
      field: field.spec,
      token: edit.token,
      path: path,
      write: write,
      where: fields.pathOf(item, field.keys),
    );
  }

  /// The height handle being dragged in the page, while it is.
  ({
    String blockId,
    String path,
    WebsiteInlineManipulationLease lease
  })? _sizing;

  /// Lets the height being dragged go, as it was.
  void _stopSizing() {
    final sizing = _sizing;
    _sizing = null;
    if (sizing != null) _provider?.cancelInlineManipulation(sizing.lease);
  }

  /// The picked block's height handle in the page, through the canvas's own
  /// height transaction (`WebsiteInlineFieldBinding.beginHeight`): leased
  /// when the drag starts, written once when it ends, as one step of the
  /// history; a reset gives the content its own height back. The page puts
  /// the block back as it was if the write is refused (`vbDraftSized`).
  void _height(WebsiteHtmlDraftHeight message) {
    final provider = _provider;
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    final range = fields.heightRange;
    _drag(
      message.id,
      message.step,
      begin: fields.beginHeight,
      // The page snaps to 10 px and to its magnets (the window, the photo,
      // the content), which need not be a ten: a whole pixel is written.
      commit: (lease) => fields.commitHeight(
        lease,
        message.value!.roundToDouble().clamp(range.min, range.max).toDouble(),
        words: message.words,
      ),
      reset: () {
        final lease = fields.beginHeight();
        return lease != null && fields.commitHeight(lease, null);
      },
    );
  }

  /// The edge of a block whose content has a size of its own, dragged in
  /// the page (`WebsiteInlineFieldBinding.beginScale`): leased when the drag
  /// starts, written once when it ends, as one step of the history; a double
  /// click takes the value off (the design's size, or every size's). The
  /// page puts the block back as it was if the write is refused
  /// (`vbDraftSized`).
  void _scale(WebsiteHtmlDraftScale message) {
    final provider = _provider;
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    _drag(
      message.id,
      message.step,
      begin: fields.beginScale,
      commit: (lease) => fields.commitScale(lease, message.value),
      reset: () {
        final lease = fields.beginScale();
        return lease != null && fields.commitScale(lease, null);
      },
    );
  }

  /// A side of the picked block's padding dragged in the page, through the
  /// panel's own transaction (`WebsiteInlineFieldBinding.beginPadding`):
  /// leased when the drag starts, written once when it ends, as one step of
  /// the history; a double click takes it back one level
  /// (`resetPadding`). The page puts the block back as it was if the write
  /// is refused (`vbDraftSized`).
  void _padding(WebsiteHtmlDraftPadding message) {
    final provider = _provider;
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    final sides = switch (message.side) {
      WebsiteHtmlDraftPaddingSide.top => [WebsiteBlockSurfaceFields.paddingTop],
      WebsiteHtmlDraftPaddingSide.bottom => [
          WebsiteBlockSurfaceFields.paddingBottom,
        ],
      WebsiteHtmlDraftPaddingSide.both => [
          WebsiteBlockSurfaceFields.paddingTop,
          WebsiteBlockSurfaceFields.paddingBottom,
        ],
    };
    _drag(
      message.id,
      message.step,
      begin: () => fields.beginPadding(sides),
      commit: (lease) => fields.commitPadding(lease, {
        for (final side in sides) side: message.value!,
      }),
      reset: () => fields.resetPadding(sides),
    );
  }

  /// The space after the picked block dragged on its seam in the page, as
  /// the canvas's spacer writes it (`WebsiteInlineFieldBinding.beginGap`);
  /// a double click gives it the theme's space back.
  void _gap(WebsiteHtmlDraftGap message) {
    final provider = _provider;
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    _drag(
      message.id,
      message.step,
      begin: fields.beginGap,
      commit: (lease) => fields.commitGap(lease, message.value),
      reset: () {
        final lease = fields.beginGap();
        return lease != null && fields.commitGap(lease, null);
      },
    );
  }

  /// The picked Text's sides dragged in the page, both at once, through the
  /// panel's own field (`WebsiteInlineFieldBinding.beginWidth`): leased when
  /// the drag starts, written once when it ends, as one step of the
  /// history; a double click takes it back one level (`resetWidth`). The
  /// page puts the text back as it was if the write is refused
  /// (`vbDraftSized`).
  void _width(WebsiteHtmlDraftWidth message) {
    final provider = _provider;
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    _drag(
      message.id,
      message.step,
      begin: fields.beginWidth,
      commit: (lease) => fields.commitWidth(lease, message.value!),
      reset: fields.resetWidth,
    );
  }

  /// One of the sizes of the picked block's design dragged in the page,
  /// through the panel's own field (`WebsiteInlineFieldBinding
  /// .beginMeasure`): leased when the drag starts, written once when it
  /// ends, as one step of the history; a double click takes it back one
  /// level (`resetMeasure`). The page puts it back as it was if the write
  /// is refused (`vbDraftSized`).
  void _measure(WebsiteHtmlDraftMeasure message) {
    final provider = _provider;
    if (provider != null) {
      if (WebsiteSitePart.of(message.id) case final part?) {
        _partMeasure(
          provider,
          message,
          websiteSitePartFields(part),
          (field, value) =>
              WebsiteSiteMeasureBinding.write(provider, part, field, value),
        );
        return;
      }
      if (WebsitePartEditing.of(provider, message.id) case final part?) {
        _partMeasure(provider, message, part.measures, part.resize);
        return;
      }
    }
    final block = provider?.getBlock(message.id);
    if (provider == null || block == null) return;
    final fields = WebsiteInlineFieldBinding(
      provider: provider,
      blockId: message.id,
      blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
    );
    _drag(
      message.id,
      message.step,
      begin: () => fields.beginMeasure(message.field),
      commit: (lease) =>
          fields.commitMeasure(lease, message.field, message.value),
      reset: () => fields.resetMeasure(message.field),
    );
  }

  /// One of the [sizes] of what is not a block (the header, the footer, a
  /// section of a page of the catalog) dragged in the page: written once
  /// when the drag ends, as one step of the history; a double click takes it
  /// back to the design's.
  void _partMeasure(
    WebsiteEditModeProvider provider,
    WebsiteHtmlDraftMeasure message,
    List<WebsiteBlockFieldSchema> sizes,
    void Function(WebsiteBlockFieldSchema field, double? value) write,
  ) {
    switch (message.step) {
      case WebsiteHtmlDraftHeightStep.begin:
        return;
      case WebsiteHtmlDraftHeightStep.cancel:
        _changed();
      case WebsiteHtmlDraftHeightStep.commit:
      case WebsiteHtmlDraftHeightStep.reset:
        final field =
            sizes.where((field) => field.key == message.field).firstOrNull;
        final written = field != null && provider.selectedBlockId == message.id;
        if (written) {
          write(
            field,
            message.step == WebsiteHtmlDraftHeightStep.reset
                ? null
                : message.value,
          );
        }
        unawaited(_tell('vbDraftSized', [written]));
        _changed();
    }
  }

  /// One drag of a handle of block [id] in the page, in [step]: its lease
  /// taken when it starts ([begin]), written once when it ends ([commit]),
  /// let go, or a double click's [reset]. The page hears whether it was
  /// written (`vbDraftSized`) and puts the block back if not.
  void _drag(
    String id,
    WebsiteHtmlDraftHeightStep step, {
    required WebsiteInlineManipulationLease? Function() begin,
    required bool Function(WebsiteInlineManipulationLease lease) commit,
    required bool Function() reset,
  }) {
    final provider = _provider;
    if (provider == null) return;
    final sizing = _sizing;
    switch (step) {
      case WebsiteHtmlDraftHeightStep.begin:
        _stopSizing();
        final path = _path(
          provider.document.pageId,
          provider.document.pageSlug,
        );
        final lease = path == null ? null : begin();
        _sizing =
            lease == null ? null : (blockId: id, path: path!, lease: lease);
        if (lease == null) unawaited(_tell('vbDraftSized', [false]));
      case WebsiteHtmlDraftHeightStep.commit:
        _sizing = null;
        final written =
            sizing != null && sizing.blockId == id && commit(sizing.lease);
        if (sizing != null && sizing.blockId != id) {
          provider.cancelInlineManipulation(sizing.lease);
        }
        unawaited(_tell('vbDraftSized', [written]));
        _changed();
      case WebsiteHtmlDraftHeightStep.cancel:
        _sizing = null;
        if (sizing != null) provider.cancelInlineManipulation(sizing.lease);
        _changed();
      case WebsiteHtmlDraftHeightStep.reset:
        if (sizing != null) provider.cancelInlineManipulation(sizing.lease);
        _sizing = null;
        // A drag that ends in «Auto» waits for this answer, as a commit.
        final written = reset();
        unawaited(_tell('vbDraftSized', [written]));
        _changed();
    }
  }

  /// The theme's space between sections, the space after a block that sets
  /// none (as the panel's «Espacio después» reads it).
  double _sectionSpacing(WebsiteEditModeProvider provider) =>
      WebsitePageComposition.resolveSectionSpacing(
        provider.getEffectiveThemeSetting(
          'theme_section_spacing',
          WebsitePageComposition.defaultSectionSpacing.toString(),
        ),
      );

  /// Lets the text being written go, as it was.
  void _stopWriting() {
    final writing = _writing;
    _writing = null;
    writing?.write.cancel();
  }

  /// How the page draws the text [name] of block [id], which has the
  /// letters [own]; none while it is between loads, nor on the web, where
  /// it is a frame of another origin.
  Future<WebsiteDrawnLetters?> _drawnLetters(
    String id,
    String name,
    Map<String, Object?> own,
  ) async {
    final web = _web;
    if (web == null || kIsWeb || !mounted) return null;
    try {
      return WebsiteDrawnLetters.read(
        await web.evaluateJavascript(
          source:
              'JSON.stringify(window.vbDraftLetters ? window.vbDraftLetters('
              '${jsonEncode(id)}, ${jsonEncode(name)}, ${jsonEncode(own)}'
              ') : null);',
        ),
      );
    } on Object {
      return null;
    }
  }

  /// In debug, lets an agent ask the page and take its picture
  /// (`app_control.sh web-eval` and `web-shot`): the native view is out of
  /// reach of `read`, `shot` and the synthetic pointers.
  AgentWebView? _agentView;

  void _nameForAgent(InAppWebViewController controller) {
    if (!kDebugMode || kIsWeb) return;
    final view = AgentWebView(
      evaluate: (source) => controller.evaluateJavascript(source: source),
      snapshot: () => controller.takeScreenshot(),
    );
    _agentView = view;
    registerAgentWebView('editor-html', view);
  }

  /// Calls the page's [function] with [arguments], if the page has it.
  Future<void> _tell(String function, List<Object?> arguments) async {
    final web = _web;
    if (web == null || !mounted) return;
    // On the web the page is a frame of another origin: it is told by
    // message, once it said it is ready.
    if (kIsWeb) {
      websiteHtmlDraftTell(_nonce, function, arguments);
      return;
    }
    try {
      await web.evaluateJavascript(
        source: 'window.$function && window.$function('
            '${arguments.map(jsonEncode).join(', ')});',
      );
    } on Object {
      // The page is between loads: the new one starts without the edit.
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mode = context.select<WebsiteEditModeProvider, DevicePreviewMode>(
      (provider) => provider.devicePreviewMode,
    );
    // The cart, the payment, the orders and the customer's account have no
    // HTML view: the canvas under it shows them, as if it were off (the
    // view is on by default since 2026-10-07, so it never hides a page).
    if (!_supported) return const SizedBox.shrink(key: _unsupportedKey);
    final zoom = _windowZoom(context);
    // Opaque to the pointer: a click on the view never reaches the Flutter
    // canvas mounted underneath, which would select its own block there.
    return Focus(
      focusNode: _keys,
      onKeyEvent: _key,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: ColoredBox(
          key: const ValueKey('editor-html-view'),
          color: scheme.surfaceContainerHighest,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // A phone's 390 px are the page's own, not the window's: under
              // the ERP's zoom the page measured 312 and wrapped its words
              // as no phone does.
              final scale = _nativeScale(zoom);
              final width = mode == DevicePreviewMode.desktop
                  ? constraints.maxWidth
                  : WebsiteEditorChromeGeometry.frameWidthFor(
                        mode == DevicePreviewMode.tablet
                            ? WebsiteViewport.tablet
                            : WebsiteViewport.mobile,
                        availableWidth: constraints.maxWidth * scale,
                      ) /
                      scale;
              return Stack(
                children: [
                  Center(
                    child: Container(
                      width: width,
                      height: constraints.maxHeight,
                      // Framed like the canvas's tablet and phone previews.
                      decoration: mode == DevicePreviewMode.desktop
                          ? null
                          : BoxDecoration(
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 20,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                      // The native view gets no pointer moves on the desktop
                      // (measured on macOS, 2026-10-07): the page's hover
                      // mark follows the pointer as Flutter sees it. In a
                      // frame (the ERP on the web) the page sees it itself.
                      child: ValueListenableBuilder<MouseCursor>(
                        valueListenable: _pageCursor,
                        builder: (context, cursor, child) => MouseRegion(
                          key: _pageKey,
                          cursor: cursor,
                          onHover: kIsWeb
                              ? null
                              : (event) => _hover(
                                    event.localPosition,
                                    Size(width, constraints.maxHeight),
                                  ),
                          onExit:
                              kIsWeb ? null : (_) => _hover(null, Size.zero),
                          child: child,
                        ),
                        // Under the ERP's window zoom the page is laid out
                        // at the width it is drawn at, so a click lands where
                        // it is seen and the page takes the canvas's band.
                        child: DragTarget<WebsiteEditorDragPayload>(
                          onWillAcceptWithDetails: _takesDrop,
                          onMove: _aimDrop,
                          onLeave: (_) => _aimDrop(null),
                          onAcceptWithDetails: (details) =>
                              unawaited(_drop(details)),
                          builder: (context, _, __) => _ZoomedNativeView(
                            zoom: zoom,
                            child: InAppWebView(
                              initialSettings: InAppWebViewSettings(
                                javaScriptEnabled: true,
                                isInspectable: kDebugMode,
                                pageZoom: 1,
                                supportZoom: false,
                                transparentBackground: false,
                              ),
                              onWebViewCreated: (controller) {
                                _web = controller;
                                _nameForAgent(controller);
                                if (kIsWeb) {
                                  unawaited(controller.getIFrameId().then((id) {
                                    if (!mounted ||
                                        !identical(controller, _web)) {
                                      return;
                                    }
                                    _frameId = id;
                                    _frameTakes = null;
                                    _syncFramePointer();
                                  }));
                                }
                                // On the web the page speaks by message
                                // (`websiteHtmlDraftPicks`); a frame has no
                                // handlers.
                                for (final name in kIsWeb
                                    ? const <String>[]
                                    : websiteHtmlDraftHandlerNames) {
                                  controller.addJavaScriptHandler(
                                    handlerName: name,
                                    callback: _handler(name),
                                  );
                                }
                                final html = _html;
                                final origin = _server;
                                if (html != null && origin != null) {
                                  unawaited(_show(html, origin, _htmlPath));
                                }
                              },
                              onLoadStop: (controller, _) =>
                                  _loaded(controller),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_loading && _slow)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (_message case final message?)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Center(
                        child: Material(
                          color: scheme.inverseSurface,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Text(
                              message,
                              key: const ValueKey('editor-html-view-message'),
                              style: TextStyle(color: scheme.onInverseSurface),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Removes or duplicates the picked canvas layer (Delete, ⌘D in the
/// «Vista HTML»), as the canvas does (`removeCanvasLayer`,
/// `duplicateCanvasLayer`, each one step of the history), the pick
/// following: none after a removal, the copy after a duplicate. Only the
/// layer picked in the panel, of the picked block; `false` for anything
/// else or a command the document refuses.
bool websiteHtmlDraftLayerCommand(
  WebsiteEditModeProvider provider,
  WebsiteHtmlDraftLayerCommand press,
) {
  final target = provider.selectedCanvasLayerTarget;
  final block = provider.getBlock(press.id);
  if (block == null ||
      target == null ||
      provider.selectedBlockId != press.id ||
      target.document.blockId != press.id ||
      target.document.slideIndex != press.slide ||
      target.layerId != press.layer) {
    return false;
  }
  final place = websiteHtmlDraftLayerPlace(
    block,
    WebsiteHtmlDraftLayer(press.id, press.slide, press.layer),
  );
  if (place == null) return false;
  final count = place.slide == null ? null : place.count;
  switch (press.command) {
    case WebsiteHtmlDraftLayerCommandKind.remove:
      if (!provider.removeCanvasLayer(
        press.id,
        press.layer,
        slideIndex: press.slide,
      )) {
        return false;
      }
      provider.selectCanvasElement(
        press.id,
        null,
        slideIndex: press.slide,
        slideCount: count,
      );
    case WebsiteHtmlDraftLayerCommandKind.duplicate:
      final document = provider.canvasDocument(
        press.id,
        slideIndex: press.slide,
      );
      if (document == null) return false;
      final copy = WebsiteCanvasResponsiveDocument.nextLayerId(
        document,
        seed: 'el_${DateTime.now().microsecondsSinceEpoch}',
      );
      if (!provider.duplicateCanvasLayer(
        press.id,
        press.layer,
        copy,
        slideIndex: press.slide,
      )) {
        return false;
      }
      provider.selectCanvasElement(
        press.id,
        copy,
        slideIndex: press.slide,
        slideCount: count,
      );
    case WebsiteHtmlDraftLayerCommandKind.photo:
      // The view asks for the photo first; there is nothing to write yet.
      return false;
  }
  return true;
}

/// The picked canvas layer [layerId] of block [blockId] (of its slide
/// [slide], or of the canvas block's own document for `null`) with what it
/// holds in the band the page is drawn in, or `null` for one the page may
/// not change: none, or one that is locked.
({String kind, Map<String, dynamic> data, WebsiteViewport viewport})?
    _draftLayer(
  WebsiteEditModeProvider provider,
  String blockId,
  int? slide,
  String layerId,
) {
  final document = provider.canvasDocument(blockId, slideIndex: slide);
  final viewport = provider.renderedCanvasViewport(
    WebsiteCanvasDocumentTarget(blockId: blockId, slideIndex: slide),
  );
  if (document == null || viewport == null) return null;
  for (final layer in WebsiteCanvasResponsiveDocument.visibleLayers(
    data: document,
    viewport: viewport,
  )) {
    if (layer.id != layerId) continue;
    if (layer.data['locked'] == true) return null;
    return (kind: layer.kind.name, data: layer.data, viewport: viewport);
  }
  return null;
}

/// What the page needs of the picked canvas layer for its toolbar: its
/// kind, its name and what the toolbar changes of it.
Map<String, Object?> websiteHtmlDraftLayerInfo(
  WebsiteEditModeProvider provider,
  String blockId,
  int? slide,
  String layerId,
) {
  final layer = _draftLayer(provider, blockId, slide, layerId);
  final keys = websiteHtmlDraftLayerKeys[layer?.kind];
  if (layer == null) return const {};
  final data = layer.data;
  return {
    'kind': layer.kind,
    'name': switch (layer.kind) {
      'text' => data['heading'] == true ? 'Título' : 'Texto',
      'button' => 'Botón',
      'image' => 'Foto',
      'shape' => 'Forma',
      'product' => 'Producto',
      'productsGallery' => 'Productos',
      _ => 'Capa',
    },
    // A button whose words are kept with its destination is written in the
    // panel.
    'words': layer.kind == 'text' ||
        (layer.kind == 'button' && data['actions'] == null),
    'values': {
      if (keys != null)
        for (final key in keys)
          if (data[key] case final Object value) key: value,
      // Its look is the theme's: it has no letters of its own.
      if (layer.kind == 'button') 'inheritTheme': data['inheritTheme'] != false,
    },
  };
}

/// Writes what the page's toolbar changed of the picked canvas layer, as
/// one step of the history; `false` for a layer that is not the one picked,
/// a property its kind does not have, or a document that refuses it.
bool websiteHtmlDraftLayerSet(
  WebsiteEditModeProvider provider,
  WebsiteHtmlDraftLayerSet set,
) {
  final target = provider.selectedCanvasLayerTarget;
  final values = set.values;
  if (values == null ||
      target == null ||
      provider.selectedBlockId != set.id ||
      target.document.blockId != set.id ||
      target.document.slideIndex != set.slide ||
      target.layerId != set.layer) {
    return false;
  }
  final layer = _draftLayer(provider, set.id, set.slide, set.layer);
  final keys = websiteHtmlDraftLayerKeys[layer?.kind];
  if (layer == null || keys == null || !values.keys.every(keys.contains)) {
    return false;
  }
  // A button whose words are kept with its destination keeps them there.
  if (values.containsKey('label') && layer.data['actions'] != null) {
    return false;
  }
  final document = provider.canvasDocument(set.id, slideIndex: set.slide);
  final bleeds = document?['constrainElementsToSafeArea'] == false;
  return provider.setCanvasLayerProperties(
    set.id,
    set.layer,
    {
      for (final MapEntry(:key, :value) in values.entries)
        key: !bleeds && (key == 'x' || key == 'y') && value is num && value < 0
            ? 0
            : value,
    },
    slideIndex: set.slide,
    scope: provider.writeScope,
    viewport: layer.viewport,
  );
}

/// The ERP's window zoom ([WindowZoomService], 0.8 by default on the
/// desktop), or 1 where it does not apply.
double _windowZoom(BuildContext context) {
  if (!WindowZoomService.isDesktop) return 1.0;
  try {
    return context.watch<WindowZoomService>().scale.clamp(0.5, 3.0).toDouble();
  } on ProviderNotFoundException {
    return 1.0;
  }
}

/// How many of the page's own pixels one of the editor's is, under the
/// window [zoom] ([_ZoomedNativeView]).
double _nativeScale(double zoom) => kIsWeb ||
        (zoom - 1).abs() < 0.001 ||
        defaultTargetPlatform != TargetPlatform.macOS
    ? 1
    : zoom;

/// Lays a native web view out so it is hit where it is drawn under the ERP's
/// window zoom, which scales the Flutter scene by [zoom].
///
/// Measured on macOS (2026-10-07, zoom 0.8), reading the page's own click
/// coordinates: AppKit hit-tests the native view by its frame, without the
/// scale Flutter draws it with. Under the plain window zoom a click on the
/// second section landed on the first. Under a net scale of 1/zoom (laid out
/// at width × zoom², the first fix) the drawing was right but the frame for
/// clicks was 80 % of it: a click lit 1,32 CSS px per point less than the
/// page showed, and nothing on the right or the bottom fifth reached the
/// page (the block bar's buttons never answered). Laid out at width × zoom
/// and drawn back with 1/zoom, the net scale is 1: the frame is the drawing,
/// clicks land on what is under them (1,32 CSS px per point, both), and with
/// `pageZoom` 1 the page takes the canvas's own width (1247 CSS px). Other
/// platforms keep the zoom as is: Windows is not measured yet, phones have
/// no window zoom.
class _ZoomedNativeView extends StatelessWidget {
  const _ZoomedNativeView({required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  // The structure is measured too: under an `OverflowBox` the page took
  // 1948 CSS px instead of 1247.
  @override
  Widget build(BuildContext context) {
    final factor = _nativeScale(zoom);
    if (factor == 1) return child;
    return LayoutBuilder(
      builder: (context, constraints) => ClipRect(
        child: SizedBox.expand(
          child: Align(
            alignment: Alignment.topLeft,
            child: Transform.scale(
              scale: 1 / factor,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: constraints.maxWidth * factor,
                height: constraints.maxHeight * factor,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [html] with a `<base>` at the store's [origin], first in its `<head>`,
/// and the [nonce] its picks are signed with (`window.vbDraftNonce`).
/// The canvas manipulation a page's drag of [mode] is.
WebsiteCanvasManipulationMode websiteHtmlDraftManipulationMode(
  WebsiteHtmlDraftLayerDragMode mode,
) =>
    switch (mode) {
      WebsiteHtmlDraftLayerDragMode.move => WebsiteCanvasManipulationMode.move,
      WebsiteHtmlDraftLayerDragMode.resize =>
        WebsiteCanvasManipulationMode.resize,
      WebsiteHtmlDraftLayerDragMode.rotate =>
        WebsiteCanvasManipulationMode.rotate,
    };

/// Whether the page's commit [drag] is the gesture [session] admitted when
/// it began: the same layer of the same block, the same manipulation (a drag
/// begun as a move cannot end as a turn), and a place left of or above the
/// canvas only where [document] lets layers bleed, as the canvas keeps them.
@visibleForTesting
bool websiteHtmlDraftCommitFits(
  WebsiteCanvasManipulationSession session,
  Map<String, dynamic> document,
  WebsiteHtmlDraftLayerDrag drag,
) {
  final values = drag.values;
  if (values == null ||
      session.mode != websiteHtmlDraftManipulationMode(drag.mode) ||
      session.target.layerId != drag.layer ||
      session.target.document.blockId != drag.id) {
    return false;
  }
  // Letters are a layer of words' own: a text's or a button's.
  if (values.keys.any(const {'fontSize', 'letterSpacing'}.contains)) {
    final elements = document['elements'];
    final words = elements is List &&
        elements.any(
          (layer) =>
              layer is Map &&
              layer['id']?.toString() == drag.layer &&
              const {'text', 'button'}.contains(layer['type']),
        );
    if (!words) return false;
  }
  return document['constrainElementsToSafeArea'] == false ||
      ['x', 'y'].every((key) => (values[key] ?? 0) >= 0);
}

/// The pointer the editor shows for the page's CSS [cursor] under it
/// (`vbDraftHover`); the arrow for one it does not know.
@visibleForTesting
MouseCursor websiteHtmlDraftCursor(String cursor) => switch (cursor.trim()) {
      'ns-resize' || 'row-resize' => SystemMouseCursors.resizeUpDown,
      'ew-resize' || 'col-resize' => SystemMouseCursors.resizeLeftRight,
      'nwse-resize' => SystemMouseCursors.resizeUpLeftDownRight,
      'nesw-resize' => SystemMouseCursors.resizeUpRightDownLeft,
      'pointer' => SystemMouseCursors.click,
      'text' => SystemMouseCursors.text,
      'grab' => SystemMouseCursors.grab,
      'grabbing' => SystemMouseCursors.grabbing,
      'move' => SystemMouseCursors.move,
      'crosshair' => SystemMouseCursors.precise,
      'not-allowed' => SystemMouseCursors.forbidden,
      _ => MouseCursor.defer,
    };

/// [html] opened at [scrollY] with each carousel on its slide in [slides]
/// before it is first painted: a script at the end of its body, after the
/// carousels' and the draft's own (`vbDraftSlides`, at once).
@visibleForTesting
String websiteHtmlDraftOpenedAt(
  String html, {
  required int scrollY,
  Map<String, int>? slides,
}) {
  final end = html.toLowerCase().lastIndexOf('</body>');
  if (end < 0 || (scrollY <= 0 && (slides == null || slides.isEmpty))) {
    return html;
  }
  final script = [
    if (slides != null && slides.isNotEmpty)
      'window.vbDraftSlides&&vbDraftSlides(${jsonEncode(slides)},true);',
    if (scrollY > 0) 'scrollTo(0,$scrollY);',
  ].join();
  return html.replaceRange(end, end, '<script>$script</script>');
}

String _withBase(String html, Uri origin, String nonce) {
  final base = '<base href="${origin.replace(path: '/')}">'
      '<script>window.vbDraftNonce=${jsonEncode(nonce)};</script>';
  final head = RegExp('<head[^>]*>', caseSensitive: false).firstMatch(html);
  if (head == null) return '$base$html';
  return html.replaceRange(head.end, head.end, base);
}

/// The text the operator is writing in the page: which block and field, on
/// which page, and the write that holds it.
class _Writing {
  const _Writing({
    required this.blockId,
    required this.field,
    required this.token,
    required this.path,
    required this.write,
    this.where = const [],
  });

  final String blockId;
  final String field;
  final String? token;
  final String path;
  final WebsiteTextWrite write;

  /// Where the text is, as the panel names it (its item, its field).
  final List<String> where;
}

/// What a key or the page's context menu does to the picked block without
/// asking anything (stage 4, 2026-12-10): move it, show or hide it,
/// duplicate it, paste the copied section after it, pick the one above or
/// below, let it go; and undo or redo, whatever is picked. `false` for an
/// action that is none of these, or a block that is not the one picked.
bool websiteHtmlDraftAct(
  WebsiteEditModeProvider provider,
  String id,
  String action,
) {
  if (action == 'undo' || action == 'redo') {
    if (action == 'undo' && provider.canUndo) provider.undo();
    if (action == 'redo' && provider.canRedo) provider.redo();
    return true;
  }
  if (provider.getBlock(id) == null || provider.selectedBlockId != id) {
    return false;
  }
  switch (action) {
    case 'up':
      provider.moveBlockUp(id);
    case 'down':
      provider.moveBlockDown(id);
    case 'visibility':
      provider.toggleBlockVisibility(id);
    case 'duplicate':
      provider.duplicateBlock(id);
    case 'paste':
      provider.pasteSectionFromClipboard(afterBlockId: id);
    case 'previous' || 'next':
      final blocks = provider.blocks;
      final at =
          blocks.indexWhere((b) => b['id'] == id) + (action == 'next' ? 1 : -1);
      if (at >= 0 && at < blocks.length) {
        provider.selectBlock(blocks[at]['id']?.toString());
      }
    case 'unpick':
      provider.selectBlock(null);
    default:
      return false;
  }
  return true;
}

/// A choice of the picked block's «Fondo» or «Posición» menus on the page
/// (stage 4, 2026-12-10), written by the panel's own fields as one step of
/// the history: a section's tone (`tone`); a layer's opacity
/// (`overlayOpacity`, turning on `showOverlay` where the schema has it, of
/// the slide named for a carousel); where a hero's words sit (`alignment`
/// and `verticalAlignment` together). Rejected for a block that is not the
/// one picked or a value its schema does not allow.
WebsiteInlineMutationResult websiteHtmlDraftValue(
  WebsiteEditModeProvider provider,
  WebsiteHtmlDraftValue press,
) {
  const rejected = WebsiteInlineMutationResult.rejected;
  final block = provider.getBlock(press.id);
  if (block == null || provider.selectedBlockId != press.id) return rejected;
  final fields = WebsiteInlineFieldBinding(
    provider: provider,
    blockId: press.id,
    blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
  );
  final item = press.list == null || press.index == null
      ? null
      : WebsiteInlineRepeaterTarget(
          collectionKeys: [press.list!],
          itemIndex: press.index!,
        );
  final value = press.value;
  switch (press.field) {
    case WebsiteHtmlDraftValueField.tone:
      if (item != null) return rejected;
      return fields.commitFields({'tone': value});
    case WebsiteHtmlDraftValueField.veil:
      return fields.commitFields({
        'overlayOpacity': value,
        if (fields.schemaFieldFor(item, ['showOverlay']) != null)
          'showOverlay': true,
      }, item: item);
    case WebsiteHtmlDraftValueField.position:
      if (item != null || value is! String) return rejected;
      final parts = value.split('-');
      if (parts.length != 2) return rejected;
      return fields.commitFields({
        'verticalAlignment': parts[0],
        'alignment': parts[1],
      });
  }
}

/// What the picked block's «Fondo» and «Posición» menus offer, from the
/// panel's own fields as the block is drawn: the section tones with their
/// colors in this theme (`tone`), its photo and its layer (`overlayOpacity`
/// of the block, or of the carousel's [slide]) and where a hero's words sit.
/// Empty for a block with neither.
Map<String, Object?> websiteHtmlDraftMenus(
  WebsiteEditModeProvider provider,
  WebsiteInlineFieldBinding fields, {
  int? slide,
  String? Function(WebsiteWriteScope? scope)? only,
}) {
  final type = fields.registeredType;
  if (type == null) return const {};
  final tone = fields.fieldState('tone');
  final item = slide == null
      ? null
      : WebsiteInlineRepeaterTarget(
          collectionKeys: const ['slides'],
          itemIndex: slide,
        );
  final veil = fields.fieldState('overlayOpacity', item: item);
  final photo = switch (type) {
    WebsiteBlockType.hero => WebsiteImageFields.hero.spec(0),
    WebsiteBlockType.cta => WebsiteImageFields.cta.spec(0),
    WebsiteBlockType.videoBanner => WebsiteImageFields.video.spec(0),
    WebsiteBlockType.carousel when slide != null =>
      WebsiteImageFields.slide.spec(slide),
    _ => null,
  };
  final x = fields.fieldState('alignment');
  final y = fields.fieldState('verticalAlignment');
  final roles = WebsiteThemeRoles.resolve(
    (key) => provider.getEffectiveThemeSetting(key, ''),
  );
  final fondo = <String, Object?>{
    if (tone != null)
      'tones': [
        for (final option in tone.field.options)
          {
            'value': option.value,
            'label': option.label,
            'color': WebsiteSectionPalette.resolve(
              tone: WebsiteSectionTone.fromStorage(
                option.value,
                fallback: WebsiteSectionTone.light,
              ),
              primary: roles.primary,
              accent: roles.accent,
              background: roles.background,
              onSurface: roles.onSurface,
            ).surface.css,
          },
      ],
    if (tone != null) 'tone': tone.value,
    if (veil != null)
      'veil': {
        'value': switch (veil.value) {
          final num value when value.isFinite => value.clamp(0, 1).toDouble(),
          _ => 0.0,
        },
        // A layer turned off is no layer at all.
        if (fields.fieldState('showOverlay', item: item)?.value == false)
          'off': true,
        'step': veil.field.step?.toDouble() ?? 0.05,
        if (item != null) 'item': 'slides#$slide',
        'only': only?.call(veil.scope),
      },
    if (photo != null) 'photo': photo,
  };
  return {
    if (fondo.isNotEmpty) 'fondo': fondo,
    if (x != null && y != null)
      'position': {
        'x': x.value,
        'y': y.value,
        'only': only?.call(x.scope),
      },
  };
}

/// A card of the picked block's list worked where the page draws it (stage
/// 4, 2026-12-10): moved before or after another, duplicated, deleted, or a
/// new one added after it, by the collection commands of the panel's list
/// ([WebsiteEditModeProvider.commitRepeaterMutation]): one step of the
/// history each, within the list's limits, a new card with its schema's
/// defaults. Rejected for a block that is not the one picked, a list its
/// schema does not have, or an item that is not there.
WebsiteRepeaterMutationResult websiteHtmlDraftItem(
  WebsiteEditModeProvider provider,
  WebsiteHtmlDraftItem press,
) {
  const rejected = WebsiteRepeaterMutationResult.rejected;
  final block = provider.getBlock(press.id);
  final raw = block?['block_data'];
  if (block == null || raw is! Map || provider.selectedBlockId != press.id) {
    return rejected;
  }
  final field = WebsiteInlineFieldBinding(
    provider: provider,
    blockId: press.id,
    blockType: (block['block_type'] ?? block['type'] ?? '').toString(),
  ).schemaFieldFor(null, [press.list]);
  if (field == null || field.type != WebsiteBlockFieldType.repeater) {
    return rejected;
  }
  final keys = [field.key, ...field.migrationAliases];
  final target = WebsiteRepeaterCollectionTarget(
    blockId: press.id,
    collectionKeys: keys,
    minItems: field.minItems,
    maxItems: field.maxItems,
  );
  List<dynamic>? stored;
  for (final key in keys) {
    if (raw[key] case final List<dynamic> list) {
      stored = list;
      break;
    }
  }
  WebsiteRepeaterItemRef? ref(int? index) {
    final list = stored;
    if (list == null || index == null || index < 0 || index >= list.length) {
      return null;
    }
    final item = list[index];
    return item is Map
        ? target.itemRef(Map<String, dynamic>.from(item), index)
        : null;
  }

  final source = ref(press.index);
  if (source == null) return rejected;
  final anchor = ref(press.to);
  final WebsiteRepeaterCommand? command = switch (press.action) {
    WebsiteHtmlDraftItemAction.move => anchor == null
        ? null
        : WebsiteRepeaterMoveItem(
            source: source,
            anchor: anchor,
            placement: press.before == true
                ? WebsiteRepeaterMovePlacement.before
                : WebsiteRepeaterMovePlacement.after,
          ),
    WebsiteHtmlDraftItemAction.duplicate =>
      WebsiteRepeaterDuplicateItem(source),
    WebsiteHtmlDraftItemAction.delete => WebsiteRepeaterDeleteItem(source),
    WebsiteHtmlDraftItemAction.add => WebsiteRepeaterAddItem(
        {for (final item in field.itemFields) item.key: item.defaultValue},
        after: source,
      ),
  };
  final lease =
      command == null ? null : provider.captureRepeaterMutationLease(target);
  if (command == null || lease == null) return rejected;
  return provider.commitRepeaterMutation(lease, command).result;
}
