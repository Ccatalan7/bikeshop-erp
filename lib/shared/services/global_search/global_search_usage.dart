import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Cuántas veces y cuándo se abrió un destino desde el buscador.
@immutable
class GlobalSearchUsageStat {
  const GlobalSearchUsageStat({required this.count, required this.lastOpened});

  final int count;
  final DateTime lastOpened;
}

/// Lo que este usuario abre, y **con qué palabra lo pide**.
///
/// Son tres aprendizajes distintos:
///
/// - **La costumbre** (`stats`): qué abre seguido. Desempata entre parecidos.
/// - **El vocabulario** (`choices`): qué eligió *después de escribir tal
///   cosa*. Con dos elecciones de lo mismo con la misma consulta, esa consulta
///   pasa a ser su **atajo**: «pos» y cuatro veces Postiza es la palabra de
///   esa persona para la postiza, y va primero (2026-12-18). Una sola vez sólo
///   desempata, para que un clic equivocado no quede grabado.
/// - **La reformulación**: escribir «plata para comprar», no abrir nada, y a
///   los segundos escribir «disponible» y abrirlo enseña que la primera frase
///   también pide Disponible. Se guarda como vocabulario de la primera.
///
/// Todo pierde la mitad de su peso cada 30 días y vence a los 120. No es un
/// historial: la palabra se guarda sólo como llave de lo que se eligió con
/// ella, y nunca una que tenga forma de RUT, teléfono, correo o monto.
@immutable
class GlobalSearchUsage {
  const GlobalSearchUsage(this.stats, [this.choices = const {}]);

  static const GlobalSearchUsage empty = GlobalSearchUsage(
    <String, GlobalSearchUsageStat>{},
  );

  final Map<String, GlobalSearchUsageStat> stats;

  /// Consulta plegada → destinos elegidos con ella.
  final Map<String, Map<String, GlobalSearchUsageStat>> choices;

  /// Techo del premio dentro de un nivel (`GlobalSearchTier`). Alcanza para
  /// reordenar alternativas parecidas, nunca para saltar de nivel.
  static const int maxWithinTierBonus = 12;
  static const int _habitCeiling = 2;
  static const int _vocabularyCeiling = 7;
  static const int _prefixCeiling = 3;

  /// Con cuántas elecciones una consulta se vuelve el atajo de esa fila.
  static const int shortcutPicks = 2;

  /// Sobre este número de aperturas ya no se gana más.
  static const int _countCeiling = 6;
  static const int _halfLifeDays = 30;
  static const int _expiryDays = 120;
  static const int _maxLearnedQueries = 240;
  static const int _minLearnedQueryLength = 2;

  /// Una consulta con forma de dato de una persona o de plata no se guarda.
  static bool isSensitive(String query) {
    final compact = query.replaceAll(RegExp(r'[\s.\-+()$]'), '');
    if (query.contains('@')) return true;
    if (RegExp(r'^\d{7,8}[0-9k]$').hasMatch(compact)) return true; // RUT
    if (RegExp(r'^(56)?9\d{8}$').hasMatch(compact)) return true; // celular
    if (RegExp(r'\d{6,}').hasMatch(compact)) return true; // montos, cuentas
    if (query.contains(r'$')) return true;
    return false;
  }

  /// 1 recién elegido, 0,5 a los 30 días, 0 pasados los 120.
  static double _weight(DateTime lastOpened, DateTime now) {
    final days = now.difference(lastOpened).inHours / 24;
    if (days < 0 || days > _expiryDays) return 0;
    return math.pow(0.5, days / _halfLifeDays).toDouble();
  }

  static double _strength(GlobalSearchUsageStat? stat, DateTime now) {
    if (stat == null) return 0;
    final capped = math.min(stat.count, _countCeiling) / _countCeiling;
    return capped * _weight(stat.lastOpened, now);
  }

  /// Lo que pesa la costumbre y el vocabulario de [id] dentro de su nivel.
  int bonusWithinTier(
    String id, {
    required String query,
    required DateTime now,
  }) {
    var bonus = _habitCeiling * _strength(stats[id], now);
    if (query.length >= _minLearnedQueryLength) {
      final exact = choices[query]?[id];
      if (exact != null) {
        // Una sola elección ya pesa: es lo que esa persona quiso con esto.
        final picks = math.min(exact.count, _countCeiling);
        bonus += _vocabularyCeiling *
            (0.5 + 0.5 * picks / _countCeiling) *
            _weight(exact.lastOpened, now);
      } else if (query.length >= 3) {
        var best = 0.0;
        for (final learned in choices.entries) {
          if (!learned.key.startsWith(query)) continue;
          final stat = learned.value[id];
          if (stat == null) continue;
          best = math.max(best, _strength(stat, now));
        }
        bonus += _prefixCeiling * best;
      }
    }
    return math.min(maxWithinTierBonus, bonus.round());
  }

  /// [id] se eligió con esta misma consulta dos veces o más, hace poco.
  bool isShortcut(String query, String id, {required DateTime now}) {
    final stat = choices[query]?[id];
    if (stat == null || stat.count < shortcutPicks) return false;
    return _weight(stat.lastOpened, now) > 0;
  }

  /// Lo que se eligió con esta consulta, aunque su texto no calce con ella.
  Set<String> learnedIdsFor(String query, {required DateTime now}) {
    final forQuery = choices[query];
    if (forQuery == null) return const <String>{};
    return <String>{
      for (final entry in forQuery.entries)
        if (_weight(entry.value.lastOpened, now) > 0) entry.key,
    };
  }

  /// Registra que, escribiendo [query], se abrió [id]. [previousQuery] es lo
  /// que se escribió justo antes sin abrir nada: también pedía esto.
  GlobalSearchUsage recording(
    String id, {
    required DateTime now,
    String? query,
    String? previousQuery,
  }) {
    final previous = stats[id];
    final nextStats = Map<String, GlobalSearchUsageStat>.from(stats);
    nextStats[id] = GlobalSearchUsageStat(
      count: (previous?.count ?? 0) + 1,
      lastOpened: now,
    );

    final nextChoices = <String, Map<String, GlobalSearchUsageStat>>{
      for (final entry in choices.entries) entry.key: entry.value,
    };
    void learn(String? raw) {
      final key = raw?.trim();
      if (key == null || key.length < _minLearnedQueryLength) return;
      if (isSensitive(key)) return;
      final forQuery = Map<String, GlobalSearchUsageStat>.from(
        nextChoices[key] ?? const <String, GlobalSearchUsageStat>{},
      );
      final previousChoice = forQuery[id];
      forQuery[id] = GlobalSearchUsageStat(
        count: (previousChoice?.count ?? 0) + 1,
        lastOpened: now,
      );
      nextChoices[key] = Map<String, GlobalSearchUsageStat>.unmodifiable(
        forQuery,
      );
    }

    learn(query);
    final earlier = previousQuery?.trim();
    if (earlier != null && earlier != query?.trim()) learn(earlier);

    return GlobalSearchUsage(
      Map<String, GlobalSearchUsageStat>.unmodifiable(nextStats),
      Map<String, Map<String, GlobalSearchUsageStat>>.unmodifiable(nextChoices),
    );
  }

  /// Los destinos más usados, para la lista de antes de escribir.
  List<String> topIds({required DateTime now, int limit = 6}) {
    double strength(String id) => _strength(stats[id], now);
    final ranked = stats.keys.where((id) => strength(id) > 0).toList()
      ..sort((left, right) {
        final byStrength = strength(right).compareTo(strength(left));
        if (byStrength != 0) return byStrength;
        return left.compareTo(right);
      });
    return ranked.take(limit).toList(growable: false);
  }

  /// Descarta lo vencido y lo sensible, para que el archivo no crezca sin fin.
  GlobalSearchUsage pruned({required DateTime now}) {
    final keptStats = <String, GlobalSearchUsageStat>{
      for (final entry in stats.entries)
        if (_weight(entry.value.lastOpened, now) > 0) entry.key: entry.value,
    };

    final keptChoices = <String, Map<String, GlobalSearchUsageStat>>{};
    for (final learned in choices.entries) {
      if (isSensitive(learned.key)) continue;
      final live = <String, GlobalSearchUsageStat>{
        for (final choice in learned.value.entries)
          if (_weight(choice.value.lastOpened, now) > 0)
            choice.key: choice.value,
      };
      if (live.isNotEmpty) keptChoices[learned.key] = live;
    }

    if (keptChoices.length > _maxLearnedQueries) {
      final ordered = keptChoices.keys.toList()
        ..sort((left, right) => _lastSeen(keptChoices[right]!)
            .compareTo(_lastSeen(keptChoices[left]!)));
      final trimmed = <String, Map<String, GlobalSearchUsageStat>>{
        for (final key in ordered.take(_maxLearnedQueries))
          key: keptChoices[key]!,
      };
      keptChoices
        ..clear()
        ..addAll(trimmed);
    }

    return GlobalSearchUsage(
      Map<String, GlobalSearchUsageStat>.unmodifiable(keptStats),
      Map<String, Map<String, GlobalSearchUsageStat>>.unmodifiable(keptChoices),
    );
  }

  static DateTime _lastSeen(Map<String, GlobalSearchUsageStat> forQuery) {
    var latest = DateTime.fromMillisecondsSinceEpoch(0);
    for (final stat in forQuery.values) {
      if (stat.lastOpened.isAfter(latest)) latest = stat.lastOpened;
    }
    return latest;
  }

  String encode() => jsonEncode(<String, dynamic>{
        'v': 2,
        'd': <String, dynamic>{
          for (final entry in stats.entries)
            entry.key: _encodeStat(entry.value),
        },
        'q': <String, dynamic>{
          for (final learned in choices.entries)
            learned.key: <String, dynamic>{
              for (final choice in learned.value.entries)
                choice.key: _encodeStat(choice.value),
            },
        },
      });

  static Map<String, dynamic> _encodeStat(GlobalSearchUsageStat stat) =>
      <String, dynamic>{
        'n': stat.count,
        't': stat.lastOpened.toUtc().toIso8601String(),
      };

  static GlobalSearchUsageStat? _decodeStat(dynamic value) {
    if (value is! Map) return null;
    final count = value['n'];
    final lastOpened = DateTime.tryParse('${value['t']}');
    if (count is! int || count <= 0 || lastOpened == null) return null;
    return GlobalSearchUsageStat(count: count, lastOpened: lastOpened);
  }

  static Map<String, GlobalSearchUsageStat> _decodeStats(dynamic source) {
    if (source is! Map) return const <String, GlobalSearchUsageStat>{};
    final stats = <String, GlobalSearchUsageStat>{};
    for (final entry in source.entries) {
      final key = entry.key;
      final stat = _decodeStat(entry.value);
      if (key is String && stat != null) stats[key] = stat;
    }
    return stats;
  }

  /// Un archivo corrupto o de una versión anterior no puede romper el
  /// buscador: se vuelve a aprender, que cuesta dos clics. La versión 1 —sólo
  /// destinos, sin vocabulario— se lee igual.
  static GlobalSearchUsage decode(String? source) {
    if (source == null || source.isEmpty) return empty;
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return empty;

      if (decoded['v'] != 2) {
        return GlobalSearchUsage(
          Map<String, GlobalSearchUsageStat>.unmodifiable(
            _decodeStats(decoded),
          ),
        );
      }

      final choices = <String, Map<String, GlobalSearchUsageStat>>{};
      final rawQueries = decoded['q'];
      if (rawQueries is Map) {
        for (final learned in rawQueries.entries) {
          final key = learned.key;
          if (key is! String) continue;
          final forQuery = _decodeStats(learned.value);
          if (forQuery.isNotEmpty) {
            choices[key] = Map<String, GlobalSearchUsageStat>.unmodifiable(
              forQuery,
            );
          }
        }
      }

      return GlobalSearchUsage(
        Map<String, GlobalSearchUsageStat>.unmodifiable(
          _decodeStats(decoded['d']),
        ),
        Map<String, Map<String, GlobalSearchUsageStat>>.unmodifiable(choices),
      );
    } catch (_) {
      return empty;
    }
  }
}
