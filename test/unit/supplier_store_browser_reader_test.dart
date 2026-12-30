import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show WebResourceErrorType;
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/browser_supplier_credential_resolver.dart';
import 'package:vinabike_erp/shared/services/supplier_legacy_login_policy.dart';
import 'package:vinabike_erp/shared/services/supplier_need_portal_search.dart';
import 'package:vinabike_erp/shared/services/supplier_portal_navigation_queue.dart';
import 'package:vinabike_erp/shared/services/supplier_portal_reading.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reader.dart';
import 'package:vinabike_erp/shared/services/supplier_store_browser_reading.dart';

/// El recorrido del navegador sin ventana por la tienda o el portal de un
/// proveedor (R-81, 2026-12-13), con una página simulada: qué se carga, en
/// qué orden y qué estado sale de cada situación.

const _supplierId = '33333333-3333-4333-8333-333333333339';
const _origin = 'https://tienda.proveedor.cl';

const _target = SupplierStoreBrowserTarget(
  supplierId: _supplierId,
  supplierName: 'Proveedor',
  origin: _origin,
);

/// Una página que contesta lo que el guion diga para la dirección cargada.
class _FakePage implements SupplierStorePage {
  _FakePage({
    this.detect = const <String, Object?>{},
    this.api = const <String, Map<String, Object?>>{},
    this.pages = const <String, Map<String, Object?>>{},
    this.portal = const <String, Map<String, Object?>>{},
    this.httpStatus = const <String, int>{},
    this.loginCapability = 'no-login-form',
    this.capabilityAt = const <String, String>{},
    this.loadFails = false,
  });

  /// Lo que `detect()` dice de la portada. Con una lista, una respuesta por
  /// vez que se pregunta.
  Object detect;
  Map<String, Map<String, Object?>> api;
  Map<String, Map<String, Object?>> pages;
  Map<String, Map<String, Object?>> portal;
  Map<String, int> httpStatus;
  String loginCapability;

  /// Lo mismo, en la página que traiga otra cosa que [loginCapability].
  Map<String, String> capabilityAt;
  bool loadFails;

  final List<String> loads = <String>[];
  final List<String> apiCalls = <String>[];

  /// Las conexiones a las que se les pidió un código exacto.
  final List<String> byCode = <String>[];

  /// Cuántos productos se le pidieron a la conexión en cada llamada.
  final List<Object?> apiMost = <Object?>[];
  final List<String> submitted = <String>[];
  String? alert;

  /// El aviso que el portal muestra al cargar (`alert`).
  String? alertOnLoad;
  String _url = 'about:blank';
  int _detects = 0;
  bool closed = false;

  /// Lo que pasa después de enviar el ingreso.
  void Function(_FakePage page)? afterLogin;

  /// La muestra de la página no sale.
  bool sampleFails = false;

  /// Qué contesta `nextPage()` en cada página: la dirección que sigue, o la
  /// llave de [pages] que queda a la vista al apretar el control.
  final Map<String, ({String? url, String? shown})> next =
      <String, ({String? url, String? shown})>{};
  String? _shown;
  int nextAsks = 0;

  /// Lo que la página guarda en su almacenamiento local.
  final Map<String, String> localStorage = <String, String>{};

  /// Las claves del almacenamiento local por las que se preguntó.
  final List<String> storageAsks = <String>[];

  @override
  int? get lastHttpStatus => httpStatus[_url];

  @override
  Future<void> load(String url) async {
    loads.add(url);
    if (loadFails) throw TimeoutException('no cargó');
    _url = url;
    _shown = null;
    alert = alertOnLoad;
  }

  @override
  Future<String?> currentUrl() async => _url;

  @override
  Future<Object?> evaluate(String source) async {
    if (source.contains('__vinabikeStoreReader.detect()')) {
      final value = detect;
      final answer = value is List
          ? value[_detects < value.length ? _detects : value.length - 1]
          : value;
      _detects += 1;
      return jsonEncode(answer);
    }
    if (source.contains('__vinabikeStoreReader.readPage()')) {
      return jsonEncode(pages[_shown ?? _url] ?? const <String, Object?>{});
    }
    if (source.contains('__vinabikeStoreReader.nextPage()')) {
      nextAsks += 1;
      final step = next[_shown ?? _url];
      if (step == null) return jsonEncode(<String, Object?>{'end': true});
      if (step.url != null) {
        return jsonEncode(<String, Object?>{'url': step.url});
      }
      _shown = step.shown;
      return jsonEncode(<String, Object?>{'clicked': true});
    }
    if (source.contains('__vinabikeStoreReader.samplePage()')) {
      if (sampleFails) throw StateError('página cerrada');
      return jsonEncode(<String, Object?>{
        'path': Uri.parse(_url).path,
        'html': '<main>',
      });
    }
    if (source.contains('__vinabikeSupplierProbe.search(')) {
      final report = portal[_url];
      return report == null ? 'null' : jsonEncode(report);
    }
    if (source.contains("return 'insecure-action'")) {
      return capabilityAt[_url] ?? loginCapability;
    }
    final storage =
        RegExp(r'localStorage\.getItem\(("[^"]*")\)').firstMatch(source);
    if (storage != null) {
      final key = jsonDecode(storage.group(1)!) as String;
      storageAsks.add(key);
      return localStorage.containsKey(key) ? 'signed_in' : 'signed_out';
    }
    return null;
  }

  @override
  Future<Object?> call(String body, Map<String, Object?> arguments) async {
    final kind = arguments['kind']! as String;
    if (body.contains('query, most, true)')) byCode.add(kind);
    apiCalls.add('$kind:${arguments['query']}');
    apiMost.add(arguments['most']);
    return jsonEncode(
      api['$kind:${arguments['query']}'] ??
          api[kind] ??
          const <String, Object?>{'outcome': 'absent', 'offers': <Object?>[]},
    );
  }

  @override
  Future<Object?> submit(String source) async {
    submitted.add(source);
    afterLogin?.call(this);
    return 'filled-and-submitted';
  }

  @override
  Future<void> settle(Duration duration) async {}

  @override
  String? takeAlert() {
    final value = alert;
    alert = null;
    return value;
  }

  @override
  Future<void> close() async => closed = true;
}

Map<String, Object?> _detected({
  bool challenge = false,
  bool maintenance = false,
  bool hasLoginForm = false,
  List<String> platforms = const <String>[],
  Map<String, Object?>? search,
  String? session,
  bool sessionIsGuess = false,
  String? loginUrl,
  bool revealed = true,
}) =>
    <String, Object?>{
      'version': '1.1.0',
      'url': '$_origin/',
      'challenge': challenge,
      'maintenance': maintenance,
      'hasLoginForm': hasLoginForm,
      'platforms': platforms,
      'search': search,
      'session': session,
      'sessionIsGuess': sessionIsGuess,
      'loginUrl': loginUrl,
      'revealed': revealed,
    };

/// El mismo proveedor, donde el taller compra con cuenta.
const _accountTarget = SupplierStoreBrowserTarget(
  supplierId: _supplierId,
  supplierName: 'Proveedor',
  origin: _origin,
  hasAccount: true,
  signInMayBeTried: true,
);

const _chainSearch = '$_origin/buscar?tipo=producto&q=cadena+9v';

/// La página de resultados con una cadena, y la sesión que ella misma dice.
Map<String, Map<String, Object?>> _chainPage(num price, {String? session}) =>
    <String, Map<String, Object?>>{
      _chainSearch: <String, Object?>{
        'method': 'page_cards',
        'offers': <Object?>[_offer('Cadena 9v KMC', price: price)],
        'noResults': false,
        'hasLoginForm': false,
        'session': session,
      },
    };

Map<String, Object?> _offer(String name, {num? price, bool? inStock}) =>
    <String, Object?>{
      'name': name,
      'sku': null,
      'price': price,
      'currency': price == null ? null : 'CLP',
      'inStock': inStock,
      'quantity': null,
      'url': null,
    };

const _searchForm = <String, Object?>{
  'action': '$_origin/buscar',
  'param': 'q',
  'extra': <String, Object?>{'tipo': 'producto'},
};

BrowserSupplierCredential _credential() => BrowserSupplierCredential(
      tenantId: 'tenant-1',
      supplierId: _supplierId,
      credentialKey: 'default',
      origin: _origin,
      username: 'comprador@example.com',
      password: 'clave-de-prueba',
      updatedAt: DateTime.utc(2026, 12, 13),
    );

SupplierStoreBrowserReader _reader(
  _FakePage page, {
  SupplierPortalProbe? probe,
  bool withCredential = false,
  List<String>? keptAlive,
  List<String>? credentialAsks,
  SupplierLegacyLoginTransport? legacyTransport,
}) =>
    SupplierStoreBrowserReader(
      openPage: () async => page,
      portalProbe: (_) async => probe,
      credentialResolver: withCredential
          ? ({required supplierId, required origin}) async {
              credentialAsks?.add('$supplierId|$origin');
              return _credential();
            }
          : null,
      legacyTransport:
          legacyTransport == null ? null : (_) async => legacyTransport,
      navigationQueue: SupplierPortalNavigationQueue(),
      keepSessionAlive: (supplierId, url) => keptAlive?.add(url),
      loadAsset: (asset) async => '/* $asset */',
      portalSettle: Duration.zero,
      pageSettle: Duration.zero,
      betweenPages: Duration.zero,
    );

/// La sonda de un portal mayorista con su tabla de resultados, como la de RBX:
/// buscador de 15 letras y sin conexión de plataforma.
SupplierPortalProbe _portalProbe() => SupplierPortalProbe(
      searchUrlTemplate: 'http://portal.cl/cod.asp?c={code}',
      sessionLoginUrl: '$_origin/login/',
      needSearchUrlTemplate: 'http://portal.cl/catalogo.asp?q={query}',
      needSearchTermLimit: 15,
      loggedOutPattern: 'INGRESA CON TUS DATOS',
      needSearchAdapter: SupplierNeedPortalAdapter.fromJson(<String, dynamic>{
        'version': 1,
        'generic_family_search': true,
        'result_schema': <String, dynamic>{
          'columns': <String, dynamic>{
            'code': <String>['Código'],
            'name': <String>['Descripción'],
            'brand': <String>['Marca'],
            'price': <String>['Valor'],
          },
          'no_result_phrases': <String>['No hay ningún producto que mostrar'],
          // Comprobado contra lo pagado: el portal muestra precios netos.
          'price_basis': 'net',
        },
      }),
    );

Map<String, Object?> _portalReport(
  List<Map<String, Object?>> rows, {
  bool loggedOut = false,
  bool noResults = false,
}) =>
    <String, Object?>{
      'url': 'http://portal.cl/catalogo.asp',
      'session': <String, Object?>{
        'hasPasswordField': loggedOut,
        'hasEmptySessionLabel': false,
        'phrases': <String>[],
      },
      'results': rows,
      'noResults': noResults,
      'bodySample': '',
    };

Map<String, Object?> _row(String code, String name, {num? price}) =>
    <String, Object?>{
      'code': code,
      'name': name,
      'brand': 'NECO',
      'priceNet': price,
      'rowText': '$code $name',
    };

void main() {
  group('una tienda con la conexión de su plataforma', () {
    test('se lee por esa conexión, desde su propia página', () async {
      final page = _FakePage(
        detect: _detected(platforms: <String>['woocommerce_store_api']),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[
              _offer('CAMARA 29X1.75', price: 2877, inStock: true),
            ],
          },
        },
      );
      final keptAlive = <String>[];
      final reading =
          await _reader(page, keptAlive: keptAlive).read(_target, 'camara 29');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.method, 'woocommerce_store_api');
      expect(reading.offers.single.name, 'CAMARA 29X1.75');
      expect(page.loads, <String>['$_origin/']);
      expect(page.apiCalls, <String>['woocommerce_store_api:camara 29']);
      expect(page.closed, isTrue);
      // Una tienda pública no tiene sesión que cuidar.
      expect(keptAlive, isEmpty);
    });

    test('si la frase entera no trae nada, prueba sin las medidas', () async {
      final page = _FakePage(
        detect: _detected(platforms: <String>['shopify_storefront']),
        api: <String, Map<String, Object?>>{
          'shopify_storefront:motor sellado 118': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
          'shopify_storefront:motor sellado': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[_offer('Motor sellado 68/118mm', price: 8990)],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'motor sellado 118');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(page.apiCalls, <String>[
        'shopify_storefront:motor sellado 118',
        'shopify_storefront:motor 118',
        'shopify_storefront:motor sellado',
      ]);
      // La frase tal cual pide los primeros; lo más ancho, la lista entera.
      expect(page.apiMost, <Object?>[null, 100, 100]);
    });

    test('un parecido no termina la búsqueda: lo pedido viene más ancho',
        () async {
      // «camara aro 29 presta» trae sólo un parche; las cámaras salen con
      // «camara aro 29», sin la palabra que el catálogo escribe «F/V».
      final page = _FakePage(
        detect: _detected(platforms: <String>['woocommerce_store_api']),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api:camara aro 29 presta': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[
              _offer('PARCHE PARA CAMARA 29 PRESTA', price: 990),
            ],
          },
          'woocommerce_store_api:camara aro 29': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[
              _offer('CAMARA ARO 29X1.95 A/V 48MM', price: 2690),
              _offer('CAMARA ARO 29X2.20/2.25 F/V 60MM', price: 2590),
            ],
          },
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'camara 29 presta');
      expect(reading.offers.first.name, 'CAMARA ARO 29X2.20/2.25 F/V 60MM');
      expect(reading.offers.first.partial, isFalse);
    });

    test('«camara 29» sin nada se pide como la escriben: «camara aro 29»',
        () async {
      // Medido en un portal WooCommerce: la frase tal cual no trae nada y
      // con «aro» trae las cámaras 29 que tiene.
      final page = _FakePage(
        detect: _detected(platforms: <String>['woocommerce_store_api']),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api:camara 29': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
          'woocommerce_store_api:camara aro 29': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[
              _offer('CAMARA ARO 29X2.10 VALVULA PRESTA', price: 2877),
            ],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'camara 29');
      expect(page.apiCalls, <String>[
        'woocommerce_store_api:camara 29',
        'woocommerce_store_api:camara aro 29',
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.name, 'CAMARA ARO 29X2.10 VALVULA PRESTA');
    });

    test('lo que trae una búsqueda más ancha y no es lo pedido no se entrega',
        () async {
      // «camara» sola trae cámaras de cualquier aro: ninguna es una 29.
      final page = _FakePage(
        detect: _detected(platforms: <String>['woocommerce_store_api']),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api:camara 29': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
          'woocommerce_store_api:camara aro 29': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
          'woocommerce_store_api:camara': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[
              _offer('CAMARA 26X1.95 VALVULA AUTO', price: 2490),
              _offer('CAMARA 20X1.75 VALVULA AUTO', price: 2290),
            ],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'camara 29');
      expect(page.apiCalls, hasLength(3));
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.offers, isEmpty);
    });

    test('contestó y no tiene nada: es «no tiene», y se sabe quién lo dijo',
        () async {
      final page = _FakePage(
        detect: _detected(platforms: <String>['prestashop_search']),
        api: <String, Map<String, Object?>>{
          'prestashop_search': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.method, 'prestashop_search');
    });

    group('con los otros nombres de la pieza', () {
      Map<String, Object?> listed(List<Object?> offers) =>
          <String, Object?>{'outcome': 'read', 'offers': offers};

      test('si con el suyo no está, se pregunta como lo llama el catálogo',
          () async {
        // Medido el 2026-12-14: tres de cinco mayoristas «no tenían»
        // «cassette 11v»; en sus nombres es «PIÑÓN».
        final page = _FakePage(
          detect: _detected(platforms: <String>['woocommerce_store_api']),
          api: <String, Map<String, Object?>>{
            'woocommerce_store_api:piñón 11v': listed(<Object?>[
              _offer('PIÑÓN 11S CS-G680 11-52', price: 29990),
            ]),
            'woocommerce_store_api': listed(<Object?>[]),
          },
        );
        final reading = await _reader(page).read(
          _target,
          'cassette 11v',
          otherNames: const <String>['piñón 11v', 'freewheel 11v'],
        );
        expect(reading.status, SupplierStoreBrowserStatus.ok);
        expect(reading.offers.single.name, 'PIÑÓN 11S CS-G680 11-52');
        expect(
          page.apiCalls.where((call) => call.contains('freewheel')),
          isEmpty,
          reason: 'ya se encontró',
        );
      });

      test('si con el suyo está, no se pregunta de nuevo', () async {
        final page = _FakePage(
          detect: _detected(platforms: <String>['woocommerce_store_api']),
          api: <String, Map<String, Object?>>{
            'woocommerce_store_api': listed(<Object?>[
              _offer('PIÑON CASSETTE 11V 11-34T', price: 48944),
            ]),
          },
        );
        await _reader(page).read(
          _target,
          'cassette 11v',
          otherNames: const <String>['piñón 11v'],
        );
        expect(page.apiCalls, <String>['woocommerce_store_api:cassette 11v']);
      });

      test('sin ninguno que calce, queda lo más cercano del primero', () async {
        final page = _FakePage(
          detect: _detected(platforms: <String>['woocommerce_store_api']),
          api: <String, Map<String, Object?>>{
            'woocommerce_store_api:cable': listed(<Object?>[
              _offer('GUIA CABLE FRENO', price: 1102),
            ]),
            'woocommerce_store_api': listed(<Object?>[]),
          },
        );
        final reading = await _reader(page).read(
          _target,
          'cable freno',
          otherNames: const <String>['piola freno'],
        );
        expect(reading.offers.single.name, 'GUIA CABLE FRENO');
        expect(reading.offers.single.partial, isTrue);
        expect(page.apiCalls, contains('woocommerce_store_api:piola freno'));
      });

      test('ni con uno ni con otro: ahí sí «no tiene»', () async {
        final page = _FakePage(
          detect: _detected(platforms: <String>['woocommerce_store_api']),
          api: <String, Map<String, Object?>>{
            'woocommerce_store_api': listed(<Object?>[]),
          },
        );
        final reading = await _reader(page).read(
          _target,
          'cassette 13v',
          otherNames: const <String>['piñón 13v'],
        );
        expect(reading.status, SupplierStoreBrowserStatus.noMatches);
        expect(page.apiCalls, contains('woocommerce_store_api:piñón 13v'));
      });

      test('si con el otro no dejó leer, no se sabe: nunca «no tiene»',
          () async {
        // Un sitio frenó la segunda pregunta y salía «no tiene rotores».
        final page = _FakePage(
          detect: <Object?>[
            _detected(platforms: <String>['woocommerce_store_api']),
            _detected(challenge: true),
          ],
          api: <String, Map<String, Object?>>{
            'woocommerce_store_api': listed(<Object?>[]),
          },
        );
        final reading = await _reader(page).read(
          _target,
          'rotor 160',
          otherNames: const <String>['disco 160'],
        );
        expect(reading.status, SupplierStoreBrowserStatus.blocked);
      });

      test('un sitio caído o protegido contesta lo mismo a cualquier nombre',
          () async {
        final page = _FakePage(
          detect: _detected(),
          httpStatus: <String, int>{'$_origin/': 503},
        );
        final reading = await _reader(page).read(
          _target,
          'cassette 11v',
          otherNames: const <String>['piñón 11v'],
        );
        expect(reading.status, SupplierStoreBrowserStatus.siteDown);
        expect(page.loads, hasLength(1));
      });
    });

    test('la que ya sirvió se prueba primero; sin pistas, todas', () async {
      final known = _FakePage(detect: _detected(search: _searchForm));
      await _reader(known).read(
        const SupplierStoreBrowserTarget(
          supplierId: _supplierId,
          supplierName: 'Proveedor',
          origin: _origin,
          knownMethod: 'vtex_catalog',
        ),
        'cadena',
      );
      expect(known.apiCalls, <String>['vtex_catalog:cadena']);

      final blind = _FakePage(detect: _detected(search: _searchForm));
      await _reader(blind).read(_target, 'cadena');
      expect(blind.apiCalls, <String>[
        'woocommerce_store_api:cadena',
        'shopify_storefront:cadena',
        'vtex_catalog:cadena',
        'prestashop_search:cadena',
      ]);
    });
  });

  group('una tienda sin conexión de plataforma', () {
    test('se lee su página de resultados, con el buscador que ella muestra',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: <String, Map<String, Object?>>{
          '$_origin/buscar?tipo=producto&q=camara+29': <String, Object?>{
            'method': 'page_cards',
            'offers': <Object?>[
              _offer('Llanta EMC30 29', price: 53910),
              _offer('Cámara 29x2.10 presta', price: 3990, inStock: true),
            ],
            'noResults': false,
            'hasLoginForm': false,
          },
        },
      );
      final reading = await _reader(page).read(_target, 'camara 29');
      expect(page.loads.last, '$_origin/buscar?tipo=producto&q=camara+29');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.method, 'page_cards');
      // El buscador trajo una llanta de más: no responde la pregunta.
      expect(reading.offers.single.name, 'Cámara 29x2.10 presta');
    });

    test('la plantilla configurada del proveedor manda sobre el formulario',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: <String, Map<String, Object?>>{
          '$_origin/Buscar?txtBuscar=cadena+11v': <String, Object?>{
            'method': 'page_table',
            'offers': <Object?>[_offer('CADENA 11V KMC', price: 19990)],
            'noResults': false,
            'hasLoginForm': false,
          },
        },
      );
      final reading = await _reader(
        page,
        // Una sonda apagada entrega sólo cómo se busca en ese sitio.
        probe: const SupplierPortalProbe(
          searchUrlTemplate: '$_origin/Buscar?txtBuscar={code}',
        ),
      ).read(_target, 'cadena 11v');
      expect(reading.method, 'page_table');
      expect(reading.offers.single.price, 19990);
    });

    test('una plantilla de otro sitio no se navega', () async {
      final page = _FakePage(detect: _detected());
      final reading = await _reader(
        page,
        probe: const SupplierPortalProbe(
          searchUrlTemplate: 'https://otro-sitio.cl/buscar?q={code}',
        ),
      ).read(_target, 'cadena');
      expect(page.loads, <String>['$_origin/']);
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('un buscador que no entiende tildes se pregunta sin ellas', () async {
      // Medido en Andes Industrial: «cámara 29» trae una página vacía y
      // «camara 29», las cámaras.
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: <String, Map<String, Object?>>{
          '$_origin/buscar?tipo=producto&q=c%C3%A1mara+29': <String, Object?>{
            'method': null,
            'offers': <Object?>[],
            'noResults': false,
            'hasLoginForm': false,
          },
          '$_origin/buscar?tipo=producto&q=camara+29': <String, Object?>{
            'method': 'page_cards',
            'offers': <Object?>[_offer('CÁMARA 29X1.95 AV 48MM', price: 2390)],
            'noResults': false,
            'hasLoginForm': false,
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cámara 29');
      expect(page.loads, <String>[
        '$_origin/',
        '$_origin/buscar?tipo=producto&q=c%C3%A1mara+29',
        '$_origin/buscar?tipo=producto&q=camara+29',
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.name, 'CÁMARA 29X1.95 AV 48MM');
    });

    group('un buscador que busca la frase tal cual', () {
      // Medido el 2026-12-14: «camara 29» no trae nada, «camara» trae 88.
      const answers = '$_origin/buscar?tipo=producto&q=';
      const nothing = <String, Object?>{
        'method': null,
        'offers': <Object?>[],
        'noResults': true,
        'hasLoginForm': false,
      };
      Map<String, Object?> found(
        List<Object?> offers, {
        bool more = false,
      }) =>
          <String, Object?>{
            'method': 'page_cards',
            'offers': offers,
            'more': more,
            'noResults': false,
            'hasLoginForm': false,
          };

      test('se le pide lo ancho y se entrega sólo lo pedido', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}camara+29': nothing,
            '${answers}camara': found(<Object?>[
              _offer('Cámara 26x1.95', price: 1790),
              _offer('Cámara 29x1.95/2.35', price: 1990),
              _offer('Cámara 27.5x2.25', price: 1890),
            ]),
          },
        );
        final reading = await _reader(page).read(_target, 'camara 29');
        // Con la palabra sola basta: «camara aro 29» no se gasta.
        expect(page.loads, <String>[
          '$_origin/',
          '${answers}camara+29',
          '${answers}camara',
        ]);
        expect(reading.status, SupplierStoreBrowserStatus.ok);
        expect(reading.method, 'page_cards');
        expect(reading.offers.single.name, 'Cámara 29x1.95/2.35');
        expect(reading.offers.single.partial, isFalse);
      });

      test('con la lista completa y nada que calce, es «no tiene»', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}camara+29': nothing,
            '${answers}camara': found(<Object?>[_offer('Cámara 26x1.95')]),
          },
        );
        final reading = await _reader(page).read(_target, 'camara 29');
        expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      });

      test('con la lista a medias no se puede decir que falta', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}camara+29': nothing,
            '${answers}camara':
                found(<Object?>[_offer('Cámara 26x1.95')], more: true),
          },
        );
        final reading = await _reader(page).read(_target, 'camara 29');
        expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      });

      test('si lo ancho no se entiende, es ilegible y deja su muestra',
          () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}camara+29': nothing,
          },
        );
        final reading = await _reader(page).read(_target, 'camara 29');
        expect(reading.status, SupplierStoreBrowserStatus.unreadable);
        expect(reading.pageSample?['path'], '/buscar');
      });

      test('una lista en varias páginas se lee entera', () async {
        // Medido el 2026-12-14: 43 «cadena» en cuatro páginas de doce, que se
        // pasan sin cambiar de dirección. Otras tiendas sí la cambian.
        Future<(SupplierStoreBrowserReading, _FakePage)> read({
          required bool clicks,
          bool lastArrives = true,
        }) async {
          final page = _FakePage(
            detect: _detected(search: _searchForm),
            pages: <String, Map<String, Object?>>{
              '${answers}cadena+9v': nothing,
              '${answers}cadena': found(
                <Object?>[_offer('Cadena 11 VELOCIDADES')],
                more: true,
              ),
              '${answers}cadena&pagina=2': found(
                <Object?>[_offer('Cadena 8 VELOCIDADES')],
                more: true,
              ),
              if (lastArrives)
                '${answers}cadena&pagina=3': found(
                  <Object?>[_offer('Cadena 9 VELOCIDADES', price: 9990)],
                ),
            },
          );
          for (final (from, to) in <(String, String)>[
            ('${answers}cadena', '${answers}cadena&pagina=2'),
            ('${answers}cadena&pagina=2', '${answers}cadena&pagina=3'),
          ]) {
            page.next[from] =
                clicks ? (url: null, shown: to) : (url: to, shown: null);
          }
          return (await _reader(page).read(_target, 'cadena 9v'), page);
        }

        for (final clicks in <bool>[true, false]) {
          final (reading, page) = await read(clicks: clicks);
          expect(reading.offers.single.name, 'Cadena 9 VELOCIDADES');
          expect(page.nextAsks, 2);
          // Si una página no llega, lo leído es una parte: no se sabe.
          final (half, _) = await read(clicks: clicks, lastArrives: false);
          expect(half.status, SupplierStoreBrowserStatus.unreadable);
        }
      });

      test('una lista sin fin se mira hasta la quinta página', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}cadena+9v': nothing,
            '${answers}cadena': found(
              <Object?>[_offer('Cadena modelo 0')],
              more: true,
            ),
            for (var index = 1; index < 9; index += 1)
              '${answers}cadena&pagina=$index': found(
                <Object?>[_offer('Cadena modelo $index')],
                more: true,
              ),
          },
        );
        page.next['${answers}cadena'] =
            (url: '${answers}cadena&pagina=1', shown: null);
        for (var index = 1; index < 8; index += 1) {
          page.next['${answers}cadena&pagina=$index'] =
              (url: '${answers}cadena&pagina=${index + 1}', shown: null);
        }
        final reading = await _reader(page).read(_target, 'cadena 9v');
        expect(page.nextAsks, 4);
        expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      });

      test('una página vacía y callada también se pide más ancho', () async {
        // Medido el 2026-12-14 en otro mayorista: «cadena 9v» contesta una
        // página sin productos ni aviso, y «cadena» trae sus cadenas.
        Future<SupplierStoreBrowserReading> read(Map<String, Object?> wide) =>
            _reader(
              _FakePage(
                detect: _detected(search: _searchForm),
                pages: <String, Map<String, Object?>>{
                  '${answers}cadena+9v': const <String, Object?>{
                    'method': null,
                    'offers': <Object?>[],
                    'noResults': false,
                    'hasLoginForm': false,
                  },
                  '${answers}cadena': wide,
                },
              ),
            ).read(_target, 'cadena 9v');

        final matched = await read(found(<Object?>[
          _offer('Cadena 9 VELOCIDADES 116L', price: 9990),
          _offer('Cadena 11 VELOCIDADES 118L', price: 19990),
        ]));
        expect(matched.offers.single.name, 'Cadena 9 VELOCIDADES 116L');

        // La lista completa prueba que no está; a medias, no.
        final without = found(<Object?>[_offer('Cadena 11 VELOCIDADES 118L')]);
        expect(
          (await read(without)).status,
          SupplierStoreBrowserStatus.noMatches,
        );
        expect(
          (await read(<String, Object?>{...without, 'more': true})).status,
          SupplierStoreBrowserStatus.unreadable,
        );
      });

      test('con una lista demasiado larga, prueba lo más angosto', () async {
        // Lo cercano que ya apareció no detiene la búsqueda de lo pedido.
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}cadena+shimano+11v': nothing,
            '${answers}cadena': found(
              <Object?>[_offer('Cadena KMC 11V', price: 15990)],
              more: true,
            ),
            '${answers}cadena+shimano': found(<Object?>[
              _offer('Cadena KMC 11V', price: 15990),
              _offer('Cadena HG601 11 Velocidades Shimano', price: 21990),
            ]),
          },
        );
        final reading = await _reader(page).read(_target, 'cadena shimano 11v');
        expect(
          reading.offers.map((offer) => '${offer.name}|${offer.partial}'),
          <String>[
            'Cadena HG601 11 Velocidades Shimano|false',
            'Cadena KMC 11V|true',
          ],
        );
      });

      test('si partía con la marca y no hay lista, prueba la pieza', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}shimano+cadena+11v': nothing,
            '${answers}shimano': nothing,
            '${answers}cadena': found(<Object?>[
              _offer('Cadena HG601 11 Velocidades Shimano', price: 21990),
            ]),
          },
        );
        final reading = await _reader(page).read(_target, 'shimano cadena 11v');
        expect(
          reading.offers.single.name,
          'Cadena HG601 11 Velocidades Shimano',
        );
        // «shimano cadena» es más angosto que lo que ya no existe.
        expect(page.loads, isNot(contains('${answers}shimano+cadena')));
      });

      test('si nada lo trae entero, queda lo más cercano', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}cadena+shimano+11v': nothing,
            '${answers}cadena+shimano': nothing,
            '${answers}cadena':
                found(<Object?>[_offer('Cadena KMC 11V', price: 15990)]),
            '${answers}shimano': found(<Object?>[_offer('Maza Shimano 32h')]),
          },
        );
        final reading = await _reader(page).read(_target, 'cadena shimano 11v');
        expect(reading.status, SupplierStoreBrowserStatus.ok);
        expect(reading.offers.single.name, 'Cadena KMC 11V');
        expect(reading.offers.single.partial, isTrue);
        // Con la lista entera de «cadena» leída, «shimano» no puede traer otra.
        expect(page.loads.last, '${answers}cadena');
      });

      test('otra forma de escribir la palabra sí es otra lista', () async {
        // El mismo catálogo tiene «PIÑON 8 VEL.» y «PINON 6 VEL.».
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}pi%C3%B1on+6v': nothing,
            '${answers}pi%C3%B1on': found(<Object?>[_offer('PIÑON 8 VEL.')]),
            '${answers}pinon': found(<Object?>[_offer('PINON 6 VEL.')]),
          },
        );
        final reading = await _reader(page).read(_target, 'piñon 6v');
        expect(reading.offers.single.name, 'PINON 6 VEL.');
      });

      test('con tilde, se le pregunta sin ella y después con ella', () async {
        final page = _FakePage(
          detect: _detected(search: _searchForm),
          pages: <String, Map<String, Object?>>{
            '${answers}c%C3%A1mara+29': nothing,
            '${answers}camara': nothing,
            '${answers}c%C3%A1mara':
                found(<Object?>[_offer('Cámara 29x2.10', price: 1990)]),
          },
        );
        final reading = await _reader(page).read(_target, 'cámara 29');
        expect(page.loads, hasLength(4));
        expect(reading.offers.single.name, 'Cámara 29x2.10');
      });
    });

    test('la página dijo que no hay resultados: es «no tiene»', () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: <String, Map<String, Object?>>{
          '$_origin/buscar?tipo=producto&q=cadena': <String, Object?>{
            'method': null,
            'offers': <Object?>[],
            'noResults': true,
            'hasLoginForm': false,
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.method, 'page_cards');
    });

    group('trajo productos y ninguno calza', () {
      // Una tienda real, 2026-12-14: su página para «pastilla freno» no traía
      // resultados, y lo que el lector vio eran el carro y la cuenta. Salía
      // «no tiene» con 124 pastillas en su catálogo.
      const asked = '$_origin/buscar?tipo=producto&q=pastilla+freno';
      const wide = '$_origin/buscar?tipo=producto&q=pastilla';
      Map<String, Object?> cards(List<String> names) => <String, Object?>{
            'method': 'page_cards',
            'offers': <Object?>[
              for (final name in names) _offer(name, price: 9990),
            ],
            'noResults': false,
            'hasLoginForm': false,
          };
      Future<SupplierStoreBrowserReading> ask(Map<String, Object?>? list) =>
          _reader(
            _FakePage(
              detect: _detected(search: _searchForm),
              pages: <String, Map<String, Object?>>{
                asked: cards(<String>['Antiparra Forge gris']),
                if (list != null) wide: list,
              },
            ),
          ).read(_target, 'pastilla freno');

      test('se pregunta más ancho, y ahí estaba', () async {
        final reading = await ask(
          cards(<String>['Antiparra Forge gris', 'Pastillas Freno Maven']),
        );
        expect(reading.status, SupplierStoreBrowserStatus.ok);
        expect(reading.offers.single.name, 'Pastillas Freno Maven');
      });

      test('con la lista ancha completa y sin lo pedido, «no tiene»', () async {
        final reading = await ask(cards(<String>['Llanta EMC30 29']));
        expect(reading.status, SupplierStoreBrowserStatus.noMatches);
        expect(reading.method, 'page_cards');
      });

      test('si la ancha no se entiende, no se sabe', () async {
        final reading = await ask(null);
        expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      });
    });

    test('sin buscador ni conexión no se inventa nada: ilegible', () async {
      final page = _FakePage(detect: _detected());
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('resultados que no se entienden: ilegible, nunca «no tiene»',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: <String, Map<String, Object?>>{
          '$_origin/buscar?tipo=producto&q=cadena': <String, Object?>{
            'method': null,
            'offers': <Object?>[],
            'noResults': false,
            'hasLoginForm': false,
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      // Con el armazón de la página, para arreglar el lector desde lejos.
      expect(reading.pageSample?['path'], '/buscar');
      page.sampleFails = true;
      final bare = await _reader(page).read(_target, 'cadena');
      expect(bare.status, SupplierStoreBrowserStatus.unreadable);
      expect(bare.pageSample, isNull);
    });
  });

  group('si el documento pedido está de verdad en la página', () {
    test('un sitio que no abrió deja la página en blanco, y no está listo', () {
      // 2026-12-14: el navegador decía la dirección que estaba pidiendo, y una
      // página en blanco pasaba por el sitio de Comercial Ciclo.
      const site = 'https://www.proveedor.cl/';
      expect(supplierStoreDocumentIsReady('complete ', site), isFalse);
      expect(supplierStoreDocumentIsReady('complete otro.cl', site), isFalse);
      expect(supplierStoreDocumentIsReady('loading www.proveedor.cl', site),
          isFalse);
      expect(supplierStoreDocumentIsReady(null, site), isFalse);
    });

    test('una carga que la página reemplazó por otra no es una falla', () {
      expect(
        supplierStoreLoadWasReplaced(WebResourceErrorType.CANCELLED, ''),
        isTrue,
      );
      // Así lo dice Android, sin un tipo propio.
      expect(
        supplierStoreLoadWasReplaced(
            WebResourceErrorType.UNKNOWN, 'net::ERR_ABORTED'),
        isTrue,
      );
      expect(
        supplierStoreLoadWasReplaced(
            WebResourceErrorType.TIMEOUT, 'The request timed out.'),
        isFalse,
      );
    });

    test('con su documento armado sí, con o sin www', () {
      for (final answer in <String>[
        'complete www.proveedor.cl',
        'interactive www.proveedor.cl',
        'complete proveedor.cl',
      ]) {
        expect(
          supplierStoreDocumentIsReady(answer, 'https://www.proveedor.cl/x'),
          isTrue,
          reason: answer,
        );
      }
    });
  });

  group('lo que no deja leer', () {
    test('una protección que no se va es «protegido»', () async {
      final page = _FakePage(detect: _detected(challenge: true));
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.blocked);
      expect(page.apiCalls, isEmpty);
    });

    test('una protección que se resuelve sola deja leer', () async {
      final page = _FakePage(
        detect: <Object?>[
          _detected(challenge: true),
          _detected(challenge: true),
          _detected(platforms: <String>['woocommerce_store_api']),
        ],
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[_offer('Cadena 11v', price: 19990)],
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cadena 11v');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
    });

    test('una tienda caída o en mantención lo dice: no es «no tiene»',
        () async {
      // Medido el 2026-12-13: la tienda de un proveedor contestaba 503 a todo.
      final byStatus = _FakePage(
        detect: _detected(),
        httpStatus: <String, int>{'$_origin/': 503},
      );
      expect(
        (await _reader(byStatus).read(_target, 'cadena')).status,
        SupplierStoreBrowserStatus.siteDown,
      );
      final byPage = _FakePage(detect: _detected(maintenance: true));
      expect(
        (await _reader(byPage).read(_target, 'cadena')).status,
        SupplierStoreBrowserStatus.siteDown,
      );
    });

    test('una portada que contesta «prohibido» sin nada que leer está caída',
        () async {
      // Medido el 2026-12-14: 403 a todos, en Chile y fuera. Insistir con las
      // conexiones y el buscador tardaba 50 segundos en decir «ilegible».
      final page = _FakePage(
        detect: _detected(),
        httpStatus: <String, int>{'$_origin/': 403},
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.siteDown);
      expect(page.loads, <String>['$_origin/']);

      // Un desafío también contesta 403: eso es una protección, no una caída.
      final challenge = _FakePage(
        detect: _detected(challenge: true),
        httpStatus: <String, int>{'$_origin/': 403},
      );
      expect(
        (await _reader(challenge).read(_target, 'cadena')).status,
        SupplierStoreBrowserStatus.blocked,
      );

      // Y un portal sin portada, que vive en su propia ruta, se sigue leyendo.
      final noHome = _FakePage(
        detect: _detected(search: _searchForm),
        httpStatus: <String, int>{'$_origin/': 404},
      );
      expect(
        (await _reader(noHome).read(_target, 'cadena')).status,
        isNot(SupplierStoreBrowserStatus.siteDown),
      );
    });

    test('una página que no carga es «no contestó»', () async {
      final page = _FakePage(loadFails: true);
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.unreachable);
      expect(page.closed, isTrue);
    });

    test('sin navegador no hay lectura, y tampoco excepción', () async {
      final reader = SupplierStoreBrowserReader(
        openPage: () async => null,
        portalProbe: (_) async => throw StateError('sin red'),
        navigationQueue: SupplierPortalNavigationQueue(),
        loadAsset: (asset) async => '',
      );
      expect(
        (await reader.read(_target, 'cadena')).status,
        SupplierStoreBrowserStatus.unreadable,
      );
    });

    test('sólo se navega un origen HTTPS', () async {
      final page = _FakePage(detect: _detected());
      final reading = await _reader(page).read(
        const SupplierStoreBrowserTarget(
          supplierId: _supplierId,
          supplierName: 'Proveedor',
          origin: 'http://tienda.proveedor.cl',
        ),
        'cadena',
      );
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      expect(page.loads, isEmpty);
    });
  });

  group('un portal que pide iniciar sesión', () {
    test('entra con la clave guardada por un formulario seguro y vuelve a leer',
        () async {
      final page = _FakePage(
        detect: _detected(
          hasLoginForm: true,
          platforms: <String>['woocommerce_store_api'],
        ),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'login',
            'offers': <Object?>[],
          },
        },
        loginCapability: 'safe-to-submit',
      )..afterLogin = (page) {
          page.api = <String, Map<String, Object?>>{
            'woocommerce_store_api': <String, Object?>{
              'outcome': 'read',
              'offers': <Object?>[_offer('Cadena 11v', price: 15990)],
            },
          };
        };
      final keptAlive = <String>[];
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        keptAlive: keptAlive,
        credentialAsks: asks,
      ).read(_target, 'cadena 11v');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.price, 15990);
      // La clave se pidió para el origen exacto, después de ver el formulario.
      expect(asks, <String>['$_supplierId|$_origin']);
      expect(page.submitted, hasLength(1));
      // Una sesión recién abierta se mantiene viva mientras la app esté.
      expect(keptAlive, hasLength(1));
    });

    test('un ingreso que necesita a una persona no recibe la clave', () async {
      // RBX: su formulario envía sin cifrar. El lector no manda la clave, y la
      // persona entra desde el Navegador del ERP.
      final page = _FakePage(
        detect: _detected(hasLoginForm: true),
        loginCapability: 'insecure-action',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
    });

    test('una página que dice «no está autenticado» pide la sesión', () async {
      // Comercial Ciclo, medido el 2026-12-14: su búsqueda sin sesión salta a
      // una página de error sin formulario. Salía «no se pudo leer».
      const error = 'Usuario no esta autenticado, favor re-ingresar.';
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        loginCapability: 'safe-to-submit',
        pages: <String, Map<String, Object?>>{
          '$_origin/buscar?tipo=producto&q=cadena': <String, Object?>{
            'method': null,
            'offers': <Object?>[],
            'noResults': false,
            'hasLoginForm': false,
            'asksToSignIn': true,
          },
        },
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired,
          reason: error);
      expect(reading.pageSample, isNull);
    });

    test('sin clave guardada es «pide iniciar sesión»', () async {
      final page = _FakePage(
        detect: _detected(hasLoginForm: true),
        loginCapability: 'safe-to-submit',
      );
      final reading = await _reader(page).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
    });

    test('si después de entrar sigue pidiendo clave, no insiste', () async {
      final page = _FakePage(
        detect: _detected(hasLoginForm: true),
        loginCapability: 'safe-to-submit',
      );
      final reading =
          await _reader(page, withCredential: true).read(_target, 'cadena');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(page.submitted, hasLength(1));
    });
  });

  // El dueño, 2026-12-13: «esas respuestas no son los precios mayoristas
  // porque no se pudo logear… al agente debió haberme advertido eso».
  group('un proveedor donde el taller compra con cuenta', () {
    test('con la sesión ya iniciada, lee y dice que son precios de la cuenta',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm, session: 'signed_in'),
        pages: _chainPage(7990, session: 'signed_in'),
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cadena 9v');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(asks, isEmpty, reason: 'no hay nada que iniciar');
      expect(page.submitted, isEmpty);
    });

    test('sin sesión, entra con la clave guardada antes de leer', () async {
      final page = _FakePage(
        detect: <Object?>[
          _detected(
            search: _searchForm,
            session: 'signed_out',
            loginUrl: '$_origin/web/login',
          ),
          // La portada, cargada de nuevo después del ingreso.
          _detected(search: _searchForm, session: 'signed_in'),
        ],
        pages: _chainPage(7990, session: 'signed_in'),
        loginCapability: 'safe-to-submit',
      );
      final asks = <String>[];
      final keptAlive = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
        keptAlive: keptAlive,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.loads, <String>[
        '$_origin/',
        '$_origin/web/login',
        '$_origin/',
        _chainSearch,
      ]);
      expect(asks, <String>['$_supplierId|$_origin']);
      expect(page.submitted, hasLength(1));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.price, 7990);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(keptAlive, hasLength(1));
    });

    test('si el ingreso no resulta, lee igual y dice que la clave no entró',
        () async {
      // La cuenta dejó de servir: lo que se lee es el precio público, y eso
      // es justo lo que hay que advertir.
      final page = _FakePage(
        detect: _detected(
          search: _searchForm,
          session: 'signed_out',
          loginUrl: '$_origin/web/login',
        ),
        pages: _chainPage(12990, session: 'signed_out'),
        loginCapability: 'safe-to-submit',
      );
      final keptAlive = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        keptAlive: keptAlive,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.submitted, hasLength(1), reason: 'un intento, no más');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.price, 12990);
      expect(reading.accountSession, SupplierAccountSession.signInFailed);
      expect(keptAlive, isEmpty, reason: 'no hay sesión que mantener');
    });

    test('la clave se prueba una vez aunque se pregunte con varios nombres',
        () async {
      final page = _FakePage(
        detect: _detected(
          platforms: <String>['woocommerce_store_api'],
          session: 'signed_out',
          loginUrl: '$_origin/mi-cuenta/',
        ),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[],
          },
        },
        loginCapability: 'safe-to-submit',
      );
      final reading = await _reader(page, withCredential: true).read(
        _accountTarget,
        'cassette 13v',
        otherNames: const <String>['piñón 13v', 'freewheel 13v'],
      );
      expect(page.apiCalls, contains('woocommerce_store_api:freewheel 13v'));
      expect(page.submitted, hasLength(1));
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.accountSession, SupplierAccountSession.signInFailed);
    });

    test('un ingreso que falló hace poco no se repite: se lee sin sesión',
        () async {
      final page = _FakePage(
        detect: _detected(
          search: _searchForm,
          session: 'signed_out',
          loginUrl: '$_origin/web/login',
        ),
        pages: _chainPage(12990, session: 'signed_out'),
        loginCapability: 'safe-to-submit',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(
        const SupplierStoreBrowserTarget(
          supplierId: _supplierId,
          supplierName: 'Proveedor',
          origin: _origin,
          hasAccount: true,
          // El servidor: «falló hace poco y la clave no cambió».
          signInMayBeTried: false,
        ),
        'cadena 9v',
      );
      expect(page.loads, <String>['$_origin/', _chainSearch]);
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });

    test('un ingreso que pide a una persona no recibe la clave', () async {
      final page = _FakePage(
        detect: _detected(
          search: _searchForm,
          session: 'signed_out',
          loginUrl: '$_origin/web/login',
        ),
        pages: _chainPage(12990, session: 'signed_out'),
        // Un CAPTCHA, un código o un envío sin cifrar.
        loginCapability: 'interaction-required',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cadena 9v');
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });

    test('el ingreso sólo se busca en el mismo sitio y por HTTPS', () async {
      for (final loginUrl in <String>[
        'https://otro-sitio.cl/login',
        'http://tienda.proveedor.cl/login',
      ]) {
        final page = _FakePage(
          detect: _detected(
            search: _searchForm,
            session: 'signed_out',
            loginUrl: loginUrl,
          ),
          pages: _chainPage(12990, session: 'signed_out'),
          loginCapability: 'safe-to-submit',
        );
        final asks = <String>[];
        final reading = await _reader(
          page,
          withCredential: true,
          credentialAsks: asks,
        ).read(_accountTarget, 'cadena 9v');
        expect(page.loads, isNot(contains(loginUrl)), reason: loginUrl);
        expect(asks, isEmpty, reason: loginUrl);
        expect(reading.accountSession, SupplierAccountSession.signedOut);
      }
    });

    test('si ninguna página dice la sesión, no se inventa', () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: _chainPage(9990),
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, isNull);
    });

    test('la sesión que vale es la de la página de donde salen los precios',
        () async {
      final page = _FakePage(
        // La portada no lo dice; la página de resultados, sí.
        detect: _detected(search: _searchForm),
        pages: _chainPage(12990, session: 'signed_out'),
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });

    test('la conexión de la tienda también dice con qué sesión se pidió',
        () async {
      final page = _FakePage(
        detect: _detected(
          platforms: <String>['woocommerce_store_api'],
          session: 'signed_in',
        ),
        api: <String, Map<String, Object?>>{
          'woocommerce_store_api': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[_offer('Cadena 9v', price: 7990)],
          },
        },
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(reading.method, 'woocommerce_store_api');
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('sin cuenta del taller no se entra ni se dice nada de la sesión',
        () async {
      final page = _FakePage(
        detect: _detected(
          search: _searchForm,
          session: 'signed_out',
          loginUrl: '$_origin/web/login',
        ),
        pages: _chainPage(12990, session: 'signed_out'),
        loginCapability: 'safe-to-submit',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_target, 'cadena 9v');
      expect(page.loads, <String>['$_origin/', _chainSearch]);
      expect(asks, isEmpty);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, isNull);
    });

    test('un portal que pide clave y no deja entrar dice que el ingreso falló',
        () async {
      final page = _FakePage(
        detect: _detected(hasLoginForm: true, session: 'signed_out'),
        loginCapability: 'safe-to-submit',
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(page.submitted, hasLength(1));
      expect(reading.accountSession, SupplierAccountSession.signInFailed);
    });

    test('la tabla de un portal sólo se ve con la sesión iniciada', () async {
      const url = 'http://portal.cl/catalogo.asp?q=cadena+9v';
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url: _portalReport(<Map<String, Object?>>[
            _row('C9', 'CADENA 9V KMC', price: 6990),
          ]),
        },
      );
      final reading = await _reader(page, probe: _portalProbe())
          .read(_accountTarget, 'cadena 9v');
      expect(reading.method, 'portal_table');
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('un portal con la sesión caída y el ingreso en descanso no se golpea',
        () async {
      const url = 'http://portal.cl/catalogo.asp?q=cadena+9v';
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
        },
        loginCapability: 'safe-to-submit',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        probe: _portalProbe(),
        withCredential: true,
        credentialAsks: asks,
      ).read(
        const SupplierStoreBrowserTarget(
          supplierId: _supplierId,
          supplierName: 'Proveedor',
          origin: _origin,
          hasAccount: true,
          signInMayBeTried: false,
        ),
        'cadena 9v',
      );
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });
  });

  // Medido el 2026-12-14 en un mayorista que el ERP del taller lee por otro
  // equipo: su portada es el ingreso, con sesión y sin ella, y su buscador
  // sin sesión contesta «no está autenticado» en una página sin formulario.
  group('un portal cuya portada es el ingreso', () {
    const wall = <String, Map<String, Object?>>{
      _chainSearch: <String, Object?>{
        'method': null,
        'offers': <Object?>[],
        'noResults': false,
        'hasLoginForm': false,
        'asksToSignIn': true,
      },
    };
    Map<String, Object?> home({bool revealed = true, bool form = true}) =>
        _detected(
          search: _searchForm,
          hasLoginForm: form,
          session: form ? 'signed_out' : null,
          sessionIsGuess: form,
          loginUrl: form ? '$_origin/' : null,
          revealed: revealed,
        );

    test('con la sesión viva no se entra de nuevo', () async {
      // Entraba en cada lectura: 18 ingresos en cinco minutos.
      final page = _FakePage(
        detect: home(),
        pages: _chainPage(7990, session: 'signed_in'),
        loginCapability: 'safe-to-submit',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.loads, <String>['$_origin/', _chainSearch]);
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
      expect(reading.offers.single.price, 7990);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('sin sesión lo dice el buscador, y se entra por la portada', () async {
      final page = _FakePage(
        detect: home(),
        pages: wall,
        capabilityAt: <String, String>{'$_origin/': 'safe-to-submit'},
      )..afterLogin =
          (page) => page.pages = _chainPage(7990, session: 'signed_in');
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.loads, <String>[
        '$_origin/', _chainSearch, // «no está autenticado»
        '$_origin/', // el ingreso
        '$_origin/', _chainSearch,
      ]);
      expect(asks, hasLength(1));
      expect(page.submitted, hasLength(1));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('también si el lector no alcanzó a ver el formulario', () async {
      // El tema del portal escondía la página: ni sesión, ni ingreso. La
      // lectura quedaba en «hay que iniciar sesión» con la clave guardada.
      final page = _FakePage(
        detect: home(form: false, revealed: false),
        pages: wall,
        capabilityAt: <String, String>{'$_origin/': 'safe-to-submit'},
      )..afterLogin =
          (page) => page.pages = _chainPage(7990, session: 'signed_in');
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(page.submitted, hasLength(1));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('resultados que no muestran la cuenta se leen de nuevo tras entrar',
        () async {
      // Un precio público no se da por el de la cuenta.
      final page = _FakePage(
        detect: home(),
        pages: _chainPage(12990),
        loginCapability: 'safe-to-submit',
      )..afterLogin =
          (page) => page.pages = _chainPage(7990, session: 'signed_in');
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(page.submitted, hasLength(1));
      expect(reading.offers.single.price, 7990);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('y si no se puede entrar, se leen como precio sin la cuenta',
        () async {
      final page = _FakePage(
        detect: home(),
        pages: _chainPage(12990),
        loginCapability: 'interaction-required',
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(page.submitted, isEmpty);
      expect(reading.offers.single.price, 12990);
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });

    test('una portada escondida por su tema se vuelve a mirar', () async {
      final page = _FakePage(
        detect: <Object?>[
          home(form: false, revealed: false),
          home(form: false, revealed: false),
          home(),
        ],
        pages: _chainPage(7990, session: 'signed_in'),
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(page._detects, 3);
      expect(page.loads, <String>['$_origin/', _chainSearch]);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('sin formulario en ninguna parte, queda la muestra de la página',
        () async {
      final page = _FakePage(detect: home(form: false), pages: wall);
      final asks = <String>[];
      final reading = await _reader(
        page,
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cadena 9v');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(asks, isEmpty);
      expect(reading.pageSample, isNotNull);
    });

    test('un ingreso que pide a una persona no se busca en otra página',
        () async {
      final page = _FakePage(
        detect: home(),
        pages: wall,
        capabilityAt: <String, String>{'$_origin/': 'interaction-required'},
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(page.loads, <String>['$_origin/', _chainSearch, '$_origin/']);
      expect(page.submitted, isEmpty);
      expect(reading.pageSample, isNull);
    });

    test('en una tienda conocida el formulario sí dice que falta la sesión',
        () async {
      // Su plataforma contesta precios públicos a quien no entró.
      final page = _FakePage(
        detect: <Object?>[
          _detected(
            platforms: <String>['prestashop_search'],
            hasLoginForm: true,
            session: 'signed_out',
            sessionIsGuess: true,
            loginUrl: '$_origin/ingreso',
          ),
          _detected(
            platforms: <String>['prestashop_search'],
            session: 'signed_in',
          ),
        ],
        api: <String, Map<String, Object?>>{
          'prestashop_search': <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[_offer('Cadena 9v', price: 7990)],
          },
        },
        loginCapability: 'safe-to-submit',
      );
      final reading = await _reader(page, withCredential: true)
          .read(_accountTarget, 'cadena 9v');
      expect(
          page.loads, <String>['$_origin/', '$_origin/ingreso', '$_origin/']);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });
  });

  group('un sitio que guarda la sesión en su almacenamiento local', () {
    // Como Andes Industrial: la portada no muestra si hay sesión, y con la
    // cuenta el precio es neto (comprobado contra lo pagado).
    SupplierPortalProbe storageProbe({String site = _origin}) =>
        SupplierPortalProbe(
          searchUrlTemplate: '$site/products/buscar/{code}',
          sessionLoginUrl: '$site/loginpage/login_page',
          storeReading: const SupplierStoreReadingFacts(
            sessionLocalStorageKey: 'token',
            accountPriceBasis: 'net',
          ),
        );
    const search = '$_origin/products/buscar/cadena%209v';
    Map<String, Map<String, Object?>> results(Map<String, Object?> offer) =>
        <String, Map<String, Object?>>{
          search: <String, Object?>{
            'method': 'page_cards',
            'offers': <Object?>[offer],
            'noResults': false,
            'hasLoginForm': false,
          },
        };

    test('sin la clave guardada en la página, entra; con ella, precios netos',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: results(_offer('Cadena 9v KMC', price: 5990)),
        loginCapability: 'safe-to-submit',
      )..afterLogin = (page) => page.localStorage['token'] = 'sesión';
      final reading = await _reader(
        page,
        probe: storageProbe(),
        withCredential: true,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.loads, <String>[
        '$_origin/',
        '$_origin/loginpage/login_page',
        '$_origin/',
        search,
      ]);
      expect(page.submitted, hasLength(1));
      expect(page.storageAsks, everyElement('token'));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(reading.offers.single.priceNote, 'neto');
    });

    test('si la sesión no queda, la clave no entró y el precio no es neto',
        () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: results(_offer('Cadena 9v KMC', price: 6990)),
        loginCapability: 'safe-to-submit',
      );
      final reading = await _reader(
        page,
        probe: storageProbe(),
        withCredential: true,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.submitted, hasLength(1));
      expect(reading.accountSession, SupplierAccountSession.signInFailed);
      expect(reading.offers.single.priceNote, isNull);
    });

    test('lo que la página dice del precio manda sobre lo medido', () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm),
        pages: results(<String, Object?>{
          ..._offer('Cadena 9v KMC', price: 5990),
          'priceNote': '+ IVA',
        }),
      )..localStorage['token'] = 'sesión';
      final reading = await _reader(
        page,
        probe: storageProbe(),
        withCredential: true,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.submitted, isEmpty);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(reading.offers.single.priceNote, '+ IVA');
    });

    test(
        'lo medido en el sitio de la cuenta vale ahí, aunque la sonda sea de '
        'otro sitio', () async {
      // Derman: su sonda busca en derman.cl (al detalle) y la cuenta está en
      // dermanalmayor.cl, donde se midió el precio neto.
      final page = _FakePage(
        detect: _detected(search: _searchForm, session: 'signed_in'),
        pages: _chainPage(7990, session: 'signed_in'),
      );
      final reading = await _reader(
        page,
        probe: const SupplierPortalProbe(
          searchUrlTemplate: 'https://detalle.otro.cl/buscar?q={code}',
          storeReading: SupplierStoreReadingFacts(
            site: _origin,
            accountPriceBasis: 'net',
          ),
        ),
        withCredential: true,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.loads.last, _chainSearch);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(reading.offers.single.priceNote, 'neto');
    });

    test('lo medido en otro sitio del proveedor no vale aquí', () async {
      final page = _FakePage(
        detect: _detected(search: _searchForm, session: 'signed_in'),
        pages: _chainPage(7990, session: 'signed_in'),
      )..localStorage['token'] = 'sesión';
      final reading = await _reader(
        page,
        probe: storageProbe(site: 'https://mayorista.otro.cl'),
        withCredential: true,
      ).read(_accountTarget, 'cadena 9v');
      expect(page.storageAsks, isEmpty);
      expect(page.loads.last, _chainSearch);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(reading.offers.single.priceNote, isNull);
    });
  });

  group('un portal mayorista con su tabla', () {
    const full = 'http://portal.cl/catalogo.asp?q=motor+sellado';
    const second = 'http://portal.cl/catalogo.asp?q=sellado';
    const third = 'http://portal.cl/catalogo.asp?q=motor';

    test('busca la frase que cabe y filtra por todas las palabras', () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(<Map<String, Object?>>[
            _row('17977', 'MOTOR SELLADO 68X118', price: 5890),
            _row('17978', 'MOTOR SELLADO 68X113', price: 5890),
          ]),
        },
      );
      final keptAlive = <String>[];
      final reading = await _reader(
        page,
        probe: _portalProbe(),
        keptAlive: keptAlive,
      ).read(_target, 'motor sellado 118');
      expect(page.loads, <String>[full]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.method, 'portal_table');
      final offer = reading.offers.single;
      expect(offer.name, 'MOTOR SELLADO 68X118');
      expect(offer.sku, '17977');
      expect(offer.price, 5890);
      expect(offer.priceNote, 'neto');
      expect(offer.brand, 'NECO');
      // El portal no publica cantidades: nulo no es cero.
      expect(offer.quantity, isNull);
      expect(offer.inStock, isNull);
      // Contestó con sesión: se mantiene viva.
      expect(keptAlive, <String>[full]);
    });

    test('si la frase no trae el producto, prueba sus palabras', () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[], noResults: true),
          second: _portalReport(<Map<String, Object?>>[
            _row('200', 'EJE CENTRO SELLADO 68X118', price: 6100),
            _row('201', 'RODAMIENTO SELLADO 6001'),
          ]),
          third: _portalReport(const <Map<String, Object?>>[], noResults: true),
        },
      );
      final reading = await _reader(page, probe: _portalProbe())
          .read(_target, 'motor sellado 118');
      expect(page.loads, <String>[full, second, third]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      // El proveedor lo llama de otra forma: es la más cercana, y lo dice.
      expect(reading.offers.single.name, 'EJE CENTRO SELLADO 68X118');
      expect(reading.offers.single.partial, isTrue);
    });

    test('contestó a todo y nada calza: «no tiene»', () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[], noResults: true),
          second: _portalReport(<Map<String, Object?>>[
            _row('201', 'RODAMIENTO SELLADO 6001'),
          ]),
          third: _portalReport(const <Map<String, Object?>>[]),
        },
      );
      final reading = await _reader(page, probe: _portalProbe())
          .read(_target, 'motor sellado 118');
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.method, 'portal_table');
    });

    test('el aviso «no hay productos» de un portal viejo cuenta como respuesta',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[]),
          second: _portalReport(const <Map<String, Object?>>[]),
          third: _portalReport(const <Map<String, Object?>>[]),
        },
      )..alertOnLoad = 'No hay ningún producto que mostrar';
      final reading = await _reader(page, probe: _portalProbe())
          .read(_target, 'motor sellado 118');
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
    });

    test('una tabla que no se reconoce es ilegible, no «no tiene»', () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[]),
          second: _portalReport(const <Map<String, Object?>>[]),
          third: _portalReport(const <Map<String, Object?>>[]),
        },
      );
      final reading = await _reader(page, probe: _portalProbe())
          .read(_target, 'motor sellado 118');
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('con la sesión caída y un ingreso que pide a una persona, lo dice',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
        },
        loginCapability: 'insecure-action',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        probe: _portalProbe(),
        withCredential: true,
        credentialAsks: asks,
      ).read(_target, 'motor sellado 118');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(page.loads, <String>[full, '$_origin/login/']);
      expect(asks, isEmpty);
    });

    test('con la sesión caída y un ingreso seguro, entra y repite la búsqueda',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          full: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
        },
        loginCapability: 'safe-to-submit',
      )..afterLogin = (page) {
          page.portal = <String, Map<String, Object?>>{
            full: _portalReport(<Map<String, Object?>>[
              _row('17977', 'MOTOR SELLADO 68X118', price: 5890),
            ]),
          };
        };
      final reading = await _reader(
        page,
        probe: _portalProbe(),
        withCredential: true,
      ).read(_target, 'motor sellado 118');
      expect(page.loads, <String>[full, '$_origin/login/', full]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
    });
  });

  group('un portal cuyo buscador sólo encuentra el comienzo del nombre', () {
    // Como el de RBX, medido el 2026-12-13: busca por comienzo, su «no hay»
    // es una página de error, y las páginas son de tamaño fijo.
    SupplierPortalProbe prefixProbe() => SupplierPortalProbe(
          searchUrlTemplate: 'http://portal.cl/cod.asp?c={code}',
          sessionLoginUrl: '$_origin/login/',
          needSearchUrlTemplate:
              'http://portal.cl/catalogo.asp?q={query}&pagina=1',
          needSearchTermLimit: 15,
          loggedOutPattern: 'INGRESA CON TUS DATOS',
          needSearchAdapter:
              SupplierNeedPortalAdapter.fromJson(<String, dynamic>{
            'version': 1,
            'generic_family_search': true,
            'families': <String, dynamic>{
              'bottom_bracket': <String, dynamic>{
                'identity_family': 'bottom_bracket',
                'search_terms': <String>['eje sellado'],
                'identity_terms': <String>[
                  'motor',
                  'movimiento central',
                  'eje sellado',
                ],
              },
            },
            'result_schema': <String, dynamic>{
              'columns': <String, dynamic>{
                'code': <String>['Código'],
                'name': <String>['Descripción'],
                'price': <String>['Valor'],
              },
              'no_result_phrases': <String>['No hay ningún producto'],
              'price_basis': 'net',
            },
            'word_search': <String, dynamic>{
              'match': 'prefix',
              'empty_phrases': <String>['Error interno en el servidor'],
              'page_parameter': 'pagina',
              'page_size': 2,
              'max_term_length': 48,
              'control_term': 'camara',
              'term_encoding': 'latin1',
            },
          }),
        );
    String url(String term, [int pageNo = 1]) =>
        'http://portal.cl/catalogo.asp?q=${Uri.encodeQueryComponent(term)}'
        '&pagina=$pageNo';
    final nothing =
        _portalReport(const <Map<String, Object?>>[], noResults: true);

    test('declara cómo busca, y lo que no declara queda como siempre', () {
      final declared = prefixProbe().needSearchAdapter!.wordSearch!;
      expect(declared.prefixOnly, isTrue);
      expect(declared.emptyPhrases, <String>['Error interno en el servidor']);
      expect(declared.pageParameter, 'pagina');
      expect(declared.pageSize, 2);
      expect(declared.maxTermLength, 48);
      expect(declared.controlTerm, 'camara');
      expect(declared.latin1Terms, isTrue);
      expect(_portalProbe().needSearchAdapter!.wordSearch, isNull);
      // Un parámetro que no es un nombre simple no se usa para armar
      // direcciones.
      expect(
        SupplierPortalWordSearch.fromJson(<String, dynamic>{
          'match': 'prefix',
          'page_parameter': 'pagina=1&otra',
        })!
            .pageParameter,
        isNull,
      );
    });

    test(
        'busca el comienzo de la frase, en singular, hasta que algo empieza así',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('pastilla freno shimano'): nothing,
          url('pastillas freno shimano'): nothing,
          url('pastilla freno'): _portalReport(<Map<String, Object?>>[
            _row('10', 'PASTILLA FRENO DISCO A10 TEKTRO', price: 5890),
            _row('11', 'PASTILLA FRENO DISCO B01S SHIMANO', price: 4990),
          ]),
          url('pastilla freno', 2): _portalReport(<Map<String, Object?>>[
            _row('12', 'PASTILLA FRENO DISCO G03S SHIMANO', price: 7990),
          ]),
        },
      );
      final keptAlive = <String>[];
      final reading = await _reader(
        page,
        probe: prefixProbe(),
        keptAlive: keptAlive,
      ).read(_target, 'Pastillas de freno Shimano');
      expect(page.loads, <String>[
        url('pastilla freno shimano'),
        url('pastillas freno shimano'),
        url('pastilla freno'),
        // La primera página vino llena: hay otra.
        url('pastilla freno', 2),
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      // Primero las que traen todo lo pedido; después la más cercana, marcada.
      expect(
        reading.offers.map((offer) => '${offer.sku}:${offer.partial}'),
        <String>['11:false', '12:false', '10:true'],
      );
      expect(keptAlive, hasLength(1));
    });

    test('la eñe viaja en la codificación del portal, y primero con eñe',
        () async {
      // Medido: «piñon» como UTF-8 no trae nada; como Latin-1 trae los
      // «PIÑON 8 VEL.». El mismo catálogo tiene además «PINON 6 VEL.».
      String latin(String term) => 'http://portal.cl/catalogo.asp?q='
          '${Uri.encodeQueryComponent(term, encoding: latin1)}&pagina=1';
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          latin('piñon 8v'): nothing,
          latin('pinon 8v'): nothing,
          latin('piñon'): _portalReport(<Map<String, Object?>>[
            _row('5139', 'PIÑON 8 VEL. 13 AL 21 INDEX FW-182C', price: 12700),
          ]),
        },
      );
      final reading =
          await _reader(page, probe: prefixProbe()).read(_target, 'Piñón 8v');
      expect(page.loads, <String>[
        latin('piñon 8v'),
        latin('pinon 8v'),
        latin('piñon'),
      ]);
      expect(page.loads.first, contains('pi%F1on+8v'));
      expect(reading.offers.single.sku, '5139');
      // «8v» es «8 VEL.»: es lo pedido.
      expect(reading.offers.single.partial, isFalse);
    });

    test('lo que el portal llama de otra forma se busca con su nombre',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('eje sellado'): _portalReport(<Map<String, Object?>>[
            _row('9951', 'EJE SELLADO 68MM, EJE CUADRADO 118MM S08',
                price: 6737),
            _row('9952', 'EJE SELLADO 68MM, EJE CUADRADO 122.5MM', price: 6737),
          ]),
          url('eje sellado', 2): nothing,
        },
      );
      final reading = await _reader(page, probe: prefixProbe())
          .read(_target, 'motor sellado 118');
      expect(page.loads.first, url('eje sellado'));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      // Es lo pedido, con el nombre del portal: no «lo más cercano».
      expect(reading.offers.single.sku, '9951');
      expect(reading.offers.single.partial, isFalse);
    });

    test('si el nombre configurado trae otra cosa, se busca como se preguntó',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('eje sellado'): _portalReport(<Map<String, Object?>>[
            _row('9951', 'EJE SELLADO 68MM, EJE CUADRADO 118MM S08'),
          ]),
          url('motor electrico bafang'): nothing,
          url('motor electrico'): _portalReport(<Map<String, Object?>>[
            _row('700', 'MOTOR ELECTRICO BAFANG 250W', price: 189000),
          ]),
        },
      );
      final reading = await _reader(page, probe: prefixProbe())
          .read(_target, 'motor eléctrico bafang');
      expect(reading.offers.single.sku, '700');
      expect(reading.offers.single.partial, isFalse);
    });

    test('un comienzo específico que no trae lo pedido muestra lo que hay',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('neumatico 29 2.25'): nothing,
          url('neumatico 29'): _portalReport(<Map<String, Object?>>[
            _row('1', 'NEUMATICO 29 X 1.95 H5175', price: 17990),
          ]),
        },
      );
      final reading = await _reader(page, probe: prefixProbe())
          .read(_target, 'neumático 29 x 2.25');
      expect(
          page.loads, <String>[url('neumatico 29 2.25'), url('neumatico 29')]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      // No es el 2.25: viaja como lo más cercano, y la identidad la juzga el
      // asistente.
      expect(reading.offers.single.name, 'NEUMATICO 29 X 1.95 H5175');
      expect(reading.offers.single.partial, isTrue);
    });

    test('nada empieza así y el portal sí contesta: «no tiene», con la sesión',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('cassette 8v'): nothing,
          url('cassette'): nothing,
          url('camara'): _portalReport(<Map<String, Object?>>[
            _row('13155', 'CAMARA 12 1/2 X 2 1/4', price: 1207),
          ]),
        },
      );
      final reading = await _reader(page, probe: prefixProbe())
          .read(_accountTarget, 'cassette 8v');
      // La palabra de control separa «nada empieza así» de «está fallando».
      expect(page.loads, <String>[
        url('cassette 8v'),
        url('cassette'),
        url('camara'),
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.noMatches);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('si tampoco contesta la palabra de control, no se sabe: ilegible',
        () async {
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          url('cassette 8v'): nothing,
          url('cassette'): nothing,
          url('camara'): nothing,
        },
      );
      final reading = await _reader(page, probe: prefixProbe())
          .read(_accountTarget, 'cassette 8v');
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
      // Una página de error no demuestra la sesión.
      expect(reading.accountSession, isNull);
    });

    test('un catálogo a medio leer nunca es «no tiene»', () async {
      // «rayo» trae más páginas de las que caben en una lectura y el de 262
      // no está en las que se alcanzaron a leer.
      final portal = <String, Map<String, Object?>>{
        url('rayo 262'): nothing,
        for (var pageNo = 1; pageNo <= 20; pageNo += 1)
          url('rayo', pageNo): _portalReport(<Map<String, Object?>>[
            _row('a$pageNo', 'RAYO DE ACERO ${200 + pageNo}MM 14G'),
            _row('b$pageNo', 'RAYO DE TITANIO ${200 + pageNo}MM 14G'),
          ]),
      };
      final page = _FakePage(portal: portal);
      final reading =
          await _reader(page, probe: prefixProbe()).read(_target, 'rayo 262');
      // Doce cargas por lectura, no más.
      expect(page.loads, hasLength(12));
      expect(page.loads.last, url('rayo', 11));
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
    });

    test(
        'con sólo parecidos sigue buscando lo pedido en las páginas siguientes',
        () async {
      // Lo pedido está en la página 7: los parecidos de las primeras no
      // detienen la búsqueda.
      final portal = <String, Map<String, Object?>>{
        url('pastilla freno shimano'): nothing,
        url('pastillas freno shimano'): nothing,
        for (var pageNo = 1; pageNo <= 6; pageNo += 1)
          url('pastilla freno', pageNo): _portalReport(<Map<String, Object?>>[
            _row('a$pageNo', 'PASTILLA FRENO DISCO TEKTRO A$pageNo'),
            _row('b$pageNo', 'PASTILLA FRENO DISCO MAGURA B$pageNo'),
          ]),
        url('pastilla freno', 7): _portalReport(<Map<String, Object?>>[
          _row('s7', 'PASTILLA FRENO DISCO SHIMANO B01S', price: 4990),
        ]),
      };
      final page = _FakePage(portal: portal);
      final reading = await _reader(page, probe: prefixProbe())
          .read(_target, 'pastillas de freno shimano');
      expect(page.loads.last, url('pastilla freno', 7));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.first.sku, 's7');
      expect(reading.offers.first.partial, isFalse);
    });

    test('una página siguiente que no se pudo leer no deja decir «no tiene»',
        () async {
      final portal = <String, Map<String, Object?>>{
        url('rayo 262'): nothing,
        url('rayo'): _portalReport(<Map<String, Object?>>[
          _row('a1', 'RAYO DE ACERO 201MM 14G'),
          _row('b1', 'RAYO DE TITANIO 201MM 14G'),
        ]),
        // La página 2 no carga nada que la sonda pueda informar.
      };
      final page = _FakePage(portal: portal);
      final reading =
          await _reader(page, probe: prefixProbe()).read(_target, 'rayo 262');
      expect(page.loads, <String>[
        url('rayo 262'),
        url('rayo'),
        url('rayo', 2),
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('con algo que mostrar, lee unas pocas páginas y no todo el catálogo',
        () async {
      final portal = <String, Map<String, Object?>>{
        for (var pageNo = 1; pageNo <= 20; pageNo += 1)
          url('camara', pageNo): _portalReport(<Map<String, Object?>>[
            _row('a$pageNo', 'CAMARA 26 X 1.95 V/AUTO $pageNo'),
            _row('b$pageNo', 'CAMARA 29 X 2.10 V/AUTO $pageNo'),
          ]),
      };
      final page = _FakePage(portal: portal);
      final reading =
          await _reader(page, probe: prefixProbe()).read(_target, 'cámaras');
      expect(page.loads, <String>[
        for (var pageNo = 1; pageNo <= 5; pageNo += 1) url('camara', pageNo),
      ]);
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers, hasLength(SupplierStoreBrowserReading.maxOffers));
    });

    test('con la sesión caída entra por el transporte declarado y lee',
        () async {
      // El formulario del portal envía por HTTP: sólo la declaración del
      // dueño (páginas exactas, destino exacto) deja entrar sin una persona.
      const declared = SupplierLegacyLoginTransport(
        canonicalOrigin: _origin,
        pageUrls: <String>['$_origin/login/'],
        actionUrl: 'http://www.proveedor.cl/aplicaciones/valida_ingreso.asp',
      );
      final first = url('camara 29');
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          first: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
        },
        loginCapability: 'insecure-action',
      )..afterLogin = (page) {
          page.portal = <String, Map<String, Object?>>{
            first: _portalReport(<Map<String, Object?>>[
              _row('13166', 'CAMARA 29 X 1.75/2.20 V/AUTO 48mm', price: 2290),
            ]),
          };
        };
      final asks = <String>[];
      final reading = await _reader(
        page,
        probe: prefixProbe(),
        withCredential: true,
        credentialAsks: asks,
        legacyTransport: declared,
      ).read(_accountTarget, 'cámara 29');
      expect(page.loads, <String>[first, '$_origin/login/', first]);
      expect(asks, <String>['$_supplierId|$_origin']);
      // El script que rellena recibe la página y el destino exactos.
      expect(page.submitted.single, contains(declared.actionUrl));
      expect(page.submitted.single, contains('$_origin/login/'));
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.sku, '13166');
      expect(reading.accountSession, SupplierAccountSession.signedIn);
    });

    test('sin esa declaración, el mismo portal sigue necesitando a una persona',
        () async {
      final first = url('camara 29');
      final page = _FakePage(
        portal: <String, Map<String, Object?>>{
          first: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
        },
        loginCapability: 'insecure-action',
      );
      final asks = <String>[];
      final reading = await _reader(
        page,
        probe: prefixProbe(),
        withCredential: true,
        credentialAsks: asks,
      ).read(_accountTarget, 'cámara 29');
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(asks, isEmpty);
      expect(page.submitted, isEmpty);
      expect(reading.accountSession, SupplierAccountSession.signedOut);
    });
  });

  group('la lectura de cada día, por código', () {
    // Lo que una página de resultados de la tienda muestra para un código.
    const code = 'ABC 12';
    const found = '$_origin/buscar?tipo=producto&q=ABC+12';

    Map<String, Object?> card(String name, {String? sku, num? price}) =>
        <String, Object?>{..._offer(name, price: price ?? 2500), 'sku': sku};

    _FakePage store({
      List<Object?> offers = const <Object?>[],
      bool noResults = false,
      String? session = 'signed_in',
      Map<String, int> httpStatus = const <String, int>{},
      Object? detect,
      bool asksToSignIn = false,
    }) =>
        _FakePage(
          detect:
              detect ?? _detected(session: 'signed_in', search: _searchForm),
          httpStatus: httpStatus,
          pages: <String, Map<String, Object?>>{
            found: <String, Object?>{
              // Sin ofertas, el lector no dice con qué método leyó.
              'method': offers.isEmpty ? null : 'page_cards',
              'offers': offers,
              'noResults': noResults,
              'hasLoginForm': asksToSignIn,
              'asksToSignIn': asksToSignIn,
              'session': session,
            },
          },
        );

    Future<SupplierStoreBrowserReading?> read(
      _FakePage page, {
      SupplierPortalProbe? probe,
      String asked = code,
      bool Function()? stillQuiet,
      List<String>? credentialAsks,
    }) =>
        // Con la clave guardada a mano: igual no se usa.
        _reader(
          page,
          probe: probe,
          withCredential: true,
          credentialAsks: credentialAsks,
        ).readCode(
          _accountTarget,
          asked,
          name: 'Cadena Neco 9v',
          stillQuiet: stillQuiet ?? () => true,
        );

    test('trae sólo la de ese código, y con dos páginas', () async {
      final page = store(offers: <Object?>[
        card('Cadena 9v', sku: 'abc12', price: 4990),
        card('Otra', sku: 'ABC 123'),
      ]);
      final reading = (await read(page))!;
      expect(reading.status, SupplierStoreBrowserStatus.ok);
      expect(reading.offers.single.price, 4990);
      expect(reading.offers.single.sku, code);
      expect(reading.accountSession, SupplierAccountSession.signedIn);
      expect(page.loads, <String>['$_origin/', found]);
      expect(page.closed, isTrue);
    });

    test('una sola tarjeta sin código a la vista es la que se buscó', () async {
      final one = (await read(store(offers: <Object?>[card('Cadena 9v')])))!;
      expect(one.offers.single.sku, code);

      final two = (await read(store(offers: <Object?>[
        card('Cadena 9v', price: 4990),
        card('Cadena 10v', price: 5990),
      ])))!;
      expect(two.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('«no hay» es que no la muestra; una página callada no dice nada',
        () async {
      final none = (await read(store(noResults: true)))!;
      expect(none.status, SupplierStoreBrowserStatus.noMatches);
      expect(none.accountSession, SupplierAccountSession.signedIn);
      expect(
          (await read(store(offers: <Object?>[card('Otra', sku: 'XYZ')])))!
              .status,
          SupplierStoreBrowserStatus.noMatches);
      expect(
          (await read(store()))!.status, SupplierStoreBrowserStatus.unreadable);
    });

    test('nunca inicia una sesión: si la tienda la pide, termina', () async {
      for (final page in <_FakePage>[
        store(
          detect: _detected(
            session: 'signed_out',
            search: _searchForm,
            hasLoginForm: true,
            loginUrl: '$_origin/login/',
          ),
        ),
        store(asksToSignIn: true),
        store(offers: <Object?>[card('x', sku: code)], session: 'signed_out'),
      ]) {
        final asks = <String>[];
        final reading = (await read(page, credentialAsks: asks))!;
        expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
        expect(reading.accountSession, SupplierAccountSession.signedOut);
        expect(reading.offers, isEmpty);
        expect(asks, isEmpty);
        expect(page.submitted, isEmpty);
      }
    });

    test('una sesión que nadie dice no es la de la cuenta', () async {
      final reading = (await read(store(
        offers: <Object?>[card('x', sku: code)],
        session: null,
        detect: _detected(
          session: 'signed_out',
          sessionIsGuess: true,
          search: _searchForm,
        ),
      )))!;
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
    });

    test('al primer límite o verificación, para', () async {
      for (final page in <_FakePage>[
        store(detect: _detected(challenge: true)),
        store(httpStatus: const <String, int>{'$_origin/': 429}),
        store(httpStatus: const <String, int>{'$_origin/': 403}),
        store(httpStatus: const <String, int>{found: 429}),
      ]) {
        final reading = (await read(page))!;
        expect(reading.status, SupplierStoreBrowserStatus.blocked);
      }
      final once = store(detect: _detected(challenge: true));
      await read(once);
      expect(once.loads, <String>['$_origin/']);
      expect(
        (await read(store(
          httpStatus: const <String, int>{'$_origin/': 503},
        )))!
            .status,
        SupplierStoreBrowserStatus.siteDown,
      );
    });

    test('si alguien vuelve al computador, se suelta entre páginas', () async {
      var asks = 0;
      final page = store(offers: <Object?>[card('x', sku: code)]);
      // Tranquilo al abrir; ya no después de la portada.
      final reading = await read(page, stillQuiet: () => (asks += 1) < 2);
      expect(reading, isNull);
      expect(page.loads, <String>['$_origin/']);
      expect(page.closed, isTrue);

      final never = store();
      expect(await read(never, stillQuiet: () => false), isNull);
      expect(never.loads, isEmpty);
    });

    test('si alguien pregunta por esa tienda, le cede el turno', () async {
      final queue = SupplierPortalNavigationQueue();
      final opened = Completer<void>();
      final page = store(offers: <Object?>[card('x', sku: code)]);
      var pages = 0;
      final reader = SupplierStoreBrowserReader(
        openPage: () async {
          if ((pages += 1) == 1) await opened.future;
          return page;
        },
        portalProbe: (_) async => null,
        navigationQueue: queue,
        loadAsset: (asset) async => '',
        portalSettle: Duration.zero,
        pageSettle: Duration.zero,
        betweenPages: Duration.zero,
      );
      final daily = reader.readCode(
        _accountTarget,
        code,
        name: 'x',
        stillQuiet: () => true,
      );
      await Future<void>.delayed(Duration.zero);
      final asked = queue.run(_supplierId, () async => 'la de la persona');
      await Future<void>.delayed(Duration.zero);
      opened.complete();
      expect(await daily, isNull);
      expect(await asked, 'la de la persona');
      // Alcanzó a cargar la portada, y no pidió nada más.
      expect(page.loads, <String>['$_origin/']);
    });

    test('a la conexión de la tienda le pide el código, no una frase',
        () async {
      const woo = SupplierStoreBrowserMethod.wooCommerce;
      final page = _FakePage(
        detect: _detected(
          session: 'signed_in',
          platforms: const <String>[woo],
        ),
        api: <String, Map<String, Object?>>{
          woo: <String, Object?>{
            'outcome': 'read',
            'offers': <Object?>[card('Cadena', sku: code, price: 3900)],
          },
        },
      );
      final reading = (await read(page))!;
      expect(reading.method, woo);
      expect(reading.offers.single.price, 3900);
      expect(page.byCode, <String>[woo]);
      expect(page.apiCalls, <String>['$woo:$code']);
      expect(page.loads, <String>['$_origin/']);

      // Una tienda que ignora el filtro trae otras cosas: no es «no hay».
      page.api = <String, Map<String, Object?>>{
        woo: <String, Object?>{
          'outcome': 'read',
          'offers': <Object?>[card('Otra', sku: 'XYZ')],
        },
      };
      expect((await read(page))!.status, SupplierStoreBrowserStatus.unreadable);
      page.api = <String, Map<String, Object?>>{
        woo: const <String, Object?>{'outcome': 'absent', 'httpStatus': 429},
      };
      expect((await read(page))!.status, SupplierStoreBrowserStatus.blocked);

      // Una conexión que la tienda no tiene también dice «prohibido»: se mira
      // su buscador, y no se la hace descansar.
      final without = store(offers: <Object?>[card('Cadena', sku: code)])
        ..detect = _detected(
          session: 'signed_in',
          platforms: const <String>[woo],
          search: _searchForm,
        )
        ..api = <String, Map<String, Object?>>{
          woo: const <String, Object?>{'outcome': 'absent', 'httpStatus': 403},
        };
      final searched = (await read(without))!;
      expect(searched.status, SupplierStoreBrowserStatus.ok);
      expect(searched.method, SupplierStoreBrowserMethod.pageCards);
    });

    test('un portal con tabla: por código, y si falla, por el nombre',
        () async {
      const byCode = 'http://portal.cl/cod.asp?c=9938';
      const byName = 'http://portal.cl/catalogo.asp?q=cadena+neco+9v';
      final page = _FakePage(portal: <String, Map<String, Object?>>{
        byCode: _portalReport(<Map<String, Object?>>[
          _row('9938', 'EJE SELLADO', price: 6061),
        ]),
      });
      final direct = (await read(page, probe: _portalProbe(), asked: '9938'))!;
      expect(direct.offers.single.price, 6061);
      expect(direct.offers.single.priceNote, 'neto');
      expect(direct.accountSession, SupplierAccountSession.signedIn);
      expect(page.loads, <String>[byCode]);

      // Su página por código contesta con un error de su base.
      final broken = _FakePage(portal: <String, Map<String, Object?>>{
        byCode: _portalReport(const <Map<String, Object?>>[]),
        byName: _portalReport(<Map<String, Object?>>[
          _row('99381', 'EJE PARECIDO', price: 1),
          _row('9938', 'EJE SELLADO', price: 6061),
        ]),
      });
      final other = (await read(broken, probe: _portalProbe(), asked: '9938'))!;
      expect(other.offers.single.price, 6061);
      expect(broken.loads, <String>[byCode, byName]);

      final out = _FakePage(portal: <String, Map<String, Object?>>{
        byCode: _portalReport(const <Map<String, Object?>>[], loggedOut: true),
      });
      final asks = <String>[];
      final reading = (await read(
        out,
        probe: _portalProbe(),
        asked: '9938',
        credentialAsks: asks,
      ))!;
      expect(reading.status, SupplierStoreBrowserStatus.loginRequired);
      expect(out.loads, <String>[byCode]);
      expect(asks, isEmpty);
    });
  });
}
