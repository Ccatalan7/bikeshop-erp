import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import 'catalog_ui_parts.dart';
import 'catalog_web_models.dart';

/// The row of «Vender en la web» opened in place when it is turned off on a
/// product with stock (canvas «Ocultar de la web sin perder Google»,
/// approved 2026-12-11). Of the 150 products hidden with stock that day,
/// each was turned off on its own while someone looked for it on the shelf:
/// «Stock mal contado» (the default) offers the count, which keeps the page
/// in Google; «Ocultar igual» and «No se vende en la web» hide it (410).
/// Nothing stops the work: «Cancelar» leaves everything as it was.
class CatalogHideBand extends StatefulWidget {
  const CatalogHideBand({
    super.key,
    required this.stock,
    required this.busy,
    required this.onCorrect,
    required this.onHide,
    required this.onCancel,
    this.title = 'Vender en la web',
    this.loadSimilar,
  });

  /// The stock on the shelf as the system has it: what the count is
  /// against.
  final int stock;
  final bool busy;
  final String title;

  /// «Corregir stock» with the count typed.
  final ValueChanged<int> onCorrect;

  /// «Ocultar igual» or «Ocultar», with the reason picked.
  final ValueChanged<CatalogHiddenReason> onHide;
  final VoidCallback onCancel;

  /// What the retired page would offer instead, for «No se vende en la
  /// web». Without it the band shows no tiles.
  final Future<List<CatalogSimilarItem>> Function()? loadSimilar;

  @override
  State<CatalogHideBand> createState() => _CatalogHideBandState();
}

class _CatalogHideBandState extends State<CatalogHideBand> {
  CatalogHiddenReason _reason = CatalogHiddenReason.stockWrong;
  int _count = 0;
  Future<List<CatalogSimilarItem>>? _similar;

  void _pick(CatalogHiddenReason reason) {
    setState(() {
      _reason = reason;
      if (reason == CatalogHiddenReason.notForWeb &&
          _similar == null &&
          widget.loadSimilar != null) {
        _similar = widget.loadSimilar!();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final stockWrong = _reason == CatalogHiddenReason.stockWrong;
    final delta = _count - widget.stock;
    return LayoutBuilder(builder: (context, constraints) {
      final narrow = constraints.maxWidth < 440;
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: roles.warning.accent, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        'Apagando · ${widget.stock} u en stock',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: roles.warning.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: false,
                  onChanged: widget.busy ? null : (_) => widget.onCancel(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: 14),
            const CatalogBandLabel('Motivo'),
            const SizedBox(height: 8),
            CatalogReasonOptions(
              value: _reason,
              stacked: narrow,
              onChanged: widget.busy ? null : _pick,
            ),
            const SizedBox(height: 16),
            if (stockWrong) ...[
              const CatalogBandLabel('Conteo real'),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 14,
                runSpacing: 8,
                children: [
                  CatalogCountStepper(
                    value: _count,
                    edited: true,
                    height: narrow ? 48 : 40,
                    semanticLabel: 'Conteo real',
                    onChanged: widget.busy
                        ? null
                        : (value) => setState(() => _count = value),
                  ),
                  Text(
                    'Sistema ${widget.stock}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ] else
              _SimilarTiles(future: _similar, columns: narrow ? 2 : 4),
            const SizedBox(height: 14),
            CatalogBandLegend(rows: [
              if (stockWrong) ...[
                ('Corregir stock', catalogCountOutcome(delta, _count)),
                (
                  'Ocultar igual',
                  'Sale de Google · queda en Ocultos con stock'
                ),
              ] else
                ('Ocultar', 'Ficha 410 · sale de Google en días'),
            ]),
            const SizedBox(height: 14),
            CatalogBandActions(
              narrow: narrow,
              busy: widget.busy,
              primary: stockWrong ? 'Corregir stock' : 'Ocultar',
              secondary: stockWrong ? 'Ocultar igual' : null,
              onPrimary: () => stockWrong
                  ? widget.onCorrect(_count)
                  : widget.onHide(CatalogHiddenReason.notForWeb),
              onSecondary: () => widget.onHide(CatalogHiddenReason.stockWrong),
              onCancel: widget.onCancel,
            ),
          ],
        ),
      );
    });
  }
}

/// What a count does, in figures: «−1 u · Regularización por conteo ·
/// Queda Agotado · sigue en Google».
String catalogCountOutcome(int delta, int count) {
  if (delta == 0) return 'Sin diferencia · sigue a la venta';
  final units = delta < 0 ? '−${-delta} u' : '+$delta u';
  final after = count == 0
      ? 'Queda Agotado · sigue en Google'
      : 'Queda con $count · sigue a la venta';
  return '$units · Regularización por conteo · $after';
}

/// A small uppercase label over a group of the band.
class CatalogBandLabel extends StatelessWidget {
  const CatalogBandLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.9,
      ),
    );
  }
}

/// What each button does, one line each.
class CatalogBandLegend extends StatelessWidget {
  const CatalogBandLegend({super.key, required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (action, outcome) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: '$action  ',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: outcome,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ]),
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The two reasons, side by side or stacked on a phone.
class CatalogReasonOptions extends StatelessWidget {
  const CatalogReasonOptions({
    super.key,
    required this.value,
    required this.stacked,
    required this.onChanged,
    this.plural = false,
  });

  final CatalogHiddenReason value;
  final bool stacked;
  final ValueChanged<CatalogHiddenReason>? onChanged;

  /// A batch: «Fichas 410 con parecidos».
  final bool plural;

  @override
  Widget build(BuildContext context) {
    final subtitles = {
      CatalogHiddenReason.stockWrong: 'Conteo con su asiento',
      CatalogHiddenReason.notForWeb:
          plural ? 'Fichas 410 con parecidos' : 'Ficha 410 con parecidos',
    };
    final options = [
      for (final reason in CatalogHiddenReason.values)
        CatalogRadioCard(
          selected: reason == value,
          title: reason.label,
          subtitle: subtitles[reason]!,
          onTap: onChanged == null ? null : () => onChanged!(reason),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [options[0], const SizedBox(height: 8), options[1]],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: options[0]),
          const SizedBox(width: 8),
          Expanded(child: options[1]),
        ],
      ),
    );
  }
}

/// One choice of a group: a filled dot when picked, never by colour alone.
class CatalogRadioCard extends StatelessWidget {
  const CatalogRadioCard({
    super.key,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = scheme.primary;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: '$title. $subtitle',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? accent : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? accent : scheme.onSurfaceVariant,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            )),
                      ],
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

/// − [count] +: what is on the shelf. Digits only, never below 0.
class CatalogCountStepper extends StatefulWidget {
  const CatalogCountStepper({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.edited = false,
    this.height = 40,
    this.hint,
  });

  final int? value;
  final ValueChanged<int>? onChanged;
  final String semanticLabel;

  /// Drawn with the accent border: the count differs from the system or
  /// the person is typing it.
  final bool edited;
  final double height;

  /// Shown while empty (the system stock, in a list of counts).
  final String? hint;

  @override
  State<CatalogCountStepper> createState() => _CatalogCountStepperState();
}

class _CatalogCountStepperState extends State<CatalogCountStepper> {
  late final TextEditingController _text =
      TextEditingController(text: widget.value?.toString() ?? '');

  @override
  void didUpdateWidget(CatalogCountStepper old) {
    super.didUpdateWidget(old);
    final shown = int.tryParse(_text.text);
    if (widget.value != shown) {
      _text.text = widget.value?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _step(int by) {
    final next = ((widget.value ?? int.tryParse(widget.hint ?? '') ?? 0) + by)
        .clamp(0, 99999);
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final side = widget.edited
        ? BorderSide(color: scheme.primary, width: 1.5)
        : BorderSide(color: scheme.outlineVariant);
    Widget button(IconData icon, String label, int by) => SizedBox(
          width: widget.height,
          height: widget.height,
          child: IconButton(
            tooltip: label,
            padding: EdgeInsets.zero,
            iconSize: 18,
            onPressed: enabled ? () => _step(by) : null,
            icon: Icon(icon),
          ),
        );
    return Semantics(
      container: true,
      label: widget.semanticLabel,
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.fromBorderSide(side),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button(Icons.remove, 'Restar uno', -1),
            VerticalDivider(width: 1, color: scheme.outlineVariant),
            SizedBox(
              width: 56,
              child: TextField(
                controller: _text,
                enabled: enabled,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  // The stepper is the box: none of the theme's own.
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: widget.hint,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (text) {
                  final value = int.tryParse(text);
                  if (value != null) widget.onChanged?.call(value);
                },
              ),
            ),
            VerticalDivider(width: 1, color: scheme.outlineVariant),
            button(Icons.add, 'Sumar uno', 1),
          ],
        ),
      ),
    );
  }
}

class _SimilarTiles extends StatelessWidget {
  const _SimilarTiles({required this.future, required this.columns});

  final Future<List<CatalogSimilarItem>>? future;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
    );
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<CatalogSimilarItem>>(
      future: future,
      builder: (context, snapshot) {
        final items = snapshot.data;
        final head = <Widget>[
          const CatalogBandLabel('Parecidos en la ficha'),
          if (items != null) ...[
            const SizedBox(width: 10),
            Text(
              items.isEmpty
                  ? 'ninguno a la venta'
                  : '${items.length} · ${_stockLabel(items)}',
              style: muted,
            ),
          ],
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: head,
            ),
            const SizedBox(height: 8),
            if (snapshot.connectionState != ConnectionState.done)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (items != null && items.isNotEmpty)
              GridView.count(
                crossAxisCount: columns,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.82,
                children: [
                  for (final item in items.take(4)) _SimilarTile(item: item),
                ],
              ),
          ],
        );
      },
    );
  }

  static String _stockLabel(List<CatalogSimilarItem> items) {
    final inStock = items.where((item) => item.inStock).length;
    if (inStock == 0) return 'a pedido';
    if (inStock == items.length) return 'con stock';
    return '$inStock con stock';
  }
}

class _SimilarTile extends StatelessWidget {
  const _SimilarTile({required this.item});

  final CatalogSimilarItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: item.imageUrl == null
                    ? const SizedBox.shrink()
                    : CachedNetworkImage(
                        imageUrl: item.imageUrl!,
                        fit: BoxFit.contain,
                        memCacheWidth: 360,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w700, height: 1.25),
          ),
          const SizedBox(height: 2),
          Text(
            catalogMoney(item.price),
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cancelar on the left, the decision on the right; stacked on a phone,
/// the decision first and full width.
class CatalogBandActions extends StatelessWidget {
  const CatalogBandActions({
    super.key,
    required this.narrow,
    required this.busy,
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.onSecondary,
    required this.onCancel,
  });

  final bool narrow;
  final bool busy;
  final String primary;
  final String? secondary;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final cancel = VbButton(
      label: 'Cancelar',
      variant: VbButtonVariant.text,
      onPressed: busy ? null : onCancel,
    );
    final main = VbButton(
      label: primary,
      busy: busy,
      expand: narrow,
      onPressed: onPrimary,
    );
    final other = secondary == null
        ? null
        : VbButton(
            label: secondary!,
            variant: VbButtonVariant.secondary,
            expand: narrow,
            onPressed: busy ? null : onSecondary,
          );
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          main,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: cancel),
              if (other != null) ...[
                const SizedBox(width: 8),
                Expanded(child: other),
              ],
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        cancel,
        const Spacer(),
        if (other != null) ...[other, const SizedBox(width: 8)],
        main,
      ],
    );
  }
}
