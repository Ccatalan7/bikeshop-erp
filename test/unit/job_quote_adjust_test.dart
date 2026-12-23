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

  group('hasta donde le alcanza', () {
    JobQuoteAdjustment quote({num discount = 0}) => JobQuoteAdjustment.fromMap({
          ...jobQuoteAdjustJson(lines: [
            for (final (index, line) in jobQuoteAdjustLines.indexed)
              {
                ...line,
                'place': const [1, 3, 2][index]
              },
          ]),
          'discount': discount,
        })!;

    test('entra primero lo que va primero, y sigue lo que quepa', () {
      final three = quote();
      expect(three.takesCap, isTrue);
      // Patines 6.000, limpieza 15.000, cadena 16.000.
      expect(three.upTo(22000), JobQuoteOut.lines(['cadena']));
      expect(three.upTo(20000), JobQuoteOut.lines(['cadena', 'limpieza']));
      expect(three.totalWith(three.upTo(36999)), 21000);
      expect(three.upTo(37000).isEmpty, isTrue);
      expect(three.canAgree(three.upTo(5000)), isFalse);
    });

    test('el descuento también alcanza para más', () {
      final three = quote(discount: 1000);
      expect(three.totalWith(three.upTo(20000)), 20000);
    });

    test('si todo va en el mismo presupuesto, queda el entero y su tope', () {
      JobQuoteAdjustment same(int lines) =>
          JobQuoteAdjustment.fromMap(jobQuoteAdjustJson(lines: [
            for (final (index, line) in jobQuoteAdjustLines.take(lines).indexed)
              {...line, 'place': index + 1, 'kind': 'recommended'},
          ]))!;
      expect(same(3).kinds.single.$1, 'complete');
      expect(same(3).kinds.single.$2.isEmpty, isTrue);
      // De dos cosas se apaga una.
      expect(same(2).kinds, isEmpty);
    });

    test('sin orden no se pregunta', () {
      expect(
          JobQuoteAdjustment.fromMap(jobQuoteAdjustJson())!.takesCap, isFalse);
    });
  });

  group('con otro repuesto', () {
    JobQuoteAdjustment quote({List<int>? places}) =>
        JobQuoteAdjustment.fromMap(jobQuoteAdjustJson(lines: [
          for (final (index, line) in jobQuoteAdjustLinesWithParts.indexed)
            {...line, if (places != null) 'place': places[index]},
        ]))!;

    test('se lee qué trae la línea y con qué más se hace', () {
      final [pads, chain, cleaning] = quote().lines;
      expect((pads.partLabel, pads.hasSides, pads.hasChoices),
          ('Saiguan', true, true));
      expect(pads.others.map((one) => '${one.label} ${one.price.round()}'),
          ['PATIN 902U C/U 1500', 'Taiwan 3500']);
      expect((chain.hasSides, chain.hasChoices), (false, true));
      expect(cleaning.hasChoices, isFalse);
    });

    test('cambia lo que cuesta la línea, entera o de un lado', () {
      final three = quote();
      final [pads, chain, _] = three.lines;
      final out = const JobQuoteOut().withPart(pads, pads.others.first);
      expect(out.isEmpty, isFalse);
      expect((out.amountOf(pads), three.totalWith(out)), (3000, 34000));
      expect(three.laterWith(out), 0);
      final rear = out.withOnly(pads, JobQuoteSide.rear);
      expect((rear.leftOf(pads), three.laterWith(rear)), (1500, 1500));
      expect(rear.withPart(chain, chain.others.single).toJson(), [
        {'id': 'patines', 'side': 'front'},
        {'id': 'cadena', 'to': 'z8'},
        {'id': 'patines', 'to': 'sin-marca'},
      ]);
      expect(out.withPart(pads, null), const JobQuoteOut());
    });

    test('a lo que queda para después no se le cambia el repuesto', () {
      final chain = quote().lines[1];
      final out = const JobQuoteOut()
          .withPart(chain, chain.others.single)
          .without(chain);
      expect(out.toJson(), [
        {'id': 'cadena'},
      ]);
      // Si vuelve, vuelve con el que se había elegido.
      expect(out.withAll(chain).toJson(), [
        {'id': 'cadena', 'to': 'z8'},
      ]);
    });

    test('al volver a leer queda sólo el que sigue en la bodega', () {
      final three = quote();
      final [pads, chain, _] = three.lines;
      final out = const JobQuoteOut()
          .withPart(pads, pads.others.last)
          .withPart(chain, chain.others.single);
      final again = JobQuoteAdjustment.fromMap(jobQuoteAdjustJson(
          lines: [jobQuoteAdjustLines[0], jobQuoteAdjustLinesWithParts[1]]))!;
      expect(out.keeping(again.lines).toJson(), [
        {'id': 'cadena', 'to': 'z8'},
      ]);
    });

    test('lo que se ahorra alcanza para más', () {
      final three = quote(places: [1, 2, 3]);
      final [pads, chain, _] = three.lines;
      expect(three.upTo(32000).toJson(), [
        {'id': 'limpieza'},
      ]);
      final cheaper = three.upTo(32000,
          parts: {'patines': pads.others.first, 'cadena': chain.others.single});
      expect(cheaper.leavesSame(const JobQuoteOut()), isTrue);
      expect(three.totalWith(cheaper), 31600);
    });

    test('con un tope puesto se vuelve a armar, y elegir otro lo conserva',
        () async {
      const kinds = ['essential', 'recommended', 'complete'];
      final service = FakeJobQuoteAdjustService(jobQuoteAdjustJson(lines: [
        for (final (index, line) in jobQuoteAdjustLinesWithParts.indexed)
          {...line, 'place': index + 1, 'kind': kinds[index]},
      ]));
      final sheet = JobQuoteAdjustController(
          jobId: 'trabajo', service: service, previewDelay: Duration.zero);
      addTearDown(sheet.dispose);
      await sheet.load();
      final [pads, chain, _] = sheet.quote!.lines;
      sheet.useCap(35000);
      expect(sheet.total, 22000);
      sheet.usePart(chain, chain.others.single);
      expect((sheet.cap, sheet.total), (35000, 34600));
      sheet.useKind('recommended');
      expect((sheet.cap, sheet.total), (null, 19600));
      sheet.usePart(pads, pads.others.first);
      expect(sheet.total, 16600);
      final result = await sheet.apply(JobQuoteThen.save);
      expect(result?.total, 16600);
      expect(service.applied.single.out, [
        {'id': 'limpieza'},
        {'id': 'cadena', 'to': 'z8'},
        {'id': 'patines', 'to': 'sin-marca'},
      ]);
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
