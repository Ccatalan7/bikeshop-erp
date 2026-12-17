import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/supplier_box.dart';
import '../services/supplier_box_service.dart';

/// Las cajas que ya están en el taller y nadie ha ingresado, sobre las compras.
/// Sin ninguna, no ocupa lugar.
class SupplierBoxesStrip extends StatefulWidget {
  const SupplierBoxesStrip({
    super.key,
    required this.onEnter,
    this.service,
    this.clock = DateTime.now,
  });

  final ValueChanged<SupplierBoxArrived> onEnter;

  /// Costuras de prueba.
  final SupplierBoxService? service;
  final DateTime Function() clock;

  static const double maxWidth = 900;
  static const double wideMin = 560;

  @override
  State<SupplierBoxesStrip> createState() => _SupplierBoxesStripState();
}

class _SupplierBoxesStripState extends State<SupplierBoxesStrip> {
  late final SupplierBoxService _service =
      widget.service ?? SupplierBoxService();
  List<SupplierBoxArrived> _boxes = const [];

  @override
  void initState() {
    super.initState();
    SupplierBoxService.changes.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    SupplierBoxService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final boxes = await _service.arrived();
      if (mounted) setState(() => _boxes = boxes);
    } catch (error) {
      // La lista de compras sirve igual sin esto.
      debugPrint('[SupplierBox] arrived: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_boxes.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= SupplierBoxesStrip.wideMin;
      final side = wide ? 16.0 : 12.0;
      return Padding(
        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: SupplierBoxesStrip.maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                AISurfaceTitle(
                  title: 'En el taller, sin ingresar',
                  trailing: '${_boxes.length}',
                ),
                AISurface.rows(children: [
                  for (final (index, arrived) in _boxes.indexed) ...[
                    if (index > 0) const AISurfaceRule.inner(),
                    _Row(
                      box: arrived,
                      now: widget.clock(),
                      wide: wide,
                      onEnter: () => widget.onEnter(arrived),
                    ),
                  ],
                ]),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.box,
    required this.now,
    required this.wide,
    required this.onEnter,
  });

  final SupplierBoxArrived box;
  final DateTime now;
  final bool wide;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const figures = [FontFeature.tabularFigures()];
    final total = switch (box.total) {
      final total? when total > 0 => cashMoney(total),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(AISurface.inset, 9, 12, 9),
      child: Row(
        children: [
          Icon(
            Icons.inventory_2_outlined,
            size: 20,
            color: VinabikeThemeRoles.of(context).faintForeground,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Caja de ${box.supplier}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  [
                    if (box.arrivedAt case final at?)
                      'llegó ${cashSinceDay(at, now: now)}',
                    if (box.lines > 0)
                      box.lines == 1 ? '1 producto' : '${box.lines} productos',
                    if (total != null && !wide) total,
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: figures,
                  ),
                ),
              ],
            ),
          ),
          if (wide && total != null) ...[
            const SizedBox(width: 12),
            Text(
              total,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: scheme.onSurface,
                fontFeatures: figures,
              ),
            ),
          ],
          const SizedBox(width: 14),
          AIRowButton(
            key: ValueKey('box-enter-${box.id}'),
            label: 'Ingresar',
            busy: false,
            touch: !wide,
            width: AIRowButton.columnWidth,
            semanticLabel: 'Ingresar la caja de ${box.supplier}',
            onPressed: onEnter,
          ),
        ],
      ),
    );
  }
}
