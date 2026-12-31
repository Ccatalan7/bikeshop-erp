import 'package:flutter/foundation.dart';

import '../services/bike_pending_work.dart';
import 'bikeshop_models.dart';

// Lo que lleva un presupuesto, lo que salió de él y lo que nadie agregó, como lo
// lee `job_quote_kinds_v1` (20261231750000).

/// Qué tan pronto hay que hacer algo. Es también en cuál de los tres
/// presupuestos va: Esencial, Recomendado o Completo.
enum JobNeed {
  asked('Lo que pidió'),
  soon('Recomendado'),
  later('Puede esperar');

  const JobNeed(this.label);

  final String label;

  static JobNeed _of(Map raw) {
    if (raw['only_if'] != null) return later;
    if (raw['asked'] == true || raw['need'] == 'vital') return asked;
    return raw['need'] == 'soon' ? soon : later;
  }
}

/// A qué grupo va algo, en qué lugar y por qué.
@immutable
class JobQuoteWork {
  const JobQuoteWork({required this.need, required this.place, this.why});

  final JobNeed need;
  final int place;

  /// Lo que se vio en el diagnóstico: `Muy gastada`.
  final String? why;
}

/// Algo que pidió el cliente o el diagnóstico y nadie agregó.
@immutable
class JobFoundWork {
  const JobFoundWork({
    required this.work,
    required this.name,
    required this.gap,
    this.reason,
    this.quantity = 1,
    this.amount,
    this.isAbout = false,
  });

  final JobQuoteWork work;

  /// `Mantención de maza, atrás`.
  final String name;

  /// Con qué se agrega, o cómo se busca.
  final BikePendingGap gap;

  /// Con qué motivo se descarta: `Cambio pedido`, donde se lee `Lo pidió`.
  final String? reason;
  final double quantity;

  /// Lo que suma. Nulo si nadie lo sabe hasta elegirlo.
  final double? amount;

  /// El repuesto está por elegir: es el precio del que más se usa.
  final bool isAbout;

  /// Una por bici, por pieza y por lado.
  String get key => '${gap.jobBikeId}:${gap.key}:${gap.side}';

  /// «No hace falta» se guarda por pieza y motivo, no por lado: las dos ruedas
  /// con lo mismo se descartan juntas.
  bool dismissesWith(JobFoundWork other) =>
      gap.jobBikeId == other.gap.jobBikeId &&
      gap.key == other.gap.key &&
      reason == other.reason;

  /// Como lo entienden quienes ya ofrecen y descartan lo que pide el diagnóstico.
  BikePendingWork asPending({required String jobId, String? bikeId}) =>
      BikePendingWork(
        itemId: '',
        jobId: jobId,
        bikeId: bikeId,
        sameJob: true,
        basis: BikePendingBasis.sheet,
        name: name,
        reason: reason ?? work.why,
        quantity: quantity,
        unitPrice: 0,
        gap: gap,
        line: MechanicJobItem.fromJson({
          'product_name': name,
          'item_type': gap.service ? 'service' : 'product',
          'location_key': gap.side,
          'quantity': quantity,
        }),
      );
}

@immutable
class JobQuoteWorks {
  const JobQuoteWorks({
    this.lines = const {},
    this.waiting = const {},
    this.found = const [],
  });

  /// Cada línea del presupuesto, por su id.
  final Map<String, JobQuoteWork> lines;

  /// Lo que salió de él y espera, por el id con que vuelve.
  final Map<String, JobQuoteWork> waiting;
  final List<JobFoundWork> found;

  static JobQuoteWorks fromMap(Object? raw) {
    final lines = <String, JobQuoteWork>{};
    final waiting = <String, JobQuoteWork>{};
    final found = <JobFoundWork>[];
    if (raw case {'works': final List rows}) {
      for (final row in rows.whereType<Map>()) {
        final work = JobQuoteWork(
          need: JobNeed._of(row),
          place: _number(row['n'])?.toInt() ?? rows.length,
          why: _text(row['why']),
        );
        if (_text(row['line_id']) case final id?) {
          lines[id] = work;
        } else if (_text(row['waits']) case final id?) {
          waiting[id] = work;
        } else if (BikePendingGap.fromMap(row['gap']) case final gap?) {
          found.add(JobFoundWork(
            work: work,
            name: _text(row['work']) ?? work.why ?? 'Servicio',
            gap: gap,
            reason: _text((row['gap'] as Map)['reason']),
            quantity: _number((row['gap'] as Map)['quantity']) ?? 1,
            amount: _number(row['amount']),
            isAbout: row['about'] == true,
          ));
        }
      }
    }
    return JobQuoteWorks(lines: lines, waiting: waiting, found: found);
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _number(Object? value) => switch (value) {
      num() => value.toDouble(),
      String() => double.tryParse(value),
      _ => null,
    };
