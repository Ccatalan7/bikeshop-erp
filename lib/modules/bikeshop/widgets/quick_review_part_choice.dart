import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/product_autocomplete_field.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_surface_icon_button.dart';
import '../services/job_diagnosis_gaps.dart' show JobDiagnosisOption;
import '../services/quick_review_service.dart';

/// Con qué se resuelve un repuesto que pide la hoja. El que calza va a la
/// vista, a un toque; los demás y el catálogo, a dos. Si nadie ha anotado la
/// transmisión se dice aquí, y queda en la ficha de la bici.
class QuickReviewPartChoice extends StatefulWidget {
  const QuickReviewPartChoice({
    super.key,
    required this.item,
    required this.desktop,
    required this.busy,
    required this.load,
    required this.onChoose,
    required this.onDrivetrain,
  });

  final ReviewProposalItem item;
  final bool desktop;
  final bool busy;
  final Future<ReviewParts> Function() load;
  final ValueChanged<String> onChoose;

  /// «3x7», o `singlespeed`.
  final Future<void> Function(String config) onDrivetrain;

  @override
  State<QuickReviewPartChoice> createState() => _QuickReviewPartChoiceState();
}

class _QuickReviewPartChoiceState extends State<QuickReviewPartChoice> {
  ReviewParts? _parts;
  bool _failed = false;
  bool _open = false;
  bool _asking = false;
  bool _saving = false;
  bool _unsaved = false;
  int? _front;
  int? _rear;

  static const _fronts = [1, 2, 3];
  static const _rears = [1, 5, 6, 7, 8, 9, 10, 11, 12];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    ReviewParts? parts;
    try {
      parts = await widget.load();
    } catch (error) {
      debugPrint('Repuestos de la revisión sin leer: $error');
    }
    if (!mounted) return;
    setState(() {
      _parts = parts;
      _failed = parts == null;
      _asking = parts != null && parts.asksDrivetrain;
    });
  }

  Future<void> _say() async {
    final (front, rear) = (_front, _rear);
    if (front == null || rear == null) return;
    setState(() {
      _saving = true;
      _unsaved = false;
    });
    try {
      // Guardada, la propuesta vuelve a armar estas opciones desde cero.
      await widget.onDrivetrain(
          front == 1 && rear == 1 ? 'singlespeed' : '${front}x$rear');
    } catch (error) {
      debugPrint('Transmisión sin guardar: $error');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _unsaved = true;
      });
    }
  }

  void _edit(int? cogs) => setState(() {
        _asking = true;
        _front = null;
        _rear = _rears.contains(cogs) ? cogs : null;
      });

  Future<void> _search() async {
    final id = await searchReviewPart(context, widget.item.search);
    if (id != null && mounted) widget.onChoose(id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parts = _parts;
    final fitting = parts?.options.where((option) => option.offer).firstOrNull;
    final shown = _open
        ? parts?.options ?? const <JobDiagnosisOption>[]
        : [if (fitting != null) fitting];
    final others = (parts?.options.length ?? 0) - shown.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: widget.desktop ? scheme.surfaceContainerLow : scheme.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if ((parts == null && !_failed) || _saving)
              const LinearProgressIndicator(minHeight: 2),
            if (_failed)
              _link('quick-parts-retry', 'Repuestos sin cargar · Reintentar',
                  () {
                setState(() => _failed = false);
                unawaited(_load());
              }),
            if (parts != null) ...[
              if (_asking)
                _question(scheme)
              else if (_open && parts.cogs != null)
                _known(scheme, parts),
              for (final option in shown) _option(scheme, parts, option),
              if (!_open)
                _link(
                    'quick-parts-open',
                    fitting == null
                        ? 'Elegir repuesto'
                        : others == 1
                            ? 'Otra opción'
                            : 'Otras $others opciones',
                    parts.options.isEmpty
                        ? _search
                        : () => setState(() => _open = true))
              else
                _link('quick-parts-search', 'Buscar en el catálogo', _search),
            ],
          ],
        ),
      ),
    );
  }

  Widget _option(
      ColorScheme scheme, ReviewParts parts, JobDiagnosisOption option) {
    final roles = VinabikeThemeRoles.of(context);
    // Con la lista abierta, la transmisión ya está escrita arriba.
    final facts = [
      if (parts.cogs case final cogs?)
        if (!option.offer)
          'Sin confirmar'
        else if (!_open)
          cogs == 1 ? '1 piñón' : '$cogs piñones',
      if (option.stock case final stock?) stockLeft(stock),
    ].join(' · ');
    return Padding(
      key: ValueKey('quick-part-${option.productId}'),
      padding: const EdgeInsets.only(left: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ReviewAmountRow(
                label: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(partName(option.name),
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.25,
                            fontWeight: option.offer
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: scheme.onSurface)),
                    const SizedBox(height: 2),
                    Text(facts,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant)),
                  ],
                ),
                // Con instalación, como dice la línea de arriba.
                value: Text(
                    VbMoneyText.formatClp(option.price + widget.item.installed),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
              ),
            ),
          ),
          SizedBox.square(
            dimension: 48,
            // Se ve de 36 y se toca en los 48.
            child: Center(
                child: IconButton(
              key: ValueKey('quick-choose-${option.productId}'),
              tooltip: 'Agregar · ${partName(option.name)}',
              style: IconButton.styleFrom(
                padding: EdgeInsets.zero,
                fixedSize: const Size.square(36),
                minimumSize: const Size.square(36),
                foregroundColor: scheme.primary,
                backgroundColor: scheme.primaryContainer,
                side: BorderSide(color: roles.accentBorder),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.add_rounded, size: 22),
              onPressed:
                  widget.busy ? null : () => widget.onChoose(option.productId),
            )),
          ),
        ]),
      ),
    );
  }

  Widget _known(ColorScheme scheme, ReviewParts parts) => Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Row(children: [
          Expanded(
            child: Text('Transmisión ${parts.drivetrainLabel}',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant)),
          ),
          SizedBox.square(
            dimension: 48,
            child: VbSurfaceIconButton(
              key: const ValueKey('quick-drivetrain-edit'),
              icon: Icons.edit_outlined,
              tooltip: 'Cambiar la transmisión',
              onPressed: widget.busy ? null : () => _edit(parts.cogs),
            ),
          ),
        ]),
      );

  Widget _question(ColorScheme scheme) {
    Widget row(String label, List<int> counts, int? chosen,
            ValueChanged<int> onTap) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant)),
            const Expanded(child: Divider(indent: 8)),
          ]),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, box) {
            const gap = 6.0;
            final width = (box.maxWidth - 4 * gap) / 5;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (final count in counts)
                SizedBox(
                  width: width,
                  child: _count(scheme, label, count, count == chosen,
                      () => onTap(count)),
                ),
            ]);
          }),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row('Platos', _fronts, _front, (count) {
            setState(() => _front = count);
            unawaited(_say());
          }),
          const SizedBox(height: 10),
          row('Piñones', _rears, _rear, (count) {
            setState(() => _rear = count);
            unawaited(_say());
          }),
          if (_unsaved) ...[
            const SizedBox(height: 8),
            Text('Transmisión sin guardar',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: VinabikeThemeRoles.of(context).danger.accent)),
          ],
        ],
      ),
    );
  }

  Widget _count(ColorScheme scheme, String label, int count, bool selected,
      VoidCallback onTap) {
    final radius = BorderRadius.circular(10);
    final tap = widget.busy || _saving ? null : onTap;
    return Semantics(
      key: ValueKey('quick-${label == 'Platos' ? 'front' : 'rear'}-$count'),
      label: '$count · $label',
      selected: selected,
      button: true,
      excludeSemantics: true,
      onTap: tap,
      child: Material(
        color: selected ? scheme.onSurface : scheme.surface,
        shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
                color: selected ? scheme.onSurface : scheme.outlineVariant)),
        child: InkWell(
          borderRadius: radius,
          onTap: tap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            child: Text('$count',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: selected ? scheme.surface : scheme.onSurface)),
          ),
        ),
      ),
    );
  }

  Widget _link(String key, String label, VoidCallback onTap) => InkWell(
        key: ValueKey(key),
        onTap: widget.busy ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(label,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary)),
            ),
          ),
        ),
      );
}

/// El catálogo entero, para lo que no está entre las opciones. Devuelve el
/// repuesto elegido.
Future<String?> searchReviewPart(BuildContext context, String? seed) =>
    showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(
                    child: Text('Buscar repuesto',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close)),
                ]),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ProductAutocompleteField(
                    initialValue: seed,
                    autoFocus: true,
                    allowCustomItems: false,
                    preloadCatalog: false,
                    labelText: 'Repuesto',
                    hintText: 'Nombre, marca o código',
                    onProductSelected: (selection) {
                      final product = selection.product;
                      if (product == null || product.isService) return;
                      Navigator.of(context).pop(product.id);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

/// El nombre y su cifra en la columna de la derecha. En la columna angosta o
/// con texto grande la cifra baja, sin cortarse ni achicar la letra.
class ReviewAmountRow extends StatelessWidget {
  const ReviewAmountRow({
    super.key,
    required this.label,
    required this.value,
    this.besideFrom = 15,
  });

  final Widget label;
  final Widget value;

  /// Desde cuántas letras de ancho la cifra cabe al lado.
  final double besideFrom;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final unit = MediaQuery.textScalerOf(context).scale(14);
      return box.maxWidth < unit * besideFrom
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 4),
                Align(alignment: AlignmentDirectional.centerEnd, child: value),
              ],
            )
          : Row(children: [
              Expanded(child: label),
              const SizedBox(width: 10),
              value,
            ]);
    });
  }
}
