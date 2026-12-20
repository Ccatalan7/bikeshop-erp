import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/workspace_chrome_theme.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/compact_messages_host.dart';
import '../../../shared/widgets/main_layout.dart';
import '../models/day_close.dart';
import '../services/day_close_service.dart';
import '../widgets/day_close_view.dart';

/// El aviso conserva las cifras que se sabían al salir. Cada apertura pide
/// las de ese día una vez, aunque se haya anotado un cobro más tarde.
class DayClosePage extends StatefulWidget {
  const DayClosePage({
    super.key,
    this.day,
    this.service,
    this.includeWorkspaceShell = true,
  });

  final String? day;
  final DayCloseService? service;
  final bool includeWorkspaceShell;

  @override
  State<DayClosePage> createState() => _DayClosePageState();
}

class _DayClosePageState extends State<DayClosePage> {
  late Future<DayClose?> _reading = _read();

  Future<DayClose?> _read() =>
      (widget.service ?? DayCloseService()).load(widget.day);

  @override
  void didUpdateWidget(DayClosePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day || oldWidget.service != widget.service) {
      _reading = _read();
    }
  }

  void _openRoute(String route) {
    final workspace = context.read<WorkspaceManager?>();
    unawaited(workspace?.pushActiveWorkspace<void>(route) ??
        context.push<void>(route));
  }

  void _openItem(CloseItem item) {
    if (item.taskId case final id?) {
      context.read<RightToolbarService>().openConversation(
            tool: ToolbarTool.tasks,
            conversationId: id,
          );
    } else if (item.jobId != null && !item.opensChat) {
      _openRoute('/taller/pegas/${Uri.encodeComponent(item.jobId!)}');
    } else if (item.conversationId case final id?) {
      context.read<RightToolbarService>().openChat(id);
      CompactMessagesHost.ensureOpen(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = FutureBuilder<DayClose?>(
      key: ValueKey(widget.day),
      future: _reading,
      builder: (context, snapshot) {
        final close = snapshot.data;
        final error = snapshot.error;
        final denied = error is PostgrestException && error.code == '42501';
        final loading = snapshot.connectionState != ConnectionState.done;
        final chrome = WorkspaceChromeTheme.resolveFromTheme(Theme.of(context));
        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
          body: Column(children: [
            Material(
              color: chrome.canvas,
              child: SafeArea(
                bottom: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 58),
                  child: Row(children: [
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Volver',
                      onPressed: () => ReturnNavigation.close(context,
                          fallbackRoute: '/accounting/cash'),
                      icon: const Icon(Icons.chevron_left_rounded),
                      color: chrome.foreground,
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                    ),
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 10, 16, 10),
                      child: Text(close?.title ?? 'Cierre del día',
                          style: TextStyle(
                              color: chrome.foreground,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700)),
                    )),
                  ]),
                ),
              ),
            ),
            Expanded(
                child: SafeArea(
              top: false,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : close != null
                      ? DayCloseView(
                          close: close,
                          onOpen: _openItem,
                          onCash: () => _openRoute('/accounting/cash'),
                        )
                      : Center(
                          child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(denied
                                ? 'Sin acceso a Caja'
                                : error != null
                                    ? 'No se pudo leer el cierre'
                                    : 'Sin cierre registrado'),
                            if (error != null && !denied)
                              TextButton(
                                onPressed: () =>
                                    setState(() => _reading = _read()),
                                child: const Text('Volver a intentar'),
                              ),
                          ],
                        )),
            )),
          ]),
        );
      },
    );
    // The phone detail has just its return bar. Keep the normal workspace
    // rails and tab inset around the page on desktop.
    if (!widget.includeWorkspaceShell ||
        ResponsiveViewport.usesCompactShell(context)) {
      return content;
    }
    return MainLayout(title: 'Cierre del día', body: content);
  }
}
