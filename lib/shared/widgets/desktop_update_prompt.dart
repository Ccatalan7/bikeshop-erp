import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/desktop_release_notes.dart';
import '../services/app_activity.dart';
import '../services/app_installation_service.dart';
import '../services/desktop_auto_update.dart';
import '../services/desktop_update_service.dart';
import '../services/network/unsaved_changes_journal.dart';
import '../services/unsaved_work.dart';
import '../services/workspace_manager.dart';

/// La versión nueva: se baja sola y se instala sola cuando nadie está usando
/// la app ([autoUpdateWait]). El aviso queda para quien la quiera al tiro.
class DesktopUpdatePrompt extends StatefulWidget {
  const DesktopUpdatePrompt({super.key, this.activity, this.installations});

  final AppActivity? activity;
  final AppInstallationService? installations;

  @override
  State<DesktopUpdatePrompt> createState() => _DesktopUpdatePromptState();
}

class _DesktopUpdatePromptState extends State<DesktopUpdatePrompt> {
  static const _pollInterval = Duration(minutes: 1);

  /// Lo que se ve «Actualizando» antes de que la app se cierre sola. Quien
  /// apretó «Reiniciar» ya sabe por qué; ahí alcanza a guardarse qué pestañas
  /// había.
  static const _notice = Duration(seconds: 3);
  static const _noticeWhenAsked = Duration(seconds: 1);

  /// Cada cuánto se repite, a lo más, que una versión espera por lo mismo.
  static const _reportEvery = Duration(hours: 1);

  late final AppActivity _activity = widget.activity ?? AppActivity.instance;
  late final AppInstallationService _installations =
      widget.installations ?? AppInstallationService();
  final Stopwatch _open = Stopwatch()..start();

  Timer? _pollTimer;
  StreamSubscription<Duration>? _returns;
  bool _deciding = false;
  bool _installsAlone = true;
  (String?, String?)? _reported;
  final Map<(String?, String?), DateTime> _reportedAt = {};

  @override
  void initState() {
    super.initState();
    if (context.read<DesktopUpdateService>().installsAlone) {
      _activity.attach();
      _returns = _activity.returns.listen(
        (absence) => unawaited(_installIfFree(absence: absence)),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
    _pollTimer = Timer.periodic(
      _pollInterval,
      (_) => unawaited(_check(force: true)),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    unawaited(_returns?.cancel());
    super.dispose();
  }

  Future<void> _check({bool force = false}) async {
    if (!mounted) return;
    final service = context.read<DesktopUpdateService>();
    if (!service.isSupported || service.isUpdating) return;
    await service.checkForUpdate(force: force, revealDismissed: false);
    await _installIfFree();
  }

  /// Instala la versión lista si nadie pierde nada con eso.
  Future<void> _installIfFree({Duration? absence}) async {
    if (!mounted || _deciding) return;
    final service = context.read<DesktopUpdateService>();
    if (!service.installsAlone || service.isUpdating) return;
    _deciding = true;
    try {
      final update = service.readyUpdate;
      if (update == null) {
        await _report(service, null, null);
        return;
      }
      final wait = await _waitFor(service, update, absence);
      if (wait != null) {
        await _report(service, update, wait);
        return;
      }
      // Recién ahora se lee el interruptor. Sin respuesta no hay internet, y
      // sin internet el instalador tampoco puede comprobar la versión.
      final allowed = await _installations.checkin(
        version: service.runningTag,
        readyVersion: update.tag,
      );
      if (allowed != null) _setInstallsAlone(allowed);
      if (allowed != true || !mounted) return;
      // Un computador que despierta tiene bajada la de anoche y puede haber otra
      // más nueva: el instalador sólo pone la última.
      if (absence != null) {
        await service.checkForUpdate(force: true, revealDismissed: false);
      }
      // Preguntar tomó un momento: alguien pudo haber vuelto en eso.
      if (service.readyUpdate?.tag != update.tag ||
          await _waitFor(service, update, absence) != null ||
          !mounted) {
        return;
      }
      await _install(service, automatic: true);
    } catch (error) {
      debugPrint('La actualización no se instaló sola: $error');
    } finally {
      _deciding = false;
    }
  }

  Future<AutoUpdateWait?> _waitFor(
    DesktopUpdateService service,
    DesktopUpdateInfo update,
    Duration? absence,
  ) async {
    final now = DateTime.now();
    final installedAt = await service.installedAt();
    final triedAt = await service.automaticAttemptAt(update.tag);
    if (!mounted) return AutoUpdateWait.inUse;
    return autoUpdateWait(AutoUpdateFacts(
      enabled: _installsAlone,
      failed: service.errorMessage != null,
      sinceInstalled: installedAt == null ? null : now.difference(installedAt),
      sinceTried: triedAt == null ? null : now.difference(triedAt),
      openFor: _open.elapsed,
      touched: _activity.touched,
      idleFor: _activity.idleFor,
      absence: absence,
      isSaving: UnsavedChangesJournal.instance.hasWritesInFlight,
      hasUnsavedWork: () =>
          UnsavedWork.any || _hasDialogOpen() || hasTouchedForm(),
    ));
  }

  /// Un diálogo, una hoja o un menú abierto, en la app o en cualquiera de sus
  /// pestañas: alguien dejó una pregunta a medio contestar.
  bool _hasDialogOpen() {
    bool onTop(NavigatorState? navigator) {
      Route<dynamic>? top;
      // Se detiene en la primera: mira la de encima sin cerrar ninguna.
      navigator?.popUntil((route) {
        top = route;
        return true;
      });
      return top is PopupRoute;
    }

    if (onTop(Navigator.maybeOf(context, rootNavigator: true))) return true;
    final workspaces =
        context.read<WorkspaceManager?>()?.workspaces ?? const <Workspace>[];
    return workspaces.any(
      (workspace) => onTop(
        workspace.router?.routerDelegate.navigatorKey.currentState,
      ),
    );
  }

  Future<void> _report(
    DesktopUpdateService service,
    DesktopUpdateInfo? update,
    AutoUpdateWait? wait,
  ) async {
    if (service.runningTag.isEmpty) return;
    final state = (update?.tag, wait?.code);
    final before = _reportedAt[state];
    // Lo mismo no se dice dos veces; apagada, sí: la respuesta trae el
    // interruptor, y así se entera cuando el taller lo vuelve a prender.
    if (state == _reported && wait != AutoUpdateWait.off ||
        before != null && DateTime.now().difference(before) < _reportEvery) {
      return;
    }
    final allowed = await _installations.checkin(
      version: service.runningTag,
      readyVersion: update?.tag,
      waitingFor: wait?.code,
    );
    if (allowed == null) return;
    _reported = state;
    _reportedAt[state] = DateTime.now();
    _setInstallsAlone(allowed);
  }

  void _setInstallsAlone(bool value) {
    if (!mounted || value == _installsAlone) return;
    setState(() => _installsAlone = value);
  }

  Future<void> _install(
    DesktopUpdateService service, {
    bool automatic = false,
  }) async {
    await context.read<WorkspaceManager?>()?.rememberForUpdate();
    await service.startUpdate(
      automatic: automatic,
      inBackground: automatic &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed,
      notice: automatic ? _notice : _noticeWhenAsked,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<DesktopUpdateService>(
      builder: (context, service, _) {
        if (!service.isSupported) {
          return const SizedBox.shrink();
        }

        if (service.hasDismissedReadyUpdate) {
          return const SizedBox.shrink();
        }

        final update = service.availableUpdate;
        if (update == null) {
          return const SizedBox.shrink();
        }

        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        final hasPrepareError = service.errorMessage != null &&
            !service.isPreparing &&
            !service.isUpdateReady &&
            !service.isUpdating;

        if (!service.isUpdating && !service.isUpdateReady && !hasPrepareError) {
          return const SizedBox.shrink();
        }

        final String title;
        final String? body;
        final IconData icon;
        final Color iconColor;
        final bool showProgress;

        final version = plainVersion(update.tag);
        if (service.isUpdating) {
          title = 'Actualizando a la $version';
          body = 'Vuelve con las mismas pestañas';
          icon = Icons.restart_alt_rounded;
          iconColor = colorScheme.primary;
          showProgress = true;
        } else if (hasPrepareError) {
          title = 'No se pudo preparar la $version';
          body = service.installsAlone
              ? 'Se reintenta sola en una hora'
              : service.errorMessage;
          icon = Icons.error_outline_rounded;
          iconColor = colorScheme.error;
          showProgress = false;
        } else {
          title = 'Versión $version lista';
          body = service.installsAlone && _installsAlone
              ? 'Se instala sola en una pausa'
              : 'Se instala al reiniciar';
          icon = Icons.system_update_alt_rounded;
          iconColor = colorScheme.primary;
          showProgress = false;
        }

        return Positioned(
          top: 56,
          right: 72,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Material(
              color: colorScheme.surface,
              elevation: 2,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          icon,
                          size: 20,
                          color: iconColor,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (body != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  body,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (!service.isUpdating) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Cerrar',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: service.dismissAvailableUpdate,
                          ),
                        ],
                      ],
                    ),
                    if (showProgress) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(minHeight: 3),
                    ],
                    if (!service.isUpdating) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (service.isUpdateReady &&
                                update.releaseNotes != null) ...[
                              TextButton(
                                key: const ValueKey(
                                  'desktop-update-whats-new-button',
                                ),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                onPressed: () => showDesktopReleaseNotesDialog(
                                  context,
                                  update.releaseNotes!,
                                ),
                                child: const Text('Novedades'),
                              ),
                            ],
                            FilledButton.icon(
                              key: const ValueKey(
                                'desktop-update-primary-button',
                              ),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: _primaryActionFor(context, service),
                              icon: _primaryIconFor(service, hasPrepareError),
                              label: Text(_primaryLabelFor(
                                service,
                                hasPrepareError,
                              )),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  VoidCallback? _primaryActionFor(
    BuildContext context,
    DesktopUpdateService service,
  ) {
    if (service.isUpdating || service.isPreparing) return null;
    if (service.errorMessage != null && !service.isUpdateReady) {
      return () => service.checkForUpdate(force: true);
    }
    if (!service.isUpdateReady) return null;
    return () => _startUpdate(context);
  }

  Widget _primaryIconFor(
    DesktopUpdateService service,
    bool hasPrepareError,
  ) {
    if (service.isUpdating || service.isPreparing) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (hasPrepareError) {
      return const Icon(Icons.refresh_rounded, size: 18);
    }
    return const Icon(Icons.restart_alt_rounded, size: 18);
  }

  String _primaryLabelFor(
    DesktopUpdateService service,
    bool hasPrepareError,
  ) {
    if (service.isUpdating) return 'Reiniciando';
    if (hasPrepareError) return 'Reintentar';
    if (service.isPreparing || !service.isUpdateReady) return 'Descargando';
    return 'Reiniciar';
  }

  Future<void> _startUpdate(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);

    try {
      await _install(context.read<DesktopUpdateService>());
    } catch (_) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo iniciar la actualización.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

Future<void> showDesktopReleaseNotesDialog(
  BuildContext context,
  DesktopReleaseNotes notes,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => DesktopReleaseNotesDialog(notes: notes),
  );
}

class DesktopReleaseNotesDialog extends StatefulWidget {
  final DesktopReleaseNotes notes;

  const DesktopReleaseNotesDialog({
    super.key,
    required this.notes,
  });

  @override
  State<DesktopReleaseNotesDialog> createState() =>
      _DesktopReleaseNotesDialogState();
}

class _DesktopReleaseNotesDialogState extends State<DesktopReleaseNotesDialog> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final availableHeight = MediaQuery.sizeOf(context).height;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        key: const ValueKey('desktop-release-notes-dialog'),
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: availableHeight * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.notes.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.notes.summary,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: colorScheme.outlineVariant),
              const SizedBox(height: 12),
              Flexible(
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var index = 0;
                            index < widget.notes.modules.length;
                            index++) ...[
                          if (index > 0) const SizedBox(height: 16),
                          _ReleaseNotesModuleSection(
                            module: widget.notes.modules[index],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReleaseNotesModuleSection extends StatelessWidget {
  final DesktopReleaseNotesModule module;

  const _ReleaseNotesModuleSection({
    required this.module,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      key: ValueKey('desktop-release-notes-module-${module.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          module.label,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        for (final item in module.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '•',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
