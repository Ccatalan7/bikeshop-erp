import 'package:intl/intl.dart';

import '../../bikeshop/models/job_next_step.dart'
    show JobStepCode, jobStepMoney;
import 'agent_today.dart';
import 'agent_today_copy.dart';
import 'today_claude.dart';

// Cómo se lee en «Hoy» lo que tiene Claude. La fila queda en su lugar: mientras
// lo arma dice quién la tiene, y al terminar, qué hay que aprobar.

/// Lo que Claude puede armar de [item]. Nulo si no es algo que sepa hacer: no se
/// ofrece lo que va a rechazar.
TodayClaudeAsk? todayClaudeAsk(AgentTodayItem item) {
  final job = item.job;
  if (item.kind == AgentTodayKind.jobQuote && job != null) {
    // El que ya tiene líneas, o ya salió, se completa a mano.
    final isBlank = job.total <= 0 &&
        item.missing?.sentAt == null &&
        job.step != JobStepCode.sendQuote &&
        job.step != JobStepCode.resendQuote;
    return isBlank ? TodayClaudeAsk.quote(item.key, job: job.id) : null;
  }
  return agentTodayAnswersHere(item)
      ? TodayClaudeAsk.reply(item.key, chat: item.conversationId!)
      : null;
}

/// La fila de lo que tiene Claude. Mientras lo arma no dice más que eso; lista,
/// trae lo que dejó en vez de lo que faltaba.
AgentTodayLine todayClaudeLine(AgentTodayItem item, AgentTodayLine line) {
  final work = item.claude;
  if (work == null || !work.isHis) return line;
  final isReady = work.isReady;
  final money =
      isReady && work.isQuote ? work.totalWithout().toDouble() : line.money;
  final count = work.lines.length;
  return AgentTodayLine(
    icon: line.icon,
    title: line.title,
    heading: line.heading,
    label: isReady ? 'Listo para aprobar' : line.label,
    facts: !isReady
        ? const []
        : [
            const AgentTodayFact('listo para aprobar', step: true, good: true),
            if (work.isQuote) ...[
              AgentTodayFact(jobStepMoney(money!), money: true),
              AgentTodayFact(count == 1 ? '1 cosa' : '$count cosas'),
            ] else if (work.text case final text?)
              AgentTodayFact('«${_start(text)}»'),
          ],
    money: money,
    moneyNote: isReady ? null : line.moneyNote,
    change: isReady ? null : line.change,
    primary: isReady
        ? const AgentTodayButton('Revisar', AgentTodayAction.openHere)
        : line.primary,
    secondary: line.secondary,
  );
}

/// Quién la tiene, o por qué volvió. Nulo si no hay nada que decir de él.
AgentTodayFact? todayClaudeFact(AgentTodayItem item) => switch (item.claude) {
      final work? when work.isWorking => AgentTodayFact(
          'Claude · ${work.isQuote ? 'armándolo' : 'escribiéndola'}'),
      final work? when !work.isHis =>
        AgentTodayFact('Claude no pudo: ${work.why ?? 'sin respuesta'}'),
      _ => null,
    };

/// El presupuesto que dejó armado, para la ficha donde se aprueba. Nulo si no
/// hay ninguno: la respuesta se aprueba donde se contesta el chat.
TodayClaudeWork? todayClaudeQuote(AgentTodayItem item) => switch (item.claude) {
      final work? when work.isReady && work.isQuote => work,
      _ => null,
    };

({String? over, String title})? todayClaudeHeading(AgentTodayItem item) {
  final work = todayClaudeQuote(item);
  if (work == null) return null;
  final who = item.customerName?.trim() ?? '';
  return (
    over: [
      'Claude lo armó',
      if (work.seconds case final seconds?) todayClaudeTook(seconds),
    ].join(' · '),
    title:
        'Presupuesto para ${who.isEmpty ? item.job?.number ?? 'un cliente' : who}',
  );
}

/// `40 segundos`, `2 minutos`.
String todayClaudeTook(int seconds) => seconds < 90
    ? '$seconds segundo${seconds == 1 ? '' : 's'}'
    : '${(seconds / 60).round()} minutos';

/// Dónde va: `adelante`, `atrás`. Nulo si no depende del lado.
String? todayClaudeSide(String? side) => switch (side) {
      'front' => 'adelante',
      'rear' => 'atrás',
      'both' => 'adelante y atrás',
      _ => null,
    };

/// `adelante · calza con 9 velocidades · quedan 3`.
String? todayClaudeLineDetail(TodayClaudeLine line) {
  final text = [
    if (line.quantity > 1) '${line.quantity} unidades',
    todayClaudeSide(line.side),
    line.why,
    switch (line.stock) {
      null => null,
      0 => 'no queda',
      1 => 'queda 1',
      final left => 'quedan $left',
    },
  ].nonNulls.join(' · ');
  return text.isEmpty ? null : toBeginningOfSentenceCase(text);
}

/// El comienzo de una respuesta, sin cortar una palabra.
String _start(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= 70) return flat;
  final cut = flat.substring(0, 70);
  final space = cut.lastIndexOf(' ');
  return '${space > 40 ? cut.substring(0, space) : cut}…';
}
