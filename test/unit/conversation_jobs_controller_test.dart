import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_job_events.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_controller.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_service.dart';

class _Service extends ConversationJobsService {
  _Service({this.hears = true});

  final bool hears;
  int reads = 0;
  bool stopped = false;
  late void Function(PostgresChangePayload change) say;

  @override
  Future<List<ConversationJob>> forConversation(String conversationId) async {
    reads++;
    return [
      ConversationJob.fromMap({
        'job_id': 'trabajo',
        'job_number': 'PG-00001',
        'invoice_id': 'factura',
      })!,
    ];
  }

  @override
  Future<List<ConversationJobEvent>> eventsForConversation(
          String conversationId) async =>
      const [];

  @override
  Future<Future<void> Function()?> watch(
      void Function(PostgresChangePayload change) onChange) async {
    say = onChange;
    return hears ? () async => stopped = true : null;
  }

  void changes(String table, String? id,
          {PostgresChangeEvent event = PostgresChangeEvent.update}) =>
      say(PostgresChangePayload(
        schema: 'public',
        table: table,
        commitTimestamp: DateTime.utc(2026),
        eventType: event,
        newRecord: {if (id != null) 'id': id},
        oldRecord: const {},
        errors: null,
      ));
}

Message _said(int number, [Map<String, dynamic> metadata = const {}]) =>
    Message(
      id: 'm$number',
      conversationId: 'chat',
      content: 'Mensaje $number',
      type: 'text',
      metadata: metadata,
      createdAt: DateTime.utc(2026).add(Duration(minutes: number)),
      messageSequence: number,
    );

void _open(_Service service,
    void Function(FakeAsync clock, ConversationJobsController jobs) body) {
  fakeAsync((clock) {
    final jobs =
        ConversationJobsController(conversationId: 'chat', service: service)
          ..load()
          ..watch();
    clock.flushMicrotasks();
    jobs.messagesChanged([_said(1), _said(2)]);
    clock.elapse(const Duration(seconds: 1));
    expect(service.reads, 1, reason: 'al abrir se lee una vez');
    body(clock, jobs);
    jobs.dispose();
    clock.flushMicrotasks();
  });
}

/// La franja del trabajo en un chat (2026-12-31): se lee cuando cambia el
/// trabajo, no con cada mensaje.
void main() {
  test('un «gracias» no la vuelve a leer; un aviso del trabajo, sí', () {
    final service = _Service();
    _open(service, (clock, jobs) {
      jobs.messagesChanged([_said(1), _said(2), _said(3)]);
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, 1);

      // Un aviso y un texto que llegan juntos: el aviso manda.
      jobs.messagesChanged([
        _said(3),
        _said(4, {'workshop_notice_id': 'aviso'}),
        _said(5)
      ]);
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, 2);

      // Leer hacia atrás no trae nada nuevo.
      jobs.messagesChanged([
        _said(1, {'job_id': 'trabajo'}),
        _said(5)
      ]);
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, 2);
    });
    expect(service.stopped, isTrue);
  });

  test('lo que otra persona cambia en el trabajo se ve al tiro', () {
    final service = _Service();
    _open(service, (clock, jobs) {
      void lectures(int count, String why) {
        clock.elapse(const Duration(seconds: 1));
        expect(service.reads, count, reason: why);
      }

      service.changes('mechanic_jobs', 'ajeno');
      service.changes('sales_invoices', 'ajena');
      lectures(1, 'los demás trabajos no son de este chat');
      service.changes('mechanic_jobs', 'trabajo');
      service.changes('sales_invoices', 'factura');
      lectures(2, 'los dos avisos, juntos');
      service.changes('mechanic_jobs', 'nuevo',
          event: PostgresChangeEvent.insert);
      lectures(3, 'uno nuevo puede ser de este cliente');
      service.changes('mechanic_jobs', null);
      lectures(4, 'no se sabe cuál cambió');
    });
  });

  test('donde no se oye el taller, se lee con cada mensaje', () {
    final service = _Service(hears: false);
    _open(service, (clock, jobs) {
      jobs.messagesChanged([_said(2), _said(3)]);
      clock.elapse(const Duration(seconds: 1));
      expect(service.reads, 2);
    });
  });
}
