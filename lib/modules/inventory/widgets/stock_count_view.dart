import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/widgets/cash_count_parts.dart' show CashDisclosure;
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/stock_count.dart';
import '../services/stock_count_controller.dart';
import 'stock_count_parts.dart';

/// Contar la bodega de a un grupo (lienzo 5P3nShCQ9x4yBUCJeQ5afb, «Contar la
/// bodega»).
///
/// Se escribe lo que hay, sin ver cuánto dice el ERP: una cifra a la vista
/// empuja a darla por buena. Al guardar sale lo que cambió y el grupo que
/// sigue.
class StockCountView extends StatefulWidget {
  const StockCountView({
    super.key,
    required this.controller,
    required this.onSave,
    required this.onClose,
    required this.onPhoto,
    this.header,
  });

  final StockCountController controller;
  final VoidCallback onSave;
  final VoidCallback onClose;

  /// La foto en grande: varias cajas se parecen.
  final ValueChanged<StockCountItem> onPhoto;

  /// En el escritorio, el título con su flecha.
  final Widget? header;

  static const String title = 'Contar la bodega';

  /// La lista se lee de un vistazo: el número no queda lejos del nombre.
  static const double maxWidth = 760;
  static const double wideMin = 700;

  /// Cuántos grupos de los que vienen se muestran de entrada.
  static const int nextShown = 5;

  @override
  State<StockCountView> createState() => _StockCountViewState();
}

class _StockCountViewState extends State<StockCountView> {
  StockCountController get _controller => widget.controller;

  final ScrollController _scroll = ScrollController();
  final Map<String, FocusNode> _nodes = {};
  String? _group;
  bool _showsAll = false;
  bool _wasDone = false;
  bool _wasAsking = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(StockCountView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    _controller.addListener(_changed);
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final group = _controller.group?.key;
    // Otro grupo, o el resultado del que se guardó: se parte de arriba.
    final turned = group != _group || _controller.isDone != _wasDone;
    _group = group;
    _wasDone = _controller.isDone;
    if (turned) {
      _showsAll = false;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    // El número que pide un segundo toque puede haber quedado fuera de la vista.
    final asking = _controller.isAskingAny;
    if (asking && !_wasAsking) {
      _goTo(_fields.firstWhere(_controller.isAsking));
    }
    _wasAsking = asking;
    setState(() {});
  }

  FocusNode _nodeOf(StockCountItem item) => _nodes.putIfAbsent(
      item.id, () => FocusNode(debugLabel: 'stock-${item.id}'));

  /// Los campos que están a la vista, en orden.
  List<StockCountItem> get _fields => [
        ..._controller.items,
        if (_controller.isIdleOpen) ..._controller.idle,
      ];

  void _move(StockCountItem from, int by) {
    final fields = _fields;
    final to = fields.indexWhere((item) => item.id == from.id) + by;
    if (to < 0) return;
    if (to >= fields.length) return _nodeOf(from).unfocus();
    _goTo(fields[to]);
  }

  void _goTo(StockCountItem item) {
    final node = _nodeOf(item)..requestFocus();
    if (node.context case final context?) {
      unawaited(Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
      ));
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= StockCountView.wideMin;
            final side = wide ? 24.0 : 12.0;
            return Column(
              children: [
                if (widget.header case final header?)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: header,
                  ),
                Expanded(child: _body(context, wide: wide, side: side)),
                if (!wide && _controller.sheet != null)
                  _Bar(child: _actions(context, wide: false)),
              ],
            );
          },
        ),
      );

  Widget _body(
    BuildContext context, {
    required bool wide,
    required double side,
  }) {
    if (_controller.sheet == null) return _waiting(context);
    final children = _controller.group == null
        ? [const _Nothing(), if (wide) _actions(context, wide: true)]
        : _controller.isDone
            ? _result(context, _controller.saved!, wide: wide)
            : _counting(context, wide: wide);
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(
          side, widget.header == null ? 14 : 2, side, wide ? 32 : 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: StockCountView.maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }

  Widget _waiting(BuildContext context) {
    if (_controller.error == null) {
      return const Center(child: BrandedLoading(size: 96));
    }
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_outlined,
              size: 30, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(
            'No cargó',
            style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.secondary,
            onPressed: () => unawaited(_controller.retry()),
          ),
        ],
      ),
    );
  }

  // ── Contar ────────────────────────────────────────────────────────────────

  List<Widget> _counting(BuildContext context, {required bool wide}) {
    final items = _controller.items;
    final idle = _controller.idle;
    final open = _controller.isIdleOpen;
    final saved = _controller.saved;
    return [
      if (saved != null) ...[
        StockCountCard(saved: saved),
        const AISurfaceTitle(title: 'Se movieron al contar'),
      ] else if (widget.header == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Semantics(
            header: true,
            child: Text(
              _controller.group!.label,
              style: TextStyle(
                fontSize: 21,
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ),
      if (items.isNotEmpty)
        AISurface.rows(children: [
          for (final (index, item) in items.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _row(item, wide: wide, first: index == 0),
          ],
        ]),
      if (idle.isNotEmpty) ...[
        const SizedBox(height: 14),
        AISurface.rows(children: [
          CashDisclosure(
            icon: Icons.playlist_add,
            title: 'Sin stock en el ERP',
            trailing: '${idle.length}',
            open: open,
            onToggle: _controller.toggleIdle,
            children: const [],
          ),
          if (open)
            for (final item in idle) ...[
              const AISurfaceRule(),
              _row(item, wide: wide),
            ],
        ]),
      ],
      if (wide) _actions(context, wide: true),
      if (saved == null) ..._after(context),
    ];
  }

  Widget _row(StockCountItem item, {required bool wide, bool first = false}) =>
      StockCountRow(
        key: ValueKey('stock-count-${item.id}'),
        item: item,
        count: _controller.countOf(item),
        asking: _controller.isAsking(item),
        far: _controller.isFar(item),
        apart: _controller.apartOf(item),
        onApart: (value) => _controller.setApart(item, value),
        touch: !wide,
        enabled: !_controller.isSaving,
        focusNode: _nodeOf(item),
        // Con teclado, el primero parte listo.
        autofocus: wide && first,
        last: identical(item, _fields.last),
        onChanged: (count) => _controller.setCount(item, count),
        onNext: () => _move(item, 1),
        onPrevious: () => _move(item, -1),
        onPhoto: item.imageUrl == null ? null : () => widget.onPhoto(item),
      );

  /// Los grupos que siguen: quien está frente a otro estante parte por ahí.
  List<Widget> _after(BuildContext context) {
    final next = _controller.next;
    if (next.isEmpty) return const [];
    final shown = _showsAll ? next : next.take(StockCountView.nextShown);
    final left = next.length - shown.length;
    return [
      const AISurfaceTitle(title: 'Otros grupos'),
      AISurface.rows(children: [
        for (final (index, group) in shown.indexed) ...[
          if (index > 0) const AISurfaceRule.inner(),
          StockCountGroupRow(
            group: group,
            onTap: () => unawaited(_controller.open(group: group.key)),
          ),
        ],
        if (left > 0) ...[
          const AISurfaceRule.inner(),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset - AILink.padding,
              ),
              child: AILink(
                label: 'Ver los otros $left',
                touch: true,
                onPressed: () => setState(() => _showsAll = true),
              ),
            ),
          ),
        ],
      ]),
    ];
  }

  // ── Lo que dejó ───────────────────────────────────────────────────────────

  List<Widget> _result(
    BuildContext context,
    StockCountSaved saved, {
    required bool wide,
  }) =>
      [
        StockCountCard(saved: saved, label: _controller.group!.label),
        if (saved.changed.isNotEmpty) ...[
          AISurfaceTitle(
            title: 'Cambiaron',
            trailing: '${saved.changed.length}',
          ),
          AISurface.rows(children: [
            for (final (index, change) in saved.changed.indexed) ...[
              if (index > 0) const AISurfaceRule(),
              StockCountChangeRow(
                change: change,
                imageUrl: _controller.itemOf(change.id)?.imageUrl,
              ),
            ],
          ]),
        ],
        if (saved.shown > 0) ...[
          const SizedBox(height: 14),
          AISurface.rows(children: [
            StockCountFact(
              icon: Icons.storefront_outlined,
              title: 'Vuelven a la tienda',
              count: saved.shown,
            ),
          ]),
        ],
        if (wide) _actions(context, wide: true),
      ];

  // ── Los botones ───────────────────────────────────────────────────────────

  /// En el teléfono van al pie; en el escritorio, debajo de los números.
  Widget _actions(BuildContext context, {required bool wide}) {
    final controller = _controller;
    final List<Widget> buttons;
    if (controller.group == null || controller.isDone) {
      final next = controller.isDone ? controller.next.firstOrNull : null;
      final close = next == null
          ? _sized(
              wide,
              VbButton(
                key: const ValueKey('stock-count-done'),
                label: 'Listo',
                expand: !wide,
                onPressed: widget.onClose,
              ),
            )
          : AILink(
              key: const ValueKey('stock-count-done'),
              label: 'Listo',
              touch: !wide,
              onPressed: widget.onClose,
            );
      buttons = [
        if (next != null) ...[
          _sized(
            wide,
            VbButton(
              key: const ValueKey('stock-count-next'),
              label: 'Seguir · ${next.label}',
              expand: !wide,
              onPressed: () => unawaited(controller.open(group: next.key)),
            ),
          ),
          const SizedBox(width: 6),
        ],
        close,
      ];
    } else {
      buttons = [
        _sized(
          wide,
          VbButton(
            key: const ValueKey('stock-count-save'),
            label: controller.isSaving
                ? 'Guardando'
                : controller.isFarAny
                    ? 'Guardar igual'
                    : controller.isAskingAny
                        ? 'Confirmar'
                        : 'Guardar',
            busy: controller.isSaving,
            expand: !wide,
            onPressed: controller.canSave ? widget.onSave : null,
          ),
        ),
      ];
    }
    return Padding(
      padding: EdgeInsets.only(top: wide ? 16 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Un aviso flotante taparía el botón para reintentar.
          if (controller.saveError case final error?)
            StockCountFailure(
              message: describeSaveFailure(
                error,
                failed: 'No se guardó el conteo',
              ),
            ),
          Row(
            mainAxisAlignment:
                wide ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: wide ? buttons.reversed.toList() : buttons,
          ),
        ],
      ),
    );
  }

  Widget _sized(bool wide, Widget button) => wide
      ? Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 150),
            child: button,
          ),
        )
      : Expanded(child: button);
}

class _Bar extends StatelessWidget {
  const _Bar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: child,
          ),
        ),
      );
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 64),
      child: Column(
        children: [
          Icon(Icons.check, size: 30, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(
            'Nada por contar',
            style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
