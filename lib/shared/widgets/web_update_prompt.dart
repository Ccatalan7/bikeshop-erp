import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_activity.dart';
import '../services/network/unsaved_changes_journal.dart';
import '../services/unsaved_work.dart';
import '../services/web_release.dart';
import '../services/workspace_manager.dart';
import '../themes/vinabike_theme_roles.dart';
import 'open_dialog.dart';
import 'vb_status_pill.dart';

/// La página del ERP se pone al día sola.
///
/// Al abrirla siempre llega la última versión. La que queda abierta seguía con
/// la de antes hasta que alguien la recargara: un iPhone con el ERP en la
/// pantalla de inicio la guarda por días (2026-12-26). Al volver a ella, o si
/// nadie la toca, se recarga donde estaba. Con algo escrito, un diálogo
/// abierto o más de una pestaña espera, y queda el aviso con «Actualizar».
class WebUpdatePrompt extends StatefulWidget {
  const WebUpdatePrompt({super.key, this.release, this.activity, this.now});

  final WebRelease? release;
  final AppActivity? activity;
  final DateTime Function()? now;

  @override
  State<WebUpdatePrompt> createState() => _WebUpdatePromptState();
}

class _WebUpdatePromptState extends State<WebUpdatePrompt>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(minutes: 5);

  /// Quien vuelve después de esto no está a mitad de un toque.
  static const _away = Duration(minutes: 1);

  /// A la vista y sin que nadie la toque.
  static const _quiet = Duration(minutes: 15);

  late final WebRelease _release = widget.release ?? const WebRelease();
  late final AppActivity _activity = widget.activity ?? AppActivity.instance;
  DateTime Function() get _now => widget.now ?? DateTime.now;

  Timer? _poll;
  DateTime? _hiddenAt;
  bool _checking = false;

  /// La versión publicada, si es otra que la de esta página.
  String? _ready;

  @override
  void initState() {
    super.initState();
    if (_release.running.isEmpty) return;
    _activity.attach();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(_pollInterval, (_) => unawaited(_check()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _hiddenAt ??= _now();
      case AppLifecycleState.resumed:
        final hiddenAt = _hiddenAt;
        _hiddenAt = null;
        if (hiddenAt == null) return;
        unawaited(_check(away: _now().difference(hiddenAt)));
      default:
        break;
    }
  }

  Future<void> _check({Duration away = Duration.zero}) async {
    if (_checking) return;
    _checking = true;
    try {
      final published = await _release.published();
      if (!mounted || published == null) return;
      final ready = published == _release.running ? null : published;
      if (ready != _ready) setState(() => _ready = ready);
      if (ready == null || ready == _release.tried) return;
      if (away < _away && _activity.idleFor < _quiet) return;
      if (_wouldLoseSomething()) return;
      _reload(ready);
    } finally {
      _checking = false;
    }
  }

  bool _wouldLoseSomething() {
    final tabs = context.read<WorkspaceManager?>()?.workspaces.length ?? 0;
    return tabs > 1 ||
        UnsavedChangesJournal.instance.hasWritesInFlight ||
        UnsavedWork.any ||
        hasDialogOpen(context) ||
        hasTouchedForm() ||
        _hasTypedText();
  }

  /// Un mensaje, una búsqueda o una nota a medio escribir en cualquier parte:
  /// en la página vive sólo en la pantalla.
  bool _hasTypedText() {
    final root = Navigator.maybeOf(context, rootNavigator: true)?.context;
    return root != null && hasTypedTextWithin(root);
  }

  void _reload(String published) {
    _release
      ..rememberTried(published)
      ..reload();
  }

  Future<void> _update(String published) async {
    if (UnsavedWork.any || hasTouchedForm()) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hay cambios sin guardar'),
          content: const Text('Al actualizar se pierden.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Actualizar igual'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Seguir editando'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    _reload(published);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready;
    if (ready == null) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('web-update-ready'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Center(
        heightFactor: 1,
        child: VbStatusPill(
          tone: VinabikeThemeRoles.of(context).info,
          icon: Icons.system_update_alt_rounded,
          title: 'Versión nueva',
          actionLabel: 'Actualizar',
          onTap: () => unawaited(_update(ready)),
        ),
      ),
    );
  }
}
