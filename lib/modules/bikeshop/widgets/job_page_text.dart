import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

// La letra de la página de un trabajo (R-375): la misma en cada una de sus partes.

/// Lo que espera a alguien.
Color jobPageWarnInk(BuildContext context) =>
    VinabikeThemeRoles.of(context).warning.onContainer;

TextStyle? jobPageQuiet(BuildContext context) => Theme.of(context)
    .textTheme
    .bodyMedium
    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// Lo que se lee primero en una fila. La letra del tema viene espaciada, y con
/// nombres de catálogo cada línea pedía otro renglón.
TextStyle? jobPageStrong(BuildContext context) => Theme.of(context)
    .textTheme
    .bodyLarge
    ?.copyWith(fontSize: 15.5, letterSpacing: 0, fontWeight: FontWeight.w600);

const jobPageFigures = [FontFeature.tabularFigures()];

/// El fondo de la línea abierta. En oscuro el de lo elegido es un gris que deja
/// las letras chicas sin contraste.
Color jobPageOpenFill(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark
      ? theme.colorScheme.surfaceContainerHigh
      : VinabikeThemeRoles.of(context).selectionContainer;
}

/// Cuánto demora algo en acomodarse. Nada, si la persona pidió menos movimiento.
Duration jobPagePace(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

/// Lo que se toca a la izquierda de una fila: la casilla de una línea, o el «+» de
/// lo que falta. Vacío donde no hay nada que elegir, para que los nombres queden
/// uno debajo del otro.
@immutable
class JobPageLead {
  const JobPageLead.box({required bool this.isIn, this.onTap})
      : isEmpty = false,
        isBusy = false;
  const JobPageLead.add({this.onTap, this.isBusy = false})
      : isEmpty = false,
        isIn = null;
  const JobPageLead.empty()
      : isEmpty = true,
        isIn = null,
        isBusy = false,
        onTap = null;

  static const width = 32.0;

  final bool isEmpty;

  /// Marcada: va en el presupuesto. Nulo si no es una casilla.
  final bool? isIn;

  /// Va en camino.
  final bool isBusy;
  final VoidCallback? onTap;
}

/// Una fila con su nombre, su detalle y su monto. En el computador el detalle va
/// en su columna; en el teléfono, debajo.
class JobPageRow extends StatelessWidget {
  const JobPageRow({
    super.key,
    required this.inset,
    required this.wide,
    required this.name,
    this.detail,
    this.amount,
    this.adds = false,
    this.isQuiet = false,
    this.isOpen,
    this.lead,
    this.onTap,
  });

  final double inset;
  final bool wide;
  final String name;
  final InlineSpan? detail;
  final String? amount;

  /// Todavía no está en el trabajo: tocarla la agrega.
  final bool adds;

  /// No suma: espera, o nadie la ha agregado.
  final bool isQuiet;

  /// Nulo si tocarla no la abre.
  final bool? isOpen;

  /// Su casilla o su «+», en su propia columna.
  final JobPageLead? lead;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final strong = jobPageStrong(context)?.copyWith(
        color: isQuiet ? Theme.of(context).colorScheme.onSurfaceVariant : null);
    final title = Text(name, style: strong);
    final under = detail == null
        ? null
        : Text.rich(detail!, style: jobPageQuiet(context));
    final money = ConstrainedBox(
      // El mismo ancho en todas: el detalle queda en una sola línea hacia abajo.
      constraints: BoxConstraints(minWidth: wide ? 104 : 0),
      child: Text(
        amount ?? '',
        textAlign: TextAlign.end,
        style: strong?.copyWith(fontFeatures: jobPageFigures),
      ),
    );
    final row = InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: AnimatedPadding(
          duration: jobPagePace(context),
          curve: Curves.easeOut,
          padding: EdgeInsets.fromLTRB(
              inset + (lead == null ? 0 : JobPageLead.width), 10, inset, 10),
          child: wide
              ? Row(children: [
                  if (adds) _plus,
                  Expanded(flex: 5, child: title),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: under ?? const SizedBox.shrink()),
                  const SizedBox(width: 16),
                  money,
                ])
              : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (adds) _plus,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, if (under != null) under],
                    ),
                  ),
                  const SizedBox(width: 16),
                  money,
                ]),
        ),
      ),
    );
    return Stack(fit: StackFit.passthrough, children: [
      if (isOpen case final isOpen?)
        Semantics(button: true, expanded: isOpen, child: row)
      else
        row,
      // Toda la columna, de arriba abajo: son 48 de ancho en el teléfono.
      if (lead case final lead? when !lead.isEmpty)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: inset + JobPageLead.width,
          child: _lead(context, lead),
        ),
    ]);
  }

  Widget _lead(BuildContext context, JobPageLead lead) {
    final isIn = lead.isIn;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: isIn == null,
      checked: isIn,
      enabled: lead.onTap != null,
      label: isIn == null ? 'Agregar: $name' : name,
      child: InkWell(
        key: const ValueKey('job-page-lead'),
        onTap: lead.onTap,
        child: Padding(
          // En el teléfono va con el primer renglón.
          padding: EdgeInsets.only(left: inset, top: wide ? 0 : 10),
          child: Align(
            alignment: wide ? Alignment.centerLeft : Alignment.topLeft,
            child: SizedBox.square(
              dimension: 22,
              child: isIn != null
                  ? _box(scheme, isIn)
                  : lead.isBusy
                      ? const Padding(
                          padding: EdgeInsets.all(3),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const JobPagePlus(),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _box(ColorScheme scheme, bool isIn) => DecoratedBox(
        decoration: BoxDecoration(
          color: isIn ? scheme.primary : null,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
              width: 1.6, color: isIn ? scheme.primary : scheme.outline),
        ),
        child: isIn
            ? Icon(Icons.check_rounded, size: 17, color: scheme.onPrimary)
            : null,
      );

  static const _plus = SizedBox(
    width: JobPageLead.width,
    child: Align(alignment: Alignment.centerLeft, child: JobPagePlus()),
  );
}

/// El «+» de todo lo que se agrega: en la misma columna que las casillas.
class JobPagePlus extends StatelessWidget {
  const JobPagePlus({super.key});

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.add, size: 22, color: Theme.of(context).colorScheme.primary);
}

/// Una fila y, si está abierta, lo suyo debajo, con su propio fondo.
class JobPageOpened extends StatelessWidget {
  const JobPageOpened({super.key, required this.row, this.child});

  final Widget row;
  final Widget? child;

  @override
  Widget build(BuildContext context) => child == null
      ? row
      : Material(
          color: jobPageOpenFill(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [row, child!],
          ),
        );
}

/// Lo que se puede hacer con lo que está abierto, en palabras: `Quitar`,
/// `No hace falta`.
class JobPageAct extends StatelessWidget {
  const JobPageAct(
    this.label, {
    super.key,
    required this.onPressed,
    this.color,
    this.isLast = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color ?? theme.colorScheme.onSurfaceVariant,
        minimumSize: const Size(48, 48),
        // El texto queda en la línea de lo de arriba, o de los que van debajo.
        padding: EdgeInsets.only(right: isLast ? 0 : 18),
        alignment: isLast ? Alignment.centerRight : Alignment.centerLeft,
        textStyle:
            theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
  }
}
