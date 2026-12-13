import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'supplier_catalog_api.dart';
import 'supplier_need_portal_search.dart';
import 'supplier_portal_navigation_queue.dart';
import 'supplier_portal_probe_service.dart';
import 'supplier_portal_reading.dart';
import 'supplier_portal_session_keeper.dart';
import 'supplier_portal_session_recovery.dart';
import 'supplier_store_browser_reading.dart';

/// A quién leer: el proveedor y el origen HTTPS del sitio de su ficha.
@immutable
class SupplierStoreBrowserTarget {
  const SupplierStoreBrowserTarget({
    required this.supplierId,
    required this.supplierName,
    required this.origin,
    this.knownMethod,
    this.hasAccount = false,
    this.signInMayBeTried = false,
  });

  final String supplierId;
  final String supplierName;

  /// `https://tienda.cl`, sin ruta. Es lo único que se navega por nombre: el
  /// resto sale de la página misma o de la sonda configurada del proveedor.
  final String origin;

  /// Cómo se leyó la última vez. Se prueba primero.
  final String? knownMethod;

  /// El taller compra ahí con cuenta: el precio que importa es el de la
  /// cuenta, y la lectura dice con qué sesión se hizo.
  final bool hasAccount;

  /// Si vale la pena intentar el ingreso con la clave guardada. El servidor
  /// dice que no cuando ese ingreso falló hace poco y la clave no cambió:
  /// probar la misma clave en cada pregunta puede bloquear la cuenta.
  final bool signInMayBeTried;

  /// Un ingreso se intenta en un proveedor sin cuenta conocida (lo decide
  /// la credencial, como siempre) o cuando el servidor dice que vale la pena.
  bool get mayRecoverSession => !hasAccount || signInMayBeTried;
}

/// Lo que se va sabiendo de la sesión de la cuenta mientras se lee.
class _AccountTrack {
  /// Se envió el ingreso con la clave guardada.
  bool signInTried = false;

  /// La sesión vista en la última página que la dijo. Ver
  /// [SupplierAccountSession]; null mientras ninguna página lo diga.
  String? session;

  /// Lo que dice una página, cruzado con lo que se intentó: sin sesión
  /// después de un ingreso enviado es un ingreso que no resultó.
  void see(Object? pageSession) {
    if (pageSession == SupplierAccountSession.signedIn) {
      session = SupplierAccountSession.signedIn;
    } else if (pageSession == SupplierAccountSession.signedOut) {
      session = signInTried
          ? SupplierAccountSession.signInFailed
          : SupplierAccountSession.signedOut;
    }
  }

  /// El portal pidió iniciar sesión y no se pudo entrar.
  void sawLoginWall() {
    session = signInTried
        ? SupplierAccountSession.signInFailed
        : SupplierAccountSession.signedOut;
  }
}

/// Una página del navegador sin ventana. Existe como interfaz para poder
/// probar el recorrido sin abrir un navegador.
abstract interface class SupplierStorePage {
  /// Carga [url] y espera a que termine. Lanza [TimeoutException].
  Future<void> load(String url);

  /// El estado HTTP del documento cargado, si el navegador lo informó.
  int? get lastHttpStatus;

  Future<String?> currentUrl();

  Future<Object?> evaluate(String source);

  /// Corre el cuerpo de una función asíncrona de la página y devuelve su
  /// valor.
  Future<Object?> call(String functionBody, Map<String, Object?> arguments);

  /// Evalúa [source] y, si envió un formulario, espera la carga que sigue.
  Future<Object?> submit(String source);

  /// Deja que la página termine de dibujarse.
  Future<void> settle(Duration duration);

  /// El último aviso que mostró la página (`alert`), una sola vez.
  String? takeAlert();

  Future<void> close();
}

typedef SupplierStorePageOpener = Future<SupplierStorePage?> Function();
typedef SupplierPortalProbeLoader = Future<SupplierPortalProbe?> Function(
  String supplierId,
);

/// Lee la tienda o el portal de un proveedor en el navegador sin ventana del
/// ERP (R-81, 2026-12-13).
///
/// Es el camino de lo que el servidor no puede leer: un portal con clave, una
/// tienda detrás de una protección y una que sólo contesta desde Chile. El
/// navegador comparte la sesión y las cookies de la pestaña visible, es un
/// navegador de verdad y sale por la red del taller.
///
/// Lee datos, de lo más confiable a lo menos:
///
///  1. la tabla de resultados de un portal configurado (RBX), por sus
///     encabezados;
///  2. la conexión oficial de la plataforma de la tienda, pedida desde su
///     página;
///  3. la página de resultados: la ficha para Google, una tabla reconocida o
///     las tarjetas de producto.
///
/// **La clave nunca sale de aquí.** Si la sesión venció, se usa la misma
/// recuperación del navegador visible: sólo un formulario HTTPS ordinario del
/// origen exacto registrado, sin CAPTCHA ni código. Un portal que pide más
/// —RBX envía su ingreso sin cifrar— termina en `loginRequired`, y la persona
/// entra desde el Navegador del ERP.
class SupplierStoreBrowserReader {
  SupplierStoreBrowserReader({
    required SupplierStorePageOpener openPage,
    required SupplierPortalProbeLoader portalProbe,
    SupplierPortalCredentialResolver? credentialResolver,
    SupplierPortalNavigationQueue? navigationQueue,
    void Function(String supplierId, String url)? keepSessionAlive,
    Future<String> Function(String asset)? loadAsset,
    Duration hardLimit = const Duration(seconds: 75),
    Duration portalSettle = const Duration(milliseconds: 2200),
    Duration pageSettle = const Duration(milliseconds: 1200),
  })  : _openPage = openPage,
        _portalProbe = portalProbe,
        _credentialResolver = credentialResolver,
        _queue = navigationQueue ?? SupplierPortalNavigationQueue.shared,
        _keepSessionAlive = keepSessionAlive ??
            ((supplierId, url) => SupplierPortalSessionKeeper.shared
                .activate(supplierId: supplierId, url: url)),
        _loadAsset = loadAsset ?? rootBundle.loadString,
        _hardLimit = hardLimit,
        _portalSettle = portalSettle,
        _pageSettle = pageSettle;

  final SupplierStorePageOpener _openPage;
  final SupplierPortalProbeLoader _portalProbe;
  final SupplierPortalCredentialResolver? _credentialResolver;
  final SupplierPortalNavigationQueue _queue;
  final void Function(String supplierId, String url) _keepSessionAlive;
  final Future<String> Function(String asset) _loadAsset;
  final Duration _hardLimit;
  final Duration _portalSettle;
  final Duration _pageSettle;

  static const String _readerAsset = 'assets/browser/supplier_store_reader.js';
  static const String _probeAsset = 'assets/browser/supplier_portal_probe.js';

  String? _readerSource;
  String? _probeSource;

  /// Lee a [target] buscando [query]. Nunca lanza: lo que no se pudo leer es
  /// un estado, y se anota igual.
  ///
  /// Comparte la cola del proveedor con las demás navegaciones sin ventana:
  /// dos recorridos sobre la misma cookie se pisan sin avisar.
  Future<SupplierStoreBrowserReading> read(
    SupplierStoreBrowserTarget target,
    String query,
  ) =>
      _queue.run(target.supplierId, () async {
        try {
          return await _read(target, query.trim()).timeout(_hardLimit);
        } on TimeoutException {
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreachable,
          );
        } catch (error) {
          if (kDebugMode) {
            debugPrint('🛒 Lectura de tienda interrumpida: '
                '${error.runtimeType}');
          }
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
          );
        }
      });

  Future<SupplierStoreBrowserReading> _read(
    SupplierStoreBrowserTarget target,
    String query,
  ) async {
    final origin = Uri.tryParse(target.origin);
    if (query.length < 2 ||
        origin == null ||
        origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    SupplierPortalProbe? probe;
    try {
      probe = await _portalProbe(target.supplierId);
    } catch (_) {
      // Sin sonda legible se lee como cualquier tienda.
      probe = null;
    }
    final page = await _openPage();
    if (page == null) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    try {
      final account = _AccountTrack();
      final adapter = probe?.needSearchAdapter;
      final SupplierStoreBrowserReading reading;
      if (probe != null &&
          adapter != null &&
          probe.urlForNeedQuery('x') != null &&
          adapter.resultSchema.columnAliases['name']?.isNotEmpty == true &&
          adapter.resultSchema.columnAliases['code']?.isNotEmpty == true &&
          !adapter.canReadCatalogApi) {
        reading = await _readPortalTable(
          page,
          target,
          probe,
          adapter,
          query,
          account,
        );
      } else {
        reading = await _readStore(page, target, probe, query, account);
      }
      // Con cuenta del taller, el precio viaja con de quién es.
      return target.hasAccount
          ? reading.withAccountSession(account.session)
          : reading;
    } on TimeoutException {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreachable,
      );
    } finally {
      await page.close();
    }
  }

  // ── 1. El portal configurado: su tabla de resultados ────────────────────

  Future<SupplierStoreBrowserReading> _readPortalTable(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe probe,
    SupplierNeedPortalAdapter adapter,
    String query,
    _AccountTrack account,
  ) async {
    final terms = supplierPortalSearchTerms(
      query,
      termLimit: probe.needSearchTermLimit,
    );
    if (terms.isEmpty) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    final schema = jsonEncode(adapter.resultSchema.toProbeJson());
    final near = <SupplierStoreBrowserOffer>[];
    var answered = false;
    var recoveryTried = false;
    for (var index = 0; index < terms.length; index += 1) {
      final term = terms[index];
      final url = probe.urlForNeedQuery(term);
      if (url == null) break;
      page.takeAlert();
      await page.load(url);
      await page.settle(_portalSettle);
      final report = await _probeReport(
        page,
        'search(${jsonEncode(term)},$schema,60)',
      );
      if (report == null) continue;
      final sourceUrl = report['url']?.toString() ?? url;
      if (supplierNeedPortalSessionExpired(
        sourceUrl: sourceUrl,
        report: report,
        loggedOutPattern: probe.loggedOutPattern,
        sessionErrorPattern: adapter.sessionErrorPattern,
      )) {
        // Una recuperación, una vez. La misma búsqueda se repite después.
        if (!recoveryTried && target.mayRecoverSession) {
          recoveryTried = true;
          if (await _recoverSession(page, target, probe.sessionLoginUrl)) {
            account.signInTried = true;
            index -= 1;
            continue;
          }
        }
        account.sawLoginWall();
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.loginRequired,
        );
      }
      final rows = report['results'];
      final offers = <SupplierStoreBrowserOffer>[
        if (rows is List)
          for (final row in rows.whereType<Map>())
            if (_portalRowOffer(row, adapter.resultSchema.priceBasis)
                case final offer?)
              offer,
      ];
      final alert = page.takeAlert();
      final saidNothing = report['noResults'] == true ||
          _saysNoResults(alert, adapter.resultSchema.noResultPhrases);
      if (offers.isNotEmpty || saidNothing) {
        answered = true;
        // La tabla de un portal sólo se ve con la sesión iniciada.
        account.session = SupplierAccountSession.signedIn;
        // Una respuesta con sesión: se mantiene viva mientras la app siga
        // abierta, igual que tras un ingreso en la pestaña visible.
        _keepSessionAlive(target.supplierId, url);
      }
      final ranked = rankSupplierStoreOffers(offers, query);
      if (ranked.any((offer) => !offer.partial)) {
        return SupplierStoreBrowserReading.read(
          method: SupplierStoreBrowserMethod.portalTable,
          offers: ranked,
        );
      }
      near.addAll(ranked);
    }
    if (near.isNotEmpty) {
      return SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.portalTable,
        offers: rankSupplierStoreOffers(near, query),
      );
    }
    if (answered) {
      return SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.portalTable,
        offers: const <SupplierStoreBrowserOffer>[],
      );
    }
    return const SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.unreadable,
    );
  }

  /// Una fila de la tabla del portal. El portal mayorista muestra el precio
  /// de la cuenta y no publica cantidades: la cantidad queda nula.
  SupplierStoreBrowserOffer? _portalRowOffer(
    Map<dynamic, dynamic> row,
    String? priceBasis,
  ) {
    final candidate = SupplierPortalCatalogCandidate.fromJson(
      Map<String, dynamic>.from(row),
    );
    if (candidate.name.isEmpty) return null;
    return SupplierStoreBrowserOffer.fromReader(<String, Object?>{
      'name': candidate.name,
      'sku': candidate.code.isEmpty ? null : candidate.code,
      'price': candidate.priceNet,
      'currency': candidate.priceNet == null ? null : 'CLP',
      'brand': candidate.brand,
      if (candidate.priceNet != null)
        'priceNote': switch (priceBasis) {
          'net' => 'neto',
          'gross' => 'IVA incluido',
          _ => null,
        },
    });
  }

  bool _saysNoResults(String? alert, List<String> phrases) {
    final said = supplierStockNormalized(alert ?? '');
    if (said.isEmpty) return false;
    return phrases
        .map(supplierStockNormalized)
        .any((phrase) => phrase.isNotEmpty && said.contains(phrase));
  }

  Future<Map<String, dynamic>?> _probeReport(
    SupplierStorePage page,
    String call,
  ) async {
    _probeSource ??= await _loadAsset(_probeAsset);
    await page.evaluate(_probeSource!);
    return SupplierPortalProbeService.decodeReport(
      await page.evaluate(
        'JSON.stringify(globalThis.__vinabikeSupplierProbe.$call)',
      ),
    );
  }

  // ── 2 y 3. Una tienda cualquiera ────────────────────────────────────────

  Future<SupplierStoreBrowserReading> _readStore(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    String query,
    _AccountTrack account,
  ) async {
    var recoveryTried = false;
    // Dos vueltas como máximo: la segunda sólo después de un ingreso.
    for (var attempt = 0; attempt < 2; attempt += 1) {
      await page.load('${target.origin}/');
      if ((page.lastHttpStatus ?? 200) >= 500) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreachable,
        );
      }
      await page.settle(_pageSettle);
      var detected = await _readerCall(page, 'detect()');
      // Una protección que se resuelve sola necesita unos segundos; una que
      // pide a una persona no se va a ir.
      for (var wait = 0;
          detected?['challenge'] == true && wait < 4;
          wait += 1) {
        await page.settle(const Duration(seconds: 2));
        detected = await _readerCall(page, 'detect()');
      }
      if (detected == null) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreadable,
        );
      }
      if (detected['challenge'] == true) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.blocked,
        );
      }
      if (detected['maintenance'] == true) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreachable,
        );
      }

      // Donde el taller compra con cuenta, se entra antes de leer: sin la
      // sesión la tienda muestra el precio público. Una vez, con la clave
      // guardada y en el ingreso del mismo sitio.
      if (target.hasAccount) {
        account.see(detected['session']);
        if (account.session != SupplierAccountSession.signedIn &&
            !recoveryTried &&
            target.signInMayBeTried) {
          final loginUrl = probe?.sessionLoginUrl ??
              _sameSiteHttps(detected['loginUrl'], target.origin);
          if (loginUrl != null &&
              await _recoverSession(page, target, loginUrl)) {
            recoveryTried = true;
            account.signInTried = true;
            // Sólo la portada, cargada de nuevo, dice si la sesión quedó.
            account.session = null;
            continue;
          }
        }
      }

      var needsLogin = false;
      for (final kind in _apiOrder(target, probe, detected)) {
        final answer = await _readApi(page, kind, query);
        final outcome = answer?['outcome'];
        if (outcome == 'read') {
          var offers = _offers(answer?['offers']);
          final relaxed =
              offers.isEmpty ? supplierStoreRelaxedQuery(query) : null;
          if (relaxed != null) {
            final second = await _readApi(page, kind, relaxed);
            if (second?['outcome'] == 'read') {
              offers = _offers(second?['offers']);
            }
          }
          await _keepAliveAfterLogin(
            page,
            target,
            loggedIn: attempt > 0 &&
                account.session != SupplierAccountSession.signInFailed,
          );
          return SupplierStoreBrowserReading.read(method: kind, offers: offers);
        }
        if (outcome == 'login') {
          needsLogin = true;
          break;
        }
      }

      if (!needsLogin) {
        final searchUrl = _searchUrl(target, probe, detected, query);
        if (searchUrl == null) {
          // Sin conexión de plataforma ni buscador: si además es sólo un
          // ingreso, lo que falta es la sesión.
          if (detected['hasLoginForm'] != true) {
            return const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.unreadable,
            );
          }
          needsLogin = true;
        } else {
          await page.load(searchUrl);
          if ((page.lastHttpStatus ?? 200) >= 500) {
            return const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.unreachable,
            );
          }
          Map<String, dynamic>? read;
          // Una tienda que se dibuja con JavaScript tarda en mostrar sus
          // resultados: se mira hasta cuatro veces.
          for (var look = 0; look < 4; look += 1) {
            await page.settle(_pageSettle);
            read = await _readerCall(page, 'readPage()');
            if (read == null) continue;
            if (_offers(read['offers']).isNotEmpty ||
                read['noResults'] == true ||
                read['hasLoginForm'] == true) {
              break;
            }
          }
          if (read == null) {
            return const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.unreadable,
            );
          }
          // La sesión que vale es la de la página de donde salen los precios.
          if (target.hasAccount) account.see(read['session']);
          final offers = _offers(read['offers']);
          final method = read['method'];
          if (offers.isNotEmpty &&
              method is String &&
              SupplierStoreBrowserMethod.all.contains(method)) {
            await _keepAliveAfterLogin(
              page,
              target,
              loggedIn: attempt > 0 &&
                  account.session != SupplierAccountSession.signInFailed,
            );
            return SupplierStoreBrowserReading.read(
              method: method,
              offers: rankSupplierStoreOffers(offers, query),
            );
          }
          if (read['noResults'] == true) {
            return SupplierStoreBrowserReading.read(
              method: SupplierStoreBrowserMethod.pageCards,
              offers: const <SupplierStoreBrowserOffer>[],
            );
          }
          if (read['hasLoginForm'] != true) {
            return const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.unreadable,
            );
          }
          needsLogin = true;
        }
      }

      // Pide iniciar sesión: una recuperación, una vez, y se vuelve a leer.
      if (recoveryTried || !target.mayRecoverSession) break;
      recoveryTried = true;
      final loginUrl = probe?.sessionLoginUrl ?? await _httpsUrl(page);
      if (!await _recoverSession(page, target, loginUrl)) break;
      account.signInTried = true;
    }
    account.sawLoginWall();
    return const SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.loginRequired,
    );
  }

  /// Una dirección que dio la página, sólo si es del mismo sitio y HTTPS.
  String? _sameSiteHttps(Object? url, String origin) {
    if (url is! String || url.length > 300) return null;
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      return null;
    }
    return _sameSite(url, origin) ? parsed.toString() : null;
  }

  /// Una sesión que se acaba de abrir con la clave guardada se mantiene viva
  /// mientras la app siga abierta. Una tienda pública no tiene sesión que
  /// cuidar: visitarla cada tantos minutos sería tráfico de más.
  Future<void> _keepAliveAfterLogin(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target, {
    required bool loggedIn,
  }) async {
    if (!loggedIn) return;
    final current = await page.currentUrl();
    if (current != null) _keepSessionAlive(target.supplierId, current);
  }

  /// En qué orden se prueban las conexiones de plataforma: la que ya sirvió,
  /// la configurada, las que la página delata, y sólo si la página no delata
  /// ninguna, todas.
  List<String> _apiOrder(
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    Map<String, dynamic> detected,
  ) {
    final order = <String>[];
    void add(String? kind) {
      if (kind == null ||
          !SupplierStoreBrowserMethod.platformApis.contains(kind) ||
          order.contains(kind)) {
        return;
      }
      order.add(kind);
    }

    add(target.knownMethod);
    add(switch (probe?.needSearchAdapter?.catalogApi?.kind) {
      SupplierCatalogApiKind.wooCommerceStoreV1 =>
        SupplierStoreBrowserMethod.wooCommerce,
      SupplierCatalogApiKind.prestashopSearchAjax =>
        SupplierStoreBrowserMethod.prestaShop,
      null => null,
    });
    final hinted = detected['platforms'];
    if (hinted is List) {
      for (final kind in hinted) {
        add(kind?.toString());
      }
    }
    if (order.isEmpty) {
      SupplierStoreBrowserMethod.platformApis.forEach(add);
    }
    return order;
  }

  /// Dónde busca esta tienda: la plantilla configurada del proveedor, o el
  /// buscador que su página muestra. Siempre en el mismo sitio y por HTTPS.
  String? _searchUrl(
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    Map<String, dynamic> detected,
    String query,
  ) {
    final template = probe?.searchUrlTemplate;
    if (template != null && template.contains('{code}')) {
      final url = SupplierPortalProbe.fillCodeTemplate(template, query);
      if (_sameSite(url, target.origin)) return url;
    }
    final search = detected['search'];
    if (search is Map) {
      final action = Uri.tryParse(search['action']?.toString() ?? '');
      final param = search['param']?.toString() ?? '';
      if (action != null && param.isNotEmpty) {
        final extra = search['extra'];
        final url = action.replace(
          queryParameters: <String, String>{
            ...action.queryParameters,
            if (extra is Map)
              for (final entry in extra.entries)
                entry.key.toString(): entry.value?.toString() ?? '',
            param: query,
          },
        ).toString();
        if (_sameSite(url, target.origin)) return url;
      }
    }
    return null;
  }

  bool _sameSite(String url, String origin) {
    final candidate = Uri.tryParse(url);
    final site = Uri.tryParse(origin);
    if (candidate == null || site == null || candidate.scheme != 'https') {
      return false;
    }
    String bare(String host) =>
        host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    return bare(candidate.host) == bare(site.host);
  }

  Future<String?> _httpsUrl(SupplierStorePage page) async {
    final current = Uri.tryParse(await page.currentUrl() ?? '');
    return current != null && current.scheme == 'https'
        ? current.toString()
        : null;
  }

  Future<Map<String, dynamic>?> _readerCall(
    SupplierStorePage page,
    String call,
  ) async {
    await _injectReader(page);
    return SupplierPortalProbeService.decodeReport(
      await page.evaluate(
        'JSON.stringify(globalThis.__vinabikeStoreReader.$call)',
      ),
    );
  }

  Future<Map<String, dynamic>?> _readApi(
    SupplierStorePage page,
    String kind,
    String query,
  ) async {
    await _injectReader(page);
    return SupplierPortalProbeService.decodeReport(
      await page.call(
        'return JSON.stringify('
        'await globalThis.__vinabikeStoreReader.readApi(kind, query));',
        <String, Object?>{'kind': kind, 'query': query},
      ),
    );
  }

  Future<void> _injectReader(SupplierStorePage page) async {
    _readerSource ??= await _loadAsset(_readerAsset);
    await page.evaluate(_readerSource!);
  }

  List<SupplierStoreBrowserOffer> _offers(Object? raw) =>
      <SupplierStoreBrowserOffer>[
        if (raw is List)
          for (final entry in raw)
            if (SupplierStoreBrowserOffer.fromReader(entry) case final offer?)
              offer,
      ];

  /// La misma recuperación de sesión del navegador visible: el secreto sólo
  /// se pide después de que una página HTTPS del origen exacto registrado
  /// demuestra un formulario ordinario, sin CAPTCHA ni código.
  Future<bool> _recoverSession(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    String? loginUrl,
  ) async {
    final result = await recoverSupplierPortalSession(
      supplierId: target.supplierId,
      loginUrl: loginUrl,
      resolveCredential: _credentialResolver,
      loadLoginPage: (url) async {
        await page.load(url);
        await page.settle(_pageSettle);
      },
      currentUrl: page.currentUrl,
      evaluateJavascript: page.evaluate,
      submitLogin: page.submit,
    );
    return result.submitted;
  }
}

/// La página de verdad: un `HeadlessInAppWebView` con la misma sesión y las
/// mismas cookies que la pestaña visible —el almacén de datos del webview es
/// del proceso, y la app no usa modo incógnito—, sin ocupar pantalla.
class HeadlessSupplierStorePage implements SupplierStorePage {
  HeadlessSupplierStorePage._(this._webView);

  static const Duration _loadTimeout = Duration(seconds: 25);
  static const Duration _callTimeout = Duration(seconds: 14);

  final HeadlessInAppWebView _webView;
  Completer<void>? _loaded;
  int? _httpStatus;
  String? _alert;
  bool _closed = false;

  /// Abre el navegador sin ventana, o null si la plataforma no pudo crearlo.
  static Future<SupplierStorePage?> open() async {
    late final HeadlessSupplierStorePage page;
    void finish() {
      final pending = page._loaded;
      if (pending != null && !pending.isCompleted) pending.complete();
    }

    final webView = HeadlessInAppWebView(
      // Con tamaño: una página sin caja no dibuja nada y «visible» no
      // significa nada.
      initialSize: const Size(1280, 900),
      initialSettings: InAppWebViewSettings(
        // La misma sesión que la pestaña visible: sin esto entraría siempre
        // deslogueado.
        incognito: false,
        cacheEnabled: true,
        clearCache: false,
        javaScriptEnabled: true,
        // Nada de ventanas emergentes ni descargas donde nadie mira.
        javaScriptCanOpenWindowsAutomatically: false,
        supportMultipleWindows: false,
        // El mismo navegador que la pestaña visible: sin esto WKWebView se
        // presenta como una app embebida y muchas tiendas le sirven su página
        // de respaldo o lo frenan.
        userAgent: defaultTargetPlatform == TargetPlatform.macOS
            ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
                'AppleWebKit/605.1.15 (KHTML, like Gecko) '
                'Version/18.5 Safari/605.1.15'
            : null,
      ),
      onLoadStop: (_, __) => finish(),
      onReceivedError: (_, request, __) {
        if (request.isForMainFrame ?? true) finish();
      },
      onReceivedHttpError: (_, request, response) {
        if (request.isForMainFrame ?? true) {
          page._httpStatus = response.statusCode;
          finish();
        }
      },
      // Un portal viejo anuncia «sin resultados» con un alert. Se confirma
      // para que el navegador no quede bloqueado y se guarda el texto.
      onJsAlert: (_, request) async {
        page._alert = request.message;
        return JsAlertResponse(
          handledByClient: true,
          action: JsAlertResponseAction.CONFIRM,
        );
      },
      onJsConfirm: (_, __) async => JsConfirmResponse(
        handledByClient: true,
        action: JsConfirmResponseAction.CANCEL,
      ),
      onJsPrompt: (_, __) async => JsPromptResponse(
        handledByClient: true,
        action: JsPromptResponseAction.CANCEL,
      ),
    );
    page = HeadlessSupplierStorePage._(webView);
    try {
      await webView.run();
    } catch (_) {
      await page.close();
      return null;
    }
    if (webView.webViewController == null) {
      await page.close();
      return null;
    }
    return page;
  }

  InAppWebViewController get _controller => _webView.webViewController!;

  @override
  int? get lastHttpStatus => _httpStatus;

  @override
  Future<void> load(String url) async {
    final pending = Completer<void>();
    _loaded = pending;
    _httpStatus = null;
    await _controller.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    await pending.future.timeout(_loadTimeout);
  }

  @override
  Future<String?> currentUrl() async =>
      (await _controller.getUrl())?.toString();

  @override
  Future<Object?> evaluate(String source) =>
      _controller.evaluateJavascript(source: source).timeout(_callTimeout);

  @override
  Future<Object?> call(
    String functionBody,
    Map<String, Object?> arguments,
  ) async {
    final result = await _controller
        .callAsyncJavaScript(
          functionBody: functionBody,
          arguments: Map<String, dynamic>.from(arguments),
        )
        .timeout(_callTimeout);
    if (result == null || result.error != null) return null;
    return result.value;
  }

  @override
  Future<Object?> submit(String source) async {
    final pending = Completer<void>();
    _loaded = pending;
    final result = await evaluate(source);
    if (result?.toString().contains('filled-and-submitted') == true) {
      try {
        await pending.future.timeout(_loadTimeout);
      } on TimeoutException {
        // Algunos portales sustituyen un marco sin completar otra carga
        // principal. La lectura que sigue demostrará la sesión.
      }
      await settle(const Duration(milliseconds: 2200));
    }
    return result;
  }

  @override
  Future<void> settle(Duration duration) => Future<void>.delayed(duration);

  @override
  String? takeAlert() {
    final alert = _alert;
    _alert = null;
    return alert;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _webView.dispose();
    } catch (_) {
      // Un navegador que ya se cerró no tiene nada más que soltar.
    }
  }
}
