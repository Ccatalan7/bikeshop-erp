import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_version.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_quote_lines.dart';

/// Las versiones del presupuesto (flujo del trabajo, bloque 2,
/// `mechanic_job_quote_versions_v1`): cómo se leen y cómo se dicen.
void main() {
  Map<String, Object?> version(int number, int total,
          {String source = 'envio'}) =>
      {
        'id': 'v$number',
        'version': number,
        'total': total,
        'first_sent_at': '2026-12-09T20:15:00Z',
        'last_sent_at': '2026-12-09T20:15:00Z',
        'sends': 1,
        'source': source,
        'has_lines': source == 'envio',
        'approved': false,
        'changes': number == 1
            ? null
            : {
                'lines': [
                  {
                    'kind': 'removed',
                    'name': 'Cable',
                    'amount': -5000,
                    'before_quantity': 1
                  },
                ],
                'discount': 0,
                'amount': -5000,
              },
      };

  test('the versions come newest first, with what changed', () {
    final history = JobQuoteHistory.fromMap({
      'job_id': 'job-1',
      'versions': [version(1, 104000), version(2, 99000)],
      'pending': null,
    })!;
    expect(history.latest!.version, 2);
    expect(history.versions.last.version, 1);
    expect(history.latest!.changes!.lines.single.kind,
        JobQuoteLineChangeKind.removed);
    expect(history.pending, isNull);
    expect(jobQuoteStatusLine(history), 'Enviado v2 · 09/12');
    expect(jobQuoteMoneyLine(history), r'Enviado v2 $99.000');
  });

  test('a change after sending is said with its sign', () {
    final history = JobQuoteHistory.fromMap({
      'job_id': 'job-1',
      'versions': [version(1, 67000)],
      'pending': {
        'total': 73000,
        'changes': {
          'lines': [
            {
              'kind': 'added',
              'name': 'Puños',
              'amount': 6000,
              'after_quantity': 1
            },
          ],
          'discount': 0,
          'amount': 6000,
        },
      },
    })!;
    expect(jobQuoteChangedSinceSent(history), isTrue);
    expect(jobQuoteStatusLine(history), r'Enviado v1 · cambió +$6.000');
    expect(jobQuoteMoneyLine(history), r'Enviado v1 $67.000 · Cambió +$6.000');
  });

  test('each kind of change, the discount and a total-only history', () {
    expect(
      jobQuoteChangeLines(JobQuoteChanges.fromMap({
        'lines': [
          {
            'kind': 'added',
            'name': 'Puños',
            'amount': 6000,
            'after_quantity': 1
          },
          {
            'kind': 'removed',
            'name': 'Cable',
            'amount': -5000,
            'before_quantity': 1
          },
          {
            'kind': 'changed',
            'name': 'Cadena',
            'amount': 15000,
            'before_quantity': 1,
            'after_quantity': 2,
          },
        ],
        'discount': 2000,
        'amount': 14000,
      })!),
      [
        r'+ Puños · $6.000',
        r'− Cable · −$5.000',
        r'Cadena 1 → 2 · +$15.000',
        r'Descuento · −$2.000',
      ],
    );
    expect(
      jobQuoteChangeLines(JobQuoteChanges.fromMap(
          {'lines': [], 'discount': 0, 'amount': -8000})!),
      [r'Total · −$8.000'],
    );
  });

  test('a history version knows it has no lines', () {
    final history = JobQuoteHistory.fromMap({
      'job_id': 'job-1',
      'versions': [version(1, 55000, source: 'historia')],
    })!;
    expect(history.latest!.fromHistory, isTrue);
    expect(history.latest!.hasLines, isFalse);
  });

  test('nothing sent: nothing to say', () {
    expect(jobQuoteStatusLine(null), isNull);
    expect(
        jobQuoteMoneyLine(
            JobQuoteHistory.fromMap({'job_id': 'job-1', 'versions': []})),
        isNull);
    expect(JobQuoteHistory.fromMap({'versions': []}), isNull);
  });
}
