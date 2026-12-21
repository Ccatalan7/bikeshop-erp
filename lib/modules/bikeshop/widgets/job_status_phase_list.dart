import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/bikeshop_models.dart';
import '../models/job_phase.dart';
import '../models/job_status_phases.dart';

/// Los estados de un trabajo, por fase (lienzo «Fases del trabajo», «Estado,
/// al apretarlo»): abierta la fase de Sigue o la actual, las otras en una línea que
/// se abre, y Cancelado al final.
///
/// [touch] es el teléfono: filas de 48.
class JobStatusPhaseList extends StatefulWidget {
  const JobStatusPhaseList({
    super.key,
    required this.menu,
    required this.currentStatusId,
    required this.onSelected,
    this.touch = false,
    this.nextStatusId,
    this.effectFor,
  });

  final JobStatusPhaseMenu menu;
  final String? currentStatusId;
  final String? nextStatusId;
  final String? Function(JobStatusCustom status)? effectFor;

  /// Nula mientras un cambio va en camino.
  final ValueChanged<JobStatusCustom>? onSelected;
  final bool touch;

  @override
  State<JobStatusPhaseList> createState() => _JobStatusPhaseListState();
}

class _JobStatusPhaseListState extends State<JobStatusPhaseList> {
  JobPhase? get _initial =>
      widget.menu.phaseOfStatus(widget.nextStatusId) ??
      widget.menu.phaseOfStatus(widget.currentStatusId);
  late JobPhase? _open = _initial;

  @override
  void didUpdateWidget(covariant JobStatusPhaseList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentStatusId != widget.currentStatusId ||
        oldWidget.nextStatusId != widget.nextStatusId) {
      _open = _initial;
    }
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.menu;
    final roles = VinabikeThemeRoles.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in menu.phases) ...[
          _PhaseHeader(
            key: ValueKey('workshop-status-phase-${group.phase.name}'),
            phase: group.phase,
            open: group.phase == _open,
            touch: widget.touch,
            onOpen: () => setState(() => _open = group.phase),
          ),
          if (group.phase == _open) ...[
            for (final status in group.statuses) _option(status),
            const SizedBox(height: 6),
          ],
        ],
        for (final status in menu.loose) _option(status),
        if (menu.cancelled.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Divider(height: 1, color: roles.hairline),
          ),
          for (final status in menu.cancelled) _option(status),
        ],
      ],
    );
  }

  Widget _option(JobStatusCustom status) {
    final onSelected = widget.onSelected;
    return _StatusOption(
      key: ValueKey('workshop-status-option-${status.id}'),
      status: status,
      selected: status.id == widget.currentStatusId,
      next: status.id == widget.nextStatusId,
      effect: status.id == widget.currentStatusId
          ? null
          : widget.effectFor?.call(status),
      touch: widget.touch,
      onTap: onSelected == null ? null : () => onSelected(status),
    );
  }
}

class _PhaseHeader extends StatelessWidget {
  const _PhaseHeader({
    super.key,
    required this.phase,
    required this.open,
    required this.touch,
    required this.onOpen,
  });

  final JobPhase phase;
  final bool open;
  final bool touch;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = SizedBox(
      height: touch ? 48 : 37,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                phase.label,
                style: TextStyle(
                  fontSize: touch ? 15 : 14,
                  fontWeight: open ? FontWeight.w700 : FontWeight.w500,
                  color: open ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (!open)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    if (open) return Semantics(header: true, child: row);
    return Semantics(
      button: true,
      expanded: false,
      label: phase.label,
      excludeSemantics: true,
      onTap: onOpen,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(8),
        child: row,
      ),
    );
  }
}

class _StatusOption extends StatelessWidget {
  const _StatusOption({
    super.key,
    required this.status,
    required this.selected,
    required this.next,
    required this.effect,
    required this.touch,
    required this.onTap,
  });

  final JobStatusCustom status;
  final bool selected;
  final bool next;
  final String? effect;
  final bool touch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: [
        if (next) 'Sigue',
        'Cambiar estado a ${status.name}',
        if (effect != null) effect!
      ].join(' · '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: touch ? 48 : 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: status.colorValue,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      status.name,
                      style: TextStyle(
                        fontSize: touch ? 15 : 14,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (effect != null)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(effect!,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: touch ? 13 : 12,
                                fontWeight: FontWeight.w500)),
                      ),
                    ),
                  if (selected)
                    Icon(Icons.check_rounded, size: 18, color: scheme.primary)
                  else if (next)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.arrow_forward_rounded,
                          size: 18, color: scheme.primary),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
