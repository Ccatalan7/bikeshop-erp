import 'dart:async';

import 'package:flutter/widgets.dart';

/// A screenful of what was found, and how many there are in all.
typedef WebsiteCatalogAnswer<T> = ({List<T> found, int total});

/// A search of the catalog while it is written in and scrolled: the answer to
/// the last thing asked, and more of it as its end comes near.
class WebsiteCatalogSearch<T> extends ChangeNotifier {
  WebsiteCatalogSearch(this._ask);

  final Future<WebsiteCatalogAnswer<T>> Function(String query, int offset) _ask;

  List<T> get found => _found;
  List<T> _found = List<T>.empty();

  /// How many there are in all, of which [found] are the first.
  int get total => _total;
  int _total = 0;

  String get query => _query;
  String _query = '';

  bool get reading => _reading;
  bool _reading = false;

  /// Why the last thing asked got no answer.
  Object? get error => _error;
  Object? _error;

  /// The last thing asked: an answer to anything before it is dropped.
  int _asked = 0;
  Timer? _writing;
  bool _disposed = false;

  /// What is being looked for, as it is written.
  void write(String text) {
    _writing?.cancel();
    _writing = Timer(const Duration(milliseconds: 250), () {
      final query = text.trim();
      if (query == _query) return;
      _query = query;
      read();
    });
  }

  /// Asks from the start.
  Future<void> read() => _read(0);

  /// Asks for the next ones, if there are any.
  Future<void> readMore() async {
    if (_reading || _error != null || _found.length >= _total) return;
    await _read(_found.length);
  }

  /// Follows a list's scroll: its next ones are asked for before its end.
  bool follow(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.extentAfter < 600) {
      unawaited(readMore());
    }
    return false;
  }

  Future<void> _read(int offset) async {
    final asked = ++_asked;
    _reading = true;
    _error = null;
    notifyListeners();
    try {
      final answer = await _ask(_query, offset);
      if (_disposed || asked != _asked) return;
      _found = List<T>.unmodifiable(
        offset == 0 ? answer.found : <T>[..._found, ...answer.found],
      );
      // An empty answer is the end of it, whatever was promised.
      _total = answer.found.isEmpty ? _found.length : answer.total;
    } catch (error) {
      if (_disposed || asked != _asked) return;
      debugPrint('No se pudo buscar en el catálogo: $error');
      if (offset == 0) {
        _found = List<T>.empty();
        _total = 0;
      }
      _error = error;
    }
    _reading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _writing?.cancel();
    super.dispose();
  }
}
