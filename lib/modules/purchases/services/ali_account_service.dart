import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ali_purchase_run.dart';
import '../models/ali_sale.dart';

/// La cuenta con que el taller compra en AliExpress, autorizada para leer
/// precios y pedidos por la vía oficial (20261228070000). La contraseña se
/// escribe en AliExpress y no pasa por aquí.
@immutable
class AliAccount {
  const AliAccount({
    required this.state,
    this.until,
    this.canConnect = false,
    this.showsPrices = false,
    this.readAt,
    this.reading = false,
    this.sale,
  });

  final AliAccountState state;

  /// Hasta cuándo se renueva sola. Después hay que autorizar otra vez.
  final DateTime? until;
  final bool canConnect;

  /// Lo que falta se valora con el precio de hoy (20261228100000).
  final bool showsPrices;

  /// Cuándo se leyeron los precios, y si se están leyendo ahora.
  final DateTime? readAt;
  final bool reading;

  /// La campaña de cupones con que cuenta el total del carro.
  final AliSale? sale;

  /// Con los mismos diez días con que avisa la campana.
  bool needsPerson(DateTime now) =>
      state != AliAccountState.active ||
      (until != null && until!.isBefore(now.add(const Duration(days: 10))));

  static AliAccount fromMap(Object? raw) {
    if (raw is! Map) throw const FormatException('Conexión sin estado');
    return AliAccount(
      state: switch (raw['state']) {
        'none' => AliAccountState.none,
        'active' => AliAccountState.active,
        'ended' => AliAccountState.ended,
        _ => throw const FormatException('Conexión sin estado'),
      },
      until: DateTime.tryParse(raw['until']?.toString() ?? ''),
      canConnect: raw['can_connect'] == true,
      showsPrices: raw['prices'] == true,
      readAt: DateTime.tryParse(raw['read_at']?.toString() ?? ''),
      reading: raw['reading'] == true,
      sale: AliSale.fromMap(raw['sale']),
    );
  }
}

enum AliAccountState { none, active, ended }

/// En qué va una compra que se trajo por su número (20261228220000).
enum AliPurchaseState { reading, ready, unpaid, cancelled, failed }

/// La compra de un número de pedido. AliExpress la parte en uno por vendedor:
/// con uno se encuentran los demás.
@immutable
class AliPurchase {
  const AliPurchase({
    required this.number,
    required this.state,
    this.orderId,
    this.ref,
    this.total,
    this.lines = 0,
    this.unknown = 0,
  });

  final String number;
  final AliPurchaseState state;

  /// El pedido al proveedor en que quedó, y cómo lo nombra el taller.
  final String? orderId;
  final String? ref;
  final int? total;
  final int lines;

  /// Las que todavía no tienen producto.
  final int unknown;

  static AliPurchase fromMap(Object? raw) {
    if (raw is! Map) throw const FormatException('Compra sin estado');
    final order = raw['order'];
    final lines = order is Map && order['lines'] is List
        ? order['lines'] as List
        : const [];
    return AliPurchase(
      number: '${raw['number']}',
      state: switch (raw['state']) {
        'ready' => AliPurchaseState.ready,
        'unpaid' => AliPurchaseState.unpaid,
        'cancelled' => AliPurchaseState.cancelled,
        'failed' => AliPurchaseState.failed,
        _ => AliPurchaseState.reading,
      },
      orderId: order is Map ? order['id'] as String? : null,
      ref: order is Map ? order['ref'] as String? : null,
      total: order is Map
          ? num.tryParse('${order['total'] ?? ''}')?.round()
          : null,
      lines: lines.length,
      unknown: lines
          .where((line) => line is Map && line['product_id'] == null)
          .length,
    );
  }
}

/// Por qué no se pudo empezar, en una etiqueta.
class AliAccountException implements Exception {
  const AliAccountException(this.label);

  final String label;

  @override
  String toString() => label;
}

class AliAccountService {
  SupabaseClient get _supabase => Supabase.instance.client;

  Future<AliAccount> load() async =>
      AliAccount.fromMap(await _supabase.rpc('aliexpress_connection_v1'));

  /// Pide leer los precios ahora. Falso si no hay cuenta conectada. Dos
  /// personas a la vez esperan la misma lectura.
  Future<bool> readPrices() async =>
      await _supabase.rpc('refresh_aliexpress_prices_v1') == true;

  /// Trae la compra de un número de pedido, o de un enlace que lo lleve. Los que
  /// encuentra el navegador del ERP no traen compras de hace meses.
  Future<AliPurchase> follow(String text, {bool byBrowser = false}) async {
    try {
      return AliPurchase.fromMap(await _supabase.rpc(
        'follow_aliexpress_order_v1',
        params: {'p_text': text, 'p_by': byBrowser ? 'browser' : 'person'},
      ));
    } on PostgrestException catch (error) {
      throw AliAccountException(switch (error.message) {
        'aliexpress_order_number_missing' => 'Falta el número del pedido',
        'aliexpress_order_not_ours' =>
          'Ese número no es un pedido de la cuenta conectada',
        'aliexpress_not_connected' => 'AliExpress sin conectar',
        _ => 'No se pudo traer',
      });
    }
  }

  /// Qué producto es cada opción que va a la confirmación: así la compra vuelve
  /// reconocida (20270101250000).
  Future<void> noteCheckout(Iterable<AliPurchaseStep> steps) async {
    final items = [
      for (final step in steps)
        if (step.exact && step.productId != null && step.units >= step.packs)
          {
            'item_id': step.itemId,
            'sku_id': step.skuId,
            'product_id': step.productId,
            'units': step.units ~/ step.packs,
          },
    ];
    if (items.isEmpty) return;
    await _supabase
        .rpc('note_aliexpress_checkout_v1', params: {'p_items': items});
  }

  Future<AliPurchase> purchase(String number) async =>
      AliPurchase.fromMap(await _supabase
          .rpc('aliexpress_purchase_v1', params: {'p_number': number}));

  /// La página de AliExpress donde una persona autoriza con la cuenta con que
  /// se compra. Sirve una vez y dura quince minutos.
  Future<Uri> authorizationUrl() async {
    String? reason;
    try {
      final response = await _supabase.functions
          .invoke('aliexpress-oauth', body: {'action': 'start'});
      final url = (response.data as Map?)?['url'] as String?;
      if (url != null) return Uri.parse(url);
    } on FunctionException catch (error) {
      if (error.details case final Map details) {
        reason = details['error'] as String?;
      }
    } catch (error) {
      debugPrint('[AliAccount] start failed: $error');
    }
    throw AliAccountException(switch (reason) {
      'app_key_missing' => 'Falta la clave de la aplicación de AliExpress',
      'app_secret_wrong' =>
        'La clave de la aplicación de AliExpress no calza: hay que pegarla de nuevo',
      'not_allowed' => 'Sin permiso para editar ajustes',
      _ => 'No se pudo abrir AliExpress',
    });
  }
}

/// La cuenta en el carro de AliExpress: si hay que autorizarla y de cuándo son
/// los precios. Sigue una lectura hasta que termina y avisa para recargar.
class AliAccountController extends ChangeNotifier {
  AliAccountController({
    AliAccountService? service,
    required this.onRead,
    this.every = const Duration(seconds: 4),
  }) : _service = service ?? AliAccountService();

  final AliAccountService _service;
  AliAccountService get service => _service;

  /// Llegaron precios nuevos.
  final VoidCallback onRead;
  final Duration every;

  AliAccount? _account;
  AliAccount? get account => _account;

  bool _opening = false, _waiting = false, _disposed = false;
  bool get opening => _opening;
  bool get reading => _account?.reading == true;

  Timer? _follow;
  int _looks = 0;

  /// Devuelve verdadero si recién quedó conectada.
  Future<bool> load() async {
    try {
      final before = _account;
      final account = await _service.load();
      if (_disposed) return false;
      _account = account;
      final connected = _waiting && !account.needsPerson(DateTime.now());
      if (connected) _waiting = false;
      if (before?.reading == true && !account.reading) onRead();
      _lookAgain();
      notifyListeners();
      return connected;
    } catch (error) {
      // Sin respuesta no se sabe si falta algo: no se muestra nada.
      debugPrint('[AliAccount] not loaded: $error');
      return false;
    }
  }

  /// Mira cada pocos segundos mientras se lee, hasta tres minutos.
  void _lookAgain() {
    _follow?.cancel();
    if (!reading) {
      _looks = 0;
    } else if (++_looks * every.inSeconds <= 180) {
      _follow = Timer(every, () => unawaited(load()));
    }
  }

  /// Abre AliExpress para autorizar. Devuelve qué falló, o nulo.
  Future<String?> connect(Future<bool> Function(Uri url) open) async {
    if (_opening) return null;
    _opening = true;
    notifyListeners();
    try {
      _waiting = await open(await _service.authorizationUrl());
      return _waiting ? null : 'No se pudo abrir AliExpress';
    } on AliAccountException catch (error) {
      return error.label;
    } catch (error) {
      debugPrint('[AliAccount] not opened: $error');
      return 'No se pudo abrir AliExpress';
    } finally {
      _opening = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> readPrices() async {
    if (reading) return null;
    try {
      if (!await _service.readPrices()) return 'AliExpress sin conectar';
      await load();
      return null;
    } catch (error) {
      debugPrint('[AliAccount] prices not asked: $error');
      return 'No se pudieron leer los precios';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _follow?.cancel();
    super.dispose();
  }
}
