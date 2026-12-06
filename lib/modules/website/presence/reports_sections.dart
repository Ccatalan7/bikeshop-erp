import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_notice.dart';
import 'presence_controller.dart';
import 'presence_models.dart';
import 'presence_sections.dart';

// The blocks «Reportes» added to «Presencia en internet» (2026-12-05): the
// review every two days, one strip of figures, where visits come from and
// where they land, the way to a purchase in people, and what only the
// consoles say (Search Console's reports and Merchant Center).

final _int = NumberFormat.decimalPattern('es_CL');
final _dayShort = DateFormat('d MMM', 'es');
final _weekdayDay = DateFormat("EEE d 'de' MMM", 'es');

const _tabular = [FontFeature.tabularFigures()];

String _range(({DateTime from, DateTime to}) range) =>
    'del ${_dayShort.format(range.from)} al ${_dayShort.format(range.to)}';

/// A section of the page: a small label and a hairline, with what the
/// section is for at the end (or a control, such as the scope).
class ReportsSectionLabel extends StatelessWidget {
  const ReportsSectionLabel({
    super.key,
    required this.title,
    this.aside,
    this.trailing,
  });

  final String title;
  final String? aside;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // What the section is for goes only where there is room for it.
          final showAside =
              trailing == null && aside != null && constraints.maxWidth >= 720;
          return Row(
            children: [
              // Each text gets a cap of the width, so a large text size
              // trims it instead of pushing the row past the page.
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxWidth: constraints.maxWidth * 0.5),
                child: Semantics(
                  header: true,
                  child: Text(
                    title.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Divider(height: 1, color: scheme.outlineVariant)),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                trailing!,
              ] else if (showAside) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints:
                      BoxConstraints(maxWidth: constraints.maxWidth * 0.35),
                  child: Text(
                    aside!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// «Lo que vi»: the analysis the review every two days left, with what it
/// saw and what it would do. The page never writes it: the scheduled review
/// does (`web_presence_notes`, kind `analisis`).
class ReportsAnalysisBand extends StatefulWidget {
  const ReportsAnalysisBand({super.key, required this.note});

  final PresenceNote? note;

  @override
  State<ReportsAnalysisBand> createState() => _ReportsAnalysisBandState();
}

class _ReportsAnalysisBandState extends State<ReportsAnalysisBand> {
  /// A long review shows its first lines (four, two on a phone so the
  /// figures still show on the first screen); the rest opens in place.
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = widget.note;
    final label = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );
    final decoration = BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.outlineVariant),
    );
    if (note == null) {
      return DecoratedBox(
        decoration: decoration,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_outlined,
                  size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Cada dos días, a las 08:30, Claude revisa Google, Analytics y '
                  'Merchant y deja aquí lo que vio y lo que haría.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final parts = AnalysisParts.of(note.body);
    return DecoratedBox(
      decoration: decoration,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 820;
            final shown = constraints.maxWidth < 560 ? 2 : 4;
            final more = parts.seen.length - shown;
            final seen = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _List(
                  title: 'Lo que veo',
                  items: _all || more <= 0
                      ? parts.seen
                      : parts.seen.take(shown).toList(),
                  numbered: false,
                ),
                if (more > 0)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => setState(() => _all = !_all),
                    child: Text(_all ? 'Ver menos' : 'Ver $more más'),
                  ),
              ],
            );
            final todo = _List(
              title: 'Lo que haría',
              items: parts.todo,
              numbered: true,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.auto_awesome_outlined,
                        size: 16, color: scheme.onSurfaceVariant),
                    Text(
                      'LO QUE VI · ${_weekdayDay.format(note.day).toUpperCase()}',
                      style: label,
                    ),
                    Text(
                      'revisión de Claude cada dos días',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  note.title,
                  style: (wide
                          ? theme.textTheme.headlineSmall
                          : theme.textTheme.titleLarge)
                      ?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
                ),
                if (parts.seen.isNotEmpty || parts.todo.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  if (wide && parts.todo.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: seen),
                        const SizedBox(width: 28),
                        Expanded(flex: 4, child: todo),
                      ],
                    )
                  else ...[
                    if (parts.seen.isNotEmpty) seen,
                    if (parts.todo.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      todo,
                    ],
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.title,
    required this.items,
    required this.numbered,
  });

  final String title;
  final List<String> items;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.45);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 20,
                  child: Text(numbered ? '${i + 1}.' : '•',
                      style: body?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700)),
                ),
                Expanded(child: SelectableText(items[i], style: body)),
              ],
            ),
          ),
      ],
    );
  }
}

/// One figure of the strip.
class _Figure {
  const _Figure({
    required this.label,
    required this.value,
    required this.caption,
    this.delta,
    this.onTap,
  });

  final String label;
  final String value;
  final String caption;
  final Widget? delta;
  final VoidCallback? onTap;
}

/// The five figures of the period in one surface: clicks and appearances in
/// Google, visits, the people who reached the payment and the paid orders.
class ReportsFiguresStrip extends StatelessWidget {
  const ReportsFiguresStrip({super.key, required this.controller});

  final PresenceController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = controller;
    final now = c.current;
    final before = c.previous;
    final steps = c.funnelSteps;
    int users(String event) =>
        steps.where((s) => s.event == event).firstOrNull?.users ?? 0;
    final ordersRange = c.funnelRange ?? c.currentRange;
    final orders = c.paidOrdersIn(ordersRange);
    final lastPaid = c.lastPaidOrder;
    final figures = [
      _Figure(
        label: 'Clics desde Google',
        value: _int.format(now.clicks),
        delta: PresenceDelta.count(now.clicks, before.clicks),
        caption: '${_int.format(before.clicks)} antes',
        onTap: () => c.setMetric(PresenceMetric.clicks),
      ),
      _Figure(
        label: 'Apariciones en Google',
        value: _int.format(now.impressions),
        delta: PresenceDelta.count(now.impressions, before.impressions),
        caption: '${_int.format(before.impressions)} antes',
        onTap: () => c.setMetric(PresenceMetric.impressions),
      ),
      _Figure(
        label: 'Visitas al sitio',
        value: c.hasTraffic ? _int.format(c.visits) : '—',
        delta: c.hasTraffic
            ? PresenceDelta.count(c.visits, c.previousVisits)
            : null,
        caption: c.hasTraffic
            ? '${_int.format(c.previousVisits)} antes'
            : 'Analytics sin datos aún',
        onTap: c.hasTraffic ? () => c.setMetric(PresenceMetric.visits) : null,
      ),
      _Figure(
        label: 'Llegaron a pagar',
        value: steps.isEmpty ? '—' : _int.format(users('add_payment_info')),
        caption: steps.isEmpty
            ? 'llega con la próxima recolección'
            : 'de ${_int.format(users('session_start'))} personas que entraron',
      ),
      _Figure(
        label: 'Compras en la web',
        value: c.readingsLoaded ? _int.format(orders) : '—',
        caption: lastPaid == null
            ? 'aún no hay compras pagadas'
            : 'la última pagada fue el ${_dayShort.format(lastPaid)}',
      ),
    ];

    Widget cell(_Figure f) {
      final content = Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              f.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              f.value,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                fontFeatures: _tabular,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                if (f.delta != null) ...[f.delta!, const SizedBox(width: 6)],
                Expanded(
                  child: Text(
                    f.caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
      if (f.onTap == null) return content;
      return InkWell(onTap: f.onTap, child: content);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final divider = VerticalDivider(
            width: 1, thickness: 1, color: scheme.outlineVariant);
        final Widget body;
        if (wide) {
          body = IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < figures.length; i++) ...[
                  if (i > 0) divider,
                  Expanded(child: cell(figures[i])),
                ],
              ],
            ),
          );
        } else {
          final rows = <Widget>[];
          for (var i = 0; i < figures.length; i += 2) {
            final pair = figures.skip(i).take(2).toList();
            if (rows.isNotEmpty) {
              rows.add(Divider(height: 1, color: scheme.outlineVariant));
            }
            rows.add(IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cell(pair[0])),
                  if (pair.length > 1) ...[
                    divider,
                    Expanded(child: cell(pair[1])),
                  ],
                ],
              ),
            ));
          }
          body = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
        }
        return Material(
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: body,
        );
      },
    );
  }
}

/// A thin bar of a row: its share of the largest one.
class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: Stack(
          children: [
            Positioned.fill(
                child: ColoredBox(color: scheme.surfaceContainerHighest)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction.clamp(0.012, 1.0),
              heightFactor: 1,
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// The states every Analytics block shares before it has rows.
Widget? analyticsPlaceholder(
  BuildContext context,
  PresenceController c, {
  required String title,
  required VoidCallback onConnect,
}) {
  final theme = Theme.of(context);
  if (c.settings.ga4PropertyId == null) {
    return PresenceBlock(
      title: title,
      subtitle: 'Google Analytics',
      child: VbNotice(
        tone: VbNoticeTone.info,
        title: 'Analytics no está conectado',
        body: 'Indica el número de la propiedad de Google Analytics 4 para ver '
            'de dónde llegan las visitas y hasta dónde llegan.',
        action: FilledButton.tonal(
            onPressed: onConnect, child: const Text('Conectar')),
      ),
    );
  }
  if (c.trafficError != null && !c.hasTraffic) {
    return PresenceBlock(
      title: title,
      subtitle: 'Google Analytics',
      child: VbNotice(
        tone: VbNoticeTone.warning,
        title: 'No se pudieron leer las visitas',
        body: c.trafficError,
        bodyMaxLines: 2,
        action: TextButton(
            onPressed: c.retryTraffic, child: const Text('Reintentar')),
      ),
    );
  }
  if (c.trafficLoading && !c.hasTraffic) {
    return PresenceBlock(
      title: title,
      subtitle: 'Google Analytics',
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
  }
  if (c.analyticsNoAccess && !c.hasTraffic) {
    final account = '${c.analyticsState?['account'] ?? ''}';
    return PresenceBlock(
      title: title,
      subtitle: 'Google Analytics · propiedad ${c.settings.ga4PropertyId}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const VbNotice(
            tone: VbNoticeTone.warning,
            title: 'Analytics todavía no deja leer las visitas',
            body:
                'En Analytics › Administrar › Gestión de acceso a la propiedad, agrega esta '
                'cuenta con el rol Lector. Las cifras llegan con la recolección siguiente.',
          ),
          if (account.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    account,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
                IconButton(
                  tooltip: 'Copiar la cuenta',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: account));
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(content: Text('Cuenta copiada')),
                    );
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
  if (!c.hasTraffic) {
    return PresenceBlock(
      title: title,
      subtitle: 'Google Analytics · propiedad ${c.settings.ga4PropertyId}',
      child: const VbNotice(
        tone: VbNoticeTone.info,
        title: 'Aún no hay visitas guardadas',
        body:
            'Llegan con la próxima recolección (todos los días a las 06:23) o '
            'al pulsar «Actualizar».',
      ),
    );
  }
  return null;
}

/// «De dónde llegan»: visits by channel in the shop's words; a row opens in
/// place the pages its visits landed on.
class ReportsSourcesBlock extends StatefulWidget {
  const ReportsSourcesBlock({
    super.key,
    required this.controller,
    required this.onConnect,
  });

  final PresenceController controller;
  final VoidCallback onConnect;

  @override
  State<ReportsSourcesBlock> createState() => _ReportsSourcesBlockState();
}

class _ReportsSourcesBlockState extends State<ReportsSourcesBlock> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    const title = 'De dónde llegan';
    final placeholder = analyticsPlaceholder(context, c,
        title: title, onConnect: widget.onConnect);
    if (placeholder != null) return placeholder;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final channels = c.channels;
    final total = c.visits;
    final top = channels.isEmpty ? 1 : channels.first.sessions;
    final range = c.trafficRange;
    final ai = channels.where((ch) => ch.channel == 'AI Assistant').firstOrNull;
    final aiPages = ai == null ? 0 : c.pagesFor('AI Assistant').length;

    return PresenceBlock(
      title: title,
      subtitle: [
        '${_int.format(total)} visitas',
        if (range != null) _range(range),
        c.scope == PresenceScope.chile ? 'sólo Chile' : 'todos los países',
      ].join(' · '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < channels.length && i < 8; i++)
            _sourceRow(context, channels[i], total, top, first: i == 0),
          if (ai != null && aiPages > 0) ...[
            const SizedBox(height: 8),
            Text(
              'ChatGPT y otras IA trajeron ${_int.format(ai.sessions)} '
              '${ai.sessions == 1 ? 'visita' : 'visitas'} a '
              '${_int.format(aiPages)} ${aiPages == 1 ? 'página' : 'páginas distintas'}.'
              '${c.hasLanding ? ' Toca una fila para ver a qué páginas entran.' : ''}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ] else if (c.hasLanding) ...[
            const SizedBox(height: 8),
            Text(
              'Toca una fila para ver a qué páginas entran.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sourceRow(
    BuildContext context,
    ChannelTotals channel,
    int total,
    int top, {
    required bool first,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = widget.controller;
    final open = _open == channel.channel;
    final share = total == 0 ? 0 : (channel.sessions * 100 / total).round();
    final pages = open ? c.pagesFor(channel.channel) : const <(String, int)>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: c.hasLanding,
          expanded: c.hasLanding ? open : null,
          label: '${channelSourceLabel(channel.channel)}, '
              '${channel.sessions} visitas',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: c.hasLanding
                ? () => setState(() => _open = open ? null : channel.channel)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          channelSourceLabel(channel.channel),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _int.format(channel.sessions),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: _tabular,
                        ),
                      ),
                      Text(
                        ' · $share %',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFeatures: _tabular,
                        ),
                      ),
                      if (c.hasLanding)
                        Icon(
                          open
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  _Bar(
                    fraction: top == 0 ? 0 : channel.sessions / top,
                    color: first ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 0, 8),
            child: pages.isEmpty
                ? Text(
                    'Sin páginas de entrada guardadas en este período.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (page, sessions) in pages.take(10))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  page == '/' ? 'Portada' : page,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _int.format(sessions),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: _tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (pages.length > 10)
                        Text(
                          'y ${_int.format(pages.length - 10)} páginas más',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

/// «El camino hasta la compra»: people in each step of the period, each next
/// to the step before; the step where most leave carries the warning color.
class ReportsFunnelBlock extends StatelessWidget {
  const ReportsFunnelBlock({
    super.key,
    required this.controller,
    required this.onConnect,
  });

  final PresenceController controller;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    const title = 'El camino hasta la compra';
    final placeholder =
        analyticsPlaceholder(context, c, title: title, onConnect: onConnect);
    if (placeholder != null) return placeholder;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final steps = c.funnelSteps;
    final range = c.funnelRange;
    if (steps.isEmpty) {
      return const PresenceBlock(
        title: title,
        subtitle: 'Personas distintas · Google Analytics',
        child: VbNotice(
          tone: VbNoticeTone.info,
          title: 'Aún no hay pasos guardados',
          body:
              'Llegan con la próxima recolección (todos los días a las 06:23) '
              'o al pulsar «Actualizar».',
        ),
      );
    }
    final first = steps.first.users;
    // The step where most people leave: the lowest share of the one before,
    // among steps whose step before had someone.
    int? worst;
    double? worstShare;
    for (var i = 1; i < steps.length; i++) {
      final before = steps[i - 1].users;
      if (before < 5) continue;
      final share = steps[i].users / before;
      if (worstShare == null || share < worstShare) {
        worstShare = share;
        worst = i;
      }
    }
    final contact = c.contactStep;
    return PresenceBlock(
      title: title,
      subtitle: [
        'Personas distintas',
        if (range != null) _range(range),
        c.scope == PresenceScope.chile ? 'sólo Chile' : 'todos los países',
      ].join(' · '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(steps[i].label,
                                style: theme.textTheme.bodyMedium),
                            if (i == worst && (worstShare ?? 1) < 0.2)
                              Text(
                                'aquí se van casi todos',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: roles.warning.accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _int.format(steps[i].users),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: _tabular,
                        ),
                      ),
                      if (i > 0 && steps[i - 1].users > 0)
                        Text(
                          ' · ${_int.format((steps[i].users * 100 / steps[i - 1].users).round())} %',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: _tabular,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  _Bar(
                    fraction: first == 0 ? 0 : steps[i].users / first,
                    color: i == worst && (worstShare ?? 1) < 0.2
                        ? roles.warning.accent
                        : steps[i].users == 0
                            ? roles.danger.accent
                            : scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'El porcentaje es de quienes llegaron al paso anterior.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          // Analytics loses a purchase whose return from the payment does not
          // reach it (WEB-26-00022, 11-nov): the orders say what was paid.
          if (c.readingsLoaded &&
              range != null &&
              c.paidOrdersIn(range) != steps.last.users) ...[
            const SizedBox(height: 4),
            Text(
              'En estas fechas la web tiene ${_int.format(c.paidOrdersIn(range))} '
              '${c.paidOrdersIn(range) == 1 ? 'compra pagada' : 'compras pagadas'} '
              'y Analytics contó ${_int.format(steps.last.users)}: Analytics no '
              've una compra si la vuelta desde el pago no le llega.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (contact != null) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.chat_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text:
                            '${_int.format(contact.users)} ${contact.users == 1 ? 'persona' : 'personas'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: ' tocaron WhatsApp, el teléfono o el mapa '
                            '(${_int.format(contact.events)} '
                            '${contact.events == 1 ? 'vez' : 'veces'})',
                      ),
                    ]),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _readDay(List<PresenceReading> readings) => readings.isEmpty
    ? ''
    : 'leído el ${_weekdayDay.format(readings.first.day)}';

Widget _toneIcon(BuildContext context, ReadingTone tone, {double size = 20}) {
  final roles = VinabikeThemeRoles.of(context);
  final scheme = Theme.of(context).colorScheme;
  return switch (tone) {
    ReadingTone.ok => Icon(Icons.check_circle_outline_rounded,
        size: size, color: roles.success.accent),
    ReadingTone.warning => Icon(Icons.error_outline_rounded,
        size: size, color: roles.warning.accent),
    ReadingTone.danger =>
      Icon(Icons.cancel_outlined, size: size, color: roles.danger.accent),
    ReadingTone.neutral => Icon(Icons.info_outline_rounded,
        size: size, color: scheme.onSurfaceVariant),
  };
}

Widget? _change(BuildContext context, double? pct) {
  if (pct == null) return null;
  final roles = VinabikeThemeRoles.of(context);
  final scheme = Theme.of(context).colorScheme;
  final color = pct.abs() < 0.5
      ? scheme.onSurfaceVariant
      : pct > 0
          ? roles.success.accent
          : roles.danger.accent;
  return Text(
    pct.abs() < 0.5
        ? 'igual'
        : '${pct > 0 ? '▲' : '▼'} ${_int.format(pct.abs().round())} %',
    style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: _tabular,
        ),
  );
}

/// «Lo que dice la consola»: Search Console's reports that have no API
/// (speed, product data, links, sanctions, AI features), as the review every
/// two days read them.
class ReportsConsoleBlock extends StatelessWidget {
  const ReportsConsoleBlock({super.key, required this.controller});

  final PresenceController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final readings = controller.readingsFor('search_console');
    const title = 'Lo que dice la consola';
    if (readings.isEmpty) {
      return PresenceBlock(
        title: title,
        subtitle: 'Search Console · se lee cada dos días',
        child: Text(
          controller.readingsError != null
              ? 'No se pudieron leer las lecturas: ${controller.readingsError}'
              : 'La revisión de cada dos días deja aquí lo que sólo se ve en la '
                  'consola: velocidad en celular, datos de producto, enlaces y '
                  'sanciones.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    return PresenceBlock(
      title: title,
      subtitle: 'Search Console, ${_readDay(readings)} · se lee cada dos días',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < readings.length; i++) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _toneIcon(context, readings[i].tone),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          readings[i].label,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        if (readings[i].figure != null ||
                            readings[i].detail != null)
                          Text(
                            [
                              if (readings[i].figure != null)
                                readings[i].figure!,
                              if (readings[i].detail != null)
                                readings[i].detail!,
                            ].join(' · '),
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (_change(context, readings[i].changePct) case final w?)
                    Padding(padding: const EdgeInsets.only(left: 8), child: w),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Merchant Center»: the account's state and its figures as the review
/// every two days read them (the organic clicks have no API).
class ReportsMerchantBlock extends StatelessWidget {
  const ReportsMerchantBlock({super.key, required this.controller});

  final PresenceController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final readings = controller.readingsFor('merchant');
    if (readings.isEmpty) {
      return PresenceBlock(
        title: 'Merchant Center',
        subtitle: 'Se lee cada dos días',
        child: Text(
          'La revisión de cada dos días deja aquí el estado de la cuenta, los '
          'productos aprobados y los clics a la tienda y al local.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      );
    }
    final states = readings.where((r) => r.figure == null).toList();
    final figures = readings.where((r) => r.figure != null).toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final state in states)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _toneIcon(context, state.tone, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.label,
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (state.detail != null)
                            Text(
                              state.detail!,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (figures.isNotEmpty) ...[
              if (states.isNotEmpty)
                Divider(height: 1, color: scheme.outlineVariant),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 720 ? 4 : 2;
                  final width =
                      (constraints.maxWidth - 20 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 20,
                    children: [
                      for (final f in figures)
                        SizedBox(
                          width: width,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      f.figure!,
                                      style: theme.textTheme.headlineSmall
                                          ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: _tabular,
                                      ),
                                    ),
                                    if (_change(context, f.changePct)
                                        case final w?)
                                      w,
                                  ],
                                ),
                                if (f.detail != null)
                                  Text(
                                    f.detail!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Merchant Center, ${_readDay(readings)} · se lee cada dos días.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
