import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_sub_tabs.dart';
import '../widgets/website_admin_ui.dart';
import 'instagram_block.dart';
import 'presence_chart.dart';
import 'presence_controller.dart';
import 'presence_models.dart';
import 'presence_sections.dart';
import 'reports_sections.dart';
import '../../../shared/utils/error_words.dart';

final _dayShort = DateFormat('d MMM', 'es');

/// «Reportes» (`/website/reportes`, Sitio Web › Reportes; until 2026-12-05
/// «Presencia en internet» at `/website/presence`, reachable only from the
/// website hub): what Google, Analytics and Merchant say of the store —
/// searches, positions, indexation, visits, the way to a purchase and the
/// consoles' own reports — next to what we changed and the review every two
/// days, so the owner reads it here instead of asking for it.
///
/// The figures come from `web-presence-collect` (Search Console and
/// Analytics through Viñabike's service account, daily at 06:23 and an
/// indexation batch every two hours); the page only reads them.
class WebsitePresencePage extends StatefulWidget {
  const WebsitePresencePage(
      {super.key, this.controller, this.embedded = false});

  /// For tests; the page builds its own otherwise.
  final PresenceController? controller;

  /// Without the ERP layout around it (tests and embedded hosts).
  final bool embedded;

  @override
  State<WebsitePresencePage> createState() => _WebsitePresencePageState();
}

class _WebsitePresencePageState extends State<WebsitePresencePage> {
  late final PresenceController _controller =
      widget.controller ?? PresenceController();

  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _ConnectionsDialog(controller: _controller),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
            content: Text(
                'Guardado. Las visitas llegan con la próxima recolección.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final phone = MediaQuery.sizeOf(context).width < 600;
        final periodTabs = VbSubTabs<PresencePeriod>(
          tabs: [
            for (final period in PresencePeriod.values)
              VbSubTab(value: period, label: period.label),
          ],
          value: _controller.period,
          onChanged: _controller.setPeriod,
        );
        return WebsiteAdminShell(
          embedded: widget.embedded,
          title: 'Reportes',
          // One header line at every width: the period opens the page, in
          // view, with when the figures are from (the five tabs and the
          // button did not fit the header's share at 985 px and wrapped it
          // to two lines, 2026-12-05).
          actions: [
            IconButton(
              tooltip: 'Conexiones con Google',
              onPressed: _controller.tenantId == null ? null : _connect,
              icon: const Icon(Icons.link_rounded),
            ),
            if (phone)
              _controller.refreshing
                  ? const SizedBox.square(
                      dimension: 40,
                      child: Center(
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Actualizar ahora',
                      onPressed: _controller.tenantId == null
                          ? null
                          : _controller.refresh,
                      icon: const Icon(Icons.refresh_rounded),
                    )
            else
              FilledButton.icon(
                onPressed:
                    _controller.refreshing || _controller.tenantId == null
                        ? null
                        : _controller.refresh,
                icon: _controller.refreshing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                    _controller.refreshing ? 'Actualizando' : 'Actualizar'),
              ),
          ],
          child: _PresenceBody(
              controller: _controller,
              onConnect: _connect,
              periodTabs: periodTabs),
        );
      },
    );
  }
}

class _PresenceBody extends StatelessWidget {
  const _PresenceBody({
    required this.controller,
    required this.onConnect,
    required this.periodTabs,
  });

  final PresenceController controller;
  final VoidCallback onConnect;

  /// The period, at the top of the page with the status line.
  final Widget periodTabs;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.loading && !c.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    if (c.error != null && !c.hasData) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: VbNotice(
          tone: VbNoticeTone.danger,
          title: 'No se pudieron leer las cifras',
          body: c.error,
          action:
              TextButton(onPressed: c.load, child: const Text('Reintentar')),
        ),
      );
    }
    if (!c.hasData) {
      return const WebsiteAdminEmptyState(
        icon: Icons.travel_explore_rounded,
        title: 'Aún no hay cifras de Google',
        description:
            'La recolección corre todos los días a las 06:23. Pulsa «Actualizar» '
            'para traerlas ahora (Search Console guarda hasta 16 meses).',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final phone = width < 600;
        final wide = width >= 1100;
        final gap = phone ? 12.0 : 16.0;
        final scope = VbSegmented<PresenceScope>(
          groupLabel: 'Visitas de',
          options: [
            for (final scope in PresenceScope.values)
              VbSegmentedOption(value: scope, label: scope.label),
          ],
          value: c.scope,
          onChanged: c.setScope,
        );
        final sections = <Widget>[
          if (phone) ...[
            periodTabs,
            _StatusLine(controller: c),
          ] else
            Row(
              children: [
                periodTabs,
                const SizedBox(width: 20),
                Expanded(child: _StatusLine(controller: c)),
              ],
            ),
          ReportsAnalysisBand(note: c.latestAnalysis),
          ReportsFiguresStrip(controller: c),
          const ReportsSectionLabel(
            title: 'Google · Search Console',
            aside: 'Cómo nos encuentran y qué páginas tiene',
          ),
          _TrendBlock(controller: c),
          _pair(
            wide,
            gap,
            PresenceTermsBlock(
              title: 'Lo que la gente busca',
              subtitle: 'Búsquedas en Google donde apareció la tienda',
              terms: c.queries,
              pages: false,
              loading: c.termsLoading,
              error: c.termsError,
              onRetry: c.retryTerms,
            ),
            PresenceTermsBlock(
              title: 'Páginas que aparecen',
              subtitle: 'Direcciones de la tienda en los resultados',
              terms: c.pages,
              pages: true,
              loading: c.termsLoading,
              error: c.termsError,
              onRetry: c.retryTerms,
              host: c.storeHost,
            ),
          ),
          _pair(
            wide,
            gap,
            PresenceIndexBlock(
              latest: c.latestIndex,
              atStart: c.indexAtStart,
              history: c.indexDays,
              onOpenState: (state) => showPresenceUrls(
                context,
                state: state,
                urls: c.urlsInState(state),
              ),
            ),
            ReportsConsoleBlock(controller: c),
          ),
          ReportsSectionLabel(
            title: phone ? 'Visitas' : 'Visitas · Google Analytics',
            // The segments share the width they are given: a fixed one.
            trailing: SizedBox(width: phone ? 200 : 240, child: scope),
          ),
          // Before Analytics has rows both blocks would say the same thing:
          // the sources block says it once, across the page.
          if (c.hasTraffic)
            _pair(
              wide,
              gap,
              ReportsSourcesBlock(controller: c, onConnect: onConnect),
              ReportsFunnelBlock(controller: c, onConnect: onConnect),
            )
          else
            ReportsSourcesBlock(controller: c, onConnect: onConnect),
          const ReportsSectionLabel(
            title: 'Instagram',
            aside: 'Lo que se publica y quién sigue la cuenta',
          ),
          ReportsInstagramBlock(controller: c),
          const ReportsSectionLabel(
            title: 'Merchant Center',
            aside: 'Google Shopping',
          ),
          ReportsMerchantBlock(controller: c),
          PresenceLogBlock(notes: c.periodNotes),
        ];
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              phone ? 12 : 24, phone ? 8 : 18, phone ? 12 : 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) SizedBox(height: gap),
                sections[i],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _pair(bool wide, double gap, Widget left, Widget right) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, SizedBox(height: gap), right],
      );
    }
    // Side by side from the top: IntrinsicHeight cannot measure a
    // SegmentedButton (its dry layout reads constraints it does not have).
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        SizedBox(width: gap),
        Expanded(child: right),
      ],
    );
  }
}

/// When the figures are from and whether the last collection went well.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.controller});

  final PresenceController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final c = controller;
    final run = c.lastFinished;
    final range = c.currentRange;
    final ok = run?.status == PresenceRunStatus.ok;
    final color = run == null
        ? scheme.outline
        : ok
            ? roles.success.accent
            : run.status == PresenceRunStatus.partial
                ? roles.warning.accent
                : roles.danger.accent;
    final ago = run?.finishedAt == null ? null : _ago(run!.finishedAt!);
    final parts = [
      if (range != null)
        'Búsquedas del ${_dayShort.format(range.from)} al ${_dayShort.format(range.to)}, '
            'contra los ${c.period.label} anteriores',
      if (ago != null) 'revisado $ago',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Tooltip(
              message: run == null
                  ? 'Sin recolecciones'
                  : run.errors.isEmpty
                      ? 'Última recolección sin problemas'
                      : run.errors.join('\n'),
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                parts.join(' · '),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (c.refreshMessage != null) ...[
          const SizedBox(height: 6),
          Text(
            c.refreshMessage!,
            style: theme.textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }

  static String _ago(DateTime time) {
    final minutes = DateTime.now().difference(time).inMinutes;
    if (minutes < 2) return 'recién';
    if (minutes < 60) return 'hace $minutes min';
    final hours = minutes ~/ 60;
    if (hours < 24) return 'hace $hours h';
    return 'el ${_dayShort.format(time)}';
  }
}

class _TrendBlock extends StatelessWidget {
  const _TrendBlock({required this.controller});

  final PresenceController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final phone = MediaQuery.sizeOf(context).width < 600;
    final notes = c.periodNotes;
    return PresenceBlock(
      title: 'Día a día',
      subtitle: c.period.days > 45 ? 'Línea gruesa: promedio de 7 días' : null,
      // The segments share the width they are given: at most 380.
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: VbSegmented<PresenceMetric>(
          groupLabel: 'Qué mostrar',
          options: [
            for (final metric in PresenceMetric.values)
              if (metric != PresenceMetric.visits || c.hasTraffic)
                VbSegmentedOption(value: metric, label: metric.label),
          ],
          value: c.metric,
          onChanged: c.setMetric,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PresenceTrendChart(
            metric: c.metric,
            series: c.series,
            notes: notes,
            height: phone ? 200 : 280,
            onOpenDay: (day) => showPresenceDay(
              context,
              day,
              [
                for (final n in notes)
                  if (n.day == day) n
              ],
            ),
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Legend(
                    color: roles.warning.accent, label: 'Cambio en el sitio'),
                _Legend(color: roles.info.accent, label: 'Análisis'),
                Text(
                  'Toca una marca para ver qué se hizo ese día',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}

class _ConnectionsDialog extends StatefulWidget {
  const _ConnectionsDialog({required this.controller});

  final PresenceController controller;

  @override
  State<_ConnectionsDialog> createState() => _ConnectionsDialogState();
}

class _ConnectionsDialogState extends State<_ConnectionsDialog> {
  late final TextEditingController _property = TextEditingController(
      text: widget.controller.settings.ga4PropertyId ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _property.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final digits = _property.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isNotEmpty && (digits.length < 6 || digits.length > 12)) {
      setState(() =>
          _error = 'El número de la propiedad tiene entre 6 y 12 dígitos.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller
          .saveAnalyticsProperty(digits.isEmpty ? null : digits);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      setState(() {
        _saving = false;
        _error = 'No se pudo guardar: ${errorWords(error)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = widget.controller.settings;
    return AlertDialog(
      title: const Text('Conexiones con Google'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Search Console',
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              settings.gscSite ??
                  'La propiedad de dominio de la tienda (sc-domain:…), leída con la cuenta de servicio de Viñabike.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            Text('Google Analytics 4',
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextField(
              controller: _property,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Número de la propiedad',
                helperText:
                    'Analytics › Administrar › Detalles de la propiedad (no el «G-…»)',
                errorText: _error,
              ),
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}
