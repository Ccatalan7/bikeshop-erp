import 'package:flutter/foundation.dart';

import '../services/bike_visit_history.dart' show jobLineSystemFromKey;
import '../services/job_line_systems.dart';

/// Lo que una bici recuerda: lo que tiene puesto, cómo está cada sistema, lo que se midió y lo
/// que se vio en sus visitas.
///
/// No se guarda en ninguna parte: la base lo calcula desde los trabajos al preguntarlo
/// (`bike_memory_v1`, R-173).
@immutable
class BikeMemory {
  const BikeMemory({
    this.parts = const [],
    this.states = const [],
    this.measures = const [],
    this.looks = const [],
  });

  factory BikeMemory.fromJson(Map<String, dynamic> json) {
    List<T> all<T>(String key, T Function(Map<String, dynamic>) read) => [
          for (final row in json[key] as List? ?? const [])
            read(Map<String, dynamic>.from(row as Map)),
        ];
    final measures = <String, BikeMeasure>{};
    for (final row in all('measures', (row) => row)) {
      final key = '${row['system']} ${row['key']}';
      final measure = measures.putIfAbsent(
          key, () => BikeMeasure(_system(row), row['key'] as String));
      measure.points.add((
        at: DateTime.parse(row['at'] as String),
        value: (row['value'] as num).toDouble(),
      ));
    }
    return BikeMemory(
      parts: all('parts', BikeMemoryPart._read),
      states: all('systems', BikeMemoryState._read),
      measures: measures.values.toList(),
      looks: all('looks', BikeMemoryLook._read),
    );
  }

  final List<BikeMemoryPart> parts;
  final List<BikeMemoryState> states;
  final List<BikeMeasure> measures;
  final List<BikeMemoryLook> looks;

  bool get isEmpty =>
      parts.isEmpty && states.isEmpty && measures.isEmpty && looks.isEmpty;

  /// Los sistemas de los que se sabe algo y cuándo fue lo último, aunque no se les haya hecho
  /// nada: un freno crítico sin presupuesto también se busca.
  Map<JobLineSystem, DateTime> get lastSeen {
    final last = <JobLineSystem, DateTime>{};
    void seen(JobLineSystem? system, DateTime at) {
      if (system == null || system == JobLineSystem.general) return;
      final before = last[system];
      if (before == null || at.isAfter(before)) last[system] = at;
    }

    for (final part in parts) {
      seen(part.system, part.since);
    }
    for (final state in states) {
      seen(state.system, state.at);
    }
    for (final look in looks.where((look) => look.kind == BikeLookKind.sheet)) {
      for (final system in look.systems) {
        seen(system, look.at);
      }
    }
    return last;
  }
}

JobLineSystem _system(Map<String, dynamic> row) =>
    jobLineSystemFromKey(row['system'] as String?) ?? JobLineSystem.general;

/// Una pieza que puso el taller y sigue puesta.
@immutable
class BikeMemoryPart {
  const BikeMemoryPart({
    required this.name,
    required this.system,
    required this.since,
    this.slot = '',
    this.quantity = 1,
    this.jobNumber,
  });

  factory BikeMemoryPart._read(Map<String, dynamic> row) => BikeMemoryPart(
        name: (row['name'] as String? ?? '').trim(),
        system: _system(row),
        since: DateTime.parse(row['since'] as String),
        slot: row['slot'] as String? ?? '',
        quantity: row['quantity'] as num? ?? 1,
        jobNumber: row['job_number'] as String?,
      );

  final String name;
  final JobLineSystem system;
  final DateTime since;

  /// Qué pieza es: `tire`, `chain`, `rear_derailleur`…
  final String slot;
  final num quantity;
  final String? jobNumber;

  String get label => quantity > 1 ? '$name × $quantity' : name;
}

/// Cómo está un sistema, por lo último que miró la hoja de diagnóstico.
@immutable
class BikeMemoryState {
  const BikeMemoryState({
    required this.system,
    required this.level,
    required this.at,
    this.note,
    this.jobNumber,
  });

  factory BikeMemoryState._read(Map<String, dynamic> row) => BikeMemoryState(
        system: _system(row),
        level: switch (row['status']) {
          'critical' => BikeStateLevel.critical,
          'attention' => BikeStateLevel.attention,
          _ => BikeStateLevel.good,
        },
        at: DateTime.parse(row['seen_at'] as String),
        note: row['note'] as String?,
        jobNumber: row['job_number'] as String?,
      );

  final JobLineSystem system;
  final BikeStateLevel level;
  final DateTime at;

  /// Lo que sigue malo: «Cadena: muy gastada, 0,90 · Piñón: con desgaste».
  final String? note;
  final String? jobNumber;
}

enum BikeStateLevel {
  good('Sin problemas'),
  attention('Atención'),
  critical('Crítico');

  const BikeStateLevel(this.label);
  final String label;
}

/// Lo que se midió de una pieza, visita a visita.
class BikeMeasure {
  BikeMeasure(this.system, this.key, [List<BikeMeasurePoint>? points])
      : points = points ?? [];

  final JobLineSystem system;
  final String key;
  final List<BikeMeasurePoint> points;

  String get title => switch (key) {
        'chain_wear_percent' => 'Desgaste de la cadena',
        'pad_wear_percent' => 'Desgaste de las pastillas',
        'rotor_thickness_mm' => 'Espesor del disco',
        _ => key,
      };

  /// La cadena se dice como en el medidor: 0,75.
  String text(double value) => switch (key) {
        'chain_wear_percent' =>
          (value / 100).toStringAsFixed(2).replaceAll('.', ','),
        'pad_wear_percent' => '${value.round()} %',
        _ => '${value.toStringAsFixed(2).replaceAll('.', ',')} mm',
      };
}

typedef BikeMeasurePoint = ({DateTime at, double value});

/// Lo que se vio o se dijo en una visita.
@immutable
class BikeMemoryLook {
  const BikeMemoryLook({
    required this.kind,
    required this.systems,
    required this.at,
    this.said,
    this.note,
    this.jobNumber,
  });

  factory BikeMemoryLook._read(Map<String, dynamic> row) => BikeMemoryLook(
        kind: BikeLookKind.values.byName(row['kind'] as String),
        systems: {
          for (final key in row['systems'] as List? ?? const [])
            if (jobLineSystemFromKey(key as String?) case final system?) system,
        },
        at: DateTime.parse(row['at'] as String),
        said: row['said'] as String?,
        note: row['note'] as String?,
        jobNumber: row['job_number'] as String?,
      );

  final BikeLookKind kind;
  final Set<JobLineSystem> systems;
  final DateTime at;

  /// Las piezas de la hoja, o el texto como se escribió.
  final String? said;

  /// La nota del mecánico en la hoja.
  final String? note;
  final String? jobNumber;
}

enum BikeLookKind {
  sheet('Diagnóstico'),
  wrote('Nota del taller'),
  asked('Pidió el cliente');

  const BikeLookKind(this.label);
  final String label;
}
