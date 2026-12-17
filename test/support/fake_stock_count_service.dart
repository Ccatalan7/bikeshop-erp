import 'dart:async';

import 'package:vinabike_erp/modules/inventory/models/stock_count.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_service.dart';

/// La base de «Contar» en una prueba: contesta como `stock_count_v1` y
/// `stock_count_save_v1` (20261218014700), con su llave por envío.
class FakeStockCountService extends StockCountService {
  FakeStockCountService()
      : stock = {
          for (final group in _sheets.values)
            for (final item in [...group.items, ...group.idle])
              item.id: item.seen,
        };

  static const String first = 'need:camara:26';
  static const String second = 'need:cadena:8';

  static const Map<String, StockCountSheet> _sheets = {
    first: StockCountSheet(
      group: StockCountGroup(
          key: first, label: 'Cámara 26, válvula auto', products: 5),
      items: [
        StockCountItem(
            id: 'a',
            name: 'Cámara Alfa aro 26 x 1.95-2.20 válvula auto 48 mm',
            sku: 'ALF-26',
            seen: 6),
        StockCountItem(
            id: 'b',
            name: 'Cámara Beta 26 x 1.90-2.125',
            sku: '770011',
            seen: 3),
        StockCountItem(
            id: 'c', name: 'Cámara Gama aro 26', sku: '770012', seen: 2),
        StockCountItem(
            id: 'd', name: 'Cámara Delta aro 26', sku: 'DEL-26', seen: -1),
        StockCountItem(id: 'e', name: 'Cámara Épsilon aro 26', seen: 0),
      ],
      idle: [
        StockCountItem(
            id: 'f', name: 'Cámara Zeta aro 26', sku: 'ZET-26', seen: 0),
        StockCountItem(id: 'g', name: 'Cámara Omega aro 26', seen: 0),
      ],
    ),
    second: StockCountSheet(
      group: StockCountGroup(key: second, label: 'Cadena de 8 v', products: 1),
      items: [
        StockCountItem(
          id: 'h',
          name: 'Cadena Alfa 8 velocidades',
          sku: 'CAD-8',
          seen: 4,
          jobs: [
            StockCountJob(
                number: 'PG-1', who: 'Ana', quantity: 1, booked: false),
            StockCountJob(
                number: 'PG-2', who: 'Beto', quantity: 2, booked: true),
          ],
        ),
      ],
    ),
  };

  /// Lo que dice cada ficha ahora: otra persona puede vender mientras se cuenta.
  final Map<String, int> stock;

  /// Los grupos que tocan, en orden.
  List<StockCountGroup> due = [
    for (final sheet in _sheets.values) sheet.group!,
    for (var n = 1; n <= 6; n++)
      StockCountGroup(key: 'category:$n', label: 'Grupo $n', products: n),
  ];

  final List<({String key, String group, Map<String, (int, int)> counts})>
      sent = [];

  /// Lo que se dio por de un trabajo abierto, por producto, en el último envío.
  Map<String, int> apart = {};
  final List<String?> opened = [];
  final Set<String> archived = {};
  final Map<(String, String), (int, int)> _done = {};

  int shown = 0;
  Object? readFailure;
  Object? saveFailure;

  /// Guardó, pero la respuesta no volvió.
  bool loseAnswer = false;
  Completer<void>? gate;

  @override
  Future<StockCountSheet> sheet({String? group}) async {
    opened.add(group);
    if (readFailure case final failure?) throw failure;
    final key = group ?? due.firstOrNull?.key;
    final sheet = _sheets[key];
    List<StockCountItem> now(List<StockCountItem> items) => [
          for (final item in items)
            if (!archived.contains(item.id)) item.seenAgain(stock[item.id]!),
        ];
    return StockCountSheet(
      group: sheet?.group,
      items: now(sheet?.items ?? const []),
      idle: now(sheet?.idle ?? const []),
      next: [
        for (final other in due)
          if (other.key != key) other,
      ],
    );
  }

  @override
  Future<StockCountSaved> save({
    required String operationKey,
    required String group,
    required List<StockCount> counts,
  }) async {
    sent.add((
      key: operationKey,
      group: group,
      counts: {
        for (final (:item, :shelf, :apart) in counts)
          item.id: (item.seen, shelf + apart),
      },
    ));
    apart = {
      for (final (:item, shelf: _, :apart) in counts)
        if (apart != 0) item.id: apart,
    };
    await gate?.future;
    if (saveFailure case final failure?) throw failure;
    var saved = 0, before = 0, after = 0;
    final changed = <StockCountChange>[];
    final moved = <String, int>{};
    for (final (:item, :shelf, :apart) in counts) {
      if (archived.contains(item.id)) continue;
      final count = shelf + apart;
      final done = _done[(operationKey, item.id)];
      final seen = done?.$1 ?? stock[item.id]!;
      if (done?.$2 != count) {
        if (stock[item.id] != (done?.$2 ?? item.seen)) {
          moved[item.id] = stock[item.id]!;
          continue;
        }
        stock[item.id] = count;
        _done[(operationKey, item.id)] = (seen, count);
      }
      saved++;
      before += seen;
      after += count;
      if (seen != count) {
        changed.add(StockCountChange(
            id: item.id, name: item.name, seen: seen, count: count));
      }
    }
    if (loseAnswer) {
      loseAnswer = false;
      throw StateError('sin respuesta');
    }
    StockCountService.changes.value++;
    return StockCountSaved(
      saved: saved,
      before: before,
      after: after,
      changed: changed,
      moved: moved,
      gone: {
        for (final (:item, shelf: _, apart: _) in counts)
          if (archived.contains(item.id)) item.id,
      },
      shown: shown,
      next: [
        for (final other in due)
          if (other.key != group) other,
      ],
    );
  }
}
