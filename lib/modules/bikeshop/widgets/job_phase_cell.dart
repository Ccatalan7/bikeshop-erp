import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../models/job_phase.dart';
import '../models/workshop_operation_metrics.dart';
import '../services/job_approval_service.dart' show JobApprovalChannel;
import 'job_phase_panel.dart';
import 'job_phase_track.dart';

/// El paso elegido en las fases y dónde se tocó, para anclar lo que pregunte.
typedef JobPhaseTap = void Function(
  JobPhaseAction action,
  JobApprovalChannel? channel,
  BuildContext anchorContext,
);

/// «Etapa» (lienzo «Fases del trabajo», 2026-12-15): encabezado de fase y riel
/// segmentado con sus tres pasos. En escritorio, al pasar el mouse se abren los
/// pasos de la fase con lo que se puede hacer; apretarla la deja abierta. Nunca
/// conviven dos paneles abiertos a la vez. En el teléfono, tocarla los abre
/// desde abajo.
class JobPhaseCell extends StatefulWidget {
  const JobPhaseCell({
    super.key,
    required this.board,
    required this.jobLabel,
    this.tramo,
    this.onAction,
    this.busy = false,
    this.maxWidth = JobPhaseTrack.fullWidth,
    this.padding = EdgeInsets.zero,
    this.showDelay = const Duration(milliseconds: 160),
  });

  final JobPhaseBoard board;

  /// «PG-00750», para el título del panel del teléfono y la lectura en voz.
  final String jobLabel;
  final JobTramo? tramo;

  /// Sin esto, o sin la lectura de la base, la línea sólo informa.
  final JobPhaseTap? onAction;

  /// Un paso de este trabajo está corriendo: la línea queda quieta.
  final bool busy;

  /// Ocupa el ancho que haya hasta éste. El de la tabla es el completo de la
  /// línea; una tarjeta del teléfono la estira de lado a lado.
  final double maxWidth;
  final EdgeInsets padding;

  /// Lo que hay que quedarse encima para que se abra: cruzar la columna con
  /// el mouse no abre nada.
  final Duration showDelay;

  @override
  State<JobPhaseCell> createState() => _JobPhaseCellState();
}

class _ManagedOverlayEntry {
  _ManagedOverlayEntry(WidgetBuilder builder)
      : entry = OverlayEntry(builder: builder);

  final OverlayEntry entry;
  bool _removed = false;

  bool get isRemoved => _removed;

  void markNeedsBuild() {
    if (!_removed) entry.markNeedsBuild();
  }

  void removeSafely() {
    if (_removed) return;
    _removed = true;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        entry.remove();
      });
    } else {
      entry.remove();
    }
  }
}

class _JobPhaseCellState extends State<JobPhaseCell>
    with WidgetsBindingObserver {
  static const Duration _hideDelay = Duration(milliseconds: 200);

  /// Dueño único del panel flotante en toda la pantalla: abrir otra fila cierra
  /// de inmediato la anterior, fijada o no, para que nunca se apilen dos.
  static _JobPhaseCellState? _activeOwner;
  static _JobPhaseCellState? _pendingOwner;

  _ManagedOverlayEntry? _entry;
  Timer? _show;
  Timer? _hide;
  bool _pinned = false;
  bool _byKeyboard = false;
  bool _focused = false;
  bool _hovered = false;
  bool _listeningGlobal = false;
  final List<ScrollPosition> _scrolls = [];
  final FocusNode _focusNode = FocusNode(debugLabel: 'job-phase-cell');
  final GlobalKey _panelSurfaceKey = GlobalKey();

  bool get _interactive =>
      widget.onAction != null && widget.board.hasActions && !widget.busy;

  void _enter() {
    _hide?.cancel();
    if (_pendingOwner != null && _pendingOwner != this) {
      _pendingOwner!._cancelPendingShow();
    }
    // En una ventana angosta se abre desde abajo, al apretarla.
    if (_entry != null ||
        !_interactive ||
        ResponsiveViewport.usesCompactShell(context)) {
      return;
    }
    _show?.cancel();
    _pendingOwner = this;
    _show = Timer(widget.showDelay, () {
      if (_pendingOwner == this) _pendingOwner = null;
      _open();
    });
  }

  void _cancelPendingShow() {
    _show?.cancel();
    _show = null;
    if (_pendingOwner == this) _pendingOwner = null;
  }

  void _scheduleHide() {
    if (_pinned || _entry == null) return;
    if (_hide?.isActive ?? false) return;
    _hide = Timer(_hideDelay, _close);
  }

  void _leave() {
    _cancelPendingShow();
    if (_pinned || _entry == null) return;
    _hide?.cancel();
    _hide = Timer(_hideDelay, _close);
  }

  void _press() {
    if (!_interactive) return;
    if (ResponsiveViewport.usesCompactShell(context)) {
      unawaited(_openSheet());
      return;
    }
    if (_entry != null && _pinned) {
      _close();
      return;
    }
    _open(pinned: true);
  }

  void _pressByKeyboard() {
    if (!_interactive) return;
    _byKeyboard = true;
    _press();
  }

  void _open({bool pinned = false}) {
    _cancelPendingShow();
    if (!mounted || !_interactive) return;
    if (_activeOwner != null && _activeOwner != this) {
      _activeOwner!._close();
    }
    _pinned = _pinned || pinned;
    if (_entry != null) {
      _activeOwner = this;
      _entry!.markNeedsBuild();
      return;
    }
    final overlay = Overlay.maybeOf(context);
    final box = context.findRenderObject() as RenderBox?;
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null || box == null || overlayBox == null || !box.hasSize) {
      return;
    }
    // Las dos esquinas, al sistema del que la dibuja: la app se puede ver a
    // otra escala (`WindowZoomScope`).
    final target = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlayBox),
      box.localToGlobal(
        box.size.bottomRight(Offset.zero),
        ancestor: overlayBox,
      ),
    );
    final themes = InheritedTheme.capture(from: context, to: overlay.context);
    late final _ManagedOverlayEntry handle;
    handle = _ManagedOverlayEntry(
      (_) => themes.wrap(_panel(target, handle)),
    );
    _entry = handle;
    _activeOwner = this;
    overlay.insert(handle.entry);
    _followScrolls();
    _attachGlobalGuards();
    setState(() {});
  }

  void _attachGlobalGuards() {
    if (_listeningGlobal) return;
    _listeningGlobal = true;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
  }

  void _detachGlobalGuards() {
    if (!_listeningGlobal) return;
    _listeningGlobal = false;
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
  }

  bool _onGlobalKey(KeyEvent event) {
    if (_entry == null) return false;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _close();
      return true;
    }
    return false;
  }

  Rect? _rectInOverlay(RenderBox? targetBox, RenderBox overlayBox) {
    if (targetBox == null || !targetBox.attached || !targetBox.hasSize) {
      return null;
    }
    return Rect.fromPoints(
      targetBox.localToGlobal(Offset.zero, ancestor: overlayBox),
      targetBox.localToGlobal(
        targetBox.size.bottomRight(Offset.zero),
        ancestor: overlayBox,
      ),
    );
  }

  void _onGlobalPointer(PointerEvent event) {
    if (_entry == null || !mounted) return;
    if (event is PointerExitEvent && !_pinned) {
      // Si el cursor sale de la ventana, no dejar un panel flotando sin dueño.
      _scheduleHide();
      return;
    }
    if (event is! PointerHoverEvent && event is! PointerDownEvent) return;

    final overlay = Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.attached) return;

    final localPos = overlayBox.globalToLocal(event.position);
    final cellBox = context.findRenderObject() as RenderBox?;
    final panelBox =
        _panelSurfaceKey.currentContext?.findRenderObject() as RenderBox?;
    final cellRect = _rectInOverlay(cellBox, overlayBox);
    final panelRect = _rectInOverlay(panelBox, overlayBox);

    final inCell = cellRect?.inflate(6).contains(localPos) ?? false;
    final inPanel = panelRect?.inflate(8).contains(localPos) ?? false;

    if (event is PointerDownEvent) {
      if (!inCell && !inPanel) {
        _close();
      }
      return;
    }

    if (event is PointerHoverEvent && !_pinned) {
      if (inCell || inPanel) {
        _hide?.cancel();
      } else {
        _scheduleHide();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _entry != null) {
      _close();
    }
  }

  Widget _panel(Rect target, _ManagedOverlayEntry handle) {
    void closeHandle() {
      if (_entry == handle) {
        _close();
      } else {
        handle.removeSafely();
      }
    }

    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _PhasePanelLayout(target: target),
        child: TapRegion(
          groupId: this,
          onTapOutside: (_) => closeHandle(),
          child: MouseRegion(
            onEnter: (_) => _hide?.cancel(),
            onExit: (_) => _leave(),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): closeHandle,
              },
              child: FocusScope(
                autofocus: _byKeyboard,
                child: _PanelSurface(
                  key: _panelSurfaceKey,
                  child: JobPhasePanel(
                    key: ValueKey('job-phase-panel-${widget.jobLabel}'),
                    board: widget.board,
                    autofocus: _byKeyboard,
                    onAction: _choose,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _choose(JobPhaseAction action, JobApprovalChannel? channel) {
    _close();
    if (!mounted) return;
    widget.onAction?.call(action, channel, context);
  }

  Future<void> _openSheet() async {
    final chosen = await showModalBottomSheet<
        ({JobPhaseAction action, JobApprovalChannel? channel})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Text(
                  widget.jobLabel,
                  style: Theme.of(sheetContext).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              JobPhasePanel(
                key: ValueKey('job-phase-sheet-${widget.jobLabel}'),
                board: widget.board,
                touch: true,
                onAction: (action, channel) => Navigator.pop(
                    sheetContext, (action: action, channel: channel)),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    widget.onAction?.call(chosen.action, chosen.channel, context);
  }

  /// Si la tabla se mueve, el panel quedaría apuntando a otra fila.
  void _followScrolls() {
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      scrollable.position.addListener(_closeFromScroll);
      _scrolls.add(scrollable.position);
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
  }

  void _closeFromScroll() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _detachEntryPostFrame();
      return;
    }
    _close();
  }

  void _detachEntryPostFrame() {
    _cancelPendingShow();
    _hide?.cancel();
    _detachGlobalGuards();
    for (final position in _scrolls) {
      position.removeListener(_closeFromScroll);
    }
    _scrolls.clear();
    if (_activeOwner == this) _activeOwner = null;
    final entry = _entry;
    _entry = null;
    _pinned = false;
    _byKeyboard = false;
    _hovered = false;
    if (entry == null) return;
    entry.removeSafely();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _close() {
    _cancelPendingShow();
    _hide?.cancel();
    _detachGlobalGuards();
    for (final position in _scrolls) {
      position.removeListener(_closeFromScroll);
    }
    _scrolls.clear();
    if (_activeOwner == this) _activeOwner = null;
    final entry = _entry;
    final wasKeyboard = _byKeyboard;
    _entry = null;
    _pinned = false;
    _byKeyboard = false;
    if (entry == null) return;
    entry.removeSafely();
    if (!mounted) return;
    if (wasKeyboard) _focusNode.requestFocus();
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    if (_entry != null) {
      _detachEntryPostFrame();
    }
  }

  @override
  void deactivate() {
    if (_entry != null) {
      _detachEntryPostFrame();
    } else {
      _cancelPendingShow();
    }
    super.deactivate();
  }

  @override
  void didUpdateWidget(covariant JobPhaseCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_entry == null) return;
    // El panel se redibuja después de este cuadro: está en otro árbol.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_interactive) {
        _entry?.markNeedsBuild();
      } else {
        _close();
      }
    });
  }

  @override
  void dispose() {
    _cancelPendingShow();
    _hide?.cancel();
    _detachGlobalGuards();
    for (final position in _scrolls) {
      position.removeListener(_closeFromScroll);
    }
    if (_activeOwner == this) _activeOwner = null;
    final entry = _entry;
    _entry = null;
    entry?.removeSafely();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final open = _entry != null;
    final compact = ResponsiveViewport.usesCompactShell(context);
    Widget summary(double width) => JobPhaseSummary(
          board: widget.board,
          tramo: widget.tramo,
          width: width,
          hot: open || _focused || _hovered,
          busy: widget.busy,
        );
    final content = Padding(
      padding: widget.padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compact ? 48 : 0),
        child: LayoutBuilder(
          builder: (context, constraints) => summary(
            constraints.maxWidth.isFinite
                ? math.min(constraints.maxWidth, widget.maxWidth)
                : JobPhaseTrack.fullWidth,
          ),
        ),
      ),
    );
    if (!_interactive) return content;
    return TapRegion(
      groupId: this,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
          _enter();
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
          _leave();
        },
        child: FocusableActionDetector(
          focusNode: _focusNode,
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (focused) => setState(() => _focused = focused),
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _pressByKeyboard();
                return null;
              },
            ),
          },
          child: Semantics(
            button: true,
            expanded: open,
            label: widget.jobLabel,
            onTap: _press,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _press,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _focused ? roles.focusRing : Colors.transparent,
                    width: 1.5,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelSurface extends StatelessWidget {
  const _PanelSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return Container(
      width: JobPhasePanel.width,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: roles.shadow,
            blurRadius: 34,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: roles.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// Bajo la línea, o encima si no cabe; nunca fuera de la ventana. El borde
/// que mira a la celda se monta un poco sobre ella: el mouse pasa de una a
/// otro sin salir de las dos.
class _PhasePanelLayout extends SingleChildLayoutDelegate {
  _PhasePanelLayout({required this.target});

  final Rect target;
  static const double _margin = 8;
  static const double _gap = 4;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(Size(
        math.max(0, constraints.maxWidth - 2 * _margin),
        math.max(0, constraints.maxHeight - 2 * _margin),
      ));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = math.max(_margin, size.width - _margin - childSize.width);
    final x = (target.left - 2).clamp(_margin, right).toDouble();
    final below = target.bottom + _gap;
    final above = target.top - _gap - childSize.height;
    final y = below + childSize.height <= size.height - _margin
        ? below
        : above >= _margin
            ? above
            : math.max(_margin, size.height - _margin - childSize.height);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_PhasePanelLayout oldDelegate) =>
      oldDelegate.target != target;
}
