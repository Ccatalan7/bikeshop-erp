import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_job_events.dart';

// B2.3 (R-27): los hechos del trabajo como líneas en la conversación, sobre lo
// que devuelve `conversation_job_events_v1`. Las horas van en el reloj del
// taller (Chile, UTC-3 en diciembre).

ConversationJobEvent _event(
  String kind, {
  String id = 'e1',
  String? label,
  Object? amount,
  String at = '2026-12-04T15:36:00Z',
}) =>
    ConversationJobEvent.fromMap({
      'event_id': id,
      'job_id': 'job-1',
      'job_number': 'PG-00743',
      'kind': kind,
      'label': label,
      'amount': amount,
      'occurred_at': at,
    })!;

void main() {
  group('la línea de cada hecho', () {
    test('presupuesto enviado, con su monto y la hora del taller', () {
      expect(
        _event('quote_sent', amount: '43000', at: '2026-12-04T15:33:00Z')
            .line(),
        r'Presupuesto enviado · $43.000 · 12:33',
      );
    });

    test('aprobado, con su canal y su monto', () {
      expect(
        _event('approved', label: 'WhatsApp escrito', amount: 43000).line(),
        r'Aprobado · WhatsApp escrito · $43.000 · 12:36',
      );
    });

    test('un cambio aprobado se dice como cambio', () {
      expect(
        _event('change_approved', label: 'En persona', amount: 48000).line(),
        r'Cambio aprobado · En persona · $48.000 · 12:36',
      );
    });

    test('la aprobación deshecha queda como su propia línea', () {
      expect(
        _event('approval_undone', label: 'En persona', amount: 43000).line(),
        'Aprobación deshecha · En persona · 12:36',
      );
    });

    test('el estado con el nombre del taller', () {
      expect(
        _event('status', label: 'Terminado', at: '2026-12-04T17:49:00Z').line(),
        'Estado: Terminado · 14:49',
      );
    });

    test('con varios trabajos en el chat, el número va primero', () {
      expect(
        _event('status', label: 'Terminado', at: '2026-12-04T17:49:00Z')
            .line(withJobNumber: true),
        'PG-00743 · Estado: Terminado · 14:49',
      );
    });

    test('de otro día que el mensaje anterior, con el día', () {
      final event =
          _event('status', label: 'Entregado', at: '2026-12-07T06:56:00Z');
      expect(
        event.line(withDate: true),
        'Estado: Entregado · lun 07-12, 03:56',
      );
      expect(
        conversationJobEventOnAnotherDay(
          event,
          DateTime.utc(2026, 12, 4, 18, 59),
        ),
        isTrue,
      );
      expect(
        conversationJobEventOnAnotherDay(event, DateTime.utc(2026, 12, 7, 4)),
        isFalse,
        reason: 'la 01:00 del 7 en Chile es el mismo día que las 03:56',
      );
    });

    test('un hecho que la app no conoce se descarta', () {
      expect(
        ConversationJobEvent.fromMap({
          'event_id': 'x',
          'job_id': 'job-1',
          'kind': 'otro',
          'occurred_at': '2026-12-04T15:36:00Z',
        }),
        isNull,
      );
    });
  });

  group('dónde va cada línea', () {
    final messages = [
      (id: 'm1', at: DateTime.utc(2026, 12, 4, 15, 30)),
      (id: 'm2', at: DateTime.utc(2026, 12, 4, 15, 36)),
      (id: 'm3', at: DateTime.utc(2026, 12, 4, 17, 49)),
    ];

    test('después del último mensaje anterior o de la misma hora', () {
      final placed = placeConversationJobEvents(
        events: [
          _event('quote_sent', id: 'q', at: '2026-12-04T15:33:00Z'),
          _event('approved', id: 'a', at: '2026-12-04T15:36:00Z'),
          _event('status', id: 's', at: '2026-12-04T18:59:00Z'),
        ],
        messages: messages,
      );
      expect(placed['m1']?.map((e) => e.eventId), ['q']);
      expect(placed['m2']?.map((e) => e.eventId), ['a']);
      expect(placed['m3']?.map((e) => e.eventId), ['s']);
    });

    test('lo anterior al primer mensaje cargado espera más historia', () {
      final placed = placeConversationJobEvents(
        events: [_event('status', at: '2026-12-01T10:00:00Z')],
        messages: messages,
      );
      expect(placed, isEmpty);
    });

    test('el orden de llegada no importa', () {
      final placed = placeConversationJobEvents(
        events: [
          _event('status', id: 'b', at: '2026-12-04T15:40:00Z'),
          _event('approved', id: 'a', at: '2026-12-04T15:37:00Z'),
        ],
        messages: messages.reversed.toList(),
      );
      expect(placed['m2']?.map((e) => e.eventId), ['a', 'b']);
    });
  });
}
