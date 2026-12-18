import '../services/database_service.dart';
import 'home_range.dart';

/// Un trozo del gráfico de entregas: una semana (de lunes a domingo) o el
/// pedazo de una que cae dentro del tramo.
class HomeDeliveryChunk {
  const HomeDeliveryChunk({
    required this.from,
    required this.to,
    required this.count,
    required this.running,
  });

  final DateTime from;
  final DateTime to;
  final int count;

  /// La semana en curso.
  final bool running;

  String get label => homeDayShort(from);
}

/// Las entregas de cada día del taller (`home_deliveries_v1`): las de los
/// últimos 31 días y las de las últimas ocho semanas salen de la misma lista,
/// así que suman lo mismo.
class HomeDeliveries {
  const HomeDeliveries({required this.today, required this.byDay});

  final DateTime today;
  final Map<DateTime, int> byDay;

  /// El primer día que hay que pedir: el lunes de hace siete semanas, que cubre
  /// también los últimos 31 días.
  static DateTime firstDay(DateTime today) {
    final monday = mondayOf(today);
    return DateTime(monday.year, monday.month, monday.day - 49);
  }

  static DateTime mondayOf(DateTime day) =>
      DateTime(day.year, day.month, day.day - (day.weekday - 1));

  int _sum(DateTime from, DateTime to) {
    var total = 0;
    for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      total += byDay[d] ?? 0;
    }
    return total;
  }

  /// Los últimos [days] días en trozos de semana; el primero parte el día que
  /// abre el tramo.
  List<HomeDeliveryChunk> lastDays({int days = 31}) {
    final end = DateTime(today.year, today.month, today.day);
    final start = DateTime(end.year, end.month, end.day - (days - 1));
    final chunks = <HomeDeliveryChunk>[];
    var from = start;
    while (!from.isAfter(end)) {
      final sunday = DateTime(from.year, from.month, from.day + (7 - from.weekday));
      final to = sunday.isAfter(end) ? end : sunday;
      chunks.add(HomeDeliveryChunk(
        from: from,
        to: to,
        count: _sum(from, to),
        running: !to.isBefore(end),
      ));
      from = DateTime(to.year, to.month, to.day + 1);
    }
    return chunks;
  }

  /// Las últimas [weeks] semanas enteras; la última es la en curso.
  List<HomeDeliveryChunk> lastWeeks({int weeks = 8}) {
    final end = DateTime(today.year, today.month, today.day);
    final monday = mondayOf(end);
    return [
      for (var back = weeks - 1; back >= 0; back--)
        () {
          final from = DateTime(monday.year, monday.month, monday.day - 7 * back);
          final sunday = DateTime(from.year, from.month, from.day + 6);
          final to = sunday.isAfter(end) ? end : sunday;
          return HomeDeliveryChunk(
            from: from,
            to: to,
            count: _sum(from, to),
            running: back == 0,
          );
        }(),
    ];
  }

  factory HomeDeliveries.fromJson(Object? json, {required DateTime today}) {
    final byDay = <DateTime, int>{};
    if (json is List) {
      for (final row in json) {
        if (row is! Map) continue;
        final day = homeParseDate(row['day']);
        if (day == null) continue;
        final count = row['count'];
        byDay[day] = count is num ? count.round() : int.tryParse('$count') ?? 0;
      }
    }
    return HomeDeliveries(today: today, byDay: byDay);
  }
}

class HomeDeliveriesService {
  const HomeDeliveriesService(this._database);

  final DatabaseService _database;

  Future<HomeDeliveries> load({required DateTime today}) async {
    final result = await _database.rpc(
      'home_deliveries_v1',
      params: {
        'p_from': homeDateParam(HomeDeliveries.firstDay(today)),
        'p_to': homeDateParam(today),
      },
    );
    return HomeDeliveries.fromJson(result, today: today);
  }
}
