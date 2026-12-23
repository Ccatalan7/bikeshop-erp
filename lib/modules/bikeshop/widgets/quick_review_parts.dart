import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/quick_review_sheet.dart';
import '../services/quick_review_controller.dart';
import 'quick_review_bike.dart';

/// Una sola lista de preguntas y de respuestas. Sólo cambia la navegación
/// entre la ficha del mesón y el acordeón del teléfono.
class QuickReviewParts extends StatefulWidget {
  const QuickReviewParts(
      {super.key, required this.review, required this.desktop});
  final QuickReviewController review;
  final bool desktop;

  @override
  State<QuickReviewParts> createState() => _QuickReviewPartsState();
}

class _QuickReviewPartsState extends State<QuickReviewParts> {
  final _tabs = <String, FocusNode>{};
  final _sections = <String, GlobalKey>{};
  QuickReviewController get review => widget.review;
  ColorScheme get colors => Theme.of(context).colorScheme;
  VinabikeThemeRoles get roles => VinabikeThemeRoles.of(context);

  /// El último gesto fue con el mouse o el dedo. Responder mueve el foco a la
  /// parte que sigue, y su recuadro sólo le sirve a quien usa el teclado.
  bool _pointer = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    if (_pointer && mounted) setState(() => _pointer = false);
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    for (final node in _tabs.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _reveal(String? key, {bool focus = false}) {
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || key != review.active) return;
      if (widget.desktop && focus) _tabs[key]?.requestFocus();
      final target = _sections[key]?.currentContext;
      if (target != null && !widget.desktop) {
        Scrollable.ensureVisible(target,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        Scrollable.ensureVisible(target,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
      }
    });
  }

  void _select(String? key) {
    review.select(key);
    _reveal(key, focus: true);
  }

  KeyEventResult _move(KeyEvent event, String k) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = review.keys;
    final index = keys.indexOf(k);
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => index - 1,
      LogicalKeyboardKey.arrowDown => index + 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => keys.length - 1,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    _select(keys[next % keys.length]);
    return KeyEventResult.handled;
  }

  Widget _status(String k) {
    final done = review.sheet.done(k);
    final open = !widget.desktop && review.active == k;
    // Con la parte abierta en el teléfono, sus respuestas están debajo: el
    // resumen de los dos lados no se repite arriba.
    final summary = done && open && quickReviewParts[k]!.paired
        ? 'Anotado'
        : review.sheet.summary(k);
    final partial = !done && (open || summary != 'Falta revisar');
    return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (done || partial) ...[
            Icon(done ? Icons.check_circle_outline : Icons.schedule,
                size: 16,
                color: done ? roles.success.accent : roles.warning.accent),
            const SizedBox(width: 5),
          ],
          Flexible(
              child: Text(summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: widget.desktop ? TextAlign.start : TextAlign.end,
                  // En dos renglones, el visto sigue pegado al texto.
                  textWidthBasis: TextWidthBasis.longestLine,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: done
                          ? colors.onSurface
                          : partial
                              ? roles.warning.accent
                              : colors.onSurfaceVariant))),
        ]);
  }

  Widget _tab(String k) {
    final part = quickReviewParts[k]!;
    final selected = review.active == k;
    final focusable = (review.active ?? review.keys.first) == k;
    final node =
        _tabs.putIfAbsent(k, () => FocusNode(debugLabel: 'Revisión · $k'));
    void choose() => _select(k);
    return Focus(
      includeSemantics: false,
      canRequestFocus: false,
      skipTraversal: true,
      descendantsAreTraversable: focusable,
      onKeyEvent: (_, event) => _move(event, k),
      child: Semantics(
        key: ValueKey('quick-tab-$k'),
        container: true,
        excludeSemantics: true,
        role: SemanticsRole.tab,
        selected: selected,
        focusable: true,
        focused: node.hasFocus,
        label: '${part.name} · ${review.sheet.summary(k)}',
        onTap: choose,
        child: Material(
          color: selected ? colors.surface : colors.surfaceContainerLow,
          child: InkWell(
            focusNode: node,
            canRequestFocus: true,
            onFocusChange: (_) {
              if (mounted) setState(() {});
            },
            onTap: choose,
            focusColor:
                _pointer ? Colors.transparent : roles.selectionContainer,
            child: Container(
              constraints: const BoxConstraints(minHeight: 66),
              decoration: BoxDecoration(
                  border: node.hasFocus && !_pointer
                      ? Border.all(color: roles.focusRing, width: 2)
                      : selected
                          ? Border(
                              top: BorderSide(color: roles.hairline),
                              bottom: BorderSide(color: roles.hairline))
                          : Border(
                              right: BorderSide(color: colors.outlineVariant))),
              alignment: Alignment.centerLeft,
              child: Stack(alignment: Alignment.centerLeft, children: [
                if (selected)
                  Positioned(
                      left: 0,
                      top: 8,
                      bottom: 8,
                      child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(4))))),
                Padding(
                    padding: const EdgeInsets.fromLTRB(20, 11, 12, 11),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          QuickReviewGlyph(k),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(part.name,
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 2),
                                _status(k),
                              ])),
                        ])),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(QuickReviewPart part, String code, String side,
      {bool small = false}) {
    final k = part.key;
    final both = side == 'both';
    final text = both ? part.pair! : part.options[code]!;
    final selected = both
        ? review.sheet.bothGood(k)
        : review.sheet.marks(k, side).contains(code);
    final enabled = !review.quoting && review.sheet.canToggle(k, code, side);
    final label = [
      text,
      part.name,
      if (!both && part.paired) part.sides[side == 'front' ? 0 : 1]
    ].join(' · ');
    final ink = selected
        ? colors.surface
        : enabled
            ? colors.onSurface
            : roles.disabledForeground;
    TextStyle style(double size) => TextStyle(
        fontSize: size, fontWeight: FontWeight.w700, height: 1.18, color: ink);
    final radius = BorderRadius.circular(10);
    return Semantics(
      key: ValueKey('quick-answer-$k-$side-$code'),
      label: label,
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.onSurface : colors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
                color: selected ? colors.onSurface : colors.outlineVariant)),
        child: InkWell(
          borderRadius: radius,
          focusColor: roles.focusRing.withValues(alpha: .32),
          onTap: !enabled
              ? null
              : () {
                  review.mark(k, code, side, desktop: widget.desktop);
                  if (review.active != k) _reveal(review.active, focus: true);
                },
          child: ExcludeSemantics(
            child: Stack(children: [
              Container(
                constraints: BoxConstraints(minHeight: small ? 50 : 52),
                alignment: Alignment.center,
                // Dos palabras se acomodan en dos renglones antes de rozar el
                // borde; una sola no se puede cortar.
                padding: EdgeInsets.symmetric(
                    horizontal: !small
                        ? 14
                        : text.contains(' ')
                            ? 8
                            : 3,
                    vertical: small ? 5 : 8),
                child: small
                    ? Text(text, textAlign: TextAlign.center, style: style(13))
                    : Row(children: [
                        Expanded(child: Text(text, style: style(15))),
                        const SizedBox(width: 6),
                        Icon(
                            selected
                                ? Icons.check_rounded
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: selected ? ink : colors.onSurfaceVariant),
                      ]),
              ),
              // En la esquina: marcar una falla no mueve su texto.
              if (small && selected)
                Positioned(
                    top: 3,
                    right: 4,
                    child: Icon(Icons.check_rounded, size: 13, color: ink)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _options(QuickReviewPart part, String side) {
    final codes = part.options.keys.toList();
    if (widget.desktop || !part.paired) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final code in codes) ...[
          if (code != codes.first) const SizedBox(height: 8),
          _choice(part, code, side),
        ]
      ]);
    }
    return LayoutBuilder(builder: (context, limits) {
      final compact = limits.maxWidth / codes.length <
          MediaQuery.textScalerOf(context).scale(76);
      final count = !compact
          ? codes.length
          : codes.length > 4
              ? 3
              : 2;
      return Wrap(spacing: 6, runSpacing: 6, children: [
        for (final code in codes)
          SizedBox(
              width: (limits.maxWidth - (count - 1) * 6) / count,
              child: _choice(part, code, side, small: true)),
      ]);
    });
  }

  Widget _side(QuickReviewPart part, int i) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (widget.desktop) const Expanded(child: Divider(endIndent: 8)),
          Text(part.sides[i],
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant)),
          const Expanded(child: Divider(indent: 8)),
        ]),
        const SizedBox(height: 6),
        _options(part, i == 0 ? 'front' : 'rear'),
      ]);

  // Los números de la cadena son los que marca el medidor.
  Widget _gauge() => Text('LECTURA DEL MEDIDOR',
      semanticsLabel: 'Lectura del medidor',
      style: TextStyle(
          fontSize: 11.5,
          letterSpacing: 1.3,
          fontWeight: FontWeight.w800,
          color: colors.onSurfaceVariant));

  Widget _answers(String k) {
    final part = quickReviewParts[k]!;
    if (!part.paired) return _options(part, '');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _choice(part, part.good!, 'both'),
      const SizedBox(height: 12),
      if (widget.desktop)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _side(part, 0)),
          const SizedBox(width: 14),
          Expanded(child: _side(part, 1)),
        ])
      else ...[_side(part, 0), const SizedBox(height: 10), _side(part, 1)],
    ]);
  }

  Widget _recapRow(String k) => InkWell(
        key: ValueKey('quick-recap-$k'),
        onTap: () => _select(k),
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline))),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            QuickReviewGlyph(k),
            const SizedBox(width: 8),
            Expanded(
                flex: 4,
                child: Text(quickReviewParts[k]!.name,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Expanded(flex: 6, child: Text(review.sheet.summary(k))),
            const Icon(Icons.chevron_right, size: 18),
          ]),
        ),
      );

  Widget _desktop() {
    final active = review.active;
    return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          flex: 3,
          child: Semantics(
            role: SemanticsRole.tabBar,
            container: true,
            explicitChildNodes: true,
            label: 'Partes',
            child: ColoredBox(
                color: colors.surfaceContainerLow,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final key in review.keys) _tab(key),
                    // La línea entre las dos columnas llega hasta abajo.
                    Expanded(
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                border: Border(
                                    right: BorderSide(
                                        color: colors.outlineVariant))))),
                  ],
                )),
          )),
      Expanded(
          flex: 7,
          child: Semantics(
            role: SemanticsRole.tabPanel,
            container: true,
            explicitChildNodes: true,
            label: active == null ? 'Resumen' : quickReviewParts[active]!.name,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      if (active != null)
                        QuickReviewGlyph(active, size: 26)
                      else if (review.missing == 0)
                        Icon(Icons.check_circle_outline,
                            color: roles.success.accent),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(
                              active == null
                                  ? (review.missing == 0
                                      ? 'Revisión lista'
                                      : 'Resumen')
                                  : quickReviewParts[active]!.name,
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w800))),
                      if (active == 'chain') Flexible(child: _gauge()),
                    ]),
                    const SizedBox(height: 14),
                    if (active != null)
                      _answers(active)
                    else
                      for (final k in review.keys) _recapRow(k),
                  ],
                )),
          )),
    ]));
  }

  Widget _phoneSection(String k) {
    final open = review.active == k;
    return Material(
      key: _sections.putIfAbsent(k, GlobalKey.new),
      color: open ? colors.surfaceContainerLow : colors.surface,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Divider(height: 1, color: roles.hairline),
        Semantics(
            expanded: open,
            child: InkWell(
              key: ValueKey('quick-section-$k'),
              onTap: () => _select(open ? null : k),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(children: [
                  QuickReviewGlyph(k),
                  const SizedBox(width: 12),
                  Text(quickReviewParts[k]!.name,
                      style: TextStyle(
                          fontSize: open ? 16 : 15,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Align(
                          alignment: Alignment.centerRight, child: _status(k))),
                  const SizedBox(width: 5),
                  Icon(open ? Icons.expand_less : Icons.expand_more, size: 19),
                ]),
              ),
            )),
        if (open)
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (k == 'chain')
                    Padding(
                        padding: const EdgeInsets.fromLTRB(2, 0, 2, 9),
                        child: _gauge()),
                  _answers(k),
                ],
              )),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _pointer = true,
        child: widget.desktop
            ? _desktop()
            : Column(children: [for (final k in review.keys) _phoneSection(k)]),
      );
}
