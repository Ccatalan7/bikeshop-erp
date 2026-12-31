import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_adjust.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_gateway.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_quote_adjust_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';

// La casilla de una línea va por el mismo comando de «Ajustar presupuesto»
// (`adjust_job_quote_v1`), guardando y sin avisarle a nadie.

class _Shop extends Fake implements BikeshopService {}

class _Inventory extends Fake implements InventoryService {}

class _Quotes extends Fake implements JobQuoteAdjustService {
  _Quotes(this.answers, {this.refusal});

  final List<JobQuoteAdjustResult> answers;
  final String? refusal;
  int loads = 0;
  final sent = <({String seen, String key, JobQuoteThen then, List out})>[];

  @override
  Future<({JobQuoteAdjustment? quote, String? refusal})> load(String jobId,
      {String? conversationId}) async {
    loads++;
    return refusal != null
        ? (quote: null, refusal: refusal)
        : (
            quote: JobQuoteAdjustment(
              jobId: jobId,
              lines: const [],
              message: JobQuoteAdjustMessage(
                  seen: 'huella-$loads', text: '', total: 0),
            ),
            refusal: null,
          );
  }

  @override
  Future<JobQuoteAdjustResult> apply({
    required String jobId,
    required JobQuoteOut out,
    required String seen,
    required JobQuoteThen then,
    required String operationKey,
    Object? channel,
    String? conversationId,
  }) async {
    sent.add((seen: seen, key: operationKey, then: then, out: out.toJson()));
    return answers.removeAt(0);
  }
}

class _Pending extends Fake implements BikePendingWorkService {
  @override
  Future<List<BikePendingWork>> load(
          {Iterable<String> bikeIds = const [], String? jobId}) async =>
      [
        for (final (id, job) in [
          ('l-1', 'j-1'),
          ('l-9', 'j-1'),
          ('l-1', 'j-8')
        ])
          BikePendingWork.fromMap({
            'declined_id': 'd-$job-$id',
            'item_id': id,
            'job_id': job,
            'same_job': job == 'j-1',
            'name': 'Cadena',
            'item': <String, Object?>{'product_name': 'Cadena'},
          })!,
      ];
}

void main() {
  const done = JobQuoteAdjustResult(ok: true);
  const changed = JobQuoteAdjustResult(ok: false, reason: 'quote_changed');

  Future<Map<String, String>> leave(_Quotes quotes) => JobLinesServerGateway(
        shop: _Shop(),
        inventory: _Inventory(),
        quotes: quotes,
        pending: _Pending(),
      ).leave('j-1', ['l-1', 'l-2'], operationKey: 'k-1');

  test('guarda sin avisar, y dice con qué vuelve cada una', () async {
    final quotes = _Quotes([done]);
    // La que la base no anotó no trae con qué volver.
    expect(await leave(quotes), {'l-1': 'd-j-1-l-1'});
    expect(quotes.sent.single.then, JobQuoteThen.save);
    expect(quotes.sent.single.out, [
      {'id': 'l-1'},
      {'id': 'l-2'},
    ]);
  });

  test('si alguien lo cambió recién se lee otra vez, con la misma llave',
      () async {
    final quotes =
        _Quotes([changed, const JobQuoteAdjustResult.unknown(), done]);
    await leave(quotes);
    expect(
        quotes.sent.map((it) => it.seen), ['huella-1', 'huella-2', 'huella-3']);
    expect(quotes.sent.map((it) => it.key).toSet(), {'k-1'},
        reason: 'aunque la anterior haya llegado, es una sola vez');
  });

  test('a la tercera no insiste', () async {
    final quotes = _Quotes([changed, changed, changed, done]);
    await expectLater(
        leave(quotes),
        throwsA(isA<JobLinesRefused>()
            .having((it) => it.message, 'lo que se dice', 'No se guardó')));
    expect(quotes.sent, hasLength(3));
  });

  test('lo que la base no acepta se dice con sus palabras, sin punto',
      () async {
    Matcher says(String text) => throwsA(isA<JobLinesRefused>()
        .having((it) => it.message, 'lo que se dice', text));
    await expectLater(
        leave(_Quotes([], refusal: 'El presupuesto ya está aprobado.')),
        says('El presupuesto ya está aprobado'));
    await expectLater(
        leave(_Quotes([
          const JobQuoteAdjustResult(
              ok: false, reason: 'x', message: 'Esa línea ya no está.'),
        ])),
        says('Esa línea ya no está'));
    await expectLater(
        leave(_Quotes([
          const JobQuoteAdjustResult(
              ok: false,
              reason: 'x',
              message: JobQuoteAdjustResult.fallbackMessage),
        ])),
        says('No se guardó'));
  });
}
