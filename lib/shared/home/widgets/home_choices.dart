import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../home_range.dart';
import 'home_ui.dart';

/// El botón chico de un selector: «Últimos 6 meses ▾», «Efectivo ▾».
class HomeChoiceButton extends StatelessWidget {
  const HomeChoiceButton({
    super.key,
    required this.label,
    required this.semanticsLabel,
    required this.onPressed,
    this.icon,
    this.accent = false,
    this.compact = false,
  });

  final String label;
  final String semanticsLabel;
  final ValueChanged<BuildContext> onPressed;
  final IconData? icon;

  /// El del tramo va teñido del acento; el de la base, neutro.
  final bool accent;

  /// En el encabezado del gráfico del teléfono: más chico, sin borde.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final foreground = accent ? scheme.primary : scheme.onSurface;
    final background = accent
        ? roles.selectionContainer
        : compact
            ? Colors.transparent
            : scheme.surface;
    // El contexto del botón ubica el panel bajo él; la acción de la
    // semántica lo necesita igual que el toque.
    return Builder(builder: (buttonContext) {
      return Semantics(
        button: true,
        label: semanticsLabel,
        excludeSemantics: true,
        onTap: () => onPressed(buttonContext),
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(compact ? 10 : 9),
            side: accent || compact
                ? BorderSide.none
                : BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPressed(buttonContext),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: compact ? 32 : 34,
                minWidth: 48,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 11),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 15, color: foreground),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: foreground,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(width: compact ? 2 : 4),
                    Icon(Icons.keyboard_arrow_down_rounded,
                        size: compact ? 15 : 16, color: foreground),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Abre [child] como panel junto a [anchorContext] en escritorio, o como hoja
/// desde abajo en el teléfono.
Future<T?> showHomePanel<T>({
  required BuildContext anchorContext,
  required bool phone,
  required WidgetBuilder builder,
}) {
  if (phone) {
    final scheme = Theme.of(anchorContext).colorScheme;
    return showModalBottomSheet<T>(
      context: anchorContext,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: scheme.surface,
      barrierColor: scheme.scrim.withValues(alpha: 0.28),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: builder(context),
      ),
    );
  }
  final box = anchorContext.findRenderObject() as RenderBox?;
  final overlay =
      Overlay.of(anchorContext).context.findRenderObject() as RenderBox?;
  Rect? anchor;
  if (box != null && overlay != null && box.hasSize) {
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    anchor = topLeft & box.size;
  }
  return showGeneralDialog<T>(
    context: anchorContext,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    // Un panel bajo su botón no oscurece la pantalla: es un menú.
    barrierColor: Colors.transparent,
    transitionDuration: MediaQuery.disableAnimationsOf(anchorContext)
        ? Duration.zero
        : const Duration(milliseconds: 140),
    pageBuilder: (context, _, __) {
      final theme = Theme.of(context);
      final roles = VinabikeThemeRoles.of(context);
      const radius = BorderRadius.all(Radius.circular(20));
      return CustomSingleChildLayout(
        delegate: _PanelLayout(anchor: anchor),
        // La sombra va en una caja con fondo: sin fondo, el desenfoque se ve
        // por dentro y tiñe de gris todo el panel (2026-12-18).
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: radius,
            border: Border.all(color: theme.colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: roles.shadow.withValues(alpha: 0.18),
                blurRadius: 40,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: builder(context),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
}

/// Ubica el panel bajo el botón, alineado a su borde derecho, con el alto que
/// mide: si no cabe abajo, sube lo justo.
class _PanelLayout extends SingleChildLayoutDelegate {
  const _PanelLayout({required this.anchor});

  final Rect? anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.min(372, constraints.maxWidth - 20),
      maxHeight: constraints.maxHeight - 24,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final anchor = this.anchor;
    if (anchor == null) {
      return Offset(
        (size.width - childSize.width) / 2,
        (size.height - childSize.height) / 2,
      );
    }
    final double left = (anchor.right - childSize.width)
        .clamp(10.0, math.max(10.0, size.width - childSize.width - 10))
        .toDouble();
    final double top = (anchor.bottom + 8)
        .clamp(10.0, math.max(10.0, size.height - childSize.height - 12))
        .toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _PanelLayout oldDelegate) =>
      oldDelegate.anchor != anchor;
}

class _PanelHead extends StatelessWidget {
  const _PanelHead({required this.title, this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      margin: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          if (onBack != null)
            IconButton(
              onPressed: onBack,
              tooltip: 'Volver a tramos',
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            tooltip: 'Cerrar',
            icon: const Icon(Icons.close_rounded, size: 20),
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          ),
        ],
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.title,
    required this.secondary,
    required this.selected,
    required this.onTap,
    this.inline = false,
  });

  final String title;
  final String secondary;
  final bool selected;
  final VoidCallback onTap;

  /// La fecha va a la derecha del nombre (tramos) o debajo (base contable).
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final ink = selected ? scheme.primary : scheme.onSurface;
    final secondaryText = Text(
      secondary,
      maxLines: inline ? 1 : 2,
      textAlign: inline ? TextAlign.right : TextAlign.left,
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: inline ? 12 : 13,
        color: roles.faintForeground,
        fontFeatures: homeTabular,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $secondary',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? roles.selectionContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: inline
                        ? Row(
                            children: [
                              // El nombre toma lo que la fecha no usa: partido
                              // en mitades, «Últimos 12 meses» saltaba de
                              // línea al marcarse.
                              Expanded(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              secondaryText,
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 3),
                              secondaryText,
                            ],
                          ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.check_rounded, size: 18, color: scheme.primary),
                  ] else if (inline)
                    // El lugar del visto queda reservado: las fechas de
                    // todas las filas terminan en la misma línea.
                    const SizedBox(width: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La estrella de una opción: la deja por defecto para esa persona, en todos
/// sus equipos. No cambia lo que se está mirando.
class _DefaultStar extends StatelessWidget {
  const _DefaultStar({
    required this.label,
    required this.marked,
    required this.onTap,
  });

  /// Lo que dice el lector de pantalla: «Efectivo como base por defecto».
  final String label;
  final bool marked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: marked,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: IconButton(
        onPressed: onTap,
        tooltip: 'Por defecto',
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: Icon(
          marked ? Icons.star_rounded : Icons.star_outline_rounded,
          size: 21,
          color: marked
              ? Theme.of(context).colorScheme.primary
              : VinabikeThemeRoles.of(context).faintForeground,
        ),
      ),
    );
  }
}

/// Bajo las opciones, qué quedó con la estrella: «★ Por defecto · Efectivo».
class _DefaultFoot extends StatelessWidget {
  const _DefaultFoot({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 2),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(Icons.star_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'Por defecto · $label',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// La base contable, cada una con su estrella.
class HomeBasisOptions extends StatefulWidget {
  const HomeBasisOptions({
    super.key,
    required this.basis,
    required this.favorite,
    required this.onChoose,
    required this.onPin,
  });

  final HomeMoneyBasis basis;
  final HomeMoneyBasis favorite;
  final ValueChanged<HomeMoneyBasis> onChoose;

  /// Guarda la estrella; si falla, vuelve a la de antes.
  final Future<void> Function(HomeMoneyBasis basis) onPin;

  @override
  State<HomeBasisOptions> createState() => _HomeBasisOptionsState();
}

class _HomeBasisOptionsState extends State<HomeBasisOptions> {
  late HomeMoneyBasis _favorite = widget.favorite;

  Future<void> _pin(HomeMoneyBasis basis) async {
    final before = _favorite;
    if (basis == before) return;
    setState(() => _favorite = basis);
    try {
      await widget.onPin(basis);
    } catch (_) {
      if (mounted) setState(() => _favorite = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PanelHead(title: 'Base contable'),
        for (final basis in HomeMoneyBasis.values)
          Row(
            children: [
              Expanded(
                child: _ChoiceRow(
                  title: basis.label,
                  secondary: basis.description,
                  selected: widget.basis == basis,
                  onTap: () {
                    Navigator.of(context).maybePop();
                    widget.onChoose(basis);
                  },
                ),
              ),
              _DefaultStar(
                label: '${basis.label} como base por defecto',
                marked: _favorite == basis,
                onTap: () => unawaited(_pin(basis)),
              ),
            ],
          ),
        _DefaultFoot(label: _favorite.label),
      ],
    );
  }
}

/// Los tramos del gráfico, cada uno con su estrella: la estrella deja ese
/// tramo por defecto para esa persona, en todos sus equipos.
class HomeRangeOptions extends StatefulWidget {
  const HomeRangeOptions({
    super.key,
    required this.range,
    required this.customFrom,
    required this.customTo,
    required this.favorite,
    required this.today,
    required this.firstDate,
    required this.onChoose,
    required this.onPin,
  });

  final HomeChartRange range;
  final DateTime? customFrom;
  final DateTime? customTo;
  final HomeRangePreference favorite;
  final DateTime today;
  final DateTime firstDate;
  final void Function(HomeChartRange range, DateTime? from, DateTime? to)
      onChoose;

  /// Guarda la estrella; si falla, vuelve a la de antes.
  final Future<void> Function(HomeRangePreference preference) onPin;

  @override
  State<HomeRangeOptions> createState() => _HomeRangeOptionsState();
}

class _HomeRangeOptionsState extends State<HomeRangeOptions> {
  late HomeRangePreference _favorite = widget.favorite;
  bool _editingDates = false;
  bool _pinDates = false;
  late DateTime _from;
  late DateTime _to;
  String? _error;

  @override
  void initState() {
    super.initState();
    final fav = widget.favorite;
    _from = (fav.range == HomeChartRange.custom ? fav.from : null) ??
        widget.customFrom ??
        DateTime(widget.today.year, widget.today.month);
    _to = (fav.range == HomeChartRange.custom ? fav.to : null) ??
        widget.customTo ??
        widget.today;
  }

  String _secondary(HomeChartRange range) {
    if (range == HomeChartRange.custom) {
      if (_favorite.range == HomeChartRange.custom &&
          _favorite.from != null &&
          _favorite.to != null) {
        return homeDateSpan(_favorite.from!, _favorite.to!);
      }
      if (widget.range == HomeChartRange.custom &&
          widget.customFrom != null &&
          widget.customTo != null) {
        return homeDateSpan(widget.customFrom!, widget.customTo!);
      }
      return 'Desde – hasta';
    }
    return HomeChartWindow.of(range, today: widget.today).label;
  }

  Future<void> _pin(HomeRangePreference preference) async {
    final before = _favorite;
    setState(() => _favorite = preference);
    try {
      await widget.onPin(preference);
    } catch (_) {
      if (mounted) setState(() => _favorite = before);
    }
  }

  void _star(HomeChartRange range) {
    if (range == HomeChartRange.custom) {
      if (widget.range != HomeChartRange.custom ||
          widget.customFrom == null ||
          widget.customTo == null) {
        setState(() {
          _editingDates = true;
          _pinDates = true;
        });
        return;
      }
      unawaited(_pin(HomeRangePreference(
        range: range,
        from: widget.customFrom,
        to: widget.customTo,
      )));
      return;
    }
    unawaited(_pin(HomeRangePreference(range: range)));
  }

  void _choose(HomeChartRange range) {
    if (range == HomeChartRange.custom) {
      setState(() {
        _editingDates = true;
        _pinDates = _favorite.range == HomeChartRange.custom;
      });
      return;
    }
    Navigator.of(context).maybePop();
    widget.onChoose(range, null, null);
  }

  Future<void> _pickDate({required bool from}) async {
    final current = from ? _from : _to;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: widget.firstDate,
      lastDate: widget.today,
      locale: const Locale('es'),
      helpText: from ? 'Desde' : 'Hasta',
      cancelText: 'Cancelar',
      confirmText: 'Elegir',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _from = picked;
      } else {
        _to = picked;
      }
      _error = null;
    });
  }

  Future<void> _applyDates() async {
    if (_from.isAfter(_to)) {
      setState(() => _error = 'La fecha inicial va antes o igual a la final.');
      return;
    }
    if (_pinDates) {
      await _pin(HomeRangePreference(
        range: HomeChartRange.custom,
        from: _from,
        to: _to,
      ));
    } else if (_favorite.range == HomeChartRange.custom) {
      await _pin(HomeRangePreference.fallback);
    }
    if (!mounted) return;
    Navigator.of(context).maybePop();
    widget.onChoose(HomeChartRange.custom, _from, _to);
  }

  @override
  Widget build(BuildContext context) {
    return _editingDates ? _buildDates(context) : _buildRanges(context);
  }

  Widget _buildRanges(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelHead(title: 'Tramo'),
          for (final range in HomeChartRange.values)
            Row(
              children: [
                Expanded(
                  child: _ChoiceRow(
                    title: range.label,
                    secondary: _secondary(range),
                    selected: widget.range == range,
                    inline: true,
                    onTap: () => _choose(range),
                  ),
                ),
                _DefaultStar(
                  label: '${range.label} como tramo por defecto',
                  marked: _favorite.range == range,
                  onTap: () => _star(range),
                ),
              ],
            ),
          _DefaultFoot(label: _favorite.range.label),
        ],
      ),
    );
  }

  Widget _buildDates(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget field(String label, DateTime value, bool from) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _pickDate(from: from),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(150, 48),
                foregroundColor: scheme.onSurface,
                side: BorderSide(color: scheme.outlineVariant),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.calendar_today_rounded, size: 16),
              label: Text(
                '${homeDayShort(value)} ${value.year}',
                style: const TextStyle(fontFeatures: homeTabular),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelHead(
          title: 'Personalizado',
          onBack: () => setState(() => _editingDates = false),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field('Desde', _from, true),
              field('Hasta', _to, false),
              const SizedBox(height: 4),
              CheckboxListTile(
                value: _pinDates,
                onChanged: (value) =>
                    setState(() => _pinDates = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Usar por defecto'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: VinabikeThemeRoles.of(context).danger.accent,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: _applyDates,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Aplicar tramo'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
