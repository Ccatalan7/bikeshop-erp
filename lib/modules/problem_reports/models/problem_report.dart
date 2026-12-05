import 'package:flutter/foundation.dart';

/// Un reporte de problema acordado con el asistente (20261205003000).
///
/// Lo escribe sólo la base (aprobación, vigilante del Mac, «quedó bien»); la
/// app lo lee con su RLS: quien reportó ve los suyos y quien administra el
/// taller, todos.
enum ProblemReportStatus {
  agreed('agreed', 'Esperando a Claude'),
  inReview('in_review', 'Claude lo está revisando'),
  resolved('resolved', 'Arreglado'),
  answered('answered', 'Respondido'),
  needsOwner('needs_owner', 'Espera al dueño'),
  failed('failed', 'No se pudo arreglar solo');

  const ProblemReportStatus(this.wire, this.label);

  final String wire;
  final String label;

  bool get isOpen => this == agreed || this == inReview;

  static ProblemReportStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wire == value) return status;
    }
    return null;
  }
}

const Map<String, String> problemReportKindLabels = <String, String>{
  'broken': 'Algo falla',
  'data_mismatch': 'Un dato no cuadra',
  'missing': 'Falta algo',
  'idea': 'Una idea',
};

const Map<String, String> _stepLabels = <String, String>{
  'agreed': 'Acordado',
  'claimed': 'Claude lo tomó',
  'cause_found': 'Claude encontró la causa',
  'fix_tested': 'Arreglo probado',
  'published': 'Publicado',
  'note': 'Nota',
  'resolved': 'Arreglado',
  'answered': 'Respondido',
  'needs_owner': 'Espera al dueño',
  'failed': 'No se pudo arreglar solo',
  'feedback_ok': 'Quedó bien',
  'reopened': 'Todavía falla',
};

@immutable
class ProblemReportStep {
  const ProblemReportStep({required this.at, required this.kind, this.text});

  final DateTime at;
  final String kind;
  final String? text;

  String get label => _stepLabels[kind] ?? kind;

  static ProblemReportStep? fromJson(Object? value) {
    if (value is! Map) return null;
    final at = DateTime.tryParse('${value['at']}');
    final kind = value['kind'];
    if (at == null || kind is! String || kind.isEmpty) return null;
    final text = value['text'];
    return ProblemReportStep(
      at: at,
      kind: kind,
      text: text is String && text.trim().isNotEmpty ? text.trim() : null,
    );
  }
}

@immutable
class ProblemReport {
  const ProblemReport({
    required this.id,
    required this.reportNo,
    required this.reportedBy,
    required this.reporterName,
    required this.kind,
    required this.title,
    required this.statement,
    required this.evidence,
    required this.screen,
    required this.route,
    required this.appVersion,
    required this.platform,
    required this.status,
    required this.reply,
    required this.resolvedVersion,
    required this.closedAt,
    required this.feedback,
    required this.feedbackNote,
    required this.timeline,
    required this.createdAt,
    this.legacyImport = false,
  });

  final String id;
  final int reportNo;
  final String reportedBy;
  final String reporterName;
  final String kind;
  final String title;
  final String statement;
  final List<String> evidence;
  final String? screen;
  final String? route;
  final String? appVersion;
  final String? platform;
  final ProblemReportStatus status;
  final String? reply;
  final String? resolvedVersion;
  final DateTime? closedAt;
  final String? feedback;
  final String? feedbackNote;
  final List<ProblemReportStep> timeline;
  final DateTime createdAt;

  /// Vino del formulario «Debug» (20261205013000): su respuesta es una nota
  /// del traspaso, no de Claude.
  final bool legacyImport;

  String get kindLabel => problemReportKindLabels[kind] ?? 'Reporte';

  /// Quien reportó puede decir si quedó bien mientras no lo haya dicho.
  bool get waitsForFeedback =>
      (status == ProblemReportStatus.resolved ||
          status == ProblemReportStatus.answered) &&
      feedback == null;

  /// Una fila que no cumple el contrato no se muestra a medias: se descarta.
  static ProblemReport? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final reportNo = json['report_no'];
    final reportedBy = json['reported_by'];
    final status = ProblemReportStatus.fromWire(json['status']);
    final createdAt = DateTime.tryParse('${json['created_at']}');
    final title = json['title'];
    final statement = json['statement'];
    if (id is! String ||
        reportNo is! int ||
        reportedBy is! String ||
        status == null ||
        createdAt == null ||
        title is! String ||
        statement is! String) {
      return null;
    }
    final context = json['context'];
    String? contextText(String key) {
      if (context is! Map) return null;
      final value = context[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final evidence = json['evidence'];
    final timeline = json['timeline'];
    final feedback = json['feedback'];
    return ProblemReport(
      id: id,
      reportNo: reportNo,
      reportedBy: reportedBy,
      reporterName:
          (json['reporter_name'] as String?)?.trim().isNotEmpty == true
              ? (json['reporter_name'] as String).trim()
              : 'Alguien del taller',
      kind: json['kind'] is String ? json['kind'] as String : 'broken',
      title: title,
      statement: statement,
      evidence: evidence is List
          ? List<String>.unmodifiable(
              evidence
                  .whereType<String>()
                  .where((line) => line.trim().isNotEmpty),
            )
          : const <String>[],
      screen: contextText('screen'),
      route: contextText('route'),
      appVersion: contextText('appVersion'),
      platform: contextText('platform'),
      status: status,
      reply: (json['reply'] as String?)?.trim().isNotEmpty == true
          ? (json['reply'] as String).trim()
          : null,
      resolvedVersion: json['resolved_version'] as String?,
      closedAt: DateTime.tryParse('${json['closed_at']}'),
      feedback: feedback == 'ok' || feedback == 'still_failing'
          ? feedback as String
          : null,
      feedbackNote:
          (json['feedback_note'] as String?)?.trim().isNotEmpty == true
              ? (json['feedback_note'] as String).trim()
              : null,
      timeline: timeline is List
          ? List<ProblemReportStep>.unmodifiable(
              timeline
                  .map(ProblemReportStep.fromJson)
                  .whereType<ProblemReportStep>(),
            )
          : const <ProblemReportStep>[],
      createdAt: createdAt,
      legacyImport: context is Map && context['legacyBugReportId'] != null,
    );
  }
}
