import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/services/spoken_draft.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';

import '../support/fake_voice_recorder.dart';

/// Una respuesta se puede decir (20261231600000): lo dicho no se pierde.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<FakeVoiceRecorder> recorders;
  late FakeSpokenTextService service;

  setUp(() => (:recorders, :service) =
      installFakeVoice('Primero esto. Después lo otro.'));
  tearDown(SpokenDraft.reset);

  SpokenDraft draft([String key = 'manual:uno']) =>
      SpokenDraft.of(key, place: 'manual', about: key);

  test('se habla, se escribe una frase por línea y se sigue hablando',
      () async {
    final one = draft();
    expect(one.isEmpty, isTrue);
    await one.speak();
    expect(one.stage, SpokenStage.recording);
    recorders.single.runs(const Duration(seconds: 12));
    expect(one.elapsed, const Duration(seconds: 12));
    await one.done();
    expect(one.stage, SpokenStage.quiet);
    expect(one.text.text, 'Primero esto.\nDespués lo otro.');
    expect(service.asked, [('manual', 3)]);

    service.says = 'Y al final esto.';
    await one.speak();
    await one.done();
    expect(one.text.text, 'Primero esto.\nDespués lo otro.\nY al final esto.');
  });

  test('si no se pudo escribir, la grabación sigue ahí', () async {
    final one = draft();
    service.error = StateError('sin red');
    await one.speak();
    await one.done();
    expect(one.stage, SpokenStage.failed);
    expect(one.isEmpty, isFalse);
    expect(UnsavedWork.any, isTrue, reason: 'la app no se cierra encima');
    service.error = null;
    await one.retry();
    expect(recorders.single.starts, 1, reason: 'nadie la dice de nuevo');
    expect(one.text.text, startsWith('Primero esto.'));
  });

  test('descartar bota lo que venía en camino y deja lo escrito', () async {
    final one = draft();
    one.text.text = 'Lo que ya estaba.';
    service.writing = Completer();
    await one.speak();
    final writing = one.done();
    await pumpEventQueue();
    expect(one.stage, SpokenStage.writing);
    one.discard();
    service.writing!.complete();
    await writing;
    expect(one.stage, SpokenStage.quiet);
    expect(one.text.text, 'Lo que ya estaba.');

    await one.speak();
    one.discard();
    expect(recorders.single.cancels, 1);
    expect(one.stage, SpokenStage.quiet);
  });

  test('sin micrófono o sin voz lo dice', () async {
    final one = draft();
    recorders.single.refuses = 'Sin permiso para usar el micrófono.';
    await one.speak();
    expect(one.stage, SpokenStage.quiet);
    expect(one.problem, 'Sin permiso para usar el micrófono.');
    recorders.single
      ..refuses = null
      ..hears = null;
    await one.speak();
    expect(one.problem, isNull);
    await one.done();
    expect(one.problem, 'No se oyó nada');
    expect(service.asked, isEmpty, reason: 'nada que mandar');
  });

  test('lo que no se entendió no borra nada', () async {
    final one = draft();
    one.text.text = 'Antes.';
    service.says = '  ';
    await one.speak();
    await one.done();
    expect(one.problem, 'No se entendió');
    expect(one.text.text, 'Antes.');
  });

  test('mientras el equipo pide permiso, apretar otra vez no graba dos veces',
      () async {
    final one = draft();
    recorders.single.asking = Completer();
    final first = one.speak();
    expect(one.isStarting, isTrue);
    await one.speak();
    recorders.single.asking!.complete();
    await first;
    expect(recorders.single.starts, 1);
    expect(one.stage, SpokenStage.recording);
  });

  test('al llegar al tope se escribe sola', () async {
    final one = draft();
    await one.speak();
    recorders.single.ends();
    await pumpEventQueue();
    expect(one.stage, SpokenStage.quiet);
    expect(one.text.text, startsWith('Primero esto.'));
  });

  test('quien se va mientras habla la encuentra escrita al volver', () async {
    final one = draft();
    await one.speak();
    one.leave('manual:uno');
    await pumpEventQueue();
    expect(SpokenDraft.unfinished<String>('manual'), 'manual:uno');
    expect(SpokenDraft.unfinished<String>('otra_parte'), isNull);
    expect(draft().text.text, startsWith('Primero esto.'));
    // Guardada, no queda.
    draft().text.clear();
    draft().leave('manual:uno');
    expect(SpokenDraft.unfinished<String>('manual'), isNull);
    expect(UnsavedWork.any, isFalse);
  });

  test('hay un micrófono: empezar otra escribe la que se estaba diciendo',
      () async {
    final one = draft(), two = draft('manual:dos');
    await one.speak();
    await two.speak();
    await pumpEventQueue();
    expect(one.stage, SpokenStage.quiet);
    expect(one.text.text, isNotEmpty);
    expect(two.stage, SpokenStage.recording);
  });

  test('una frase por línea, sin partir una hora ni un monto', () {
    expect(spokenLines(' Abrir. ¿Y después? Prender las luces! 2 vueltas. '),
        'Abrir.\n¿Y después?\nPrender las luces!\n2 vueltas.');
    expect(spokenLines(r'A las 10.30 hay $20.000 en la caja'),
        r'A las 10.30 hay $20.000 en la caja');
    expect(spokenLines('ej. una cámara'), 'ej. una cámara');
    expect(spokenLines(''), '');
  });
}
