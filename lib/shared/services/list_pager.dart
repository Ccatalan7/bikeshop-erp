import 'dart:async';

abstract interface class ListBlock<Row> {
  int get page;
  int get total;
  List<Row> get rows;
}

/// Owns the rows of one screen. A new filter invalidates all older work at
/// the keystroke, before debounce, while leaving the last good page on screen.
class ListPager<Query, Page extends ListBlock<Row>, Row> {
  ListPager(
      {required this.pageSize,
      required this.fetch,
      required this.changed,
      required this.failed,
      this.idle});

  final int pageSize;
  final Future<Page> Function(Query, int) fetch;
  final void Function() changed;
  final void Function(Object) failed;
  final void Function()? idle;
  int _inFlight = 0;
  bool get busy => pending || _inFlight != 0;

  /// Stop only work that has not left the device. An outstanding request
  /// can still fill its page, but notices must wait for its completion.
  bool deferScheduled() {
    _requested.clear();
    if (_debounce?.isActive != true) return false;
    _debounce!.cancel();
    pending = false;
    return true;
  }

  final _pages = <int, Page>{};
  final _loading = <int>{};
  final _unavailable = <int>{};
  final _requested = <int>{};
  Query? _shown;
  Query? get shown => _shown;
  int _generation = 0;
  Timer? _debounce;
  bool _closed = false;
  bool pending = false;
  int target = 1;
  int get generation => _generation;
  Page? current;

  Iterable<Page> get pages => _pages.values;
  Iterable<Row> get rows => pages.expand((p) => p.rows);
  Future<void> request(Query query, int page,
      {Duration delay = Duration.zero}) {
    _debounce?.cancel();
    _loading.clear();
    _requested.clear();
    _unavailable.clear();
    final ticket = ++_generation;
    target = page;
    pending = true;
    if (delay == Duration.zero) {
      return _load(query, page, ticket, replace: true);
    }
    _debounce = Timer(delay, () => _load(query, page, ticket, replace: true));
    return Future.value();
  }

  /// Continuous mobile lists and grids ask for a block only when the builder
  /// reaches it. Keep neighbours for rows straddling a page boundary.
  Row? row(int index) {
    final block = _pages[index ~/ pageSize + 1];
    final offset = index % pageSize;
    return block != null && offset < block.rows.length
        ? block.rows[offset]
        : null;
  }

  void visit(int index) {
    final page = index ~/ pageSize + 1;
    final block = _pages[page];
    final shown = _shown;
    if (!_closed && !pending && shown != null) {
      target = page;
      if (block != null) current = block;
      if (block == null &&
          !_loading.contains(page) &&
          !_unavailable.contains(page)) {
        // A sliver can visit many intermediate indices during a jump. Wait
        // until layout finishes and load only the blocks at the destination.
        final scheduled = _requested.isNotEmpty;
        _requested.add(page);
        if (!scheduled) {
          final ticket = _generation;
          scheduleMicrotask(() {
            if (_closed || ticket != _generation) return;
            final wanted = _requested.toList();
            _requested.clear();
            for (final key in wanted) {
              if (_near(key) && _loading.add(key)) {
                unawaited(_load(shown, key, ticket, replace: false));
              }
            }
          });
        }
      }
    }
  }

  bool _near(int page) => (target - page).abs() <= 1;

  Future<void> _load(Query query, int page, int ticket,
      {required bool replace}) async {
    _inFlight++;
    try {
      await _receive(query, page, ticket, replace: replace);
    } finally {
      _inFlight--;
      if (!_closed && !busy) idle?.call();
    }
  }

  Future<void> _receive(Query query, int page, int ticket,
      {required bool replace}) async {
    late final Page result;
    try {
      result = await fetch(query, page);
    } catch (error) {
      if (_closed || ticket != _generation || (!replace && !_near(page))) {
        return;
      }
      if (replace) {
        pending = false;
      } else {
        // Rebuilding a placeholder must not start an endless retry loop.
        _unavailable.add(page);
      }
      failed(error);
      return;
    } finally {
      if (ticket == _generation) _loading.remove(page);
    }
    if (_closed || ticket != _generation || (!replace && !_near(page))) return;
    if (replace || current?.total != result.total) {
      _pages.clear();
      target = result.page;
    }
    pending = false;
    _shown = query;
    _pages.removeWhere((key, _) => !_near(key));
    _pages[result.page] = result;
    current = _pages[target] ?? result;
    changed();
  }

  void clear() {
    _generation++;
    _debounce?.cancel();
    _pages.clear();
    _shown = null;
    current = null;
    pending = false;
    target = 1;
  }

  void dispose() {
    _closed = true;
    clear();
  }
}

/// One immediate read, then one after a burst has stopped. When hidden,
/// remember that the screen needs a refresh without polling or fetching.
class ListRefresh {
  ListRefresh({required ListPager pager, required this.refresh})
      : _busy = (() => pager.busy),
        _defer = pager.deferScheduled;

  ListRefresh.report({required bool Function() busy, required this.refresh})
      : _busy = busy,
        _defer = null;

  final bool Function() _busy;
  final bool Function()? _defer;
  final void Function() refresh;
  bool _dirty = true;
  bool _closed = false;
  bool _visible = false;
  bool get visible => _visible;
  Timer? _quiet;

  void setVisible(bool value) {
    if (_closed || value == _visible) return;
    _visible = value;
    if (value) {
      idle();
    } else {
      _quiet?.cancel();
      _quiet = null;
      if (_defer?.call() == true) _dirty = true;
    }
  }

  void notice() {
    if (_closed) return;
    _dirty = true;
    if (!_visible) return;
    final first = _quiet == null;
    _quiet?.cancel();
    _quiet = Timer(const Duration(seconds: 2), () {
      _quiet = null;
      idle();
    });
    if (first && !_busy()) _run();
  }

  // A local commit must not wait behind the trailing edge of a burst.
  void local() {
    _quiet?.cancel();
    _quiet = null;
    _dirty = true;
    idle();
  }

  void idle() {
    if (!_closed && _visible && _dirty && _quiet == null && !_busy()) _run();
  }

  void _run() {
    _dirty = false;
    refresh();
  }

  void dispose() {
    _closed = true;
    _quiet?.cancel();
  }
}
