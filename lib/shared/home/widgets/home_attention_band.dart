import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/shop_time.dart';
import '../../themes/vinabike_theme_roles.dart';
import '../home_queues.dart';
import '../home_range.dart';
import 'home_ui.dart';

/// Las cuatro filas de lo que hay que atender hoy.
enum HomeQueueKind { pickup, stalled, approval, parts }

/// «Para atender hoy»: por retirar (con lo que falta cobrar), detenidos, por
/// aprobar y esperando repuesto. Cada una abre su lista debajo y cada trabajo
/// se abre con `push` (dueño, 2026-12-18).
///
/// La franja va del color del menú del tema (del lienzo del cromo a su capa
/// elevada); en el teléfono, por retirar con su monto en la primera línea y las
/// otras tres juntas en una sola línea debajo.
class HomeAttentionBand extends StatefulWidget {
  const HomeAttentionBand({
    super.key,
    required this.queues,
    required this.compact,
    required this.onOpenJob,
    this.failed = false,
    this.onRetry,
  });

  final HomeQueues? queues;
  final bool compact;
  final ValueChanged<String> onOpenJob;
  final bool failed;
  final VoidCallback? onRetry;

  @override
  State<HomeAttentionBand> createState() => _HomeAttentionBandState();
}

class _HomeAttentionBandState extends State<HomeAttentionBand> {
  HomeQueueKind? _open;

  void _toggle(HomeQueueKind kind) {
    setState(() => _open = _open == kind ? null : kind);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) =>
            _build(context, width: constraints.maxWidth),
      );

  Widget _build(BuildContext context, {required double width}) {
    final queues = widget.queues;
    final specs = queues == null ? null : _QueueSpec.all(queues);
    final open = _open;
    // Van en una fila sólo si los cuatro caben enteros, con sus cifras de hoy.
    // En el teléfono no, y en el escritorio con un panel abierto al lado
    // depende de cuánto diga el monto.
    final row = widget.compact ? null : _BandRow.fitting(context, specs, width);
    final compact = row == null;
    final band = compact
        ? _CompactBand(
            specs: specs,
            open: open,
            failed: widget.failed,
            onRetry: widget.onRetry,
            onToggle: _toggle,
          )
        : _WideBand(
            specs: specs,
            row: row,
            open: open,
            failed: widget.failed,
            onRetry: widget.onRetry,
            onToggle: _toggle,
          );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_open != null) setState(() => _open = null);
        },
      },
      child: Semantics(
        container: true,
        label: 'Para atender hoy',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            band,
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: open == null || specs == null
                  ? const SizedBox(width: double.infinity)
                  : _QueueList(
                      key: ValueKey(open),
                      spec: specs.firstWhere((s) => s.kind == open),
                      compact: compact,
                      onOpenJob: widget.onOpenJob,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lo que cada fila dice de sí y de sus trabajos.
class _QueueSpec {
  const _QueueSpec({
    required this.kind,
    required this.label,
    required this.icon,
    required this.scope,
    required this.column,
    required this.empty,
    required this.jobs,
    this.amount,
  });

  final HomeQueueKind kind;
  final String label;
  final IconData icon;
  final String scope;
  final String column;
  final String empty;
  final List<HomeQueueJob> jobs;

  /// Por retirar: lo que falta cobrar.
  final double? amount;

  int get count => jobs.length;

  static List<_QueueSpec> all(HomeQueues queues) => [
        _QueueSpec(
          kind: HomeQueueKind.pickup,
          label: 'Por retirar',
          icon: Icons.shopping_bag_outlined,
          scope: 'Bicicletas terminadas',
          column: 'Por cobrar',
          empty: 'Sin bicicletas por retirar',
          jobs: queues.pickup,
          amount: queues.toCollect,
        ),
        _QueueSpec(
          kind: HomeQueueKind.stalled,
          label: 'Detenidos',
          icon: Icons.pause_circle_outline_rounded,
          scope:
              'Más de ${queues.stalledAfterDays} días en la misma etapa · Sin terminar',
          column: 'En la etapa',
          empty: 'Sin trabajos detenidos',
          jobs: queues.stalled,
        ),
        _QueueSpec(
          kind: HomeQueueKind.approval,
          label: 'Por aprobar',
          icon: Icons.sms_outlined,
          scope: 'Presupuestos enviados · Sin respuesta del cliente',
          column: 'Monto',
          empty: 'Sin presupuestos por aprobar',
          jobs: queues.approval,
        ),
        _QueueSpec(
          kind: HomeQueueKind.parts,
          label: 'Esperando repuesto',
          icon: Icons.inventory_2_outlined,
          scope: 'Desde que el trabajo lo necesita',
          column: 'Esperando',
          empty: 'Sin trabajos esperando repuesto',
          jobs: queues.parts,
        ),
      ];

  /// Lo que dice la segunda línea de un trabajo.
  String detailOf(HomeQueueJob job) {
    switch (kind) {
      case HomeQueueKind.pickup:
        if (job.days <= 0) return 'Terminada hoy';
        return 'Terminada el ${_day(job.since)} · ${_days(job.days)}';
      case HomeQueueKind.stalled:
        return _sentence(job.stage) ?? 'Sin etapa';
      case HomeQueueKind.approval:
        if (job.days <= 0) return 'Desde hoy';
        return 'Desde el ${_day(job.since)} · ${_days(job.days)}';
      case HomeQueueKind.parts:
        if (job.parts.isEmpty) return 'Repuesto';
        final first = job.parts.first.name;
        return job.parts.length == 1
            ? first
            : '$first · +${job.parts.length - 1}';
    }
  }

  /// En qué va el repuesto (sólo esperando repuesto).
  String? noteOf(HomeQueueJob job) {
    if (kind != HomeQueueKind.parts || job.parts.isEmpty) return null;
    final part = job.parts.first;
    final from = part.supplier == null ? '' : ' a ${part.supplier}';
    switch (part.step) {
      case HomePartStep.missing:
        return part.heard ? 'Pedido por confirmar' : 'Sin pedir';
      case HomePartStep.ordered:
        final asked = part.askedAt == null
            ? 'Pedida$from'
            : 'Pedida$from el ${_day(part.askedAt)}';
        final late = (part.lateDays ?? 0) > 0
            ? ' · ${_days(part.lateDays!)} de atraso'
            : '';
        final arrives = part.on == null
            ? ' · Sin fecha de llegada'
            : ' · Llega el ${_day(part.on)}';
        return '$asked$arrives$late';
      case HomePartStep.coming:
        return part.on == null
            ? 'En camino'
            : 'En camino · Llega el ${_day(part.on)}';
      case HomePartStep.arrived:
        return 'Llegó · Sin ingresar';
    }
  }

  String valueOf(HomeQueueJob job) {
    switch (kind) {
      case HomeQueueKind.pickup:
      case HomeQueueKind.approval:
        return homeMoney(job.amount ?? 0);
      case HomeQueueKind.stalled:
      case HomeQueueKind.parts:
        return _days(job.days);
    }
  }

  static String _days(int days) => days == 1 ? '1 día' : '$days días';

  static String _day(DateTime? day) {
    if (day == null) return '—';
    final local = DateTime(day.year, day.month, day.day);
    final now = shopNow();
    return local.year == now.year
        ? homeDayShort(local)
        : '${homeDayShort(local)} ${local.year}';
  }

  /// «En Pausa» → «En pausa».
  static String? _sentence(String? text) {
    if (text == null || text.isEmpty) return null;
    return text[0].toUpperCase() + text.substring(1).toLowerCase();
  }
}

BoxDecoration _bandDecoration(VinabikeThemeRoles roles,
    {required bool joined}) {
  final radius = joined
      ? const BorderRadius.vertical(top: Radius.circular(16))
      : BorderRadius.circular(16);
  return BoxDecoration(
    borderRadius: radius,
    gradient: LinearGradient(
      begin: const Alignment(-1, -0.4),
      end: const Alignment(1, 0.4),
      colors: [roles.shell.canvas, roles.shell.raised],
    ),
    border: roles.brightness == Brightness.dark
        ? Border.all(color: roles.shell.glyph.withValues(alpha: 0.21))
        : null,
  );
}

class _WideBand extends StatelessWidget {
  const _WideBand({
    required this.specs,
    required this.row,
    required this.open,
    required this.failed,
    required this.onRetry,
    required this.onToggle,
  });

  final List<_QueueSpec>? specs;
  final _BandRow row;
  final HomeQueueKind? open;
  final bool failed;
  final VoidCallback? onRetry;
  final ValueChanged<HomeQueueKind> onToggle;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final specs = this.specs;
    return DecoratedBox(
      decoration: _bandDecoration(roles, joined: open != null),
      child: SizedBox(
        height: row.scale.height,
        child: specs == null
            ? _BandPlaceholder(failed: failed, onRetry: onRetry)
            : Row(
                children: [
                  for (var i = 0; i < specs.length; i++)
                    Expanded(
                      flex: row.flex[i],
                      child: _WideSegment(
                        spec: specs[i],
                        first: i == 0,
                        last: i == specs.length - 1,
                        expanded: open == specs[i].kind,
                        scale: row.scale,
                        onTap: () => onToggle(specs[i].kind),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Las cuatro en una fila: con qué medidas y cuánto le toca a cada una.
class _BandRow {
  const _BandRow({required this.scale, required this.flex});

  final _BandScale scale;
  final List<int> flex;

  /// La primera escala en que todo se lee entero en [width], o null si en
  /// ninguna. Se mide lo que dice cada tramo: con un ancho fijo de corte, un
  /// monto de seis cifras dejaba «Esperando repue…» (2026-12-29).
  static _BandRow? fitting(
    BuildContext context,
    List<_QueueSpec>? specs,
    double width,
  ) {
    for (final scale in _BandScale.all) {
      if (width < scale.from) continue;
      if (specs == null) return _BandRow(scale: scale, flex: scale.flex);
      final needs = [
        for (final spec in specs) scale.widthOf(context, spec),
      ];
      final total = scale.flex.reduce((a, b) => a + b);
      var asDrawn = true;
      for (var i = 0; i < needs.length; i++) {
        if (needs[i] > width * scale.flex[i] / total) asDrawn = false;
      }
      if (asDrawn) return _BandRow(scale: scale, flex: scale.flex);
      final spare = width - needs.reduce((a, b) => a + b);
      if (spare >= 0) {
        // Cabe, pero no con el reparto del lienzo: a cada una lo suyo, y lo
        // que sobra en partes iguales.
        return _BandRow(
          scale: scale,
          flex: [
            for (final need in needs)
              ((need + spare / needs.length) * 100).round(),
          ],
        );
      }
    }
    return null;
  }
}

/// Las medidas de la franja según su ancho: la letra baja y los íconos se van
/// antes de que un nombre se corte.
class _BandScale {
  const _BandScale({
    required this.from,
    required this.height,
    required this.pad,
    required this.name,
    required this.count,
    required this.icon,
    required this.due,
    required this.dueNote,
    required this.flex,
  });

  /// Desde qué ancho de franja se prueba.
  final double from;
  final double height;
  final double pad;
  final double name;
  final double count;

  /// Cero: sin íconos.
  final double icon;
  final double due;
  final double dueNote;
  final List<int> flex;

  static const all = [
    // La escala del lienzo de Claude: una franja de 64, no un letrero.
    _BandScale(
      from: 1160,
      height: 64,
      pad: 22,
      name: 14.5,
      count: 20,
      icon: 20,
      due: 18,
      dueNote: 12,
      flex: [134, 90, 94, 112],
    ),
    _BandScale(
      from: 990,
      height: 62,
      pad: 18,
      name: 14,
      count: 19,
      icon: 19,
      due: 17,
      dueNote: 12,
      flex: [139, 92, 96, 111],
    ),
    _BandScale(
      from: 830,
      height: 60,
      pad: 14,
      name: 13.5,
      count: 18,
      icon: 18,
      due: 16,
      dueNote: 11.5,
      flex: [139, 91, 97, 127],
    ),
    _BandScale(
      from: 600,
      height: 58,
      pad: 12,
      name: 13.5,
      count: 18,
      icon: 0,
      due: 15.5,
      dueNote: 11.5,
      flex: [139, 91, 97, 127],
    ),
  ];

  double get iconGap => icon > 21 ? 12 : 8;
  double get arrow => pad > 20 ? 20 : 17;
  double get arrowGap => pad > 20 ? 10 : 6;

  TextStyle? nameStyle(ThemeData theme, Color ink) =>
      theme.textTheme.titleSmall?.copyWith(
        color: ink,
        fontSize: name,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.35,
      );

  TextStyle? countStyle(ThemeData theme, Color ink) =>
      theme.textTheme.titleLarge?.copyWith(
        color: ink,
        fontSize: count,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.8,
        height: 1,
        fontFeatures: homeTabular,
      );

  TextStyle? dueStyle(ThemeData theme, Color ink) =>
      theme.textTheme.titleMedium?.copyWith(
        color: ink,
        fontSize: due,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        height: 1.1,
        fontFeatures: homeTabular,
      );

  TextStyle? dueNoteStyle(ThemeData theme, Color ink) =>
      theme.textTheme.bodySmall?.copyWith(
        color: ink.withValues(alpha: 0.8),
        fontSize: dueNote,
      );

  /// Lo que ocupa un tramo con todo lo que dice, sin cortar ni achicar nada.
  double widthOf(BuildContext context, _QueueSpec spec) {
    final theme = Theme.of(context);
    final ink = VinabikeThemeRoles.of(context).shell.foreground;
    double text(String value, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: (theme.textTheme.bodyMedium ?? const TextStyle()).merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    var width = pad * 2 + arrowGap + arrow;
    if (icon > 0) width += icon + iconGap;
    width += text(spec.label, nameStyle(theme, ink));
    width += text('${spec.count}', countStyle(theme, ink));
    if (spec.kind != HomeQueueKind.pickup) return width + 8;
    final money = text(homeMoney(spec.amount ?? 0), dueStyle(theme, ink));
    final note = text('por cobrar', dueNoteStyle(theme, ink));
    // El monto no se pega al número: son dos cifras seguidas.
    return width + 9 + 18 + (money > note ? money : note);
  }
}

class _WideSegment extends StatelessWidget {
  const _WideSegment({
    required this.spec,
    required this.first,
    required this.last,
    required this.expanded,
    required this.scale,
    required this.onTap,
  });

  final _QueueSpec spec;
  final bool first;
  final bool last;
  final bool expanded;
  final _BandScale scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final ink = roles.shell.foreground;
    final pickup = spec.kind == HomeQueueKind.pickup;
    final nameStyle = scale.nameStyle(theme, ink);
    final countStyle = scale.countStyle(theme, ink);
    final radius = BorderRadius.horizontal(
      left: first ? const Radius.circular(16) : Radius.zero,
      right: last && !expanded ? const Radius.circular(16) : Radius.zero,
    );
    final label = StringBuffer('${spec.label}, ${spec.count}');
    if (pickup) label.write(', ${homeMoney(spec.amount ?? 0)} por cobrar');

    return Semantics(
      button: true,
      expanded: expanded,
      label: label.toString(),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          hoverColor: Colors.white.withValues(alpha: 0.05),
          splashColor: Colors.white.withValues(alpha: 0.08),
          highlightColor: Colors.white.withValues(alpha: 0.06),
          focusColor: Colors.white.withValues(alpha: 0.12),
          child: Stack(
            children: [
              if (expanded)
                Positioned.fill(
                  child:
                      ColoredBox(color: Colors.white.withValues(alpha: 0.08)),
                ),
              if (!first)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: FractionallySizedBox(
                    heightFactor: 0.54,
                    child: Container(
                      width: 1,
                      color: Colors.white.withValues(alpha: 0.21),
                    ),
                  ),
                ),
              if (expanded)
                Positioned(
                  left: scale.pad,
                  right: scale.pad,
                  bottom: 0,
                  height: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: roles.shell.glyph,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(2)),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: scale.pad),
                child: Row(
                  children: [
                    if (scale.icon > 0) ...[
                      Icon(spec.icon,
                          size: scale.icon, color: roles.shell.glyph),
                      SizedBox(width: scale.iconGap),
                    ],
                    if (pickup) ...[
                      // Corto y sin flexibilidad: el espacio que sobra es del
                      // monto, que va contra el borde como en el lienzo.
                      Text(spec.label, maxLines: 1, style: nameStyle),
                      const SizedBox(width: 9),
                      Text('${spec.count}', style: countStyle),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _Due(amount: spec.amount ?? 0, scale: scale),
                          ),
                        ),
                      ),
                    ] else ...[
                      Expanded(
                        child: Text(
                          spec.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: nameStyle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${spec.count}', style: countStyle),
                    ],
                    SizedBox(width: scale.arrowGap),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: scale.arrow,
                        color: ink.withValues(alpha: 0.74),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Due extends StatelessWidget {
  const _Due({required this.amount, required this.scale});

  final double amount;
  final _BandScale scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = VinabikeThemeRoles.of(context).shell.foreground;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(homeMoney(amount), style: scale.dueStyle(theme, ink)),
        const SizedBox(height: 3),
        Text('por cobrar', style: scale.dueNoteStyle(theme, ink)),
      ],
    );
  }
}

class _CompactBand extends StatelessWidget {
  const _CompactBand({
    required this.specs,
    required this.open,
    required this.failed,
    required this.onRetry,
    required this.onToggle,
  });

  final List<_QueueSpec>? specs;
  final HomeQueueKind? open;
  final bool failed;
  final VoidCallback? onRetry;
  final ValueChanged<HomeQueueKind> onToggle;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final specs = this.specs;
    return DecoratedBox(
      decoration: _bandDecoration(roles, joined: open != null),
      child: specs == null
          ? SizedBox(
              height: 96,
              child: _BandPlaceholder(failed: failed, onRetry: onRetry),
            )
          : LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final pad = (width * 0.0335).clamp(11.0, 19.0);
              return Column(
                children: [
                  _CompactPickup(
                    spec: specs.first,
                    pad: pad,
                    expanded: open == HomeQueueKind.pickup,
                    onTap: () => onToggle(HomeQueueKind.pickup),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: Container(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        for (var i = 1; i < specs.length; i++)
                          Expanded(
                            flex: specs[i].label.length + 6,
                            child: _CompactSegment(
                              spec: specs[i],
                              divider: i > 1,
                              width: width,
                              expanded: open == specs[i].kind,
                              onTap: () => onToggle(specs[i].kind),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }),
    );
  }
}

class _CompactPickup extends StatelessWidget {
  const _CompactPickup({
    required this.spec,
    required this.pad,
    required this.expanded,
    required this.onTap,
  });

  final _QueueSpec spec;
  final double pad;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final ink = roles.shell.foreground;
    return Semantics(
      button: true,
      expanded: expanded,
      label:
          '${spec.label}, ${spec.count}, ${homeMoney(spec.amount ?? 0)} por cobrar',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          splashColor: Colors.white.withValues(alpha: 0.08),
          highlightColor: Colors.white.withValues(alpha: 0.06),
          child: Container(
            height: 50,
            color: expanded ? Colors.white.withValues(alpha: 0.08) : null,
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                Icon(spec.icon, size: 20, color: roles.shell.glyph),
                const SizedBox(width: 8),
                Text(
                  spec.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${spec.count}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    fontFeatures: homeTabular,
                  ),
                ),
                // El monto se achica antes de empujar la flecha fuera.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            homeMoney(spec.amount ?? 0),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.5,
                              fontFeatures: homeTabular,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'por cobrar',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: ink.withValues(alpha: 0.8),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: ink.withValues(alpha: 0.74),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactSegment extends StatelessWidget {
  const _CompactSegment({
    required this.spec,
    required this.divider,
    required this.width,
    required this.expanded,
    required this.onTap,
  });

  final _QueueSpec spec;
  final bool divider;
  final double width;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final ink = roles.shell.foreground;
    final nameSize = (width * 0.0332).clamp(11.25, 15.0);
    final countSize = (width * 0.0435).clamp(15.0, 18.0);
    return Semantics(
      button: true,
      expanded: expanded,
      label: '${spec.label}, ${spec.count}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.white.withValues(alpha: 0.08),
          highlightColor: Colors.white.withValues(alpha: 0.06),
          child: Stack(
            children: [
              if (expanded)
                Positioned.fill(
                  child:
                      ColoredBox(color: Colors.white.withValues(alpha: 0.08)),
                ),
              if (divider)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: FractionallySizedBox(
                    heightFactor: 0.54,
                    child: Container(
                      width: 1,
                      color: Colors.white.withValues(alpha: 0.21),
                    ),
                  ),
                ),
              if (expanded)
                Positioned(
                  left: 9,
                  right: 9,
                  bottom: 0,
                  height: 3,
                  child: ColoredBox(color: roles.shell.glyph),
                ),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          spec.label,
                          maxLines: 1,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: ink,
                            fontSize: nameSize,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                          ),
                        ),
                        SizedBox(width: width < 380 ? 4 : 7),
                        Text(
                          '${spec.count}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: ink,
                            fontSize: countSize,
                            fontWeight: FontWeight.w600,
                            fontFeatures: homeTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BandPlaceholder extends StatelessWidget {
  const _BandPlaceholder({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final theme = Theme.of(context);
    if (!failed) {
      return Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: roles.shell.glyph,
          ),
        ),
      );
    }
    return Center(
      child: TextButton.icon(
        onPressed: onRetry,
        style: TextButton.styleFrom(
          foregroundColor: roles.shell.foreground,
          minimumSize: const Size(48, 48),
        ),
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: Text(
          'No cargó · Reintentar',
          style: theme.textTheme.labelLarge?.copyWith(
            color: roles.shell.foreground,
          ),
        ),
      ),
    );
  }
}

class _QueueList extends StatelessWidget {
  const _QueueList({
    super.key,
    required this.spec,
    required this.compact,
    required this.onOpenJob,
  });

  final _QueueSpec spec;
  final bool compact;
  final ValueChanged<String> onOpenJob;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final pad = compact ? 14.0 : 24.0;
    final measure = compact ? 92.0 : 134.0;
    final sub = roles.faintForeground;
    return Semantics(
      container: true,
      label: spec.label,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(16)),
          border: Border(
            left: BorderSide(color: scheme.outlineVariant),
            right: BorderSide(color: scheme.outlineVariant),
            bottom: BorderSide(color: scheme.outlineVariant),
          ),
        ),
        padding: EdgeInsets.symmetric(horizontal: pad),
        child: spec.jobs.isEmpty
            ? SizedBox(
                height: 72,
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline_rounded,
                        size: 20, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      spec.empty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            spec.scope,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: compact ? 12.5 : 13,
                              fontWeight: FontWeight.w500,
                              color: sub,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: measure,
                          child: Text(
                            spec.column,
                            textAlign: TextAlign.right,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: compact ? 12.5 : 13,
                              fontWeight: FontWeight.w500,
                              color: sub,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final job in spec.jobs)
                    _QueueRow(
                      spec: spec,
                      job: job,
                      compact: compact,
                      measure: measure,
                      onTap: () => onOpenJob(job.jobId),
                    ),
                ],
              ),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.spec,
    required this.job,
    required this.compact,
    required this.measure,
    required this.onTap,
  });

  final _QueueSpec spec;
  final HomeQueueJob job;
  final bool compact;
  final double measure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final detail = spec.detailOf(job);
    final note = spec.noteOf(job);
    final value = spec.valueOf(job);
    final bike = job.bike ?? 'Sin bicicleta';
    final reference = Text(
      job.number,
      style: theme.textTheme.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        fontFeatures: homeTabular,
      ),
    );
    final data = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          bike,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: compact ? 14 : 15,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: compact ? 13 : 14,
            color: roles.faintForeground,
            height: 1.35,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(
            note,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return Semantics(
      button: true,
      label:
          [job.number, bike, detail, if (note != null) note, value].join(', '),
      hint: 'Abrir trabajo',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: compact
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            reference,
                            const SizedBox(height: 4),
                            data,
                          ],
                        )
                      : Row(
                          children: [
                            SizedBox(width: 128, child: reference),
                            const SizedBox(width: 18),
                            Expanded(child: data),
                          ],
                        ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: measure,
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: compact ? 15 : 17,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                      fontFeatures: homeTabular,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
