import 'package:flutter/foundation.dart';

// Contar la bodega de a un grupo (`stock_count_v1`, 20261218014700). Lo que
// decía la ficha viaja con cada producto para guardar, y la pantalla no lo
// muestra hasta después: una cifra a la vista empuja a darla por buena.

/// Lo que está junto en el estante: una necesidad con todas sus marcas, o la
/// categoría.
@immutable
class StockCountGroup {
  const StockCountGroup({
    required this.key,
    required this.label,
    this.products = 0,
  });

  final String key;
  final String label;
  final int products;

  static StockCountGroup? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final label = _text(raw['label']);
    if (key == null || label == null) return null;
    return StockCountGroup(
      key: key,
      label: label,
      products: _whole(raw['products']) ?? 0,
    );
  }

  static List<StockCountGroup> listFrom(Object? raw) => [
        if (raw is List)
          for (final group in raw)
            if (fromMap(group) case final group?) group,
      ];
}

/// Las piezas de un producto que son de un trabajo abierto.
@immutable
class StockCountJob {
  const StockCountJob({
    required this.number,
    required this.quantity,
    required this.booked,
    this.who,
  });

  final String number;

  /// El nombre de pila del cliente.
  final String? who;
  final int quantity;

  /// Su factura ya las restó de la ficha, y pueden seguir en el estante. Si no,
  /// la ficha todavía las cuenta aunque ya estén en la bicicleta.
  final bool booked;

  static StockCountJob? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final number = _text(raw['number']);
    final quantity = _whole(raw['quantity']);
    if (number == null || quantity == null || quantity < 1) return null;
    return StockCountJob(
      number: number,
      who: _text(raw['who']),
      quantity: quantity,
      booked: raw['booked'] == true,
    );
  }
}

/// Un producto por contar.
@immutable
class StockCountItem {
  const StockCountItem({
    required this.id,
    required this.name,
    required this.seen,
    this.sku,
    this.imageUrl,
    this.jobs = const [],
  });

  final String id;
  final String name;
  final String? sku;
  final String? imageUrl;

  /// Lo que dice la ficha.
  final int seen;
  final List<StockCountJob> jobs;

  static StockCountItem? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    final seen = _whole(raw['seen']);
    if (id == null || name == null || seen == null) return null;
    return StockCountItem(
      id: id,
      name: name.replaceAll(RegExp(r'\s+'), ' '),
      seen: seen,
      sku: _text(raw['sku']),
      imageUrl: _text(raw['image']),
      jobs: [
        if (raw['jobs'] case final List<Object?> jobs)
          for (final job in jobs)
            if (StockCountJob.fromMap(job) case final job?) job,
      ],
    );
  }

  static List<StockCountItem> listFrom(Object? raw) => [
        if (raw is List)
          for (final item in raw)
            if (fromMap(item) case final item?) item,
      ];

  StockCountItem seenAgain(int seen) => StockCountItem(
        id: id,
        name: name,
        seen: seen,
        sku: sku,
        imageUrl: imageUrl,
        jobs: jobs,
      );

  /// Los trabajos que pueden explicar que falten en el estante, o que sobren.
  List<StockCountJob> jobsBehind(int count) => [
        if (count != seen)
          for (final job in jobs)
            if (job.booked == count > seen) job,
      ];

  /// Cuánto de la diferencia es de esos trabajos. Se suma a lo contado: lo que
  /// ya está en una bici sin facturar también es stock, y lo facturado que sigue
  /// en el estante ya no.
  int apartOf(int count) {
    final difference = count - seen;
    final owned = jobsBehind(count).fold(0, (sum, job) => sum + job.quantity);
    final most = owned < difference.abs() ? owned : difference.abs();
    return difference < 0 ? most : -most;
  }

  /// Un número tan lejos de la ficha que puede ser un dedo de más, o de menos.
  bool isFar(int count) {
    final shelf = seen < 0 ? 0 : seen;
    final (less, more) = count < shelf ? (count, shelf) : (shelf, count);
    return more - less >= 10 && more >= 2 * less;
  }
}

/// La hoja de un grupo, y los que siguen.
@immutable
class StockCountSheet {
  const StockCountSheet({
    this.group,
    this.items = const [],
    this.idle = const [],
    this.next = const [],
  });

  /// Nulo cuando no toca contar nada.
  final StockCountGroup? group;
  final List<StockCountItem> items;

  /// Del mismo grupo, lo que el ERP da por agotado: puede aparecer.
  final List<StockCountItem> idle;
  final List<StockCountGroup> next;

  static StockCountSheet fromMap(Object? raw) {
    if (raw is! Map) {
      throw const FormatException('stock_count_v1 sin hoja');
    }
    return StockCountSheet(
      group: StockCountGroup.fromMap(raw['group']),
      items: StockCountItem.listFrom(raw['items']),
      idle: StockCountItem.listFrom(raw['idle']),
      next: StockCountGroup.listFrom(raw['next']),
    );
  }
}

/// Uno que no estaba como decía la ficha.
@immutable
class StockCountChange {
  const StockCountChange({
    required this.id,
    required this.name,
    required this.seen,
    required this.count,
  });

  final String id;
  final String name;
  final int seen;
  final int count;

  static StockCountChange? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final seen = _whole(raw['seen']);
    final count = _whole(raw['count']);
    if (id == null || seen == null || count == null) return null;
    return StockCountChange(
      id: id,
      name: (_text(raw['name']) ?? 'Producto').replaceAll(RegExp(r'\s+'), ' '),
      seen: seen,
      count: count,
    );
  }
}

/// Lo que dejó guardar (`stock_count_save_v1`).
@immutable
class StockCountSaved {
  const StockCountSaved({
    this.saved = 0,
    this.before = 0,
    this.after = 0,
    this.changed = const [],
    this.moved = const {},
    this.gone = const {},
    this.shown = 0,
    this.next = const [],
  });

  final int saved;
  final int before;
  final int after;
  final List<StockCountChange> changed;

  /// Lo que se vendió o llegó mientras contaban, con su ficha de ahora.
  final Map<String, int> moved;

  /// Lo que se archivó o se unió a otra ficha mientras contaban.
  final Set<String> gone;

  /// Cuántos volvieron a la tienda.
  final int shown;
  final List<StockCountGroup> next;

  static StockCountSaved fromMap(Object? raw) {
    if (raw is! Map || _whole(raw['saved']) == null) {
      throw const FormatException('stock_count_save_v1 sin resultado');
    }
    return StockCountSaved(
      saved: _whole(raw['saved'])!,
      before: _whole(raw['before']) ?? 0,
      after: _whole(raw['after']) ?? 0,
      changed: [
        if (raw['changed'] case final List<Object?> changed)
          for (final change in changed)
            if (StockCountChange.fromMap(change) case final change?) change,
      ],
      moved: {
        if (raw['moved'] case final List<Object?> moved)
          for (final item in moved)
            if (item is Map)
              if ((_text(item['id']), _whole(item['seen']))
                  case (final id?, final seen?))
                id: seen,
      },
      gone: {
        if (raw['gone'] case final List<Object?> gone)
          for (final id in gone)
            if (_text(id) case final id?) id,
      },
      shown: _whole(raw['shown']) ?? 0,
      next: StockCountGroup.listFrom(raw['next']),
    );
  }

  /// Lo que se contó de nuevo se suma a lo del primer envío.
  StockCountSaved plus(StockCountSaved later) => StockCountSaved(
        saved: saved + later.saved,
        before: before + later.before,
        after: after + later.after,
        changed: [...changed, ...later.changed],
        moved: later.moved,
        gone: {...gone, ...later.gone},
        shown: shown + later.shown,
        next: later.next,
      );
}

String? _text(Object? raw) {
  final text = raw?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _whole(Object? raw) => switch (raw) {
      final num value => value.round(),
      final String value => num.tryParse(value)?.round(),
      _ => null,
    };
