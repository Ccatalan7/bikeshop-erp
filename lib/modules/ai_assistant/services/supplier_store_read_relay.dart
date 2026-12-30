import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/device_identity.dart';
import '../../../shared/services/supplier_store_browser_reader.dart';
import '../../../shared/services/supplier_store_browser_reading.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../models/ai_agent_gateway_contracts.dart';
import 'ai_supplier_store_browser_tool.dart';
import 'supplier_store_daily_reads.dart';

/// Un pedido de otro equipo de la tienda: qué proveedor y qué buscar. El sitio
/// sale de la ficha del proveedor, nunca del pedido.
@immutable
class SupplierReadForAnotherDevice {
  const SupplierReadForAnotherDevice({
    required this.requestId,
    required this.query,
    required this.target,
    this.otherNames = const <String>[],
  });

  final String requestId;
  final String query;

  /// La misma pregunta con los otros nombres de la pieza.
  final List<String> otherNames;
  final SupplierStoreBrowserTarget target;

  /// Lo que contestó la base (`assistant_supplier_read_request_v1`), o null si
  /// no hay nada que leer, ya lo tomó otro o no es de esta tienda.
  static SupplierReadForAnotherDevice? parse(
    Object? answer, {
    required String tenantId,
  }) {
    if (answer is! Map || answer['authorityTenantId'] != tenantId) return null;
    final request = answer['request'];
    if (request is! Map) return null;
    final requestId = request['requestId'];
    final supplierId = request['supplierId'];
    final supplierName = request['supplierName'];
    final query = request['query'];
    final origin = supplierStoreOrigin(request['website']);
    final method = request['browserMethod'];
    if (requestId is! String ||
        !isAIAgentGatewayOpaqueId(requestId) ||
        supplierId is! String ||
        !isAIAgentGatewayOpaqueId(supplierId) ||
        supplierName is! String ||
        supplierName.trim().isEmpty ||
        query is! String ||
        query.trim().length < 2 ||
        origin == null) {
      return null;
    }
    final hasAccount = request['hasAccount'] == true;
    return SupplierReadForAnotherDevice(
      requestId: requestId,
      query: query.trim(),
      otherNames: supplierOtherNames(request['otherNames']),
      target: SupplierStoreBrowserTarget(
        supplierId: supplierId,
        supplierName: supplierName.trim(),
        origin: origin,
        knownMethod:
            method is String && SupplierStoreBrowserMethod.all.contains(method)
                ? method
                : null,
        hasAccount: hasAccount,
        signInMayBeTried:
            hasAccount && request['accountSignInMayBeTried'] == true,
      ),
    );
  }
}

/// La puerta de los pedidos en la base. Sin [requestId] dice cuál está
/// abierto; con [claim] lo toma, y sólo uno lo consigue.
typedef SupplierReadRequestDoor = Future<Object?> Function({
  String? requestId,
  required bool claim,
});

/// Lee para otro equipo de la tienda el sitio que desde allá no abre
/// (R-81, 2026-12-14).
///
/// Comercial Ciclo, a quien más cámaras le compra el taller, sólo contesta
/// desde Chile, y el dueño pregunta desde fuera. El ERP del taller está abierto
/// allá día y noche: recibe el pedido por el tema de cambios de la tienda,
/// comprueba que el sitio abre desde su red, lo toma y lo lee en el navegador
/// sin ventana, con la clave guardada, igual que si le hubieran preguntado a
/// él. Un equipo que tampoco alcanza el sitio no lo toma.
class SupplierStoreReadRelay {
  SupplierStoreReadRelay({
    required String tenantId,
    required SupplierStoreBrowserClientTool tool,
    required SupplierReadRequestDoor door,
  })  : _tenantId = tenantId,
        _tool = tool,
        _door = door;

  /// Cuántos sitios se leen a la vez para otros: este equipo también trabaja.
  static const int maxAtOnce = 2;

  final String _tenantId;
  final SupplierStoreBrowserClientTool _tool;
  final SupplierReadRequestDoor _door;
  final List<String?> _waiting = <String?>[];
  int _reading = 0;
  bool _closed = false;

  void close() {
    _closed = true;
    _waiting.clear();
  }

  /// Llegó un pedido. Sin [requestId] (se volvió de un corte) se pregunta cuál
  /// quedó abierto.
  Future<void> announced(String? requestId) async {
    if (_closed) return;
    if (_reading >= maxAtOnce) {
      // Espera su turno. Si mientras tanto venció o lo tomó otro, la base lo
      // dice cuando le toque.
      _waiting.add(requestId);
      return;
    }
    _reading += 1;
    try {
      await _serve(requestId);
    } on PostgrestException catch (error) {
      // Este usuario no ve las compras: no tiene nada que leer para otros.
      if (error.code == '42501') close();
    } catch (error) {
      if (kDebugMode) {
        debugPrint('🛒 Pedido de otro equipo sin leer: ${error.runtimeType}');
      }
    } finally {
      _reading -= 1;
      if (!_closed && _waiting.isNotEmpty) {
        unawaited(announced(_waiting.removeAt(0)));
      }
    }
  }

  Future<void> _serve(String? requestId) async {
    final offered = SupplierReadForAnotherDevice.parse(
      await _door(requestId: requestId, claim: false),
      tenantId: _tenantId,
    );
    if (offered == null || _closed) return;
    await _tool.readForAnotherDevice(
      requestId: offered.requestId,
      query: offered.query,
      otherNames: offered.otherNames,
      target: offered.target,
      claim: () async =>
          !_closed &&
          SupplierReadForAnotherDevice.parse(
                await _door(requestId: offered.requestId, claim: true),
                tenantId: _tenantId,
              ) !=
              null,
    );
  }
}

/// Mantiene el relevo escuchando mientras haya una sesión con tienda. Sólo en
/// un computador: un teléfono no gasta sus datos leyendo para otros.
class SupplierStoreReadRelayService {
  SupplierStoreReadRelayService({
    required CurrentUserProfileService profileService,
    bool readsEveryDay = kReleaseMode,
  })  : _profileService = profileService,
        _readsEveryDay = readsEveryDay;

  final CurrentUserProfileService _profileService;

  /// La lectura del día es de la app instalada: una de prueba corre contra la
  /// misma base y le abriría las tiendas al proveedor por su cuenta.
  final bool _readsEveryDay;
  SupplierStoreDailyReads? _daily;
  String? _boundTo;
  int _generation = 0;
  SupplierStoreReadRelay? _relay;
  TenantTableChangeSubscription? _subscription;

  static bool get _isComputer =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  /// Sigue a la sesión: se vuelve a suscribir sólo cuando cambia la persona o
  /// la tienda.
  void synchronize({required String? authUserId, required String? tenantId}) {
    if (!_isComputer) return;
    final key = authUserId == null || tenantId == null || tenantId.isEmpty
        ? null
        : '$authUserId|$tenantId';
    if (key == _boundTo) return;
    _boundTo = key;
    unawaited(_bind(key == null ? null : tenantId));
  }

  Future<void> dispose() async {
    _boundTo = null;
    await _bind(null);
  }

  Future<void> _bind(String? tenantId) async {
    final generation = _generation += 1;
    _relay?.close();
    _relay = null;
    _daily?.close();
    _daily = null;
    final previous = _subscription;
    _subscription = null;
    try {
      await previous?.unsubscribe();
    } catch (_) {
      // Un canal que ya se había cortado no tiene nada más que soltar.
    }
    if (tenantId == null || generation != _generation) return;
    final tool = buildSupplierStoreBrowserClientTool(
      profileService: _profileService,
    );
    if (tool == null) return;
    if (_readsEveryDay) {
      AppActivity.instance.attach();
      _daily = buildSupplierStoreDailyReads(
        tenantId: tenantId,
        tool: tool,
        device: DeviceIdentity.key,
        idleFor: () => AppActivity.instance.quietFor,
      )..start();
    }
    final client = Supabase.instance.client;
    final relay = SupplierStoreReadRelay(
      tenantId: tenantId,
      tool: tool,
      door: ({requestId, required claim}) => client.rpc(
        'assistant_supplier_read_request_v1',
        params: <String, dynamic>{
          'p_request_id': requestId,
          'p_claim': claim,
        },
      ),
    );
    try {
      final subscription = await TenantTableChanges.instance.listen(
        client: client,
        tenantId: tenantId,
        table: 'supplier_store_read_requests',
        event: PostgresChangeEvent.insert,
        readRows: false,
        onChange: (payload) =>
            unawaited(relay.announced(payload.newRecord['id']?.toString())),
        onReload: () => unawaited(relay.announced(null)),
      );
      if (generation != _generation) {
        relay.close();
        unawaited(subscription.unsubscribe());
        return;
      }
      _relay = relay;
      _subscription = subscription;
    } catch (error) {
      relay.close();
      if (kDebugMode) {
        debugPrint('🛒 Sin avisos para leer por otros equipos: '
            '${error.runtimeType}');
      }
    }
  }
}
