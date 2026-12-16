import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/service_price.dart';

/// Lee y decide los precios de servicios (20261216234000).
class ServicePricesService {
  ServicePricesService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sube cada vez que cambia la lista: la copia del catálogo y la franja de
  /// Servicios se leen de nuevo.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<ServicePrices> load() async {
    final prices =
        ServicePrices.fromMap(await _supabase.rpc('service_prices_v1'));
    if (prices == null) {
      throw const FormatException('service_prices_v1 sin lista');
    }
    return prices;
  }

  /// Cambia la lista: todos o ninguno. Con [reopen] es un «Deshacer», y las
  /// propuestas vuelven.
  Future<void> apply(
    List<ServicePriceEdit> edits, {
    bool reopen = false,
  }) async {
    await _supabase.rpc('service_prices_apply_v1', params: {
      'p_changes': [
        for (final edit in edits)
          {
            'product_id': edit.id,
            'price': edit.price.round(),
            'seen': edit.seen,
          },
      ],
      'p_reopen': reopen,
    });
    changes.value++;
  }

  /// «Queda igual»: la propuesta no se vuelve a ofrecer.
  Future<void> keep(String productId, {bool undo = false}) async {
    await _supabase.rpc('service_price_keep_v1', params: {
      'p_product_id': productId,
      'p_undo': undo,
    });
    changes.value++;
  }

  /// Lo que cobra otro taller, por uno o varios servicios.
  Future<void> addMarket({
    required String source,
    required Map<String, double> prices,
    String? place,
    String? url,
  }) =>
      _supabase.rpc('service_market_prices_add_v1', params: {
        'p_source': source,
        'p_prices': [
          for (final MapEntry(key: productId, value: price) in prices.entries)
            {'product_id': productId, 'price': price.round()},
        ],
        'p_place': place,
        'p_url': url,
      });

  Future<void> removeMarket(String id) =>
      _supabase.rpc('service_market_price_remove_v1', params: {'p_id': id});

  /// Alguien cambió la lista mientras se miraba.
  static bool isOutdated(Object error) =>
      error is PostgrestException &&
      (error.code == 'PT409' ||
          error.message.contains('service_prices_changed'));
}
