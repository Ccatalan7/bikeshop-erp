import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_adjust.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_quote_adjust_service.dart';

import '../support/job_quote_adjust_fakes.dart';

// Ajustar un presupuesto cuando el cliente duda: las cuentas de la pantalla
// son las de la base, y una orden repetida sale una sola vez. Todo inventado.

Map<String, dynamic> _quote({String seen = 'a1', List<Map>? lines}) =>
    jobQuoteAdjustJson(seen: seen, lines: lines);

void main() {
  group('lo que se lee', () {
    test('el presupuesto, lo que dijo el cliente y cada línea', () {
      final quote = JobQuoteAdjustment.fromMap(_quote())!;
      expect(quote.customer, 'Camila');
      expect(quote.version, 1);
      expect(quote.via, JobQuoteVia.chat);
      expect(quote.refusal, isNull);
      expect(quote.said.single.text, '¿Qué le podríamos bajar?');
      expect(quote.lines.map((line) => line.name),
          ['Patines de freno', 'Cadena', 'Limpieza de transmisión']);
      final pads = quote.lines.first;
      expect(pads.hasSides, isTrue);
      expect(pads.safety, isTrue);
      expect(pads.sideReasons[JobQuoteSide.rear], 'Frena poco');
      expect(quote.lines.last.cleaning, isTrue);
    });

    test('si no se puede enviar, el motivo', () {
      final quote = JobQuoteAdjustment.fromMap({
        ..._quote(),
        'via': null,
        'refusal': {
          'ok': false,
          'reason': 'no_mobile',
          'message': 'El cliente no tiene un celular válido para WhatsApp.',
        },
      })!;
      expect(quote.via, isNull);
      expect(quote.refusal, contains('celular'));
    });

    test('uno que ya no se ajusta no es un presupuesto vacío', () {
      expect(
        JobQuoteAdjustment.fromMap({
          'ok': false,
          'reason': 'quote_approved',
          'message': 'El presupuesto ya está aprobado.',
        }),
        isNull,
      );
      expect(JobQuoteAdjustment.fromMap(null), isNull);
      expect(JobQuoteAdjustment.fromMap(const []), isNull);
    });
  });

  group('lo que se apaga', () {
    final quote = JobQuoteAdjustment.fromMap(_quote())!;
    final pads = quote.lines[0];
    final chain = quote.lines[1];
    final cleaning = quote.lines[2];

    test('una línea entera o un lado, con su monto', () {
      var out = const JobQuoteOut();
      expect(quote.totalWith(out), 37000);
      out = out.without(chain);
      expect(out.isOff(chain), isTrue);
      expect(quote.totalWith(out), 21000);
      expect(quote.laterWith(out), 16000);
      out = out.withOnly(pads, JobQuoteSide.rear);
      expect(out.isOff(pads), isFalse);
      expect(out.onlySide(pads), JobQuoteSide.rear);
      expect(out.leftOf(pads), 3000);
      expect(quote.totalWith(out), 18000);
      expect(out.toJson(), [
        {'id': 'cadena'},
        {'id': 'patines', 'side': 'front'},
      ]);
      out = out.withAll(pads).withAll(chain);
      expect(out, const JobQuoteOut());
      expect(quote.totalWith(out), 37000);
    });

    test('una que no viene de a dos no se parte', () {
      expect(const JobQuoteOut().withOnly(chain, JobQuoteSide.front).isEmpty,
          isTrue);
    });

    test('el descuento se resta, y nunca queda en menos de cero', () {
      final less = JobQuoteAdjustment.fromMap({..._quote(), 'discount': 5000})!;
      expect(less.totalWith(const JobQuoteOut()), 32000);
      final almost = const JobQuoteOut().without(chain).without(cleaning);
      expect(less.totalWith(almost), 1000);
      expect(less.canAgree(almost), isTrue);
      final nothing = almost.without(pads);
      expect(less.totalWith(nothing), 0);
      expect(less.canAgree(nothing), isFalse);
    });

    test('al volver a leer, queda lo que todavía existe', () {
      final out = const JobQuoteOut()
          .without(chain)
          .withOnly(pads, JobQuoteSide.front)
          .without(cleaning);
      const single = JobQuoteAdjustLine(
        id: 'patines',
        name: 'Patines de freno',
        quantity: 1,
        unitPrice: 3000,
        amount: 3000,
      );
      expect(out.keeping([chain, single]).toJson(), [
        {'id': 'cadena'},
      ]);
    });
  });

  group('la hoja', () {
    test('escribe el mensaje cuando se deja de tocar, una sola vez', () async {
      final service = FakeJobQuoteAdjustService(_quote());
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: const Duration(milliseconds: 5),
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      expect(sheet.message, contains(r'Total: $37.000'));
      expect(sheet.messageStale, isFalse);
      sheet.leaveForLater(sheet.quote!.lines[1]);
      sheet.leaveForLater(sheet.quote!.lines[2]);
      expect(sheet.total, 6000);
      expect(sheet.later, 31000);
      expect(sheet.messageStale, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.previews, 1);
      expect(sheet.messageStale, isFalse);
      expect(sheet.message, contains(r'Total: $6.000'));
    });

    test('si otra persona lo cambió, se vuelve a leer y lo dice', () async {
      final service = FakeJobQuoteAdjustService(_quote());
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      // Sacaron la limpieza en otro equipo.
      service.json = _quote(
        seen: 'a2',
        lines: jobQuoteAdjustLines.take(2).toList(),
      );
      sheet.leaveForLater(sheet.quote!.lines[1]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sheet.quote!.lines, hasLength(2));
      expect(sheet.out.isOff(sheet.quote!.lines[1]), isTrue);
      expect(sheet.total, 6000);
      expect(sheet.messageStale, isFalse);
      expect(sheet.notice, contains('Se volvió a cargar'));
    });

    test('la misma orden lleva la misma llave hasta que cambia', () async {
      final service = FakeJobQuoteAdjustService(_quote())
        ..answers = [
          const JobQuoteAdjustResult.unknown(),
          const JobQuoteAdjustResult.unknown(),
          const JobQuoteAdjustResult.unknown(),
          const JobQuoteAdjustResult(
              ok: true, then: JobQuoteThen.send, total: 21000),
        ];
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      sheet.leaveForLater(sheet.quote!.lines[1]);
      expect(await sheet.apply(JobQuoteThen.send), isNull);
      expect(sheet.notice, contains('no sale dos veces'));
      expect(await sheet.apply(JobQuoteThen.send), isNull);
      expect(
        await sheet.apply(
          JobQuoteThen.approve,
          channel: JobApprovalChannel.inPerson,
        ),
        isNull,
      );
      expect((await sheet.apply(JobQuoteThen.send))!.total, 21000);
      final keys = service.applied.map((order) => order.key).toList();
      expect(keys[0], keys[1]);
      expect(keys[2], isNot(keys[0]));
      expect(service.applied.first.seen, 'a1');
      expect(service.applied.first.out, [
        {'id': 'cadena'},
      ]);
      expect(service.applied[2].channel, 'in_person');
    });

    test('rechazada por un cambio ajeno, conserva lo que se había apagado',
        () async {
      final service = FakeJobQuoteAdjustService(_quote())
        ..answers = [
          const JobQuoteAdjustResult(
            ok: false,
            reason: 'quote_changed',
            message: 'Alguien cambió el presupuesto recién. '
                'Se volvió a cargar.',
          ),
        ];
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      sheet.leaveForLater(sheet.quote!.lines[1]);
      service.json = _quote(seen: 'a2');
      expect(await sheet.apply(JobQuoteThen.send), isNull);
      expect(sheet.applying, isNull);
      expect(sheet.quote!.message.seen, 'a2');
      expect(sheet.out.isOff(sheet.quote!.lines[1]), isTrue);
      expect(sheet.notice, contains('Se volvió a cargar'));
    });

    test('mientras se aplica no se toca', () async {
      final waiting = Completer<JobQuoteAdjustResult>();
      final service = FakeJobQuoteAdjustService(_quote())..waiting = waiting;
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      final running = sheet.apply(JobQuoteThen.send);
      expect(sheet.applying, JobQuoteThen.send);
      expect(sheet.canSend, isFalse);
      sheet.leaveForLater(sheet.quote!.lines[1]);
      expect(sheet.out.isEmpty, isTrue);
      expect(await sheet.apply(JobQuoteThen.send), isNull);
      waiting.complete(
          const JobQuoteAdjustResult(ok: true, then: JobQuoteThen.send));
      expect((await running)!.ok, isTrue);
      expect(service.applied, hasLength(1));
    });

    test('guardar necesita algo que guardar, y todo apagado no queda nada',
        () async {
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: FakeJobQuoteAdjustService(_quote()),
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      expect(sheet.canSend, isTrue);
      expect(sheet.canSave, isFalse);
      sheet.leaveForLater(sheet.quote!.lines[1]);
      expect(sheet.canSave, isTrue);
      sheet.leaveForLater(sheet.quote!.lines[0]);
      sheet.leaveForLater(sheet.quote!.lines[2]);
      expect(sheet.canSend, isFalse);
      expect(sheet.canAgree, isFalse);
    });

    test('uno ya aprobado dice por qué no se ajusta', () async {
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: FakeJobQuoteAdjustService({
          'ok': false,
          'reason': 'quote_approved',
          'message': 'El presupuesto ya está aprobado.',
        }),
      );
      addTearDown(sheet.dispose);
      await sheet.load();
      expect(sheet.quote, isNull);
      expect(sheet.refusal, 'El presupuesto ya está aprobado.');
      expect(sheet.canSend, isFalse);
    });
  });

  group('lo que propone Claude', () {
    JobQuoteAdjustController open(FakeJobQuoteAdjustService service) {
      final sheet = JobQuoteAdjustController(
        jobId: 'trabajo',
        service: service,
        previewDelay: Duration.zero,
      );
      addTearDown(sheet.dispose);
      return sheet;
    }

    test('parte con eso apagado y su mensaje, sin otro viaje', () async {
      final service =
          FakeJobQuoteAdjustService(jobQuoteAdjustJson(leaves: ['cadena']));
      final sheet = open(service);
      await sheet.load();
      expect(sheet.out, JobQuoteOut.lines(const ['cadena']));
      expect(sheet.followsProposal, isTrue);
      expect(sheet.alreadyAgreed, isFalse);
      expect(sheet.total, 21000);
      expect(sheet.messageStale, isFalse);
      expect(sheet.message, contains(r'$21.000'));

      // Ir y volver tampoco pide nada.
      sheet.keepAll();
      expect(sheet.total, 37000);
      expect(sheet.followsProposal, isFalse);
      expect(sheet.messageStale, isFalse);
      expect(sheet.message, contains(r'$37.000'));
      sheet.useProposal();
      expect(sheet.message, contains(r'$21.000'));
      await pumpEventQueue();
      expect(service.previews, 0);
    });

    test('se dice en una frase, sin repetir', () {
      expect(jobQuoteWithout(const []), isNull);
      expect(jobQuoteWithout(['Cadena']), 'sin cadena');
      expect(jobQuoteWithout(['Cadena', 'Centrado de rueda', 'Puños']),
          'sin cadena, centrado de rueda y puños');
      expect(
        jobQuoteWithout(['Freno hidráulico', 'Freno hidráulico', 'Inflado']),
        'sin freno hidráulico e inflado',
      );
      expect(jobQuoteWithout(['KMC X9', 'Hielo']), 'sin KMC X9 y hielo');
    });

    test('una línea que ya no está no se propone', () async {
      final service = FakeJobQuoteAdjustService(
          jobQuoteAdjustJson(leaves: ['cadena', 'motor']));
      final sheet = open(service);
      await sheet.load();
      expect(sheet.out, JobQuoteOut.lines(const ['cadena']));
      expect(sheet.followsProposal, isTrue);
    });

    test('al volver a leer manda lo que eligió la persona', () async {
      final service =
          FakeJobQuoteAdjustService(jobQuoteAdjustJson(leaves: ['cadena']));
      final sheet = open(service);
      await sheet.load();
      sheet.keepAll();
      await sheet.load();
      expect(sheet.out.isEmpty, isTrue);
      expect(sheet.total, 37000);
    });

    test('sin líneas que proponer, la hoja abre como siempre', () async {
      final service = FakeJobQuoteAdjustService(
          jobQuoteAdjustJson(leaves: const [], agreed: true));
      final sheet = open(service);
      await sheet.load();
      expect(sheet.proposed, isNull);
      expect(sheet.followsProposal, isFalse);
      expect(sheet.alreadyAgreed, isTrue);
      expect(sheet.total, 37000);
    });
  });

  group('esencial, recomendado y completo', () {
    JobQuoteAdjustment quote(List<String?> kinds) =>
        JobQuoteAdjustment.fromMap(jobQuoteAdjustJson(lines: [
          for (final (index, line) in jobQuoteAdjustLines.indexed)
            {...line, if (kinds[index] case final kind?) 'kind': kind},
        ]))!;
    List<String> said(JobQuoteAdjustment quote) => [
          for (final (kind, out) in quote.kinds)
            '$kind ${quote.totalWith(out).round()}',
        ];

    test('cada uno deja para después lo que va en el siguiente', () {
      final three = quote(['essential', 'recommended', 'complete']);
      expect(said(three),
          ['essential 6000', 'recommended 22000', 'complete 37000']);
      expect(three.kinds.first.$2, JobQuoteOut.lines(['cadena', 'limpieza']));
      expect(three.kinds.last.$2.isEmpty, isTrue);
    });

    test('no se ofrecen dos que son lo mismo, ni uno sin nada', () {
      expect(said(quote(['recommended', 'recommended', 'complete'])),
          ['recommended 22000', 'complete 37000']);
      expect(said(quote(['essential', 'essential', 'complete'])),
          ['recommended 22000', 'complete 37000']);
      expect(quote(['complete', 'complete', 'complete']).kinds, isEmpty);
      expect(quote([null, null, null]).kinds, isEmpty);
      expect(quote(['essential', 'recommended', null]).kinds, isEmpty);
    });
  });
}
