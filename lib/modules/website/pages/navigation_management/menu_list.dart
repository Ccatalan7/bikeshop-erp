part of '../navigation_management_page.dart';

/// Where something dragged would land: next to [over], or inside it.
enum _MenuDropZone { before, inside, after }

typedef _MenuDrop = ({
  WebsiteNavigation over,
  _MenuDropZone zone,
  String? parentId,

  /// Its place in what [parentId] holds, without what is dragged.
  int index,
});

/// One entry as the list shows it.
typedef _MenuEntry = ({
  WebsiteNavigation link,
  int depth,
  WebsiteNavigation? parent,
});

/// A menu, entry by entry, each under the one that holds it. They are
/// dragged by their handle (on a screen that is touched, by holding them).
class _MenuList extends StatefulWidget {
  const _MenuList({
    super.key,
    required this.width,
    required this.links,
    required this.levels,
    required this.busy,
    required this.destinationOf,
    required this.checked,
    required this.onCheck,
    required this.onMove,
    required this.onOpen,
    required this.onAddInside,
    required this.onToggleVisibility,
    required this.onDelete,
    required this.onStartChecking,
    required this.onMoveTo,
  });

  final double width;
  final List<WebsiteNavigation> links;

  /// How deep this menu is drawn in the store.
  final int levels;

  /// Something is being moved now.
  final bool busy;
  final String Function(WebsiteNavigation link) destinationOf;
  final Set<String>? checked;
  final void Function(WebsiteNavigation link, bool on) onCheck;
  final Future<void> Function(
    List<WebsiteNavigation> items, {
    required String? parentId,
    required int index,
  }) onMove;
  final ValueChanged<WebsiteNavigation> onOpen;
  final ValueChanged<WebsiteNavigation> onAddInside;
  final ValueChanged<WebsiteNavigation> onToggleVisibility;
  final ValueChanged<WebsiteNavigation> onDelete;
  final ValueChanged<WebsiteNavigation> onStartChecking;
  final ValueChanged<WebsiteNavigation> onMoveTo;

  @override
  State<_MenuList> createState() => _MenuListState();
}

enum _MenuAction { open, inside, visibility, moveTo, check, delete }

class _MenuListState extends State<_MenuList> {
  final ScrollController _scroll = ScrollController();
  final Set<String> _expanded = <String>{};
  WebsiteNavigation? _dragged;
  _MenuDrop? _drop;

  /// Opens what holds entries when something is held over it for a while.
  Timer? _opening;
  EdgeDraggingAutoScroller? _scroller;

  @override
  void dispose() {
    _opening?.cancel();
    _scroller?.stopAutoScroll();
    _scroll.dispose();
    super.dispose();
  }

  List<_MenuEntry> _entries() {
    final entries = <_MenuEntry>[];
    void add(List<WebsiteNavigation> links, int depth, WebsiteNavigation? up) {
      for (final link in links) {
        entries.add((link: link, depth: depth, parent: up));
        if (_expanded.contains(link.id)) add(link.children, depth + 1, link);
      }
    }

    add(widget.links, 0, null);
    return entries;
  }

  static bool _holds(WebsiteNavigation link, String id) =>
      link.id == id || link.children.any((child) => _holds(child, id));

  /// Where [dragged] would land at [at] (0 the top of the row of [entry], 1
  /// its foot); null when it cannot.
  _MenuDrop? _dropOn(WebsiteNavigation dragged, _MenuEntry entry, double at) {
    final (:link, :depth, :parent) = entry;
    if (_holds(dragged, link.id)) return null;
    final height = _NavigationManagementPageState._heightOf(dragged);
    final takesInside = depth + 1 + height < widget.levels;
    final takesBeside = depth + height < widget.levels;
    final open = _expanded.contains(link.id) && link.children.isNotEmpty;
    var zone = at < .3
        ? _MenuDropZone.before
        : at > .7
            ? _MenuDropZone.after
            : _MenuDropZone.inside;
    if (zone == _MenuDropZone.inside && !takesInside) {
      zone = at < .5 ? _MenuDropZone.before : _MenuDropZone.after;
    }
    int without(Iterable<WebsiteNavigation> held) =>
        held.where((other) => other.id != dragged.id).length;
    // Under the name of one that is open: the first of what it holds.
    if (zone == _MenuDropZone.after && open && takesInside) {
      return (
        over: link,
        zone: _MenuDropZone.after,
        parentId: link.id,
        index: 0,
      );
    }
    if (zone == _MenuDropZone.inside) {
      return (
        over: link,
        zone: zone,
        parentId: link.id,
        index: without(link.children),
      );
    }
    if (!takesBeside) return null;
    final beside = parent?.children ?? widget.links;
    final before = beside
        .takeWhile((other) => other.id != link.id)
        .toList(growable: false);
    return (
      over: link,
      zone: zone,
      parentId: parent?.id,
      index: without(before) + (zone == _MenuDropZone.after ? 1 : 0),
    );
  }

  void _show(_MenuDrop? drop) {
    if (drop == _drop) return;
    _opening?.cancel();
    if (drop != null &&
        drop.zone == _MenuDropZone.inside &&
        drop.over.children.isNotEmpty &&
        !_expanded.contains(drop.over.id)) {
      _opening = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _expanded.add(drop.over.id));
      });
    }
    setState(() => _drop = drop);
  }

  void _endDrag() {
    _opening?.cancel();
    _scroller?.stopAutoScroll();
    if (mounted) {
      setState(() {
        _dragged = null;
        _drop = null;
      });
    }
  }

  void _land(WebsiteNavigation dragged) {
    final drop = _drop;
    _endDrag();
    if (drop == null) return;
    final parentId = drop.parentId;
    if (parentId != null) setState(() => _expanded.add(parentId));
    unawaited(
      widget.onMove([dragged], parentId: parentId, index: drop.index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    final gutter = WebsiteAdminBody.gutterOf(context);
    if (entries.isEmpty) {
      return Center(
        child: Text('Sin enlaces', style: WebsiteEditorLook.label(context)),
      );
    }
    return Scrollbar(
      controller: _scroll,
      child: ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(gutter - 12, 6, gutter - 12, 48),
        itemCount: entries.length,
        itemBuilder: (context, index) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.width + 24),
            child: _target(context, entries[index]),
          ),
        ),
      ),
    );
  }

  Widget _target(BuildContext context, _MenuEntry entry) {
    final link = entry.link;
    return Builder(
      key: ValueKey<String>('navigation-entry-${link.id}'),
      builder: (row) => DragTarget<WebsiteNavigation>(
        onWillAcceptWithDetails: (_) => !widget.busy,
        onMove: (details) {
          final box = row.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          final pointer = details.offset;
          _show(
            _dropOn(
              details.data,
              entry,
              (box.globalToLocal(pointer).dy / box.size.height).clamp(0, 1),
            ),
          );
          final scrollable = Scrollable.maybeOf(row);
          if (scrollable == null) return;
          final scroller = _scroller ??= EdgeDraggingAutoScroller(
            scrollable,
            velocityScalar: 30,
          );
          scroller.startAutoScrollIfNecessary(
            Rect.fromCenter(center: pointer, width: 1, height: 56),
          );
        },
        onLeave: (_) {
          if (_drop?.over.id == link.id) _show(null);
        },
        onAcceptWithDetails: (details) => _land(details.data),
        builder: (context, _, __) => _row(context, entry),
      ),
    );
  }

  Widget _row(BuildContext context, _MenuEntry entry) {
    final (:link, :depth, parent: _) = entry;
    final colors = Theme.of(context).colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final checked = widget.checked;
    final drop = _drop?.over.id == link.id ? _drop : null;
    final expanded = _expanded.contains(link.id);
    final indent = depth * 26.0;

    final chevronWidth = touch ? 40.0 : 28.0;
    final chevron = link.children.isEmpty
        ? SizedBox(width: chevronWidth)
        : IconButton(
            icon: AnimatedRotation(
              turns: expanded ? .25 : 0,
              duration: const Duration(milliseconds: 120),
              child: const Icon(Icons.chevron_right_rounded, size: 18),
            ),
            color: colors.onSurfaceVariant,
            tooltip:
                expanded ? 'Contraer ${link.label}' : 'Expandir ${link.label}',
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: Size(chevronWidth, touch ? 44 : 32),
              fixedSize: Size(chevronWidth, touch ? 44 : 32),
            ),
            onPressed: () => setState(() {
              if (!_expanded.remove(link.id)) _expanded.add(link.id);
            }),
          );

    final handle = SizedBox(
      width: 20,
      height: 40,
      child: Icon(
        Icons.drag_indicator_rounded,
        size: 16,
        color: colors.onSurfaceVariant.withValues(alpha: .7),
      ),
    );

    final row = WebsiteEditorRow(
      title: link.label,
      aside: widget.destinationOf(link),
      tall: true,
      faded: !link.isVisible,
      receiving: drop?.zone == _MenuDropZone.inside,
      selected: checked?.contains(link.id) ?? false,
      onTap: checked == null
          ? () => widget.onOpen(link)
          : () => widget.onCheck(link, !checked.contains(link.id)),
      leading: Padding(
        padding: EdgeInsets.only(left: 4 + indent),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (checked != null)
              Checkbox(
                value: checked.contains(link.id),
                onChanged: (on) => widget.onCheck(link, on ?? false),
                semanticLabel: 'Seleccionar ${link.label}',
                visualDensity: VisualDensity.compact,
              )
            else if (!touch)
              WebsiteEditorRowReveal(child: _draggable(link, handle)),
            chevron,
            if (WebsiteMenuIcons.of(link.icon) != null) ...[
              WebsiteMenuIconView(
                link.icon,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
            ] else
              const SizedBox(width: 4),
          ],
        ),
      ),
      mark: switch (_seenOn(link)) {
        null => null,
        final words => Text(
            words,
            style: WebsiteEditorLook.label(context)
                .copyWith(fontWeight: FontWeight.w700),
          ),
      },
      actionsAlways: true,
      actions: checked != null ? const <Widget>[] : _actions(link, depth),
    );

    final line = drop == null || drop.zone == _MenuDropZone.inside
        ? null
        : Positioned(
            left: 60 +
                indent +
                (drop.zone == _MenuDropZone.after && drop.parentId == link.id
                    ? 26
                    : 0),
            right: 12,
            top: drop.zone == _MenuDropZone.before ? -1 : null,
            bottom: drop.zone == _MenuDropZone.after ? -1 : null,
            height: 2,
            child: ColoredBox(color: websiteEditorAccent(context)),
          );

    final shown = Opacity(
      opacity: _dragged != null && _holds(_dragged!, link.id) ? .4 : 1,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          row,
          if (line != null) line,
        ],
      ),
    );
    if (!touch || checked != null) return shown;
    return LongPressDraggable<WebsiteNavigation>(
      data: link,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _feedback(link),
      onDragStarted: () => setState(() => _dragged = link),
      onDragEnd: (_) => _endDrag(),
      child: shown,
    );
  }

  Widget _draggable(WebsiteNavigation link, Widget handle) =>
      Draggable<WebsiteNavigation>(
        data: link,
        maxSimultaneousDrags: widget.busy ? 0 : 1,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: _feedback(link),
        onDragStarted: () => setState(() => _dragged = link),
        onDragEnd: (_) => _endDrag(),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Semantics(label: 'Mover ${link.label}', child: handle),
        ),
      );

  /// What follows the pointer while an entry is dragged.
  Widget _feedback(WebsiteNavigation link) {
    final theme = Theme.of(context);
    final inside =
        _NavigationManagementPageState._flatten(link.children).length;
    return Theme(
      data: theme,
      child: Transform.translate(
        offset: const Offset(12, -18),
        child: Material(
          color: theme.colorScheme.surfaceContainerHigh,
          elevation: 8,
          borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              inside == 0 ? link.label : '${link.label}  +$inside',
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Why it is not seen everywhere; null when it is.
  String? _seenOn(WebsiteNavigation link) {
    if (!link.isVisible) return 'Oculto';
    if (link.showOnDesktop && link.showOnMobile) return null;
    if (link.showOnDesktop) return 'Sólo computador';
    return link.showOnMobile ? 'Sólo teléfono' : 'Oculto';
  }

  List<Widget> _actions(WebsiteNavigation link, int depth) {
    final colors = Theme.of(context).colorScheme;
    final hides = link.isVisible;
    PopupMenuItem<_MenuAction> item(
      _MenuAction action,
      String name, {
      bool destructive = false,
    }) =>
        PopupMenuItem<_MenuAction>(
          value: action,
          height: 40,
          child: Text(
            name,
            style: WebsiteEditorLook.value(context).copyWith(
              color: destructive ? colors.error : null,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    return [
      if (depth + 1 < widget.levels && !VbDensity.resolve(context).isTouch)
        IconButton(
          icon: const Icon(Icons.add_rounded, size: 18),
          color: colors.onSurfaceVariant,
          tooltip: 'Agregar en ${link.label}',
          onPressed: () => widget.onAddInside(link),
        ),
      if (!VbDensity.resolve(context).isTouch)
        IconButton(
          icon: Icon(
            hides ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 17,
          ),
          color: colors.onSurfaceVariant,
          tooltip: hides ? 'Ocultar ${link.label}' : 'Mostrar ${link.label}',
          onPressed: () => widget.onToggleVisibility(link),
        ),
      PopupMenuButton<_MenuAction>(
        tooltip: 'Más de ${link.label}',
        icon: Icon(
          Icons.more_horiz_rounded,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        onSelected: (action) => switch (action) {
          _MenuAction.open => widget.onOpen(link),
          _MenuAction.inside => widget.onAddInside(link),
          _MenuAction.visibility => widget.onToggleVisibility(link),
          _MenuAction.moveTo => widget.onMoveTo(link),
          _MenuAction.check => widget.onStartChecking(link),
          _MenuAction.delete => widget.onDelete(link),
        },
        itemBuilder: (_) => [
          item(_MenuAction.open, 'Editar'),
          if (depth + 1 < widget.levels)
            item(_MenuAction.inside, 'Agregar dentro'),
          item(_MenuAction.visibility, hides ? 'Ocultar' : 'Mostrar'),
          const PopupMenuDivider(height: 9),
          item(_MenuAction.moveTo, 'Mover a…'),
          item(_MenuAction.check, 'Seleccionar varios'),
          const PopupMenuDivider(height: 9),
          item(_MenuAction.delete, 'Eliminar', destructive: true),
        ],
      ),
    ];
  }
}
