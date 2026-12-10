import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_skeleton.dart';
import '../models/job_stage.dart';
import '../models/workshop_operation_metrics.dart';
import '../services/workshop_metrics_service.dart';
import 'job_stage_indicator.dart';
import 'workshop_time_marks.dart';

/// «Etapa», con su tramo y sus hitos (lienzo «Etapa, al pasar el mouse» y
/// «En el teléfono, el mismo tramo», 2026-12-09). Una sola regla para la
/// celda de la tabla, su detalle al pasar el mouse, la tarjeta del teléfono y
/// «Tiempos del trabajo» del detalle: todo sale de la base
/// (`workshop_job_tramos_v1`, `workshop_job_stage_detail_v1`).

/// Lo que dice el tramo en curso en una línea: «En cola», «En curso»…
String jobTramoNowLabel(WorkshopTramoKind kind) => switch (kind) {
      WorkshopTramoKind.queue => 'En cola',
      WorkshopTramoKind.paused => 'En pausa',
      WorkshopTramoKind.inProgress => 'En curso',
      _ => kind.label,
    };

/// El tramo es el propio de la etapa y su nombre la repetiría: «Con el
/// cliente», «En el taller», o «Por retirar» bajo «Para retirar».
bool jobTramoRepeatsStage(JobStage? stage, WorkshopTramoKind kind) =>
    switch (kind) {
      WorkshopTramoKind.withCustomer => stage == JobStage.withCustomer,
      WorkshopTramoKind.inWorkshop => stage == JobStage.workshop,
      WorkshopTramoKind.toPickUp => stage == JobStage.readyForPickup,
      _ => false,
    };

/// La línea del tramo bajo la etapa: «Cola · 0,9 h», con la marca de
/// inferido. Las horas siguen corriendo mientras el taller está abierto.
class JobTramoLine extends StatelessWidget {
  const JobTramoLine({
    super.key,
    required this.tramo,
    this.fontSize = 12,
    this.emphasize = false,
    this.omitLabel = false,
    this.now,
  });

  final JobTramo tramo;
  final double fontSize;

  /// Cuando la etapa ya dice lo mismo («Con el cliente»), sólo las horas.
  final bool omitLabel;

  /// El teléfono pone la cifra en negrita («En el taller · **Cola 0,9 h**»).
  final bool emphasize;

  /// Costura de pruebas: la hora con que corren las horas.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hours = formatOpenHours(tramo.hoursAt(now ?? DateTime.now()));
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
      color: emphasize ? scheme.onSurface : scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      label: '${tramo.kind.label}, $hours de taller abierto'
          '${tramo.isInferred ? ', inferido' : ''}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tramo.isInferred) ...[
            WorkshopInferredMark(size: fontSize),
            const SizedBox(width: 5),
          ],
          // En una columna angosta se corta el nombre, nunca las horas:
          // «Por diagnost… · 11 h».
          if (!omitLabel)
            Flexible(
              child: Text(
                tramo.kind.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          Text(
            omitLabel
                ? hours
                : emphasize
                    ? ' $hours'
                    : ' · $hours',
            maxLines: 1,
            style: style,
          ),
        ],
      ),
    );
  }
}

/// La celda «Etapa» de la tabla: los cinco tramos, el nombre de la etapa y,
/// en un trabajo abierto, el tramo en que va con sus horas.
class JobStageCell extends StatelessWidget {
  const JobStageCell({super.key, required this.stage, this.tramo});

  final JobStage? stage;
  final JobTramo? tramo;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        JobStageIndicator(stage: stage),
        if (tramo != null) ...[
          const SizedBox(height: 4),
          JobTramoLine(
            tramo: tramo!,
            omitLabel: jobTramoRepeatsStage(stage, tramo!.kind),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Leer el detalle de un trabajo
// ---------------------------------------------------------------------------

/// Las lecturas del detalle en vuelo y recién llegadas, por trabajo: pasar el
/// mouse dos veces por la misma celda no vuelve a pedirlo. Vive un minuto, y
/// una lectura que falló no se guarda.
class JobStageDetailReads {
  JobStageDetailReads._();

  static final Map<String, ({DateTime at, Future<JobStageDetail?> read})>
      _reads = {};
  static const Duration _lifetime = Duration(minutes: 1);

  static Future<JobStageDetail?> read(
    String jobId, {
    required String version,
    WorkshopMetricsService? service,
  }) {
    final key = '$jobId|$version';
    final now = DateTime.now();
    final existing = _reads[key];
    if (existing != null && now.difference(existing.at) < _lifetime) {
      return existing.read;
    }
    _reads.removeWhere((_, value) => now.difference(value.at) >= _lifetime);
    final read = (service ?? WorkshopMetricsService()).loadStageDetail(jobId);
    _reads[key] = (at: now, read: read);
    read.catchError((Object _) {
      _reads.remove(key);
      return null;
    });
    return read;
  }

  /// Sólo para pruebas.
  @visibleForTesting
  static void clear() => _reads.clear();
}

/// Pide el detalle de «Etapa» de un trabajo y lo muestra.
class JobStageDetailLoader extends StatefulWidget {
  const JobStageDetailLoader({
    super.key,
    required this.jobId,
    required this.version,
    required this.builder,
    this.service,
    this.fallbackPadding = const EdgeInsets.symmetric(vertical: 12),
  });

  final String jobId;

  /// Cambia cuando cambia el trabajo (estado, hora de cambio): una lectura
  /// vieja no se muestra para un trabajo que ya se movió.
  final String version;
  final Widget Function(BuildContext context, JobStageDetail detail) builder;
  final WorkshopMetricsService? service;

  /// El margen de lo que se muestra mientras carga o si falla.
  final EdgeInsets fallbackPadding;

  @override
  State<JobStageDetailLoader> createState() => _JobStageDetailLoaderState();
}

class _JobStageDetailLoaderState extends State<JobStageDetailLoader> {
  late Future<JobStageDetail?> _read;

  @override
  void initState() {
    super.initState();
    _read = _start();
  }

  @override
  void didUpdateWidget(covariant JobStageDetailLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.jobId != widget.jobId ||
        oldWidget.version != widget.version) {
      _read = _start();
    }
  }

  Future<JobStageDetail?> _start() => JobStageDetailReads.read(
        widget.jobId,
        version: widget.version,
        service: widget.service,
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<JobStageDetail?>(
      future: _read,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        if (detail != null) return widget.builder(context, detail);
        if (snapshot.hasError ||
            snapshot.connectionState == ConnectionState.done) {
          final scheme = Theme.of(context).colorScheme;
          return Padding(
            padding: widget.fallbackPadding,
            child: Row(
              children: [
                Icon(Icons.sync_problem_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    snapshot.hasError
                        ? 'Hitos sin cargar · '
                            '${WorkshopMetricsService.describeError(snapshot.error!)}'
                        : 'Sin hitos',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return VbSkeletonGroup(
          child: Padding(
            padding: widget.fallbackPadding,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VbSkeleton.bar(width: 180, height: 14),
                SizedBox(height: 12),
                VbSkeleton.bar(width: 240, height: 12),
                SizedBox(height: 10),
                VbSkeleton.bar(width: 210, height: 12),
                SizedBox(height: 10),
                VbSkeleton.bar(width: 230, height: 12),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// El detalle
// ---------------------------------------------------------------------------

/// Una fila del detalle: un hito, o «ahora» con el tramo en curso.
class _TimelineRow {
  const _TimelineRow({
    required this.when,
    required this.title,
    required this.dot,
    required this.tag,
    this.durations = const [],
    this.notes = const [],
    this.muted = false,
  });

  final String when;
  final String title;
  final _Dot dot;
  final _Tag tag;
  final List<JobStageSegment> durations;
  final List<String> notes;
  final bool muted;
}

enum _Dot { measured, mark, inferred, now }

enum _Tag { measured, inferred, notStart, none }

String _channelLabel(String? channel) => switch (channel) {
      'whatsapp' => 'WhatsApp',
      'email' => 'correo',
      'whatsapp_button' => 'botón WhatsApp',
      'whatsapp_text' => 'WhatsApp escrito',
      'erp' => 'ERP',
      'in_person' => 'en persona',
      'phone' => 'teléfono',
      null => '',
      _ => channel,
    };

List<_TimelineRow> _rowsOf(JobStageDetail detail) {
  final segments = detail.segments;
  final used = <JobStageSegment>{};

  // Un tramo va en el hito que lo cierra; una pausa, en el hito que la abre;
  // el tramo en curso, en «ahora».
  List<JobStageSegment> segmentsFor(JobStageEvent event) {
    final found = <JobStageSegment>[];
    for (final segment in segments) {
      if (used.contains(segment) || segment.ongoing) continue;
      final pauseStartsHere = segment.kind == WorkshopTramoKind.paused &&
          event.kind == 'pausa' &&
          segment.startsAt.isAtSameMomentAs(event.at);
      final endsHere = segment.kind != WorkshopTramoKind.paused &&
          segment.endsAt.isAtSameMomentAs(event.at);
      if (pauseStartsHere || endsHere) {
        found.add(segment);
        used.add(segment);
      }
    }
    return found;
  }

  final rows = <_TimelineRow>[];
  for (final event in detail.events) {
    final channel = _channelLabel(event.channel);
    final when = channel.isEmpty
        ? formatShopMoment(event.at)
        : '${formatShopMoment(event.at)} · $channel';
    switch (event.kind) {
      case 'recibida':
        rows.add(_TimelineRow(
          when: when,
          title: 'Recibida',
          dot: _Dot.measured,
          tag: _Tag.measured,
        ));
      case 'comenzar':
        rows.add(_TimelineRow(
          when: when,
          title: '«Comenzar»',
          dot: _Dot.mark,
          tag: _Tag.notStart,
          muted: true,
          notes: [
            if (event.beforeDecision) 'antes del presupuesto',
            if (event.late) 'después de las 17:00',
          ],
          durations: segmentsFor(event),
        ));
      case 'presupuesto_enviado':
        rows.add(_TimelineRow(
          when: when,
          title: 'Presupuesto enviado',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
      case 'aprobado':
        rows.add(_TimelineRow(
          when: when,
          title: 'Aprobado',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
      case 'pausa':
        rows.add(_TimelineRow(
          when: when,
          title: 'En pausa',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
      case 'inicio':
        final inferred = event.source == WorkshopTimeSource.inferred;
        rows.add(_TimelineRow(
          when: when,
          title: 'Inicio',
          dot: inferred ? _Dot.inferred : _Dot.measured,
          tag: inferred ? _Tag.inferred : _Tag.measured,
          notes: [inferred ? 'apertura siguiente' : '«En curso»'],
          durations: segmentsFor(event),
        ));
      case 'lista':
        rows.add(_TimelineRow(
          when: when,
          title: 'Lista',
          dot: event.source == WorkshopTimeSource.inferred
              ? _Dot.inferred
              : _Dot.measured,
          tag: event.source == WorkshopTimeSource.inferred
              ? _Tag.inferred
              : _Tag.measured,
          notes: [if (event.inBatch) 'marcada en tanda'],
          durations: segmentsFor(event),
        ));
      case 'reabierta':
        rows.add(_TimelineRow(
          when: when,
          title: 'Reabierta',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
      case 'entregada':
        rows.add(_TimelineRow(
          when: when,
          title: 'Entregada',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
      case 'cerrada':
        rows.add(_TimelineRow(
          when: when,
          title: 'Cerrada',
          dot: _Dot.measured,
          tag: _Tag.measured,
          durations: segmentsFor(event),
        ));
    }
  }
  final current = detail.current;
  if (current != null) {
    final startedInferred = current.kind == WorkshopTramoKind.inProgress &&
        current.source == WorkshopTimeSource.inferred;
    rows.add(_TimelineRow(
      when: 'ahora',
      title: jobTramoNowLabel(current.kind),
      dot: _Dot.now,
      tag: _Tag.none,
      notes: [if (startedInferred) 'sin «En curso» marcado'],
      durations: [
        for (final segment in segments)
          if (segment.ongoing) segment,
      ],
    ));
  }
  return rows;
}

/// «20,1 h del taller», «cola 1,1 h», «56,3 h · sin presupuesto enviado:
/// taller y cliente juntos».
String _durationText(JobStageSegment segment) {
  final hours = formatOpenHours(segment.openHours);
  return switch (segment.kind) {
    WorkshopTramoKind.quoteResponse ||
    WorkshopTramoKind.toDiagnose ||
    WorkshopTramoKind.quoteToSend =>
      '$hours del taller',
    WorkshopTramoKind.decision ||
    WorkshopTramoKind.withCustomer ||
    WorkshopTramoKind.toPickUp =>
      '$hours del cliente',
    WorkshopTramoKind.unsplit =>
      '$hours · sin presupuesto enviado: taller y cliente juntos',
    WorkshopTramoKind.queue => 'cola $hours',
    WorkshopTramoKind.inProgress => 'en curso $hours',
    WorkshopTramoKind.inWorkshop => 'en el taller $hours · sin inicio marcado',
    WorkshopTramoKind.paused => 'pausa $hours',
  };
}

/// El detalle de «Etapa»: el tramo en curso, cada hito con su hora y su
/// fuente, y de quién fueron las horas.
class JobStageDetailView extends StatelessWidget {
  const JobStageDetailView({
    super.key,
    required this.detail,
    this.compact = false,
    this.showHeader = true,
  });

  final JobStageDetail detail;

  /// El teléfono: letras y puntos más chicos.
  final bool compact;

  /// Sin encabezado cuando la tarjeta ya dice el tramo (el teléfono).
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final rows = _rowsOf(detail);
    final pad = compact ? 0.0 : 20.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) _Header(detail: detail, compact: compact),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, showHeader ? 14 : 4, pad, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++)
                _TimelineRowView(
                  row: rows[i],
                  last: i == rows.length - 1,
                  compact: compact,
                ),
            ],
          ),
        ),
        _Footer(detail: detail, compact: compact),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.detail, required this.compact});

  final JobStageDetail detail;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final stage = JobStage.fromCode(detail.stageCode);
    final current = detail.current;
    final title = current == null
        ? (detail.events.any((event) => event.kind == 'entregada')
            ? 'Entregada'
            : 'Cerrada')
        : '${current.kind.label} · ${formatOpenHours(current.openHours)}';
    final days = detail.calendarDays;
    final daysText = days == null
        ? null
        : current == null
            ? '${formatDays(days)} de la recepción al cierre'
            : '${formatDays(days)} desde la recepción';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              JobStageIndicator(stage: stage, width: 70, showLabel: false),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  [
                    stage?.label ?? 'Sin etapa',
                    if ((detail.statusName ?? '').isNotEmpty)
                      detail.statusName!,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if ((detail.jobNumber ?? '').isNotEmpty) ...[
                const SizedBox(width: 12),
                Text(
                  detail.jobNumber!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (current != null &&
                      current.source == WorkshopTimeSource.inferred) ...[
                    const WorkshopInferredMark(size: 16),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: compact ? 20 : 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              if (daysText != null)
                Text(
                  daysText,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimelineRowView extends StatelessWidget {
  const _TimelineRowView({
    required this.row,
    required this.last,
    required this.compact,
  });

  final _TimelineRow row;
  final bool last;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dotSize = compact ? 10.0 : 12.0;
    final tagStyle = TextStyle(
      fontSize: compact ? 11.5 : 12,
      fontWeight: FontWeight.w700,
    );
    final tag = switch (row.tag) {
      _Tag.measured =>
        Text('Medido', style: tagStyle.copyWith(color: scheme.onSurface)),
      _Tag.inferred =>
        Text('Inferido', style: tagStyle.copyWith(color: roles.warning.accent)),
      _Tag.notStart => Text('No es el inicio',
          style: tagStyle.copyWith(color: scheme.onSurfaceVariant)),
      _Tag.none => const SizedBox.shrink(),
    };
    final details = <InlineSpan>[];
    void addPart(InlineSpan span) {
      if (details.isNotEmpty) details.add(const TextSpan(text: ' · '));
      details.add(span);
    }

    for (final note in row.notes) {
      addPart(TextSpan(text: note));
    }
    for (final segment in row.durations) {
      final owner = segment.owner;
      final colored = owner != WorkshopTimeOwner.shared &&
          segment.kind != WorkshopTramoKind.paused;
      addPart(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: colored
            ? WorkshopOwnerTag(
                owner: owner,
                label: _durationText(segment),
                fontSize: compact ? 12 : 12.5,
              )
            : Text(
                _durationText(segment),
                style: TextStyle(
                  fontSize: compact ? 12 : 12.5,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
      ));
      for (final day in segment.closedDays) {
        addPart(TextSpan(
          text: '${formatShopDayShort(day.day)} '
              '${day.name.toLowerCase().contains('feriado') ? day.name : 'feriado'}',
        ));
      }
    }

    final dotColumn = compact ? 14.0 : 18.0;
    final dotTop = compact ? 4.0 : 5.0;
    return Stack(
      children: [
        // La línea que une un hito con el siguiente, del alto de la fila.
        if (!last)
          Positioned(
            left: (dotColumn - 2) / 2,
            top: dotTop + dotSize + 4,
            bottom: 0,
            child: Container(width: 2, color: roles.hairline),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: dotColumn,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: dotTop),
                  _DotView(kind: row.dot, size: dotSize),
                ],
              ),
            ),
            SizedBox(width: compact ? 10 : 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 4 : (compact ? 9 : 12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.when,
                      style: TextStyle(
                        fontSize: compact ? 11.5 : 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      row.title,
                      style: TextStyle(
                        fontSize: compact ? 13.5 : 14.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: row.muted
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text.rich(
                          TextSpan(children: details),
                          style: TextStyle(
                            fontSize: compact ? 12 : 12.5,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: EdgeInsets.only(top: compact ? 14 : 18),
              child: tag,
            ),
          ],
        ),
      ],
    );
  }
}

class _DotView extends StatelessWidget {
  const _DotView({required this.kind, required this.size});

  final _Dot kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: switch (kind) {
        _Dot.measured => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: scheme.onSurface,
              shape: BoxShape.circle,
            ),
          ),
        _Dot.mark => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: scheme.surface,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outline, width: 2),
            ),
          ),
        _Dot.inferred => WorkshopInferredMark(size: size),
        _Dot.now => CustomPaint(
            size: Size.square(size),
            painter: _DashedRingPainter(roles.chart.workshop),
          ),
      },
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const dashes = 8;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(1), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRingPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _Footer extends StatelessWidget {
  const _Footer({required this.detail, required this.compact});

  final JobStageDetail detail;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final parts = <(String, double)>[];
    if (detail.splitsOwners) {
      if (detail.workshopHours > 0) parts.add(('Taller', detail.workshopHours));
      if (detail.customerHours > 0) {
        parts.add(('Cliente', detail.customerHours));
      }
      if (detail.sharedHours > 0) parts.add(('Juntos', detail.sharedHours));
    } else {
      // Sin presupuesto enviado, la espera no se parte: se suma cada tramo
      // del taller por su nombre.
      final byKind = <WorkshopTramoKind, double>{};
      for (final segment in detail.segments) {
        if (segment.kind == WorkshopTramoKind.unsplit) continue;
        byKind[segment.kind] = (byKind[segment.kind] ?? 0) + segment.openHours;
      }
      for (final entry in byKind.entries) {
        parts.add((entry.key.label, entry.value));
      }
    }
    if (parts.isEmpty) return const SizedBox(height: 12);
    final strong = TextStyle(
      fontWeight: FontWeight.w800,
      color: scheme.onSurface,
    );
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: EdgeInsets.fromLTRB(
          compact ? 0 : 20, 12, compact ? 0 : 20, compact ? 4 : 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: roles.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 18,
            runSpacing: 4,
            children: [
              for (final part in parts)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${part.$1} '),
                      TextSpan(text: formatOpenHours(part.$2), style: strong),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Horas de taller abierto',
            style: TextStyle(fontSize: 12, color: roles.faintForeground),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Al pasar el mouse
// ---------------------------------------------------------------------------

/// Muestra el detalle de «Etapa» al pasar el mouse por [child], al lado de la
/// celda (a la derecha si cabe; si no, a la izquierda; y hacia arriba si no
/// cabe abajo). El detalle se pide al entrar, mientras corre la espera.
class JobStageHoverCard extends StatefulWidget {
  const JobStageHoverCard({
    super.key,
    required this.jobId,
    required this.version,
    required this.child,
    this.service,
    this.showDelay = const Duration(milliseconds: 450),
  });

  final String jobId;
  final String version;
  final Widget child;
  final WorkshopMetricsService? service;
  final Duration showDelay;

  @override
  State<JobStageHoverCard> createState() => _JobStageHoverCardState();
}

class _JobStageHoverCardState extends State<JobStageHoverCard> {
  static const double _cardWidth = 430;
  OverlayEntry? _entry;
  Timer? _timer;

  void _enter() {
    if (_entry != null) return;
    // Se pide al entrar: cuando se cumple la espera, casi siempre ya llegó.
    unawaited(JobStageDetailReads.read(
      widget.jobId,
      version: widget.version,
      service: widget.service,
    ).catchError((Object _) => null));
    _timer?.cancel();
    _timer = Timer(widget.showDelay, () {
      if (!mounted || _entry != null) return;
      _insert();
    });
  }

  void _insert() {
    final overlay = Overlay.maybeOf(context);
    final box = context.findRenderObject() as RenderBox?;
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null || box == null || overlayBox == null || !box.hasSize) {
      return;
    }
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final target = topLeft & box.size;

    // Se ubica con el alto que mide la tarjeta, no con uno supuesto: con el
    // zoom de la ventana o más hitos, un alto fijo la dejaba cortada abajo.
    _entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: CustomSingleChildLayout(
            delegate: _HoverCardLayout(target: target),
            child: _HoverSurface(
              width: _cardWidth,
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: JobStageDetailLoader(
                  jobId: widget.jobId,
                  version: widget.version,
                  service: widget.service,
                  fallbackPadding: const EdgeInsets.all(20),
                  builder: (context, detail) =>
                      JobStageDetailView(detail: detail),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  void _hide() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }

  @override
  void didUpdateWidget(covariant JobStageHoverCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) _entry?.markNeedsBuild();
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _hide(),
      child: widget.child,
    );
  }
}

/// Al lado de la celda (a la derecha si cabe, si no a la izquierda), con su
/// borde de arriba a la altura de la celda y subiendo lo justo para quedar
/// entera dentro de la ventana.
class _HoverCardLayout extends SingleChildLayoutDelegate {
  _HoverCardLayout({required this.target});

  final Rect target;
  static const double _gap = 14;
  static const double _margin = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.loose(Size(
      math.max(0, constraints.maxWidth - 2 * _margin),
      math.max(0, constraints.maxHeight - 2 * _margin),
    ));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = target.right + _gap;
    final x = right + childSize.width <= size.width - _margin
        ? right
        : math.max(_margin, target.left - _gap - childSize.width);
    final lowest = math.max(_margin, size.height - _margin - childSize.height);
    final y = (target.top - 10).clamp(_margin, lowest).toDouble();
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_HoverCardLayout oldDelegate) =>
      oldDelegate.target != target;
}

class _HoverSurface extends StatelessWidget {
  const _HoverSurface({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: roles.hairline),
          boxShadow: [
            BoxShadow(
              color: roles.shadow,
              blurRadius: 40,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// «Tiempos del trabajo» en el detalle de un trabajo: el mismo detalle de
/// «Etapa», pedido sólo para el trabajo que se abre (R-04).
class JobStageDetailPanel extends StatelessWidget {
  const JobStageDetailPanel({
    super.key,
    required this.jobId,
    required this.version,
    this.service,
  });

  final String jobId;
  final String version;
  final WorkshopMetricsService? service;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: roles.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: JobStageDetailLoader(
        jobId: jobId,
        version: version,
        service: service,
        fallbackPadding: const EdgeInsets.all(20),
        builder: (context, detail) => JobStageDetailView(detail: detail),
      ),
    );
  }
}
