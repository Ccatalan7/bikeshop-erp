import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/website_edit_mode_provider.dart';
import 'website_editor_control_density.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';

/// Opens a window of the editor: in the editor's look wherever the editor
/// is, in the ERP's where one of its own pages asks for it.
Future<T?> showWebsiteEditorDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final editing = WebsiteEditorHostTheme.maybeOf(context) != null ||
      (Provider.of<WebsiteEditModeProvider?>(context, listen: false)
              ?.isInEditorContext ??
          false);
  final theme = editing
      ? WebsiteEditorInspectorTheme.resolveFrom(context)
      : Theme.of(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    builder: (context) => Theme(data: theme, child: Builder(builder: builder)),
  );
}

/// A window of the editor: its name and the way out at the top, what it
/// holds, and what ends it at its foot. All of them are this one.
class WebsiteEditorDialog extends StatelessWidget {
  const WebsiteEditorDialog({
    super.key,
    required this.title,
    required this.child,
    this.tools = const <Widget>[],
    this.actions = const <Widget>[],
    this.width = 480,
    this.height,
    this.closeKey,
    this.closable = true,
  });

  final String title;

  /// What can be done from its top, before the way out.
  final List<Widget> tools;

  /// What it holds. Without a [height] it is as tall as it needs and scrolls
  /// when it does not fit, with the window's own margins; with one it fills
  /// what is left, edge to edge (a list with its own scroll).
  final Widget child;
  final List<Widget> actions;
  final double width;
  final double? height;
  final Key? closeKey;

  /// Whether it can be left now.
  final bool closable;

  /// The space between its edge and what it holds.
  static const double margin = 18;

  static const double _radius = 14;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final screen = MediaQuery.sizeOf(context);
    final inset = screen.width < 720 ? 12.0 : 40.0;
    final height = this.height;
    return WebsiteEditorControlDensityScope.resolved(
      context: context,
      child: Dialog(
        backgroundColor: colors.surface,
        insetPadding: EdgeInsets.all(inset),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width,
            maxHeight: height ?? math.max(0, screen.height - inset * 2),
          ),
          child: Column(
            mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(margin, 10, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: WebsiteEditorLook.title(context),
                        ),
                      ),
                    ),
                    ...tools,
                    IconButton(
                      key: closeKey,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: colors.onSurfaceVariant,
                      tooltip: 'Cerrar',
                      onPressed:
                          closable ? () => Navigator.of(context).pop() : null,
                    ),
                  ],
                ),
              ),
              if (height == null)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(margin, 6, margin, 16),
                    child: child,
                  ),
                )
              else
                Expanded(child: child),
              if (actions.isNotEmpty) ...[
                if (height != null)
                  Divider(height: 1, color: colors.outlineVariant),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    height == null ? 0 : 10,
                    margin,
                    14,
                  ),
                  // Only one of them is the window's: the others are plain.
                  child: TextButtonTheme(
                    data: TextButtonThemeData(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurface,
                      ),
                    ),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      overflowAlignment: OverflowBarAlignment.end,
                      spacing: 8,
                      overflowSpacing: 4,
                      children: actions,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks before what cannot be taken back; everything that can be undone is
/// done without asking. `false` when it was let go.
Future<bool> confirmInWebsiteEditor(
  BuildContext context, {
  required String title,
  required String action,
  String? detail,
  bool destructive = true,
  Key? actionKey,
}) async {
  final sure = await showWebsiteEditorDialog<bool>(
    context,
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return WebsiteEditorDialog(
        title: title,
        width: 380,
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: actionKey,
            onPressed: () => Navigator.of(context).pop(true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  )
                : null,
            child: Text(action),
          ),
        ],
        child: detail == null
            ? const SizedBox.shrink()
            : Text(
                detail,
                style: WebsiteEditorLook.value(context).copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
      );
    },
  );
  return sure ?? false;
}
