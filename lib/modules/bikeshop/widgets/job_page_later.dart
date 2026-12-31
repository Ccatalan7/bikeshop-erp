import 'dart:async';

import 'package:flutter/material.dart';

import '../models/job_page_reading.dart';
import '../services/bike_pending_work.dart';
import '../services/job_lines_editor.dart';
import 'job_page_options.dart';
import 'job_page_text.dart';
import 'job_page_work.dart' show JobPageDismiss, JobPageSeek;

/// Lo que quedó para después, de este trabajo o de otra visita, con «Agregar» en
/// cada una. Se abre dentro de su fila, y cada una abre lo suyo.
class JobPageLaterList extends StatefulWidget {
  const JobPageLaterList({
    super.key,
    required this.later,
    required this.lines,
    required this.inset,
    required this.canAdd,
    required this.loadOptions,
    required this.onDismiss,
    required this.onSeek,
    this.busy = false,
    this.onOpenJob,
  });

  final List<JobPageLater> later;
  final JobLinesEditor lines;
  final double inset;

  /// Falso si las líneas del trabajo ya no se cambian: sólo se mira.
  final bool canAdd;
  final bool busy;
  final Future<List<JobDiagnosisOption>> Function(BikePendingWork work)
      loadOptions;
  final JobPageDismiss onDismiss;

  /// «Buscar otro», en «Agregar».
  final void Function(String? jobBikeId, JobPageSeek seek) onSeek;

  /// El trabajo de donde viene.
  final ValueChanged<String>? onOpenJob;

  @override
  State<JobPageLaterList> createState() => _JobPageLaterListState();
}

class _JobPageLaterListState extends State<JobPageLaterList> {
  /// La fila abierta, por su llave.
  String? _open;

  void _toggle(JobPageLater one) =>
      setState(() => _open = _open == one.key ? null : one.key);

  void _add(JobPageLater one) {
    final work = one.work;
    if (one.isOpen) return _toggle(one);
    setState(() => _open = null);
    if (work.gap != null) {
      unawaited(widget.lines.put([one.pick()]));
    } else if (work.sameJob && work.declinedId != null) {
      // Salió de este trabajo: vuelve la misma.
      widget.lines.tick(widget.lines.keyOf(work.itemId), isIn: true);
    } else {
      unawaited(widget.lines.putAgain(work, jobBikeId: one.jobBikeId));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final one in widget.later) _row(context, one)],
      );

  Widget _row(BuildContext context, JobPageLater one) {
    final isOpen = _open == one.key;
    return JobPageOpened(
      key: ValueKey('job-page-later-${one.key}'),
      row: Semantics(
        button: true,
        expanded: isOpen,
        child: InkWell(
          onTap: () => _toggle(one),
          child: Padding(
            padding:
                EdgeInsets.symmetric(horizontal: widget.inset, vertical: 8),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(one.name, style: jobPageStrong(context)),
                    if (one.detail.isNotEmpty)
                      Text(one.detail,
                          style: jobPageQuiet(context)
                              ?.copyWith(fontFeatures: jobPageFigures)),
                  ],
                ),
              ),
              if (widget.canAdd) ...[
                const SizedBox(width: 12),
                if (one.isPutting)
                  const SizedBox.square(
                    dimension: 48,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(28, 14, 0, 14),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  JobPageAct(
                    one.isOpen ? 'Elegir' : 'Agregar',
                    key: const ValueKey('job-page-later-add'),
                    color: Theme.of(context).colorScheme.primary,
                    onPressed: widget.busy ? null : () => _add(one),
                    isLast: true,
                  ),
              ],
            ]),
          ),
        ),
      ),
      child: isOpen ? _opened(context, one) : null,
    );
  }

  Widget _opened(BuildContext context, JobPageLater one) {
    final work = one.work;
    final gap = work.gap;
    final actions = [
      if (gap != null && widget.canAdd)
        JobPageAct(
          'Buscar otro',
          key: const ValueKey('job-page-seek'),
          color: Theme.of(context).colorScheme.primary,
          onPressed: widget.busy
              ? null
              : () {
                  setState(() => _open = null);
                  widget.onSeek(one.jobBikeId, (
                    text: gap.search ?? work.name.split(',').first,
                    pick: one.pick,
                  ));
                },
        ),
      JobPageAct(
        gap == null ? 'Ya no corre' : 'No hace falta',
        key: const ValueKey('job-page-dismiss'),
        onPressed: widget.busy
            ? null
            : () {
                setState(() => _open = null);
                widget.onDismiss(work, found: one.found?.found);
              },
      ),
      if (widget.onOpenJob case final open? when !work.sameJob)
        JobPageAct(
          'Ver ${work.jobNumber ?? 'el trabajo'} ›',
          key: const ValueKey('job-page-later-job'),
          color: Theme.of(context).colorScheme.onSurface,
          onPressed: () => open(work.jobId),
        ),
    ];
    if (gap == null || !widget.canAdd) {
      return Padding(
        padding: EdgeInsets.fromLTRB(widget.inset, 0, widget.inset, 4),
        child: Wrap(children: actions),
      );
    }
    return JobPageOptions(
      item: work,
      inset: widget.inset,
      wide: false,
      load: () => widget.loadOptions(work),
      onPick: widget.busy
          ? null
          : (option) {
              setState(() => _open = null);
              unawaited(widget.lines.put([one.pick(option)]));
            },
      actions: actions,
    );
  }
}
