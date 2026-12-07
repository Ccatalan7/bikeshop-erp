import 'package:flutter/material.dart';

import '../models/job_stage.dart';

/// El título de un cambio que pide motivo (B4.2, como en el lienzo):
/// «Volver a REPUESTOS», «Reabrir en EN CURSO», «Pasar a CANCELADO».
String jobStageMoveTitle(JobStageMoveKind kind, String statusName) =>
    switch (kind) {
      JobStageMoveKind.reopening => 'Reabrir en $statusName',
      JobStageMoveKind.cancellation => 'Pasar a $statusName',
      _ => 'Volver a $statusName',
    };

/// El motivo de volver atrás entre etapas, cancelar o reabrir, dentro del
/// menú de estado (B4.2). Aparece sólo con la regla de las etapas en `on`:
/// un toque en el motivo, la nota si hace falta, y el cambio. Nunca frena:
/// «Otro» siempre está, y sin motivo la base igual guarda el cambio y lo
/// marca.
class JobStageMoveReasonPanel extends StatefulWidget {
  const JobStageMoveReasonPanel({
    super.key,
    required this.kind,
    required this.statusName,
    required this.fromStage,
    required this.toStage,
    required this.busy,
    required this.onConfirm,
  });

  final JobStageMoveKind kind;
  final String statusName;
  final JobStage? fromStage;
  final JobStage? toStage;

  /// El cambio va en camino: el botón espera.
  final bool busy;
  final ValueChanged<JobStageMoveReason> onConfirm;

  @override
  State<JobStageMoveReasonPanel> createState() =>
      _JobStageMoveReasonPanelState();
}

class _JobStageMoveReasonPanelState extends State<JobStageMoveReasonPanel> {
  final TextEditingController _note = TextEditingController();
  JobStageMoveReasonCode? _code;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _confirm() {
    final code = _code;
    if (code == null || widget.busy) return;
    widget.onConfirm(JobStageMoveReason(code, note: _note.text));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.8,
    );
    final from = widget.fromStage;
    final to = widget.toStage;
    final title = jobStageMoveTitle(widget.kind, widget.statusName);

    return Column(
      key: const ValueKey('job-stage-move-reason-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (from != null && to != null && from != to)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Semantics(
              label: 'De ${from.label} a ${to.label}',
              excludeSemantics: true,
              child: Row(
                children: [
                  Text(from.label, style: theme.textTheme.bodyMedium),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.arrow_forward_rounded,
                        size: 16, color: scheme.onSurfaceVariant),
                  ),
                  Flexible(
                    child: Text(
                      to.label,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Semantics(
            header: true,
            child: Text('MOTIVO', style: labelStyle),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final code in JobStageMoveReasonCode.forKind(widget.kind))
              ChoiceChip(
                key: ValueKey('job-stage-move-reason-${code.code}'),
                label: Text(code.label),
                selected: _code == code,
                showCheckmark: false,
                // Elegido: relleno oscuro y texto claro, como en el lienzo;
                // se distingue por el relleno, no sólo por el tono.
                selectedColor: scheme.inverseSurface,
                labelStyle: TextStyle(
                  color: _code == code ? scheme.onInverseSurface : null,
                ),
                side: BorderSide(
                  color: _code == code
                      ? scheme.inverseSurface
                      : scheme.outlineVariant,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected:
                    widget.busy ? null : (_) => setState(() => _code = code),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('job-stage-move-reason-note'),
          controller: _note,
          enabled: !widget.busy,
          maxLength: 500,
          maxLines: 2,
          minLines: 1,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _confirm(),
          decoration: const InputDecoration(
            labelText: 'Nota',
            counterText: '',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('job-stage-move-reason-confirm'),
          onPressed: _code == null || widget.busy ? null : _confirm,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: widget.busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(title),
        ),
      ],
    );
  }
}
