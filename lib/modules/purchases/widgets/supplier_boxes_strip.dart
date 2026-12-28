import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import '../services/supplier_box_service.dart';

/// Sobre las compras: las cajas que están en el taller sin ingresar y lo que
/// viene en camino, para que nadie lo pida ni lo registre dos veces. Sin nada, no
/// ocupa lugar.
class SupplierBoxesStrip extends StatefulWidget {
  const SupplierBoxesStrip({
    super.key,
    required this.onOpen,
    this.service,
    this.clock = DateTime.now,
  });

  /// Abre la caja de un pedido.
  final ValueChanged<String> onOpen;

  /// Costuras de prueba.
  final SupplierBoxService? service;
  final DateTime Function() clock;

  static const double wideMin = 560;

  @override
  State<SupplierBoxesStrip> createState() => _SupplierBoxesStripState();
}

class _SupplierBoxesStripState extends State<SupplierBoxesStrip> {
  late final SupplierBoxService _service =
      widget.service ?? SupplierBoxService();
  SupplierBoxes _boxes = (here: const [], coming: const []);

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
      final boxes = await _service.waiting();
      if (mounted) setState(() => _boxes = boxes);
    } catch (error) {
      // La lista de compras sirve igual sin esto.
      debugPrint('[SupplierBox] waiting: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:here, :coming) = _boxes;
    if (here.isEmpty && coming.isEmpty) return const SizedBox.shrink();
    final now = widget.clock();
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= SupplierBoxesStrip.wideMin;
      final side = wide ? 16.0 : 12.0;
      return Padding(
        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (here.isNotEmpty) ...[
              AISurfaceTitle(
                title: 'En el taller, sin ingresar',
                trailing: '${here.length}',
              ),
              AISurface.rows(children: [
                for (final (index, arrived) in here.indexed) ...[
                  if (index > 0) const AISurfaceRule.inner(),
                  _Row(
                    key: ValueKey('box-here-${arrived.id}'),
                    icon: Icons.inventory_2_outlined,
                    title: 'Caja de ${arrived.supplier}',
                    facts: [
                      if (arrived.arrivedAt case final at?)
                        'llegó ${cashSinceDay(at, now: now)}',
                      if (arrived.lines > 0) _products(arrived.lines),
                    ],
                    total: arrived.total,
                    wide: wide,
                    label: 'Ingresar',
                    actionKey: ValueKey('box-enter-${arrived.id}'),
                    action: 'Ingresar la caja de ${arrived.supplier}',
                    onPressed: () => widget.onOpen(arrived.id),
                  ),
                ],
              ]),
            ],
            if (coming.isNotEmpty) ...[
              AISurfaceTitle(title: 'En camino', trailing: '${coming.length}'),
              AISurface.rows(children: [
                for (final (index, order) in coming.indexed) ...[
                  if (index > 0) const AISurfaceRule.inner(),
                  _Row(
                    key: ValueKey('box-coming-${order.id}'),
                    icon: Icons.local_shipping_outlined,
                    title: [
                      order.supplier,
                      if (order.ref case final ref?) ref,
                    ].join(' · '),
                    state: supplierBoxArrives(
                      on: order.arrivesOn,
                      lateDays: order.lateDays,
                      now: now,
                    ),
                    late: order.lateDays > 0,
                    facts: [
                      'pedido ${cashSinceDay(order.orderedAt, now: now)}',
                      if (order.lines > 0) _products(order.lines),
                    ],
                    total: order.total,
                    wide: wide,
                    label: 'Ver',
                    actionKey: ValueKey('box-see-${order.id}'),
                    action: 'Ver el pedido a ${order.supplier}',
                    onPressed: () => widget.onOpen(order.id),
                  ),
                ],
              ]),
            ],
          ],
        ),
      );
    });
  }

  static String _products(int count) =>
      count == 1 ? '1 producto' : '$count productos';
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    required this.facts,
    required this.total,
    required this.wide,
    required this.label,
    required this.actionKey,
    required this.action,
    required this.onPressed,
    this.state,
    this.late = false,
  });

  final IconData icon;
  final String title;

  /// En qué va, si todavía no llega.
  final String? state;
  final bool late;
  final List<String> facts;
  final int? total;
  final bool wide;
  final String label;
  final Key actionKey;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    const figures = [FontFeature.tabularFigures()];
    final money = switch (total) {
      final total? when total > 0 => cashMoney(total),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(AISurface.inset, 9, 12, 9),
      child: Row(
        children: [
          Icon(icon, size: 20, color: roles.faintForeground),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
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
                Text.rich(
                  TextSpan(children: [
                    if (state case final state?)
                      TextSpan(
                        text: facts.isEmpty ? state : '$state · ',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: late
                              ? roles.warning.onContainer
                              : scheme.onSurface,
                        ),
                      ),
                    TextSpan(
                      text: [
                        ...facts,
                        if (money != null && !wide) money,
                      ].join(' · '),
                    ),
                  ]),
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
          if (wide && money != null) ...[
            const SizedBox(width: 12),
            Text(
              money,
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
            key: actionKey,
            label: label,
            busy: false,
            touch: !wide,
            width: AIRowButton.columnWidth,
            semanticLabel: action,
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }
}
