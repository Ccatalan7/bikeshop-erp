import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/bike_pending_work.dart';
import '../services/chat_review_service.dart' show chatReviewMoney;
import 'job_line_row.dart';

/// «Ya no corre»: deja de estar pendiente en la bici, con su «Deshacer».
Future<void> dismissBikePendingWork(
  BuildContext context,
  BikePendingWorkController pending,
  BikePendingWork item,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final danger = VinabikeThemeRoles.of(context).danger.accent;
  Future<bool> mark({required bool dismissed}) async {
    try {
      await pending.dismiss(item, dismissed: dismissed);
      return true;
    } catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(BikePendingWorkService.describeError(error)),
        backgroundColor: danger,
      ));
      return false;
    }
  }

  if (!await mark(dismissed: true)) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text('Ya no corre · ${item.name}'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () => unawaited(mark(dismissed: false)),
      ),
      // Con acción, Flutter 3.38 lo deja fijo hasta cerrarlo.
      persist: false,
    ));
}

/// Lo que le falta a la bicicleta: lo que se sacó de un presupuesto, o de un
/// trabajo que se canceló, y nadie hizo después. Va con las mismas columnas
/// que las líneas del trabajo, para que el botón, el monto y el menú queden
/// uno debajo del otro.
///
/// Lo que salió del trabajo que se mira parte cerrado en una sola franja; lo
/// de antes parte abierto, porque es lo que hay que ofrecer.
class BikePendingWorkBlock extends StatefulWidget {
  const BikePendingWorkBlock({
    super.key,
    required this.group,
    this.onAdd,
    this.onDismiss,
    this.onOpenJob,
    this.addedKeys = const {},
    this.busyKeys = const {},
    this.enabled = true,
    this.compact = false,
    this.initiallyOpen,
    this.now,
  });

  final BikePendingGroup group;

  /// Pone la línea en el trabajo. Nulo: sólo se mira.
  final ValueChanged<BikePendingWork>? onAdd;

  /// «Ya no corre».
  final ValueChanged<BikePendingWork>? onDismiss;

  /// Abre el trabajo de donde salió.
  final ValueChanged<BikePendingWork>? onOpenJob;

  /// Las que ya están puestas en el trabajo, sin guardar.
  final Set<String> addedKeys;

  /// Las que se están poniendo.
  final Set<String> busyKeys;

  /// En falso, ningún botón se toca: el trabajo se está volviendo a leer.
  final bool enabled;

  /// Teléfono: sin miniatura y con objetivos de 48.
  final bool compact;
  final bool? initiallyOpen;
  final DateTime? now;

  /// Cuántas se ven antes de «Ver N más».
  static const int visibleRows = 5;

  static const double buttonWidth = 98;

  @override
  State<BikePendingWorkBlock> createState() => _BikePendingWorkBlockState();
}

class _BikePendingWorkBlockState extends State<BikePendingWorkBlock> {
  late bool _open = widget.initiallyOpen ?? !widget.group.sameJob;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.group.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final rest = items.length - BikePendingWorkBlock.visibleRows;
    final shown = !_open
        ? const <BikePendingWork>[]
        // Uno solo de más se muestra: «Ver 1 más» ocupa lo mismo.
        : _all || rest <= 1
            ? items
            : items.take(BikePendingWorkBlock.visibleRows).toList();
    return Container(
      key: ValueKey('bike-pending-${widget.group.first.jobId}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Header(
            group: widget.group,
            addedKeys: widget.addedKeys,
            open: _open,
            compact: widget.compact,
            now: widget.now,
            onToggle: () => setState(() => _open = !_open),
          ),
          for (final item in shown)
            _Row(
              key: ValueKey('bike-pending-line-${item.key}'),
              item: item,
              untold: widget.group.untold,
              compact: widget.compact,
              added: widget.addedKeys.contains(item.key),
              busy: widget.busyKeys.contains(item.key),
              onAdd: widget.onAdd == null ||
                      !widget.enabled ||
                      widget.busyKeys.contains(item.key)
                  ? null
                  : () => widget.onAdd!(item),
              showAdd: widget.onAdd != null,
              onOpenJob: widget.onOpenJob == null || item.sameJob
                  ? null
                  : () => widget.onOpenJob!(item),
              onDismiss: widget.onDismiss == null
                  ? null
                  : () => widget.onDismiss!(item),
            ),
          if (_open && !_all && rest > 1)
            _MoreRow(
              count: rest,
              compact: widget.compact,
              onTap: () => setState(() => _all = true),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.group,
    required this.addedKeys,
    required this.open,
    required this.compact,
    required this.onToggle,
    this.now,
  });

  final BikePendingGroup group;
  final Set<String> addedKeys;
  final bool open;
  final bool compact;
  final VoidCallback onToggle;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final heading = bikePendingHeading(group, now: now);
    // Cuenta lo que falta: la que ya se puso se suma arriba, en el trabajo.
    final left = group.without(addedKeys);
    final count = left.length;
    final amount = count == 0
        ? 'Agregado'
        : chatReviewMoney(BikePendingGroup.amountOf(left));
    final jobNumber = group.sameJob ? null : group.first.jobNumber;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final title = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: heading,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          TextSpan(
            text: [
              if (count > 0) '$count',
              if (group.untold) 'no se ofreció',
              if (jobNumber != null) jobNumber,
            ].map((fact) => '  ·  $fact').join(),
            style: muted,
          ),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label: [
        heading,
        if (count > 0) '$count ${count == 1 ? 'línea' : 'líneas'}',
        if (group.untold) 'no se ofreció',
        amount,
      ].join(', '),
      child: Material(
        color: scheme.surfaceContainerLow,
        child: InkWell(
          onTap: onToggle,
          child: Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(14, 4, 4, 4)
                : const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 40 : 36),
              child: Row(
                children: [
                  if (!compact)
                    const SizedBox(width: JobLineRow.thumbSize + 14),
                  Expanded(child: title),
                  const SizedBox(width: 8),
                  Text(
                    amount,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(
                    width: compact ? 48 : JobLineRow.menuWidth,
                    child: Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: scheme.onSurfaceVariant,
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

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.item,
    required this.untold,
    required this.compact,
    required this.added,
    required this.busy,
    required this.showAdd,
    this.onAdd,
    this.onOpenJob,
    this.onDismiss,
  });

  final BikePendingWork item;

  /// El encabezado ya dice que nada de esto se ofreció.
  final bool untold;
  final bool compact;
  final bool added;
  final bool busy;
  final bool showAdd;
  final VoidCallback? onAdd;
  final VoidCallback? onOpenJob;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final service = item.line.itemType == 'service';
    final facts = bikePendingFacts(item, untold: untold);
    final price = bikePendingPrice(item);
    final total = chatReviewMoney(item.amount);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // En el teléfono el monto va debajo del nombre; en la tabla, en su
    // columna, y abajo sólo «2 × $22.000».
    final below = [
      if (compact) item.quantity == 1 ? total : '$price · $total',
      if (!compact && item.quantity != 1) price,
      if (facts.isNotEmpty) facts,
    ].join(' · ');
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        if (below.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(below, style: muted),
        ],
      ],
    );
    final button = !showAdd
        ? null
        : SizedBox(
            width: BikePendingWorkBlock.buttonWidth,
            child: VbButton(
              key: ValueKey('bike-pending-add-${item.key}'),
              label: added ? 'Agregado' : 'Agregar',
              variant: VbButtonVariant.secondary,
              density: compact ? VbDensity.touch : VbDensity.compact,
              expand: true,
              busy: busy,
              semanticLabel: '${added ? 'Agregado' : 'Agregar'}: ${item.name}',
              onPressed: added ? null : onAdd,
            ),
          );
    final actions = [
      if (onOpenJob != null)
        (
          key: 'bike-pending-open-${item.key}',
          label: 'Abrir ${item.jobNumber ?? 'el trabajo'}',
          run: onOpenJob!,
        ),
      if (onDismiss != null)
        (
          key: 'bike-pending-dismiss-${item.key}',
          label: 'Ya no corre',
          run: onDismiss!,
        ),
    ];
    final menu = SizedBox(
      width: actions.isEmpty && compact
          ? 10
          : compact
              ? 48
              : JobLineRow.menuWidth,
      child: actions.isEmpty
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: _Menu(item: item, compact: compact, actions: actions),
            ),
    );
    return Semantics(
      container: true,
      label: [item.name, if (below.isNotEmpty) below, if (!compact) total]
          .join(', '),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Padding(
          padding: compact
              ? const EdgeInsets.fromLTRB(14, 8, 4, 8)
              : const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              if (!compact) ...[
                SizedBox.square(
                  dimension: JobLineRow.thumbSize,
                  child: Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      service
                          ? Icons.handyman_outlined
                          : Icons.inventory_2_outlined,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(child: body),
              if (button != null) ...[const SizedBox(width: 12), button],
              if (!compact)
                SizedBox(
                  width: JobLineRow.totalWidth,
                  child: Text(
                    total,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              menu,
            ],
          ),
        ),
      ),
    );
  }
}

typedef _Action = ({String key, String label, VoidCallback run});

/// Los tres puntos, del mismo tamaño y en el mismo lugar que los de la tabla
/// ([JobLineRow]), y con nombre para el lector de pantalla.
class _Menu extends StatefulWidget {
  const _Menu({
    required this.item,
    required this.compact,
    required this.actions,
  });

  final BikePendingWork item;
  final bool compact;
  final List<_Action> actions;

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  final GlobalKey<PopupMenuButtonState<int>> _button = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final size = widget.compact ? 48.0 : 36.0;
    return Semantics(
      container: true,
      button: true,
      label: 'Acciones de ${widget.item.name}',
      onTap: () => _button.currentState?.showButtonMenu(),
      excludeSemantics: true,
      child: KeyedSubtree(
        key: ValueKey('bike-pending-menu-${widget.item.key}'),
        child: PopupMenuButton<int>(
          key: _button,
          tooltip: 'Acciones',
          icon: Icon(
            Icons.more_horiz,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          constraints: const BoxConstraints(minWidth: 168),
          style: IconButton.styleFrom(minimumSize: Size(size, size)),
          onSelected: (index) => widget.actions[index].run(),
          itemBuilder: (context) => [
            for (final (index, action) in widget.actions.indexed)
              PopupMenuItem<int>(
                key: ValueKey(action.key),
                value: index,
                height: widget.compact ? 48 : 40,
                child: Text(action.label),
              ),
          ],
        ),
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.count,
    required this.compact,
    required this.onTap,
  });

  final int count;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: Border(top: BorderSide(color: scheme.outlineVariant)),
      child: InkWell(
        key: const ValueKey('bike-pending-more'),
        onTap: onTap,
        child: SizedBox(
          height: compact ? 48 : 40,
          child: Padding(
            padding: EdgeInsets.only(
              left: compact ? 14 : 16 + JobLineRow.thumbSize + 14,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Ver $count más',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
