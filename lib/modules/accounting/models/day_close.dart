import '../../../shared/utils/shop_time.dart';
import 'cash_count_copy.dart';

/// El día en el enlace es una fecha civil del taller. Nunca desplazarla a la
/// zona del teléfono ni permitir que 31 de febrero abra un día de marzo.
DateTime closeDate(String value) {
  final date = DateTime.tryParse('${value}T00:00:00Z');
  if (date == null || date.toIso8601String().split('T').first != value) {
    throw const FormatException('Fecha de cierre inválida');
  }
  return date;
}

String closeWeekday(DateTime day) => const [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ][day.weekday - 1];

String _text(Object? value) => value?.toString().trim() ?? '';

String? _optional(Object? value) {
  final text = _text(value);
  return text.isEmpty ? null : text;
}

/// Hoy puede mandar una fecha de compromiso o un instante de conversación.
DateTime? _day(Object? value) {
  final text = _text(value);
  final at = DateTime.tryParse(text);
  if (at == null) return null;
  if (text.length == 10) return closeDate(text);
  final local = shopTime(at);
  return DateTime.utc(local.year, local.month, local.day);
}

class CloseItem {
  CloseItem.fromMap(Map item)
      : key = item['key'] as String,
        kind = item['kind'] as String,
        title = _text(item['title']),
        detail = _text(item['detail']),
        customer = _optional(item['customer']),
        // El día de la foto ya considera el huso del taller.
        since = _day(item['since_day'] ?? item['since']),
        isVisit = item['is_visit'] == true || item['kind'] == 'visit',
        balance = (item['balance'] as num?)?.round(),
        conversationId = _optional(item['conversation_id']),
        jobId = _optional(item['job_id']),
        taskId = _optional(item['task_id']);

  final String key, kind, title, detail;
  final String? customer, conversationId, jobId, taskId;
  final DateTime? since;
  final int? balance;
  final bool isVisit;

  bool get opensChat =>
      conversationId != null &&
      (jobId == null || kind == 'not_delivered' || kind.endsWith('_reply'));
  bool get canOpen => conversationId != null || jobId != null || taskId != null;

  String get label => customer ?? (title.isEmpty ? 'Conversación' : title);
}

/// Sólo se vuelve a contar lo que admite registros tardíos. Las listas ya
/// vienen del instante del cierre, sin consultar el «Hoy» de otra fecha.
class DayClose {
  DayClose.fromMap(Map data)
      : day = closeDate(data['day'] as String),
        collected = (data['collected'] as num).round(),
        payments = data['payments'] as int,
        normal = (data['normal'] as num?)?.round(),
        delivered = data['delivered'] as int,
        finished = data['finished'] as int,
        received = data['received'] as int,
        cashUsed = data['cash']?['used'] == true,
        counted = data['cash']?['counted'] == true,
        // Sin el dato, un cierre de antes de contar una vez por semana.
        cashDue = data['cash']?['due'] != false,
        difference = (data['cash']?['difference'] as num?)?.round(),
        lastCount = _day(data['cash']?['last_day'] ?? data['cash']?['last_at']),
        nextDay = _day(data['next_day']),
        nextTime = _optional(data['next_opens_hm']),
        incomplete = data['incomplete'] == true,
        waiting = _items(data['waiting']),
        later = _items(data['later']),
        other =
            _items(data['other']).where((i) => i.kind != 'cash_count').toList(),
        upcoming = _items(data['upcoming']);

  final DateTime day;
  final int collected, payments, delivered, finished, received;
  final int? normal, difference;
  final bool cashUsed, counted, cashDue, incomplete;
  final DateTime? lastCount, nextDay;
  final String? nextTime;
  final List<CloseItem> waiting, later, other, upcoming;

  static List<CloseItem> _items(Object? raw) =>
      (raw as List).cast<Map>().map(CloseItem.fromMap).toList();

  String get title => 'Cierre del ${closeWeekday(day)} ${day.day}';

  String get paymentLabel => [
        switch (payments) {
          0 => 'Sin cobros',
          1 => '1 pago',
          _ => '$payments pagos',
        },
        if (normal != null)
          'un ${closeWeekday(day)} normal, ${cashMoney(normal!)}',
      ].join(' · ');

  String get nextLabel =>
      nextDay == null ? 'Próxima jornada' : 'El ${closeWeekday(nextDay!)}';

  String get laterLabel {
    final count = later.length;
    final target = nextDay == null ? 'después' : 'el ${closeWeekday(nextDay!)}';
    return count == 1 ? '1 quedó para $target' : '$count quedaron para $target';
  }

  String get waitingLabel => waiting.length == 1
      ? '1 cliente sin respuesta'
      : '${waiting.length} clientes sin respuesta';

  String get cashLabel {
    if (!counted) {
      return cashDue || lastCount == null
          ? 'Caja sin contar'
          : 'Caja contada ${when(lastCount!)}';
    }
    if (difference == null) return 'Caja contada';
    if (difference!.abs() < 100) return 'La caja calza';
    return 'Caja · ${difference! < 0 ? 'faltaron' : 'sobraron'} ${cashMoney(difference!.abs())}';
  }

  /// Se cuenta una vez por semana: no se pide si se contó hace menos.
  bool get cashPending =>
      cashUsed && (counted ? (difference?.abs() ?? 0) >= 100 : cashDue);

  /// «Ayer» se mide desde el cierre que se está mirando, también si el
  /// dueño abre un aviso de otro mes.
  String when(DateTime at) {
    final days = day.difference(at).inDays;
    if (days > 1 && days < 7) return 'el ${closeWeekday(at)}';
    return cashSincePlainDay(at,
        now: shopClockToUtc(day.year, day.month, day.day, 12));
  }

  String get lastCountLabel => lastCount == null
      ? ''
      : 'Desde ${cashSincePlainDay(lastCount!, now: shopClockToUtc(day.year, day.month, day.day, 12))}';
}
