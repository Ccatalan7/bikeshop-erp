import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../themes/vinabike_theme_roles.dart';
import 'record_peek.dart';
import 'workspace_shell_scope.dart';

/// Cuál registro de una lista está abierto al lado, y cuál es su fila.
///
/// Lo tiene la superficie que dibuja la lista. Las filas ([RecordPeekRow]) lo
/// abren y se marcan solas; [RecordPeekBeside] muestra el bloque.
class RecordPeekController extends ChangeNotifier {
  Object? _openId;
  final Map<Object, GlobalKey> _rowKeys = {};

  /// El registro abierto, o null.
  Object? get openId => _openId;

  bool isOpen(Object id) => _openId == id;

  /// La llave de la fila de [id]: el bloque apunta a ella.
  GlobalKey rowKey(Object id) =>
      _rowKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'fila $id'));

  void open(Object id) {
    if (_openId == id) return;
    _openId = id;
    notifyListeners();
  }

  /// La fila abierta, tocada de nuevo, se cierra.
  void toggle(Object id) => isOpen(id) ? close() : open(id);

  void close() {
    if (_openId == null) return;
    _openId = null;
    notifyListeners();
  }
}

/// Cómo se está mostrando el registro, y cómo se cierra.
class RecordPeekHost {
  const RecordPeekHost({required this.close, required this.beside});

  final VoidCallback close;

  /// `true` en el bloque que flota al lado; `false` en la hoja del teléfono o
  /// el panel de una ventana angosta.
  final bool beside;
}

/// «Ver sin salir», al lado de la lista: la fila que se toca abre su registro
/// en un bloque que flota a la izquierda de [child], con una punta hacia la
/// fila. La lista queda a la vista y entera: tocar otra fila cambia el bloque,
/// ↑ y ↓ pasan de una a otra, y ✕, Esc o un clic fuera lo cierran. Nada se
/// oscurece y nada de lo demás se bloquea.
///
/// Sin lugar al lado (teléfono, ventana angosta) el mismo contenido sale por
/// [showRecordPeek].
///
/// El dueño, 2026-12-14, sobre la tarjeta de existencias de un producto: «haz
/// que esos movimientos sean cliqueables… que uno pueda acceder a esas
/// facturas o detalles como floating block, sin navegar afuera».
///
/// Usa un `OverlayEntry` y no un `OverlayPortal`: uno visible dentro de un
/// `LayoutBuilder` (la lista de Productos lo es) tumba el módulo al cambiar el
/// ancho de la ventana (`A _RenderLayoutBuilder was mutated in performLayout`,
/// medido el 2026-08-01).
class RecordPeekBeside extends StatefulWidget {
  const RecordPeekBeside({
    super.key,
    required this.controller,
    required this.order,
    required this.semanticLabel,
    required this.builder,
    required this.child,
    this.width = 452,
  });

  final RecordPeekController controller;

  /// Los registros en el orden en que se ven, para ↑ y ↓.
  final List<Object> order;

  /// Cómo se anuncia el bloque de un registro.
  final String Function(Object id) semanticLabel;

  final Widget Function(BuildContext context, Object id, RecordPeekHost host)
      builder;

  /// La lista. El bloque se pone a su izquierda.
  final Widget child;

  /// Ancho del bloque cuando hay lugar; se angosta hasta [minWidth].
  final double width;

  static const double minWidth = 348;

  static const Key blockKey = Key('record-peek-beside');

  @override
  State<RecordPeekBeside> createState() => _RecordPeekBesideState();
}

class _RecordPeekBesideState extends State<RecordPeekBeside> {
  final Object _tapGroup = Object();
  final FocusNode _blockFocus = FocusNode(debugLabel: 'RecordPeekBeside');
  final ValueNotifier<_BesideGeometry> _geometry =
      ValueNotifier(_BesideGeometry.none);

  OverlayEntry? _entry;
  FocusNode? _returnFocus;
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(covariant RecordPeekBeside oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    if (_entry == null) return;
    // La lista se releyó: el registro abierto pudo salir de ella.
    _afterFrame(() {
      final open = widget.controller.openId;
      if (open != null && !widget.order.contains(open)) {
        widget.controller.close();
      } else {
        _entry?.markNeedsBuild();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Otra página o un diálogo se abrió encima: el bloque vive en el mismo
    // overlay y quedaría sobre él.
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (!current && _entry != null) _afterFrame(widget.controller.close);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _removeEntry();
    _blockFocus.dispose();
    _geometry.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  void _sync() {
    if (!mounted) return;
    final id = widget.controller.openId;
    if (id == null) {
      if (_entry == null) return;
      setState(_removeEntry);
      return;
    }
    if (_sheetOpen) return;
    final geometry = _measure();
    if (_entry != null) {
      if (geometry != null) _geometry.value = geometry;
      _entry!.markNeedsBuild();
      return;
    }
    if (geometry == null || geometry.room < RecordPeekBeside.minWidth) {
      unawaited(_showSheet(id));
      return;
    }
    setState(() => _insertEntry(geometry));
  }

  void _insertEntry(_BesideGeometry geometry) {
    _geometry.value = geometry;
    _returnFocus = FocusManager.instance.primaryFocus;
    final entry = OverlayEntry(builder: _buildEntry);
    _entry = entry;
    Overlay.of(context).insert(entry);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _entry == entry) _blockFocus.requestFocus();
      })
      ..addPostFrameCallback(_track);
  }

  void _removeEntry() {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    _returnFocus = null;
    entry
      ..remove()
      ..dispose();
  }

  Future<void> _showSheet(Object id) async {
    _sheetOpen = true;
    try {
      await showRecordPeek(
        context,
        hugContent: true,
        builder: (context, close) => Semantics(
          container: true,
          explicitChildNodes: true,
          label: widget.semanticLabel(id),
          child: widget.builder(
            context,
            id,
            RecordPeekHost(close: close, beside: false),
          ),
        ),
      );
    } finally {
      _sheetOpen = false;
      if (mounted) widget.controller.close();
    }
  }

  /// Dónde está la lista y la fila abierta, en las coordenadas del overlay.
  /// Se transforman las dos esquinas: la app entera puede ir a escala
  /// (`WindowZoomScope`).
  _BesideGeometry? _measure() {
    final overlayBox = Overlay.maybeOf(context)?.context.findRenderObject();
    final panelBox = context.findRenderObject();
    if (overlayBox is! RenderBox ||
        panelBox is! RenderBox ||
        !panelBox.attached ||
        !panelBox.hasSize) {
      return null;
    }
    Rect rectOf(RenderBox box) => Rect.fromPoints(
          box.localToGlobal(Offset.zero, ancestor: overlayBox),
          box.localToGlobal(
            box.size.bottomRight(Offset.zero),
            ancestor: overlayBox,
          ),
        );
    final panel = rectOf(panelBox);
    double? rowCenter;
    final id = widget.controller.openId;
    final rowBox = id == null
        ? null
        : widget.controller.rowKey(id).currentContext?.findRenderObject();
    if (rowBox is RenderBox && rowBox.attached && rowBox.hasSize) {
      final center = rectOf(rowBox).center.dy;
      if (center >= panel.top && center <= panel.bottom) rowCenter = center;
    }
    return _BesideGeometry(panelLeft: panel.left, rowCenter: rowCenter);
  }

  /// Después de cada cuadro que se dibuja mientras está abierto: si la lista
  /// se desplazó, el panel cambió de ancho o la ventana de tamaño, el bloque
  /// los sigue. No pide cuadros por su cuenta.
  void _track(Duration _) {
    if (!mounted || _entry == null) return;
    final geometry = _measure();
    if (geometry != null) {
      if (geometry.room < RecordPeekBeside.minWidth) {
        widget.controller.close();
        return;
      }
      _geometry.value = geometry;
    }
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  void _step(int delta) {
    final order = widget.order;
    final open = widget.controller.openId;
    if (open == null) return;
    final next = order.indexOf(open) + delta;
    if (next < 0 || next >= order.length) return;
    widget.controller.open(order[next]);
    final row = widget.controller.rowKey(order[next]).currentContext;
    if (row == null) return;
    // Lo justo para que la fila se vea, sin recentrar la lista.
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(row, alignmentPolicy: policy));
    }
  }

  /// Cerrado con el teclado, el foco vuelve a la fila de donde salió. Con el
  /// mouse o el dedo no: podría volver a un buscador y levantar el teclado.
  void _closeFromKeyboard() {
    final target = _returnFocus;
    widget.controller.close();
    if (target != null && target.context != null && target.canRequestFocus) {
      target.requestFocus();
    }
  }

  Widget _buildEntry(BuildContext overlayContext) {
    final id = mounted ? widget.controller.openId : null;
    if (id == null) return const SizedBox.shrink();
    // Una paleta propia del módulo que abre también vale en el bloque.
    final themes = InheritedTheme.capture(
      from: context,
      to: Overlay.of(context).context,
    );
    // Sobre un diálogo que se cierra tocando fuera (la ficha de un producto
    // dentro de una factura), el primer toque fuera cierra sólo el bloque.
    final overDismissible = ModalRoute.of(context)?.barrierDismissible ?? false;
    final block = TapRegion(
      groupId: _tapGroup,
      consumeOutsideTaps: overDismissible,
      onTapOutside: (_) => widget.controller.close(),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeFromKeyboard,
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
        },
        child: Focus(
          focusNode: _blockFocus,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            scopesRoute: true,
            namesRoute: true,
            label: widget.semanticLabel(id),
            child: _BesideSurface(
              child: widget.builder(
                overlayContext,
                id,
                RecordPeekHost(close: widget.controller.close, beside: true),
              ),
            ),
          ),
        ),
      ),
    );
    return themes.wrap(
      _BesideEntrance(
        child: ValueListenableBuilder<_BesideGeometry>(
          valueListenable: _geometry,
          child: block,
          builder: (context, geometry, child) => CustomMultiChildLayout(
            delegate: _BesideLayout(
              geometry: geometry,
              width: widget.width,
              // El overlay del espacio empieza arriba del todo, bajo la barra
              // de pestañas del ERP.
              insets: MediaQuery.paddingOf(context) +
                  EdgeInsets.only(top: WorkspaceShellScope.topInsetOf(context)),
            ),
            children: [
              LayoutId(id: _BesideSlot.block, child: child!),
              LayoutId(
                id: _BesideSlot.pointer,
                child: const IgnorePointer(child: _BesidePointer()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // «Atrás» del sistema (tableta Android) cierra el bloque, no la página.
    return PopScope<Object?>(
      canPop: _entry == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.controller.close();
      },
      child: TapRegion(groupId: _tapGroup, child: widget.child),
    );
  }
}

@immutable
class _BesideGeometry {
  const _BesideGeometry({required this.panelLeft, required this.rowCenter});

  static const none = _BesideGeometry(panelLeft: 0, rowCenter: null);

  /// Entre el bloque y la lista va la punta.
  static const double gap = 12;

  /// Aire hasta el borde de la ventana.
  static const double margin = 12;

  final double panelLeft;

  /// `null` si la fila quedó fuera de la vista al desplazar la lista.
  final double? rowCenter;

  double get room => panelLeft - gap - margin;

  @override
  bool operator ==(Object other) =>
      other is _BesideGeometry &&
      other.panelLeft == panelLeft &&
      other.rowCenter == rowCenter;

  @override
  int get hashCode => Object.hash(panelLeft, rowCenter);
}

enum _BesideSlot { block, pointer }

class _BesideLayout extends MultiChildLayoutDelegate {
  _BesideLayout({
    required this.geometry,
    required this.width,
    required this.insets,
  });

  final _BesideGeometry geometry;
  final double width;
  final EdgeInsets insets;

  @override
  void performLayout(Size size) {
    final right = geometry.panelLeft - _BesideGeometry.gap;
    final top = insets.top + _BesideGeometry.margin;
    final bottom = size.height - insets.bottom - _BesideGeometry.margin;
    final blockWidth = math.max(
      0.0,
      math.min(width, right - _BesideGeometry.margin),
    );
    final block = layoutChild(
      _BesideSlot.block,
      BoxConstraints(
        minWidth: blockWidth,
        maxWidth: blockWidth,
        maxHeight: math.max(0, bottom - top),
      ),
    );
    final center = geometry.rowCenter;
    final lowest = math.max(top, bottom - block.height);
    final y = center == null
        ? (top + (bottom - top - block.height) / 2).clamp(top, lowest)
        : (center - block.height / 2).clamp(top, lowest);
    positionChild(_BesideSlot.block, Offset(right - block.width, y));

    const pointer = _BesidePointer.size;
    layoutChild(_BesideSlot.pointer, BoxConstraints.tight(pointer));
    const inset = _BesideSurface.radius + 2;
    final first = y + inset;
    final last = y + block.height - inset - pointer.height;
    final fits = center != null && last >= first;
    positionChild(
      _BesideSlot.pointer,
      fits
          // Un píxel adentro: tapa el borde del bloque y quedan una sola pieza.
          ? Offset(right - 1, (center - pointer.height / 2).clamp(first, last))
          : Offset(-pointer.width * 4, 0),
    );
  }

  @override
  bool shouldRelayout(covariant _BesideLayout old) =>
      old.geometry != geometry || old.width != width || old.insets != insets;
}

class _BesideSurface extends StatelessWidget {
  const _BesideSurface({required this.child});

  static const double radius = 16;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shadow = VinabikeThemeRoles.of(context).shadow;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      key: RecordPeekBeside.blockKey,
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: shadow,
            blurRadius: 44,
            spreadRadius: -6,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: shadow.withValues(alpha: shadow.a * 0.35),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: scheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: child,
      ),
    );
  }
}

class _BesidePointer extends StatelessWidget {
  const _BesidePointer();

  static const Size size = Size(11, 24);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: size,
      painter: _BesidePointerPainter(
        fill: scheme.surface,
        border: scheme.outlineVariant,
      ),
    );
  }
}

class _BesidePointerPainter extends CustomPainter {
  const _BesidePointerPainter({required this.fill, required this.border});

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width - 1, size.height / 2)
      ..lineTo(0, size.height);
    canvas
      ..drawPath(edge, Paint()..color = fill)
      ..drawPath(
        edge,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(covariant _BesidePointerPainter old) =>
      old.fill != fill || old.border != border;
}

class _BesideEntrance extends StatelessWidget {
  const _BesideEntrance({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset((1 - value) * 12, 0),
          child: child,
        ),
      ),
    );
  }
}

/// Una fila que abre su registro: se toca entera, se alcanza con Tab, avisa
/// con la flecha del final y queda marcada mientras su bloque está abierto.
class RecordPeekRow extends StatelessWidget {
  const RecordPeekRow({
    super.key,
    required this.controller,
    required this.id,
    required this.semanticLabel,
    required this.builder,
    this.padding = EdgeInsets.zero,
    this.minHeight = 0,
  });

  final RecordPeekController controller;
  final Object id;

  /// Lo que dice la fila, entera: reemplaza a sus textos sueltos.
  final String semanticLabel;

  /// La fila. Abierta va sobre `selectionContainer`: sus textos tenues pasan a
  /// `onSelectionContainer` para que se sigan leyendo.
  final Widget Function(BuildContext context, bool open) builder;
  final EdgeInsets padding;
  final double minHeight;

  /// Lo que ocupa la flecha, para alinear una cabecera de columnas.
  static const double chevronExtent = 20;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final open = controller.isOpen(id);
        void toggle() => controller.toggle(id);
        return Semantics(
          key: controller.rowKey(id),
          container: true,
          button: true,
          selected: open,
          label: semanticLabel,
          excludeSemantics: true,
          onTap: toggle,
          child: Material(
            color: open ? roles.selectionContainer : Colors.transparent,
            child: InkWell(
              onTap: toggle,
              // Nunca `Colors.transparent`: el resalte ya pintado conserva su
              // opacidad al cambiar de color y quedaría negro opaco.
              hoverColor: open
                  ? roles.selectionContainer
                  : scheme.surfaceContainerLow,
              highlightColor: roles.selectionContainer,
              splashColor: roles.selectionContainer,
              focusColor: scheme.surfaceContainerHigh,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: roles.hairline)),
                ),
                child: Stack(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minHeight),
                      child: Padding(
                        padding: padding,
                        child: Row(
                          children: [
                            Expanded(child: builder(context, open)),
                            SizedBox(
                              width: chevronExtent,
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: open
                                    ? scheme.primary
                                    : roles.faintForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (open)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 3,
                        child: ColoredBox(color: scheme.primary),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
