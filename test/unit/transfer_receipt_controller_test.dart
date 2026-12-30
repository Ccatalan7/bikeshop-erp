import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/receipt_option.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_matcher.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';

import '../support/fake_transfer_receipt_service.dart';

void main() {
  late FakeTransferReceiptService service;
  late int loads;

  setUp(() {
    service = FakeTransferReceiptService(
        reading: readingOf('Tomas Vera Diaz', 118300));
    loads = 0;
  });

  TransferReceiptController open() {
    final it = TransferReceiptController(
      service: service,
      load: () async {
        loads++;
        return (
          bytes: Uint8List(4),
          name: 'comprobante.jpg',
          mimeType: 'image/jpeg',
        );
      },
    );
    addTearDown(it.dispose);
    return it;
  }

  test('apagado no lee la imagen ni dice nada', () async {
    service.on = false;
    final it = open();
    await it.start();
    expect(it.stage, TransferReceiptStage.none);
    expect(loads, 0);
  });

  test('lo que no es un comprobante no se busca', () async {
    service.reading = null;
    final it = open();
    await it.start();
    expect(it.stage, TransferReceiptStage.other);
    expect(await it.isReceipt, isFalse);
    expect(service.looks, 0);
  });

  test('si no se pudo leer, se intenta otra vez con la misma imagen', () async {
    service.readError = StateError('sin red');
    final it = open();
    await it.start();
    expect(it.stage, TransferReceiptStage.unread);

    service.readError = null;
    await it.read();
    expect(it.stage, TransferReceiptStage.ready);
    expect(loads, 1);
  });

  test('una sola calza: queda marcada, se anota y se guarda su imagen',
      () async {
    final it = open();
    await it.start();
    expect(it.option!.key, 'wages:tomas-21');
    expect(it.canNote, isTrue);

    await it.note();
    await pumpEventQueue();
    expect(it.stage, TransferReceiptStage.noted);
    expect(service.notes.single.option.key, 'wages:tomas-21');
    expect(service.attached, ['anotado']);
    expect(it.noted!.fileId, 'imagen');
    expect(it.imageState, ReceiptImageState.saved);
  });

  test('dos toques son un solo pago', () async {
    final it = open();
    await it.start();
    await Future.wait([it.note(), it.note()]);
    expect(service.notes, hasLength(1));
  });

  test('un reintento lleva la misma llave', () async {
    service.noteProblem = TransferReceiptProblem.unknown;
    final it = open();
    await it.start();
    await it.note();
    expect(it.stage, TransferReceiptStage.ready);
    expect(it.problem, TransferReceiptProblem.unknown);
    expect(it.option!.key, 'wages:tomas-21');

    await it.note();
    expect(it.stage, TransferReceiptStage.noted);
    expect(service.notes.first.key, service.notes.last.key);
  });

  test('lo que cambió recién se vuelve a mirar, y va con otra llave', () async {
    service.noteProblem = TransferReceiptProblem.changed;
    final it = open();
    await it.start();
    // Mientras tanto, alguien pagó esa semana en Nóminas.
    service.answer = sheetOf(weeks: const []);
    await it.note();
    expect(it.problem, TransferReceiptProblem.changed);
    expect(it.match!.answer, ReceiptAnswer.choose);
    expect(it.option, isNull);

    it.choose(it.match!.options.first);
    expect(it.problem, isNull);
    await it.note();
    expect(service.notes.first.key, isNot(service.notes.last.key));
  });

  test('otro aparato lo anotó recién: se muestra ése', () async {
    service.noteProblem = TransferReceiptProblem.changed;
    final it = open();
    await it.start();
    service.answer = sheetOf(noted: anotado(fileId: 'imagen'));
    await it.note();
    expect(it.stage, TransferReceiptStage.noted);
    expect(it.noted!.already, isTrue);
    expect(it.problem, isNull);
    expect(service.attached, isEmpty);
  });

  test('ya anotado y sin su imagen: compartirlo otra vez sólo la sube',
      () async {
    service.answer = sheetOf(noted: anotado());
    final it = open();
    await it.start();
    await pumpEventQueue();
    expect(it.stage, TransferReceiptStage.noted);
    expect(service.notes, isEmpty);
    expect(service.attached, ['anotado']);
  });

  test('la imagen que no sube se reintenta sin tocar el pago', () async {
    service.imageFails = true;
    final it = open();
    await it.start();
    await it.note();
    await pumpEventQueue();
    expect(it.imageState, ReceiptImageState.failed);
    expect(it.stage, TransferReceiptStage.noted);

    service.imageFails = false;
    await it.retryImage();
    expect(it.imageState, ReceiptImageState.saved);
    expect(service.notes, hasLength(1));
  });

  test('entre varias, nada queda marcado y no se anota sin elegir', () async {
    service.answer =
        sheetOf(weeks: [week(tomas, d(12, 14)), week(tomas, d(12, 21))]);
    final it = open();
    await it.start();
    expect(it.option, isNull);
    expect(it.canNote, isFalse);
    await it.note();
    expect(service.notes, isEmpty);

    it.choose(it.match!.options.last);
    await it.note();
    expect(service.notes.single.option.key, 'wages:tomas-14');
  });

  test('un gasto no se anota sin su categoría', () async {
    service.reading = readingOf('Quien Sea', 9990);
    final it = open();
    await it.start();
    expect(it.option, isA<ExpenseOption>());
    expect(it.canNote, isFalse);

    it.choose((it.option! as ExpenseOption).of(it.sheet!.accounts.first));
    expect(it.canNote, isTrue);
    await it.note();
    expect(service.notes.single.option.pays,
        {'kind': 'expense', 'account': 'transporte'});
  });

  test('lo que no se anota desde aquí no se manda', () async {
    service.reading = readingOf('Tomás Vera', 55000);
    final it = open();
    await it.start();
    it.choose(const PayrollOption());
    expect(it.canNote, isFalse);
    await it.note();
    expect(service.notes, isEmpty);
  });

  test('de otra cuenta no se anota hasta que alguien lo diga', () async {
    service.reading = readingOf('Tomás Vera', 118300, own: false);
    final it = open();
    await it.start();
    expect(it.isForeign, isTrue);
    expect(it.canNote, isFalse);
    it.noteAnyway();
    expect(it.isForeign, isFalse);
    await it.note();
    expect(service.notes, hasLength(1));
  });

  test('deshacer vuelve a preguntar, y anotarlo otra vez es otro pago',
      () async {
    final it = open();
    await it.start();
    await it.note();
    await pumpEventQueue();
    await it.undo();
    expect(service.undone, ['anotado']);
    expect(it.stage, TransferReceiptStage.ready);
    expect(it.noted, isNull);
    expect(it.option!.key, 'wages:tomas-21');

    await it.note();
    await pumpEventQueue();
    expect(service.notes.first.key, isNot(service.notes.last.key));
    // La imagen va también con el nuevo.
    expect(service.attached, ['anotado', 'anotado']);
  });

  test('mientras se vuelve a mirar, «anotado» sigue teniendo qué mostrar',
      () async {
    final it = open();
    await it.start();
    await it.note();
    await pumpEventQueue();
    service.looking = Completer<void>();
    final undoing = it.undo();
    await pumpEventQueue();
    expect(service.undone, ['anotado']);
    // «Hoy» se vuelve a leer con cada cambio, y redibuja la ficha en este rato.
    expect((it.stage, it.noted != null, it.isBusy),
        (TransferReceiptStage.noted, true, true));

    service.looking!.complete();
    await undoing;
    expect((it.stage, it.noted, it.isBusy),
        (TransferReceiptStage.ready, null, false));
  });

  test('deshecho y sin red para volver a mirar: se ofrece intentarlo otra vez',
      () async {
    final it = open();
    await it.start();
    await it.note();
    await pumpEventQueue();
    service.lookProblem = TransferReceiptProblem.unknown;
    await it.undo();
    expect((
      it.stage,
      it.noted,
      it.isBusy,
      it.problem
    ), (
      TransferReceiptStage.unread,
      null,
      false,
      null
    ), reason: 'el pago ya se deshizo: no dice que no se pudo');

    service.lookProblem = null;
    await it.read();
    expect(it.stage, TransferReceiptStage.ready);
    expect(service.undone, hasLength(1));
  });

  test('lo que la cartola ya mostró no se deshace, y queda como estaba',
      () async {
    service.undoProblem = TransferReceiptProblem.inBank;
    final it = open();
    await it.start();
    await it.note();
    await it.undo();
    expect(it.stage, TransferReceiptStage.noted);
    expect(it.problem, TransferReceiptProblem.inBank);
  });

  test('quien cerró la pantalla mientras leía no recibe nada', () async {
    service.reads = Completer<void>();
    final it = TransferReceiptController(
      service: service,
      load: () async =>
          (bytes: Uint8List(4), name: 'a.jpg', mimeType: 'image/jpeg'),
    );
    final reading = it.start();
    await pumpEventQueue();
    it.dispose();
    service.reads!.complete();
    await reading;
    expect(service.looks, 0);
  });
}
