import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../inventory/widgets/stock_count_parts.dart' show StockCountPhoto;
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import 'stock_controls.dart' show StockStepper;

/// Qué trae cada paquete de lo que se compró en una publicación: un producto y
/// cuántas, o dos distintos (delantero y trasero). En el teléfono sube desde
/// abajo; en el escritorio va al centro.
Future<List<SupplierPackPart>?> showSupplierPackSheet(
  BuildContext context, {
  required SupplierBox box,
  required SupplierBoxLine line,
  required Future<SupplierBoxProduct?> Function() onFind,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 700;
  Widget sheet(BuildContext context) => SupplierPackSheet(
        box: box,
        line: line,
        touch: !wide,
        onFind: onFind,
        onSave: Navigator.of(context).pop,
        onClose: () => Navigator.of(context).pop(),
      );
  if (!wide) {
    return showModalBottomSheet<List<SupplierPackPart>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: sheet,
    );
  }
  return showDialog<List<SupplierPackPart>>(
    context: context,
    useRootNavigator: true,
    barrierLabel: 'Cerrar',
    builder: (context) => Dialog(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: sheet(context),
      ),
    ),
  );
}

class SupplierPackSheet extends StatefulWidget {
  const SupplierPackSheet({
    super.key,
    required this.box,
    required this.line,
    required this.touch,
    required this.onFind,
    required this.onSave,
    required this.onClose,
    this.openLink,
  });

  final SupplierBox box;
  final SupplierBoxLine line;
  final bool touch;

  /// Elegir un producto del catálogo, o crearlo.
  final Future<SupplierBoxProduct?> Function() onFind;
  final ValueChanged<List<SupplierPackPart>> onSave;
  final VoidCallback onClose;

  /// Costura de prueba.
  final Future<bool> Function(Uri url)? openLink;

  @override
  State<SupplierPackSheet> createState() => _SupplierPackSheetState();
}

class _SupplierPackSheetState extends State<SupplierPackSheet> {
  static const int _most = 6;

  late final List<SupplierPackPart> _parts = [
    for (final line in widget.box.packOf(widget.line))
      if (line.product case final product?)
        SupplierPackPart(product: product, units: line.units ?? 1),
  ];

  int get _packs => widget.line.packs ?? widget.line.quantity;

  /// Lo que se pagó por todos los paquetes.
  double get _paid => widget.box
      .packOf(widget.line)
      .fold(0, (sum, line) => sum + line.quantity * line.unit);

  /// Lo que cuesta una unidad: entre dos productos, el precio va por mitades.
  int _costOf(SupplierPackPart part) =>
      (_paid / _parts.length / (_packs * part.units)).round();

  Future<void> _find([int? at]) async {
    final product = await widget.onFind();
    if (!mounted || product == null) return;
    setState(() {
      if (at == null) {
        _parts.add(SupplierPackPart(product: product));
      } else {
        _parts[at] =
            SupplierPackPart(product: product, units: _parts[at].units);
      }
    });
  }

  void _setUnits(int at, int units) => setState(() {
        if (units >= 1) {
          _parts[at] = _parts[at].withUnits(units.clamp(1, 1000));
        } else if (_parts.length > 1) {
          _parts.removeAt(at);
        }
      });

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SupplierListingPhoto(url: line.photoUrl, size: 84),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SupplierListingFacts(
                        box: widget.box,
                        line: line,
                        touch: widget.touch,
                        openLink: widget.openLink,
                      ),
                    ),
                  ),
                  SizedBox.square(
                    dimension: 48,
                    child: IconButton(
                      key: const ValueKey('pack-close'),
                      tooltip: 'Cerrar',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, size: 21),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AISurfaceTitle(title: 'En cada paquete'),
                  AISurface.rows(children: [
                    for (final (index, part) in _parts.indexed) ...[
                      if (index > 0) const AISurfaceRule(),
                      _part(index, part),
                    ],
                    if (_parts.length < _most) ...[
                      if (_parts.isNotEmpty) const AISurfaceRule(),
                      _add(context),
                    ],
                  ]),
                  const SizedBox(height: 16),
                  VbButton(
                    key: const ValueKey('pack-save'),
                    label: 'Guardar',
                    expand: true,
                    onPressed: _parts.isEmpty
                        ? null
                        : () => widget.onSave(List.unmodifiable(_parts)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _part(int index, SupplierPackPart part) {
    final scheme = Theme.of(context).colorScheme;
    final change = widget.touch ? 48.0 : 32.0;
    return Padding(
      key: ValueKey('pack-part-$index'),
      padding: const EdgeInsets.fromLTRB(11, 9, 12, 9),
      child: Row(
        children: [
          StockCountPhoto(url: part.product.imageUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  part.product.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.27,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${supplierBoxUnits(_packs * part.units)} · '
                    '${cashMoney(_costOf(part))} cada una',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                SizedBox(
                  height: change,
                  child: Transform.translate(
                    offset: const Offset(-AILink.padding, 0),
                    child: AILink(
                      key: ValueKey('pack-change-$index'),
                      label: 'Cambiar',
                      touch: widget.touch,
                      onPressed: () => unawaited(_find(index)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          StockStepper(
            key: ValueKey('pack-units-$index'),
            value: part.units,
            label: '${part.product.name} en cada paquete',
            touch: widget.touch,
            onChanged: (units) => _setUnits(index, units),
          ),
        ],
      ),
    );
  }

  Widget _add(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('pack-add'),
        onTap: () => unawaited(_find()),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AISurface.inset,
              vertical: 12,
            ),
            child: Row(
              children: [
                Icon(Icons.add, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _parts.isEmpty ? 'Elegir producto' : 'Otro producto',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La foto de la publicación: es lo que hay que buscar en la caja.
class SupplierListingPhoto extends StatelessWidget {
  const SupplierListingPhoto({super.key, required this.url, this.size = 50});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final url = this.url;
    final without = Icon(
      Icons.inventory_2_outlined,
      size: size * 0.38,
      color: roles.faintForeground,
    );
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: url == null
              ? Theme.of(context).colorScheme.surfaceContainerHigh
              : Colors.white,
          borderRadius: BorderRadius.circular(size > 60 ? 14 : 11),
          border: Border.all(color: roles.hairline),
        ),
        child: url == null
            ? without
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, __, ___) => without,
              ),
      ),
    );
  }
}

/// Qué es, qué variante se compró, a cuánto salió cada paquete y la publicación.
class SupplierListingFacts extends StatelessWidget {
  const SupplierListingFacts({
    super.key,
    required this.box,
    required this.line,
    required this.touch,
    this.openLink,
  });

  final SupplierBox box;
  final SupplierBoxLine line;
  final bool touch;

  /// Costura de prueba.
  final Future<bool> Function(Uri url)? openLink;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final packs = line.packs ?? line.quantity;
    final paid = box
        .packOf(line)
        .fold<double>(0, (sum, line) => sum + line.quantity * line.unit);
    final variant = line.variant;
    final title = line.name ??
        (variant == null
            ? line.description
            : line.description.replaceFirst(' · $variant', ''));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15.5,
              height: 1.26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (variant != null) supplierBoxVariant(variant),
            packs == 1
                ? '1 paquete a ${cashMoney(paid.round())}'
                : '$packs paquetes a ${cashMoney((paid / packs).round())}',
          ].join(' · '),
          style: TextStyle(
            fontSize: 13.5,
            height: 1.35,
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (line.link case final link?)
          Transform.translate(
            offset: const Offset(-AILink.padding, 0),
            child: AILink(
              key: const ValueKey('pack-link'),
              label: 'Ver en ${box.supplier}',
              touch: touch,
              onPressed: () => unawaited((openLink ??
                  (url) => launchUrl(url,
                      mode: LaunchMode.externalApplication))(link)),
            ),
          ),
      ],
    );
  }
}
