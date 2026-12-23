import 'dart:async';

import 'package:vinabike_erp/modules/bikeshop/models/job_quote_adjust.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_quote_adjust_service.dart';

// Un presupuesto inventado para la hoja de ajuste, y una base de mentira que
// escribe el mensaje como la de verdad.

const jobQuoteAdjustLines = <Map<String, Object?>>[
  {
    'id': 'patines',
    'name': 'Patines de freno',
    'quantity': 2,
    'unit_price': 3000,
    'amount': 6000,
    'sides': ['front', 'rear'],
    'side': null,
    'reason': 'Gastados',
    'side_reasons': {'front': 'Gastados', 'rear': 'Frena poco'},
    'safety': true,
    'cleaning': false,
  },
  {
    'id': 'cadena',
    'name': 'Cadena',
    'quantity': 1,
    'unit_price': 16000,
    'amount': 16000,
    'sides': null,
    'side': null,
    'reason': 'Gastada',
    'side_reasons': null,
    'safety': false,
    'cleaning': false,
  },
  {
    'id': 'limpieza',
    'name': 'Limpieza de transmisión',
    'quantity': 3,
    'unit_price': 5000,
    'amount': 15000,
    'sides': null,
    'side': null,
    'reason': null,
    'side_reasons': null,
    'safety': false,
    'cleaning': true,
  },
];

/// Los patines y la cadena, con lo que hay en la bodega para lo mismo.
final jobQuoteAdjustLinesWithParts = <Map<String, Object?>>[
  {
    ...jobQuoteAdjustLines[0],
    'part': {
      'name': 'PATIN FRENO M.T.B.',
      'brand': 'Saiguan',
      'others': [
        {
          'product_id': 'sin-marca',
          'name': 'PATIN 902U C/U',
          'price': 1500,
          'stock': 5
        },
        {
          'product_id': 'taiwan',
          'name': 'Patin 70mm',
          'brand': 'Taiwan',
          'price': 3500,
          'stock': 1
        },
      ],
    },
  },
  {
    ...jobQuoteAdjustLines[1],
    'part': {
      'name': 'CADENA HV408',
      'brand': 'KMC',
      'others': [
        {
          'product_id': 'z8',
          'name': 'CADENA Z8.3',
          'brand': 'KMC',
          'price': 13600,
          'stock': 3
        },
      ],
    },
  },
  jobQuoteAdjustLines[2],
];

Map<String, dynamic> jobQuoteAdjustJson({
  String seen = 'a1',
  List<Map>? lines,
  String? via = 'chat',
  List<String>? leaves,
  bool agreed = false,
}) {
  final rows = lines ?? jobQuoteAdjustLines;
  final total = rows.fold<num>(0, (sum, line) => sum + (line['amount'] as num));
  return {
    'ok': true,
    'job_id': 'trabajo',
    'job_number': 'PG-00901',
    'customer': 'Camila',
    'item': 'Trek Marlin 7',
    'seen': seen,
    'discount': 0,
    'version': 1,
    'sent_total': total,
    'sent_at': '2026-12-16T20:41:00Z',
    'via': via,
    'refusal': null,
    'said': [
      {'text': '¿Qué le podríamos bajar?', 'at': '2026-12-16T21:05:00Z'},
    ],
    'lines': rows,
    'text': jobQuoteAdjustText(total),
    'total': total,
    // Lo que propone Claude, ya con su mensaje.
    if (leaves != null)
      'proposal': {
        'id': 'propuesta',
        if (agreed) 'agreed': true,
        if (leaves.isNotEmpty) ...{
          'leaves': [
            for (final id in leaves) {'id': id, 'name': id},
          ],
          'message': {
            'ok': true,
            'seen': seen,
            'total': _without(rows, leaves),
            'text': jobQuoteAdjustText(_without(rows, leaves)),
          },
        },
      },
  };
}

num _without(List<Map> rows, List<String> leaves) => rows.fold<num>(
      0,
      (sum, line) =>
          leaves.contains(line['id']) ? sum : sum + (line['amount'] as num),
    );

String jobQuoteAdjustText(num total) =>
    'Camila, el presupuesto de la Trek Marlin 7 queda así:\n\n'
    'Total: \$${(total / 1000).round()}.000\n\n¿Lo dejamos así?';

typedef AppliedQuoteOrder = ({
  String key,
  String then,
  String seen,
  String? channel,
  List<Map<String, String>> out,
});

class FakeJobQuoteAdjustService extends JobQuoteAdjustService {
  FakeJobQuoteAdjustService(this.json);

  Map<String, dynamic> json;
  List<JobQuoteAdjustResult> answers = [];
  Completer<JobQuoteAdjustResult>? waiting;
  int previews = 0;
  final List<AppliedQuoteOrder> applied = [];

  @override
  Future<({JobQuoteAdjustment? quote, String? refusal})> load(
    String jobId, {
    String? conversationId,
  }) async {
    final quote = JobQuoteAdjustment.fromMap(json);
    return (
      quote: quote,
      refusal: quote == null ? json['message'] as String? : null,
    );
  }

  @override
  Future<JobQuoteAdjustMessage?> preview(
    String jobId,
    JobQuoteOut out, {
    String? conversationId,
  }) async {
    previews++;
    final quote = JobQuoteAdjustment.fromMap(json);
    if (quote == null) return null;
    final total = quote.totalWith(out.keeping(quote.lines));
    return JobQuoteAdjustMessage(
      seen: quote.message.seen,
      text: jobQuoteAdjustText(total),
      total: total,
    );
  }

  @override
  Future<JobQuoteAdjustResult> apply({
    required String jobId,
    required JobQuoteOut out,
    required String seen,
    required JobQuoteThen then,
    required String operationKey,
    JobApprovalChannel? channel,
    String? conversationId,
  }) async {
    applied.add((
      key: operationKey,
      then: then.code,
      seen: seen,
      channel: channel?.code,
      out: out.toJson(),
    ));
    if (waiting case final waiting?) return waiting.future;
    if (answers.isNotEmpty) return answers.removeAt(0);
    final quote = JobQuoteAdjustment.fromMap(json)!;
    return JobQuoteAdjustResult(
      ok: true,
      then: then,
      total: quote.totalWith(out),
      laterTotal: quote.laterWith(out),
    );
  }
}
