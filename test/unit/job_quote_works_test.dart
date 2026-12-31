import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_works.dart';

// Lo que lleva un presupuesto, lo que espera y lo que nadie agregó, como lo
// contesta `job_quote_kinds_v1` (20261231750000).

void main() {
  test('cada cosa va a su grupo, con su lugar y su porqué', () {
    final works = JobQuoteWorks.fromMap({
      'works': [
        {'n': 1, 'line_id': 'l-freno', 'need': 'vital', 'why': 'Frena poco'},
        // Lo pidió, aunque pueda esperar.
        {'n': 2, 'line_id': 'l-limpieza', 'need': 'later', 'asked': true},
        {'n': 3, 'line_id': 'l-cadena', 'need': 'soon'},
        // Sólo si pasa algo: espera.
        {
          'n': 4,
          'line_id': 'l-cassette',
          'need': 'soon',
          'only_if': 'salta con la cadena nueva',
        },
        {'n': 5, 'waits': 'd-maza', 'need': 'later', 'why': 'Gira áspero'},
      ],
    });
    expect({
      for (final MapEntry(:key, :value) in works.lines.entries) key: value.need,
    }, {
      'l-freno': JobNeed.asked,
      'l-limpieza': JobNeed.asked,
      'l-cadena': JobNeed.soon,
      'l-cassette': JobNeed.later,
    });
    expect((works.lines['l-freno']!.place, works.lines['l-freno']!.why),
        (1, 'Frena poco'));
    expect(works.waiting['d-maza']!.need, JobNeed.later);
    expect(works.found, isEmpty);
  });

  test('lo que falta dice con qué se agrega y con qué motivo se descarta', () {
    final works = JobQuoteWorks.fromMap({
      'works': [
        {
          'n': 1,
          'missing': true,
          'work': 'Pastillas, adelante',
          'need': 'vital',
          'why': 'Lo pidió',
          'asked': true,
          'amount': 26000,
          'gap': {
            'key': 'pads:brakes',
            'job_bike_id': 'b-1',
            'side': 'front',
            'quantity': 2,
            'service': false,
            'reason': 'Cambio pedido',
            'asked': 'change',
            'install': 4000,
            'best': {'product_id': 'p-1', 'name': 'PASTILLA', 'price': 9000},
          },
        },
        // Una base que todavía no dice con qué: no se ofrece.
        {'n': 2, 'missing': true, 'work': 'Cadena', 'need': 'soon'},
      ],
    });
    final found = works.found.single;
    expect((found.key, found.quantity, found.amount, found.isAbout),
        ('b-1:pads:brakes:front', 2, 26000, false));
    expect(found.gap.price, 13000);
    final work = found.asPending(jobId: 'j-1', bikeId: 'bici-1');
    expect(
        (work.reason, work.cost, work.sameJob), ('Cambio pedido', 26000, true));
  });

  test('las dos ruedas con lo mismo se descartan juntas; con otro motivo, no',
      () {
    JobFoundWork hub(String side, String why, {String bike = 'b-1'}) =>
        JobQuoteWorks.fromMap({
          'works': [
            {
              'n': 1,
              'missing': true,
              'work': 'Mantención de maza',
              'need': 'later',
              'why': why,
              'gap': {
                'key': 'bearing:hubs',
                'job_bike_id': bike,
                'side': side,
                'reason': why,
              },
            },
          ],
        }).found.single;
    final front = hub('front', 'Gira áspero');
    expect(hub('rear', 'Gira áspero').dismissesWith(front), isTrue);
    expect(hub('rear', 'Con juego').dismissesWith(front), isFalse);
    expect(
        hub('front', 'Gira áspero', bike: 'b-2').dismissesWith(front), isFalse);
  });

  test('una respuesta que no se entiende no inventa nada', () {
    for (final raw in [
      null,
      const [],
      const {'works': null},
      'x'
    ]) {
      final works = JobQuoteWorks.fromMap(raw);
      expect(works.lines.length + works.waiting.length + works.found.length, 0);
    }
  });
}
