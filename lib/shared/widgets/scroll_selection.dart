// El delegado de más abajo se adaptó de `_ScrollableSelectionContainerDelegate`
// de Flutter (`widgets/scrollable.dart`): Copyright 2014 The Flutter Authors,
// licencia BSD de tres cláusulas.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Marcar texto dentro de una lista sin que la lista se mueva sola.
///
/// El taller, 2026-12-23: «cada vez que modifico un producto el scroller se
/// sube hacia el principio solo y no deja de subir… pasa algo similar al
/// modificar fechas de pago en la vista de calendario».
///
/// Con cada clic de más de 100 ms Flutter anota dónde quedó el mouse dentro de
/// la lista: a la posición en pantalla le suma lo desplazado y después se lo
/// resta. La suma pasa por el tamaño de la ventana y la resta no. Con el zoom
/// del ERP al 80 % (`WindowZoomScope`), a 16.000 px del comienzo el clic
/// quedaba 3.200 px más arriba de donde fue, y la lista se iba a buscarlo. Los
/// meses de un calendario, igual. También fallaba marcar texto: se marcaba otro.
/// Flutter hace la misma cuenta en su versión estable y en desarrollo a esa
/// fecha.
///
/// Aquí cada lista lleva su propio contenedor, que guarda lo marcado en
/// medidas de su contenido. Va dentro del [Scrollable] pero se registra en el
/// contenedor de más arriba: el que trae Flutter se queda sin nada adentro, y
/// un contenedor vacío no se registra ni recibe avisos.
///
/// Además, la lista sólo se corre sola mientras se arrastra el mouse, que es
/// cuando alguien está marcando hacia afuera del borde.
class ScrollSelectionBehavior extends ScrollBehavior {
  const ScrollSelectionBehavior({
    required this.base,
    required this.dragDevices,
    required this.dragging,
  });

  /// El comportamiento vigente donde va la zona; todo lo demás es suyo.
  final ScrollBehavior base;

  @override
  final Set<PointerDeviceKind> dragDevices;

  /// Si se está arrastrando sobre la zona.
  final ValueListenable<bool> dragging;

  /// Un `copyWith` local (un visor de fotos sin barra, un menú sin barra ni
  /// rebote) cambia lo de adentro y sigue llevando el contenedor.
  @override
  ScrollBehavior copyWith({
    bool? scrollbars,
    bool? overscroll,
    Set<PointerDeviceKind>? dragDevices,
    MultitouchDragStrategy? multitouchDragStrategy,
    Set<LogicalKeyboardKey>? pointerAxisModifiers,
    ScrollPhysics? physics,
    TargetPlatform? platform,
    ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior,
  }) =>
      ScrollSelectionBehavior(
        base: base.copyWith(
          scrollbars: scrollbars,
          overscroll: overscroll,
          multitouchDragStrategy: multitouchDragStrategy,
          pointerAxisModifiers: pointerAxisModifiers,
          physics: physics,
          platform: platform,
          keyboardDismissBehavior: keyboardDismissBehavior,
        ),
        dragDevices: dragDevices ?? this.dragDevices,
        dragging: dragging,
      );

  /// El contenedor va por fuera de la barra: es el último paso con que un
  /// [Scrollable] arma lo suyo.
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final content = base.buildScrollbar(context, child, details);
    if (context is! StatefulElement) return content;
    final scrollable = context.state;
    if (scrollable is! ScrollableState) return content;
    // El `context` es el del propio [Scrollable], más arriba del contenedor de
    // Flutter: esto da el de afuera.
    final registrar = SelectionContainer.maybeOf(context);
    if (registrar == null) return content;
    return _ScrollSelection(
      scrollable: scrollable,
      position: scrollable.position,
      registrar: registrar,
      dragging: dragging,
      child: content,
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      base.buildOverscrollIndicator(context, child, details);

  @override
  TargetPlatform getPlatform(BuildContext context) => base.getPlatform(context);

  @override
  Set<LogicalKeyboardKey> get pointerAxisModifiers => base.pointerAxisModifiers;

  @override
  MultitouchDragStrategy getMultitouchDragStrategy(BuildContext context) =>
      base.getMultitouchDragStrategy(context);

  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) =>
      base.velocityTrackerBuilder(context);

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      base.getScrollPhysics(context);

  @override
  ScrollViewKeyboardDismissBehavior getKeyboardDismissBehavior(
    BuildContext context,
  ) =>
      base.getKeyboardDismissBehavior(context);

  @override
  bool shouldNotify(ScrollSelectionBehavior oldDelegate) =>
      dragging != oldDelegate.dragging ||
      !setEquals(dragDevices, oldDelegate.dragDevices) ||
      base.runtimeType != oldDelegate.base.runtimeType ||
      base.shouldNotify(oldDelegate.base);
}

/// El contenedor de una página o de un diálogo.
///
/// Igual al de Flutter, salvo que deja fuera una lista sin corregir: la que
/// alguien arme con un [ScrollBehavior] nuevo en vez de partir del vigente. Su
/// texto no se marca, pero tampoco se mueve sola.
class PageSelectionDelegate extends StaticSelectionContainerDelegate
    with _LeavesOutUncorrectedLists {}

mixin _LeavesOutUncorrectedLists on MultiSelectableSelectionContainerDelegate {
  final Set<Selectable> _leftOut = <Selectable>{};

  /// El contenedor que Flutter le pone a cada [Scrollable] es de una clase
  /// privada. Se reconoce por descarte: no es el de una página ni un texto
  /// ([StaticSelectionContainerDelegate]), ni el corregido.
  static bool _isUncorrected(Selectable selectable) {
    if (selectable is! State<SelectionContainer>) return false;
    final delegate = (selectable as State<SelectionContainer>).widget.delegate;
    return delegate is! StaticSelectionContainerDelegate &&
        delegate is! _ScrollSelectionDelegate;
  }

  @override
  void add(Selectable selectable) {
    if (_isUncorrected(selectable)) {
      _leftOut.add(selectable);
      return;
    }
    super.add(selectable);
  }

  @override
  void remove(Selectable selectable) {
    if (_leftOut.remove(selectable)) return;
    super.remove(selectable);
  }
}

class _ScrollSelection extends StatefulWidget {
  const _ScrollSelection({
    required this.scrollable,
    required this.position,
    required this.registrar,
    required this.dragging,
    required this.child,
  });

  final ScrollableState scrollable;
  final ScrollPosition position;
  final SelectionRegistrar registrar;
  final ValueListenable<bool> dragging;
  final Widget child;

  @override
  State<_ScrollSelection> createState() => _ScrollSelectionState();
}

class _ScrollSelectionState extends State<_ScrollSelection> {
  late final _ScrollSelectionDelegate _delegate;

  @override
  void initState() {
    super.initState();
    _delegate = _ScrollSelectionDelegate(
      scrollable: widget.scrollable,
      position: widget.position,
      dragging: widget.dragging,
    );
  }

  @override
  void didUpdateWidget(_ScrollSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _delegate
      ..position = widget.position
      ..dragging = widget.dragging;
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionContainer(
        registrar: widget.registrar,
        delegate: _delegate,
        child: widget.child,
      );
}

class _ScrollSelectionDelegate extends MultiSelectableSelectionContainerDelegate
    with _LeavesOutUncorrectedLists {
  _ScrollSelectionDelegate({
    required this.scrollable,
    required ScrollPosition position,
    required this.dragging,
  }) : _position = position {
    _position.addListener(_scheduleLayoutChange);
  }

  /// Lo más que cuenta la distancia del mouse al borde, y cuántas veces por
  /// segundo se recorre: 600 píxeles por segundo, el paso de Flutter.
  static const double _maxPast = 20;
  static const double _perSecond = 30;

  /// Antes del comienzo o pasado el final de cualquier lista. Es un número
  /// finito porque uno infinito, al pasar por una matriz, deja de ser número.
  static const double _farAway = 1e7;

  final ScrollableState scrollable;

  /// Si se está arrastrando sobre la zona.
  ValueListenable<bool> dragging;

  ScrollPosition _position;
  set position(ScrollPosition value) {
    if (value == _position) return;
    _position.removeListener(_scheduleLayoutChange);
    _position = value..addListener(_scheduleLayoutChange);
  }

  /// Dónde empieza y termina lo marcado, medido desde el comienzo de la lista
  /// y en sus propias medidas: no cambia al desplazarla ni con el zoom.
  Offset? _start;
  Offset? _end;

  /// La lista sólo se corre si lo marcado empezó en ella.
  bool _startedInside = false;

  /// Con qué desplazamiento supo cada texto de lo marcado por última vez.
  final Map<Selectable, double> _startSentAt = <Selectable, double>{};
  final Map<Selectable, double> _endSentAt = <Selectable, double>{};

  bool _layoutChangeScheduled = false;

  RenderBox get _box => scrollable.context.findRenderObject()! as RenderBox;

  Offset get _scrolled => scrollable.deltaToScrollOrigin;

  bool _isInside(Offset global) =>
      (Offset.zero & _box.size).contains(_box.globalToLocal(global));

  Offset _toContent(Offset global) {
    final box = _box;
    final local = box.globalToLocal(global);
    if (!_startedInside) {
      // Lo marcado empezó fuera: al cruzar la lista se toma entera.
      if (local.dy < 0 || local.dx < 0) {
        return const Offset(-_farAway, -_farAway);
      }
      if (local.dy > box.size.height || local.dx > box.size.width) {
        return const Offset(_farAway, _farAway);
      }
    }
    return local + _scrolled;
  }

  Offset _toGlobal(Offset content) => _box.localToGlobal(content - _scrolled);

  // Lo marcado se dibuja un cuadro después de que la lista se mueve.
  void _scheduleLayoutChange() {
    if (_layoutChangeScheduled) return;
    _layoutChangeScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_layoutChangeScheduled) return;
      _layoutChangeScheduled = false;
      layoutDidChange();
    }, debugLabel: 'ScrollSelection.layoutDidChange');
  }

  /// Cuándo se corrió por última vez, en el reloj de los cuadros.
  Duration? _movedAt;

  /// Corre la lista hacia el mouse cuando quedó pasado su borde. Dice si hay
  /// que seguir: la selección vuelve a preguntar en cada cuadro mientras el
  /// botón siga apretado, y al soltar deja de hacerlo.
  ///
  /// No usa `EdgeDraggingAutoScroller` de Flutter: encadena animaciones, y si
  /// una se corta y otra parte antes de que la primera termine, las dos se
  /// cancelan entre sí sin fin y la app se congela.
  ///
  /// Un visor por páginas (los meses de un calendario, unas pestañas) no
  /// muestra más contenido al correrse: cambia de página. Una lista bloqueada
  /// a propósito tampoco se mueve.
  bool _follow(Offset global) {
    if (!dragging.value ||
        _position is PageMetrics ||
        !_position.physics.shouldAcceptUserOffset(_position)) {
      return false;
    }
    final box = _box;
    final local = box.globalToLocal(global);
    final vertical = _position.axis == Axis.vertical;
    final at = vertical ? local.dy : local.dx;
    final extent = vertical ? box.size.height : box.size.width;
    final past = at < 0 ? at : math.max(0.0, at - extent);
    if (past.abs() < 1) return false;

    // Por tiempo y no por cuadro: una pantalla de 120 Hz no va al doble.
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final before = _movedAt;
    var elapsed = before == null ? _frame : now - before;
    if (elapsed == Duration.zero) return true;
    if (elapsed.isNegative || elapsed > _frame * 6) elapsed = _frame;

    final step = past.clamp(-_maxPast, _maxPast) *
        _perSecond *
        elapsed.inMicroseconds /
        Duration.microsecondsPerSecond;
    final reversed = axisDirectionIsReversed(scrollable.axisDirection);
    final target = (_position.pixels + (reversed ? -step : step))
        .clamp(_position.minScrollExtent, _position.maxScrollExtent)
        .toDouble();
    if (target == _position.pixels) return false;
    _movedAt = now;
    _position.jumpTo(target);
    return true;
  }

  static const Duration _frame = Duration(microseconds: 16667);

  @override
  void didChangeSelectables() {
    final current = selectables.toSet();
    _startSentAt.removeWhere((selectable, _) => !current.contains(selectable));
    _endSentAt.removeWhere((selectable, _) => !current.contains(selectable));
    super.didChangeSelectables();
  }

  @override
  SelectionResult handleClearSelection(ClearSelectionEvent event) {
    _startSentAt.clear();
    _endSentAt.clear();
    _start = null;
    _end = null;
    _startedInside = false;
    return super.handleClearSelection(event);
  }

  @override
  SelectionResult handleSelectionEdgeUpdate(SelectionEdgeUpdateEvent event) {
    if (_start == null && _end == null) {
      _startedInside = _isInside(event.globalPosition);
    }
    final content = _toContent(event.globalPosition);
    final SelectionEdgeUpdateEvent placed;
    if (event.type == SelectionEventType.endEdgeUpdate) {
      _end = content;
      placed = SelectionEdgeUpdateEvent.forEnd(
        globalPosition: _toGlobal(content),
        granularity: event.granularity,
      );
    } else {
      _start = content;
      placed = SelectionEdgeUpdateEvent.forStart(
        globalPosition: _toGlobal(content),
        granularity: event.granularity,
      );
    }
    final result = super.handleSelectionEdgeUpdate(placed);
    // Una lista dentro de ésta se está corriendo: primero termina ella.
    if (result == SelectionResult.pending) return result;
    if (_startedInside && _follow(placed.globalPosition)) {
      return SelectionResult.pending;
    }
    return result;
  }

  @override
  SelectionResult handleSelectAll(SelectAllSelectionEvent event) {
    final result = super.handleSelectAll(event);
    if (currentSelectionStartIndex != -1) _readEdges();
    return result;
  }

  @override
  SelectionResult handleSelectWord(SelectWordSelectionEvent event) {
    _startedInside = _isInside(event.globalPosition);
    final result = super.handleSelectWord(event);
    _readEdges();
    return result;
  }

  @override
  SelectionResult handleSelectParagraph(SelectParagraphSelectionEvent event) {
    _startedInside = _isInside(event.globalPosition);
    final result = super.handleSelectParagraph(event);
    _readEdges();
    return result;
  }

  @override
  SelectionResult handleGranularlyExtendSelection(
    GranularlyExtendSelectionEvent event,
  ) {
    final result = super.handleGranularlyExtendSelection(event);
    _afterKeyboard(end: event.isEnd);
    return result;
  }

  @override
  SelectionResult handleDirectionallyExtendSelection(
    DirectionallyExtendSelectionEvent event,
  ) {
    final result = super.handleDirectionallyExtendSelection(event);
    _afterKeyboard(end: event.isEnd);
    return result;
  }

  void _afterKeyboard({required bool end}) {
    // El borde que no se movió puede estar fuera de la vista, sin medida
    // confiable: se conserva el que se tenía.
    _readEdges(start: !end || _start == null, end: end || _end == null);
    if (_startedInside) _reveal(end: end);
  }

  /// Toma los bordes de lo que quedó marcado, cuando no los dio el mouse.
  void _readEdges({bool start = true, bool end = true}) {
    if (start && currentSelectionStartIndex != -1) {
      final selectable = selectables[currentSelectionStartIndex];
      _start = _edgeInContent(selectable, selectable.value.startSelectionPoint);
    }
    if (end && currentSelectionEndIndex != -1) {
      final selectable = selectables[currentSelectionEndIndex];
      _end = _edgeInContent(selectable, selectable.value.endSelectionPoint);
    }
  }

  Offset? _edgeInContent(Selectable selectable, SelectionPoint? edge) {
    if (edge == null) return null;
    final middle = edge.localPosition - Offset(0, edge.lineHeight / 2);
    return MatrixUtils.transformPoint(
          selectable.getTransformTo(_box),
          middle,
        ) +
        _scrolled;
  }

  /// Trae a la vista el borde que se movió con el teclado (Mayús + flechas).
  void _reveal({required bool end}) {
    final index = end ? currentSelectionEndIndex : currentSelectionStartIndex;
    if (index == -1) return;
    final selectable = selectables[index];
    final geometry = selectable.value;
    final edge =
        end ? geometry.endSelectionPoint : geometry.startSelectionPoint;
    if (edge == null) return;
    final box = _box;
    final at = MatrixUtils.transformPoint(
      selectable.getTransformTo(box),
      edge.localPosition,
    );
    final vertical = _position.axis == Axis.vertical;
    final last = vertical ? at.dy : at.dx;
    final first = vertical ? at.dy - edge.lineHeight : at.dx;
    final extent = vertical ? box.size.height : box.size.width;
    final double hidden;
    if (last > extent && first < 0) {
      return;
    } else if (last > extent) {
      hidden = last - extent;
    } else if (first < 0) {
      hidden = first;
    } else {
      return;
    }
    final reversed = axisDirectionIsReversed(scrollable.axisDirection);
    _position.jumpTo(
      (_position.pixels + (reversed ? -hidden : hidden)).clamp(
        _position.minScrollExtent,
        _position.maxScrollExtent,
      ),
    );
  }

  @override
  SelectionResult dispatchSelectionEventToChild(
    Selectable selectable,
    SelectionEvent event,
  ) {
    final pixels = _position.pixels;
    switch (event.type) {
      case SelectionEventType.startEdgeUpdate:
        _startSentAt[selectable] = pixels;
        ensureChildUpdated(selectable);
      case SelectionEventType.endEdgeUpdate:
        _endSentAt[selectable] = pixels;
        ensureChildUpdated(selectable);
      case SelectionEventType.granularlyExtendSelection:
      case SelectionEventType.directionallyExtendSelection:
        ensureChildUpdated(selectable);
        _startSentAt[selectable] = pixels;
        _endSentAt[selectable] = pixels;
      case SelectionEventType.clear:
        _startSentAt.remove(selectable);
        _endSentAt.remove(selectable);
      case SelectionEventType.selectAll:
      case SelectionEventType.selectWord:
      case SelectionEventType.selectParagraph:
        _startSentAt[selectable] = pixels;
        _endSentAt[selectable] = pixels;
    }
    return super.dispatchSelectionEventToChild(selectable, event);
  }

  /// Un texto que aparece al desplazar, o que se movió desde la última vez,
  /// recibe lo marcado antes que nada.
  @override
  void ensureChildUpdated(Selectable selectable) {
    final pixels = _position.pixels;
    bool outdated(double? sentAt) =>
        sentAt == null || (pixels - sentAt).abs() > precisionErrorTolerance;

    final start = _start;
    if (start != null && outdated(_startSentAt[selectable])) {
      selectable.dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forStart(globalPosition: _toGlobal(start)),
      );
      _startSentAt[selectable] = pixels;
    }
    final end = _end;
    if (end != null && outdated(_endSentAt[selectable])) {
      selectable.dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forEnd(globalPosition: _toGlobal(end)),
      );
      _endSentAt[selectable] = pixels;
    }
  }

  @override
  void dispose() {
    _position.removeListener(_scheduleLayoutChange);
    _layoutChangeScheduled = false;
    _startSentAt.clear();
    _endSentAt.clear();
    super.dispose();
  }
}
