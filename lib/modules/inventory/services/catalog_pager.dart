import 'dart:async';

import '../models/catalog_page.dart';
import '../models/inventory_models.dart';

/// Owns the rows of one screen. A new filter invalidates all older work at
/// the keystroke, before debounce, while leaving the last good page on screen.
class CatalogPager {
  CatalogPager(
      {required this.fetch,
      required this.changed,
      required this.failed,
      this.idle});

  final Future<CatalogPage> Function(CatalogQuery, int) fetch;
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

  final _pages = <int, CatalogPage>{};
  final _loading = <int>{};
  final _unavailable = <int>{};
  final _requested = <int>{};
  CatalogQuery? _shown;
  int _generation = 0;
  Timer? _debounce;
  bool _closed = false;
  bool pending = false;
  int target = 1;
  int get generation => _generation;
  CatalogPage? current;

  Iterable<Product> get rows => _pages.values.expand((p) => p.rows);
  List<Product> get components => [
        for (final page in _pages.values) ...page.components,
      ];
  Map<String, int> get quantities => {
        for (final page in _pages.values) ...page.quantities,
      };

  Future<void> request(CatalogQuery query, int page,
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
  Product? row(int index) {
    final block = _pages[index ~/ CatalogQuery.size + 1];
    final offset = index % CatalogQuery.size;
    return block != null && offset < block.rows.length
        ? block.rows[offset]
        : null;
  }

  void visit(int index) {
    final page = index ~/ CatalogQuery.size + 1;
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

  Future<void> _load(CatalogQuery query, int page, int ticket,
      {required bool replace}) async {
    _inFlight++;
    try {
      await _receive(query, page, ticket, replace: replace);
    } finally {
      _inFlight--;
      if (!_closed && !busy) idle?.call();
    }
  }

  Future<void> _receive(CatalogQuery query, int page, int ticket,
      {required bool replace}) async {
    late final CatalogPage result;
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
