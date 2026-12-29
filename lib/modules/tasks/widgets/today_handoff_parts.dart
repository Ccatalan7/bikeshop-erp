import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';

// Las piezas de pasar pendientes: a quién, qué se elige, la nota y en qué quedó.
// Con el dedo todo mide 48 de alto; en el computador, menos.

bool todayTouch(BuildContext context) => MediaQuery.sizeOf(context).width < 900;

/// Una opción entre pocas, a la vista: a quién o qué día.
class TodayChoice extends StatelessWidget {
  const TodayChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail,
  });

  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = todayTouch(context);
    final ink = onTap == null ? roles.disabledForeground : scheme.onSurface;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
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
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: detail == null
                  ? touch
                      ? 48
                      : 36
                  : touch
                      ? 52
                      : 46,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: detail == null ? 14 : 12,
                vertical: 6,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.3,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  if (detail case final detail?)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.4,
                        height: 1.3,
                        color: onTap == null
                            ? roles.disabledForeground
                            : scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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

/// El botón de abajo: dice cuántas y a quién.
class TodayBigButton extends StatelessWidget {
  const TodayBigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.quiet = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  /// Sale de aquí, no pasa nada.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = todayTouch(context);
    final fill = quiet ? AIRowButton.fillOf(scheme) : scheme.onSurface;
    final ink = quiet ? scheme.onSurface : scheme.surface;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: ink,
        disabledBackgroundColor: busy ? fill : scheme.surfaceContainerHighest,
        disabledForegroundColor: busy ? ink : roles.disabledForeground,
        elevation: 0,
        shadowColor: Colors.transparent,
        visualDensity: VisualDensity.standard,
        minimumSize: Size.fromHeight(touch ? 52 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: aiButtonText(context, touch ? 16 : 14.8, FontWeight.w700),
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: roles.focusRing, width: 2)
              : null,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AIButtonBody(label: label, busy: busy, color: ink),
      ),
    );
  }
}

/// La casilla de una fila. Sólo se dibuja: la toca la fila.
class TodayCheck extends StatelessWidget {
  const TodayCheck({super.key, required this.on, this.enabled = true});

  final bool on;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final off = VinabikeThemeRoles.of(context).disabledForeground;
    return AnimatedContainer(
      duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
          ? Duration.zero
          : const Duration(milliseconds: 120),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: on ? scheme.onSurface : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: on
            ? null
            : Border.all(color: enabled ? scheme.outline : off, width: 1.8),
      ),
      child: on ? Icon(Icons.check, size: 17, color: scheme.surface) : null,
    );
  }
}

/// Lo que quien se va sabe y quien sigue no.
class TodayNoteField extends StatelessWidget {
  const TodayNoteField({
    super.key,
    required this.controller,
    required this.about,
    this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;

  /// De qué cosa es, para quien no la ve.
  final String about;
  final FocusNode? focusNode;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = todayTouch(context);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: color, width: width),
        );
    return Semantics(
      label: 'Nota de $about',
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        maxLength: 300,
        minLines: 1,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => onSubmitted?.call(),
        style: TextStyle(fontSize: 14.3, height: 1.35, color: scheme.onSurface),
        decoration: InputDecoration(
          hintText: 'Qué falta, dónde quedó',
          hintStyle: TextStyle(color: scheme.onSurfaceVariant),
          counterText: '',
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerLow,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: touch ? 13.5 : 10,
          ),
          border: border(scheme.outlineVariant, 1),
          enabledBorder: border(scheme.outlineVariant, 1),
          focusedBorder: border(scheme.onSurface, 1.5),
        ),
      ),
    );
  }
}

/// La nota que va con una fila: su ícono y lo que dice. Sin caja, que ya va
/// dentro de una.
class TodayNote extends StatelessWidget {
  const TodayNote(this.text, {super.key, this.foreground});

  final String text;

  /// Sobre una superficie que no es la de la página.
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ink = foreground ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(Icons.sticky_note_2_outlined, size: 16, color: ink),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.8,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ),
      ],
    );
  }
}

/// En qué quedó un traspaso, con «Deshacer».
class TodayReceipt extends StatelessWidget {
  const TodayReceipt({
    super.key,
    required this.title,
    required this.detail,
    this.problems = const [],
    this.busy = false,
    this.onUndo,
  });

  final String title;
  final String detail;

  /// Lo que no quedó y por qué, un renglón cada una.
  final List<String> problems;
  final bool busy;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final touch = todayTouch(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(AISurface.inset, 10, 8, 10),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(Icons.check, size: 23, color: tone.accent),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                for (final line in [detail, ...problems])
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 13.3,
                      height: 1.4,
                      color: tone.onContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (onUndo != null)
            AILink(
              label: 'Deshacer',
              touch: touch,
              color: tone.onContainer,
              onPressed: busy ? null : onUndo,
            ),
        ]),
      ),
    );
  }
}
