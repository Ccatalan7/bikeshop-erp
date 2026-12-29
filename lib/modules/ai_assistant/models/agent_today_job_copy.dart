import '../../bikeshop/models/job_glance.dart';
import '../../bikeshop/services/job_glance_service.dart' show JobLastWord;
import 'agent_today.dart';
import 'agent_today_copy.dart';
import 'agent_today_sheet_copy.dart';

// Qué dice la ficha de un trabajo en «Hoy». Lo que va primero depende de a qué se
// viene: quien repara mira qué hay que hacerle, quien manda el presupuesto mira
// qué lleva, y quien la entrega, qué se le hizo y cuánto debe.

/// A qué se viene con el trabajo de una fila.
enum AgentTodayJobView {
  /// A repararla.
  work,

  /// A que su dueño diga que sí.
  offer,

  /// A entregarla.
  done;

  /// Nulo si la fila no es de un trabajo, o si trata de otra cosa: lo que se
  /// conversó, una bici que quedó sin trabajo.
  static AgentTodayJobView? of(AgentTodayItem item) {
    final job = item.job;
    if (job == null || item.loose != null) return null;
    return switch (item.kind) {
      AgentTodayKind.jobWorkshop ||
      AgentTodayKind.jobDiagnose ||
      AgentTodayKind.jobPaused =>
        work,
      AgentTodayKind.jobQuote ||
      AgentTodayKind.jobNoAnswer ||
      AgentTodayKind.jobOpenQuote =>
        offer,
      AgentTodayKind.jobPickup || AgentTodayKind.jobUnclaimed => done,
      AgentTodayKind.visit => job.stage == 'para_retirar' ? done : offer,
      _ => null,
    };
  }

  /// El nombre de sus líneas.
  String get linesTitle => switch (this) {
        work => 'Qué hacer',
        offer => 'Qué lleva',
        done => 'Qué se le hizo',
      };
}

/// Lo que se lee bajo el nombre de la bici: cuándo hay que tenerla, desde cuándo
/// está y qué la apura. La plata va con las líneas y el motivo, en el encabezado.
List<AgentTodayFact> agentTodayJobFacts(
  AgentTodayItem item,
  AgentTodayLine line, {
  required DateTime now,
}) {
  final label = line.label.toLowerCase();
  final bike = item.job?.bike?.trim();
  return [
    // El encabezado de un presupuesto dice para quién es, no en qué está.
    if (item.kind == AgentTodayKind.jobQuote && item.missing?.sentAt != null)
      AgentTodayFact(line.label, urgent: true),
    for (final fact in line.facts)
      if (!fact.money &&
          !fact.step &&
          !fact.inBody &&
          fact.text != bike &&
          !label.contains(fact.text.toLowerCase()))
        fact,
    for (final reason in agentTodayReasons(item, line, now: now))
      // De quién es ya se sabe: está arriba.
      AgentTodayFact(reason.replaceFirst('su bici está aquí', 'aquí')),
  ];
}

/// Lo que pide el diagnóstico y no está, si se puede comparar con algo: sin una
/// sola línea sería repetir el encargo.
AgentTodayLack? agentTodayJobLack(AgentTodayItem item, JobGlance? glance) =>
    item.missing != null && glance != null && glance.lines.isEmpty
        ? null
        : agentTodayLack(item);

/// Lo último que escribió, si es de esta visita: lo de hace meses no dice nada
/// de este trabajo. Un margen de tres días: antes de traerla se conversa.
JobLastWord? agentTodayJobWord(
  AgentTodayItem item,
  JobGlance? glance,
  JobLastWord? word,
) {
  final arrived = glance?.arrivedAt;
  if (word == null || arrived == null) return null;
  if (word.at.isBefore(arrived.subtract(const Duration(days: 3)))) return null;
  // Ya se lee arriba.
  final shown = agentTodayMessages(item);
  return shown.any((message) => message.text.trim() == word.text.trim())
      ? null
      : word;
}
