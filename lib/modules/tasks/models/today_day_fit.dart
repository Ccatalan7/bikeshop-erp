import 'package:flutter/foundation.dart';

import '../../ai_assistant/models/agent_today.dart';
import 'today_handoff.dart';
import 'today_turn.dart';

// Cuántas bicis alcanzan a quedar listas hoy (20261231222000).
//
// Aquí no hay horas por trabajo: medido con 82 del taller, el cálculo se
// equivoca en casi tres. Lo que sí se repite es cuántas quedan listas desde esta
// hora hasta cerrar, con cuánta gente hay.
//
// Contrato: docs/architecture/metricas-de-operacion-del-taller.md «Qué cabe hoy».

/// Lo que contesta `workshop_day_fit_v1`.
@immutable
class WorkshopDayFit {
  const WorkshopDayFit({
    required this.closesAt,
    required this.chances,
    this.nextDay,
    this.heavy = const {},
  });

  final DateTime closesAt;

  /// De cada cien días así, en cuántos quedó lista al menos una, al menos dos…
  final List<num> chances;

  /// El próximo día abierto.
  final DateTime? nextDay;

  /// Los trabajos que con lo que queda del día casi nunca salen.
  final Set<String> heavy;

  /// «Cabe» acertó 83 de cada 100 desde aquí, y «no cabe», 90 hasta allá.
  static const _sure = 60;
  static const _never = 20;

  /// Las que casi siempre salen.
  int get sure => chances.takeWhile((chance) => chance >= _sure).length;

  /// Hasta cuántas han salido.
  int get most => chances.takeWhile((chance) => chance > _never).length;

  static WorkshopDayFit? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final closesAt =
        DateTime.tryParse(raw['closes_at']?.toString() ?? '')?.toUtc();
    final chances = [
      if (raw['chances'] case final List list)
        for (final chance in list)
          if (chance is num) chance,
    ];
    if (closesAt == null || chances.isEmpty) return null;
    return WorkshopDayFit(
      closesAt: closesAt,
      chances: chances,
      nextDay: DateTime.tryParse(raw['next_day']?.toString() ?? ''),
      heavy: {
        if (raw['heavy'] case final List list)
          for (final id in list) '$id',
      },
    );
  }
}

/// Las bicis por terminar en el orden de «Hoy», partidas en las que alcanzan y
/// las que no. Cuenta el taller entero: la que tiene otra persona también ocupa
/// el día.
@immutable
class WorkshopDayPlan {
  const WorkshopDayPlan({
    this.sure = 0,
    this.most = 0,
    this.fits = const [],
    this.waits = const [],
  });

  factory WorkshopDayPlan.of(
    WorkshopDayFit fit,
    Iterable<AgentTodayCard> cards,
  ) {
    final fits = <AgentTodayCard>[];
    final waits = <AgentTodayCard>[];
    for (final card in cards) {
      final bike = workshopBikeOf(card);
      if (bike == null) continue;
      final isHeavy = fit.heavy.contains(bike.job?.id);
      (isHeavy || fits.length >= fit.most ? waits : fits).add(card);
    }
    return WorkshopDayPlan(
      sure: fit.sure < fits.length ? fit.sure : fits.length,
      most: fits.length,
      fits: fits,
      waits: waits,
    );
  }

  /// Cuántas salen seguro, y hasta cuántas, de las que hay por terminar.
  final int sure;
  final int most;
  final List<AgentTodayCard> fits;
  final List<AgentTodayCard> waits;

  bool get isEmpty => fits.isEmpty && waits.isEmpty;

  /// `Hoy alcanzan 1 o 2 bicis`.
  String get title {
    final all = waits.isEmpty;
    return switch ((sure, most)) {
      (_, 0) => 'Hoy no alcanza ninguna más',
      (0, 1) => 'Hoy alcanza 1 bici a lo más',
      (0, final most) => 'Hoy alcanzan $most bicis a lo más',
      (1, 1) when all => 'Hoy alcanza',
      (1, 1) => 'Hoy alcanza 1 bici',
      (final sure, final most) when sure == most =>
        all ? 'Hoy alcanzan las $most' : 'Hoy alcanzan $most bicis',
      (final sure, final most) when most == sure + 1 =>
        'Hoy alcanzan $sure o $most bicis',
      (final sure, final most) => 'Hoy alcanzan de $sure a $most bicis',
    };
  }
}

/// La bici por terminar que hay en una tarjeta.
AgentTodayItem? workshopBikeOf(AgentTodayCard card) {
  for (final item in card.items) {
    if (item.kind == AgentTodayKind.jobWorkshop) return item;
  }
  return null;
}

/// ¿La hace [person]? La suya, y la que no tiene nadie si es quien repara o si
/// no está quien repara.
bool todayDoesBike(
  AgentTodayCard card, {
  required TodayPerson person,
  required TodayTeam team,
  required DateTime now,
}) {
  final holder = card.item.assignee;
  if (holder != null) return holder.employeeId == person.employeeId;
  return person.isMechanic ||
      !team.people
          .any((other) => other.isMechanic && team.countsOn(other, now: now));
}

/// `quedan 5 h 30`.
String? todayLeftText(DateTime closesAt, {required DateTime now}) {
  final minutes = closesAt.difference(now).inMinutes;
  if (minutes <= 0) return null;
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return switch ((hours, rest)) {
    (0, _) => 'quedan $rest min',
    (1, 0) => 'queda 1 h',
    (_, 0) => 'quedan $hours h',
    _ => 'quedan $hours h ${rest.toString().padLeft(2, '0')}',
  };
}

/// `Mañana`, o el día si el taller no abre mañana.
String todayNextDayLabel(WorkshopDayFit fit, {required DateTime now}) {
  final next = fit.nextDay;
  final name = next == null ? 'mañana' : todayDayName(next, now: now);
  return '${name[0].toUpperCase()}${name.substring(1)}';
}

/// Lo que queda escrito en el chat del cliente: lo manda una persona. No dice
/// para cuándo: eso no se sabe.
String todayWaitsMessage({String? greeting, String? bike}) {
  final hello = greeting == null ? 'Hola' : 'Hola $greeting';
  return '$hello, hoy no alcanzamos a terminar '
      '${bike == null ? 'su bicicleta' : 'su $bike'}. '
      'Apenas esté lista le avisamos por aquí.';
}
