import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_next_step.dart';
import '../models/job_phase.dart';
import '../services/job_approval_service.dart' show JobApprovalChannel;

/// Lo que se eligió en el panel: el paso y, si registra una aprobación, cómo
/// aprobó el cliente.
typedef JobPhaseActionTap = void Function(
  JobPhaseAction action,
  JobApprovalChannel? channel,
);

/// Lo que se abre desde la línea de las fases (lienzo «Fases del trabajo»,
/// «Etapa, al pasar el mouse»): las tres fases arriba y los tres pasos de la
/// elegida, cada uno con lo que se puede hacer. Cobrar y entregar son dos
/// pasos, en el orden que sea.
///
/// [touch] es el teléfono: filas y botones de 48.
class JobPhasePanel extends StatefulWidget {
  const JobPhasePanel({
    super.key,
    required this.board,
    required this.onAction,
    this.touch = false,
    this.autofocus = false,
  });

  final JobPhaseBoard board;
  final JobPhaseActionTap onAction;
  final bool touch;

  /// Abierto con el teclado: el foco parte en la fase elegida.
  final bool autofocus;

  static const double width = 345;

  @override
  State<JobPhasePanel> createState() => _JobPhasePanelState();
}

class _JobPhasePanelState extends State<JobPhasePanel> {
  late JobPhase _open = widget.board.opensAt;

  @override
  void didUpdateWidget(covariant JobPhasePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // El trabajo cambió de fase con el panel abierto: se sigue.
    if (oldWidget.board.phase != widget.board.phase) {
      _open = widget.board.opensAt;
    }
  }

  /// El botón lleno: el paso que propone la base o, si no está en esta fase,
  /// el del paso que sigue en la del trabajo. Uno por fase abierta.
  JobStepCode? _filledStep(JobPhaseView view) {
    final proposed = widget.board.primaryStep;
    for (final step in view.steps) {
      if (step.action?.step == proposed && proposed != null) return proposed;
    }
    for (final step in view.steps) {
      if (step.approval != null) return null;
    }
    if (view.phase != widget.board.phase) return null;
    for (final step in view.steps) {
      if (step.action != null &&
          (step.state == JobPhaseStepState.next ||
              step.state == JobPhaseStepState.waiting)) {
        return step.action!.step;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final view = widget.board.view(_open);
    final filled = _filledStep(view);
    final touch = widget.touch;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PhaseTabs(
          board: widget.board,
          open: _open,
          touch: touch,
          autofocus: widget.autofocus,
          onChanged: (phase) => setState(() => _open = phase),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(touch ? 18 : 16, 9, 14, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < view.steps.length; i++) ...[
                _StepRow(
                  key: ValueKey('job-phase-step-${view.phase.name}-$i'),
                  step: view.steps[i],
                  last: i == view.steps.length - 1,
                  touch: touch,
                  filled: view.steps[i].action != null &&
                      view.steps[i].action!.step == filled,
                  onAction: (action) => widget.onAction(action, null),
                ),
                if (view.steps[i].approval case final JobPhaseAction approval)
                  _ApprovalWays(
                    touch: touch,
                    onChosen: (channel) => widget.onAction(approval, channel),
                  ),
              ],
            ],
          ),
        ),
        if (view.extras.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            padding: EdgeInsets.fromLTRB(touch ? 8 : 7, 5, 7, 6),
            child: Wrap(
              spacing: 2,
              children: [
                for (final extra in view.extras)
                  _ExtraButton(
                    action: extra,
                    touch: touch,
                    onPressed: () => widget.onAction(extra, null),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PhaseTabs extends StatelessWidget {
  const _PhaseTabs({
    required this.board,
    required this.open,
    required this.touch,
    required this.autofocus,
    required this.onChanged,
  });

  final JobPhaseBoard board;
  final JobPhase open;
  final bool touch;
  final bool autofocus;
  final ValueChanged<JobPhase> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return Row(
      children: [
        for (final phase in JobPhase.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: phase == open,
              label: [
                phase.label,
                if (phase == board.phase) 'fase del trabajo',
                if (board.folds[phase]?.alert == true) 'algo pendiente',
              ].join(', '),
              excludeSemantics: true,
              onTap: () => onChanged(phase),
              child: InkWell(
                key: ValueKey('job-phase-tab-${phase.name}'),
                autofocus: autofocus && phase == open,
                onTap: () => onChanged(phase),
                focusColor: roles.focusRing.withValues(alpha: 0.18),
                child: Container(
                  height: touch ? 50 : 44,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: phase == open ? scheme.primary : roles.hairline,
                        width: phase == open ? 2.5 : 1,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          phase.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: touch ? 14.5 : 13.5,
                            fontWeight: phase == open
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: phase == open
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (board.folds[phase]?.alert == true) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: roles.danger.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    super.key,
    required this.step,
    required this.last,
    required this.touch,
    required this.filled,
    required this.onAction,
  });

  final JobPhaseStep step;

  /// Sin línea hacia abajo.
  final bool last;
  final bool touch;
  final bool filled;
  final ValueChanged<JobPhaseAction> onAction;

  static const double _mark = 19;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final rowHeight = touch ? 54.0 : 39.0;
    final action = step.action;
    final note = step.note;
    final missing = step.state == JobPhaseStepState.missing;
    return SizedBox(
      height: rowHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (!last)
            Positioned(
              left: (_mark - 2) / 2,
              top: rowHeight / 2 + _mark / 2,
              height: rowHeight - _mark,
              child: Container(
                width: 2,
                color: step.isDone ? scheme.primary : scheme.outlineVariant,
              ),
            ),
          Positioned.fill(
            child: Row(
              children: [
                _StepMark(state: step.state, size: _mark),
                const SizedBox(width: 12),
                // El nombre y lo que pasó comparten lo que deje el botón: con
                // letra grande se corta la nota, nunca el paso.
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: step.label,
                          style: TextStyle(
                            fontSize: touch ? 15 : 14,
                            fontWeight: FontWeight.w600,
                            color: step.state == JobPhaseStepState.pending
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                        ),
                        if (note != null)
                          TextSpan(
                            text: '   $note',
                            style: TextStyle(
                              fontSize: touch ? 13.5 : 12.5,
                              fontWeight:
                                  missing ? FontWeight.w600 : FontWeight.w500,
                              color: missing
                                  ? roles.danger.accent
                                  : scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: _StepButton(
                      action: action,
                      filled: filled,
                      touch: touch,
                      onPressed: () => onAction(action),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La marca de un paso: hecho (visto), el que sigue (anillo grueso), en
/// espera (reloj), saltado (signo) o por venir (anillo). Cada una con su
/// forma, no sólo con su color.
class _StepMark extends StatelessWidget {
  const _StepMark({required this.state, required this.size});

  final JobPhaseStepState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    Widget ring(Color color, double width, {Widget? child}) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: width),
          ),
          child: child,
        );
    return Semantics(
      label: switch (state) {
        JobPhaseStepState.done => 'hecho',
        JobPhaseStepState.next => 'sigue',
        JobPhaseStepState.waiting => 'en espera',
        JobPhaseStepState.missing => 'falta',
        JobPhaseStepState.pending => 'por venir',
      },
      child: switch (state) {
        JobPhaseStepState.done => Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_rounded,
                size: size - 6, color: scheme.onPrimary),
          ),
        JobPhaseStepState.next => ring(scheme.primary, 5),
        JobPhaseStepState.waiting => Icon(
            Icons.schedule_rounded,
            size: size + 1,
            color: scheme.onSurfaceVariant,
          ),
        JobPhaseStepState.missing => ring(
            roles.danger.accent,
            2,
            child: Icon(Icons.priority_high_rounded,
                size: size - 8, color: roles.danger.accent),
          ),
        JobPhaseStepState.pending => ring(scheme.outlineVariant, 2),
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.action,
    required this.filled,
    required this.touch,
    required this.onPressed,
  });

  final JobPhaseAction action;
  final bool filled;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _PanelButton(
      key: ValueKey('job-phase-action-${action.step.code}'),
      label: action.label,
      semanticLabel: _semanticsOf(action),
      icon: action.step.messagesCustomer ? Icons.send_rounded : null,
      height: touch ? 48 : 31,
      horizontal: touch ? 18 : 15,
      fill: filled ? scheme.primary : scheme.surfaceContainerHighest,
      ink: filled ? scheme.onPrimary : scheme.onSurface,
      onPressed: onPressed,
    );
  }
}

String _semanticsOf(JobPhaseAction action) {
  final target = action.option.targetName;
  return [
    action.label,
    if (action.step.messagesCustomer) 'por WhatsApp',
    if (target != null && action.step.effect != JobStepEffect.messages)
      'queda en $target',
  ].join(', ');
}

/// Cómo aprobó: un toque lo registra.
class _ApprovalWays extends StatelessWidget {
  const _ApprovalWays({required this.touch, required this.onChosen});

  final bool touch;
  final ValueChanged<JobApprovalChannel> onChosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const gap = 8.0;
    Widget way(int index) => Expanded(
          child: _PanelButton(
            key: ValueKey(
                'job-phase-approve-${jobPhaseApprovalChannels[index].channel.code}'),
            label: jobPhaseApprovalChannels[index].label,
            semanticLabel: 'Registrar aprobación, '
                '${jobPhaseApprovalChannels[index].label.toLowerCase()}',
            height: touch ? 48 : 34,
            horizontal: 8,
            fill: scheme.surfaceContainerHighest,
            ink: scheme.onSurface,
            onPressed: () => onChosen(jobPhaseApprovalChannels[index].channel),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(31, 4, 0, 4),
      child: Column(
        children: [
          Row(children: [way(0), const SizedBox(width: gap), way(1)]),
          const SizedBox(height: gap),
          Row(children: [way(2), const SizedBox(width: gap), way(3)]),
        ],
      ),
    );
  }
}

class _ExtraButton extends StatelessWidget {
  const _ExtraButton({
    required this.action,
    required this.touch,
    required this.onPressed,
  });

  final JobPhaseAction action;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _PanelButton(
      key: ValueKey('job-phase-action-${action.step.code}'),
      label: action.label,
      semanticLabel: _semanticsOf(action),
      icon: action.step.messagesCustomer ? Icons.send_rounded : null,
      height: touch ? 48 : 33,
      horizontal: 10,
      fill: Colors.transparent,
      ink: scheme.onSurfaceVariant,
      onPressed: onPressed,
    );
  }
}

/// Los botones del panel: una sola forma, llena, suave o sólo tinta.
class _PanelButton extends StatelessWidget {
  const _PanelButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.height,
    required this.horizontal,
    required this.fill,
    required this.ink,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final String semanticLabel;
  final double height;
  final double horizontal;
  final Color fill;
  final Color ink;
  final IconData? icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: 0.10)),
          focusColor: roles.focusRing.withValues(alpha: 0.24),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontal),
              child: Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 14, color: ink),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: height >= 44 ? 14 : 13,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
