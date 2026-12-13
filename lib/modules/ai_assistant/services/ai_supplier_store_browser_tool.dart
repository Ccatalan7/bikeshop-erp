import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/browser_supplier_credential_resolver.dart';
import '../../../shared/services/supplier_availability_service.dart';
import '../../../shared/services/supplier_store_browser_reader.dart';
import '../../../shared/services/supplier_store_browser_reading.dart';
import '../../purchases/services/supplier_credential_service.dart';
import '../models/ai_agent_gateway_contracts.dart';
import '../models/ai_assistant_client_tool.dart';

typedef SupplierStoreBrowserRead = Future<SupplierStoreBrowserReading> Function(
    SupplierStoreBrowserTarget target, String query);

typedef SupplierStoreBrowserRecord = Future<void> Function({
  required String requestId,
  required SupplierStoreBrowserTarget target,
  required String query,
  required SupplierStoreBrowserReading reading,
});

/// El origen HTTPS del sitio guardado en la ficha del proveedor, o null.
typedef SupplierRegisteredOrigin = Future<String?> Function(String supplierId);

/// Lo que el servidor pide leer: una búsqueda y hasta cinco proveedores.
@immutable
class SupplierStoreBrowserRequest {
  const SupplierStoreBrowserRequest({
    required this.query,
    required this.stores,
  });

  final String query;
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
      targets.add(SupplierStoreBrowserTarget(
        supplierId: supplierId,
        supplierName: supplierName.trim(),
        origin: origin,
        knownMethod:
            method is String && SupplierStoreBrowserMethod.all.contains(method)
                ? method
                : null,
      ));
    }
    return SupplierStoreBrowserRequest(
      query: query.trim(),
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
/// pedido se compara con la ficha antes de abrir nada.
class SupplierStoreBrowserClientTool implements AIAssistantClientToolRunner {
  SupplierStoreBrowserClientTool({
    required SupplierStoreBrowserRead read,
    required SupplierStoreBrowserRecord record,
    required SupplierRegisteredOrigin registeredOrigin,
  })  : _read = read,
        _record = record,
        _registeredOrigin = registeredOrigin;

  static const String toolName = 'supplier_store_browser';

  final SupplierStoreBrowserRead _read;
  final SupplierStoreBrowserRecord _record;
  final SupplierRegisteredOrigin _registeredOrigin;

  @override
  Set<String> get tools => const <String>{toolName};

  @override
  Future<void> run(AIAssistantClientToolRequest request) async {
    if (request.tool != toolName) return;
    final input = SupplierStoreBrowserRequest.parse(request.input);
    if (input == null) return;
    // Cada proveedor en su propio navegador y a la vez: la cola es por
    // proveedor, y esperar uno no puede atrasar a otro.
    await Future.wait(<Future<void>>[
      for (final target in input.stores)
        _readOne(request.id, input.query, target),
    ]);
  }

  Future<void> _readOne(
    String requestId,
    String query,
    SupplierStoreBrowserTarget target,
  ) async {
    SupplierStoreBrowserReading reading;
    try {
      final registered = await _registeredOrigin(target.supplierId);
      reading = registered != null && registered == target.origin
          ? await _read(target, query)
          : const SupplierStoreBrowserReading.failed(
              SupplierStoreBrowserStatus.unreadable,
            );
    } catch (_) {
      reading = const SupplierStoreBrowserReading.failed(
        SupplierStoreBrowserStatus.unreadable,
      );
    }
    try {
      await _record(
        requestId: requestId,
        target: target,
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
    }
  }
}

/// La herramienta armada con el navegador sin ventana y la base de verdad, o
/// null donde no hay navegador (la web del ERP).
AIAssistantClientToolRunner? buildSupplierStoreBrowserClientTool({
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
    portalProbe: (supplierId) =>
        SupplierAvailabilityService(supabase()).storeReadingProbe(supplierId),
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
        },
      );
    },
  );
}
