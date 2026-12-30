import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/supplier_store_browser_reader.dart';
import '../../../shared/services/supplier_store_browser_reading.dart';
import '../models/ai_agent_gateway_contracts.dart';
import 'ai_supplier_store_browser_tool.dart';

/// Lo que la base pide leer hoy: una cosa que falta, en la tienda de su
/// proveedor. El sitio sale de la ficha y se comprueba otra vez al leer.
@immutable
class SupplierStoreDailyRead {
  const SupplierStoreDailyRead({
    required this.readId,
    required this.code,
    required this.productName,
    required this.target,
  });

  final String readId;
  final String code;
  final String productName;
  final SupplierStoreBrowserTarget target;

  static SupplierStoreDailyRead? parse(Object? raw) {
    if (raw is! Map) return null;
    final readId = raw['readId'];
    final supplierId = raw['supplierId'];
    final supplierName = raw['supplierName'];
    final code = raw['code'];
    final productName = raw['productName'];
    final origin = supplierStoreOrigin(raw['website']);
    final method = raw['browserMethod'];
    if (readId is! String ||
        !isAIAgentGatewayOpaqueId(readId) ||
        supplierId is! String ||
        !isAIAgentGatewayOpaqueId(supplierId) ||
        supplierName is! String ||
        supplierName.trim().isEmpty ||
        code is! String ||
        code.trim().length < 2 ||
        productName is! String ||
        origin == null) {
      return null;
    }
    return SupplierStoreDailyRead(
      readId: readId,
      code: code.trim(),
      productName: productName.trim(),
      target: SupplierStoreBrowserTarget(
        supplierId: supplierId,
        supplierName: supplierName.trim(),
        origin: origin,
        knownMethod:
            method is String && SupplierStoreBrowserMethod.all.contains(method)
                ? method
                : null,
        hasAccount: true,
        // Nadie está delante: con la sesión que haya, y si no hay, otro día.
        signInMayBeTried: false,
      ),
    );
  }
}

/// `supplier_store_next_read_v1`: qué leer ahora, o cuánto esperar.
typedef SupplierStoreNextRead = Future<Object?> Function({
  required String device,
  required int idleSeconds,
});

/// `supplier_store_read_done_v1`. Con [reading] nulo, alguien volvió y se soltó.
typedef SupplierStoreReadDone = Future<Object?> Function({
  required String readId,
  required SupplierStoreBrowserReading? reading,
  required String origin,
});

typedef SupplierStoreCodeRead
    = Future<({SupplierStoreBrowserReading? reading, String origin})> Function(
  SupplierStoreBrowserTarget target,
  String code, {
  required String name,
  required bool Function() stillQuiet,
});

/// Lee en las tiendas de los proveedores lo que falta comprar, una vez al día
/// y de a una cosa (R-301, 2026-12-30).
///
/// La base decide qué, cuándo y cuánto. Este computador pregunta sólo cuando
/// nadie lo está usando, lee en el navegador sin ventana y suelta la lectura
/// si alguien vuelve. Un corte o un error no se reintenta: se pregunta más
/// tarde.
class SupplierStoreDailyReads {
  SupplierStoreDailyReads({
    required String tenantId,
    required Future<String> Function() device,
    required Duration Function() idleFor,
    required SupplierStoreNextRead next,
    required SupplierStoreCodeRead read,
    required SupplierStoreReadDone done,
  })  : _tenantId = tenantId,
        _device = device,
        _idleFor = idleFor,
        _next = next,
        _read = read,
        _done = done;

  /// Recién abierta la app, alguien la va a usar.
  static const Duration firstAsk = Duration(minutes: 5);

  /// Antes de esto no se le pregunta nada a la base: alguien está trabajando.
  static const Duration quiet = Duration(minutes: 2);
  static const Duration _afterAnError = Duration(minutes: 30);
  static const Duration _longest = Duration(hours: 6);

  final String _tenantId;
  final Future<String> Function() _device;
  final Duration Function() _idleFor;
  final SupplierStoreNextRead _next;
  final SupplierStoreCodeRead _read;
  final SupplierStoreReadDone _done;

  Timer? _timer;
  bool _closed = false;

  void start() => _askIn(firstAsk);

  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
  }

  bool _stillQuiet() => !_closed && _idleFor() >= quiet;

  void _askIn(Duration wait) {
    if (_closed) return;
    _timer?.cancel();
    _timer = Timer(wait, () => unawaited(_turn()));
  }

  Future<void> _turn() async {
    final idle = _idleFor();
    if (idle < quiet) {
      _askIn(quiet - idle + const Duration(seconds: 5));
      return;
    }
    var wait = _afterAnError;
    try {
      wait = await _oneRead(idle);
    } on PostgrestException catch (error) {
      // Esta persona no ve las compras, o esa base todavía no lo tiene.
      if (error.code == '42501' || error.code == 'PGRST202') close();
    } catch (error) {
      if (kDebugMode) {
        debugPrint('🛒 Lectura del día sin terminar: ${error.runtimeType}');
      }
    }
    _askIn(wait);
  }

  Future<Duration> _oneRead(Duration idle) async {
    final answer = await _next(
      device: await _device(),
      idleSeconds: idle.inSeconds,
    );
    if (answer is! Map || answer['authorityTenantId'] != _tenantId) {
      return _afterAnError;
    }
    final asked = SupplierStoreDailyRead.parse(answer['read']);
    if (asked == null) return _waitIn(answer);
    final result = await _read(
      asked.target,
      asked.code,
      name: asked.productName,
      stillQuiet: _stillQuiet,
    );
    // Se anota aunque la sesión haya cambiado: si ya no es la misma persona, la
    // base lo rechaza y la lectura vence sola.
    return _waitIn(await _done(
      readId: asked.readId,
      reading: result.reading,
      origin: result.origin,
    ));
  }

  static Duration _waitIn(Object? answer) {
    final wait = answer is Map ? answer['wait'] : null;
    if (wait is! num || !wait.isFinite) return _afterAnError;
    final asked = Duration(seconds: wait.ceil());
    if (asked < const Duration(minutes: 1)) return const Duration(minutes: 1);
    return asked > _longest ? _longest : asked;
  }
}

/// La lectura del día conectada a la base de verdad.
SupplierStoreDailyReads buildSupplierStoreDailyReads({
  required String tenantId,
  required SupplierStoreBrowserClientTool tool,
  required Future<String> Function() device,
  required Duration Function() idleFor,
  SupabaseClient? client,
}) {
  SupabaseClient supabase() => client ?? Supabase.instance.client;
  return SupplierStoreDailyReads(
    tenantId: tenantId,
    device: device,
    idleFor: idleFor,
    read: tool.readCode,
    next: ({required device, required idleSeconds}) => supabase().rpc(
      'supplier_store_next_read_v1',
      params: <String, dynamic>{
        'p_device': device,
        'p_idle_seconds': idleSeconds,
      },
    ),
    done: ({required readId, required reading, required origin}) =>
        supabase().rpc(
      'supplier_store_read_done_v1',
      params: <String, dynamic>{
        'p_read_id': readId,
        'p_status': reading?.status.wireName ?? 'left',
        'p_offers': <Map<String, Object?>>[
          for (final offer
              in reading?.offers ?? const <SupplierStoreBrowserOffer>[])
            offer.toJson(),
        ],
        'p_origin': origin,
        'p_browser_method':
            reading?.status.isGood == true ? reading?.method : null,
        'p_account_session': reading?.accountSession,
        'p_reader_version': reading == null ? null : supplierStoreReaderVersion,
      },
    ),
  );
}
