import 'package:flutter/material.dart';

/// La letra de los botones del asistente. Un `TextStyle` suelto en
/// `styleFrom` pierde la fuente del tema: se parte de la de los botones.
TextStyle? aiButtonText(BuildContext context, double size, FontWeight weight) =>
    Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(fontSize: size, fontWeight: weight, letterSpacing: 0);

/// El botón al final de un renglón: el paso que sigue, en «Hoy» y en las
/// tarjetas del chat.
class AIRowButton extends StatelessWidget {
  const AIRowButton({
    super.key,
    required this.label,
    required this.busy,
    required this.touch,
    required this.semanticLabel,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final bool touch;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = busy ? null : onPressed;
    return Semantics(
      container: true,
      button: true,
      enabled: !busy,
      label: semanticLabel,
      onTap: action,
      excludeSemantics: true,
      child: OutlinedButton(
        onPressed: action,
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outlineVariant),
          minimumSize: Size(0, touch ? 48 : 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.symmetric(horizontal: touch ? 16 : 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(touch ? 12 : 10),
          ),
          textStyle: aiButtonText(context, touch ? 14 : 13, FontWeight.w700),
        ),
        child: AIButtonBody(label: label, busy: busy, color: scheme.onSurface),
      ),
    );
  }
}

/// El texto se queda en su sitio mientras corre: la fila no salta.
class AIButtonBody extends StatelessWidget {
  const AIButtonBody({
    super.key,
    required this.label,
    required this.busy,
    required this.color,
  });

  final String label;
  final bool busy;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(opacity: busy ? 0 : 1, child: Text(label, maxLines: 1)),
        if (busy)
          SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
      ],
    );
  }
}
