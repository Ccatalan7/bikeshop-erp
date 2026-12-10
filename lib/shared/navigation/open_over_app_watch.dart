import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Whether a dialog, a sheet or a menu is open on the ERP's outer navigator,
/// the one `showDialog`, `showModalBottomSheet` and `showMenu` use by
/// default (`useRootNavigator: true`), over the workspace system.
///
/// Each workspace has a router of its own inside that outer app, so a popup
/// opened on the outer navigator leaves the workspace's page current
/// ([ModalRoute.isCurrentOf] stays true there). A part of the screen that the
/// browser draws over Flutter (the editor's «Vista HTML», a frame on the ERP
/// on the web) asks this one too before it takes the pointer: «Ir a página»
/// opened there and its clicks, keys and wheel went to the page under it
/// (R-50, 2026-12-09).
class OpenOverAppWatch extends NavigatorObserver {
  OpenOverAppWatch._();

  /// The outer app's watch (`navigatorObservers` of its `MaterialApp`).
  static final OpenOverAppWatch instance = OpenOverAppWatch._();

  int _popups = 0;

  /// `true` while at least one popup route is open on the outer navigator.
  final ValueNotifier<bool> open = ValueNotifier<bool>(false);

  void _count(int delta) {
    _popups = math.max(0, _popups + delta);
    open.value = _popups > 0;
  }

  static int _weight(Route<dynamic>? route) => route is PopupRoute ? 1 : 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(_weight(route));

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(-_weight(route));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(-_weight(route));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _count(_weight(newRoute) - _weight(oldRoute));
}
