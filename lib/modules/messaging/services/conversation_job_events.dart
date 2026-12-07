import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/services/chat_review_service.dart'
    show chatReviewClock, chatReviewMoney, chatReviewWhen;

/// Un hecho del trabajo en la conversación (B2.3, R-27), como lo devuelve
/// `conversation_job_events_v1`: el presupuesto enviado, la aprobación, la
/// aprobación deshecha y el cambio de estado. No es un mensaje: la app lo pone
/// después del último mensaje anterior a él.
enum ConversationJobEventKind {
  quoteSent('quote_sent'),
  approved('approved'),
  changeApproved('change_approved'),
  approvalUndone('approval_undone'),
  status('status');

  const ConversationJobEventKind(this.code);
  final String code;

  static ConversationJobEventKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

class ConversationJobEvent {
  const ConversationJobEvent({
    required this.eventId,
    required this.jobId,
    required this.kind,
    required this.occurredAt,
    this.jobNumber,
    this.label,
    this.amount,
  });

  final String eventId;
  final String jobId;
  final String? jobNumber;
  final ConversationJobEventKind kind;
  final String? label;
  final double? amount;
  final DateTime occurredAt;

  /// `Presupuesto enviado · $43.000 · 12:33`, `Aprobado · WhatsApp ·
  /// $43.000 · 12:36`, `Estado: Terminado · 14:49`. Con más de un trabajo en
  /// el chat, [withJobNumber] lo antepone. La hora es la del taller; con
  /// [withDate] (el hecho es de otro día que el mensaje que lo precede) va
  /// con el día: `dom 07-12, 03:56`.
  String line({bool withJobNumber = false, bool withDate = false}) {
    final money = amount == null ? null : chatReviewMoney(amount!);
    final channel = label?.trim();
    final parts = <String>[
      if (withJobNumber && (jobNumber?.trim().isNotEmpty ?? false))
        jobNumber!.trim(),
      ...switch (kind) {
        ConversationJobEventKind.quoteSent => [
            'Presupuesto enviado',
            if (money != null) money,
          ],
        ConversationJobEventKind.approved => [
            'Aprobado',
            if (channel != null && channel.isNotEmpty) channel,
            if (money != null) money,
          ],
        ConversationJobEventKind.changeApproved => [
            'Cambio aprobado',
            if (channel != null && channel.isNotEmpty) channel,
            if (money != null) money,
          ],
        ConversationJobEventKind.approvalUndone => [
            'Aprobación deshecha',
            if (channel != null && channel.isNotEmpty) channel,
          ],
        ConversationJobEventKind.status => [
            'Estado: ${channel == null || channel.isEmpty ? 'sin nombre' : channel}',
          ],
      },
      withDate
          ? chatReviewWhen(shopTime(occurredAt))
          : chatReviewClock(shopTime(occurredAt)),
    ];
    return parts.join(' · ');
  }

  static ConversationJobEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final eventId = map['event_id']?.toString() ?? '';
    final jobId = map['job_id']?.toString() ?? '';
    final kind = ConversationJobEventKind.fromCode(map['kind']);
    final occurredAt = DateTime.tryParse(map['occurred_at']?.toString() ?? '');
    if (eventId.isEmpty ||
        jobId.isEmpty ||
        kind == null ||
        occurredAt == null) {
      return null;
    }
    final amount = map['amount'];
    return ConversationJobEvent(
      eventId: eventId,
      jobId: jobId,
      jobNumber: map['job_number']?.toString(),
      kind: kind,
      label: map['label']?.toString(),
      amount: amount is num
          ? amount.toDouble()
          : double.tryParse(amount?.toString() ?? ''),
      occurredAt: occurredAt.toUtc(),
    );
  }
}

/// Si el hecho es de otro día que [messageAt] en el reloj del taller.
bool conversationJobEventOnAnotherDay(
  ConversationJobEvent event,
  DateTime messageAt,
) {
  final a = shopTime(event.occurredAt);
  final b = shopTime(messageAt);
  return a.year != b.year || a.month != b.month || a.day != b.day;
}

/// Cada hecho va después del último mensaje que llegó antes que él (o a la
/// misma hora). Los anteriores al primer mensaje cargado esperan a que se
/// cargue más historia: no se amontonan arriba.
Map<String, List<ConversationJobEvent>> placeConversationJobEvents({
  required List<ConversationJobEvent> events,
  required List<({String id, DateTime at})> messages,
}) {
  if (events.isEmpty || messages.isEmpty) return const {};
  final sorted = [...messages]..sort((a, b) => a.at.compareTo(b.at));
  final placed = <String, List<ConversationJobEvent>>{};
  for (final event in [...events]
    ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt))) {
    var low = 0;
    var high = sorted.length - 1;
    var anchor = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (!sorted[mid].at.isAfter(event.occurredAt)) {
        anchor = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    if (anchor < 0) continue;
    (placed[sorted[anchor].id] ??= []).add(event);
  }
  return placed;
}
