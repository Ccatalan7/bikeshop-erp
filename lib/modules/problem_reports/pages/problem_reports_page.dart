import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/problem_report.dart';
import '../services/problem_reports_controller.dart';

/// Reportes (20261205003000): lo que el taller le reportó al asistente, cómo
/// va y la respuesta de Claude. En escritorio, lista y reporte lado a lado;
/// en el teléfono, la lista abre el reporte (`/reportes/<id>`) y éste vuelve
/// por [ReturnNavigation.close].
class ProblemReportsPage extends StatefulWidget {
  const ProblemReportsPage({super.key, this.reportId});

  /// El reporte que se abre directo (aviso, tarjeta del asistente).
  final String? reportId;

  @override
  State<ProblemReportsPage> createState() => _ProblemReportsPageState();
}

class _ProblemReportsPageState extends State<ProblemReportsPage> {
  ProblemReportsController? _controller;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.reportId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // watch, no read: si la app se abre directo en /reportes (un aviso) el
    // perfil llega después, y esto vuelve a correr cuando llega.
    final profile = context.watch<CurrentUserProfileService>().profile;
    if (profile == null) return;
    final current = _controller;
    if (current != null &&
        current.tenantId == profile.tenantId &&
        current.userId == profile.userId) {
      return;
    }
    current?.dispose();
    final controller = ProblemReportsController(
      client: Supabase.instance.client,
      tenantId: profile.tenantId,
      userId: profile.userId,
      canRequeue: profile.canManageUsers,
    );
    _controller = controller;
    unawaited(controller.start());
  }

  @override
  void didUpdateWidget(covariant ProblemReportsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reportId != oldWidget.reportId && widget.reportId != null) {
      _selectedId = widget.reportId;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final selected = controller.byId(_selectedId) ??
                (wide && controller.reports.isNotEmpty
                    ? controller.reports.first
                    : null);
            if (!wide && widget.reportId != null) {
              return _DetailScaffold(
                controller: controller,
                report: controller.byId(widget.reportId),
                loading: !controller.loadedOnce,
              );
            }
            final list = _ReportList(
              controller: controller,
              selectedId: wide ? selected?.id : null,
              onSelect: (report) {
                if (wide) {
                  setState(() => _selectedId = report.id);
                } else {
                  context.push('/reportes/${report.id}');
                }
              },
            );
            if (!wide) return list;
            return ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 380, child: list),
                  VerticalDivider(
                    width: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  Expanded(
                    child: selected == null
                        ? const _EmptyDetail()
                        : _ReportDetail(
                            key: ValueKey<String>(
                                'report-detail-${selected.id}'),
                            controller: controller,
                            report: selected,
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ReportList extends StatelessWidget {
  const _ReportList({
    required this.controller,
    required this.selectedId,
    required this.onSelect,
  });

  final ProblemReportsController controller;
  final String? selectedId;
  final void Function(ProblemReport report) onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reports = controller.reports;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reportes',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lo que el taller le reportó al asistente, cómo va y lo que '
                  'respondió Claude.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (controller.loading && !controller.loadedOnce)
            const LinearProgressIndicator(minHeight: 2),
          if (controller.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => unawaited(controller.load()),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: reports.isEmpty && controller.loadedOnce
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Todavía no hay reportes. Se crean desde el asistente, '
                      'con «Reportar un problema».',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                    itemCount: reports.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final report = reports[index];
                      final selected = report.id == selectedId;
                      return Material(
                        color: selected
                            ? scheme.secondaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: ValueKey<String>('report-row-${report.id}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => onSelect(report),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Reporte ${report.reportNo} · '
                                        '${report.kindLabel}',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    _StatusBadge(status: report.status),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  report.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${report.reporterName} · '
                                  '${_shortDate(report.createdAt)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DetailScaffold extends StatelessWidget {
  const _DetailScaffold({
    required this.controller,
    required this.report,
    required this.loading,
  });

  final ProblemReportsController controller;
  final ProblemReport? report;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final current = report;
    // El mismo fondo que la lista y que el reporte en escritorio: sobre el
    // gris del contenedor, la caja de la respuesta no se distingue.
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 0),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey<String>('report-detail-back'),
                  tooltip: 'Volver',
                  onPressed: () => ReturnNavigation.close(context,
                      fallbackRoute: '/reportes'),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 4),
                const Text('Reportes'),
              ],
            ),
          ),
          Expanded(
            child: current != null
                ? _ReportDetail(controller: controller, report: current)
                : loading
                    ? const Center(child: CircularProgressIndicator())
                    : const _EmptyDetail(
                        message: 'Ese reporte no existe o no es tuyo.',
                      ),
          ),
        ],
      ),
    );
  }
}

class _EmptyDetail extends StatelessWidget {
  const _EmptyDetail({this.message = 'Elige un reporte para verlo.'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Text(
        message,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ReportDetail extends StatefulWidget {
  const _ReportDetail({
    super.key,
    required this.controller,
    required this.report,
  });

  final ProblemReportsController controller;
  final ProblemReport report;

  @override
  State<_ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends State<_ReportDetail> {
  final TextEditingController _note = TextEditingController();
  bool _writingStillFailing = false;
  String? _feedbackError;
  String? _requeueError;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _requeue() async {
    final error = await widget.controller.requeue(widget.report);
    if (!mounted) return;
    setState(() => _requeueError = error);
  }

  Future<void> _send(String verdict) async {
    final error = await widget.controller.sendFeedback(
      widget.report,
      verdict,
      note: verdict == 'still_failing' ? _note.text : null,
    );
    if (!mounted) return;
    setState(() {
      _feedbackError = error;
      if (error == null) {
        _writingStillFailing = false;
        _note.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final report = widget.report;
    final userId = widget.controller.userId;
    final mine = report.reportedBy == userId;
    final busy = widget.controller.feedbackInFlight(report.id);
    final where = <String>[
      if (report.screen != null) 'desde ${report.screen}',
      if (report.appVersion != null) 'app ${report.appVersion}',
      if (report.platform != null) _platformLabel(report.platform!),
    ].join(' · ');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'REPORTE ${report.reportNo} · ${report.kindLabel.toUpperCase()}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(width: 10),
                  _StatusBadge(status: report.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                report.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Lo reportó ${report.reporterName} el '
                '${_longDate(report.createdAt)}'
                '${where.isEmpty ? '' : ' · $where'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              _Section(
                title: 'El problema',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.statement,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                    ),
                    for (final line in report.evidence) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: roles.success.accent,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              line,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (report.reply != null)
                _Section(
                  title: report.legacyImport ? 'Nota' : 'Respuesta de Claude',
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          report.reply!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            height: 1.5,
                          ),
                        ),
                        if (report.resolvedVersion != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Llega con la versión ${report.resolvedVersion} de '
                            'la app.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (mine && report.waitsForFeedback)
                _Section(
                  title: '¿Quedó bien?',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey<String>('report-feedback-ok'),
                            onPressed: busy ? null : () => _send('ok'),
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('Sí, quedó bien'),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey<String>(
                              'report-feedback-still-failing',
                            ),
                            onPressed: busy
                                ? null
                                : () => setState(
                                      () => _writingStillFailing = true,
                                    ),
                            icon: const Icon(Icons.replay_rounded),
                            label: const Text('Todavía falla'),
                          ),
                        ],
                      ),
                      if (_writingStillFailing) ...[
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey<String>('report-feedback-note'),
                          controller: _note,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 500,
                          decoration: const InputDecoration(
                            labelText: '¿Qué sigue fallando?',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton(
                            key: const ValueKey<String>(
                              'report-feedback-send-still-failing',
                            ),
                            onPressed:
                                busy ? null : () => _send('still_failing'),
                            child: const Text('Enviar a Claude de nuevo'),
                          ),
                        ),
                      ],
                      if (_feedbackError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _feedbackError!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (report.feedback != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    report.feedback == 'ok'
                        ? '${mine ? 'Dijiste' : '${report.reporterName} dijo'} '
                            'que quedó bien.'
                        : '${mine ? 'Dijiste' : '${report.reporterName} dijo'} '
                            'que todavía falla'
                            '${report.feedbackNote == null ? '.' : ': «${report.feedbackNote}»'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (widget.controller.canRequeue && !report.status.isOpen)
                _Section(
                  title: report.status == ProblemReportStatus.needsOwner ||
                          report.status == ProblemReportStatus.failed
                      ? 'Esto espera tu decisión'
                      : '¿Que Claude lo vuelva a revisar?',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>('report-requeue'),
                        onPressed: busy ? null : _requeue,
                        icon: const Icon(Icons.send_rounded),
                        label: const Text('Enviar a Claude'),
                      ),
                      if (_requeueError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _requeueError!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              _Section(
                title: 'Cómo va',
                child: _Timeline(steps: report.timeline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.steps});

  final List<ProblemReportStep> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    if (steps.isEmpty) {
      return Text(
        'Sin pasos todavía.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      );
    }
    return Column(
      children: [
        for (var index = 0; index < steps.length; index++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 22,
                  child: Column(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.only(top: 3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _stepColor(steps[index].kind, scheme, roles),
                        ),
                      ),
                      if (index < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: scheme.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                steps[index].label,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _shortDate(steps[index].at),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (steps[index].text != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            steps[index].text!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static Color _stepColor(
    String kind,
    ColorScheme scheme,
    VinabikeThemeRoles roles,
  ) {
    return switch (kind) {
      'resolved' ||
      'feedback_ok' ||
      'published' ||
      'fix_tested' =>
        roles.success.accent,
      'needs_owner' || 'failed' || 'reopened' => roles.warning.accent,
      _ => scheme.primary,
    };
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final ProblemReportStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final (background, foreground) = switch (status) {
      ProblemReportStatus.resolved || ProblemReportStatus.answered => (
          roles.success.container,
          roles.success.onContainer
        ),
      ProblemReportStatus.needsOwner || ProblemReportStatus.failed => (
          roles.warning.container,
          roles.warning.onContainer
        ),
      ProblemReportStatus.agreed || ProblemReportStatus.inReview => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

String _platformLabel(String platform) => switch (platform) {
      'macos' => 'Mac',
      'windows' => 'Windows',
      'linux' => 'Linux',
      'android' => 'Android',
      'ios' => 'iPhone',
      'web' => 'navegador',
      _ => platform,
    };

String _shortDate(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  final sameDay = local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  return sameDay
      ? 'hoy ${DateFormat('HH:mm').format(local)}'
      : DateFormat('dd-MM HH:mm').format(local);
}

String _longDate(DateTime value) {
  final local = value.toLocal();
  return '${DateFormat('dd-MM-yyyy').format(local)} a las '
      '${DateFormat('HH:mm').format(local)}';
}
