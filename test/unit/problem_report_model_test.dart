import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/problem_reports/models/problem_report.dart';

/// Una fila de `problem_reports` como la entrega PostgREST (20261205003000).
Map<String, dynamic> _row({
  Object? id = '11111111-1111-4111-8111-111111111111',
  Object? status = 'resolved',
  Object? feedback,
  Object? context = const <String, Object?>{
    'screen': 'Sitio Web',
    'route': '/website/editor',
    'appVersion': '1.0.73+61',
    'platform': 'macos',
  },
}) =>
    <String, dynamic>{
      'id': id,
      'report_no': 5,
      'reported_by': '22222222-2222-4222-8222-222222222222',
      'reporter_name': '  Mecánico de prueba  ',
      'kind': 'broken',
      'title': 'La vista previa del editor vuelve al inicio',
      'statement': 'Al apretar «Vista previa», la ventana vuelve al inicio.',
      'evidence': <Object?>['Pasa con el botón de vista previa', '', 7],
      'context': context,
      'status': status,
      'reply': '  Arreglado en el editor.  ',
      'resolved_version': '1.0.74',
      'closed_at': '2026-12-05T01:00:00Z',
      'feedback': feedback,
      'feedback_note': null,
      'timeline': <Object?>[
        <String, Object?>{
          'at': '2026-12-04T23:00:00Z',
          'kind': 'agreed',
          'text': 'Acordado con el asistente',
        },
        <String, Object?>{'at': 'no es fecha', 'kind': 'claimed'},
        <String, Object?>{'at': '2026-12-05T01:00:00Z', 'kind': 'resolved'},
      ],
      'created_at': '2026-12-04T23:00:00Z',
    };

void main() {
  test('a complete row becomes a report with its context and clean lists', () {
    final report = ProblemReport.fromJson(_row())!;

    expect(report.reportNo, 5);
    expect(report.reporterName, 'Mecánico de prueba');
    expect(report.kindLabel, 'Algo falla');
    expect(report.status, ProblemReportStatus.resolved);
    expect(report.screen, 'Sitio Web');
    expect(report.route, '/website/editor');
    expect(report.appVersion, '1.0.73+61');
    expect(report.platform, 'macos');
    expect(report.reply, 'Arreglado en el editor.');
    expect(report.evidence, <String>['Pasa con el botón de vista previa']);
    // Un paso sin fecha válida no se muestra a medias.
    expect(report.timeline.map((step) => step.kind), <String>[
      'agreed',
      'resolved',
    ]);
    expect(report.timeline.first.label, 'Acordado');
    expect(report.legacyImport, isFalse);
  });

  test('only a resolved or answered report without a verdict asks for one', () {
    expect(ProblemReport.fromJson(_row())!.waitsForFeedback, isTrue);
    expect(
      ProblemReport.fromJson(_row(status: 'answered'))!.waitsForFeedback,
      isTrue,
    );
    expect(
      ProblemReport.fromJson(_row(feedback: 'ok'))!.waitsForFeedback,
      isFalse,
    );
    for (final status in <String>[
      'agreed',
      'in_review',
      'needs_owner',
      'failed',
    ]) {
      expect(
        ProblemReport.fromJson(_row(status: status))!.waitsForFeedback,
        isFalse,
        reason: status,
      );
    }
  });

  test('a report brought from the old Debug form is marked as such', () {
    final report = ProblemReport.fromJson(
      _row(
        status: 'needs_owner',
        context: const <String, Object?>{
          'screen': 'Formulario Debug',
          'legacyBugReportId': '33333333-3333-4333-8333-333333333333',
          'imageUrls': <Object?>[],
        },
      ),
    )!;

    expect(report.legacyImport, isTrue);
    expect(report.screen, 'Formulario Debug');
    expect(report.route, isNull);
  });

  test('a row outside the contract is dropped, never shown half-read', () {
    expect(ProblemReport.fromJson(_row(id: null)), isNull);
    expect(ProblemReport.fromJson(_row(status: 'archived')), isNull);
    expect(ProblemReport.fromJson(_row(feedback: 'quizás'))!.feedback, isNull);
  });
}
