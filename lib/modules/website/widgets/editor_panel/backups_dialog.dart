part of '../website_editor_panel.dart';

/// Dialog for managing website backups
class _BackupsDialog extends StatefulWidget {
  final Future<void> Function()? onRestoreComplete;
  final WebsiteBackupService backupService;
  final bool ownsBackupService;
  final ValueListenable<int> hostProviderRevision;
  final WebsiteEditModeProvider? Function() liveProvider;

  const _BackupsDialog({
    required this.backupService,
    required this.ownsBackupService,
    required this.hostProviderRevision,
    required this.liveProvider,
    this.onRestoreComplete,
  });

  @override
  State<_BackupsDialog> createState() => _BackupsDialogState();
}

class _BackupReadStamp {
  const _BackupReadStamp({
    required this.provider,
    required this.backupService,
    required this.hostRevision,
    required this.entryLeaseGeneration,
    required this.entryLeaseIdentityRevision,
    required this.tenantId,
    required this.fingerprint,
  });

  final WebsiteEditModeProvider provider;
  final WebsiteBackupService backupService;
  final int hostRevision;
  final int entryLeaseGeneration;
  final int entryLeaseIdentityRevision;
  final String tenantId;
  final String fingerprint;
}

class _BackupRemoteScope {
  const _BackupRemoteScope({
    required this.authority,
    required this.provider,
    required this.backupService,
  });

  final WebsiteEditorRemoteWriteAuthority authority;
  final WebsiteEditModeProvider provider;
  final WebsiteBackupService backupService;
}

class _BackupsDialogState extends State<_BackupsDialog> {
  List<WebsiteBackup> _backups = [];
  bool _isLoading = true;
  bool _isCreating = false;
  bool _isRestoring = false;
  bool _isDeleting = false;
  String? _error;
  int _loadGeneration = 0;
  bool _reloadScheduled = false;
  _BackupReadStamp? _loadedStamp;
  WebsiteEditModeProvider? _listenedProvider;

  final _nameController = TextEditingController();

  WebsiteBackupService get _backupService => widget.backupService;

  @override
  void initState() {
    super.initState();
    widget.hostProviderRevision.addListener(_handleOwnerChanged);
    _bindProviderListener();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadBackups();
    });
  }

  @override
  void dispose() {
    widget.hostProviderRevision.removeListener(_handleOwnerChanged);
    _listenedProvider?.removeListener(_handleOwnerChanged);
    _nameController.dispose();
    if (widget.ownsBackupService) _backupService.dispose();
    super.dispose();
  }

  void _bindProviderListener() {
    final provider = widget.liveProvider();
    if (identical(_listenedProvider, provider)) return;
    _listenedProvider?.removeListener(_handleOwnerChanged);
    _listenedProvider = provider;
    provider?.addListener(_handleOwnerChanged);
  }

  void _handleOwnerChanged() {
    if (!mounted) return;
    _bindProviderListener();
    final loaded = _loadedStamp;
    if (loaded != null && _isReadStampCurrent(loaded)) return;
    _loadedStamp = null;
    _nameController.clear();
    _scheduleReload();
  }

  void _scheduleReload() {
    if (!mounted || _reloadScheduled) return;
    _reloadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reloadScheduled = false;
      if (mounted) _loadBackups();
    });
  }

  _BackupReadStamp? _captureReadStamp() {
    final provider = widget.liveProvider();
    final tenantId = provider?.sessionOwnerTenantId?.trim() ?? '';
    final fingerprint = provider?.sessionOwnerLeaseFingerprint;
    if (provider == null || tenantId.isEmpty || fingerprint == null) {
      return null;
    }
    return _BackupReadStamp(
      provider: provider,
      backupService: _backupService,
      hostRevision: widget.hostProviderRevision.value,
      entryLeaseGeneration: provider.editorEntryLeaseGeneration,
      entryLeaseIdentityRevision: provider.editorEntryLeaseIdentityRevision,
      tenantId: tenantId,
      fingerprint: fingerprint,
    );
  }

  bool _isReadStampCurrent(_BackupReadStamp stamp) {
    final provider = widget.liveProvider();
    return mounted &&
        identical(provider, stamp.provider) &&
        identical(_backupService, stamp.backupService) &&
        widget.hostProviderRevision.value == stamp.hostRevision &&
        provider?.editorEntryLeaseGeneration == stamp.entryLeaseGeneration &&
        provider?.editorEntryLeaseIdentityRevision ==
            stamp.entryLeaseIdentityRevision &&
        provider?.sessionOwnerTenantId == stamp.tenantId &&
        provider?.sessionOwnerLeaseFingerprint == stamp.fingerprint;
  }

  void _guardReadStamp(_BackupReadStamp stamp) {
    if (!_isReadStampCurrent(stamp)) {
      throw const WebsiteEditorWriteSupersededException(
        'La sesión del editor cambió mientras se cargaban las versiones.',
      );
    }
  }

  Future<void> _loadBackups() async {
    final stamp = _captureReadStamp();
    if (stamp == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _backups = const <WebsiteBackup>[];
        _loadedStamp = null;
        _error = 'La sesión del editor cambió. Vuelve a abrir las copias.';
      });
      return;
    }
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final backups = await _backupService.loadBackups(
        tenantId: stamp.tenantId,
        readGuard: () => _guardReadStamp(stamp),
      );
      if (mounted &&
          generation == _loadGeneration &&
          _isReadStampCurrent(stamp)) {
        setState(() {
          _backups = backups;
          _loadedStamp = stamp;
          _isLoading = false;
        });
      }
    } on WebsiteEditorWriteSupersededException {
      if (mounted && generation == _loadGeneration) _scheduleReload();
    } catch (e) {
      if (mounted &&
          generation == _loadGeneration &&
          _isReadStampCurrent(stamp)) {
        setState(() {
          _error = errorSentence(e);
          _loadedStamp = stamp;
          _isLoading = false;
        });
      }
    }
  }

  _BackupRemoteScope? _captureRemoteWrite({
    required String operation,
    required bool requireCleanDraft,
  }) {
    final loaded = _loadedStamp;
    final provider = widget.liveProvider();
    if (loaded == null ||
        provider == null ||
        !_isReadStampCurrent(loaded) ||
        (requireCleanDraft && provider.hasUnsavedChanges)) {
      return null;
    }
    final intent = provider.captureAsyncIntent(requiresSelection: false);
    if (intent == null) return null;

    final hostRevision = widget.hostProviderRevision.value;
    final pageId = provider.currentPageId;
    final pageSlug = provider.currentPageSlug;
    final documentSessionRevision = provider.documentSessionRevision;
    final documentEpoch = provider.pageDocumentEpoch;
    final entryLeaseGeneration = provider.editorEntryLeaseGeneration;
    final entryLeaseIdentityRevision =
        provider.editorEntryLeaseIdentityRevision;
    final tenantId = loaded.tenantId;
    final fingerprint = loaded.fingerprint;

    bool isCurrent() {
      final live = widget.liveProvider();
      return mounted &&
          identical(live, provider) &&
          widget.hostProviderRevision.value == hostRevision &&
          live?.currentPageId == pageId &&
          live?.currentPageSlug == pageSlug &&
          live?.documentSessionRevision == documentSessionRevision &&
          live?.pageDocumentEpoch == documentEpoch &&
          live?.editorEntryLeaseGeneration == entryLeaseGeneration &&
          live?.editorEntryLeaseIdentityRevision ==
              entryLeaseIdentityRevision &&
          live?.sessionOwnerTenantId == tenantId &&
          live?.sessionOwnerLeaseFingerprint == fingerprint &&
          (!requireCleanDraft || live?.hasUnsavedChanges == false);
    }

    return _BackupRemoteScope(
      authority: WebsiteEditorRemoteWriteAuthority(
        tenantId: tenantId,
        operation: operation,
        isCurrent: isCurrent,
        claimOwner: () =>
            provider.commitAsyncIntent(
              intent,
              () => WebsiteInlineMutationResult.unchanged,
            ) !=
            WebsiteInlineMutationResult.rejected,
      ),
      provider: provider,
      backupService: _backupService,
    );
  }

  void _showOwnerChangedMessage({bool dirty = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          dirty
              ? 'Guarda o descarta los cambios antes de volver a una versión.'
              : 'La sesión del editor cambió. Vuelve a intentar.',
        ),
      ),
    );
  }

  Future<void> _createBackup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe un nombre para esta versión')),
      );
      return;
    }

    final scope = _captureRemoteWrite(
      operation: 'crear la copia de seguridad',
      requireCleanDraft: true,
    );
    if (scope == null) {
      _showOwnerChangedMessage(
        dirty: widget.liveProvider()?.hasUnsavedChanges == true,
      );
      return;
    }

    setState(() => _isCreating = true);

    try {
      final writeGuard = scope.authority.claimForWrite();
      await scope.backupService.createBackup(
        name: name,
        tenantId: scope.authority.tenantId,
        writeGuard: writeGuard,
      );
      scope.authority.ensureCurrent();

      _nameController.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Versión guardada')),
        );
        await _loadBackups();
      }
    } on WebsiteEditorWriteSupersededException {
      _showOwnerChangedMessage();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isCreating = false);
      }
    }
  }

  Future<void> _restoreBackup(WebsiteBackup backup) async {
    final scope = _captureRemoteWrite(
      operation: 'volver a la versión',
      requireCleanDraft: true,
    );
    if (scope == null) {
      _showOwnerChangedMessage(
        dirty: widget.liveProvider()?.hasUnsavedChanges == true,
      );
      return;
    }

    final confirmed = await confirmInWebsiteEditor(
      context,
      title: '¿Volver a esta versión?',
      detail: '${_versionName(backup)} · ${_versionDate(backup.createdAt)}\n'
          'Lo de ahora queda guardado como otra versión.',
      action: 'Volver a esta',
      destructive: false,
    );
    if (!confirmed) return;

    try {
      scope.authority.ensureCurrent();
      setState(() => _isRestoring = true);
      final writeGuard = scope.authority.claimForWrite();
      final restored = await scope.backupService.restoreBackup(
        backup.id,
        tenantId: scope.authority.tenantId,
        writeGuard: writeGuard,
      );
      if (!restored) {
        throw Exception('No se pudo volver a esa versión');
      }
      scope.authority.ensureCurrent();

      if (mounted) {
        await widget.onRestoreComplete?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('El sitio volvió a «${backup.name}»')),
        );
        Navigator.pop(context);
      }
    } on WebsiteEditorWriteSupersededException {
      _showOwnerChangedMessage();
      if (mounted) setState(() => _isRestoring = false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
        setState(() => _isRestoring = false);
      }
    }
  }

  Future<void> _deleteBackup(WebsiteBackup backup) async {
    final scope = _captureRemoteWrite(
      operation: 'borrar la versión',
      requireCleanDraft: false,
    );
    if (scope == null) {
      _showOwnerChangedMessage();
      return;
    }

    final confirmed = await confirmInWebsiteEditor(
      context,
      title: '¿Borrar esta versión?',
      detail: '${_versionName(backup)} · ${_versionDate(backup.createdAt)}',
      action: 'Borrar',
    );
    if (!confirmed) return;

    setState(() => _isDeleting = true);
    try {
      scope.authority.ensureCurrent();
      final writeGuard = scope.authority.claimForWrite();
      final deleted = await scope.backupService.deleteBackup(
        backup.id,
        tenantId: scope.authority.tenantId,
        writeGuard: writeGuard,
      );
      if (!deleted) {
        throw Exception('No se pudo borrar la versión');
      }
      scope.authority.ensureCurrent();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Versión borrada')),
        );
        await _loadBackups();
      }
    } on WebsiteEditorWriteSupersededException {
      _showOwnerChangedMessage();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _isCreating || _isRestoring || _isDeleting;
    return WebsiteEditorDialog(
      key: const ValueKey('website-versions-dialog'),
      title: 'Versiones guardadas',
      height: 620,
      closable: !busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              WebsiteEditorDialog.margin,
              4,
              WebsiteEditorDialog.margin,
              10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    enabled: !busy,
                    style: _PanelLook.value(context),
                    decoration: _PanelLook.input(
                      context,
                      hint: 'Guardar la de ahora con un nombre',
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _createBackup(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy || _nameController.text.trim().isEmpty
                      ? null
                      : _createBackup,
                  child: Text(_isCreating ? 'Guardando' : 'Guardar'),
                ),
              ],
            ),
          ),
          Expanded(child: _buildVersionList(busy)),
        ],
      ),
    );
  }

  Widget _buildVersionList(bool busy) {
    final colors = Theme.of(context).colorScheme;
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No se pudieron leer las versiones',
              style: _PanelLook.value(context),
            ),
            TextButton(
              onPressed: _loadBackups,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (_backups.isEmpty) {
      return Center(
        child: Text('Sin versiones', style: _PanelLook.label(context)),
      );
    }
    // By day, newest first: «Hoy», «Ayer», then the date.
    final rows = <Widget>[];
    String? day;
    for (final backup in _backups) {
      final label = _versionDay(backup.createdAt);
      if (label != day) {
        day = label;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
            child: Text(label, style: _PanelLook.label(context)),
          ),
        );
      }
      rows.add(
        _VersionRow(
          backup: backup,
          busy: busy,
          onRestore: () => _restoreBackup(backup),
          onDelete: () => _deleteBackup(backup),
        ),
      );
    }
    return ColoredBox(
      color: colors.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        children: rows,
      ),
    );
  }
}

String _versionDay(DateTime createdAt) {
  final local = createdAt.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final difference = today.difference(day).inDays;
  if (difference == 0) return 'Hoy';
  if (difference == 1) return 'Ayer';
  const months = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

String _versionDate(DateTime createdAt) =>
    '${_versionDay(createdAt).toLowerCase()}, '
    '${DateFormat('HH:mm').format(createdAt.toLocal())}';

/// What a version is called: the page a «Guardar» was done on («Al guardar ·
/// /inicio» is «Inicio»), or the name it was given.
String _versionName(WebsiteBackup backup) {
  const automatic = 'Al guardar · /';
  if (!backup.name.startsWith(automatic)) return backup.name;
  final page = backup.name
      .substring(automatic.length)
      .replaceAll('-', ' ')
      .replaceAll('/', ' / ');
  return page.isEmpty
      ? 'Inicio'
      : '${page[0].toUpperCase()}${page.substring(1)}';
}

/// A version: when it was saved, what it is called and, under the pointer,
/// going back to it or taking it out.
class _VersionRow extends StatelessWidget {
  const _VersionRow({
    required this.backup,
    required this.busy,
    required this.onRestore,
    required this.onDelete,
  });

  final WebsiteBackup backup;
  final bool busy;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final detail =
        (backup.description?.trim() ?? '').replaceFirst(RegExp(r'\.$'), '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              DateFormat('HH:mm').format(backup.createdAt.toLocal()),
              style: _PanelLook.value(context).copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (!backup.isAutoBackup) ...[
                        Icon(
                          Icons.bookmark_rounded,
                          size: 13,
                          color: websiteEditorAccent(context),
                          semanticLabel: 'Con nombre',
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          _versionName(backup),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _PanelLook.value(context).copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _PanelLook.label(context).copyWith(fontSize: 11.5),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.onSurface),
            onPressed: busy ? null : onRestore,
            child: const Text('Volver a esta'),
          ),
          IconButton(
            tooltip: 'Borrar',
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            color: colors.onSurfaceVariant,
            onPressed: busy ? null : onDelete,
          ),
        ],
      ),
    );
  }
}
