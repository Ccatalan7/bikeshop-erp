import 'package:flutter/material.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';
import '../services/chat_review_service.dart';
import 'chat_review_parts.dart';

/// Lo que Claude hace solo, de a un tipo (20261231120000). Se toca rara vez:
/// parte cerrado en una línea, y si uno volvió a proponer hace poco, porque lo
/// deshicieron, se ve sólo ése.
///
/// Va donde se cambia el modo de Claude: los ajustes del asistente, en la
/// barra derecha, y la página `/taller/claude`, que arma lo suyo con
/// [ClaudeActsList].
class ClaudeActsSection extends StatelessWidget {
  const ClaudeActsSection({
    super.key,
    required this.acts,
    required this.isOn,
    required this.open,
    required this.onToggle,
    required this.onChanged,
    this.now,
    this.gutter = 16,
  });

  final List<ClaudeAct> acts;

  /// Si está prendido, con lo recién elegido mientras se guarda.
  final bool Function(ClaudeAct act) isOn;

  /// Nulo mientras nadie lo toque.
  final bool? open;
  final ValueChanged<bool> onToggle;

  /// Nulo si la cuenta no puede cambiarlo.
  final void Function(ClaudeAct act, bool on)? onChanged;
  final DateTime? now;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final open = this.open ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChatReviewToggle(
          toggleKey: claudeActsToggleKey,
          label: 'Hace solo',
          detail: claudeActsCount(acts, isOn),
          open: open,
          onToggle: () => onToggle(!open),
          gutter: gutter,
        ),
        ClaudeActsList(
          acts: open
              ? acts
              : this.open == null
                  ? claudeActsNews(acts, isOn, now ?? DateTime.now())
                  : const [],
          isOn: isOn,
          onChanged: onChanged,
          gutter: gutter,
        ),
      ],
    );
  }
}

/// La línea que abre lo que hace solo.
const claudeActsToggleKey = ValueKey<String>('claude-acts-toggle');

/// «4 de 6».
String claudeActsCount(
  List<ClaudeAct> acts,
  bool Function(ClaudeAct act) isOn,
) =>
    '${acts.where(isOn).length} de ${acts.length}';

/// Lo que volvió a proponer hace poco y nadie ha vuelto a prender.
List<ClaudeAct> claudeActsNews(
  List<ClaudeAct> acts,
  bool Function(ClaudeAct act) isOn,
  DateTime now,
) =>
    [
      for (final act in acts)
        if (!isOn(act) && act.justRested(now)) act,
    ];

/// Cada tipo: qué pasa en el chat, en qué queda el trabajo, cómo le ha ido y
/// su interruptor. Uno apagado sigue proponiendo, con su botón.
class ClaudeActsList extends StatelessWidget {
  const ClaudeActsList({
    super.key,
    required this.acts,
    required this.isOn,
    required this.onChanged,
    this.gutter = 16,
  });

  final List<ClaudeAct> acts;
  final bool Function(ClaudeAct act) isOn;
  final void Function(ClaudeAct act, bool on)? onChanged;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    if (acts.isEmpty) return const SizedBox.shrink();
    // Quién dejó así cada uno, si no fue quien mira.
    return ChangeMarksScope(
      kind: ChangeKind.setting,
      ids: [for (final act in acts) act.type.setting],
      version: '${acts.map((act) => act.on)}',
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final act in acts)
              _ActRow(
                act: act,
                on: isOn(act),
                wide: constraints.maxWidth >= 860,
                gutter: gutter,
                onChanged: onChanged == null
                    ? null
                    : (value) => onChanged!(act, value),
              ),
          ],
        ),
      ),
    );
  }
}

/// El ícono de cada tipo, en su tono; gris si está apagado. Es el mismo que
/// lleva en la lista lo que se registró por él.
IconData claudeActIcon(ClaudeActType type) => switch (type) {
      ClaudeActType.approval => Icons.thumb_up_alt_outlined,
      ClaudeActType.deadline => Icons.event_outlined,
      ClaudeActType.start => Icons.build_outlined,
      ClaudeActType.finish => Icons.check_circle_outline,
      ClaudeActType.readyButton => Icons.send_outlined,
      ClaudeActType.paidGone => Icons.point_of_sale_outlined,
      ClaudeActType.deliver => Icons.directions_bike_outlined,
    };

Color claudeActColor(BuildContext context, ClaudeActType type) {
  final roles = VinabikeThemeRoles.of(context);
  return switch (type) {
    ClaudeActType.approval || ClaudeActType.deliver => roles.avatarA,
    ClaudeActType.deadline => roles.avatarD,
    ClaudeActType.start => roles.avatarB,
    ClaudeActType.finish ||
    ClaudeActType.readyButton ||
    ClaudeActType.paidGone =>
      roles.avatarC,
  };
}

/// Cómo le ha ido. Prendido, cuántas veces y cuántas se deshicieron; apagado,
/// cuántas veces lo propuso y en cuántas la persona hizo justo eso.
String? claudeActRecord(ClaudeAct act, {required bool on}) {
  final times = act.recent.length;
  final undone = act.undone == 0
      ? null
      : '${act.undone} ${act.undone == 1 ? 'deshecha' : 'deshechas'}';
  if (!on) {
    return [
      act.rested ? 'Volvió a proponer' : 'Propone',
      if (act.rested && undone != null)
        undone
      else if (act.would > 0)
        '${act.wouldRight} de ${act.would} aceptadas',
    ].join(' · ');
  }
  if (times == 0) return null;
  return [
    if (times >= ClaudeAct.window)
      'Últimas ${ClaudeAct.window}'
    else
      '$times ${times == 1 ? 'vez' : 'veces'}',
    if (undone != null) undone,
  ].join(' · ');
}

class _ActRow extends StatelessWidget {
  const _ActRow({
    required this.act,
    required this.on,
    required this.wide,
    required this.gutter,
    required this.onChanged,
  });

  final ClaudeAct act;
  final bool on;
  final bool wide;
  final double gutter;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final faint = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final title = Text(
      act.type.label,
      style: TextStyle(
        fontSize: 14.5,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
    );
    final leaves = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.arrow_forward, size: 13, color: scheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            [act.type.leaves, if (act.type.issues != null) act.type.issues]
                .join(' · '),
            style: faint,
          ),
        ),
      ],
    );
    final says = claudeActRecord(act, on: on);
    final record = [
      if (says != null)
        Text(
          says,
          style: !on && act.rested
              ? faint.copyWith(
                  color: roles.warning.accent,
                  fontWeight: FontWeight.w600,
                )
              : faint,
        ),
      ChangeMark(
        recordId: act.type.setting,
        slot: 'value',
        fieldLabel: act.type.label,
        valueLabel: (_, value) => value == 'on' ? 'Lo hace solo' : 'Propone',
      ),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(
                claudeActIcon(act.type),
                size: 18,
                color: on
                    ? claudeActColor(context, act.type)
                    : roles.faintForeground,
              ),
            ),
          ),
          if (wide) ...[
            Expanded(flex: 5, child: title),
            Expanded(flex: 3, child: leaves),
            Expanded(
              flex: 4,
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: record,
              ),
            ),
          ] else
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [leaves, ...record],
                    ),
                  ],
                ),
              ),
            ),
          _ActSwitch(act: act, on: on, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ActSwitch extends StatelessWidget {
  const _ActSwitch({
    required this.act,
    required this.on,
    required this.onChanged,
  });

  final ClaudeAct act;
  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: act.type.label,
      child: SizedBox(
        width: 52,
        height: 48,
        child: Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            child: SizedBox(
              height: 40,
              child: Switch(
                key: ValueKey('claude-act-${act.type.code}'),
                value: on,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
