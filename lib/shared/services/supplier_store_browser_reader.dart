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

  /// Se buscó dónde iniciar sesión y ninguna página traía el formulario.
  bool loginFormMissing = false;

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
    SupplierPortalLegacyTransportReader? legacyTransport,
    SupplierPortalNavigationQueue? navigationQueue,
    void Function(String supplierId, String url)? keepSessionAlive,
    Future<String> Function(String asset)? loadAsset,
    Duration hardLimit = const Duration(seconds: 75),
    Duration portalSettle = const Duration(milliseconds: 2200),
    Duration pageSettle = const Duration(milliseconds: 1200),
    Duration betweenPages = const Duration(seconds: 4),
  })  : _openPage = openPage,
        _portalProbe = portalProbe,
        _credentialResolver = credentialResolver,
        _legacyTransport = legacyTransport,
        _queue = navigationQueue ?? SupplierPortalNavigationQueue.shared,
        _keepSessionAlive = keepSessionAlive ??
            ((supplierId, url) => SupplierPortalSessionKeeper.shared
                .activate(supplierId: supplierId, url: url)),
        _loadAsset = loadAsset ?? rootBundle.loadString,
        _hardLimit = hardLimit,
        _portalSettle = portalSettle,
        _pageSettle = pageSettle,
        _betweenPages = betweenPages;

  final SupplierStorePageOpener _openPage;
  final SupplierPortalProbeLoader _portalProbe;
  final SupplierPortalCredentialResolver? _credentialResolver;

  /// El transporte legacy que el dueño declaró para un portal (RBX: su
  /// formulario envía por HTTP). Con él, el lector entra solo igual que el
  /// navegador visible; sin él, ese portal necesita a una persona.
  final SupplierPortalLegacyTransportReader? _legacyTransport;
  final SupplierPortalNavigationQueue _queue;
  final void Function(String supplierId, String url) _keepSessionAlive;
  final Future<String> Function(String asset) _loadAsset;
  final Duration _hardLimit;
  final Duration _portalSettle;
  final Duration _pageSettle;

  /// Lo que se espera entre la portada y lo buscado en la lectura de cada día.
  final Duration _betweenPages;

  static const String _readerAsset = 'assets/browser/supplier_store_reader.js';
  static const String _probeAsset = 'assets/browser/supplier_portal_probe.js';

  String? _readerSource;
  String? _probeSource;

  /// Lee a [target] buscando [query]. Nunca lanza: lo que no se pudo leer es
  /// un estado, y se anota igual.
  ///
  /// Comparte la cola del proveedor con las demás navegaciones sin ventana:
  /// dos recorridos sobre la misma cookie se pisan sin avisar.
  ///
  /// [otherNames] es la misma pregunta con los otros nombres de la pieza
  /// («cassette 11v» → «piñón 11v»), para cuando con el suyo no está.
  Future<SupplierStoreBrowserReading> read(
    SupplierStoreBrowserTarget target,
    String query, {
    List<String> otherNames = const <String>[],
  }) =>
      _queue.run(target.supplierId, () async {
        try {
          return await _read(target, query.trim(), otherNames)
              .timeout(_hardLimit);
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

  /// Lee una sola cosa por el código con que ese proveedor la vende (R-301,
  /// 2026-12-30). Es la lectura de cada día: nadie la está esperando, así que
  /// pide lo menos posible.
  ///
  ///  - Una página de resultados, sin otros nombres ni más páginas. Donde el
  ///    portal contesta por código con un error suyo, una más con [name].
  ///  - **Nunca inicia una sesión.** Si el sitio la pide, lo dice y termina.
  ///  - Al primer límite o verificación, `blocked`: no espera a que se vaya.
  ///  - [stillQuiet] se pregunta antes de cada página. Si alguien volvió a usar
  ///    el computador, se suelta y vuelve null.
  ///
  /// Trae a lo más una oferta, la de ese código.
  Future<SupplierStoreBrowserReading?> readCode(
    SupplierStoreBrowserTarget target,
    String code, {
    required String name,
    required bool Function() stillQuiet,
  }) =>
      _queue.run(target.supplierId, () async {
        try {
          return await _readCode(
            target,
            code.trim(),
            name.trim(),
            // Si alguien pregunta por este proveedor, su lectura va primero.
            () => stillQuiet() && !_queue.isWaitedFor(target.supplierId),
          ).timeout(_hardLimit);
        } on TimeoutException {
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreachable,
          );
        } catch (error) {
          _trace('lectura por código interrumpida: ${error.runtimeType}');
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
          );
        }
      });

  Future<SupplierStoreBrowserReading?> _readCode(
    SupplierStoreBrowserTarget target,
    String code,
    String name,
    bool Function() stillQuiet,
  ) async {
    final origin = Uri.tryParse(target.origin);
    if (code.length < 2 ||
        origin == null ||
        origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    final probe = await _portalProbe(target.supplierId);
    if (!stillQuiet()) return null;
    final page = await _openPage();
    if (page == null) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    try {
      final reading = probe != null && _isPortalTable(probe)
          ? await _portalCode(page, probe, code, name, stillQuiet)
          : await _storeCode(page, target, probe, code, stillQuiet);
      final note = probe?.storeReading?.accountPriceNote;
      return reading != null &&
              note != null &&
              reading.accountSession == SupplierAccountSession.signedIn &&
              _probeSiteIs(probe!, target.origin)
          ? reading.withDefaultPriceNote(note)
          : reading;
    } finally {
      await page.close();
    }
  }

  /// El portal cuya tabla de resultados está configurada (RBX).
  bool _isPortalTable(SupplierPortalProbe probe) {
    final adapter = probe.needSearchAdapter;
    return adapter != null &&
        probe.urlForNeedQuery('x') != null &&
        adapter.resultSchema.columnAliases['name']?.isNotEmpty == true &&
        adapter.resultSchema.columnAliases['code']?.isNotEmpty == true &&
        !adapter.canReadCatalogApi;
  }

  static const SupplierStoreBrowserReading _blockedReading =
      SupplierStoreBrowserReading.failed(SupplierStoreBrowserStatus.blocked);

  /// «Muchas preguntas» o «prohibido»: la tienda no quiere.
  static bool _turnedAway(int? httpStatus) =>
      httpStatus == 429 || httpStatus == 403;

  /// La oferta del código pedido, escrita con él.
  static List<SupplierStoreBrowserOffer> _ofCode(
    List<SupplierStoreBrowserOffer> offers,
    String code,
  ) =>
      <SupplierStoreBrowserOffer>[
        for (final offer in offers)
          if (supplierStoreSameCode(offer.sku, code))
            offer.copyWith(sku: code, partial: false),
      ].take(1).toList(growable: false);

  static SupplierStoreBrowserReading _withAccount(
    String method,
    List<SupplierStoreBrowserOffer> offers,
  ) =>
      SupplierStoreBrowserReading.read(method: method, offers: offers)
          .withAccountSession(SupplierAccountSession.signedIn);

  static SupplierStoreBrowserReading _asksForTheAccount() =>
      const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.loginRequired,
      ).withAccountSession(SupplierAccountSession.signedOut);

  Future<SupplierStoreBrowserReading?> _portalCode(
    SupplierStorePage page,
    SupplierPortalProbe probe,
    String code,
    String name,
    bool Function() stillQuiet,
  ) async {
    final adapter = probe.needSearchAdapter!;
    final wordSearch = adapter.wordSearch;
    final schema = jsonEncode(adapter.resultSchema.toProbeJson());
    final byName = supplierPortalPrefixTerms(
      name,
      termLimit: wordSearch?.maxTermLength ?? probe.needSearchTermLimit,
      enyeFirst: wordSearch?.latin1Terms == true,
    );
    final urls = <String?>[
      if (probe.searchUrlTemplate.contains('{code}')) probe.urlForCode(code),
      // Su buscador por código contestó con un error de su base el 2026-08-28
      // para doce códigos que cinco días antes traía bien. El nombre de la
      // ficha salió de su factura.
      if (byName.isNotEmpty)
        probe.urlForNeedQuery(
          byName.first,
          encoding: wordSearch?.latin1Terms == true ? latin1 : utf8,
        ),
    ];
    for (final (index, url) in urls.nonNulls.indexed) {
      if (index > 0) await page.settle(_betweenPages);
      if (!stillQuiet()) return null;
      page.takeAlert();
      await page.load(url);
      if (_turnedAway(page.lastHttpStatus)) return _blockedReading;
      final answer = await _portalAnswer(page, code, schema, probe, adapter);
      if (answer == null) continue;
      if (answer.expired) return _asksForTheAccount();
      final results = answer.report['results'];
      final offers = <SupplierStoreBrowserOffer>[
        if (results is List)
          for (final row in results.whereType<Map>())
            if (_portalRowOffer(row, adapter.resultSchema.priceBasis)
                case final offer?)
              offer,
      ];
      final found = _ofCode(offers, code);
      if (found.isNotEmpty ||
          answer.report['noResults'] == true ||
          _saysNoResults(answer.alert, adapter.resultSchema.noResultPhrases)) {
        return _withAccount(SupplierStoreBrowserMethod.portalTable, found);
      }
      // Sin filas ni un «no hay» es un error suyo, y otras filas no son la
      // cosa: no se sabe.
    }
    return const SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.unreadable,
    );
  }

  Future<SupplierStoreBrowserReading?> _storeCode(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    String code,
    bool Function() stillQuiet,
  ) async {
    await page.load('${target.origin}/');
    final answered = page.lastHttpStatus ?? 200;
    if (_turnedAway(answered)) return _blockedReading;
    if (answered >= 500) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.siteDown,
      );
    }
    await page.settle(_pageSettle);
    var detected = await _readerCall(page, 'detect()');
    for (var wait = 0;
        detected?['revealed'] == false &&
            detected?['challenge'] != true &&
            wait < _hiddenPageLooks;
        wait += 1) {
      await page.settle(_pageSettle);
      detected = await _readerCall(page, 'detect()');
    }
    if (detected == null) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    if (detected['challenge'] == true) return _blockedReading;
    if (detected['maintenance'] == true) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.siteDown,
      );
    }

    // Sin la cuenta muestra el precio del público, que no sirve. Donde la
    // portada es el ingreso y lo muestra igual con sesión, lo dice la página
    // de resultados.
    final declared = await _declaredSession(page, target, probe);
    final platforms = detected['platforms'];
    final unknown = declared == null &&
        detected['sessionIsGuess'] == true &&
        (platforms is! List || platforms.isEmpty);
    var session = unknown ? null : declared ?? detected['session'];
    if (session == SupplierAccountSession.signedOut) {
      return _asksForTheAccount();
    }

    await page.settle(_betweenPages);
    if (!stillQuiet()) return null;
    for (final kind in _apiOrder(target, probe, detected, guess: false)) {
      final answer = await _readApi(page, kind, code, byCode: true);
      // Una conexión que esta tienda no tiene también contesta «prohibido»:
      // de aquí sólo «son muchas» es un freno.
      if (_status(answer) == 429) return _blockedReading;
      if (answer?['outcome'] == 'login') return _asksForTheAccount();
      if (answer?['outcome'] != 'read') continue;
      final offers = _offers(answer?['offers']);
      final found = _ofCode(offers, code);
      if (found.isEmpty && offers.isNotEmpty) {
        // No filtró por el código: lo que trajo es otra cosa.
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreadable,
        );
      }
      // Una tienda que no dice de quién es la sesión muestra precios que
      // pueden ser los del público.
      return session == SupplierAccountSession.signedIn
          ? _withAccount(kind, found)
          : _asksForTheAccount();
    }

    final url = _searchUrl(target, probe, detected, code);
    if (url == null) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    final read = await _lookAtResults(page, url);
    if (_turnedAway(page.lastHttpStatus)) return _blockedReading;
    if ((page.lastHttpStatus ?? 200) >= 500) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.siteDown,
      );
    }
    if (read == null) return _unreadablePage(page);
    if (_asksToSignIn(read)) return _asksForTheAccount();
    session = await _declaredSession(page, target, probe) ??
        read['session'] ??
        session;
    final offers = _offers(read['offers']);
    if (offers.isEmpty && read['noResults'] != true) {
      final after = await _readerCall(page, 'detect()');
      return after?['challenge'] == true
          ? _blockedReading
          : await _unreadablePage(page);
    }
    if (session != SupplierAccountSession.signedIn) return _asksForTheAccount();
    // Con un «no hay», la página no dice con qué se leyó: no había qué leer.
    if (offers.isEmpty) {
      return _withAccount(
        SupplierStoreBrowserMethod.pageCards,
        const <SupplierStoreBrowserOffer>[],
      );
    }
    final method = read['method'];
    if (method is! String || !SupplierStoreBrowserMethod.all.contains(method)) {
      return _unreadablePage(page);
    }
    final found = _ofCode(offers, code);
    if (found.isNotEmpty) return _withAccount(method, found);
    // Una sola tarjeta, sin su código a la vista, para un código buscado: es
    // ésa. Varias sin código no se sabe cuál es.
    if (offers.length == 1 && offers.single.sku == null) {
      return _withAccount(method, <SupplierStoreBrowserOffer>[
        offers.single.copyWith(sku: code, partial: false),
      ]);
    }
    return offers.every((offer) => offer.sku != null)
        ? _withAccount(method, const <SupplierStoreBrowserOffer>[])
        : const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
          );
  }

  static int? _status(Map<String, dynamic>? answer) {
    final status = answer?['httpStatus'];
    return status is num ? status.toInt() : null;
  }

  Future<SupplierStoreBrowserReading> _read(
    SupplierStoreBrowserTarget target,
    String query,
    List<String> otherNames,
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
    } catch (error) {
      // Sin sonda legible se lee como cualquier tienda, pero queda dicho: el
      // 2026-12-13 un error de programa aquí dejó a Andes sin su buscador ni
      // su sesión, y sólo se vio porque la respuesta salió ilegible.
      _trace('sonda de ${_tracePlace(target.origin)} ilegible: '
          '${error.runtimeType}');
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
      final known = probe;
      Future<SupplierStoreBrowserReading> ask(String phrase) =>
          known != null && adapter != null && _isPortalTable(known)
              ? _readPortalTable(page, target, known, adapter, phrase, account)
              : _readStore(page, target, probe, phrase, account);
      final spent = Stopwatch()..start();
      var reading = await ask(query);
      // Con un nombre que no se alcanzó a preguntar, o que el sitio no dejó
      // leer, no se sabe si lo tiene: «no tiene» pide haberle preguntado por
      // cada uno. Medido el 2026-12-14: un sitio frenó la segunda pregunta y
      // la lectura decía «no tiene rotores».
      SupplierStoreBrowserReading? unsure;
      for (final name in otherNames) {
        if (!_mayHaveAnotherName(reading)) break;
        if (spent.elapsed > _otherNamesUntil) {
          unsure ??= const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
          );
          break;
        }
        _trace('  con otro nombre: «$name»');
        final other = await ask(name);
        _trace('  con «$name»: ${other.status.name}');
        if (other.offers.any((offer) => !offer.partial) ||
            (reading.offers.isEmpty && other.offers.isNotEmpty)) {
          reading = other;
        } else if (other.status != SupplierStoreBrowserStatus.ok &&
            other.status != SupplierStoreBrowserStatus.noMatches) {
          unsure ??= other;
        }
      }
      if (reading.status == SupplierStoreBrowserStatus.noMatches &&
          unsure != null) {
        reading = unsure;
      }
      // Con cuenta del taller, el precio viaja con de quién es. Y si se leyó
      // con la sesión, con la base medida para ese portal (neto o con IVA)
      // donde la página no la dice.
      if (!target.hasAccount) return reading;
      final withSession = reading.withAccountSession(account.session);
      final note = probe?.storeReading?.accountPriceNote;
      return note != null &&
              account.session == SupplierAccountSession.signedIn &&
              _probeSiteIs(probe!, target.origin)
          ? withSession.withDefaultPriceNote(note)
          : withSession;
    } on TimeoutException {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreachable,
      );
    } finally {
      await page.close();
    }
  }

  /// Hasta cuándo se empieza a preguntar con otro nombre: cada uno es otra
  /// vuelta por la tienda, y el asistente espera 40 segundos.
  static const Duration _otherNamesUntil = Duration(seconds: 20);

  /// Lo pedido no está con ese nombre, o sólo hay parecidos. Un ingreso, una
  /// protección o un sitio caído contestan lo mismo con cualquiera.
  static bool _mayHaveAnotherName(SupplierStoreBrowserReading reading) =>
      switch (reading.status) {
        SupplierStoreBrowserStatus.noMatches ||
        SupplierStoreBrowserStatus.unreadable =>
          true,
        SupplierStoreBrowserStatus.ok =>
          reading.offers.every((offer) => offer.partial),
        _ => false,
      };

  // ── 1. El portal configurado: su tabla de resultados ────────────────────

  Future<SupplierStoreBrowserReading> _readPortalTable(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe probe,
    SupplierNeedPortalAdapter adapter,
    String query,
    _AccountTrack account,
  ) async {
    final wordSearch = adapter.wordSearch;
    final searches = _portalSearches(probe, adapter, query);
    if (searches.isEmpty) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    final schema = jsonEncode(<String, dynamic>{
      ...adapter.resultSchema.toProbeJson(),
      // Lo que este buscador muestra cuando no trajo nada, además de su «sin
      // resultados» declarado. Sólo acá: en una enumeración de catálogo una
      // página de error no es el fin del nodo.
      'noResultPhrases': <String>[
        ...adapter.resultSchema.noResultPhrases,
        ...?wordSearch?.emptyPhrases,
      ],
    });
    final prefixOnly = wordSearch?.prefixOnly == true;
    // La codificación en que el portal espera lo buscado.
    final Encoding encoding = wordSearch?.latin1Terms == true ? latin1 : utf8;
    final pageParameter = wordSearch?.pageParameter;
    final pageSize = wordSearch?.pageSize;
    final near = <SupplierStoreBrowserOffer>[];
    var answered = false;
    var sawRows = false;
    var cutShort = false;
    // Una vez por lectura, aunque se pregunte con varios nombres: insistir con
    // una clave que no entra puede bloquear la cuenta.
    var recoveryTried = account.signInTried;
    var keptAlive = false;
    var loads = 0;

    searching:
    for (final search in searches) {
      final firstUrl = probe.urlForNeedQuery(search.term, encoding: encoding);
      if (firstUrl == null) break;
      final rows = <SupplierStoreBrowserOffer>[];
      var ranked = const <SupplierStoreBrowserOffer>[];
      var unread = false;
      var pageNo = 1;
      while (true) {
        if (loads >= _portalMaxLoads) {
          // Se acabaron las cargas de esta lectura con algo sin mirar.
          if (pageNo == 1) {
            cutShort = true;
            break searching;
          }
          unread = true;
          break;
        }
        final url = pageNo == 1 || pageParameter == null
            ? firstUrl
            : _portalPageUrl(firstUrl, pageParameter, pageNo);
        page.takeAlert();
        await page.load(url);
        loads += 1;
        final answer = await _portalAnswer(
          page,
          search.term,
          schema,
          probe,
          adapter,
        );
        if (answer == null) {
          _trace('portal «${search.term}»: la página no entregó informe');
          // Una página siguiente que no se pudo leer deja la búsqueda a
          // medias: lo leído antes no alcanza para decir «no tiene».
          unread = pageNo > 1;
          break;
        }
        final report = answer.report;
        _tracePortalReport(
          search.term,
          pageNo,
          report,
          expired: answer.expired,
        );
        if (answer.expired) {
          // Una recuperación, una vez. La misma página se pide de nuevo.
          if (!recoveryTried && target.mayRecoverSession) {
            recoveryTried = true;
            final recovered =
                await _recoverSession(page, target, probe.sessionLoginUrl);
            if (recovered.submitted) {
              account.signInTried = true;
              loads -= 1;
              continue;
            }
          }
          account.sawLoginWall();
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.loginRequired,
          );
        }
        final results = report['results'];
        final found = <SupplierStoreBrowserOffer>[
          if (results is List)
            for (final row in results.whereType<Map>())
              if (_portalRowOffer(row, adapter.resultSchema.priceBasis)
                  case final offer?)
                offer,
        ];
        final saidNothing = report['noResults'] == true ||
            _saysNoResults(answer.alert, adapter.resultSchema.noResultPhrases);
        if (found.isNotEmpty || saidNothing) {
          answered = true;
          // La tabla de un portal sólo se ve con la sesión iniciada.
          account.session = SupplierAccountSession.signedIn;
          // Una respuesta con sesión: se mantiene viva mientras la app siga
          // abierta, igual que tras un ingreso en la pestaña visible.
          if (!keptAlive) {
            keptAlive = true;
            _keepSessionAlive(target.supplierId, firstUrl);
          }
        }
        if (found.isEmpty) break;
        sawRows = true;
        rows.addAll(found);
        ranked = rankSupplierStoreOffers(rows, search.rankQuery);
        // Otra página sólo si el portal dice cómo se piden y ésta vino llena.
        if (pageParameter == null ||
            pageSize == null ||
            found.length < pageSize) {
          break;
        }
        // Con lo pedido ya encontrado, unas pocas páginas bastan; mientras
        // sólo haya parecidos o nada, se sigue hasta agotar las cargas.
        if (ranked.any((offer) => !offer.partial) &&
            pageNo >= _portalPagesWithAnAnswer) {
          break;
        }
        pageNo += 1;
      }
      if (rows.isEmpty) continue;
      if (ranked.any((offer) => !offer.partial)) {
        return SupplierStoreBrowserReading.read(
          method: SupplierStoreBrowserMethod.portalTable,
          offers: ranked,
        );
      }
      // El nombre configurado del portal trajo otra cosa: se busca como se
      // preguntó, sin ofrecer eso como «lo más cercano».
      if (search.named) continue;
      if (ranked.isNotEmpty) {
        near.addAll(ranked);
        // En un buscador por comienzo, un comienzo más corto trae lo mismo
        // y más: no hay nada mejor que buscar.
        if (prefixOnly) break;
        continue;
      }
      if (unread) {
        cutShort = true;
        continue;
      }
      // Leído entero y nada calza. Si el comienzo buscado ya era específico
      // (dos palabras o más), eso es lo que el portal tiene con ese nombre:
      // viaja como lo más cercano, y la identidad la juzga el asistente.
      if (prefixOnly && search.term.contains(' ')) {
        near.addAll(<SupplierStoreBrowserOffer>[
          for (final offer in rows) offer.copyWith(partial: true),
        ]);
        break;
      }
    }
    if (near.isNotEmpty) {
      return SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.portalTable,
        offers: prefixOnly
            ? _nearestOffers(near)
            : rankSupplierStoreOffers(near, query),
      );
    }
    // Quedó algo sin mirar y nada de lo leído calza: no se sabe. Decir «no
    // tiene» con el catálogo a medio leer es inventar.
    if (cutShort) {
      return const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    if (answered) {
      // Ninguna búsqueda trajo filas, y en este portal «nada empieza así» se
      // ve igual que una falla suya: una palabra que siempre trae filas las
      // separa. Si tampoco contesta, no se sabe nada.
      final control = wordSearch?.controlTerm;
      if (!sawRows && control != null) {
        final controlUrl = probe.urlForNeedQuery(control, encoding: encoding);
        var works = false;
        if (controlUrl != null) {
          page.takeAlert();
          await page.load(controlUrl);
          final answer =
              await _portalAnswer(page, control, schema, probe, adapter);
          final results = answer?.report['results'];
          works = answer != null &&
              !answer.expired &&
              results is List &&
              results.isNotEmpty;
          _trace('portal: la palabra de control «$control» '
              '${works ? 'trae filas' : 'tampoco contesta'}');
        }
        if (!works) {
          account.session = null;
          return const SupplierStoreBrowserReading.failed(
            SupplierStoreBrowserStatus.unreadable,
          );
        }
      }
      return SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.portalTable,
        offers: const <SupplierStoreBrowserOffer>[],
      );
    }
    return const SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.unreadable,
    );
  }

  /// Cuántas páginas de resultados se cargan por lectura, entre todas las
  /// búsquedas: cada una cuesta cerca de un segundo, y la respuesta del
  /// asistente espera.
  static const int _portalMaxLoads = 12;

  /// Cuántas páginas se recorren de una búsqueda que ya trajo lo pedido. Con
  /// sólo parecidos, o nada todavía, se sigue hasta agotar las cargas.
  static const int _portalPagesWithAnAnswer = 5;

  /// Qué buscar en el portal y contra qué comparar lo que vuelva.
  List<({String term, String rankQuery, bool named})> _portalSearches(
    SupplierPortalProbe probe,
    SupplierNeedPortalAdapter adapter,
    String query,
  ) {
    final wordSearch = adapter.wordSearch;
    if (wordSearch == null || !wordSearch.prefixOnly) {
      return <({String term, String rankQuery, bool named})>[
        for (final term in supplierPortalSearchTerms(
          query,
          termLimit: probe.needSearchTermLimit,
        ))
          (term: term, rankQuery: query, named: false),
      ];
    }
    // Un buscador que sólo encuentra el comienzo del nombre: primero como el
    // portal nombra el objeto, después el comienzo de la frase.
    final limit = wordSearch.maxTermLength ?? probe.needSearchTermLimit;
    final searches = <({String term, String rankQuery, bool named})>[];
    void add(String term, String rankQuery, {required bool named}) {
      if (term.length < 2 || term.length > limit) return;
      if (searches.any((known) => known.term == term)) return;
      searches.add((term: term, rankQuery: rankQuery, named: named));
    }

    final families = <SupplierNeedPortalFamilyAdapter>[
      ...adapter.families.values,
      ...adapter.categories.values,
    ];
    for (final named in supplierPortalConfiguredNames(
        query, <({List<String> identityTerms, List<String> searchTerms})>[
      for (final family in families)
        (identityTerms: family.identityTerms, searchTerms: family.searchTerms),
    ])) {
      add(named.term, named.rankQuery, named: true);
    }
    for (final term in supplierPortalPrefixTerms(
      query,
      termLimit: limit,
      enyeFirst: wordSearch.latin1Terms,
    )) {
      add(term, query, named: false);
    }
    return searches;
  }

  /// La misma búsqueda en otra página de resultados.
  String _portalPageUrl(String url, String parameter, int pageNo) {
    final pattern = RegExp('([?&]${RegExp.escape(parameter)}=)[^&#]*');
    if (pattern.hasMatch(url)) {
      return url.replaceFirstMapped(pattern, (match) => '${match[1]}$pageNo');
    }
    return '$url${url.contains('?') ? '&' : '?'}$parameter=$pageNo';
  }

  /// Lo más cercano que se encontró, sin repetir y dentro del tope.
  List<SupplierStoreBrowserOffer> _nearestOffers(
    List<SupplierStoreBrowserOffer> offers,
  ) {
    final seen = <String>{};
    final kept = <SupplierStoreBrowserOffer>[
      for (final offer in offers)
        if (seen.add('${offer.sku}|${offer.name}|${offer.price}')) offer,
    ];
    return kept.length > SupplierStoreBrowserReading.maxOffers
        ? kept.sublist(0, SupplierStoreBrowserReading.maxOffers)
        : kept;
  }

  /// Lo que la página de resultados dice, apenas lo dice.
  ///
  /// Un portal de marcos termina de dibujarse después de la carga principal:
  /// se mira al tiro y, si todavía no hay filas, aviso ni muro de ingreso, se
  /// vuelve a mirar hasta agotar la espera. Medido en RBX el 2026-12-13: sus
  /// marcos ya están completos al terminar la carga, y esperar fijo 2,2 s en
  /// cada página era más de la mitad del tiempo de la lectura.
  Future<({Map<String, dynamic> report, bool expired, String? alert})?>
      _portalAnswer(
    SupplierStorePage page,
    String term,
    String schema,
    SupplierPortalProbe probe,
    SupplierNeedPortalAdapter adapter,
  ) async {
    const step = Duration(milliseconds: 350);
    var waited = Duration.zero;
    String? alert;
    String? lastSaid;
    while (true) {
      final report = await _probeReport(
        page,
        'search(${jsonEncode(term)},$schema,60)',
      );
      alert ??= page.takeAlert();
      final settled = waited >= _portalSettle;
      if (report != null) {
        final expired = supplierNeedPortalSessionExpired(
          sourceUrl: report['url']?.toString() ?? '',
          report: report,
          loggedOutPattern: probe.loggedOutPattern,
          sessionErrorPattern: adapter.sessionErrorPattern,
        );
        final rows = report['results'];
        if (settled || alert != null || (rows is List && rows.isNotEmpty)) {
          return (report: report, expired: expired, alert: alert);
        }
        // Un «no hay» o un muro de ingreso se creen a la segunda mirada
        // igual: un marco a medio cargar puede parecer cualquiera de los dos,
        // y creerle al primero es enviar la clave o decir «no tiene» de más.
        final said = expired
            ? 'expired'
            : report['noResults'] == true
                ? 'empty'
                : null;
        if (said != null && said == lastSaid) {
          return (report: report, expired: expired, alert: alert);
        }
        lastSaid = said;
      } else if (settled) {
        return null;
      }
      await page.settle(step);
      waited += step;
    }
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

  /// Rastro de diagnóstico, sólo en modo de prueba. Nunca lleva una clave,
  /// un valor de campo ni una cookie: direcciones sin su consulta, conteos y
  /// un trozo del texto visible con los dígitos tapados.
  void _trace(String message) {
    if (kDebugMode) debugPrint('🛒 $message');
  }

  String _tracePlace(Object? url) {
    final parsed = Uri.tryParse(url?.toString() ?? '');
    if (parsed == null || parsed.host.isEmpty) return '(sin dirección)';
    return '${parsed.scheme}://${parsed.host}${parsed.path}';
  }

  void _tracePortalReport(
    String term,
    int pageNo,
    Map<String, dynamic> report, {
    required bool expired,
  }) {
    if (!kDebugMode) return;
    final rows = report['results'];
    final frames = report['frameUrls'];
    _trace('portal «$term» pág. $pageNo → ${_tracePlace(report['url'])} · '
        'marcos ${report['frameCount']} · '
        'filas ${rows is List ? rows.length : 0} · '
        'sin resultados ${report['noResults'] == true} · '
        'sesión vencida $expired');
    if (rows is! List || rows.isEmpty) {
      if (frames is List && frames.length > 1) {
        _trace('  marcos: ${frames.map(_tracePlace).join(' | ')}');
      }
      final sample = (report['bodySample']?.toString() ?? '')
          .replaceAll(RegExp(r'\d'), '#')
          .replaceAll(RegExp(r'\s+'), ' ');
      _trace('  texto: '
          '${sample.length > 260 ? sample.substring(0, 260) : sample}');
    }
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
    // Una vez por lectura, aunque se pregunte con varios nombres: insistir con
    // una clave que no entra puede bloquear la cuenta.
    var recoveryTried = account.signInTried;
    // Dos vueltas como máximo: la segunda sólo después de un ingreso.
    for (var attempt = 0; attempt < 2; attempt += 1) {
      await page.load('${target.origin}/');
      final answered = page.lastHttpStatus ?? 200;
      if (answered >= 500) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.siteDown,
        );
      }
      await page.settle(_pageSettle);
      var detected = await _readerCall(page, 'detect()');
      // Un desafío también contesta «prohibido», y después deja pasar.
      final refused =
          answered >= 400 && answered != 404 && detected?['challenge'] != true;
      // Una protección que se resuelve sola necesita unos segundos; una que
      // pide a una persona no se va a ir.
      for (var wait = 0;
          detected?['challenge'] == true && wait < 4;
          wait += 1) {
        await page.settle(const Duration(seconds: 2));
        detected = await _readerCall(page, 'detect()');
      }
      // Una página que su tema todavía esconde se vuelve a mirar: en una
      // ventana que nadie mira puede tardar en mostrarse.
      for (var wait = 0;
          detected?['revealed'] == false &&
              detected?['challenge'] != true &&
              wait < _hiddenPageLooks;
          wait += 1) {
        await page.settle(_pageSettle);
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
      // Una portada que contesta con un error y no trae ni ingreso, ni
      // buscador, ni tienda: insistir llegaba a lo mismo 50 segundos después,
      // cuando el asistente ya había dicho «se está revisando» (2026-12-14). Un
      // 404 no cuenta: hay portales sin portada que viven en su propia ruta.
      if (detected['maintenance'] == true ||
          (refused && _nothingToRead(detected))) {
        return const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.siteDown,
        );
      }

      _trace('tienda ${_tracePlace(target.origin)} · vuelta $attempt · '
          'sesión ${detected['session']} · '
          'plataformas ${detected['platforms']} · '
          'ingreso ${_tracePlace(detected['loginUrl'])} · '
          'a la vista ${detected['revealed'] != false}');

      // Donde el taller compra con cuenta, se entra antes de leer: sin la
      // sesión la tienda muestra el precio público. Una vez, con la clave
      // guardada y en el ingreso del mismo sitio.
      //
      // Salvo donde la portada es el ingreso y lo muestra con sesión y sin
      // ella: ahí no se sabe todavía, y lo dice la página de resultados.
      var sessionUnknown = false;
      if (target.hasAccount) {
        final declared = await _declaredSession(page, target, probe);
        final platforms = detected['platforms'];
        sessionUnknown = declared == null &&
            detected['sessionIsGuess'] == true &&
            (platforms is! List || platforms.isEmpty);
        if (!sessionUnknown) account.see(declared ?? detected['session']);
        if (account.session != SupplierAccountSession.signedIn &&
            !sessionUnknown &&
            !recoveryTried &&
            target.signInMayBeTried) {
          final loginUrl = probe?.sessionLoginUrl ??
              _sameSiteHttps(detected['loginUrl'], target.origin);
          if (loginUrl != null &&
              (await _recoverSession(page, target, loginUrl)).submitted) {
            recoveryTried = true;
            account.signInTried = true;
            // Sólo la portada, cargada de nuevo, dice si la sesión quedó.
            account.session = null;
            continue;
          }
        }
      }
      var wallHasForm = false;

      var needsLogin = false;
      for (final kind in _apiOrder(target, probe, detected)) {
        final answer = await _readApi(page, kind, query);
        final outcome = answer?['outcome'];
        _trace('  conexión $kind: $outcome');
        if (outcome == 'read') {
          // Lo que la tienda encontró con la frase tal cual: esa búsqueda la
          // hizo ella, y la identidad la juzga el asistente.
          var offers = _offers(answer?['offers']);
          if (offers.isEmpty) {
            // Otras formas de pedirlo. Lo que vuelve de ellas se filtra por la
            // frase pedida: una búsqueda más ancha trae de todo.
            var nearest = const <SupplierStoreBrowserOffer>[];
            for (final variant in supplierStoreQueryVariants(query)) {
              final more =
                  await _readApi(page, kind, variant, most: _wholeApiList);
              final listed = _offers(more?['offers']);
              _trace('  conexión $kind con «$variant»: ${more?['outcome']} · '
                  '${listed.length} ofertas');
              if (more?['outcome'] != 'read') continue;
              final ranked = rankSupplierStoreOffers(listed, query);
              if (ranked.any((offer) => !offer.partial)) {
                offers = ranked;
                break;
              }
              if (nearest.isEmpty) nearest = ranked;
            }
            if (offers.isEmpty) offers = nearest;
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
          var pageUrl = searchUrl;
          var read = await _lookAtResults(page, pageUrl);
          // Un buscador que no entiende las tildes contesta una página sin
          // nada que leer (o un error): se pregunta una vez como la escribe
          // quien teclea sin ellas.
          final plain = supplierStorePlainQuery(query);
          if (plain != null && _saidNothing(read)) {
            final plainUrl = _searchUrl(target, probe, detected, plain);
            if (plainUrl != null && plainUrl != pageUrl) {
              _trace('  página ${_tracePlace(pageUrl)} sin nada que leer: '
                  'sin tildes');
              pageUrl = plainUrl;
              read = await _lookAtResults(page, pageUrl);
            }
          }
          if ((page.lastHttpStatus ?? 200) >= 500) {
            return const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.siteDown,
            );
          }
          if (read == null) return _unreadablePage(page);
          // La sesión que vale es la de la página de donde salen los precios.
          if (target.hasAccount) {
            account.see(
              await _declaredSession(page, target, probe) ?? read['session'],
            );
          }
          final offers = _offers(read['offers']);
          final method = read['method'];
          _trace('  página ${_tracePlace(pageUrl)}: $method · '
              '${offers.length} ofertas · sesión ${read['session']} · '
              'sin resultados ${read['noResults'] == true} · '
              'pide ingreso ${_asksToSignIn(read)}');
          // La portada no lo decía y los resultados tampoco muestran la
          // cuenta: se entra y se leen de nuevo, para no dar por suyo un
          // precio público.
          if (sessionUnknown &&
              account.session != SupplierAccountSession.signedIn &&
              !_asksToSignIn(read) &&
              !recoveryTried &&
              target.signInMayBeTried) {
            recoveryTried = true;
            if (await _signIn(page, target, probe, detected, account)) {
              account.signInTried = true;
              account.session = null;
              continue;
            }
            account.session ??= SupplierAccountSession.signedOut;
          }
          final ranked = rankSupplierStoreOffers(offers, query);
          if (ranked.isNotEmpty &&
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
              offers: ranked,
            );
          }
          // Trajo cosas y ninguna es lo pedido: puede que el buscador haya
          // contestado con otra cosa, o que lo visto no sean los resultados
          // sino el carro y la cabecera. Medido el 2026-12-14 en una tienda
          // con 124 pastillas: «pastilla freno» salía «no tiene». Se pregunta
          // más ancho antes de decirlo.
          if (offers.isNotEmpty ||
              read['noResults'] == true ||
              !_asksToSignIn(read)) {
            final wider = await _askOtherWays(
              page,
              query,
              asked: pageUrl,
              saidNone: offers.isNotEmpty || read['noResults'] == true,
              urlFor: (words) => _searchUrl(target, probe, detected!, words),
            );
            if (wider.status != SupplierStoreBrowserStatus.unreadable) {
              await _keepAliveAfterLogin(
                page,
                target,
                loggedIn: attempt > 0 &&
                    account.session != SupplierAccountSession.signInFailed,
              );
            }
            return wider;
          }
          needsLogin = true;
          wallHasForm = read['hasLoginForm'] == true;
        }
      }

      // Pide iniciar sesión: una recuperación, una vez, y se vuelve a leer.
      if (recoveryTried || !target.mayRecoverSession) break;
      recoveryTried = true;
      if (!await _signIn(
        page,
        target,
        probe,
        detected,
        account,
        wallHasForm: wallHasForm,
      )) {
        break;
      }
      account.signInTried = true;
    }
    account.sawLoginWall();
    return SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.loginRequired,
      // Con la clave guardada y sin encontrar dónde usarla, queda la muestra
      // de la página: de otra forma no se sabe qué vio ese computador.
      pageSample: account.loginFormMissing ? await _pageSample(page) : null,
    );
  }

  /// Cuántas veces más se mira una página que su tema todavía esconde.
  static const int _hiddenPageLooks = 2;

  /// Inicia sesión con la clave guardada, donde este sitio tenga el
  /// formulario: el ingreso configurado, la página que lo pide si lo trae, el
  /// que delata la portada, y la portada misma.
  ///
  /// Un muro no siempre trae el formulario. Medido el 2026-12-14: el buscador
  /// de un portal contesta «Usuario no está autenticado» y el ingreso está
  /// sólo en la portada; la lectura terminaba en «hay que iniciar sesión» con
  /// la clave guardada y sin usarla.
  Future<bool> _signIn(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    Map<String, dynamic> detected,
    _AccountTrack account, {
    bool wallHasForm = false,
  }) async {
    final places = <String?>{
      probe?.sessionLoginUrl,
      if (wallHasForm) await _httpsUrl(page),
      _sameSiteHttps(detected['loginUrl'], target.origin),
      '${target.origin}/',
    };
    for (final place in places.whereType<String>()) {
      final result = await _recoverSession(page, target, place);
      if (result.submitted) return true;
      // Sólo se sigue buscando donde no había formulario: uno que pide un
      // código, o una clave que no está, no cambia en otra página.
      if (result.status !=
          SupplierPortalSessionRecoveryStatus.loginPageUnavailable) {
        return false;
      }
    }
    account.loginFormMissing = true;
    return false;
  }

  /// La portada no ofrece por dónde leer.
  static bool _nothingToRead(Map<String, dynamic> detected) {
    final platforms = detected['platforms'];
    return (platforms is! List || platforms.isEmpty) &&
        detected['search'] == null &&
        detected['loginUrl'] == null &&
        detected['hasLoginForm'] != true;
  }

  /// Carga una página de resultados y la mira hasta cuatro veces: una tienda
  /// que se dibuja con JavaScript tarda en mostrarlos. Null si no contestó
  /// (un error del servidor) o no se pudo mirar.
  Future<Map<String, dynamic>?> _lookAtResults(
    SupplierStorePage page,
    String url,
  ) async {
    await page.load(url);
    if ((page.lastHttpStatus ?? 200) >= 500) return null;
    Map<String, dynamic>? read;
    for (var look = 0; look < 4; look += 1) {
      await page.settle(_pageSettle);
      read = await _readerCall(page, 'readPage()');
      if (read == null) continue;
      if (_offers(read['offers']).isNotEmpty ||
          read['noResults'] == true ||
          read['asksToSignIn'] == true ||
          // Mientras el tema la esconde no se sabe cuál formulario se ve.
          (read['revealed'] != false && _asksToSignIn(read))) {
        break;
      }
    }
    return read;
  }

  /// Cuántas páginas de una lista se miran. Medido el 2026-12-14: un mayorista
  /// reparte sus 43 productos de «cadena» en cuatro páginas de doce.
  static const int _mostListPages = 5;

  /// Una lista de resultados con las páginas que le siguen. Si después de
  /// [_mostListPages] todavía continúa, o una página no llegó, `more` queda en
  /// verdadero: lo leído es una parte.
  Future<Map<String, dynamic>?> _lookAtWholeList(
    SupplierStorePage page,
    String url,
  ) async {
    final first = await _lookAtResults(page, url);
    if (first == null || first['more'] != true) return first;
    final offers = <Object?>[...?first['offers'] as List?];
    var last = first;
    for (var count = 1; count < _mostListPages; count += 1) {
      final step = await _readerCall(page, 'nextPage()');
      final nextUrl = step?['url'];
      Map<String, dynamic>? read;
      if (nextUrl is String && _sameSite(nextUrl, url)) {
        read = await _lookAtResults(page, nextUrl);
      } else if (step?['clicked'] == true) {
        // La misma dirección con otros productos: se espera a que cambien.
        for (var look = 0; look < 4; look += 1) {
          await page.settle(_pageSettle);
          read = await _readerCall(page, 'readPage()');
          if (read != null && !_sameOffers(read, last)) break;
          read = null;
        }
      }
      if (read == null || _offers(read['offers']).isEmpty) break;
      offers.addAll(read['offers'] as List);
      last = read;
      if (read['more'] != true) {
        return <String, dynamic>{...first, 'offers': offers, 'more': false};
      }
    }
    return <String, dynamic>{...first, 'offers': offers, 'more': true};
  }

  bool _sameOffers(Map<String, dynamic> left, Map<String, dynamic> right) =>
      jsonEncode(left['offers']) == jsonEncode(right['offers']);

  /// Lo que la tienda tiene cuando la frase tal cual no trajo nada.
  ///
  /// Se le pide la palabra sola («camara»), con todas sus páginas, y lo que
  /// vuelve se compara con la frase pedida. Si esa lista es más larga de lo que
  /// se mira, se prueban frases más angostas; si no hay ninguna, otra palabra
  /// de la frase ([supplierStorePageVariants]).
  ///
  /// **«No tiene» pide una prueba:** la lista completa de la palabra sola,
  /// leída y sin lo pedido; o que la tienda haya dicho con palabras que no hay
  /// ([saidNone]) en cada forma en que se le preguntó. Una página vacía y
  /// callada, una que no se entendió o una lista a medias no prueban nada: la
  /// lectura es ilegible.
  Future<SupplierStoreBrowserReading> _askOtherWays(
    SupplierStorePage page,
    String query, {
    required String asked,
    required bool saidNone,
    required String? Function(String words) urlFor,
  }) async {
    final visited = <String>{asked};
    final variants = supplierStorePageVariants(query);
    ({String method, List<SupplierStoreBrowserOffer> offers})? nearest;
    SupplierStoreBrowserReading? unreadable;
    var tooLong = false;
    // La palabra sola cuya lista completa ya se leyó. Lo pedido la lleva en el
    // nombre, así que otra palabra no puede traerlo; otra forma de escribir la
    // misma («piñon» y «pinon») sí.
    String? ruledOut;
    for (final variant in <String>[
      ...variants.word,
      ...variants.narrower,
      if (variants.other case final other?) other,
    ]) {
      if (ruledOut != null
          ? supplierStockNormalized(variant) != ruledOut
          : !tooLong && variants.narrower.contains(variant)) {
        continue;
      }
      final url = urlFor(variant);
      if (url == null || !visited.add(url)) continue;
      final read = await _lookAtWholeList(page, url);
      final offers = _offers(read?['offers']);
      final method = read?['method'];
      final more = read?['more'] == true;
      _trace('  página «$variant»: $method · ${offers.length} ofertas · '
          'sigue $more · sin resultados ${read?['noResults'] == true}');
      if (offers.isEmpty ||
          method is! String ||
          !SupplierStoreBrowserMethod.all.contains(method)) {
        if (read?['noResults'] != true) {
          unreadable ??= await _unreadablePage(page);
        }
        continue;
      }
      final ranked = rankSupplierStoreOffers(offers, query);
      if (ranked.any((offer) => !offer.partial)) {
        return SupplierStoreBrowserReading.read(method: method, offers: ranked);
      }
      if (ranked.isNotEmpty) nearest ??= (method: method, offers: ranked);
      if (more) {
        tooLong = true;
        unreadable ??= const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreadable,
        );
      } else if (!variant.contains(' ')) {
        ruledOut = supplierStockNormalized(variant);
      }
    }
    if (nearest != null) {
      return SupplierStoreBrowserReading.read(
        method: nearest.method,
        offers: nearest.offers,
      );
    }
    if (ruledOut != null || (saidNone && unreadable == null)) {
      return SupplierStoreBrowserReading.read(
        method: SupplierStoreBrowserMethod.pageCards,
        offers: const <SupplierStoreBrowserOffer>[],
      );
    }
    return unreadable ?? await _unreadablePage(page);
  }

  /// Un muro de ingreso: el formulario a la vista, o una página que en vez de
  /// resultados dice que no hay sesión («Usuario no está autenticado»).
  bool _asksToSignIn(Map<String, dynamic> read) =>
      read['hasLoginForm'] == true || read['asksToSignIn'] == true;

  /// Una página de resultados que el lector no entendió, con la muestra de su
  /// armazón. La muestra es para arreglar el lector: si no sale, la lectura
  /// dice lo mismo.
  Future<SupplierStoreBrowserReading> _unreadablePage(
    SupplierStorePage page,
  ) async {
    return SupplierStoreBrowserReading.failed(
      SupplierStoreBrowserStatus.unreadable,
      pageSample: await _pageSample(page),
    );
  }

  Future<Map<String, Object?>?> _pageSample(SupplierStorePage page) async {
    try {
      return await _readerCall(page, 'samplePage()');
    } catch (_) {
      return null;
    }
  }

  /// Una página de resultados que no dijo nada: ni ofertas, ni «no hay», ni
  /// un muro de ingreso.
  bool _saidNothing(Map<String, dynamic>? read) =>
      read == null ||
      (_offers(read['offers']).isEmpty &&
          read['noResults'] != true &&
          !_asksToSignIn(read));

  /// Lo que dice de su sesión un sitio que la guarda en el almacenamiento
  /// local de la página (lo medido en su sonda, `store_reading.session`). Se
  /// pregunta sólo si la clave existe: su valor no sale de la página. Null
  /// cuando no hay nada medido para este sitio o la página no contesta.
  Future<String?> _declaredSession(
    SupplierStorePage page,
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
  ) async {
    final key = probe?.storeReading?.sessionLocalStorageKey;
    if (key == null || !_probeSiteIs(probe!, target.origin)) return null;
    final Object? answer;
    try {
      answer = await page.evaluate(
        '(function(){try{return window.localStorage.getItem('
        '${jsonEncode(key)})?"signed_in":"signed_out";}'
        'catch(e){return null;}})()',
      );
    } catch (_) {
      return null;
    }
    return answer == SupplierAccountSession.signedIn ||
            answer == SupplierAccountSession.signedOut
        ? answer as String
        : null;
  }

  /// Lo medido vale para el sitio donde se midió: el que dice la medición o,
  /// si no lo dice, el del buscador de la sonda. Otro sitio del mismo
  /// proveedor puede guardar la sesión de otra forma y mostrar otros precios.
  bool _probeSiteIs(SupplierPortalProbe probe, String origin) => _sameSite(
        probe.storeReading?.site ??
            probe.searchUrlTemplate.replaceAll('{code}', 'x'),
        origin,
      );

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
  /// ninguna, todas. Con [guess] en falso no se tantea.
  List<String> _apiOrder(
    SupplierStoreBrowserTarget target,
    SupplierPortalProbe? probe,
    Map<String, dynamic> detected, {
    bool guess = true,
  }) {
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
    if (order.isEmpty && guess) {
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

  /// Lo más que se le pide a la conexión de una tienda por búsqueda: una
  /// palabra sola («camara») tiene que traer la lista entera.
  static const int _wholeApiList = 100;

  Future<Map<String, dynamic>?> _readApi(
    SupplierStorePage page,
    String kind,
    String query, {
    int? most,
    bool byCode = false,
  }) async {
    await _injectReader(page);
    return SupplierPortalProbeService.decodeReport(
      await page.call(
        'return JSON.stringify('
        'await globalThis.__vinabikeStoreReader.readApi(kind, query, most'
        '${byCode ? ', true' : ''}));',
        <String, Object?>{'kind': kind, 'query': query, 'most': most},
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
  Future<SupplierPortalSessionRecoveryResult> _recoverSession(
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
      declaredLegacyTransport: _legacyTransport,
    );
    _trace('ingreso en ${_tracePlace(loginUrl)}: ${result.status.name}');
    return result;
  }
}

/// El estado y el sitio del documento que está de verdad en la página.
@visibleForTesting
const String supplierStoreDocumentStateScript =
    'document.readyState+" "+location.hostname';

/// Si lo que contestó [supplierStoreDocumentStateScript] es el documento de
/// [requested], leído hasta el final.
@visibleForTesting
bool supplierStoreDocumentIsReady(Object? answer, String requested) {
  // Con o sin «www.» es el mismo sitio: muchos saltan de uno al otro.
  String bare(String host) =>
      host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  final parts = answer?.toString().split(' ') ?? const <String>[];
  final wanted = bare(Uri.tryParse(requested)?.host ?? '');
  return parts.length == 2 &&
      (parts.first == 'interactive' || parts.first == 'complete') &&
      wanted.isNotEmpty &&
      bare(parts.last) == wanted;
}

/// Una carga que la página misma reemplazó por otra (un salto con JavaScript)
/// no es una falla. WebKit la dice «cancelada»; el de Android, «abortada».
@visibleForTesting
bool supplierStoreLoadWasReplaced(
  WebResourceErrorType type,
  String description,
) =>
    type == WebResourceErrorType.CANCELLED ||
    description.contains('ERR_ABORTED');

/// La página de verdad: un `HeadlessInAppWebView` con la misma sesión y las
/// mismas cookies que la pestaña visible —el almacén de datos del webview es
/// del proceso, y la app no usa modo incógnito—, sin ocupar pantalla.
class HeadlessSupplierStorePage implements SupplierStorePage {
  HeadlessSupplierStorePage._(this._webView);

  static const Duration _loadTimeout = Duration(seconds: 25);

  /// Cuánto se espera la carga completa antes de mirar si el documento ya
  /// sirve. Un sitio que nunca termina de cargar (un recurso de terceros que
  /// no contesta, un sitio Wix que espera dibujarse) igual puede tener su
  /// documento listo: medido el 2026-12-13, una tienda Wix contestaba en
  /// 0,2 s y su carga completa no terminaba nunca, y la lectura salía «no
  /// contestó» a los 25 s.
  static const Duration _loadSoftTimeout = Duration(seconds: 10);
  static const Duration _callTimeout = Duration(seconds: 14);

  final HeadlessInAppWebView _webView;
  Completer<void>? _loaded;
  int? _httpStatus;
  bool _loadFailed = false;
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
      onReceivedError: (_, request, error) {
        if (!(request.isForMainFrame ?? true)) return;
        if (!supplierStoreLoadWasReplaced(error.type, error.description)) {
          page._loadFailed = true;
        }
        finish();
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
    _loadFailed = false;
    await _controller.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    try {
      await pending.future.timeout(_loadSoftTimeout);
      // Una carga que falló deja a la vista la página anterior: leerla sería
      // contestar con otra cosa.
      if (_loadFailed && !await _documentReady(url)) {
        throw TimeoutException('El sitio no abrió');
      }
      return;
    } on TimeoutException {
      if (_loadFailed) rethrow;
      if (await _documentReady(url)) return;
    }
    try {
      await pending.future.timeout(_loadTimeout - _loadSoftTimeout);
      if (_loadFailed && !await _documentReady(url)) {
        throw TimeoutException('El sitio no abrió');
      }
    } on TimeoutException {
      if (_loadFailed) rethrow;
      if (await _documentReady(url)) return;
      rethrow;
    }
  }

  /// El documento pedido ya está armado (aunque falte algún recurso): el
  /// sitio pedido, y su HTML leído hasta el final. Se le pregunta al
  /// documento: `getUrl()` dice la dirección que se está pidiendo aunque
  /// todavía no haya contestado, y un sitio que no abría pasaba por listo con
  /// la página en blanco de antes (2026-12-14).
  Future<bool> _documentReady(String requested) async {
    try {
      final answer = await _controller
          .evaluateJavascript(source: supplierStoreDocumentStateScript)
          .timeout(const Duration(seconds: 3));
      return supplierStoreDocumentIsReady(answer, requested);
    } catch (_) {
      return false;
    }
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
