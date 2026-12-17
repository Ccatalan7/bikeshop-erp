import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_count.dart';
import '../models/cash_count_copy.dart';

// Las piezas de la caja: las usan «Contar la caja», la página de la caja,
// «Disponible» y «Resultado del mes».

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Un renglón: qué es, sus datos y, a la derecha, una sola cosa.
class CashRow extends StatelessWidget {
  const CashRow({
    super.key,
    required this.icon,
    required this.line,
    required this.touch,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final CashLine line;
  final bool touch;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final facts = line.facts;
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AISurface.inset,
        vertical: touch ? 10 : 11,
      ),
      child: Row(
        children: [
          Icon(icon, size: 19, color: scheme.onSurfaceVariant),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: touch ? 15 : 14.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: [
                      for (final (index, fact) in facts.indexed) ...[
                        if (index > 0) const TextSpan(text: ' · '),
                        TextSpan(
                          text: fact,
                          // El monto manda; lo demás es su contexto.
                          style: fact.contains(r'$')
                              ? TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                )
                              : null,
                        ),
                      ],
                    ]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: _figures,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            trailing,
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

/// Un renglón: qué es, sus datos, y el monto en la misma línea que los demás.
class CashAmountRow extends StatelessWidget {
  const CashAmountRow({
    super.key,
    this.icon,
    required this.title,
    this.facts = const [],
    this.amount,
    this.trailing,
    this.arrow,
    this.reservesArrow = true,
    this.expanded,
    this.onTap,
    required this.touch,
    this.strong = false,
    this.signed = false,
    this.quietFacts = false,
    this.indent = 0,
  });

  final IconData? icon;
  final String title;
  final List<String> facts;
  final int? amount;
  final Widget? trailing;

  /// Con su + o su −: lo que le hizo a otra cifra.
  final bool signed;

  /// Los montos de los datos no compiten con el de la fila.
  final bool quietFacts;

  /// De otra fila que se abrió: parte donde parte su texto.
  final double indent;

  /// Lleva a otra parte, o abre algo aquí mismo. Sin ella se guarda su lugar:
  /// los montos quedan en una línea.
  final IconData? arrow;
  final bool reservesArrow;
  final bool? expanded;
  final VoidCallback? onTap;
  final bool touch;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(
        AISurface.inset + indent,
        touch ? 11 : 10,
        reservesArrow ? 10 : AISurface.inset,
        touch ? 11 : 10,
      ),
      child: Row(
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 19, color: scheme.onSurfaceVariant),
            const SizedBox(width: 13),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: touch ? 15 : 14.5,
                    height: 1.25,
                    fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: [
                      for (final (index, fact) in facts.indexed) ...[
                        if (index > 0) const TextSpan(text: ' · '),
                        TextSpan(
                          // El signo no se separa de su monto al bajar de línea.
                          text: fact.replaceAll('−', '−\u2060'),
                          style: fact.contains(r'$') && !quietFacts
                              ? TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                )
                              : null,
                        ),
                      ],
                    ]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: _figures,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (amount case final amount?) ...[
            const SizedBox(width: 12),
            Text(
              signed
                  ? cashSigned(amount)
                  : amount < 0
                      ? '−${cashMoney(-amount)}'
                      : cashMoney(amount),
              style: TextStyle(
                fontSize: 15,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
                letterSpacing: -0.2,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ],
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            trailing,
          ],
          if (reservesArrow)
            SizedBox(
              width: 24,
              child: arrow == null
                  ? null
                  : Align(
                      alignment: Alignment.centerRight,
                      child:
                          Icon(arrow, size: 18, color: scheme.onSurfaceVariant),
                    ),
            ),
        ],
      ),
    );
    if (onTap == null) return content;
    return Semantics(
      expanded: expanded,
      button: expanded == null ? true : null,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

/// `Anotado` en el mismo lugar y con el mismo ancho que tenía el botón. Otro
/// toque lo saca.
class CashDoneButton extends StatelessWidget {
  const CashDoneButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.touch,
    required this.onPressed,
  });

  final String label;
  final String semanticLabel;
  final bool touch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final ink = roles.brightness == Brightness.dark
        ? roles.success.accent
        : roles.success.onContainer;
    // Mide lo mismo que el botón que reemplaza: la fila no salta.
    final size = Size(
      MediaQuery.textScalerOf(context)
          .scale(AIRowButton.columnWidth)
          .clamp(AIRowButton.columnWidth, 168.0),
      touch ? 48 : 30,
    );
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      onTap: onPressed,
      excludeSemantics: true,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: ink,
          visualDensity: VisualDensity.standard,
          minimumSize: size,
          maximumSize: size,
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: aiButtonText(context, touch ? 13.5 : 13, FontWeight.w700),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check, size: 16),
              const SizedBox(width: 5),
              Text(label, maxLines: 1),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cuántos hay de un billete o una moneda: con − y +, o escribiéndolo. Las
/// flechas del teclado también suman y restan, y Enter pasa al que sigue.
class CashPieceRow extends StatefulWidget {
  const CashPieceRow({
    super.key,
    required this.piece,
    required this.count,
    required this.touch,
    required this.onChanged,
    required this.focusNode,
    this.onSubmitted,
    this.last = false,
    this.autofocus = false,
  });

  final int piece;
  final int count;
  final bool touch;
  final ValueChanged<int> onChanged;
  final FocusNode focusNode;
  final VoidCallback? onSubmitted;
  final bool last;

  /// Con teclado se cuenta escribiendo: el primero parte listo.
  final bool autofocus;

  @override
  State<CashPieceRow> createState() => _CashPieceRowState();
}

class _CashPieceRowState extends State<CashPieceRow> {
  late final TextEditingController _text =
      TextEditingController(text: _shown(widget.count));

  static String _shown(int count) => count == 0 ? '' : '$count';

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_selectAll);
  }

  @override
  void didUpdateWidget(CashPieceRow old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_selectAll);
      widget.focusNode.addListener(_selectAll);
    }
    if ((int.tryParse(_text.text) ?? 0) != widget.count) {
      _text.text = _shown(widget.count);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_selectAll);
    _text.dispose();
    super.dispose();
  }

  /// Al llegar con el teclado, escribir reemplaza.
  void _selectAll() {
    if (!widget.focusNode.hasFocus) return;
    _text.selection =
        TextSelection(baseOffset: 0, extentOffset: _text.text.length);
  }

  void _step(int by) => widget.onChanged(widget.count + by);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = widget.touch;
    final label = cashMoney(widget.piece);
    final subtotal = widget.piece * widget.count;
    final empty = widget.count == 0;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: touch ? 14 : AISurface.inset,
        vertical: touch ? 4 : 5.5,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: ExcludeSemantics(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: scheme.onSurface,
                  fontFeatures: _figures,
                ),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.remove,
            label: 'Uno menos de $label',
            touch: touch,
            onPressed: empty ? null : () => _step(-1),
          ),
          SizedBox(
            width: touch ? 52 : 56,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _step(1),
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _step(-1),
              },
              child: Semantics(
                label: 'Cuántos de $label',
                child: TextField(
                  key: ValueKey('cash-piece-${widget.piece}'),
                  controller: _text,
                  focusNode: widget.focusNode,
                  autofocus: widget.autofocus,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  textInputAction:
                      widget.last ? TextInputAction.done : TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: (text) =>
                      widget.onChanged(int.tryParse(text) ?? 0),
                  onSubmitted: (_) => widget.onSubmitted?.call(),
                  // El que sigue lo decide la página.
                  onEditingComplete: () {},
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: _figures,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '0',
                    hintStyle: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: VinabikeThemeRoles.of(context).faintForeground,
                    ),
                    filled: false,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: touch ? 11 : 7,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: BorderSide(color: scheme.primary, width: 1.6),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add,
            label: 'Uno más de $label',
            touch: touch,
            onPressed: () => _step(1),
          ),
          Expanded(
            child: Text(
              cashMoney(subtotal),
              textAlign: TextAlign.right,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: empty ? FontWeight.w500 : FontWeight.w600,
                color: empty
                    ? VinabikeThemeRoles.of(context).faintForeground
                    : scheme.onSurfaceVariant,
                fontFeatures: _figures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.touch,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool touch;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox(
        width: touch ? 48 : 36,
        height: touch ? 48 : 34,
        child: Padding(
          // Con el dedo el botón mide 48 aunque se vea más chico.
          padding: EdgeInsets.all(touch ? 2 : 0),
          child: Material(
            color: AIRowButton.fillOf(scheme),
            borderRadius: BorderRadius.circular(touch ? 12 : 10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              // Con Tab se pasa de un billete al otro, no por sus botones.
              canRequestFocus: false,
              onTap: onPressed,
              child: Icon(
                icon,
                size: 18,
                color: enabled
                    ? scheme.onSurface
                    : VinabikeThemeRoles.of(context).disabledForeground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un monto en pesos, con sus puntos mientras se escribe.
class CashAmountField extends StatefulWidget {
  const CashAmountField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onSubmitted,
    this.large = false,
    this.autofocus = false,
  });

  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  final VoidCallback? onSubmitted;

  /// El total de la caja, en grande.
  final bool large;
  final bool autofocus;

  @override
  State<CashAmountField> createState() => _CashAmountFieldState();
}

class _CashAmountFieldState extends State<CashAmountField> {
  late final TextEditingController _text =
      TextEditingController(text: _shown(widget.value));

  static String _shown(int? value) =>
      value == null ? '' : cashMoney(value).substring(1);

  static int? _read(String text) =>
      int.tryParse(text.replaceAll(RegExp('[^0-9]'), ''));

  @override
  void didUpdateWidget(CashAmountField old) {
    super.didUpdateWidget(old);
    if (_read(_text.text) != widget.value) _text.text = _shown(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = widget.large ? 34.0 : 16.0;
    final style = TextStyle(
      fontSize: size,
      fontWeight: widget.large ? FontWeight.w800 : FontWeight.w700,
      letterSpacing: widget.large ? -1 : -0.2,
      color: scheme.onSurface,
      fontFeatures: _figures,
    );
    return TextField(
      controller: _text,
      autofocus: widget.autofocus,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        LengthLimitingTextInputFormatter(11),
        const ClpAmountInputFormatter(),
      ],
      onChanged: (text) => widget.onChanged(_read(text)),
      onSubmitted: (_) => widget.onSubmitted?.call(),
      style: style,
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        prefixText: r'$',
        prefixStyle: style,
      ),
    );
  }
}

/// Una opción entre pocas. La elegida lleva también su marca.
class CashPick extends StatelessWidget {
  const CashPick({
    super.key,
    required this.label,
    required this.selected,
    required this.touch,
    required this.onPressed,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final bool touch;
  final VoidCallback onPressed;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: semanticLabel ?? label,
      onTap: onPressed,
      excludeSemantics: true,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? scheme.primaryContainer : scheme.surface,
          foregroundColor:
              selected ? scheme.onPrimaryContainer : scheme.onSurface,
          side: BorderSide(
            color: selected
                ? VinabikeThemeRoles.of(context).accentBorder
                : scheme.outlineVariant,
          ),
          visualDensity: VisualDensity.standard,
          minimumSize: Size(0, touch ? 48 : 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(touch ? 12 : 10),
          ),
          textStyle: aiButtonText(context, 13.5, FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check, size: 16),
              const SizedBox(width: 6),
            ],
            // Con letra grande no cabe en una línea.
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}

/// Cómo salió el conteo, sobre el color del marco de la app.
class CashResultCard extends StatelessWidget {
  const CashResultCard({
    super.key,
    required this.difference,
    required this.counted,
    required this.expected,
    this.onRecount,
  });

  final int difference;
  final int counted;
  final int expected;

  /// En el teléfono los billetes quedaron en el paso anterior.
  final VoidCallback? onRecount;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final dark = roles.brightness == Brightness.dark;
    final surface = dark ? shell.raised : shell.canvas;
    final muted = shell.mutedForeground;
    final state = CashState.of(difference);
    final even = state == CashState.even;
    final figure = even ? counted : difference.abs();
    final small = TextStyle(fontSize: 13, height: 1.3, color: muted);
    Widget pair(String label, int amount) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: small),
            const SizedBox(height: 1),
            Text(
              cashMoney(amount),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: shell.foreground,
                fontFeatures: _figures,
              ),
            ),
          ],
        );
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(17),
          border: dark ? Border.all(color: shell.edge) : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (even) ...[
                    Icon(Icons.check, size: 18, color: shell.positive),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                    child: Text(
                      cashStateLabel(state),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: even ? shell.positive : muted,
                      ),
                    ),
                  ),
                  if (onRecount != null)
                    AILink(
                      label: 'Contar de nuevo',
                      touch: true,
                      color: shell.foreground,
                      onPressed: onRecount,
                    )
                  else
                    const SizedBox(height: 32),
                ],
              ),
              _Figure(
                amount: figure,
                color: shell.foreground,
              ),
              if (!even) ...[
                Container(
                  height: 1,
                  margin: const EdgeInsets.fromLTRB(0, 12, 8, 12),
                  color: Color.lerp(surface, muted, 0.28),
                ),
                Wrap(
                  spacing: 34,
                  runSpacing: 8,
                  children: [
                    pair('Contado', counted),
                    pair('Debería haber', expected),
                  ],
                ),
              ] else if (difference != 0)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    '${cashMoney(difference.abs())} de redondeo',
                    style: small,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La cifra grande. Cuando algo se explica, baja a la vista en vez de saltar.
class _Figure extends StatelessWidget {
  const _Figure({required this.amount, required this.color});

  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: amount.toDouble()),
      duration: still ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Text(
          cashMoney(value.round()),
          semanticsLabel: cashMoney(amount),
          style: TextStyle(
            fontSize: 41,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.4,
            color: color,
            fontFeatures: _figures,
          ),
        ),
      ),
    );
  }
}

/// Algo que se abre ahí mismo, con su cuenta a la derecha.
class CashDisclosure extends StatelessWidget {
  const CashDisclosure({
    super.key,
    required this.icon,
    required this.title,
    required this.open,
    required this.onToggle,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? trailing;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset,
                vertical: 14,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 19, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (trailing case final text?)
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: _figures,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open)
          for (final child in children) ...[
            const AISurfaceRule.inner(indent: 32),
            child,
          ],
      ],
    );
  }
}
