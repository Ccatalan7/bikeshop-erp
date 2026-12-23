import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/inventory/models/service_price.dart';
import 'package:vinabike_erp/modules/inventory/services/service_prices_service.dart';

/// Responde como `service_prices_v1` y sus comandos (20261216234000) sin una
/// base. Todo taller, precio y cantidad es inventado.
class FakeServicePricesService implements ServicePricesService {
  FakeServicePricesService({List<Map<String, Object?>>? services})
      : services = services ?? defaultServices();

  List<Map<String, Object?>> services;

  /// Como `install_prices_v1`; vacío, como una base que no los tiene.
  List<Map<String, Object?>> installs = [];
  bool canDecide = true;
  Object? loadError;
  Object? writeError;
  int loads = 0;
  int _ids = 0;

  /// Cada comando, en orden.
  final commands = <String>[];

  static Map<String, Object?> service(
    String id,
    String name, {
    double price = 10000,
    double perMonth = 2,
    double? charged,
    int times = 0,
    int above = 0,
    int below = 0,
    bool onWeb = true,
    double? next,
    String reason = 'Queda al precio de los demás',
    Map<String, double> market = const {},
    Map<String, Object?>? changed,
  }) =>
      {
        'product_id': id,
        'name': name,
        'price': price,
        'on_web': onWeb,
        'per_month': perMonth,
        'charged': charged,
        'times': times,
        'above': above,
        'below': below,
        'market': <Map<String, Object?>>[
          for (final (index, MapEntry(key: shop, value: other))
              in market.entries.indexed)
            {
              'id': '$id-$index',
              'source': shop,
              'price': other,
              'read_on': '2026-12-16',
              if (index == 0) 'url': 'https://example.com/precios',
            },
        ],
        'proposal': next == null ? null : {'price': next, 'reason': reason},
        'changed': changed,
      };

  static List<Map<String, Object?>> defaultServices() => [
        service(
          'maza',
          'Mantención de maza',
          price: 7000,
          perMonth: 5,
          charged: 8200,
          times: 30,
          above: 22,
          below: 1,
          next: 11000,
          reason: 'La lista quedó atrás: se cobra más casi siempre',
          market: {'Taller Uno': 10000, 'Taller Dos': 12000},
        ),
        service(
          'direccion',
          'Mantención de dirección',
          price: 5000,
          perMonth: 2,
          charged: 7000,
          times: 9,
          above: 8,
          next: 9000,
          market: {'Taller Uno': 12000},
        ),
        service(
          'camara',
          'Cambio de cámara',
          price: 2000,
          perMonth: 1.5,
          charged: 4500,
          times: 8,
          above: 8,
          next: 4000,
          market: {'Taller Uno': 3000, 'Taller Dos': 4000},
        ),
        service(
          'centrado',
          'Centrado de rueda',
          price: 10000,
          perMonth: 3,
          charged: 9800,
          times: 12,
          above: 1,
          below: 2,
          market: {'Taller Uno': 10000, 'Taller Dos': 12000},
        ),
        service(
          'limpieza',
          'Limpieza general',
          price: 8000,
          perMonth: 2.2,
          charged: 8000,
          times: 10,
          onWeb: false,
        ),
      ];

  static List<Map<String, Object?>> defaultInstalls() => [
        {
          'key': 'pads:brakes',
          'part': 'Pastillas o patines',
          'amount': 4000,
          'usual': 4000,
          'usual_times': 13,
          'times': 17,
          'unless_serviced': true,
        },
        {
          'key': 'tire:tires',
          'part': 'Neumático',
          'usual': 2000,
          'usual_times': 10,
          'times': 21,
          'unless_serviced': false,
        },
      ];

  Map<String, Object?> _of(String id) =>
      services.firstWhere((service) => service['product_id'] == id);

  @override
  Future<ServicePrices> load() async {
    loads++;
    if (loadError case final error?) throw error;
    for (final service in services) {
      final market = service['market']! as List;
      final prices = [
        for (final other in market) (other as Map)['price'] as double,
      ]..sort();
      service['market_price'] = prices.isEmpty
          ? null
          : (prices[(prices.length - 1) ~/ 2] + prices[prices.length ~/ 2]) / 2;
    }
    return ServicePrices.fromMap({
      'can_decide': canDecide,
      'services': [
        for (final service in services)
          {...service, if (!canDecide) 'proposal': null},
      ],
    }, installs)!;
  }

  void _write(String command) {
    commands.add(command);
    if (writeError case final error?) throw error;
  }

  final Map<String, Object?> _decided = {};

  @override
  Future<void> apply(
    List<ServicePriceEdit> edits, {
    bool reopen = false,
  }) async {
    final what = [
      for (final edit in edits)
        '${edit.id}:${edit.seen.round()}>${edit.price.round()}',
    ];
    _write('${reopen ? 'undo' : 'apply'} ${what.join(' ')}');
    for (final edit in edits.where((edit) => edit.isInstall)) {
      installs.firstWhere((row) => row['key'] == edit.id)['amount'] =
          edit.price == 0 ? null : edit.price;
    }
    edits = [
      for (final edit in edits)
        if (!edit.isInstall) edit,
    ];
    for (final edit in edits) {
      if (_of(edit.id)['price'] != edit.seen) {
        throw const PostgrestException(
          message: 'service_prices_changed',
          code: 'PT409',
        );
      }
    }
    for (final edit in edits) {
      final service = _of(edit.id);
      service['price'] = edit.price;
      if (reopen) {
        service['proposal'] = _decided.remove(edit.id);
        service['changed'] = null;
      } else {
        _decided[edit.id] = service['proposal'];
        service['proposal'] = null;
        service['changed'] = {'from': edit.seen, 'at': '2026-12-16T13:40:00Z'};
      }
    }
  }

  @override
  Future<void> keep(String productId, {bool undo = false}) async {
    _write('keep $productId${undo ? ' undo' : ''}');
    final service = _of(productId);
    if (undo) {
      service['proposal'] = _decided.remove(productId);
    } else {
      _decided[productId] = service['proposal'];
      service['proposal'] = null;
    }
  }

  @override
  Future<void> addMarket({
    required String source,
    required Map<String, double> prices,
    String? place,
    String? url,
  }) async {
    final what = [
      for (final MapEntry(key: id, value: price) in prices.entries)
        '$id:${price.round()}',
    ];
    _write('market $source|${place ?? ''}|${url ?? ''} ${what.join(' ')}');
    for (final MapEntry(key: id, value: price) in prices.entries) {
      (_of(id)['market']! as List).add({
        'id': 'nuevo-${_ids++}',
        'source': source,
        'place': place,
        'price': price,
        'url': url,
        'read_on': '2026-12-16',
      });
    }
  }

  @override
  Future<void> removeMarket(String id) async {
    _write('remove $id');
    for (final service in services) {
      (service['market']! as List)
          .removeWhere((other) => (other as Map)['id'] == id);
    }
  }
}
