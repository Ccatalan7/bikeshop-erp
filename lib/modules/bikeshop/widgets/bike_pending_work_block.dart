import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/bike_pending_work.dart';
import '../services/chat_review_service.dart' show chatReviewMoney;
import '../services/job_diagnosis_gaps.dart';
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

/// «No hace falta»: el diagnóstico deja de pedirlo, con su «Deshacer».
Future<void> dismissJobDiagnosisGap(
  BuildContext context,
  JobDiagnosisGapController gaps,
  BikePendingWork item,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final danger = VinabikeThemeRoles.of(context).danger.accent;
  Future<bool> mark({required bool dismissed}) async {
    try {
      await gaps.dismiss(item, dismissed: dismissed);
      return true;
    } catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(JobDiagnosisGapService.describeError(error)),
        backgroundColor: danger,
      ));
      return false;
    }
  }

  if (!await mark(dismissed: true)) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text('No hace falta · ${item.name}'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () => unawaited(mark(dismissed: false)),
      ),
      persist: false,
    ));
}

/// Lo que le falta a la bicicleta: lo que se sacó de un presupuesto, o de un
/// trabajo que se canceló, y nadie hizo después; y lo que pidió el cliente o
/// pide el diagnóstico y nadie puso. Va con las mismas columnas que las líneas
/// del trabajo, para que el botón, el monto y el menú queden uno debajo del
/// otro.
///
/// Lo que salió del trabajo que se mira parte cerrado en una sola franja; lo
/// demás parte abierto, porque es lo que hay que ofrecer.
class BikePendingWorkBlock extends StatefulWidget {
  const BikePendingWorkBlock({
    super.key,
    required this.group,
    this.heading,
    this.dismissLabel = 'Ya no corre',
    this.loadOptions,
    this.onPick,
    this.onSearch,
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

  /// `Lo que pidió`, `El diagnóstico pide`. Sin él, el encabezado sale del
  /// grupo.
  final String? heading;

  /// Cómo se llama dejar de pedirlo: «Ya no corre», «No hace falta».
  final String dismissLabel;

  /// Con qué se resuelve lo que se pidió. Sin él, esas filas sólo se miran.
  final Future<List<JobDiagnosisOption>> Function(BikePendingWork item)?
      loadOptions;

  /// Pone en el trabajo lo que se eligió.
  final void Function(BikePendingWork item, JobDiagnosisOption option)? onPick;

  /// «Buscar otro», en el catálogo.
  final ValueChanged<BikePendingWork>? onSearch;

  /// Pone la línea en el trabajo. Nulo: sólo se mira.
  final ValueChanged<BikePendingWork>? onAdd;

  /// Deja de pedirlo.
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
  late bool _open = widget.initiallyOpen ??
      (!widget.group.sameJob || widget.group.first.gap != null);
  bool _all = false;

  /// De cuál se está eligiendo con qué resolverla.
  String? _choosing;

  bool get _chooses => widget.loadOptions != null && widget.onPick != null;

  void _choose(BikePendingWork item) =>
      setState(() => _choosing = _choosing == item.key ? null : item.key);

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
      ),
      // Encima: una fila con fondo propio taparía el borde en las esquinas. El
      // punto que ocupa se deja aparte, para seguir en las columnas de la tabla.
      padding: const EdgeInsets.all(1),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Header(
            group: widget.group,
            heading: widget.heading,
            addedKeys: widget.addedKeys,
            open: _open,
            compact: widget.compact,
            now: widget.now,
            onToggle: () => setState(() => _open = !_open),
          ),
          for (final item in shown) ...[
            _Row(
              key: ValueKey('bike-pending-line-${item.key}'),
              item: item,
              // El encabezado «El diagnóstico pide» ya dice que no se ofreció.
              untold: widget.group.untold,
              compact: widget.compact,
              added: widget.addedKeys.contains(item.key),
              busy: widget.busyKeys.contains(item.key),
              choosing: _choosing == item.key,
              onAdd: !widget.enabled || widget.busyKeys.contains(item.key)
                  ? null
                  : switch (item.gap) {
                      BikePendingGap(:final best?) => () =>
                          widget.onPick!(item, best),
                      _? => () => _choose(item),
                      null =>
                        widget.onAdd == null ? null : () => widget.onAdd!(item),
                    },
              showAdd: item.gap != null ? _chooses : widget.onAdd != null,
              onChoose: !_chooses ||
                      item.gap?.best == null ||
                      widget.addedKeys.contains(item.key)
                  ? null
                  : () => _choose(item),
              onOpenJob: widget.onOpenJob == null || item.sameJob
                  ? null
                  : () => widget.onOpenJob!(item),
              dismissLabel: widget.dismissLabel,
              // Lo de un trabajo sin guardar todavía no se puede descartar.
              onDismiss: widget.onDismiss == null ||
                      (item.gap != null && item.gap!.jobBikeId == null)
                  ? null
                  : () => widget.onDismiss!(item),
            ),
            if (_chooses &&
                _choosing == item.key &&
                !widget.addedKeys.contains(item.key))
              _Options(
                key: ValueKey('bike-pending-options-${item.key}'),
                item: item,
                compact: widget.compact,
                busy: widget.busyKeys.contains(item.key),
                load: () => widget.loadOptions!(item),
                onPick: (option) => widget.onPick!(item, option),
                onSearch: widget.onSearch == null
                    ? null
                    : () {
                        setState(() => _choosing = null);
                        widget.onSearch!(item);
                      },
              ),
          ],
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
    this.heading,
    this.now,
  });

  final BikePendingGroup group;
  final String? heading;
  final Set<String> addedKeys;
  final bool open;
  final bool compact;
  final VoidCallback onToggle;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final heading = this.heading ?? bikePendingHeading(group, now: now);
    // «El diagnóstico pide» ya dice que nadie lo ofreció.
    final untold = this.heading == null && group.untold;
    // Cuenta lo que falta: la que ya se puso se suma arriba, en el trabajo.
    final left = group.without(addedKeys);
    final count = left.length;
    final amount = count == 0 ? 'Agregado' : bikePendingSum(left);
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
              if (untold) 'no se ofreció',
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
        if (untold) 'no se ofreció',
        if (amount.isNotEmpty) amount,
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
    this.choosing = false,
    this.dismissLabel = 'Ya no corre',
    this.onAdd,
    this.onChoose,
    this.onOpenJob,
    this.onDismiss,
  });

  final BikePendingWork item;

  /// Se está eligiendo con qué resolverla.
  final bool choosing;
  final String dismissLabel;

  /// El encabezado ya dice que nada de esto se ofreció.
  final bool untold;
  final bool compact;
  final bool added;
  final bool busy;
  final bool showAdd;
  final VoidCallback? onAdd;

  /// Ver con qué más se puede resolver, si ya trae lo que se agrega.
  final VoidCallback? onChoose;
  final VoidCallback? onOpenJob;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final best = item.gap?.best;
    final name = best?.name ?? item.name;
    final service = best?.service ?? item.line.itemType == 'service';
    final facts = bikePendingFacts(item, untold: untold);
    final total = bikePendingCost(item);
    final priced = total.isNotEmpty;
    final price = bikePendingPrice(item);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // En el teléfono el monto va debajo del nombre; en la tabla, en su
    // columna, y abajo sólo «2 × $22.000».
    final below = [
      if (compact && priced) item.quantity == 1 ? total : '$price · $total',
      if (!compact && priced && item.quantity != 1) price,
      if (facts.isNotEmpty) facts,
    ].join(' · ');
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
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
    final label = added
        ? 'Agregado'
        : item.gap == null || best != null
            ? 'Agregar'
            : choosing
                ? 'Cerrar'
                : 'Elegir';
    final button = !showAdd
        ? null
        : SizedBox(
            width: BikePendingWorkBlock.buttonWidth,
            child: VbButton(
              key: ValueKey('bike-pending-add-${item.key}'),
              label: label,
              variant: VbButtonVariant.secondary,
              density: compact ? VbDensity.touch : VbDensity.compact,
              expand: true,
              busy: busy,
              semanticLabel: '$label: $name',
              onPressed: added ? null : onAdd,
            ),
          );
    final actions = [
      if (onChoose != null)
        (
          key: 'bike-pending-choose-${item.key}',
          label: choosing ? 'Cerrar opciones' : 'Otras opciones',
          run: onChoose!,
        ),
      if (onOpenJob != null)
        (
          key: 'bike-pending-open-${item.key}',
          label: 'Abrir ${item.jobNumber ?? 'el trabajo'}',
          run: onOpenJob!,
        ),
      if (onDismiss != null)
        (
          key: 'bike-pending-dismiss-${item.key}',
          label: dismissLabel,
          run: onDismiss!,
        ),
    ];
    final menu = SizedBox(
      // Con un botón, su lugar se guarda aunque no haya menú: los botones van
      // en una sola columna.
      width: !compact
          ? JobLineRow.menuWidth
          : actions.isEmpty && button == null
              ? 10
              : 48,
      child: actions.isEmpty
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: _Menu(
                item: item,
                name: name,
                compact: compact,
                actions: actions,
              ),
            ),
    );
    return Semantics(
      container: true,
      label: [
        name,
        if (below.isNotEmpty) below,
        if (!compact && priced) total,
      ].join(', '),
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

/// Lo que hay para resolver lo que pide el diagnóstico, en las mismas
/// columnas: «Agregar» y el monto por las piezas que faltan.
class _Options extends StatefulWidget {
  const _Options({
    super.key,
    required this.item,
    required this.compact,
    required this.busy,
    required this.load,
    required this.onPick,
    this.onSearch,
  });

  final BikePendingWork item;
  final bool compact;
  final bool busy;
  final Future<List<JobDiagnosisOption>> Function() load;
  final ValueChanged<JobDiagnosisOption> onPick;
  final VoidCallback? onSearch;

  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  List<JobDiagnosisOption>? _options;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    List<JobDiagnosisOption>? options;
    try {
      options = await widget.load();
    } catch (error) {
      debugPrint('Could not read the options of a diagnosis gap: $error');
    }
    if (!mounted) return;
    setState(() {
      _options = options;
      _failed = options == null;
    });
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = widget.compact;
    final quantity = widget.item.quantity;
    final options = _options;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final left = compact ? 14.0 : 16 + JobLineRow.thumbSize + 14;

    Widget option(JobDiagnosisOption option) {
      final install = option.service ? 0.0 : widget.item.gap?.install ?? 0;
      final price = option.price + install;
      final total = chatReviewMoney(price * quantity);
      final facts = [
        if (quantity != 1)
          '${bikePendingQuantity(quantity)} × ${chatReviewMoney(price)}',
        if (compact) total,
        if (install > 0) 'con instalación',
        if (option.stock case final stock?) bikePendingStock(stock),
      ].join(' · ');
      return Semantics(
        key: ValueKey('bike-pending-option-${option.productId}'),
        container: true,
        label: [option.name, if (facts.isNotEmpty) facts, if (!compact) total]
            .join(', '),
        child: Padding(
          padding: EdgeInsets.fromLTRB(left, 6, compact ? 4 : 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      option.name,
                      maxLines: compact ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurface),
                    ),
                    if (facts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(facts, style: muted),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: BikePendingWorkBlock.buttonWidth,
                child: VbButton(
                  key: ValueKey('bike-pending-pick-${option.productId}'),
                  label: 'Agregar',
                  variant: VbButtonVariant.secondary,
                  density: compact ? VbDensity.touch : VbDensity.compact,
                  expand: true,
                  semanticLabel: 'Agregar: ${option.name}',
                  onPressed: widget.busy ? null : () => widget.onPick(option),
                ),
              ),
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
              // El lugar de los tres puntos de arriba: los botones, en una
              // sola columna.
              SizedBox(width: compact ? 48 : JobLineRow.menuWidth),
            ],
          ),
        ),
      );
    }

    Widget link(String key, String label, VoidCallback onTap) => InkWell(
          key: ValueKey(key),
          onTap: onTap,
          child: SizedBox(
            height: compact ? 48 : 40,
            child: Padding(
              padding: EdgeInsets.only(left: left),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );

    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (options == null && !_failed)
            const LinearProgressIndicator(minHeight: 2),
          for (final item in options ?? const <JobDiagnosisOption>[])
            option(item),
          if (_failed || (options?.isEmpty ?? false))
            Padding(
              padding: EdgeInsets.fromLTRB(left, 10, 14, 4),
              child: Text(
                _failed
                    ? 'No se pudo leer el catálogo'
                    : 'Sin opciones en el catálogo',
                style: muted,
              ),
            ),
          if (_failed) link('bike-pending-retry', 'Reintentar', _retry),
          if ((_failed || options != null) && widget.onSearch != null)
            link('bike-pending-search', 'Buscar otro', widget.onSearch!),
        ],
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
    required this.name,
    required this.compact,
    required this.actions,
  });

  final BikePendingWork item;
  final String name;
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
      label: 'Acciones de ${widget.name}',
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
