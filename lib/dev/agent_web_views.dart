import 'package:flutter/foundation.dart';

/// A web view of the app that an agent may look into (debug only): how its
/// page is asked something and how its picture is taken.
///
/// A native web view is a system view over the Flutter frame: `read` and
/// `shot` of `app_control.sh` do not see inside it, and its synthetic
/// pointers do not reach it. Until 2026-12-10 the only way in was the real
/// mouse with the window in front, so the five stages of the site editor's
/// direct editing were checked on a stand-in page and never in the app: the
/// page jumped to its top after every drag and nobody had seen it.
@immutable
class AgentWebView {
  const AgentWebView({required this.evaluate, required this.snapshot});

  /// Runs [source] in the page and answers its value.
  final Future<Object?> Function(String source) evaluate;

  /// The page as it is drawn now, as a PNG.
  final Future<Uint8List?> Function() snapshot;
}

final Map<String, AgentWebView> _views = {};

/// Names [view] for the agent while it is on screen. Does nothing outside
/// debug.
void registerAgentWebView(String name, AgentWebView view) {
  if (!kDebugMode) return;
  _views[name] = view;
}

/// Forgets [view], if [name] is still it.
void unregisterAgentWebView(String name, AgentWebView view) {
  if (identical(_views[name], view)) _views.remove(name);
}

/// The view named [name]; without a name, the only one on screen.
AgentWebView? agentWebView([String? name]) {
  if (name != null && name.isNotEmpty) return _views[name];
  return _views.length == 1 ? _views.values.single : null;
}

/// The names an agent can ask for.
List<String> get agentWebViewNames => _views.keys.toList(growable: false);
