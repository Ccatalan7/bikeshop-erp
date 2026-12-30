import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_session_state.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/fake_transfer_receipt_service.dart';

/// Una imagen que resulta ser el comprobante de una transferencia se contesta
/// con su ficha, sin gastar una respuesta del asistente.
void main() {
  late RecordingAiEngine engine;
  late FakeTransferReceiptService service;
  late AIAssistantSessionService session;

  setUp(() async {
    engine = RecordingAiEngine();
    service = FakeTransferReceiptService(
        reading: readingOf('Tomas Vera Diaz', 118300));
    session = await boundAiSession(engineFactory: () => engine);
  });
  tearDown(() => session.dispose());

  final image = AIAssistantImageAttachment.forTest(Uint8List(8));

  TransferReceiptController read() => TransferReceiptController(
        service: service,
        load: () async =>
            (bytes: image.bytes, name: 'a.jpg', mimeType: 'image/jpeg'),
      )..start();

  Future<void> send(
    String text, {
    TransferReceiptController? proof,
    bool withImage = true,
  }) =>
      session.send(
        text,
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
        images: [if (withImage) image],
        proof: proof,
      );

  /// Lo que se ve después del saludo.
  List<AIAssistantTranscriptEntry> shown() {
    final all = session.transcript;
    return all.sublist(all
        .indexWhere((entry) => entry.role == AIAssistantTranscriptRole.user));
  }

  test('«anota esto»: la ficha, y nada más', () async {
    final proof = read();
    await send('anota esto', proof: proof);
    expect(shown(), hasLength(2));
    expect(shown().first.text, 'anota esto');
    expect(shown().last.proof, same(proof));
    expect(engine.said, isEmpty);
    expect(session.isSending, isFalse);
  });

  test('con una pregunta contesta además el asistente, sabiendo qué se mostró',
      () async {
    await send('¿cuánto le he pagado este mes?', proof: read());
    expect(shown(), hasLength(3));
    expect(shown()[1].proof, isNotNull);
    expect(shown()[2].text, 'Respuesta.');
    expect(engine.said.single, contains(r'$118.300 a Tomas Vera Diaz'));
    expect(engine.said.single, contains('no tú'));
    expect(engine.said.single, endsWith('¿cuánto le he pagado este mes?'));
    // A la persona se le muestra lo que escribió.
    expect(shown().first.text, '¿cuánto le he pagado este mes?');
  });

  test('el mensaje siguiente le cuenta en qué quedó, una sola vez', () async {
    final proof = read();
    await send('anota esto', proof: proof);
    await proof.note();
    await send('y la semana anterior', withImage: false);
    expect(engine.said.single,
        contains('Quedó anotado: Sueldo del 21 al 27 dic.'));
    await send('gracias', withImage: false);
    expect(engine.said.last, 'gracias');
  });

  test('lo que no es un comprobante sigue como siempre', () async {
    service.reading = null;
    await send('mira esto', proof: read());
    expect(shown(), hasLength(2));
    expect(shown().last.proof, isNull);
    expect(engine.said, ['mira esto']);
  });

  test('apagado, ni se nota', () async {
    service.on = false;
    final statuses = <String?>{};
    session.addListener(() => statuses.add(session.turnStatus));
    await send('mira esto', proof: read());
    expect(engine.said, ['mira esto']);
    expect(statuses, isNot(contains('Leyendo la imagen…')));
  });

  test('si se demora en leer, contesta el asistente', () async {
    service.reads = Completer<void>();
    final proof = read();
    await pumpEventQueue();
    final sent = send('anota esto', proof: proof);
    await pumpEventQueue();
    expect(session.turnStatus, 'Leyendo la imagen…');
    await sent;
    expect(engine.said, ['anota esto']);
    service.reads!.complete();
    await pumpEventQueue();
    expect(shown().any((entry) => entry.proof != null), isFalse);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('quien salió mientras se leía no ve nada', () async {
    service.reads = Completer<void>();
    final sent = send('anota esto', proof: read());
    await pumpEventQueue();
    await session.synchronize(
      authUserId: null,
      profile: null,
      profileIsLoading: false,
      profileLoadIssue: null,
      cachedTenantId: null,
      resolveTenantId: () async => null,
    );
    service.reads!.complete();
    await sent;
    expect(session.transcript.any((entry) => entry.proof != null), isFalse);
    expect(engine.said, isEmpty);
  });
}
