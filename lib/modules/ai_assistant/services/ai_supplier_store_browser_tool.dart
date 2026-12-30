import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/browser_supplier_credential_resolver.dart';
import '../../../shared/services/supplier_availability_service.dart';
import '../../../shared/services/supplier_legacy_login_policy.dart';
import '../../../shared/services/supplier_site_reachability.dart';
import '../../../shared/services/supplier_store_browser_reader.dart';
import '../../../shared/services/supplier_store_browser_reading.dart';
import '../../purchases/services/supplier_credential_service.dart';
import '../models/ai_agent_gateway_contracts.dart';
import '../models/ai_assistant_client_tool.dart';

/// Lee una tienda. `otherNames` es la misma pregunta con los otros nombres de
/// la pieza.
typedef SupplierStoreBrowserRead = Future<SupplierStoreBrowserReading> Function(
  SupplierStoreBrowserTarget target,
  String query, {
  List<String> otherNames,
});

/// Los otros nombres de la pieza que manda el servidor, limpios. Lo que no
/// tenga esa forma se ignora: la pregunta tal cual alcanza para leer.
List<String> supplierOtherNames(Object? raw) => <String>[
      if (raw is List)
        for (final name in raw.whereType<String>())
          if (name.trim().length >= 2 && name.trim().length <= 120) name.trim(),
    ].take(2).toList(growable: false);

/// Lee una sola cosa por su código, con la sesión que haya y sin iniciar una
/// (`SupplierStoreBrowserReader.readCode`).
typedef SupplierStoreBrowserCodeRead = Future<SupplierStoreBrowserReading?>
    Function(
  SupplierStoreBrowserTarget target,
  String code, {
  required String name,
  required bool Function() stillQuiet,
});

typedef SupplierStoreBrowserRecord = Future<void> Function({
  required String requestId,
  required SupplierStoreBrowserTarget target,
  required String query,
  required SupplierStoreBrowserReading reading,
});

/// El origen HTTPS del sitio guardado en la ficha del proveedor, o null.
typedef SupplierRegisteredOrigin = Future<String?> Function(String supplierId);

/// El origen HTTPS del portal donde el taller tiene su cuenta con ese
/// proveedor, o null si no hay una sola o quien pregunta no puede verla.
typedef SupplierAccountOrigin = Future<String?> Function(String supplierId);

/// Si un sitio abre desde este equipo. Ver [supplierSiteOpensFromHere].
typedef SupplierSiteProbe = Future<bool> Function(String origin);

/// Guarda el armazón de la página que el lector no entendió.
typedef SupplierUnreadablePageNote = Future<void> Function({
  required String supplierId,
  required Map<String, Object?> page,
});

/// Lo que el servidor pide leer: una búsqueda y hasta cinco proveedores.
@immutable
class SupplierStoreBrowserRequest {
  const SupplierStoreBrowserRequest({
    required this.query,
    required this.stores,
    this.otherNames = const <String>[],
  });

  final String query;
  final List<String> otherNames;
  final List<SupplierStoreBrowserTarget> stores;

  static const int maxStores = 5;

  /// Un pedido con otra forma no se corre a medias: se ignora entero.
  static SupplierStoreBrowserRequest? parse(Map<String, Object?> input) {
    final query = input['query'];
    final stores = input['stores'];
    if (query is! String ||
        query.trim().length < 2 ||
        query.trim().length > 120 ||
        stores is! List ||
        stores.isEmpty ||
        stores.length > maxStores) {
      return null;
    }
    final targets = <SupplierStoreBrowserTarget>[];
    final seen = <String>{};
    for (final raw in stores) {
      if (raw is! Map) return null;
      final supplierId = raw['supplierId'];
      final supplierName = raw['supplierName'];
      final origin = supplierStoreOrigin(raw['origin']);
      final method = raw['browserMethod'];
      if (supplierId is! String ||
          !isAIAgentGatewayOpaqueId(supplierId) ||
          !seen.add(supplierId) ||
          supplierName is! String ||
          supplierName.trim().isEmpty ||
          supplierName.length > 160 ||
          origin == null ||
          origin != raw['origin']) {
        return null;
      }
      // Si el taller compra ahí con cuenta, y si vale la pena intentar el
      // ingreso. Un servidor anterior no lo dice: se lee como antes.
      final hasAccount = raw['hasAccount'] == true;
      targets.add(SupplierStoreBrowserTarget(
        supplierId: supplierId,
        supplierName: supplierName.trim(),
        origin: origin,
        knownMethod:
            method is String && SupplierStoreBrowserMethod.all.contains(method)
                ? method
                : null,
        hasAccount: hasAccount,
        signInMayBeTried: hasAccount && raw['signIn'] == true,
      ));
    }
    return SupplierStoreBrowserRequest(
      query: query.trim(),
      otherNames: supplierOtherNames(input['otherNames']),
      stores: List<SupplierStoreBrowserTarget>.unmodifiable(targets),
    );
  }
}

/// El origen HTTPS de un sitio: `https://tienda.cl`, sin ruta, sin puerto raro
/// y sin credencial. Es la misma forma con que el servidor nombra la tienda
/// de un proveedor.
String? supplierStoreOrigin(Object? website) {
  if (website is! String) return null;
  var raw = website.trim();
  if (raw.isEmpty || raw.length > 300) return null;
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(raw)) {
    raw = 'https://$raw';
  }
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443 && uri.port != 80)) {
    return null;
  }
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (!RegExp(
          r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$')
      .hasMatch(host)) {
    return null;
  }
  // Un nombre público: ni una dirección IP ni un nombre de red interna.
  final tld = host.substring(host.lastIndexOf('.') + 1);
  if (!RegExp(r'^[a-z]{2,24}$').hasMatch(tld) ||
      const <String>{
        'localhost', 'local', 'internal', 'invalid', 'test', 'example', 'lan',
        'home', //
      }.contains(tld)) {
    return null;
  }
  return 'https://$host';
}

/// La herramienta de la app «leer la tienda de un proveedor en el navegador
/// del ERP» (R-81, 2026-12-13).
///
/// El servidor del asistente la pide cuando no puede leer a un proveedor: su
/// portal pide clave, su tienda está protegida o sólo contesta desde Chile.
/// Aquí se lee cada proveedor en un navegador sin ventana y se anota lo visto
/// con el id del pedido; el servidor lo recoge de la base. **La clave del
/// portal nunca sale de la app**, y al servidor llega sólo lo leído.
///
/// Sólo se navega al sitio guardado en la ficha del proveedor: lo que diga el
/// pedido se compara con la ficha antes de abrir nada. Donde el taller compra
/// con cuenta se lee el portal de esa cuenta, que puede ser otro sitio del
/// mismo proveedor (su tienda mayorista), y la lectura dice con qué sesión se
/// hizo: un precio leído sin la cuenta es el precio público.
class SupplierStoreBrowserClientTool implements AIAssistantClientToolRunner {
  SupplierStoreBrowserClientTool({
    required SupplierStoreBrowserRead read,
    required SupplierStoreBrowserRecord record,
    required SupplierRegisteredOrigin registeredOrigin,
    SupplierAccountOrigin? accountOrigin,
    SupplierSiteProbe? opensFromHere,
    SupplierUnreadablePageNote? notePage,
    SupplierStoreBrowserCodeRead? readCode,
  })  : _read = read,
        _readCode = readCode,
        _record = record,
        _registeredOrigin = registeredOrigin,
        _accountOrigin = accountOrigin,
        _opensFromHere = opensFromHere ?? supplierSiteOpensFromHere,
        _notePage = notePage;

  static const String toolName = 'supplier_store_browser';

  /// Esta app dice con qué sesión leyó e inicia la de la cuenta del taller.
  /// No es un pedido: es lo que el servidor necesita saber para mandar aquí
  /// a los proveedores con cuenta en vez de leer su precio público.
  static const String accountSessionCapability = 'supplier_account_session';

  final SupplierStoreBrowserRead _read;
  final SupplierStoreBrowserRecord _record;
  final SupplierRegisteredOrigin _registeredOrigin;
  final SupplierAccountOrigin? _accountOrigin;
  final SupplierSiteProbe _opensFromHere;
  final SupplierUnreadablePageNote? _notePage;
  final SupplierStoreBrowserCodeRead? _readCode;

  @override
  Set<String> get tools => const <String>{toolName, accountSessionCapability};

  @override
  Future<void> run(AIAssistantClientToolRequest request) async {
    if (request.tool != toolName) return;
    final input = SupplierStoreBrowserRequest.parse(request.input);
    if (input == null) return;
    // Cada proveedor en su propio navegador y a la vez: la cola es por
    // proveedor, y esperar uno no puede atrasar a otro.
    await Future.wait(<Future<void>>[
      for (final target in input.stores)
        _readOne(request.id, input.query, input.otherNames, target),
    ]);
  }

  Future<void> _readOne(
    String requestId,
    String query,
    List<String> otherNames,
    SupplierStoreBrowserTarget target,
  ) async {
    SupplierStoreBrowserReading reading;
    var read = target;
    try {
      final site = await _siteToRead(target);
      if (site == null) {
        reading = const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreadable,
        );
      } else {
        read = site;
        // Un sitio que no abre desde aquí se dice en segundos: el servidor se
        // lo pide a otro equipo de la tienda con lo que queda del plazo.
        reading = await _opensFromHere(read.origin)
            ? await _read(read, query, otherNames: otherNames)
            : const SupplierStoreBrowserReading.failed(
                SupplierStoreBrowserStatus.unreachable,
              );
      }
    } catch (_) {
      reading = const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    await _write(requestId, read, query, reading);
  }

  /// El sitio que se abre para [target]: el de su ficha, comprobado aquí, o
  /// el de la cuenta del taller. Null si el pedido no calza con la ficha.
  Future<SupplierStoreBrowserTarget?> _siteToRead(
    SupplierStoreBrowserTarget target,
  ) async {
    final registered = await _registeredOrigin(target.supplierId);
    if (registered == null || registered != target.origin) return null;
    return _withAccountPortal(target);
  }

  /// Lee un sitio que no abre desde el equipo que preguntó (2026-12-14).
  ///
  /// [claim] toma el pedido, y sólo un equipo de la tienda lo consigue: se
  /// llama después de comprobar que el sitio abre desde aquí, para que no se
  /// lo quede uno que tampoco lo alcanza.
  Future<void> readForAnotherDevice({
    required String requestId,
    required String query,
    required SupplierStoreBrowserTarget target,
    required Future<bool> Function() claim,
    List<String> otherNames = const <String>[],
  }) async {
    final site = await _siteToRead(target);
    if (site == null || !await _opensFromHere(site.origin)) return;
    if (!await claim()) return;
    final reading = await _read(site, query, otherNames: otherNames);
    await _write(requestId, site, query, reading);
  }

  /// La lectura del día de una cosa que falta (R-301). El mismo sitio que se
  /// lee al preguntar —el de la ficha o el de la cuenta—, y no anota nada: lo
  /// hace quien la pidió. Con la lectura nula, alguien volvió al computador.
  Future<({SupplierStoreBrowserReading? reading, String origin})> readCode(
    SupplierStoreBrowserTarget target,
    String code, {
    required String name,
    required bool Function() stillQuiet,
  }) async {
    final read = _readCode;
    final site = await _siteToRead(target);
    if (read == null || site == null) {
      return (
        reading: const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreadable,
        ),
        origin: target.origin,
      );
    }
    if (!await _opensFromHere(site.origin)) {
      return (
        reading: const SupplierStoreBrowserReading.failed(
          SupplierStoreBrowserStatus.unreachable,
        ),
        origin: site.origin,
      );
    }
    final reading = await read(site, code, name: name, stillQuiet: stillQuiet);
    final page = reading?.pageSample;
    if (page != null) {
      try {
        await _notePage?.call(supplierId: site.supplierId, page: page);
      } catch (_) {
        // La muestra es para arreglar el lector.
      }
    }
    return (reading: reading, origin: site.origin);
  }

  Future<void> _write(
    String requestId,
    SupplierStoreBrowserTarget read,
    String query,
    SupplierStoreBrowserReading reading,
  ) async {
    try {
      await _record(
        requestId: requestId,
        target: read,
        query: query,
        reading: reading,
      );
    } catch (error) {
      // Sin anotar, el servidor dice que la lectura no llegó: nunca inventa
      // un resultado.
      if (kDebugMode) {
        debugPrint('🛒 No se pudo anotar la lectura del navegador: '
            '${error.runtimeType}');
      }
      return;
    }
    final page = reading.pageSample;
    final note = _notePage;
    if (page == null || note == null) return;
    try {
      await note(supplierId: read.supplierId, page: page);
    } catch (_) {
      // La muestra es para arreglar el lector; la lectura ya quedó anotada.
    }
  }

  /// Donde el taller tiene cuenta, el sitio que se lee es el de la cuenta.
  /// Casi siempre es el mismo de la ficha; cuando el proveedor atiende a sus
  /// mayoristas en otro sitio, el de la ficha sólo muestra precios públicos.
  Future<SupplierStoreBrowserTarget> _withAccountPortal(
    SupplierStoreBrowserTarget target,
  ) async {
    final lookup = _accountOrigin;
    if (!target.hasAccount || lookup == null) return target;
    String? portal;
    try {
      // Sólo un origen HTTPS ya limpio, como lo guarda la credencial: nada
      // que haya que corregir para poder navegarlo.
      final registered = await lookup(target.supplierId);
      portal = supplierStoreOrigin(registered);
      if (portal != registered) portal = null;
    } catch (_) {
      portal = null;
    }
    if (portal == null || portal == target.origin) return target;
    return SupplierStoreBrowserTarget(
      supplierId: target.supplierId,
      supplierName: target.supplierName,
      origin: portal,
      // Lo que se sabía era de la tienda pública, no de este sitio.
      hasAccount: true,
      signInMayBeTried: target.signInMayBeTried,
    );
  }
}

/// La herramienta armada con el navegador sin ventana y la base de verdad, o
/// null donde no hay navegador (la web del ERP).
SupplierStoreBrowserClientTool? buildSupplierStoreBrowserClientTool({
  required CurrentUserProfileService profileService,
  SupabaseClient? client,
}) {
  if (kIsWeb) return null;
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
    case TargetPlatform.windows:
      break;
    case TargetPlatform.linux:
    case TargetPlatform.fuchsia:
      return null;
  }
  SupabaseClient supabase() => client ?? Supabase.instance.client;
  final reader = SupplierStoreBrowserReader(
    openPage: HeadlessSupplierStorePage.open,
    portalProbe: (supplierId) => SupplierAvailabilityService(
      supabase(),
      tenantId: profileService.profile?.tenantId,
    ).storeReadingProbe(supplierId),
    // El transporte legacy que el dueño declaró para un portal: la misma
    // declaración, leída por la misma puerta, que usa el navegador visible.
    // El formulario de RBX envía por HTTP; sin esto el lector lo dejaba
    // «para una persona» y el asistente nunca entraba solo al portal donde
    // más compra el taller, que era justo lo pedido (2026-12-13).
    legacyTransport: (loadedUrl) => findSupplierLegacyLoginTransport(
      loadedUrl: loadedUrl,
      readDeclaration: (canonicalOrigin) async {
        final raw = await supabase().rpc(
          'supplier_legacy_transport_for_origin_v1',
          params: <String, dynamic>{'p_canonical_origin': canonicalOrigin},
        );
        if (raw is! Map || raw['status'] != 'declared') return null;
        final legacy = raw['legacy'];
        return legacy is Map
            ? legacy.map((key, value) => MapEntry('$key', value))
            : null;
      },
    ),
    // Revela una credencial administrada sólo para el origen HTTPS exacto que
    // el lector ya demostró seguro. El servicio vuelve a comprobar usuario,
    // taller, permiso y unicidad antes y después de leer el secreto.
    credentialResolver: ({required supplierId, required origin}) async {
      try {
        final credential = await resolveSupplierCredentialForOrigin(
          origin: origin,
          revealCredential: (canonicalOrigin) => SupplierCredentialService(
            profileService: profileService,
          ).revealPortalCredentialForOrigin(origin: canonicalOrigin),
        );
        return credential?.supplierId == supplierId ? credential : null;
      } catch (_) {
        // La recuperación mejora la disponibilidad; no es un atajo de
        // autoridad. Ante cualquier cambio de sesión o permiso, falla cerrada.
        return null;
      }
    },
  );
  return SupplierStoreBrowserClientTool(
    read: reader.read,
    readCode: reader.readCode,
    // El portal de la cuenta es dato de la credencial: lo ve sólo quien puede
    // administrarla, sin revelar usuario ni clave. Para los demás no hay
    // portal aparte, y tampoco habría con qué entrar.
    accountOrigin: (supplierId) async {
      try {
        final status = await SupplierCredentialService(
          profileService: profileService,
        ).getStatus(supplierId: supplierId);
        final portals = <String>{
          for (final credential in status.credentials)
            if (credential.kind == SupplierCredentialKind.portalPassword &&
                credential.originUrl != null)
              credential.originUrl!,
        };
        return portals.length == 1 ? portals.single : null;
      } catch (_) {
        return null;
      }
    },
    notePage: ({required supplierId, required page}) async {
      await supabase().rpc(
        'assistant_note_unreadable_supplier_page_v1',
        params: <String, dynamic>{'p_supplier_id': supplierId, 'p_page': page},
      );
    },
    registeredOrigin: (supplierId) async {
      // El taller de la sesión. Sin él no se navega a ninguna parte.
      final tenantId = profileService.profile?.tenantId;
      if (tenantId == null || tenantId.isEmpty) return null;
      final rows = await supabase()
          .from('suppliers')
          .select('website')
          .eq('tenant_id', tenantId)
          .eq('id', supplierId)
          .limit(1);
      return rows.isEmpty ? null : supplierStoreOrigin(rows.first['website']);
    },
    record: ({
      required requestId,
      required target,
      required query,
      required reading,
    }) async {
      await supabase().rpc(
        'assistant_record_supplier_store_reading_v1',
        params: <String, dynamic>{
          'p_supplier_id': target.supplierId,
          'p_query': query,
          'p_method': 'erp_browser',
          'p_status': reading.status.wireName,
          'p_offers': <Map<String, Object?>>[
            for (final offer in reading.offers) offer.toJson(),
          ],
          'p_origin': target.origin,
          'p_run_id': null,
          'p_read_by': 'erp_browser',
          'p_browser_method': reading.status.isGood ? reading.method : null,
          'p_request_id': requestId,
          // Con qué sesión se leyó, donde el taller tiene cuenta.
          'p_account_session': reading.accountSession,
          // Qué lector leyó: el servidor sólo da por cierto un «no tiene» de
          // uno que lo comprueba.
          'p_reader_version': supplierStoreReaderVersion,
        },
      );
    },
  );
}
