import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import 'agent_today_card.dart' show agentTodayButtonWidth;
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

// Las piezas con que se arma la ficha de una cosa de «Hoy». Todas parten y
// terminan en el margen de [AISurface].
//
// La ficha tiene un solo botón, el de abajo (dueño, 2026-12-29: «que esté a la
// vista lo que precisamente tiene que estar a la vista»). Lo demás son
// renglones: el que se abre, el que lleva a otra parte y el que se marca lo
// dicen con la marca del final ([AgentTodaySheetMark]).

/// Una parte de la ficha, con su nombre arriba y su cuenta a la derecha.
class AgentTodaySheetCard extends StatelessWidget {
  const AgentTodaySheetCard({
    super.key,
    this.title,
    this.trailing,
    this.urgent = false,
    this.marks = false,
    required this.children,
  });

  final String? title;
  final String? trailing;

  /// El nombre avisa: hay algo que mirar antes de seguir.
  final bool urgent;

  /// Alguno de sus renglones termina en una flecha o una casilla: los demás
  /// dejan libre esa franja, y las cifras terminan todas en la misma línea.
  final bool marks;

  /// Sus renglones. La línea entre uno y otro la pone la tarjeta.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w700,
      color: urgent ? agentTodayUrgentInk(context) : scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AISurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AISurface.inset, 13, AISurface.inset, 1),
                child: Row(children: [
                  Expanded(
                    child: Semantics(
                        header: true, child: Text(title, style: style)),
                  ),
                  if (trailing case final trailing?)
                    Text(
                      trailing,
                      style: style.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ]),
              ),
            _MarkColumn(
              isUsed: marks,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, child) in children.indexed) ...[
                    if (index > 0) const AISurfaceRule.inner(),
                    child,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarkColumn extends InheritedWidget {
  const _MarkColumn({required this.isUsed, required super.child});

  final bool isUsed;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MarkColumn>()?.isUsed ??
      false;

  @override
  bool updateShouldNotify(_MarkColumn old) => old.isUsed != isUsed;
}

/// Lo que termina un renglón que se toca: se abre ahí mismo, lleva a otra parte,
/// se suma, se marca o se copia. Nunca un botón: el botón de la ficha es uno
/// solo.
class AgentTodaySheetMark extends StatelessWidget {
  const AgentTodaySheetMark.opens({super.key, required bool isOpen})
      : _icon = isOpen ? Icons.expand_less : Icons.expand_more,
        _checked = null,
        _isBusy = false;
  const AgentTodaySheetMark.goes({super.key})
      : _icon = Icons.chevron_right,
        _checked = null,
        _isBusy = false;
  const AgentTodaySheetMark.adds({super.key})
      : _icon = Icons.add_circle_outline,
        _checked = null,
        _isBusy = false;

  /// Tocar el renglón copia su cifra.
  const AgentTodaySheetMark.copies({super.key, required bool isDone})
      : _icon = isDone ? Icons.check : Icons.copy_rounded,
        _checked = null,
        _isBusy = false;
  const AgentTodaySheetMark.check({super.key, required bool isOn})
      : _icon = null,
        _checked = isOn,
        _isBusy = false;
  const AgentTodaySheetMark.busy({super.key})
      : _icon = null,
        _checked = null,
        _isBusy = true;
  const AgentTodaySheetMark._none()
      : _icon = null,
        _checked = null,
        _isBusy = false;

  static const double width = 24;

  final IconData? _icon;
  final bool? _checked;
  final bool _isBusy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: switch ((_icon, _checked)) {
        (final icon?, _) => Align(
            alignment: Alignment.centerRight,
            child: Icon(
              icon,
              // El de copiar es más lleno que una flecha: del mismo alto, pesa más
              // que la cifra que acompaña.
              size: icon == Icons.copy_rounded ? 17 : 22,
              color: scheme.onSurfaceVariant,
            ),
          ),
        (_, final isOn?) => Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: isOn ? scheme.onSurface : null,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  width: 1.8,
                  color: isOn ? scheme.onSurface : scheme.outline,
                ),
              ),
              child: isOn
                  ? Icon(Icons.check, size: 15, color: scheme.surface)
                  : null,
            ),
          ),
        _ when _isBusy => const Align(
            alignment: Alignment.centerRight,
            child: SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        _ => null,
      },
    );
  }
}

/// La tinta de lo que apura: la misma en la lista y en la ficha.
Color agentTodayUrgentInk(BuildContext context) {
  final urgent = VinabikeThemeRoles.of(context).warning;
  return Theme.of(context).brightness == Brightness.dark
      ? urgent.accent
      : urgent.onContainer;
}

/// Un renglón de una tarjeta: qué es, su detalle, y a la derecha una cifra o un
/// solo botón.
class AgentTodaySheetRow extends StatelessWidget {
  const AgentTodaySheetRow({
    super.key,
    required this.title,
    this.detail,
    this.leading,
    this.value,
    this.valueDetail,
    this.trailing,
    this.onTap,
    this.selected,
    this.isOpen,
    this.isDatum,
    this.titleLines,
    this.detailLines,
    this.quiet = false,
    this.urgent = false,
    this.warns = false,
  });

  final String title;
  final String? detail;
  final Widget? leading;

  /// La cifra o el estado de la derecha, y debajo otra que la acompaña.
  final String? value;
  final String? valueDetail;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Es una opción: elegida o no. Nulo si no se elige.
  final bool? selected;

  /// Se abre ahí mismo: abierto o no. Nulo si no se abre.
  final bool? isOpen;

  /// «Último pago · $150.000»: se lee la cifra, y su nombre va callado. Nulo: lo
  /// es si no trae nada más que su nombre y su cifra.
  final bool? isDatum;

  /// En cuántos renglones se cortan el título y el detalle. Nulo: van enteros.
  final int? titleLines;
  final int? detailLines;

  /// Lo que todavía no pasa, o pesa menos.
  final bool quiet;

  /// El detalle es lo que apura.
  final bool urgent;

  /// El renglón entero avisa: hay algo que mirar antes de seguir.
  final bool warns;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final isDatum =
        this.isDatum ?? (value != null && detail == null && leading == null);
    final trailing = this.trailing ??
        (_MarkColumn.of(context) ? const AgentTodaySheetMark._none() : null);
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AISurface.inset,
        vertical: touch ? 10 : 9,
      ),
      child: Row(children: [
        if (selected case final selected?) ...[
          _Dot(selected: selected),
          const SizedBox(width: 12),
        ],
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: titleLines,
                overflow: titleLines == null ? null : TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.3,
                  fontWeight: warns
                      ? FontWeight.w600
                      : quiet || isDatum
                          ? FontWeight.w400
                          : FontWeight.w500,
                  color: warns
                      ? agentTodayUrgentInk(context)
                      : quiet || isDatum
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                ),
              ),
              if (detail case final detail?)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    detail,
                    maxLines: detailLines,
                    overflow:
                        detailLines == null ? null : TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: urgent ? FontWeight.w600 : FontWeight.w400,
                      color: urgent
                          ? agentTodayUrgentInk(context)
                          : scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (value case final value?) ...[
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: quiet || selected != null
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (valueDetail case final detail?)
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
        if (trailing != null) ...[
          SizedBox(width: trailing is AgentTodaySheetMark ? 4 : 12),
          trailing,
        ],
      ]),
    );
    final sized = ConstrainedBox(
      constraints: BoxConstraints(minHeight: touch ? 48 : 42),
      child: Align(alignment: Alignment.centerLeft, child: row),
    );
    if (onTap == null) return sized;
    return Semantics(
      button: selected == null,
      inMutuallyExclusiveGroup: selected != null ? true : null,
      checked: selected,
      expanded: isOpen,
      child: InkWell(onTap: onTap, child: sized),
    );
  }
}

/// Un renglón que se abre ahí mismo: cerrado dice lo justo y el resto queda a un
/// toque, sin salir de la ficha.
class AgentTodaySheetFold extends StatelessWidget {
  const AgentTodaySheetFold({
    super.key,
    required this.title,
    required this.isOpen,
    required this.onTap,
    required this.child,
    this.detail,
    this.leading,
    this.value,
    this.valueDetail,
    this.isDatum,
    this.urgent = false,
    this.warns = false,
  });

  final String title;
  final String? detail;
  final Widget? leading;
  final String? value;
  final String? valueDetail;
  final bool? isDatum;
  final bool urgent;
  final bool warns;
  final bool isOpen;
  final VoidCallback onTap;

  /// Lo que se ve al abrirlo. Trae su propio margen.
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AgentTodaySheetRow(
            title: title,
            detail: detail,
            leading: leading,
            value: value,
            valueDetail: valueDetail,
            isDatum: isDatum,
            urgent: urgent,
            warns: warns,
            isOpen: isOpen,
            trailing: AgentTodaySheetMark.opens(isOpen: isOpen),
            onTap: onTap,
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: isOpen ? child : const SizedBox(width: double.infinity),
          ),
        ],
      );
}

/// Un renglón que se marca o se desmarca entero.
class AgentTodaySheetCheck extends StatelessWidget {
  const AgentTodaySheetCheck({
    super.key,
    required this.title,
    required this.isOn,
    required this.onTap,
    this.detail,
    this.leading,
    this.value,
  });

  final String title;
  final String? detail;
  final Widget? leading;
  final String? value;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        checked: isOn,
        child: AgentTodaySheetRow(
          title: title,
          detail: detail,
          leading: leading,
          value: value,
          isDatum: false,
          trailing: AgentTodaySheetMark.check(isOn: isOn),
          onTap: onTap,
        ),
      );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          width: selected ? 6 : 2,
          color: selected ? scheme.onSurface : scheme.outline,
        ),
      ),
    );
  }
}

/// El botón de un renglón de la ficha. Marcado, queda con borde y dice en qué
/// quedó.
class AgentTodaySheetButton extends StatelessWidget {
  const AgentTodaySheetButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.on = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool on;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final button = AIRowButton(
      label: label,
      busy: busy,
      touch: touch,
      width: agentTodayButtonWidth(touch: touch),
      background: on ? scheme.surface : null,
      semanticLabel: semanticLabel ?? label,
      onPressed: onPressed,
    );
    if (!on) return button;
    return Semantics(
      selected: true,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(touch ? 11 : 10),
            side: BorderSide(color: scheme.onSurface, width: 1.5),
          ),
        ),
        child: button,
      ),
    );
  }
}

/// Una opción entre pocas, a la vista.
class AgentTodaySheetChip extends StatelessWidget {
  const AgentTodaySheetChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.surfaceContainerHigh : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.onSurface : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: touch ? 48 : 38),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: onTap == null
                      ? VinabikeThemeRoles.of(context).disabledForeground
                      : scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una parte que todavía viene en camino.
class AgentTodaySheetLoading extends StatelessWidget {
  const AgentTodaySheetLoading({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 22),
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
}
