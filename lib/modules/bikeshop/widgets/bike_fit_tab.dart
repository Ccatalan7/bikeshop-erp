import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_searchable_select.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_short_select.dart' show VbShortSelect;
import '../models/bike_fit_board.dart';
import '../services/bike_spec_draft.dart' show BikeSpecOption;

/// «Repuestos» en la ficha de la bici: pieza por pieza, lo que lleva y lo que
/// hay en el taller que coincide. En ancho, la lista a la izquierda y los
/// repuestos al lado; en el teléfono se abren en la misma fila.
class BikeFitTab extends StatefulWidget {
  const BikeFitTab({
    super.key,
    required this.load,
    required this.onOpenProduct,
    required this.width,
    this.optionsFor,
    this.onNote,
    this.version,
  });

  /// Sin pieza trae la lista; con una, sus repuestos.
  final Future<BikeFitBoard> Function({String? family}) load;
  final void Function(String productId) onOpenProduct;
  final double width;

  /// Las medidas entre las que se elige un dato que falta. Vacía si ese dato
  /// no se anota a mano.
  final List<BikeSpecOption> Function(List<String> keys)? optionsFor;

  /// Guarda en la ficha de la bici lo que se midió.
  final Future<void> Function(List<String> keys, String value)? onNote;

  /// Cambia con la ficha: se vuelve a leer sin cerrar lo que está abierto.
  final Object? version;

  static const double sideBySideWidth = 760;

  @override
  State<BikeFitTab> createState() => _BikeFitTabState();
}

/// Con la letra grande del teléfono las columnas crecen con ella.
double _wider(BuildContext context, double width) =>
    width * MediaQuery.textScalerOf(context).scale(10).clamp(10, 17) / 10;

class _BikeFitTabState extends State<BikeFitTab> {
  late Future<BikeFitBoard> _board = widget.load();
  final Map<String, Future<BikeFitBoard>> _families = {};
  final Set<String> _whole = {};
  final Set<String> _long = {};
  String? _open;
  bool _missingOpen = false;
  bool _noting = false;

  @override
  void didUpdateWidget(BikeFitTab old) {
    super.didUpdateWidget(old);
    if (old.version == widget.version) return;
    _board = widget.load();
    _families.clear();
  }

  Future<void> _note(List<String> keys, String value) async {
    setState(() => _noting = true);
    try {
      await widget.onNote!(keys, value);
    } finally {
      if (mounted) setState(() => _noting = false);
    }
  }

  bool get _sideBySide => widget.width >= BikeFitTab.sideBySideWidth;

  Future<BikeFitBoard> _familyOf(BikeFitPart part) =>
      _families[part.family] ??= widget.load(family: part.family);

  void _choose(BikeFitPart part) => setState(
      () => _open = _open == part.key && !_sideBySide ? null : part.key);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BikeFitBoard>(
      future: _board,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _Failed(
              onRetry: () => setState(() {
                    _board = widget.load();
                  }));
        }
        final board = snapshot.data;
        if (board == null) return const _Loading(height: 220);
        if (board.parts.isEmpty) {
          return const _Empty('Sin repuestos en el catálogo');
        }
        final theme = Theme.of(context);
        return Container(
          padding: _sideBySide
              ? const EdgeInsets.fromLTRB(8, 14, 20, 0)
              : const EdgeInsets.fromLTRB(0, 12, 0, 4),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: _sideBySide ? _wide(context, board) : _list(context, board),
        );
      },
    );
  }

  Widget _wide(BuildContext context, BikeFitBoard board) {
    final roles = VinabikeThemeRoles.of(context);
    final answered = board.answered;
    final shown = [...answered, ...board.unanswered];
    final open = shown.firstWhere((part) => part.key == _open,
        orElse: () => answered.firstWhere((part) => part.inStock > 0,
            orElse: () => shown.first));
    // Los dos lados corren por separado: la lista es larga y los repuestos de
    // una pieza de abajo no pueden quedar fuera de la vista.
    return SizedBox(
      height: math.max(460, MediaQuery.sizeOf(context).height - 190),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (widget.width * .38).clamp(330.0, 420.0),
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.only(right: 12, bottom: 24),
              child: _list(context, board, selected: open.key),
            ),
          ),
          Container(width: 1, color: roles.hairline),
          Expanded(
            child: SingleChildScrollView(
              key: PageStorageKey('bike-fit-${open.key}'),
              primary: false,
              padding: const EdgeInsets.fromLTRB(22, 0, 0, 24),
              child: _detail(context, open, title: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, BikeFitBoard board, {String? selected}) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final answered = board.answered;
    final unanswered = board.unanswered;
    final missingOpen = _missingOpen ||
        answered.isEmpty ||
        unanswered.any((part) => part.key == (selected ?? _open));
    final rows = <Widget>[];
    String? system;
    for (final part in answered) {
      if (part.system != system) {
        system = part.system;
        rows.add(Padding(
          padding: EdgeInsets.fromLTRB(12, rows.isEmpty ? 0 : 14, 12, 4),
          child: Text(
            BikeFitPart.systems[system] ?? system,
            style: TextStyle(
                fontSize: 12.5, fontWeight: FontWeight.w700, color: muted),
          ),
        ));
      }
      rows.addAll(_row(context, part, selected: selected));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (answered.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final (index, label)
                    in const ['Coinciden', 'En stock'].indexed) ...[
                  if (index > 0) const SizedBox(width: 10),
                  SizedBox(
                    width: _wider(context, index == 0 ? 72 : 60),
                    child: Text(label,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: muted)),
                  ),
                ],
              ],
            ),
          ),
        ...rows,
        if (unanswered.isNotEmpty) ...[
          const SizedBox(height: 14),
          _MissingHeader(
            parts: unanswered,
            open: missingOpen,
            onTap: answered.isEmpty
                ? null
                : () => setState(() => _missingOpen = !_missingOpen),
          ),
          if (missingOpen)
            for (final part in unanswered)
              ..._row(context, part, selected: selected),
        ],
      ],
    );
  }

  List<Widget> _row(BuildContext context, BikeFitPart part,
      {String? selected}) {
    final open = part.key == (selected ?? _open);
    return [
      _PartRow(part: part, selected: open, onTap: () => _choose(part)),
      if (open && !_sideBySide)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
          child: _detail(context, part),
        ),
    ];
  }

  Widget _detail(BuildContext context, BikeFitPart part, {bool title = false}) {
    return FutureBuilder<BikeFitBoard>(
      key: ValueKey(part.key),
      future: _familyOf(part),
      builder: (context, snapshot) {
        final heading = Text(
          part.label,
          style: const TextStyle(
              fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.2),
        );
        if (snapshot.hasError || !snapshot.hasData) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title) heading,
              if (snapshot.hasError)
                _Failed(
                    onRetry: () => setState(() {
                          _families.remove(part.family);
                        }))
              else
                const _Loading(height: 120),
            ],
          );
        }
        final parts = snapshot.data!.parts;
        final full = parts.firstWhere((item) => item.key == part.key,
            orElse: () => parts.isEmpty ? part : parts.first);
        final stocked = full.products.where((item) => item.stock > 0).toList();
        final choice =
            stocked.isNotEmpty && stocked.length < full.products.length;
        final whole = !choice || _whole.contains(part.key);
        final shown = whole ? full.products : stocked;
        final filter = choice
            ? SizedBox(
                width: _wider(context, 220),
                child: VbSegmented<bool>(
                  prominent: true,
                  groupLabel: 'Repuestos que se muestran',
                  value: whole,
                  options: [
                    VbSegmentedOption(
                        value: false, label: 'En stock ${stocked.length}'),
                    VbSegmentedOption(
                        value: true, label: 'Todos ${full.products.length}'),
                  ],
                  onChanged: (value) => setState(() =>
                      value ? _whole.add(part.key) : _whole.remove(part.key)),
                ),
              )
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(children: [
                  Expanded(child: heading),
                  if (filter != null) filter,
                ]),
              ),
            if (title) const SizedBox(height: 12),
            if (full.knows.isNotEmpty || full.missingFacts.isNotEmpty)
              _Measures(
                  part: full,
                  optionsFor: widget.optionsFor,
                  onNote: widget.onNote == null || _noting ? null : _note),
            if (!title && filter != null) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: filter),
            ],
            const SizedBox(height: 4),
            if (shown.isEmpty)
              const _Empty('Ninguno en el catálogo')
            else
              ..._products(context, part.key, shown),
          ],
        );
      },
    );
  }

  /// Los que coinciden y, aparte, los que falta confirmar.
  List<Widget> _products(
      BuildContext context, String key, List<BikeFitProduct> products) {
    const first = 12;
    final shown =
        _long.contains(key) ? products : products.take(first).toList();
    final agree = shown.where((item) => item.verdict.agrees).toList();
    final doubt = shown.where((item) => !item.verdict.agrees).toList();
    return [
      for (final product in agree)
        _ProductRow(
            product: product,
            marks: product.apart(shown),
            onTap: () => widget.onOpenProduct(product.id)),
      if (agree.isNotEmpty && doubt.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 2),
          child: Text(
            'Por confirmar',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      for (final product in doubt)
        _ProductRow(
            product: product,
            marks: product.apart(shown),
            onTap: () => widget.onOpenProduct(product.id)),
      if (shown.length < products.length)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: VbButton(
              label: 'Ver ${products.length - shown.length} más',
              variant: VbButtonVariant.text,
              onPressed: () => setState(() => _long.add(key)),
            ),
          ),
        ),
    ];
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow(
      {required this.part, required this.selected, required this.onTap});

  final BikeFitPart part;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final answered = part.matches > 0;
    final under = [
      if (part.takes != null) part.takes!,
      if (!answered && part.missing.isNotEmpty)
        'Falta ${part.missing.map((item) => item.toLowerCase()).join(', ')}',
    ].join(' · ');
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? roles.selectionContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('bike-fit-part-${part.key}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(part.label,
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: theme.colorScheme.onSurface)),
                        if (under.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(under,
                              style: TextStyle(
                                  fontSize: 12.5, height: 1.3, color: muted)),
                        ],
                      ],
                    ),
                  ),
                  if (answered) ...[
                    SizedBox(
                      width: _wider(context, 52),
                      child: Text('${part.matches}',
                          textAlign: TextAlign.end,
                          semanticsLabel: 'Coinciden ${part.matches}',
                          style: TextStyle(
                              fontSize: 13.5,
                              color: muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ),
                    SizedBox(
                      width: _wider(context, 62),
                      child: Text(part.inStock > 0 ? '${part.inStock}' : '—',
                          textAlign: TextAlign.end,
                          semanticsLabel: 'En stock ${part.inStock}',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: part.inStock > 0
                                  ? theme.colorScheme.onSurface
                                  : muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las piezas que no se pueden contestar todavía, con sus nombres a la vista.
class _MissingHeader extends StatelessWidget {
  const _MissingHeader(
      {required this.parts, required this.open, required this.onTap});

  final List<BikeFitPart> parts;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final names =
        {for (final part in parts) part.name.toLowerCase()}.join(', ');
    return Semantics(
      button: onTap != null,
      expanded: open,
      child: InkWell(
        key: const ValueKey('bike-fit-missing'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(TextSpan(
                      text: 'Faltan datos ',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface),
                      children: [
                        TextSpan(
                            text: '${parts.length}',
                            style: TextStyle(color: muted)),
                      ],
                    )),
                    if (!open) ...[
                      const SizedBox(height: 2),
                      Text('${names[0].toUpperCase()}${names.substring(1)}',
                          style: TextStyle(
                              fontSize: 12.5, height: 1.35, color: muted)),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                Icon(open ? Icons.expand_less : Icons.expand_more,
                    size: 20, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo que se sabe de la bici para esa pieza, con su origen, y lo que falta.
class _Measures extends StatelessWidget {
  const _Measures(
      {required this.part, required this.optionsFor, required this.onNote});

  final BikeFitPart part;
  final List<BikeSpecOption> Function(List<String> keys)? optionsFor;
  final void Function(List<String> keys, String value)? onNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget cell(String label, String value, {Color? color, Widget? under}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12.5, color: muted)),
            const SizedBox(height: 2),
            Text(value,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: color ?? theme.colorScheme.onSurface)),
            if (under != null) under,
          ],
        );
    final cells = [
      for (final known in part.knows)
        cell(known.label, known.says,
            under: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(known.origin,
                  style: TextStyle(fontSize: 12, color: muted)),
            )),
      for (final fact in part.missingFacts)
        if (optionsFor?.call(fact.keys) case final options?
            when options.isNotEmpty)
          VbSearchableSelect<String>(
            key: ValueKey('bike-fit-note-${fact.keys.first}'),
            value: null,
            label: fact.label,
            semanticLabel: 'Anotar ${fact.label.toLowerCase()}',
            placeholder: 'Falta',
            sheetTitle: fact.label,
            showSearch: options.length > VbShortSelect.maxOptions,
            options: [
              for (final option in options)
                VbSearchableSelectOption(
                    value: option.value,
                    label: option.label,
                    context: option.context,
                    onlyWhenSearched: option.onlyWhenSearched),
            ],
            onChanged: onNote == null
                ? null
                : (value) {
                    if (value != null) onNote!(fact.keys, value);
                  },
          )
        else
          cell(fact.label, 'Falta', color: roles.warning.onContainer),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final columns =
            (constraints.maxWidth / 150).floor().clamp(2, 5).toInt();
        final width = (constraints.maxWidth - 14 * (columns - 1)) / columns;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final item in cells) SizedBox(width: width, child: item),
          ],
        );
      }),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow(
      {required this.product, required this.marks, required this.onTap});

  final BikeFitProduct product;
  final List<BikeFitMark> marks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final strong = TextStyle(
        fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface);
    final said = <InlineSpan>[
      for (final mark in marks)
        if (mark.has != null)
          TextSpan(text: '${mark.label} ', children: [
            TextSpan(text: mark.has, style: strong),
            if (mark.says == 'with') const TextSpan(text: ', con reductor'),
          ])
        else
          TextSpan(
              text: mark.says == 'missing' && mark.who == 'part'
                  ? 'Sin ${mark.label.toLowerCase()} en su ficha'
                  : '${mark.label} por confirmar'),
      if (product.used > 0)
        TextSpan(
            text: '${product.used} '
                '${product.used == 1 ? 'trabajo' : 'trabajos'} al año'),
    ];
    return InkWell(
      key: ValueKey('bike-fit-product-${product.id}'),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: roles.hairline))),
        child: Row(
          children: [
            _Thumb(url: product.imageUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.name,
                      maxLines: MediaQuery.textScalerOf(context).scale(10) > 13
                          ? 4
                          : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface)),
                  if (said.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(children: [
                        for (final (index, span) in said.indexed) ...[
                          if (index > 0) const TextSpan(text: ' · '),
                          span,
                        ],
                      ]),
                      style:
                          TextStyle(fontSize: 13, height: 1.35, color: muted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  product.price == null
                      ? 'Sin precio'
                      : ChileanUtils.formatCurrency(product.price!),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                const SizedBox(height: 2),
                Text(
                  product.stock > 0 ? '${product.stock} en stock' : 'Sin stock',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          product.stock > 0 ? FontWeight.w600 : FontWeight.w400,
                      color: product.stock > 0
                          ? roles.success.onContainer
                          : muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final empty = Icon(Icons.inventory_2_outlined,
        size: 20, color: scheme.onSurfaceVariant);
    final has = url != null && url!.isNotEmpty;
    return ExcludeSemantics(
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          // Las fotos de los proveedores vienen sobre blanco.
          color: has ? Colors.white : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: roles.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: has
            ? Image.network(url!,
                fit: BoxFit.contain,
                cacheWidth: 144,
                errorBuilder: (_, __, ___) =>
                    ColoredBox(color: scheme.surfaceContainerLow, child: empty))
            : empty,
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
                strokeWidth: 2.5, semanticsLabel: 'Cargando repuestos'),
          ),
        ),
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(label,
            style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Row(
          children: [
            Expanded(
              child: Text('No se pudieron leer los repuestos',
                  style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
            const SizedBox(width: 12),
            VbButton(
                label: 'Reintentar',
                variant: VbButtonVariant.secondary,
                onPressed: onRetry),
          ],
        ),
      );
}
