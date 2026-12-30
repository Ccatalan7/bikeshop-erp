import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/database_service.dart';
import '../../../shared/services/ocr_file_handoff_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/responsive_breakpoints.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_searchable_select.dart';
import '../../../shared/widgets/vb_short_select.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../bank_reconciliation/models/bank_reconciliation_models.dart';
import '../bank_reconciliation/services/bank_reconciliation_draft_codec.dart';
import '../bank_reconciliation/services/bank_reconciliation_service.dart';
import '../bank_reconciliation/services/bank_statement_rule_text.dart';
import '../bank_reconciliation/services/mailed_bank_statements.dart';
import '../bank_reconciliation/widgets/bank_question_panel.dart';

part 'bank_reconciliation_review.dart';

typedef BankStatementPrepareAction = Future<BankReconciliationPreparedDraft>
    Function({
  required List<BankStatementFileInput> files,
  required String erpAccountId,
});

/// Reads the movements nothing explains with the model (see
/// [BankReconciliationService.analyzeWithAi]).
typedef BankAiAnalyzeAction = Future<Map<String, BankAiAnalysis>> Function({
  required BankReconciliationPreparedDraft draft,
  required BankReconciliationWorkspaceOptions? options,
  Map<String, String> answers,
  Set<String>? rowIds,
  BankAiBatchCallback? onBatch,
});

class BankReconciliationActions {
  const BankReconciliationActions({
    required this.loadBankAccounts,
    required this.loadWorkspaceOptions,
    required this.prepare,
    required this.createImport,
    required this.apply,
    this.analyzeWithAi,
    this.openSession,
    this.saveSessionDraft,
    this.listSessions,
    this.resumeSession,
    this.saveRule,
    this.mailedStatements,
    this.fetchMailedStatement,
  });

  /// The statements the bank mailed that nobody has imported; absent, they
  /// are only picked from a file.
  final Future<List<MailedBankStatement>> Function()? mailedStatements;
  final Future<BankStatementFileInput> Function(MailedBankStatement)?
      fetchMailedStatement;

  /// Absent where no model is available: the review works without it.
  final BankAiAnalyzeAction? analyzeWithAi;

  /// The conciliation registry: absent, a review lives only on screen.
  final Future<BankReconciliationSession> Function({
    required String erpAccountId,
    required List<String> importIds,
  })? openSession;
  final Future<int> Function({
    required String sessionId,
    required int revision,
    required Map<String, dynamic> draft,
  })? saveSessionDraft;
  final Future<List<BankReconciliationSessionSummary>> Function({
    required String erpAccountId,
  })? listSessions;
  final Future<BankReconciliationResumedSession> Function({
    required String sessionId,
    required String erpAccountId,
  })? resumeSession;

  /// Teaches the company rule for a statement line's words.
  final Future<BankReconciliationRule> Function({
    required String pattern,
    required BankMovementDirection direction,
    required BankReconciliationActionKind action,
    required String accountId,
    required String description,
  })? saveRule;

  bool get keepsDrafts =>
      openSession != null && saveSessionDraft != null && listSessions != null;

  final Future<List<BankReconciliationAccountOption>> Function()
      loadBankAccounts;
  final Future<BankReconciliationWorkspaceOptions> Function({
    required String erpAccountId,
  }) loadWorkspaceOptions;
  final BankStatementPrepareAction prepare;
  final Future<BankStatementImportReceipt> Function({
    required BankReconciliationPreparedDraft draft,
    required String erpAccountId,
    String? operationKey,
  }) createImport;
  final Future<BankReconciliationApplyReceipt> Function({
    required BankReconciliationPreparedDraft draft,
    required BankStatementImportReceipt importReceipt,
    String? operationKey,
  }) apply;
}

enum _MovementFilter {
  solos,
  all,
  open,
  ai,
  proposed,
  suggested,
  processor,
  unmatched
}

/// Where the conciliation's draft stands: nothing to save (no registry),
/// a change waiting, being saved, saved, or not saved.
enum _DraftSave { none, pending, saving, saved, failed, conflict }

bool _isProcessorEstimate(BankReconciliationMatchKind kind) =>
    kind == BankReconciliationMatchKind.processorEstimate ||
    kind == BankReconciliationMatchKind.transbankEstimate;

class BankReconciliationPage extends StatefulWidget {
  const BankReconciliationPage({
    super.key,
    this.actions,
    this.initialDraft,
    this.reviewClient,
    this.rowId,
    this.sessionId,
    this.importId,
    this.messageId,
    this.view,
  });

  final BankReviewClient? reviewClient;
  final String? rowId;
  final String? sessionId;
  final String? importId;
  final String? messageId;
  final String? view;

  final BankReconciliationActions? actions;
  final BankReconciliationPreparedDraft? initialDraft;

  @override
  State<BankReconciliationPage> createState() => _BankReconciliationPageState();
}

class _BankReconciliationPageState extends State<BankReconciliationPage>
    with WidgetsBindingObserver {
  BankReviewClient? _reviewClient;
  BankReviewClient? get _client =>
      widget.reviewClient ??
      (widget.actions == null
          ? _reviewClient ??=
              BankReviewClient(database: context.read<DatabaseService>())
          : null);

  bool get _linked =>
      widget.rowId != null ||
      widget.sessionId != null ||
      widget.importId != null ||
      widget.messageId != null;

  Map<String, BankRowStatus> _statuses = const {};
  Timer? _poll;
  bool _polling = false;
  bool _onScreen = true;
  Object _questionToken = Object();
  bool _undoing = false;
  bool _answering = false;
  final _editorKey = GlobalKey();
  final _staleQuestions = <String, Map<String, dynamic>?>{};
  bool _targetedMail = false;

  /// The movement a link opened. Going back from it leaves the page.
  String? _linkedSourceRowId;
  String? _changedNote;
  Completer<void>? _savingDone;
  bool _reviewUnavailable = false;

  BankReconciliationActions? _resolvedActions;
  List<BankReconciliationAccountOption> _accounts = const [];
  String? _selectedAccountId;
  BankReconciliationPreparedDraft? _draft;
  BankReconciliationWorkspaceOptions? _workspaceOptions;
  String? _workspaceOptionsAccountId;
  String? _selectedSourceRowId;
  BankReconciliationApplyReceipt? _applyReceipt;
  _MovementFilter _filter = _MovementFilter.all;
  bool _loadingAccounts = true;
  bool _loadingWorkspaceOptions = false;
  bool _busy = false;
  String? _error;

  /// The AI analysis in flight: the whole review, or one answered movement.
  bool _analyzing = false;
  String? _analyzingRowId;
  int _aiAnalyzed = 0;
  int _aiRequested = 0;
  final Map<String, String> _aiAnswers = {};

  // One import per statement file, keyed by its sha: a retry after a partial
  // failure replays the same operations instead of duplicating them.
  final Map<String, BankStatementImportReceipt> _importReceipts = {};
  final Map<String, BankReconciliationApplyReceipt> _applyReceipts = {};
  final Map<String, String> _createOperationKeys = {};
  final Map<String, String> _applyOperationKeys = {};

  // The conciliation this review is saved in, and its draft: the movements
  // the operator touched are saved a moment after each change.
  BankReconciliationSession? _session;
  final Set<String> _touched = {};
  // Only unsaved edits can override another screen's newer session draft.
  final Set<String> _edited = {};
  _DraftSave _draftSave = _DraftSave.none;
  Timer? _saveTimer;
  bool _saving = false;
  bool _saveAgain = false;
  String? _registryNote;

  /// What the last taught rule did, shown until the next change.
  String? _ruleNote;
  bool _teaching = false;
  List<BankReconciliationSessionSummary> _sessions = const [];
  bool _loadingSessions = false;

  List<MailedBankStatement> _mailed = const [];

  /// The files just read that had nothing to review.
  List<String> _withoutMovements = const [];

  /// Files waiting for the key of one of them.
  List<BankStatementFileInput> _awaitingKey = const [];
  String? _protectedFile;

  static const _saveDelay = Duration(milliseconds: 1200);
  static const _codec = BankReconciliationDraftCodec();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    // A refresh cancels the debounce before it awaits the new session.
    // Closing during that read must still flush the outstanding edits.
    final pending = _saveTimer?.isActive ?? false;
    _saveTimer?.cancel();
    if (_session != null &&
        _draftSave != _DraftSave.conflict &&
        (pending ||
            _draftSave == _DraftSave.pending ||
            (!_saving && _edited.isNotEmpty))) {
      unawaited(_saveDraftNow(quiet: true));
    }
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    // Provider-backed action bundles can gain a new callback while this page
    // remains mounted during macOS debug iteration. Recreate the bundle after
    // hot reload so an old in-memory instance never exposes a newly added
    // callback as null. Injected test actions remain owned by the caller.
    if (widget.actions == null) _resolvedActions = null;
  }

  BankReconciliationActions get _actions {
    final injected = widget.actions;
    if (injected != null) return injected;
    return _resolvedActions ??= _providerActions();
  }

  BankReconciliationActions _providerActions() {
    final service = BankReconciliationService(
      database: context.read<DatabaseService>(),
    );
    final mailed = MailedBankStatements();
    return BankReconciliationActions(
      mailedStatements: mailed.pending,
      fetchMailedStatement: mailed.fetch,
      loadBankAccounts: service.loadBankAccounts,
      loadWorkspaceOptions: service.loadWorkspaceOptions,
      prepare: ({
        required files,
        required erpAccountId,
      }) =>
          service.prepareMany(
        files: files,
        erpAccountId: erpAccountId,
      ),
      createImport: service.createImport,
      apply: service.apply,
      analyzeWithAi: service.analyzeWithAi,
      openSession: service.openSession,
      saveSessionDraft: service.saveSessionDraft,
      listSessions: service.listSessions,
      resumeSession: service.resumeSession,
      saveRule: service.saveRule,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draft = widget.initialDraft;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadAccounts());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _onScreen = state == AppLifecycleState.resumed;
    if (_onScreen) unawaited(_checkForChanges());
  }

  Future<void> _loadAccounts() async {
    try {
      final accounts = await _actions.loadBankAccounts();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _selectedAccountId =
            accounts.length == 1 ? accounts.single.accountId : null;
        _loadingAccounts = false;
      });
      if (_linked && widget.messageId == null && _client != null) {
        await _openDestination();
        return;
      }
      if (_selectedAccountId != null && _draft != null) {
        await _loadWorkspaceOptions(_selectedAccountId!);
      } else if (_selectedAccountId != null) {
        await _loadSessions();
      }
      if (!mounted) return;
      if (_draft == null) unawaited(_loadMailed());
      if (widget.messageId == null) _takeMailedStatement();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingAccounts = false;
        _error = 'No pudimos cargar las cuentas bancarias de Contabilidad.';
      });
    }
  }

  Future<void> _openDestination() async {
    setState(() => _loadingAccounts = true);
    try {
      final destination = await _client!.resolve(
        rowId: widget.rowId,
        sessionId: widget.sessionId,
        importId: widget.importId,
      );
      if (!mounted) return;
      if (destination == null ||
          !_accounts.any((a) => a.accountId == destination.accountId)) {
        setState(() => _error = 'Conciliación no disponible.');
        return;
      }
      setState(() => _selectedAccountId = destination.accountId);
      await _resumeSession(destination.sessionId, linked: true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo abrir esta conciliación.');
      }
    } finally {
      if (mounted) {
        setState(() => _loadingAccounts = false);
        // A link that no longer opens still leaves the saved ones at hand.
        if (_session == null) {
          unawaited(_loadSessions());
          unawaited(_loadMailed());
        }
      }
    }
  }

  /// What a saved decision is judged against. Restoring one before these
  /// arrive would accept a split this ERP no longer books.
  Future<void> _ensureWorkspaceOptions(String accountId) async {
    if (_workspaceOptions != null && _workspaceOptionsAccountId == accountId) {
      return;
    }
    await _loadWorkspaceOptions(accountId);
  }

  Future<void> _loadWorkspaceOptions(String accountId) async {
    if (mounted) setState(() => _loadingWorkspaceOptions = true);
    try {
      final options = await _actions.loadWorkspaceOptions(
        erpAccountId: accountId,
      );
      if (!mounted) return;
      setState(() {
        _workspaceOptions = options;
        _workspaceOptionsAccountId = accountId;
      });
    } catch (error, stackTrace) {
      debugPrint(
        '[BankReconciliation] workspace options failed: $error',
      );
      debugPrintStack(
        label: '[BankReconciliation] workspace options stack',
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _workspaceOptions = null;
        _workspaceOptionsAccountId = null;
        _error = 'No pudimos cargar las cuentas y medios necesarios para '
            'resolver movimientos.';
      });
    } finally {
      if (mounted) setState(() => _loadingWorkspaceOptions = false);
    }
  }

  Future<void> _pickStatement() async {
    final accountId = _selectedAccountId;
    if (accountId == null || _busy) return;
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    final files = <BankStatementFileInput>[
      for (final file in result?.files ?? const <PlatformFile>[])
        if (file.bytes != null)
          BankStatementFileInput(
            bytes: file.bytes!,
            filename: file.name,
            sourcePath: file.path,
          ),
    ];
    if (files.isEmpty) return;
    await _prepareStatement(files, accountId);
  }

  /// La cartola que llegó por correo (Correo que trabaja): «Importar
  /// cartola» la deja aquí y se lee apenas hay una cuenta elegida, sin
  /// descargarla ni buscarla de nuevo.
  void _takeMailedStatement() {
    final accountId = _selectedAccountId;
    if (accountId == null || _busy || _draft != null) return;
    final OcrFileHandoffService handoff;
    try {
      handoff = context.read<OcrFileHandoffService>();
    } catch (_) {
      return;
    }
    final payload = handoff.take(OcrFileHandoffTarget.bankStatement);
    if (payload == null) return;
    unawaited(_prepareStatement(
      [
        BankStatementFileInput(
          bytes: payload.bytes,
          filename: payload.fileName,
          mailMessageId: payload.sourceFileId,
        ),
      ],
      accountId,
    ));
  }

  /// Not having the mailbox is no reason to stop: the file can be picked.
  Future<void> _loadMailed() async {
    final load = _actions.mailedStatements;
    if (load == null) return;
    try {
      final mailed = await load();
      if (!mounted) return;
      setState(() => _mailed = mailed);
      await _takeTargetedMail();
    } catch (error) {
      debugPrint('[BankReconciliation] mailed statements failed: $error');
    }
  }

  Future<void> _takeTargetedMail() async {
    if (widget.messageId == null ||
        _targetedMail ||
        _busy ||
        _draft != null ||
        _selectedAccountId == null) {
      return;
    }
    final incoming =
        _mailed.where((mail) => mail.messageId == widget.messageId).firstOrNull;
    if (incoming == null) {
      setState(() => _error = 'La cartola ya no está pendiente en el correo.');
      return;
    }
    _targetedMail = true;
    await _bringMailed(only: incoming);
  }

  /// Every statement the bank mailed, read together.
  Future<void> _bringMailed({MailedBankStatement? only}) async {
    final fetch = _actions.fetchMailedStatement;
    final accountId = _selectedAccountId;
    if (fetch == null || accountId == null || _busy || _mailed.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final files = <BankStatementFileInput>[];
    try {
      for (final statement in only == null ? _mailed : [only]) {
        files.add(await fetch(statement));
      }
    } catch (error) {
      debugPrint('[BankReconciliation] mailed statement failed: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'El correo no entregó la cartola. Prueba de nuevo.';
      });
      return;
    }
    if (!mounted) return;
    await _prepareStatement(files, accountId);
  }

  Future<void> _openWithKey(String key) async {
    final accountId = _selectedAccountId;
    final protected = _protectedFile;
    if (accountId == null || protected == null || _busy) return;
    await _prepareStatement(
      <BankStatementFileInput>[
        for (final file in _awaitingKey)
          file.filename == protected ? file.withKey(key) : file,
      ],
      accountId,
    );
  }

  Future<void> _prepareStatement(
    List<BankStatementFileInput> files,
    String accountId,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
      _applyReceipt = null;
      _awaitingKey = const [];
      _protectedFile = null;
      _withoutMovements = const [];
    });
    try {
      final draft = await _actions.prepare(
        files: files,
        erpAccountId: accountId,
      );
      if (!mounted) return;
      if (draft.rows.isEmpty) {
        await _keepWithoutMovements(draft, accountId);
        return;
      }
      setState(() {
        _draft = draft;
        _clearPersistence();
      });
      await _register(draft, accountId);
    } on BankStatementKeyRequired catch (error) {
      if (!mounted) return;
      setState(() {
        _awaitingKey = files;
        _protectedFile = error.filename;
      });
    } on BankReconciliationServiceException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error, stackTrace) {
      debugPrint('[BankReconciliation] statement preparation failed: $error');
      debugPrintStack(
        label: '[BankReconciliation] preparation stack',
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() =>
          _error = 'No pudimos leer esta cartola. Prueba con otro archivo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A statement of a period in which nothing moved: it counts as read and
  /// there is nothing to review.
  Future<void> _keepWithoutMovements(
    BankReconciliationPreparedDraft draft,
    String accountId,
  ) async {
    for (final source in draft.sources) {
      await _actions.createImport(
        draft: draft.forSource(source),
        erpAccountId: accountId,
        operationKey: UniqueKey().toString(),
      );
    }
    if (!mounted) return;
    setState(() => _withoutMovements = <String>[
          for (final source in draft.sources) source.filename,
        ]);
    await _loadMailed();
  }

  void _clearPersistence() {
    _poll?.cancel();
    _statuses = const {};
    _reviewUnavailable = false;
    _changedNote = null;
    _questionToken = Object();
    _staleQuestions.clear();
    _importReceipts.clear();
    _applyReceipts.clear();
    _createOperationKeys.clear();
    _applyOperationKeys.clear();
    _saveTimer?.cancel();
    _session = null;
    _touched.clear();
    _edited.clear();
    _aiAnswers.clear();
    _draftSave = _DraftSave.none;
    _registryNote = null;
    _ruleNote = null;
  }

  /// Saves the statements as soon as they are read and opens the
  /// conciliation they belong to: a new one, or the one they already
  /// joined, whose draft comes back.
  Future<void> _register(
    BankReconciliationPreparedDraft draft,
    String accountId,
  ) async {
    final open = _actions.openSession;
    if (!_actions.keepsDrafts || open == null) return;
    try {
      for (final source in draft.sources) {
        final sha = source.fileSha256;
        if (_importReceipts.containsKey(sha)) continue;
        _importReceipts[sha] = await _actions.createImport(
          draft: draft.forSource(source),
          erpAccountId: accountId,
          operationKey: _createOperationKeys.putIfAbsent(
            sha,
            () => UniqueKey().toString(),
          ),
        );
      }
      final session = await open(
        erpAccountId: accountId,
        importIds: <String>[
          for (final receipt in _importReceipts.values) receipt.importId,
        ],
      );
      await _ensureWorkspaceOptions(accountId);
      if (!mounted) return;
      final statuses = await _fetchStatuses(_importReceipts);
      if (!mounted) return;
      _adoptSession(session, statuses: statuses);
    } catch (error) {
      debugPrint('[BankReconciliation] registry failed: $error');
      if (!mounted) return;
      setState(() {
        _draftSave = _DraftSave.failed;
        _registryNote = 'No pudimos guardar esta conciliación como borrador. '
            'Puedes revisarla y aplicar igual, pero lo que decidas sin '
            'aplicar se pierde al salir.';
      });
    }
  }

  /// An absent row has no server decision. A failed query says nothing about
  /// the row, so we keep the proposals available but never choose one.
  Future<Map<String, BankRowStatus>?> _fetchStatuses(
      Map<String, BankStatementImportReceipt> receipts) async {
    final client = _client;
    if (client == null) return const {};
    try {
      return await client.status([for (final r in receipts.values) r.importId]);
    } catch (_) {
      return null;
    }
  }

  String? _rowId(
      BankReconciliationPreparedDraft draft, BankReconciliationRowDraft row) {
    final receipt = _importReceipts[row.sourceFileSha256 ?? draft.fileSha256];
    return receipt?.rowIdsBySourceRowId[row.movement.sourceRowId] ??
        receipt?.rowIdsBySourceRowId[row.movement.persistedRowId];
  }

  /// The service already used the shared Dart engine on unseen rows. Override
  /// those defaults only with facts the server actually saved, then restore
  /// the person's draft. Never demote a human choice to a suggestion.
  void _adoptSession(
    BankReconciliationSession session, {
    required Map<String, BankRowStatus>? statuses,
    Map<String, dynamic>? saved,
  }) {
    final draft = _draft;
    if (draft == null) return;
    final bySource = <String, BankRowStatus>{};
    final replacements = <BankReconciliationRowDraft>[];
    for (final row in draft.rows) {
      final status = statuses?[_rowId(draft, row)];
      if (status != null) bySource[row.movement.sourceRowId] = status;
      final closed = status != null &&
          (status.automatic || status.canUndo || status.settledElsewhere);
      if (closed && !row.isSettled) {
        replacements.add(BankReconciliationRowDraft(
          movement: row.movement,
          sourceFileSha256: row.sourceFileSha256,
          proposals: const [],
          selectDefault: false,
          settled: BankSettledMovement(
            sameStatement: status.automatic || status.canUndo,
            summary: status.evidence ?? 'Conciliado',
            disposition: BankReconciliationDisposition.reconciled,
          ),
        ));
      } else if (!row.isSettled &&
          (statuses == null ||
              status?.question != null ||
              status?.heldByPerson == true ||
              status?.undone == true)) {
        replacements.add(row.copyWith(
            clearSelection: true,
            disposition: BankReconciliationDisposition.pending,
            resolution: const BankReconciliationResolutionDraft(
              action: BankReconciliationActionKind.pending,
            )));
      }
    }
    final restore = _codec.restore(
      replacements.isEmpty ? draft : draft.replaceRows(replacements),
      saved ?? session.draft,
      options: _workspaceOptions,
    );
    _poll?.cancel();
    if (_client != null && _actions.resumeSession != null) {
      _poll = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_checkForChanges());
      });
    }
    setState(() {
      _session = session;
      _draft = restore.draft;
      _statuses = bySource;
      _reviewUnavailable = statuses == null;
      _touched
        ..clear()
        ..addAll(restore.restoredRowIds);
      _aiAnswers
        ..clear()
        ..addAll(<String, String>{
          for (final row in restore.draft.rows)
            if (row.aiAnalysis?.answer case final answer?)
              row.movement.sourceRowId: answer,
        });
      _draftSave = _DraftSave.saved;
      _registryNote = restore.droppedCount == 0
          ? null
          : restore.droppedCount == 1
              ? '1 decisión guardada ya no aplica (la operación se usó en '
                  'otro movimiento o el sueldo ya se pagó); vuelve a '
                  'decidirla.'
              : '${restore.droppedCount} decisiones guardadas ya no aplican '
                  '(sus operaciones se usaron en otros movimientos o los '
                  'sueldos ya se pagaron); vuelve a decidirlas.';
    });
  }

  Future<void> _loadSessions() async {
    final list = _actions.listSessions;
    final accountId = _selectedAccountId;
    if (list == null || accountId == null) return;
    setState(() => _loadingSessions = true);
    try {
      final sessions = await list(erpAccountId: accountId);
      if (!mounted || _selectedAccountId != accountId) return;
      setState(() => _sessions = sessions);
    } catch (error) {
      debugPrint('[BankReconciliation] sessions failed: $error');
      if (!mounted) return;
      setState(() => _sessions = const []);
    } finally {
      if (mounted) setState(() => _loadingSessions = false);
    }
  }

  /// Opens a saved conciliation from what its imports kept, reviewed against
  /// today's ERP.
  Future<void> _resumeSession(String sessionId, {bool linked = false}) async {
    final resume = _actions.resumeSession;
    final accountId = _selectedAccountId;
    if (resume == null || accountId == null || _busy) return;
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      await _saveDraftNow();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final resumed = await resume(
        sessionId: sessionId,
        erpAccountId: accountId,
      );
      if (!mounted) return;
      final statuses = await _fetchStatuses(resumed.importReceipts);
      if (!mounted) return;
      setState(() {
        _clearPersistence();
        _applyReceipt = null;
        _selectedSourceRowId = null;
        _filter = _MovementFilter.all;
        _draft = resumed.draft;
        _importReceipts.addAll(resumed.importReceipts);
      });
      await _ensureWorkspaceOptions(accountId);
      if (!mounted) return;
      _adoptSession(resumed.session, statuses: statuses);
      if (linked) {
        final target = widget.rowId;
        final draft = _draft!;
        final match = target == null
            ? null
            : draft.rows
                .where((row) =>
                    _rowId(draft, row) == target ||
                    draft.sources.any((s) {
                      final repeated = s.repeated[row.movement.sourceRowId];
                      if (repeated == null) return false;
                      final ids =
                          _importReceipts[s.fileSha256]?.rowIdsBySourceRowId;
                      return ids?[repeated.sourceRowId] == target ||
                          ids?[repeated.persistedRowId] == target;
                    }))
                .firstOrNull;
        setState(() {
          _filter = widget.view == 'solos' && target == null
              ? _MovementFilter.solos
              : _MovementFilter.all;
          _selectedSourceRowId = match?.movement.sourceRowId;
          _linkedSourceRowId = _selectedSourceRowId;
          if (target != null && match == null) {
            _error = 'Movimiento no disponible.';
          }
        });
      }
    } on BankReconciliationServiceException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      debugPrint('[BankReconciliation] resume failed: $error');
      if (!mounted) return;
      setState(() => _error = 'No pudimos abrir esta conciliación. Intenta '
          'de nuevo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkForChanges() async {
    final client = _client;
    final session = _session;
    if (!mounted ||
        !_onScreen ||
        _busy ||
        _polling ||
        _undoing ||
        _teaching ||
        _analyzing ||
        _applyReceipt != null ||
        client == null ||
        session == null ||
        ModalRoute.of(context)?.isCurrent == false ||
        _answering) {
      return;
    }
    _polling = true;
    try {
      final changed = await client.changed({
        for (final receipt in _importReceipts.values)
          receipt.importId: receipt.revision,
      });
      if (mounted &&
          changed &&
          identical(_session, session) &&
          !_busy &&
          !_answering &&
          !_undoing) {
        await _reload();
      }
    } catch (_) {
      // A temporary outage leaves the review and its pending edits untouched.
    } finally {
      _polling = false;
    }
  }

  /// Preserve the local draft by file and printed row, including incomplete
  /// text fields. Never reapply it to a movement just answered or undone.
  Future<void> _reload({String? answeredId, bool afterUndo = false}) async {
    final resume = _actions.resumeSession;
    final sessionId = _session?.sessionId;
    final account = _selectedAccountId;
    if (!mounted ||
        _busy ||
        sessionId == null ||
        account == null ||
        resume == null) {
      return;
    }
    final old = _draft!;
    final selected = old.rowsBySourceId[_selectedSourceRowId];
    final selection = selected == null
        ? null
        : BankReconciliationDraftCodec.rowKey(old, selected);
    final pending = _saveTimer?.isActive ?? false;
    _saveTimer?.cancel();
    setState(() {
      _busy = true;
      _error = null;
      _changedNote = null;
    });
    var saveAgain = pending || _draftSave == _DraftSave.failed;
    try {
      while (_savingDone != null) {
        await _savingDone!.future;
      }
      if (!mounted) return;
      saveAgain = saveAgain || _draftSave == _DraftSave.failed;
      final resumed = await resume(sessionId: sessionId, erpAccountId: account);
      if (!mounted) return;
      final statuses = await _fetchStatuses(resumed.importReceipts);
      if (!mounted) return;
      if (statuses == null) {
        setState(() => _error = 'No se pudo actualizar la conciliación.');
        return;
      }
      final autoBefore = {
        for (final s in _statuses.values)
          if (s.automatic) s.rowId
      };
      final newCount = statuses.values
          .where((s) => s.automatic && !autoBefore.contains(s.rowId))
          .length;
      final saved = resumed.session.draft;
      final newerDraft = resumed.session.revision != _session?.revision;
      final localIds = Set<String>.of(newerDraft ? _edited : _touched)
        ..remove(answeredId);
      final local = _codec.encode(old, localIds);
      final remoteRows = saved['rows'];
      final localRows = local['rows'] as Map<String, dynamic>;
      final removed = old.rowsBySourceId[answeredId];
      final merged = <String, dynamic>{
        if (remoteRows is Map) ...Map<String, dynamic>.from(remoteRows),
        ...localRows,
      };
      if (removed != null) {
        merged.remove(BankReconciliationDraftCodec.rowKey(old, removed));
      }
      final previousRows = _session?.draft['rows'];
      final ownUndo = afterUndo &&
          removed != null &&
          previousRows is Map &&
          previousRows
              .containsKey(BankReconciliationDraftCodec.rowKey(old, removed)) &&
          resumed.session.revision == _session!.revision + 1;
      final conflict = _draftSave == _DraftSave.conflict ||
          (saveAgain && newerDraft && !ownUndo);
      final next = resumed.draft;
      final nextSelection = next.rows
          .where(
              (r) => BankReconciliationDraftCodec.rowKey(next, r) == selection)
          .firstOrNull;
      _draft = next;
      _importReceipts
        ..clear()
        ..addAll(resumed.importReceipts);
      _applyReceipts.clear();
      _applyOperationKeys.clear();
      _applyReceipt = null;
      _adoptSession(resumed.session, statuses: statuses, saved: {
        'version': BankReconciliationDraftCodec.version,
        'rows': merged
      });
      _edited
        ..remove(answeredId)
        ..retainAll(_touched);
      setState(() {
        _selectedSourceRowId = nextSelection?.movement.sourceRowId;
        _questionToken = Object();
        _staleQuestions.clear();
        if (conflict) _draftSave = _DraftSave.conflict;
        if (newCount > 0) {
          _changedNote = newCount == 1
              ? 'El banco concilió 1 movimiento'
              : 'El banco concilió $newCount movimientos';
        }
        if (afterUndo) {
          _filter = _MovementFilter.open;
          _selectedSourceRowId = null;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo actualizar la conciliación.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (saveAgain) _scheduleSave();
      }
    }
  }

  Future<void> _undo(BankReconciliationRowDraft row) async {
    final id = row.movement.sourceRowId;
    final status = _statuses[id];
    final client = _client;
    if (_busy ||
        _undoing ||
        status == null ||
        !status.canUndo ||
        client == null ||
        _answering) {
      return;
    }
    setState(() => _undoing = true);
    try {
      final action = _draft?.context?.reconciledRows
          .where((item) =>
              item.fileSha256 == (row.sourceFileSha256 ?? _draft?.fileSha256) &&
              item.sourceRowId == row.movement.persistedRowId)
          .firstOrNull
          ?.action;
      final done = await confirmBankUndo(context,
          client: client,
          status: status,
          actionKind: status.actionKind ?? action,
          amount: row.movement.amountClp ?? 0);
      if (done && mounted) await _reload(answeredId: id, afterUndo: true);
    } finally {
      if (mounted) setState(() => _undoing = false);
    }
  }

  Widget? _question(BankReconciliationRowDraft row) {
    final id = row.movement.sourceRowId;
    final status = _statuses[id];
    final question = _staleQuestions[id] ?? status?.question;
    final client = _client;
    if (question == null || status == null || client == null) return null;
    final key = ValueKey('bank-reconciliation-question-$id');
    if (_staleQuestions.containsKey(id) && _staleQuestions[id] == null) {
      return Text('Se está mirando de nuevo', key: key);
    }
    final sessionId = _session?.sessionId;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_staleQuestions[id] != null)
        Semantics(liveRegion: true, child: const Text('La pregunta cambió')),
      AbsorbPointer(
        absorbing: _busy || _undoing || _applyReceipt != null,
        child: BankQuestionPanel(
          key: key,
          data: {
            ...question,
            'row_id': status.rowId,
            'import_id': status.importId,
            'amount': row.movement.amountClp,
            'direction': row.movement.direction.name,
          },
          client: client,
          pinned: true,
          refreshToken: _questionToken,
          onBusyChanged: (value) {
            if (mounted) setState(() => _answering = value);
          },
          onStale: (fresh) {
            if (mounted) setState(() => _staleQuestions[id] = fresh);
          },
          onAnswered: (_) async {
            if (mounted && _session?.sessionId == sessionId) {
              await _reload(answeredId: id);
            }
          },
          onUndone: () async {
            if (mounted && _session?.sessionId == sessionId) {
              await _reload(answeredId: id, afterUndo: true);
            }
          },
        ),
      )
    ]);
  }

  Future<void> _showRules() async {
    final client = _client;
    if (client == null) return;
    await showDialog<void>(
        context: context,
        builder: (_) => _SavedRules(
            client: client,
            onRemoved: () {
              if (mounted && _session != null) unawaited(_reload());
            }));
  }

  void _scheduleSave() {
    if (_session == null || _draftSave == _DraftSave.conflict) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, () => unawaited(_saveDraftNow()));
    if (_draftSave != _DraftSave.pending) {
      setState(() => _draftSave = _DraftSave.pending);
    }
  }

  /// [quiet] when the page is going away: nothing is redrawn.
  Future<void> _saveDraftNow({bool quiet = false}) async {
    final session = _session;
    final draft = _draft;
    final save = _actions.saveSessionDraft;
    if (session == null || draft == null || save == null) return;
    if (_saving) {
      _saveAgain = true;
      return;
    }
    _saving = true;
    final done = _savingDone = Completer<void>();
    if (!quiet && mounted) setState(() => _draftSave = _DraftSave.saving);
    try {
      final encoded = _codec.encode(draft, _touched, saved: session.draft);
      final revision = await save(
        sessionId: session.sessionId,
        revision: session.revision,
        draft: encoded,
      );
      if (_session?.sessionId == session.sessionId) {
        final then = draft.rowsBySourceId;
        final now = _draft?.rowsBySourceId;
        _edited.removeWhere((id) => identical(then[id], now?[id]));
        _session = BankReconciliationSession(
          sessionId: session.sessionId,
          revision: revision,
          draft: encoded,
          created: session.created,
        );
      }
      if (mounted) {
        setState(() =>
            _draftSave = _saveAgain ? _DraftSave.pending : _DraftSave.saved);
      }
    } on BankReconciliationDraftConflict {
      if (mounted) setState(() => _draftSave = _DraftSave.conflict);
      _saveAgain = false;
    } catch (error) {
      debugPrint('[BankReconciliation] draft save failed: $error');
      if (mounted) setState(() => _draftSave = _DraftSave.failed);
    } finally {
      _saving = false;
      done.complete();
      _savingDone = null;
      if (_saveAgain) {
        _saveAgain = false;
        unawaited(_saveDraftNow());
      }
    }
  }

  void _replaceRow(BankReconciliationRowDraft replacement) {
    _replaceRows(<BankReconciliationRowDraft>[replacement]);
  }

  void _replaceRows(List<BankReconciliationRowDraft> replacements) {
    final draft = _draft;
    if (draft == null || _busy || _applyReceipt != null) return;
    // A statement already applied (the other one failed) is final: an edit
    // there would never be saved.
    final editable = replacements
        .where((row) => !_applyReceipts.containsKey(
              row.sourceFileSha256 ?? draft.fileSha256,
            ))
        .toList(growable: false);
    if (editable.isEmpty) return;
    setState(() {
      _draft = draft.replaceRows(editable);
      _error = null;
      // A changed decision is a new apply payload for files not applied yet.
      _applyOperationKeys.removeWhere(
        (sha, _) => !_applyReceipts.containsKey(sha),
      );
      _touched.addAll(editable.map((row) => row.movement.sourceRowId));
      _edited.addAll(editable.map((row) => row.movement.sourceRowId));
    });
    _scheduleSave();
  }

  BankReconciliationRowDraft _withResolution(
    BankReconciliationRowDraft row,
    BankReconciliationResolutionDraft resolution,
  ) {
    return row.copyWith(
      clearSelection:
          resolution.action != BankReconciliationActionKind.associateExisting,
      resolution: resolution,
      disposition: switch (resolution.action) {
        BankReconciliationActionKind.dismiss =>
          BankReconciliationDisposition.ignored,
        BankReconciliationActionKind.pending =>
          BankReconciliationDisposition.pending,
        _ => BankReconciliationDisposition.reconciled,
      },
    );
  }

  void _applySuggestion(String sourceRowId) {
    final row = _draft?.rowsBySourceId[sourceRowId];
    if (row?.suggestion?.resolution == null) return;
    _replaceRow(_accepted(row!));
  }

  void _applySafeSuggestions() {
    final draft = _draft;
    if (draft == null) return;
    _replaceRows(<BankReconciliationRowDraft>[
      for (final row in draft.acceptableSuggestionRows) _accepted(row),
    ]);
  }

  /// Saves the decision on this line as the company's rule for its words
  /// and decides the same way the open lines of this review that share
  /// them.
  Future<void> _teachRule(String sourceRowId) async {
    final save = _actions.saveRule;
    final row = _draft?.rowsBySourceId[sourceRowId];
    if (save == null || row == null || _teaching || !row.isResolved) return;
    final resolution = row.effectiveResolution;
    final accountId = resolution.accountId;
    if (accountId == null ||
        (resolution.action != BankReconciliationActionKind.classifyAccount &&
            resolution.action != BankReconciliationActionKind.createExpense)) {
      return;
    }
    final pattern = BankStatementRuleText.patternOf(row.movement);
    setState(() => _teaching = true);
    try {
      final rule = await save(
        pattern: pattern,
        direction: row.movement.direction,
        action: resolution.action,
        accountId: accountId,
        description: resolution.description?.trim().isNotEmpty ?? false
            ? resolution.description!.trim()
            : pattern,
      );
      if (!mounted) return;
      final draft = _draft;
      if (draft == null) return;
      final alike = <BankReconciliationRowDraft>[
        for (final other in draft.rows)
          if (other.movement.sourceRowId != sourceRowId &&
              !other.isSettled &&
              !other.isResolved &&
              BankStatementRuleText.ruleFor(
                      other.movement, <BankReconciliationRule>[rule]) !=
                  null)
            _withResolution(
              other,
              resolution.copyWith(
                reference: other.movement.documentNumber,
                clearReference: other.movement.documentNumber == null,
              ),
            ),
      ];
      _replaceRows(alike);
      setState(() => _ruleNote = alike.isEmpty
          ? 'Desde ahora los cargos «$pattern» se proponen así.'
          : 'Desde ahora los cargos «$pattern» se proponen así, y '
              '${alike.length == 1 ? 'otro de esta revisión quedó decidido' : '${alike.length} más de esta revisión quedaron decididos'} igual.');
    } catch (error) {
      debugPrint('[BankReconciliation] rule failed: $error');
      if (!mounted) return;
      setState(() => _error = 'No pudimos guardar la regla. La decisión de '
          'esta fila sigue igual.');
    } finally {
      if (mounted) setState(() => _teaching = false);
    }
  }

  /// The row as its suggestion decides it; an association selects the
  /// proposal the suggestion names.
  BankReconciliationRowDraft _accepted(BankReconciliationRowDraft row) {
    final suggestion = row.suggestion!;
    final accepted = _withResolution(row, suggestion.resolution!);
    final proposalId = suggestion.proposalId;
    return proposalId == null
        ? accepted
        : accepted.copyWith(selectedProposalId: proposalId);
  }

  Future<void> _analyzeWithAi({String? sourceRowId, String? answer}) async {
    final draft = _draft;
    final analyze = _actions.analyzeWithAi;
    if (draft == null ||
        analyze == null ||
        _analyzing ||
        _busy ||
        _applyReceipt != null) {
      return;
    }
    if (sourceRowId != null && answer != null) {
      _aiAnswers[sourceRowId] = answer.trim();
    }
    final requested = sourceRowId == null
        ? <String>{
            for (final row in draft.rowsAwaitingAiAnalysis)
              row.movement.sourceRowId,
          }
        : <String>{sourceRowId};
    if (requested.isEmpty) return;
    setState(() {
      _analyzing = true;
      _analyzingRowId = sourceRowId;
      _aiAnalyzed = 0;
      _aiRequested = requested.length;
      _error = null;
    });
    // Each batch shows up as soon as it is judged; the operator keeps
    // working meanwhile.
    void show(Map<String, BankAiAnalysis> analyses) {
      if (!mounted) return;
      final current = _draft;
      if (current == null) return;
      _replaceRows(<BankReconciliationRowDraft>[
        for (final entry in analyses.entries)
          if (current.rowsBySourceId[entry.key] case final row?)
            row.copyWith(aiAnalysis: entry.value),
      ]);
      setState(() => _aiAnalyzed = requested
          .where((id) => _draft?.rowsBySourceId[id]?.aiAnalysis != null)
          .length);
    }

    try {
      final analyses = await analyze(
        draft: draft,
        options: _workspaceOptions,
        answers: Map.of(_aiAnswers),
        rowIds: sourceRowId == null ? null : <String>{sourceRowId},
        onBatch: show,
      );
      show(analyses);
      if (!mounted) return;
      if (sourceRowId == null) {
        final unread = _aiRequested - _aiAnalyzed;
        if (_aiAnalyzed == 0) {
          setState(() => _error = 'La IA no encontró nada que decir sobre '
              'los movimientos pendientes.');
        } else if (unread > 0) {
          setState(() => _error = unread == 1
              ? 'La IA no alcanzó a responder sobre 1 movimiento. Puedes '
                  'analizarlo de nuevo.'
              : 'La IA no alcanzó a responder sobre $unread movimientos. '
                  'Puedes analizarlos de nuevo.');
        }
      }
    } on BankReconciliationServiceException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'El análisis con IA no respondió. No se '
          'cambió nada: puedes intentar de nuevo.');
    } finally {
      if (mounted) {
        setState(() {
          _analyzing = false;
          _analyzingRowId = null;
        });
      }
    }
  }

  /// Takes the AI's proposal as the operator's decision, still editable.
  void _useAiProposal(String sourceRowId) {
    final row = _draft?.rowsBySourceId[sourceRowId];
    final analysis = row?.aiAnalysis;
    if (row == null || analysis == null) return;
    final proposal = analysis.proposal;
    if (proposal != null) {
      _setManualChoice(row, <BankReconciliationCandidate>[
        for (final allocation in proposal.allocations) allocation.candidate,
      ]);
      return;
    }
    final resolution = analysis.resolution;
    if (resolution != null) _replaceRow(_withResolution(row, resolution));
  }

  void _setAction(
    String sourceRowId,
    BankReconciliationActionKind action,
  ) {
    final draft = _draft;
    if (draft == null || _busy || _applyReceipt != null) return;
    final row = draft.rowsBySourceId[sourceRowId];
    if (row == null) return;
    final current = row.effectiveResolution;
    final suggested = row.suggestion?.resolution;
    if (suggested != null &&
        suggested.action == action &&
        (current.action != action ||
            action == BankReconciliationActionKind.payPayroll)) {
      _replaceRow(_withResolution(row, suggested));
      return;
    }
    // A salary is paid only as Nómina's owed line was matched to the row.
    if (action == BankReconciliationActionKind.payPayroll) return;
    final defaults = switch (action) {
      BankReconciliationActionKind.createExpense =>
        BankReconciliationResolutionDraft(
          action: action,
          paymentMethodId: _workspaceOptions?.paymentMethods.length == 1
              ? _workspaceOptions!.paymentMethods.single.paymentMethodId
              : current.paymentMethodId,
          description: current.description ?? row.movement.description,
          counterparty:
              current.counterparty ?? row.movement.counterpartyObserved,
          reference: current.reference ?? row.movement.documentNumber,
        ),
      BankReconciliationActionKind.classifyAccount =>
        BankReconciliationResolutionDraft(
          action: action,
          description: current.description ?? row.movement.description,
          reference: current.reference ?? row.movement.documentNumber,
        ),
      BankReconciliationActionKind.split => BankReconciliationResolutionDraft(
          action: action,
          paymentMethodId: _defaultBankMethodId() ?? current.paymentMethodId,
          reference: current.reference ?? row.movement.documentNumber,
          splitParts: BankSplitPartDraft.withRemainder(
            const <BankSplitPartDraft>[
              BankSplitPartDraft(),
              BankSplitPartDraft(),
            ],
            row.movement.amountClp ?? 0,
          ),
        ),
      _ => BankReconciliationResolutionDraft(action: action),
    };
    _replaceRow(
      row.copyWith(
        clearSelection:
            action != BankReconciliationActionKind.associateExisting,
        resolution: defaults,
        disposition: switch (action) {
          BankReconciliationActionKind.dismiss =>
            BankReconciliationDisposition.ignored,
          BankReconciliationActionKind.pending =>
            BankReconciliationDisposition.pending,
          _ => BankReconciliationDisposition.reconciled,
        },
      ),
    );
  }

  /// The transfer method of the bank account, or its only method.
  String? _defaultBankMethodId() {
    final methods = _workspaceOptions?.paymentMethods ?? const [];
    return (methods.where((method) => method.code == 'transfer').firstOrNull ??
            (methods.length == 1 ? methods.single : null))
        ?.paymentMethodId;
  }

  void _updateResolution(
    String sourceRowId,
    BankReconciliationResolutionDraft resolution,
  ) {
    final row = _draft?.rowsBySourceId[sourceRowId];
    if (row == null) return;
    _replaceRow(row.copyWith(resolution: resolution));
  }

  void _selectProposal(String sourceRowId, String proposalId) {
    final draft = _draft;
    final row = draft?.rowsBySourceId[sourceRowId];
    if (draft == null || row == null) return;
    final proposal = row.proposals
        .where((item) =>
            BankReconciliationRowDraft.proposalIdentity(item) == proposalId)
        .firstOrNull;
    if (proposal == null) return;
    final occupiedTargets = <String>{
      for (final otherRow in draft.rows)
        if (otherRow.movement.sourceRowId != sourceRowId)
          for (final allocation in otherRow.selectedProposal?.allocations ??
              const <BankReconciliationAllocationDraft>[])
            allocation.candidate.identity,
    };
    if (proposal.allocations.any(
      (allocation) => occupiedTargets.contains(allocation.candidate.identity),
    )) {
      setState(() {
        _error = 'La misma operación ERP no puede asociarse a dos '
            'movimientos de la cartola.';
      });
      return;
    }
    _replaceRow(
      row.copyWith(
        selectedProposalId: proposalId,
        resolution: const BankReconciliationResolutionDraft(
          action: BankReconciliationActionKind.associateExisting,
        ),
        disposition: BankReconciliationDisposition.reconciled,
      ),
    );
  }

  /// Adds an operation to the movement's manual choice: one transfer can
  /// pay several operations, and they must add up to it.
  void _selectManualCandidate(
    String sourceRowId,
    BankReconciliationCandidate candidate,
  ) {
    final row = _draft?.rowsBySourceId[sourceRowId];
    if (row == null) return;
    final current = row.selectedProposal;
    final chosen = <BankReconciliationCandidate>[
      if (current?.matchKind == BankReconciliationMatchKind.manual)
        for (final allocation in current!.allocations) allocation.candidate,
    ];
    if (chosen.any((item) => item.identity == candidate.identity)) return;
    _setManualChoice(row, <BankReconciliationCandidate>[...chosen, candidate]);
  }

  void _removeManualCandidate(String sourceRowId, String identity) {
    final row = _draft?.rowsBySourceId[sourceRowId];
    final current = row?.selectedProposal;
    if (row == null ||
        current == null ||
        current.matchKind != BankReconciliationMatchKind.manual) {
      return;
    }
    _setManualChoice(row, <BankReconciliationCandidate>[
      for (final allocation in current.allocations)
        if (allocation.candidate.identity != identity) allocation.candidate,
    ]);
  }

  void _setManualChoice(
    BankReconciliationRowDraft row,
    List<BankReconciliationCandidate> chosen,
  ) {
    final bankAmount = row.movement.amountClp;
    if (bankAmount == null) return;
    final withoutManual = <BankReconciliationProposal>[
      ...row.proposals.where(
        (item) => item.matchKind != BankReconciliationMatchKind.manual,
      ),
    ];
    if (chosen.isEmpty) {
      _replaceRow(row.copyWith(
        proposals: withoutManual,
        clearSelection: true,
        resolution: const BankReconciliationResolutionDraft(
          action: BankReconciliationActionKind.associateExisting,
        ),
      ));
      return;
    }
    final proposal = BankReconciliationProposal.manual(
      sourceRowId: row.movement.sourceRowId,
      movementAmountClp: bankAmount,
      candidates: chosen,
    );
    if (proposal == null) {
      setState(() {
        _error = 'Esas operaciones suman más que el movimiento del banco. '
            'Quita alguna antes de agregar otra.';
      });
      return;
    }
    _replaceRow(row.copyWith(proposals: <BankReconciliationProposal>[
      ...withoutManual,
      proposal,
    ]));
    _selectProposal(
      row.movement.sourceRowId,
      BankReconciliationRowDraft.proposalIdentity(proposal),
    );
  }

  Future<void> _saveReview() async {
    final draft = _draft;
    final accountId = _selectedAccountId;
    if (draft == null || accountId == null || _busy || _applyReceipt != null) {
      return;
    }
    if (_hasRepeatedErpTargets(draft)) {
      setState(() {
        _error = 'La misma operación ERP no puede asociarse a dos '
            'movimientos de la cartola.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      for (final source in draft.sources) {
        final sha = source.fileSha256;
        if (_applyReceipts.containsKey(sha)) continue;
        final part = draft.forSource(source);
        // A statement whose open rows all stay pending has nothing to save;
        // what an earlier sitting applied is already there.
        final changes = part.rows.any((row) =>
            row.isSettled ? !row.settled!.sameStatement : row.isResolved);
        if (!changes) continue;
        var importReceipt = _importReceipts[sha];
        if (importReceipt == null) {
          importReceipt = await _actions.createImport(
            draft: part,
            erpAccountId: accountId,
            operationKey: _createOperationKeys.putIfAbsent(
              sha,
              () => UniqueKey().toString(),
            ),
          );
          if (!mounted) return;
          _importReceipts[sha] = importReceipt;
        }
        final receipt = await _actions.apply(
          draft: part,
          importReceipt: importReceipt,
          operationKey: _applyOperationKeys.putIfAbsent(
            sha,
            () => UniqueKey().toString(),
          ),
        );
        if (!mounted) return;
        _applyReceipts[sha] = receipt;
      }
      if (_applyReceipts.isEmpty) {
        setState(() => _error = 'No hay decisiones nuevas que aplicar.');
        return;
      }
      setState(() => _applyReceipt = _combinedReceipt());
    } catch (error) {
      if (!mounted) return;
      final client = _client;
      if (client != null && _session != null) {
        var changed = false;
        try {
          changed = await client.changed({
            for (final entry in _importReceipts.entries)
              entry.value.importId:
                  _applyReceipts[entry.key]?.revision ?? entry.value.revision,
          });
        } catch (_) {
          // Preserve the original command's error on a network failure.
        }
        if (!mounted) return;
        if (changed) {
          setState(() => _busy = false);
          await _reload();
          if (mounted && _changedNote == null && _error == null) {
            setState(() =>
                _changedNote = 'La cartola cambió. Revisión actualizada.');
          }
          return;
        }
      }
      setState(() => _error = error is BankReconciliationServiceException
          ? error.message
          : 'No se pudo guardar la revisión. Se puede reintentar sin duplicar asociaciones.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  BankReconciliationApplyReceipt _combinedReceipt() {
    final receipts = _applyReceipts.values.toList(growable: false);
    final first = receipts.first;
    return BankReconciliationApplyReceipt(
      importId: first.importId,
      revision: first.revision,
      status: first.status,
      allocationCount:
          receipts.fold<int>(0, (sum, item) => sum + item.allocationCount),
      replayed: receipts.every((item) => item.replayed),
      createdExpenseCount:
          receipts.fold<int>(0, (sum, item) => sum + item.createdExpenseCount),
      createdJournalCount:
          receipts.fold<int>(0, (sum, item) => sum + item.createdJournalCount),
      payrollPaymentCount:
          receipts.fold<int>(0, (sum, item) => sum + item.payrollPaymentCount),
    );
  }

  List<BankReconciliationRowDraft> get _visibleRows {
    final rows = _draft?.rows ?? const <BankReconciliationRowDraft>[];
    return rows.where((row) {
      if (_filter == _MovementFilter.solos) {
        return _statuses[row.movement.sourceRowId]?.automatic == true;
      }
      if (_filter != _MovementFilter.all && row.isSettled) return false;
      return switch (_filter) {
        _MovementFilter.all || _MovementFilter.solos => true,
        _MovementFilter.open => !row.isResolved,
        _MovementFilter.ai => row.aiAnalysis != null,
        _MovementFilter.proposed => row.proposals.isNotEmpty,
        _MovementFilter.suggested =>
          row.proposals.isEmpty && row.suggestion != null,
        _MovementFilter.processor => row.proposals
            .any((proposal) => _isProcessorEstimate(proposal.matchKind)),
        _MovementFilter.unmatched => row.proposals.isEmpty,
      };
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final activeReview = _client != null && _session != null;
    return MainLayout(
      title: 'Conciliación bancaria',
      compactHeader: activeReview
          ? const MainLayoutCompactHeader(title: 'Banco')
          : const MainLayoutCompactHeader(
              title: 'Conciliación bancaria', contextLine: 'Contabilidad'),
      body: LayoutBuilder(
        builder: (context, constraints) => _workspace(
          activeReview: activeReview,
          compactEditor: activeReview &&
              _selectedSourceRowId != null &&
              constraints.maxWidth < ResponsiveBreakpoints.desktopMin,
        ),
      ),
    );
  }

  Widget _workspace({required bool activeReview, required bool compactEditor}) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final busy = _busy || _undoing || _answering;
    final draft = _draft;
    final suppressFooter = activeReview &&
        draft?.resolvedCount == 0 &&
        _applyReceipt == null &&
        _draftSave != _DraftSave.failed &&
        _draftSave != _DraftSave.conflict;
    // One arrow, one step: from the movement to its list, from the list to
    // the saved ones, and out of the page when it was opened from a link.
    final toList = compactEditor && _selectedSourceRowId != _linkedSourceRowId;
    final Widget? back = toList
        ? IconButton(
            key: const ValueKey('bank-reconciliation-resolution-back'),
            tooltip: 'Volver a movimientos',
            icon: const Icon(Icons.arrow_back),
            onPressed: busy ? null : _showMovements,
          )
        : _linked
            ? IconButton(
                key: const ValueKey('bank-reconciliation-back'),
                tooltip: 'Volver',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => ReturnNavigation.close(context,
                    fallbackRoute: '/accounting/bank-reconciliation'),
              )
            : activeReview
                ? IconButton(
                    key: const ValueKey('bank-reconciliation-all'),
                    tooltip: 'Todas las conciliaciones',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: busy ? null : _reset,
                  )
                : null;
    final actions = <Widget>[
      if (compactEditor && !toList)
        TextButton.icon(
          key: const ValueKey('bank-reconciliation-resolution-back'),
          onPressed: busy ? null : _showMovements,
          icon: const Icon(Icons.list_alt_outlined),
          label: const Text('Movimientos'),
        ),
      if (activeReview)
        IconButton(
          key: const ValueKey('bank-reconciliation-refresh'),
          tooltip: 'Actualizar conciliación',
          icon: const Icon(Icons.refresh),
          onPressed: busy ? null : _reload,
        ),
      if (_linked && draft != null && !compactEditor)
        IconButton(
          key: const ValueKey('bank-reconciliation-all'),
          tooltip: 'Todas las conciliaciones',
          icon: const Icon(Icons.folder_open_outlined),
          onPressed: busy ? null : _reset,
        ),
      if (_client != null)
        IconButton(
          key: const ValueKey('bank-reconciliation-rules'),
          tooltip: 'Reglas guardadas',
          icon: const Icon(Icons.rule_outlined),
          onPressed: busy ? null : _showRules,
        ),
    ];
    return Scaffold(
      body: Column(
        children: [
          if (!keyboard && draft != null)
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: LayoutBuilder(builder: (context, constraints) {
                  final summary = _StatementSummary(
                    draft: draft,
                    automatic: _statuses.isNotEmpty &&
                        _statuses.values.every((s) => s.automaticStatement),
                    remaining: _applyReceipt == null
                        ? draft.openCount
                        : draft.pendingCount,
                  );
                  final controls = Row(children: [
                    if (back != null) back,
                    const Spacer(),
                    ...actions,
                  ]);
                  if (compactEditor) return controls;
                  if (constraints.maxWidth < 520 &&
                      (back != null || actions.isNotEmpty)) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [controls, summary]);
                  }
                  return Row(children: [
                    if (back != null) ...[back, const SizedBox(width: 8)],
                    Expanded(child: summary),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(width: 16),
                      ...actions,
                    ],
                  ]);
                }),
              ),
            )
          else if (!keyboard)
            _Header(
              back: back,
              actions: actions,
              accounts: _accounts,
              selectedAccountId: _selectedAccountId,
              loadingAccounts: _loadingAccounts,
              busy: busy,
              onAccountChanged: (value) {
                if (_draft != null || value == null) return;
                setState(() {
                  _selectedAccountId = value;
                  _sessions = const [];
                });
                unawaited(_loadSessions());
                if (widget.messageId != null) {
                  unawaited(_takeTargetedMail());
                } else {
                  _takeMailedStatement();
                }
              },
              onPick: _selectedAccountId == null ? null : _pickStatement,
            ),
          Expanded(
              key: const ValueKey('bank-review-body'),
              child: _buildBody(compactEditor: compactEditor)),
          if (draft != null && !keyboard && !suppressFooter)
            _Footer(
              draft: draft,
              busy: busy,
              applied: _applyReceipt != null,
              onSave: _saveReview,
              // The arrow already leaves a saved review.
              replaces: !activeReview,
              onReplace: busy ? null : _reset,
              draftSave: _draftSave,
            ),
        ],
      ),
    );
  }

  Widget _buildBody({required bool compactEditor}) {
    if (_loadingAccounts) {
      return const Center(
        child: BrandedLoading(size: 72, message: 'Cargando cuentas…'),
      );
    }
    if (_accounts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: VbNotice(
          title: 'Falta una cuenta bancaria activa',
          body:
              'Crea o activa una cuenta de banco en el plan de cuentas antes de importar una cartola.',
          tone: VbNoticeTone.warning,
        ),
      );
    }
    final draft = _draft;
    if (draft == null) {
      return _EmptyImportState(
        accountSelected: _selectedAccountId != null,
        busy: _busy,
        error: _error,
        onPick: _selectedAccountId == null ? null : _pickStatement,
        mailed: _mailed,
        onBringMailed: _bringMailed,
        protectedFile: _protectedFile,
        withoutMovements: _withoutMovements,
        onKey: _openWithKey,
        sessions: _sessions,
        loadingSessions: _loadingSessions,
        onResume: _actions.resumeSession == null ? null : _resumeSession,
      );
    }
    if (_busy && _session == null && _client != null && _actions.keepsDrafts) {
      return const Center(
          child: BrandedLoading(size: 72, message: 'Cargando conciliación…'));
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final enabled = !_busy && !_undoing && !_answering && _applyReceipt == null;
    final notices = <Widget>[
      if (_changedNote != null || _reviewUnavailable)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Semantics(
              liveRegion: true,
              child: VbNotice(
                title: _reviewUnavailable
                    ? 'Decisiones del banco no disponibles'
                    : _changedNote!,
                tone: _reviewUnavailable
                    ? VbNoticeTone.warning
                    : VbNoticeTone.info,
              )),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: VbNotice(
            title: 'Revisa la conciliación',
            body: _error,
            tone: VbNoticeTone.danger,
          ),
        ),
      if (_draftSave == _DraftSave.conflict)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: VbNotice(
            title: 'Esta conciliación se guardó desde otra pantalla',
            body: 'Lo que cambies aquí ya no se guarda en el borrador. '
                'Vuelve a abrirla desde la lista para ver lo último.',
            tone: VbNoticeTone.warning,
          ),
        )
      else if (_registryNote != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: VbNotice(
            key: const ValueKey('bank-reconciliation-registry-note'),
            title: _session == null
                ? 'Sin borrador guardado'
                : 'Retomaste una conciliación guardada',
            body: _registryNote,
            tone: VbNoticeTone.warning,
          ),
        ),
      if (_ruleNote != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: VbNotice(
            key: const ValueKey('bank-reconciliation-rule-note'),
            title: 'Regla guardada',
            body: _ruleNote,
            tone: VbNoticeTone.success,
          ),
        ),
      if (_applyReceipt != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: VbNotice(
            title: 'Conciliación guardada',
            body: _successMessage(_applyReceipt!),
            tone: VbNoticeTone.success,
            action: _session != null &&
                    _actions.resumeSession != null &&
                    draft.pendingCount > 0
                ? TextButton(
                    key: const ValueKey('bank-reconciliation-continue'),
                    onPressed: _busy
                        ? null
                        : () => _resumeSession(_session!.sessionId),
                    child: Text(
                      draft.pendingCount == 1
                          ? 'Seguir con el pendiente'
                          : 'Seguir con los ${draft.pendingCount} pendientes',
                    ),
                  )
                : null,
          ),
        ),
    ];
    return Column(
      children: [
        if (notices.isNotEmpty && !keyboard)
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .22),
            child: SingleChildScrollView(child: Column(children: notices)),
          ),
        if (!keyboard && !compactEditor)
          _ReviewToolbar(
            draft: draft,
            automaticCount: _statuses.values.where((s) => s.automatic).length,
            filter: _filter,
            enabled: enabled,
            onFilterChanged: (value) {
              if (_answering || _busy || _undoing) return;
              setState(() {
                _filter = value;
                _selectedSourceRowId = null;
              });
            },
            onApplySuggestions: _applySafeSuggestions,
            analyzing: _analyzing && _analyzingRowId == null,
            analyzed: _aiAnalyzed,
            requested: _aiRequested,
            onAnalyze:
                _actions.analyzeWithAi == null ? null : () => _analyzeWithAi(),
          ),
        Expanded(
          key: const ValueKey('bank-review-content'),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final desktop =
                  constraints.maxWidth >= ResponsiveBreakpoints.desktopMin;
              final selected = _selectedSourceRowId == null
                  ? null
                  : draft.rowsBySourceId[_selectedSourceRowId];
              final list = _MovementList(
                // Findings scroll with the rows instead of taking the height
                // the operator needs to review movements.
                leading: _filter == _MovementFilter.solos
                    ? const []
                    : <Widget>[
                        if (draft.extractionWarnings.isNotEmpty)
                          VbNotice(
                            title: 'La lectura tiene observaciones',
                            body: draft.extractionWarnings.join(' '),
                            tone: VbNoticeTone.warning,
                            bodyMaxLines: 3,
                          ),
                        if (_applyReceipt == null)
                          _UnexplainedErpNotice(
                            operations: draft.unexplainedErpOperations(),
                          ),
                        if (_applyReceipt == null)
                          for (final insight in draft.insights)
                            VbNotice(
                              title: insight.title,
                              body: insight.body,
                              tone: insight.tone == BankInsightTone.warning
                                  ? VbNoticeTone.warning
                                  : VbNoticeTone.info,
                              bodyMaxLines: 3,
                            ),
                      ],
                rows: _visibleRows,
                stale: _staleQuestions,
                showHeaders: _statuses.isEmpty,
                statuses: _statuses,
                onUndo: _undo,
                desktop: desktop,
                enabled: enabled,
                selectedSourceRowId: _selectedSourceRowId,
                onResolve: (sourceRowId) {
                  if (_answering || _busy || _undoing) return;
                  setState(() {
                    _selectedSourceRowId = sourceRowId;
                    _linkedSourceRowId = null;
                  });
                },
              );
              if (selected == null && _statuses.isNotEmpty) return list;
              // The same editor survives the split-pane breakpoint, including
              // an option in flight, the focus and partially typed fields.
              final editor = selected == null
                  ? const _ResolutionEmptyState()
                  : KeyedSubtree(
                      key: _editorKey,
                      child: _ResolutionPanel(
                        key: ValueKey(
                          'bank-reconciliation-resolution-${selected.movement.sourceRowId}',
                        ),
                        row: selected,
                        question: _question(selected),
                        review: _statuses[selected.movement.sourceRowId],
                        onUndo: () => _undo(selected),
                        draft: draft,
                        options: _workspaceOptions,
                        loadingOptions: _loadingWorkspaceOptions,
                        enabled: enabled,
                        compact: !desktop,
                        onBack: desktop ||
                                compactEditor ||
                                _answering ||
                                _busy ||
                                _undoing
                            ? null
                            : _showMovements,
                        onAction: (action) =>
                            _setAction(selected.movement.sourceRowId, action),
                        onResolutionChanged: (resolution) => _updateResolution(
                          selected.movement.sourceRowId,
                          resolution,
                        ),
                        onProposalSelected: (proposalId) => _selectProposal(
                          selected.movement.sourceRowId,
                          proposalId,
                        ),
                        onCandidateSelected: (candidate) =>
                            _selectManualCandidate(
                          selected.movement.sourceRowId,
                          candidate,
                        ),
                        onCandidateRemoved: (identity) =>
                            _removeManualCandidate(
                          selected.movement.sourceRowId,
                          identity,
                        ),
                        onApplySuggestion: () =>
                            _applySuggestion(selected.movement.sourceRowId),
                        aiBusy: _analyzing &&
                            _analyzingRowId == selected.movement.sourceRowId,
                        onUseAi: () =>
                            _useAiProposal(selected.movement.sourceRowId),
                        aiRunning: _analyzing,
                        onAnalyzeAi: _actions.analyzeWithAi == null
                            ? null
                            : () => _analyzeWithAi(
                                  sourceRowId: selected.movement.sourceRowId,
                                ),
                        teaching: _teaching,
                        onTeach: _actions.saveRule == null
                            ? null
                            : () => _teachRule(selected.movement.sourceRowId),
                        onAnswerAi: _actions.analyzeWithAi == null
                            ? null
                            : (answer) => _analyzeWithAi(
                                  sourceRowId: selected.movement.sourceRowId,
                                  answer: answer,
                                ),
                      ));
              if (!desktop) return selected == null ? list : editor;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 3, child: list),
                  const VerticalDivider(width: 1),
                  Expanded(flex: 2, child: editor),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  void _showMovements() => setState(() {
        _selectedSourceRowId = null;
        _linkedSourceRowId = null;
      });

  void _reset() {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      unawaited(_saveDraftNow().then((_) => _loadSessions()));
    } else {
      unawaited(_loadSessions());
    }
    setState(() {
      _draft = null;
      _clearPersistence();
      _applyReceipt = null;
      _error = null;
      _filter = _MovementFilter.all;
      _workspaceOptions = null;
      _workspaceOptionsAccountId = null;
      _selectedSourceRowId = null;
      _linkedSourceRowId = null;
    });
  }

  String _successMessage(BankReconciliationApplyReceipt receipt) {
    final effects = <String>[
      if (receipt.allocationCount > 0)
        '${receipt.allocationCount} vínculo(s) con operaciones existentes',
      if (receipt.createdExpenseCount > 0)
        '${receipt.createdExpenseCount} gasto(s) contabilizado(s)',
      if (receipt.createdJournalCount > 0)
        '${receipt.createdJournalCount} asiento(s) de clasificación',
      if (receipt.payrollPaymentCount > 0)
        '${receipt.payrollPaymentCount} sueldo(s) pagado(s) en Nómina',
    ];
    if (effects.isEmpty) {
      return 'Las decisiones quedaron guardadas. Los movimientos pendientes '
          'siguen disponibles para otra revisión.';
    }
    return '${effects.join(' · ')}. Todo quedó aplicado en una sola operación.';
  }
}

/// What the AI read in one movement, what it proposes, and a place to
/// answer its question: the answer goes back to the model for this movement.
class _AiAnalysisPanel extends StatefulWidget {
  const _AiAnalysisPanel({
    super.key,
    required this.analysis,
    required this.movement,
    required this.options,
    required this.enabled,
    required this.busy,
    required this.onUse,
    required this.onAnswer,
  });

  final BankAiAnalysis analysis;
  final BankStatementMovement movement;
  final BankReconciliationWorkspaceOptions? options;
  final bool enabled;
  final bool busy;
  final VoidCallback? onUse;
  final ValueChanged<String>? onAnswer;

  @override
  State<_AiAnalysisPanel> createState() => _AiAnalysisPanelState();
}

class _AiAnalysisPanelState extends State<_AiAnalysisPanel> {
  final _answer = TextEditingController();

  @override
  void initState() {
    super.initState();
    _answer.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  String? _proposalText() {
    final analysis = widget.analysis;
    final proposal = analysis.proposal;
    if (proposal != null) {
      return 'Vincular con ${proposal.allocations.map((item) => '${item.candidate.label} (${_money(item.candidate.amountClp)})').join(' + ')}';
    }
    final resolution = analysis.resolution;
    if (resolution == null) return null;
    final account = widget.options?.account(resolution.accountId)?.label;
    return switch (resolution.action) {
      BankReconciliationActionKind.createExpense =>
        'Registrar un gasto en ${account ?? 'la cuenta propuesta'}: '
            '${resolution.description ?? ''}',
      BankReconciliationActionKind.classifyAccount =>
        'Clasificar en ${account ?? 'la cuenta propuesta'}: '
            '${resolution.description ?? ''}',
      BankReconciliationActionKind.split =>
        'Dividir: ${resolution.splitParts.map((part) => '${part.description} ${_money(part.amountClp)}').join(' + ')}',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final analysis = widget.analysis;
    final id = widget.movement.sourceRowId;
    final proposal = _proposalText();
    final canAnswer = widget.onAnswer != null;
    return Column(
      key: ValueKey('bank-reconciliation-ai-panel-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Análisis con IA', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        VbNotice(
          title: analysis.explanation,
          body: <String>[
            if (analysis.missing != null) 'Podría faltar: ${analysis.missing}',
            if (proposal != null) 'Propone: $proposal',
            if (analysis.answer != null) 'Tu respuesta: ${analysis.answer}',
          ].join('\n'),
          tone: VbNoticeTone.info,
          action: analysis.hasProposal && widget.onUse != null
              ? FilledButton.tonal(
                  key: ValueKey('bank-reconciliation-ai-use-$id'),
                  onPressed: widget.enabled ? widget.onUse : null,
                  child: const Text('Usar propuesta'),
                )
              : null,
        ),
        if (analysis.question != null) ...[
          const SizedBox(height: 12),
          Text(analysis.question!, style: theme.textTheme.bodyMedium),
        ],
        if (canAnswer) ...[
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('bank-reconciliation-ai-answer-$id'),
            controller: _answer,
            enabled: widget.enabled && !widget.busy,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Tu respuesta',
              hintText: 'Cuéntale qué pasó con este movimiento…',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: ValueKey('bank-reconciliation-ai-reply-$id'),
              onPressed: widget.enabled &&
                      !widget.busy &&
                      _answer.text.trim().isNotEmpty
                  ? () => widget.onAnswer!(_answer.text)
                  : null,
              icon: const Icon(Icons.send_outlined),
              label: Text(widget.busy ? 'Analizando…' : 'Responder'),
            ),
          ),
        ],
      ],
    );
  }
}

/// What the ERP says went through the bank and the statements do not show.
class _UnexplainedErpNotice extends StatelessWidget {
  const _UnexplainedErpNotice({required this.operations});

  static const _shown = 8;

  final List<BankReconciliationCandidate> operations;

  @override
  Widget build(BuildContext context) {
    if (operations.isEmpty) return const SizedBox.shrink();
    final lines = <String>[
      for (final operation in operations.take(_shown))
        '${_dayMonth(operation.occurredOn)} · ${operation.label} · '
            '${_money(operation.amountClp)}'
            '${_who(operation).isEmpty ? '' : ' · ${_who(operation)}'}',
      if (operations.length > _shown) 'y ${operations.length - _shown} más',
    ];
    return VbNotice(
      key: const ValueKey('bank-reconciliation-unexplained-erp'),
      title: operations.length == 1
          ? '1 operación del ERP no aparece en la cartola'
          : '${operations.length} operaciones del ERP no aparecen en la cartola',
      body: 'El ERP las registra como pagadas o cobradas por esta cuenta y '
          'ningún movimiento las explica. Puede ser un pago hecho por otra '
          'persona, un medio de pago mal elegido o algo que no ocurrió.\n'
          '${lines.join('\n')}',
      tone: VbNoticeTone.warning,
      bodyMaxLines: lines.length + 3,
    );
  }
}

/// The person an operation names: the registered name over a generic
/// «Proveedor».
String _who(BankReconciliationCandidate operation) =>
    operation.counterpartyNames.isNotEmpty
        ? operation.counterpartyNames.first
        : operation.counterparty ?? '';

String _dayMonth(BankCivilDate date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}';

bool _hasRepeatedErpTargets(BankReconciliationPreparedDraft draft) {
  final seen = <String>{};
  for (final row in draft.rows) {
    for (final allocation in row.selectedProposal?.allocations ??
        const <BankReconciliationAllocationDraft>[]) {
      if (!seen.add(allocation.candidate.identity)) return true;
    }
  }
  return false;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.accounts,
    required this.selectedAccountId,
    required this.loadingAccounts,
    required this.busy,
    required this.back,
    required this.actions,
    required this.onAccountChanged,
    required this.onPick,
  });

  final List<BankReconciliationAccountOption> accounts;
  final String? selectedAccountId;
  final bool loadingAccounts;
  final bool busy;
  final Widget? back;
  final List<Widget> actions;
  final ValueChanged<String?> onAccountChanged;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth < ResponsiveBreakpoints.desktopMin;
            final phone = constraints.maxWidth < 600;
            final title = Row(children: [
              if (back != null) ...[back!, const SizedBox(width: 8)],
              Expanded(
                  child: Text('Conciliación bancaria',
                      style: theme.textTheme.titleLarge)),
              ...actions,
              if (!compact && actions.isNotEmpty) const SizedBox(width: 8),
            ]);
            final accountSelect = SizedBox(
              width: phone ? double.infinity : (compact ? 220 : 300),
              child: VbSearchableSelect<String>(
                value: selectedAccountId,
                options: [
                  for (final account in accounts)
                    VbSearchableSelectOption<String>(
                      value: account.accountId,
                      label: account.label,
                    ),
                ],
                onChanged: loadingAccounts || busy ? null : onAccountChanged,
                sheetTitle: 'Elegir cuenta bancaria',
                placeholder: loadingAccounts ? 'Cargando…' : 'Elegir cuenta',
                showLabel: false,
              ),
            );
            final importButton = FilledButton.icon(
              onPressed: busy ? null : onPick,
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(busy ? 'Leyendo…' : 'Importar cartolas'),
            );
            final controls = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                accountSelect,
                const SizedBox(width: 8),
                importButton,
              ],
            );
            if (phone) {
              // El marco del teléfono ya dice qué pantalla es.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    if (back != null) ...[back!, const SizedBox(width: 8)],
                    Expanded(child: accountSelect),
                    ...actions,
                  ]),
                  const SizedBox(height: 8),
                  importButton,
                ],
              );
            }
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [title, const SizedBox(height: 12), controls],
              );
            }
            return Row(
              children: [Expanded(child: title), controls],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyImportState extends StatelessWidget {
  const _EmptyImportState({
    required this.accountSelected,
    required this.busy,
    required this.error,
    required this.onPick,
    required this.onKey,
    this.mailed = const <MailedBankStatement>[],
    this.onBringMailed,
    this.protectedFile,
    this.withoutMovements = const <String>[],
    this.sessions = const <BankReconciliationSessionSummary>[],
    this.loadingSessions = false,
    this.onResume,
  });

  final bool accountSelected;
  final bool busy;
  final String? error;
  final VoidCallback? onPick;
  final List<MailedBankStatement> mailed;
  final VoidCallback? onBringMailed;
  final String? protectedFile;
  final List<String> withoutMovements;
  final ValueChanged<String> onKey;
  final List<BankReconciliationSessionSummary> sessions;
  final bool loadingSessions;
  final ValueChanged<String>? onResume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saved = accountSelected &&
        onResume != null &&
        (sessions.isNotEmpty || loadingSessions);
    final waiting = accountSelected && mailed.isNotEmpty;
    final body = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) ...[
            VbNotice(
              title: 'No pudimos leer la cartola',
              body: error,
              tone: VbNoticeTone.danger,
            ),
            const SizedBox(height: 16),
          ],
          if (withoutMovements.isNotEmpty) ...[
            VbNotice(
              key: const ValueKey('bank-reconciliation-without-movements'),
              title: 'Sin movimientos',
              body: withoutMovements.join(', '),
              tone: VbNoticeTone.info,
            ),
            const SizedBox(height: 16),
          ],
          if (protectedFile case final name?) ...[
            _StatementKeyField(
              key: ValueKey('bank-reconciliation-key-$name'),
              fileName: name,
              busy: busy,
              onSubmit: onKey,
            ),
            const SizedBox(height: 16),
          ],
          if (waiting) ...[
            _MailedStatements(
              statements: mailed,
              busy: busy,
              onBring: onBringMailed,
              onPick: onPick,
            ),
            const SizedBox(height: 24),
          ] else if (!saved) ...[
            Icon(
              Icons.account_balance_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              accountSelected
                  ? 'Sin cartolas en esta cuenta'
                  : 'Cuenta bancaria sin elegir',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'PDF o imagen · varios meses a la vez',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Center(
              child: FilledButton.icon(
                onPressed: busy ? null : onPick,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(busy ? 'Leyendo cartolas…' : 'Elegir archivos'),
              ),
            ),
          ],
          if (saved) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
              child: Text('Conciliaciones guardadas',
                  style: theme.textTheme.titleSmall),
            ),
            if (loadingSessions && sessions.isEmpty)
              const LinearProgressIndicator()
            else
              for (final (i, session) in sessions.indexed)
                _SavedSessionCard(
                  session: session,
                  busy: busy,
                  first: i == 0,
                  last: i == sessions.length - 1,
                  onResume: () => onResume!(session.sessionId),
                ),
          ],
        ],
      ),
    );
    // A list starts at the top; a lone invitation sits in the middle.
    return saved || waiting ? body : Center(child: body);
  }
}

/// The statements that came by mail and nobody has read: one button brings
/// them all, because they are reviewed together.
class _MailedStatements extends StatelessWidget {
  const _MailedStatements({
    required this.statements,
    required this.busy,
    required this.onBring,
    required this.onPick,
  });

  final List<MailedBankStatement> statements;
  final bool busy;
  final VoidCallback? onBring;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    return _StatementIntakeCard(
      key: const ValueKey('bank-reconciliation-mailed'),
      title: statements.length == 1
          ? 'Llegó una cartola por correo'
          : 'Llegaron ${statements.length} cartolas por correo',
      detail: statements.length == 1
          ? 'El ${statements.single.day}'
          : 'Del ${statements.first.day} al ${statements.last.day}',
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.icon(
            key: const ValueKey('bank-reconciliation-bring-mailed'),
            onPressed: busy ? null : onBring,
            icon: const Icon(Icons.mark_email_read_outlined),
            label: Text(busy ? 'Leyendo cartolas…' : 'Conciliar'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : onPick,
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Elegir archivos'),
          ),
        ],
      ),
    );
  }
}

/// The key of a protected PDF, when the company's RUT does not open it.
class _StatementKeyField extends StatefulWidget {
  const _StatementKeyField({
    super.key,
    required this.fileName,
    required this.busy,
    required this.onSubmit,
  });

  final String fileName;
  final bool busy;
  final ValueChanged<String> onSubmit;

  @override
  State<_StatementKeyField> createState() => _StatementKeyFieldState();
}

class _StatementKeyFieldState extends State<_StatementKeyField> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _submit() {
    final key = _key.text.trim();
    if (key.isEmpty || widget.busy) return;
    widget.onSubmit(key);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _StatementIntakeCard(
      title: '${widget.fileName} pide una clave',
      detail: 'El correo del banco dice cuál es.',
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _key,
              obscureText: true,
              enabled: !widget.busy,
              autocorrect: false,
              enableSuggestions: false,
              style: theme.textTheme.bodyLarge,
              decoration: const InputDecoration(labelText: 'Clave del PDF'),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: widget.busy ? null : _submit,
            child: const Text('Abrir'),
          ),
        ],
      ),
    );
  }
}

/// What the page asks before there is a review: one thing, its detail and
/// what to do about it.
class _StatementIntakeCard extends StatelessWidget {
  const _StatementIntakeCard({
    super.key,
    required this.title,
    required this.detail,
    required this.child,
  });

  final String title;
  final String detail;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            detail,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

/// One saved conciliation: its statements, what is done and what is left.
class _SavedSessionCard extends StatelessWidget {
  const _SavedSessionCard({
    required this.session,
    required this.busy,
    required this.first,
    required this.last,
    required this.onResume,
  });

  final BankReconciliationSessionSummary session;
  final bool busy;
  final bool first;
  final bool last;
  final VoidCallback onResume;

  static String _day(BankCivilDate? date) => date == null
      ? '—'
      : '${date.day.toString().padLeft(2, '0')}/'
          '${date.month.toString().padLeft(2, '0')}/${date.year}';

  static String _moment(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')} '
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (automatic, alone) = switch (session) {
      BankReconciliationSavedSession(:final automatic, :final automaticCount) =>
        (automatic, automaticCount),
      _ => (false, 0),
    };
    final statements = session.statementCount == 1
        ? '1 cartola'
        : '${session.statementCount} cartolas';
    final closedAlone = switch (alone) {
      0 => '',
      1 => ' (1 solo)',
      _ => ' ($alone solos)',
    };
    final progress = session.isComplete
        ? 'Todo conciliado$closedAlone'
        : '${session.decidedCount} aplicados$closedAlone · '
            '${session.pendingCount} '
            '${session.pendingCount == 1 ? 'pendiente' : 'pendientes'}';
    final saved = <String>[
      if (automatic) 'Automático',
      if (session.draftDecisions == 1)
        '1 decisión sin aplicar'
      else if (session.draftDecisions > 1)
        '${session.draftDecisions} decisiones sin aplicar',
      if (session.draftAnalyses > 0) '${session.draftAnalyses} con análisis IA',
      'guardada el ${_moment(session.updatedAt)}',
    ].join(' · ');
    final period = '${_day(session.firstDate)} – ${_day(session.lastDate)}';
    final action = session.isComplete ? 'Ver' : 'Retomar';
    return _BankLine(
      key: ValueKey('bank-reconciliation-session-${session.sessionId}'),
      icon: automatic ? Icons.mail_outline : Icons.description_outlined,
      first: first,
      last: last,
      onTap: busy ? null : onResume,
      content: (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(period,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text('$statements · ${session.movementCount} movimientos · '
              '$progress'),
          const SizedBox(height: 2),
          Text(saved, style: quiet),
        ],
      ),
      button: (touch) => AIRowButton(
        key: ValueKey('bank-reconciliation-resume-${session.sessionId}'),
        label: action,
        busy: false,
        touch: touch,
        width: AIRowButton.columnWidth,
        semanticLabel: '$action · $period',
        onPressed: busy ? null : onResume,
      ),
      footer: VbStatusBadge(
        label: session.isComplete ? 'Conciliada' : 'En curso',
        tone: session.isComplete ? VbStatusTone.success : VbStatusTone.warning,
        dense: true,
      ),
    );
  }
}

class _ReviewToolbar extends StatelessWidget {
  const _ReviewToolbar({
    required this.draft,
    required this.filter,
    required this.automaticCount,
    required this.enabled,
    required this.onFilterChanged,
    required this.onApplySuggestions,
    this.analyzing = false,
    this.analyzed = 0,
    this.requested = 0,
    this.onAnalyze,
  });

  final BankReconciliationPreparedDraft draft;
  final _MovementFilter filter;
  final int automaticCount;
  final bool enabled;
  final ValueChanged<_MovementFilter> onFilterChanged;
  final VoidCallback onApplySuggestions;
  final bool analyzing;

  /// Movements of the running analysis already answered, of [requested].
  final int analyzed;
  final int requested;
  final VoidCallback? onAnalyze;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < ResponsiveBreakpoints.desktopMin;
        final extras = <Widget>[
          if (filter == _MovementFilter.all &&
              draft.settledCount > automaticCount)
            VbStatusBadge(
              label: draft.settledCount == 1
                  ? '1 ya conciliado'
                  : '${draft.settledCount} ya conciliados',
              tone: VbStatusTone.neutral,
            ),
          if (filter != _MovementFilter.solos &&
              draft.acceptableSuggestionRows.isNotEmpty)
            FilledButton.tonalIcon(
              key: const ValueKey('bank-reconciliation-accept-suggestions'),
              onPressed: enabled ? onApplySuggestions : null,
              icon: const Icon(Icons.done_all),
              label: Text(
                draft.acceptableSuggestionRows.length == 1
                    ? 'Usar 1 sugerencia segura'
                    : 'Usar ${draft.acceptableSuggestionRows.length} '
                        'sugerencias seguras',
              ),
            ),
          if (filter != _MovementFilter.solos &&
              onAnalyze != null &&
              (analyzing || draft.rowsAwaitingAiAnalysis.isNotEmpty))
            OutlinedButton.icon(
              key: const ValueKey('bank-reconciliation-analyze-ai'),
              onPressed: enabled && !analyzing ? onAnalyze : null,
              icon: const Icon(Icons.auto_awesome),
              label: Text(
                analyzing
                    ? 'Analizando con IA… $analyzed de $requested'
                    : draft.rowsAwaitingAiAnalysis.length == 1
                        ? 'Analizar 1 pendiente con IA'
                        : 'Analizar ${draft.rowsAwaitingAiAnalysis.length} '
                            'pendientes con IA',
              ),
            ),
        ];
        const moreFilters = <VbShortSelectOption<_MovementFilter>>[
          VbShortSelectOption(
              value: _MovementFilter.ai, label: 'Con análisis IA'),
          VbShortSelectOption(
              value: _MovementFilter.proposed, label: 'Con propuesta'),
          VbShortSelectOption(
              value: _MovementFilter.suggested, label: 'Con sugerencia'),
          VbShortSelectOption(
              value: _MovementFilter.processor, label: 'Recaudadores'),
          VbShortSelectOption(
              value: _MovementFilter.unmatched, label: 'Sin asociación'),
        ];
        final filterSelect = SizedBox(
          width: 174,
          child: VbShortSelect<_MovementFilter>(
            value: filter,
            placeholder: 'Más filtros',
            options: moreFilters,
            onChanged: onFilterChanged,
            sheetTitle: 'Filtrar movimientos',
          ),
        );
        Widget tab(_MovementFilter value, String label) {
          final active = filter == value;
          final key = ValueKey('bank-reconciliation-filter-${value.name}');
          final style = TextButton.styleFrom(
            minimumSize: Size(0, compact ? 48 : 44),
            padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
            backgroundColor:
                active ? Theme.of(context).colorScheme.primary : null,
            foregroundColor:
                active ? Theme.of(context).colorScheme.onPrimary : null,
          );
          return Semantics(
              selected: active,
              child: TextButton(
                key: key,
                style: style,
                onPressed: () => onFilterChanged(value),
                child: Text(label),
              ));
        }

        final filters = Row(mainAxisSize: MainAxisSize.min, children: [
          tab(_MovementFilter.solos, 'Solos $automaticCount'),
          tab(_MovementFilter.open, 'Por aclarar ${draft.pendingCount}'),
          tab(_MovementFilter.all, 'Todos ${draft.movementCount}'),
          if (!compact) ...[const SizedBox(width: 8), filterSelect],
        ]);
        final extraFilter =
            moreFilters.where((f) => f.value == filter).firstOrNull;
        final lane = SingleChildScrollView(
            scrollDirection: Axis.horizontal, child: filters);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      Row(children: [
                        Expanded(child: lane),
                        PopupMenuButton<_MovementFilter>(
                          tooltip: 'Más filtros',
                          icon: Icon(extraFilter == null
                              ? Icons.filter_list
                              : Icons.filter_list_alt),
                          onSelected: onFilterChanged,
                          initialValue: extraFilter?.value,
                          itemBuilder: (_) => [
                            for (final option in moreFilters)
                              PopupMenuItem(
                                  value: option.value,
                                  child: Text(option.label)),
                          ],
                        ),
                      ]),
                      if (extraFilter != null)
                        Text(extraFilter.label,
                            style: Theme.of(context).textTheme.labelMedium),
                      if (extras.isNotEmpty)
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(spacing: 8, children: extras)),
                    ])
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [lane, ...extras])),
        );
      },
    );
  }
}

class _MovementList extends StatelessWidget {
  const _MovementList({
    this.leading = const <Widget>[],
    required this.rows,
    required this.statuses,
    required this.stale,
    required this.showHeaders,
    required this.onUndo,
    required this.desktop,
    required this.enabled,
    required this.selectedSourceRowId,
    required this.onResolve,
  });

  final List<Widget> leading;
  final List<BankReconciliationRowDraft> rows;
  final Map<String, BankRowStatus> statuses;
  final Map<String, Map<String, dynamic>?> stale;
  final bool showHeaders;
  final ValueChanged<BankReconciliationRowDraft> onUndo;
  final bool desktop;
  final bool enabled;
  final String? selectedSourceRowId;
  final ValueChanged<String> onResolve;

  @override
  Widget build(BuildContext context) {
    final header = desktop && showHeaders ? 1 : 0;
    return ListView.builder(
      key: const PageStorageKey('bank-reconciliation-rows'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: leading.length + header + rows.length,
      itemBuilder: (context, index) {
        if (index < leading.length) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: leading[index],
          );
        }
        final position = index - leading.length;
        if (header == 1 && position == 0) return const _ColumnHeader();
        final row = rows[position - header];
        final id = row.movement.sourceRowId;
        final status = statuses[id];
        if (status != null) {
          return _ReviewLine(
            key: ValueKey('bank-reconciliation-row-$id'),
            row: row,
            status: status,
            first: position == header,
            last: position - header == rows.length - 1,
            selected: selectedSourceRowId == id,
            question: stale.containsKey(id) ? stale[id] : status.question,
            waiting: stale.containsKey(id) && stale[id] == null,
            onResolve: () => onResolve(id),
            onUndo: enabled && status.canUndo ? () => onUndo(row) : null,
          );
        }
        return _MovementRow(
          key: ValueKey(
            'bank-reconciliation-row-${row.movement.sourceRowId}',
          ),
          row: row,
          desktop: desktop,
          selected: selectedSourceRowId == row.movement.sourceRowId,
          enabled: enabled,
          onResolve: () => onResolve(row.movement.sourceRowId),
        );
      },
    );
  }
}

class _ColumnHeader extends StatelessWidget {
  const _ColumnHeader();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 72, child: Text('FECHA', style: style)),
          Expanded(flex: 4, child: Text('MOVIMIENTO EN CARTOLA', style: style)),
          SizedBox(
            width: 104,
            child: Text('MONTO', style: style, textAlign: TextAlign.right),
          ),
          const SizedBox(width: 16),
          Expanded(flex: 3, child: Text('CALCE PROPUESTO', style: style)),
          SizedBox(width: 142, child: Text('RESOLUCIÓN', style: style)),
        ],
      ),
    );
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({
    super.key,
    required this.row,
    required this.desktop,
    required this.selected,
    required this.enabled,
    required this.onResolve,
  });

  final BankReconciliationRowDraft row;
  final bool desktop;
  final bool selected;
  final bool enabled;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final movement = row.movement;
    final proposal = row.selectedProposal ?? row.proposals.firstOrNull;
    final action = TextButton.icon(
      key: ValueKey(
        'bank-reconciliation-resolve-${movement.sourceRowId}',
      ),
      onPressed: enabled || row.isSettled ? onResolve : null,
      icon: Icon(row.isSettled
          ? Icons.visibility_outlined
          : row.isResolved
              ? Icons.edit_outlined
              : Icons.tune),
      label: Text(row.isSettled
          ? 'Ver'
          : row.isResolved
              ? 'Editar decisión'
              : 'Resolver'),
    );
    final status = _ResolutionStatus(row: row);
    final explanation = _ProposalSummary(proposal: proposal, row: row);
    final content = desktop
        ? Row(
            children: [
              SizedBox(width: 72, child: Text(_date(movement.bookingDate))),
              Expanded(flex: 4, child: _MovementIdentity(movement: movement)),
              SizedBox(width: 104, child: VbMoneyText(movement.amountClp)),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: explanation,
              ),
              SizedBox(
                width: 142,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [status, action],
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(_date(movement.bookingDate),
                      style: theme.textTheme.labelSmall),
                  const Spacer(),
                  VbMoneyText(movement.amountClp),
                ],
              ),
              const SizedBox(height: 8),
              _MovementIdentity(movement: movement),
              const SizedBox(height: 12),
              explanation,
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [status, action],
              ),
            ],
          );
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: selected ? theme.colorScheme.secondaryContainer : null,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: content,
      ),
    );
  }

  static String _date(BankCivilDate? date) {
    if (date == null) return 'Sin fecha';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}';
  }
}

class _ResolutionStatus extends StatelessWidget {
  const _ResolutionStatus({required this.row});

  final BankReconciliationRowDraft row;

  @override
  Widget build(BuildContext context) {
    final settled = row.settled;
    if (settled != null) {
      return VbStatusBadge(
        label: settled.excluded ? 'Ya excluido' : 'Ya conciliado',
        tone: VbStatusTone.neutral,
        dense: true,
      );
    }
    final (label, tone) = switch (row.effectiveResolution.action) {
      BankReconciliationActionKind.associateExisting when row.isResolved => (
          'Asociada',
          VbStatusTone.success
        ),
      BankReconciliationActionKind.createExpense when row.isResolved => (
          'Gasto listo',
          VbStatusTone.success
        ),
      BankReconciliationActionKind.classifyAccount when row.isResolved => (
          'Asiento listo',
          VbStatusTone.success
        ),
      BankReconciliationActionKind.dismiss when row.isResolved => (
          'Excluida',
          VbStatusTone.neutral
        ),
      BankReconciliationActionKind.payPayroll when row.isResolved => (
          'Sueldo listo',
          VbStatusTone.success
        ),
      BankReconciliationActionKind.split when row.isResolved => (
          'División lista',
          VbStatusTone.success
        ),
      _ => ('Pendiente', VbStatusTone.warning),
    };
    return VbStatusBadge(label: label, tone: tone, dense: true);
  }
}

class _MovementIdentity extends StatelessWidget {
  const _MovementIdentity({required this.movement});

  final BankStatementMovement movement;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(bankDisplayTitle(movement.description),
            maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            VbStatusBadge(
              label: movement.direction == BankMovementDirection.credit
                  ? 'Abono'
                  : movement.direction == BankMovementDirection.debit
                      ? 'Cargo'
                      : 'Dirección incierta',
              tone: movement.direction == BankMovementDirection.unknown
                  ? VbStatusTone.warning
                  : VbStatusTone.neutral,
              dense: true,
            ),
            if (!movement.isComplete)
              const VbStatusBadge(
                label: 'Lectura incompleta',
                tone: VbStatusTone.warning,
                dense: true,
              ),
          ],
        ),
      ],
    );
  }
}

class _ProposalSummary extends StatelessWidget {
  const _ProposalSummary({required this.proposal, required this.row});

  final BankReconciliationProposal? proposal;
  final BankReconciliationRowDraft row;

  @override
  Widget build(BuildContext context) {
    final value = proposal;
    final suggestion = row.suggestion;
    final settled = row.settled;
    if (settled != null) {
      return Text(
        settled.summary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final ai = row.aiAnalysis;
    if (value == null && ai != null && !row.isResolved) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VbStatusBadge(
            label: ai.hasProposal ? 'IA propone' : 'IA pregunta',
            tone: VbStatusTone.info,
            dense: true,
          ),
          const SizedBox(height: 4),
          Text(
            ai.question ?? ai.explanation,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    }
    if (value == null && suggestion != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              VbStatusBadge(
                label: suggestion.resolution == null
                    ? 'Por registrar'
                    : 'Sugerencia',
                tone: VbStatusTone.info,
                dense: true,
              ),
              Text(
                suggestion.title,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            <String>[
              ...suggestion.reasons,
              if (suggestion.followUp != null) suggestion.followUp!,
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    }
    if (value == null) {
      return Text('Sin operación existente candidata',
          style: Theme.of(context).textTheme.bodySmall);
    }
    final processor = _isProcessorEstimate(value.matchKind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            VbStatusBadge(
              label: processor
                  ? 'Estimado · revisar'
                  : value.isSelectedByDefault
                      ? 'Directo incluido'
                      : 'Propuesta',
              tone: processor
                  ? VbStatusTone.info
                  : value.isSelectedByDefault
                      ? VbStatusTone.success
                      : VbStatusTone.warning,
              dense: true,
            ),
            Text(
              processor
                  ? '${value.allocations.length} ventas con tarjeta'
                  : value.allocations
                      .map((allocation) => allocation.candidate.label)
                      .join(' + '),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value.reasons.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ResolutionEmptyState extends StatelessWidget {
  const _ResolutionEmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.rule_folder_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'Elige un movimiento para resolverlo',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              'Podrás vincularlo, registrar el gasto, clasificarlo o excluirlo con una razón.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolutionPanel extends StatelessWidget {
  const _ResolutionPanel({
    super.key,
    required this.row,
    required this.draft,
    required this.options,
    required this.loadingOptions,
    required this.enabled,
    required this.compact,
    required this.onBack,
    required this.onAction,
    required this.onResolutionChanged,
    required this.onProposalSelected,
    required this.onCandidateSelected,
    required this.onCandidateRemoved,
    required this.onApplySuggestion,
    this.question,
    this.review,
    this.onUndo,
    this.aiBusy = false,
    this.aiRunning = false,
    this.onUseAi,
    this.onAnalyzeAi,
    this.onAnswerAi,
    this.onTeach,
    this.teaching = false,
  });

  final BankReconciliationRowDraft row;
  final BankReconciliationPreparedDraft draft;
  final BankReconciliationWorkspaceOptions? options;

  /// The AI is reading this movement.
  final bool aiBusy;

  /// An analysis is running, of this movement or of the pending ones.
  final bool aiRunning;
  final VoidCallback? onUseAi;

  /// Asks the AI about this movement alone: one it has not read, such as a
  /// card deposit the bulk analysis leaves out.
  final VoidCallback? onAnalyzeAi;
  final ValueChanged<String>? onAnswerAi;

  /// Keeps this decision as the company's rule for the line's words.
  final VoidCallback? onTeach;
  final bool teaching;
  final bool loadingOptions;
  final bool enabled;
  final bool compact;
  final VoidCallback? onBack;
  final ValueChanged<BankReconciliationActionKind> onAction;
  final ValueChanged<BankReconciliationResolutionDraft> onResolutionChanged;
  final ValueChanged<String> onProposalSelected;
  final ValueChanged<BankReconciliationCandidate> onCandidateSelected;
  final ValueChanged<String> onCandidateRemoved;
  final VoidCallback onApplySuggestion;
  final Widget? question;
  final BankRowStatus? review;
  final VoidCallback? onUndo;

  /// A line a company rule decided, still the way the rule says.
  static bool _decidedByRule(BankReconciliationRowDraft row) {
    final suggestion = row.suggestion;
    final resolution = row.effectiveResolution;
    return suggestion?.ruleId != null &&
        resolution.action == suggestion!.resolution?.action &&
        resolution.accountId == suggestion.resolution?.accountId;
  }

  @override
  Widget build(BuildContext context) {
    final movement = row.movement;
    final settled = row.settled;
    return Material(
      key: const ValueKey('bank-reconciliation-resolution-workspace'),
      color: Theme.of(context).colorScheme.surface,
      child: SingleChildScrollView(
        key: const PageStorageKey('bank-reconciliation-resolution-scroll'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact && onBack != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('bank-reconciliation-resolution-back'),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Volver a movimientos'),
                ),
              ),
            if (question != null) ...[
              question!,
              const Divider(height: 24),
            ] else ...[
              Text(
                'Resolver movimiento',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                bankDisplayTitle(movement.description),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  VbStatusBadge(
                    label: movement.direction == BankMovementDirection.credit
                        ? 'Abono'
                        : 'Cargo',
                    tone: VbStatusTone.neutral,
                  ),
                  const Spacer(),
                  VbMoneyText(movement.amountClp),
                ],
              ),
              const Divider(height: 32),
            ],
            if (review != null && (review!.undone || review!.automatic)) ...[
              _ReviewEvidence(status: review!),
              const SizedBox(height: 12),
            ],
            if (review?.canUndo == true && compact)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.tonal(
                  key: ValueKey(
                      'bank-reconciliation-undo-${movement.sourceRowId}'),
                  onPressed: enabled ? onUndo : null,
                  child: const Text('Deshacer'),
                ),
              ),
            if (settled != null)
              VbNotice(
                title: settled.sameStatement
                    ? 'Ya se aplicó en esta cartola'
                    : 'Ya está conciliado en otra cartola',
                body: '${settled.summary}.'
                    '${settled.decidedOn == null ? '' : ' Aplicado el ${_dayMonth(settled.decidedOn!)}.'}',
                tone: VbNoticeTone.info,
              )
            else ...[
              if (row.aiAnalysis != null) ...[
                _AiAnalysisPanel(
                  key: ValueKey(
                    'bank-reconciliation-ai-${movement.sourceRowId}-'
                    '${row.aiAnalysis!.answer ?? ''}',
                  ),
                  analysis: row.aiAnalysis!,
                  movement: movement,
                  options: options,
                  enabled: enabled,
                  busy: aiBusy,
                  onUse: onUseAi,
                  onAnswer: onAnswerAi,
                ),
                const SizedBox(height: 20),
              ],
              if (row.suggestion != null && row.selectedProposal == null) ...[
                _SuggestionPanel(
                  suggestion: row.suggestion!,
                  applied: _suggestionApplied(row),
                  enabled: enabled,
                  onApply: onApplySuggestion,
                ),
                const SizedBox(height: 20),
              ],
              if (row.aiAnalysis == null &&
                  !row.isResolved &&
                  onAnalyzeAi != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey(
                      'bank-reconciliation-ai-ask-${movement.sourceRowId}',
                    ),
                    onPressed: enabled && !aiRunning ? onAnalyzeAi : null,
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(
                      aiBusy ? 'Analizando con IA…' : 'Analizar con IA',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(question == null ? 'Acción' : 'Resolver a mano',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              _ActionChooser(
                // The question waits for an answer: nothing is chosen yet.
                value: question != null &&
                        row.effectiveResolution.action ==
                            BankReconciliationActionKind.pending
                    ? null
                    : row.effectiveResolution.action,
                movement: movement,
                payrollAvailable: row.suggestion?.resolution?.action ==
                    BankReconciliationActionKind.payPayroll,
                enabled: enabled,
                onChanged: onAction,
              ),
              const SizedBox(height: 20),
              if (loadingOptions)
                const BrandedLoading(
                  size: 48,
                  message: 'Cargando opciones contables…',
                )
              else
                switch (row.effectiveResolution.action) {
                  BankReconciliationActionKind.associateExisting =>
                    _ExistingOperationEditor(
                      row: row,
                      draft: draft,
                      options: options,
                      enabled: enabled,
                      onProposalSelected: onProposalSelected,
                      onCandidateSelected: onCandidateSelected,
                      onCandidateRemoved: onCandidateRemoved,
                      onResolutionChanged: onResolutionChanged,
                    ),
                  BankReconciliationActionKind.createExpense => _ExpenseEditor(
                      row: row,
                      options: options,
                      enabled: enabled,
                      onChanged: onResolutionChanged,
                    ),
                  BankReconciliationActionKind.classifyAccount =>
                    _JournalEditor(
                      row: row,
                      options: options,
                      enabled: enabled,
                      onChanged: onResolutionChanged,
                    ),
                  BankReconciliationActionKind.dismiss => _DismissEditor(
                      resolution: row.effectiveResolution,
                      enabled: enabled,
                      onChanged: onResolutionChanged,
                    ),
                  BankReconciliationActionKind.split => _SplitEditor(
                      row: row,
                      options: options,
                      enabled: enabled,
                      onChanged: onResolutionChanged,
                    ),
                  BankReconciliationActionKind.payPayroll =>
                    _PayrollPaymentSummary(
                      payroll: row.effectiveResolution.payroll,
                      movement: movement,
                    ),
                  BankReconciliationActionKind.pending when question != null =>
                    const SizedBox.shrink(),
                  BankReconciliationActionKind.pending => const VbNotice(
                      title: 'Quedará pendiente',
                      body:
                          'Sin asiento ni conciliación hasta la próxima revisión.',
                      tone: VbNoticeTone.info,
                    ),
                },
              if (onTeach != null &&
                  row.isResolved &&
                  BankStatementRuleText.canTeach(movement) &&
                  !_decidedByRule(row) &&
                  (row.effectiveResolution.action ==
                          BankReconciliationActionKind.classifyAccount ||
                      row.effectiveResolution.action ==
                          BankReconciliationActionKind.createExpense)) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey(
                      'bank-reconciliation-teach-${movement.sourceRowId}',
                    ),
                    onPressed: enabled && !teaching ? onTeach : null,
                    icon: const Icon(Icons.school_outlined),
                    label: Text(
                      teaching
                          ? 'Guardando regla…'
                          : 'Usar siempre para «${BankStatementRuleText.patternOf(movement)}»',
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

bool _suggestionApplied(BankReconciliationRowDraft row) {
  final suggested = row.suggestion?.resolution;
  final current = row.effectiveResolution;
  final proposalId = row.suggestion?.proposalId;
  return suggested != null &&
      current.action == suggested.action &&
      current.accountId == suggested.accountId &&
      current.paymentMethodId == suggested.paymentMethodId &&
      current.reason == suggested.reason &&
      current.payroll?.lineId == suggested.payroll?.lineId &&
      (proposalId == null || row.selectedProposalId == proposalId);
}

/// What the ERP proposes for a movement no existing operation explains.
class _SuggestionPanel extends StatelessWidget {
  const _SuggestionPanel({
    required this.suggestion,
    required this.applied,
    required this.enabled,
    required this.onApply,
  });

  final BankReconciliationSuggestion suggestion;
  final bool applied;
  final bool enabled;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final body = <String>[
      ...suggestion.reasons,
      if (suggestion.followUp != null) suggestion.followUp!,
    ].join('. ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VbNotice(
          title: suggestion.resolution == null
              ? 'Por registrar: ${suggestion.title}'
              : 'Sugerencia: ${suggestion.title}',
          body: body,
          tone: VbNoticeTone.info,
        ),
        if (suggestion.resolution != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const ValueKey('bank-reconciliation-use-suggestion'),
              onPressed: enabled && !applied ? onApply : null,
              icon: Icon(applied ? Icons.check : Icons.auto_fix_high_outlined),
              label: Text(applied ? 'Sugerencia aplicada' : 'Usar sugerencia'),
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionChooser extends StatelessWidget {
  const _ActionChooser({
    required this.value,
    required this.movement,
    required this.payrollAvailable,
    required this.enabled,
    required this.onChanged,
  });

  final BankReconciliationActionKind? value;
  final BankStatementMovement movement;

  /// Nómina owes a salary this transfer pays.
  final bool payrollAvailable;
  final bool enabled;
  final ValueChanged<BankReconciliationActionKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = <(BankReconciliationActionKind, IconData, String)>[
      (
        BankReconciliationActionKind.associateExisting,
        Icons.link,
        'Vincular operación',
      ),
      if (payrollAvailable && movement.direction == BankMovementDirection.debit)
        (
          BankReconciliationActionKind.payPayroll,
          Icons.payments_outlined,
          'Pagar sueldo',
        ),
      if (movement.direction == BankMovementDirection.debit)
        (
          BankReconciliationActionKind.createExpense,
          Icons.receipt_long_outlined,
          'Crear gasto',
        ),
      (
        BankReconciliationActionKind.classifyAccount,
        Icons.account_tree_outlined,
        'Clasificar cuenta',
      ),
      (
        BankReconciliationActionKind.split,
        Icons.call_split,
        'Dividir',
      ),
      (
        BankReconciliationActionKind.dismiss,
        Icons.block_outlined,
        'Excluir',
      ),
      (
        BankReconciliationActionKind.pending,
        Icons.schedule_outlined,
        'Dejar pendiente',
      ),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final choice in choices)
          if (value == choice.$1)
            FilledButton.tonalIcon(
              key: ValueKey('bank-reconciliation-action-${choice.$1.name}'),
              onPressed: enabled ? () => onChanged(choice.$1) : null,
              icon: Icon(choice.$2),
              label: Text(choice.$3),
            )
          else
            OutlinedButton.icon(
              key: ValueKey('bank-reconciliation-action-${choice.$1.name}'),
              onPressed: enabled ? () => onChanged(choice.$1) : null,
              icon: Icon(choice.$2),
              label: Text(choice.$3),
            ),
      ],
    );
  }
}

class _ExistingOperationEditor extends StatelessWidget {
  const _ExistingOperationEditor({
    required this.row,
    required this.draft,
    required this.options,
    required this.enabled,
    required this.onProposalSelected,
    required this.onCandidateSelected,
    required this.onCandidateRemoved,
    required this.onResolutionChanged,
  });

  final BankReconciliationRowDraft row;
  final BankReconciliationPreparedDraft draft;
  final BankReconciliationWorkspaceOptions? options;
  final bool enabled;
  final ValueChanged<String> onProposalSelected;
  final ValueChanged<BankReconciliationCandidate> onCandidateSelected;
  final ValueChanged<String> onCandidateRemoved;

  /// Where what the chosen operations leave of the movement is booked.
  final ValueChanged<BankReconciliationResolutionDraft> onResolutionChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final used = <String>{
      for (final other in draft.rows)
        if (other.movement.sourceRowId != row.movement.sourceRowId)
          for (final allocation in other.selectedProposal?.allocations ??
              const <BankReconciliationAllocationDraft>[])
            allocation.candidate.identity,
    };
    final selected = row.selectedProposal;
    final manual = selected?.matchKind == BankReconciliationMatchKind.manual
        ? selected
        : null;
    final resolution = row.effectiveResolution;
    final remainder = row.associationRemainderClp;
    final chosen = <String>{
      for (final allocation
          in manual?.allocations ?? const <BankReconciliationAllocationDraft>[])
        allocation.candidate.identity,
    };
    final candidates = draft.candidateCatalog
        .where((candidate) =>
            candidate.direction == row.movement.direction &&
            !used.contains(candidate.identity) &&
            !chosen.contains(candidate.identity))
        .toList(growable: false);
    final suggested = row.proposals
        .where((proposal) =>
            proposal.matchKind != BankReconciliationMatchKind.manual)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Operaciones sugeridas', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (suggested.isEmpty)
          const VbNotice(
            title: 'No encontramos un calce directo',
            body:
                'Busca cualquier operación compatible del ERP o usa otra acción contable.',
            tone: VbNoticeTone.info,
          )
        else
          for (final proposal in suggested)
            _ProposalChoice(
              proposal: proposal,
              selected: BankReconciliationRowDraft.proposalIdentity(proposal) ==
                  row.selectedProposalId,
              enabled: enabled,
              onSelected: () => onProposalSelected(
                BankReconciliationRowDraft.proposalIdentity(proposal),
              ),
            ),
        const SizedBox(height: 16),
        if (manual != null) ...[
          Text('Elegidas por ti', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final allocation in manual.allocations)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(allocation.candidate.label),
                      Text(
                        '${allocation.candidate.occurredOn} · '
                        '${_money(allocation.candidate.amountClp)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey(
                    'bank-reconciliation-manual-remove-'
                    '${allocation.candidate.identity}',
                  ),
                  tooltip: 'Quitar',
                  onPressed: enabled
                      ? () => onCandidateRemoved(allocation.candidate.identity)
                      : null,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          const SizedBox(height: 8),
          _ManualTotal(
            proposal: manual,
            movement: row.movement,
            remainderAccount:
                row.isResolved ? options?.account(resolution.accountId) : null,
          ),
          const SizedBox(height: 16),
          if (remainder != null) ...[
            Text(
              'Registrar los ${_money(remainder)} que faltan',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Si la transferencia pagó estas operaciones y algo más que '
              'nadie registró, la diferencia queda en una cuenta.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            VbSearchableSelect<String>(
              key: ValueKey(
                'bank-reconciliation-remainder-account-'
                '${row.movement.sourceRowId}',
              ),
              value: resolution.accountId,
              options: [
                for (final account in options?.accounts ??
                    const <BankReconciliationLedgerAccountOption>[])
                  VbSearchableSelectOption<String>(
                    value: account.accountId,
                    label: account.label,
                    context: account.type,
                    searchText: account.category,
                  ),
              ],
              onChanged: enabled
                  ? (value) => onResolutionChanged(
                        resolution.copyWith(
                          accountId: value,
                          clearAccount: value == null,
                        ),
                      )
                  : null,
              sheetTitle: 'Cuenta de la diferencia',
              label: 'Cuenta de la diferencia',
              placeholder: 'Ingreso, gasto, préstamo…',
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ValueKey(
                'bank-reconciliation-remainder-description-'
                '${row.movement.sourceRowId}',
              ),
              initialValue: resolution.description,
              enabled: enabled,
              decoration: const InputDecoration(
                labelText: 'Qué fue la diferencia',
              ),
              onChanged: (value) =>
                  onResolutionChanged(resolution.copyWith(description: value)),
            ),
            const SizedBox(height: 16),
          ],
        ],
        VbSearchableSelect<String>(
          key: ValueKey(
            'bank-reconciliation-existing-search-${row.movement.sourceRowId}',
          ),
          value: null,
          options: [
            for (final candidate in candidates)
              VbSearchableSelectOption<String>(
                value: candidate.identity,
                label: candidate.label,
                context:
                    '${candidate.occurredOn} · ${_money(candidate.amountClp)}',
                searchText:
                    '${candidate.counterparty ?? ''} ${candidate.reference ?? ''}',
              ),
          ],
          onChanged: enabled
              ? (identity) {
                  if (identity == null) return;
                  final candidate = candidates
                      .where((item) => item.identity == identity)
                      .firstOrNull;
                  if (candidate != null) onCandidateSelected(candidate);
                }
              : null,
          sheetTitle: 'Buscar operación existente',
          label: manual == null
              ? 'Buscar otra operación del ERP'
              : 'Agregar otra operación',
          placeholder: 'Venta, compra, gasto, pago o asiento…',
          searchHint: 'Buscar por persona, documento o monto…',
        ),
        const SizedBox(height: 16),
        VbNotice(
          title: 'Efecto contable',
          body: remainder == null
              ? 'Vincula evidencia bancaria a una o varias operaciones que ya existen. No crea ni repite pagos ni asientos.'
              : 'Vincula las operaciones elegidas por sus montos y genera un asiento contabilizado por los ${_money(remainder)} que faltan: '
                  '${row.movement.direction == BankMovementDirection.credit ? 'Debe banco / Haber ${options?.account(resolution.accountId)?.label ?? 'cuenta elegida'}' : 'Debe ${options?.account(resolution.accountId)?.label ?? 'cuenta elegida'} / Haber banco'}.',
          tone: VbNoticeTone.info,
        ),
      ],
    );
  }
}

/// Whether the operations chosen by hand add up to the movement.
class _ManualTotal extends StatelessWidget {
  const _ManualTotal({
    required this.proposal,
    required this.movement,
    this.remainderAccount,
  });

  final BankReconciliationProposal proposal;
  final BankStatementMovement movement;

  /// The account that takes what the operations leave, once it is booked.
  final BankReconciliationLedgerAccountOption? remainderAccount;

  @override
  Widget build(BuildContext context) {
    final amount = movement.amountClp ?? 0;
    final total = proposal.targetTotalClp;
    final difference = amount - total;
    final balanced =
        difference.abs() <= BankReconciliationProposal.manualToleranceClp;
    final account = remainderAccount;
    if (!balanced && difference > 0 && account != null) {
      return VbNotice(
        key: const ValueKey('bank-reconciliation-manual-total'),
        title: 'Faltan ${_money(difference)}: quedan en ${account.label}',
        body: 'Operaciones: ${_money(total)} · Diferencia: '
            '${_money(difference)} · Movimiento: ${_money(amount)}.',
        tone: VbNoticeTone.success,
      );
    }
    return VbNotice(
      key: const ValueKey('bank-reconciliation-manual-total'),
      title: difference == 0
          ? 'Suman lo mismo que el movimiento'
          : balanced
              ? 'Suman el movimiento con ${_money(difference.abs())} de diferencia'
              : difference > 0
                  ? 'Faltan ${_money(difference)}'
                  : 'Sobran ${_money(-difference)}',
      body: 'Operaciones: ${_money(total)} · Movimiento: ${_money(amount)}.'
          '${balanced ? '' : difference > 0 ? ' Una transferencia puede pagar varias operaciones: agrega las que faltan, o registra la diferencia en una cuenta.' : ' Una transferencia puede pagar varias operaciones: quita las que sobran.'}',
      tone: balanced ? VbNoticeTone.success : VbNoticeTone.warning,
    );
  }
}

class _ProposalChoice extends StatelessWidget {
  const _ProposalChoice({
    required this.proposal,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final BankReconciliationProposal proposal;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final processor = _isProcessorEstimate(proposal.matchKind);
    final theme = Theme.of(context);
    return Card(
      key: ValueKey(
        'bank-reconciliation-proposal-${BankReconciliationRowDraft.proposalIdentity(proposal)}',
      ),
      elevation: 0,
      color: selected ? theme.colorScheme.secondaryContainer : null,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: enabled ? onSelected : null,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      processor
                          ? '${proposal.allocations.length} ventas del recaudador estimadas'
                          : proposal.allocations.first.candidate.label,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    if (processor) ...[
                      Text(
                        'Bruto ${_money(proposal.estimatedGrossClp)} − depósito '
                        '${_money(proposal.allocatedBankAmountClp)} = '
                        '${_money(proposal.estimatedDifferenceClp)} en comisiones y ajustes',
                      ),
                      const SizedBox(height: 4),
                      for (final allocation in proposal.allocations)
                        Text(
                          '${allocation.candidate.occurredOn} · '
                          '${allocation.candidate.label} · '
                          '${_money(allocation.candidate.amountClp)}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ] else
                      Text(
                        '${proposal.allocations.first.candidate.occurredOn} · '
                        '${_money(proposal.allocations.first.candidate.amountClp)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      proposal.reasons.join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpenseEditor extends StatelessWidget {
  const _ExpenseEditor({
    required this.row,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final BankReconciliationRowDraft row;
  final BankReconciliationWorkspaceOptions? options;
  final bool enabled;
  final ValueChanged<BankReconciliationResolutionDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final resolution = row.effectiveResolution;
    final expenseAccounts = options?.expenseAccounts ?? const [];
    final methods = options?.paymentMethods ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Registrar un gasto pagado',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey(
              'bank-reconciliation-expense-description-${row.movement.sourceRowId}'),
          initialValue: resolution.description,
          enabled: enabled,
          decoration: const InputDecoration(labelText: 'Descripción'),
          onChanged: (value) =>
              onChanged(resolution.copyWith(description: value)),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: resolution.counterparty,
          enabled: enabled,
          decoration:
              const InputDecoration(labelText: 'Proveedor o contraparte'),
          onChanged: (value) =>
              onChanged(resolution.copyWith(counterparty: value)),
        ),
        const SizedBox(height: 12),
        VbSearchableSelect<String>(
          key: ValueKey(
              'bank-reconciliation-expense-account-${row.movement.sourceRowId}'),
          value: resolution.accountId,
          options: [
            for (final account in expenseAccounts)
              VbSearchableSelectOption<String>(
                value: account.accountId,
                label: account.label,
                context: 'Cuenta de gasto',
              ),
          ],
          onChanged: enabled
              ? (value) => onChanged(
                    resolution.copyWith(
                      accountId: value,
                      clearAccount: value == null,
                    ),
                  )
              : null,
          sheetTitle: 'Elegir cuenta de gasto',
          label: 'Cuenta de gasto o costo',
          placeholder: 'Elegir cuenta…',
        ),
        const SizedBox(height: 12),
        VbSearchableSelect<String>(
          key: ValueKey(
              'bank-reconciliation-expense-method-${row.movement.sourceRowId}'),
          value: resolution.paymentMethodId,
          options: [
            for (final method in methods)
              VbSearchableSelectOption<String>(
                value: method.paymentMethodId,
                label: method.name,
                context: 'Sale de la cuenta bancaria seleccionada',
                searchText: method.code,
              ),
          ],
          onChanged: enabled
              ? (value) => onChanged(
                    resolution.copyWith(
                      paymentMethodId: value,
                      clearPaymentMethod: value == null,
                    ),
                  )
              : null,
          sheetTitle: 'Elegir medio de pago',
          label: 'Medio de pago bancario',
          placeholder: 'Elegir medio…',
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: resolution.reference,
          enabled: enabled,
          decoration: const InputDecoration(labelText: 'Referencia opcional'),
          onChanged: (value) =>
              onChanged(resolution.copyWith(reference: value)),
        ),
        const SizedBox(height: 16),
        const VbNotice(
          title: 'Efecto contable',
          body:
              'Crea un gasto pagado y contabilizado en la fecha de la cartola: Debe gasto o costo / Haber banco. El movimiento queda vinculado al gasto nuevo.',
          tone: VbNoticeTone.info,
        ),
      ],
    );
  }
}

class _JournalEditor extends StatelessWidget {
  const _JournalEditor({
    required this.row,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final BankReconciliationRowDraft row;
  final BankReconciliationWorkspaceOptions? options;
  final bool enabled;
  final ValueChanged<BankReconciliationResolutionDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final resolution = row.effectiveResolution;
    final accounts = options?.accounts ?? const [];
    final selectedAccount = accounts
        .where((account) => account.accountId == resolution.accountId)
        .firstOrNull;
    final isCredit = row.movement.direction == BankMovementDirection.credit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Clasificar en el libro contable',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        VbSearchableSelect<String>(
          key: ValueKey(
              'bank-reconciliation-journal-account-${row.movement.sourceRowId}'),
          value: resolution.accountId,
          options: [
            for (final account in accounts)
              VbSearchableSelectOption<String>(
                value: account.accountId,
                label: account.label,
                context: account.type,
                searchText: account.category,
              ),
          ],
          onChanged: enabled
              ? (value) => onChanged(
                    resolution.copyWith(
                      accountId: value,
                      clearAccount: value == null,
                    ),
                  )
              : null,
          sheetTitle: 'Elegir contrapartida',
          label: 'Cuenta de contrapartida',
          placeholder: 'Gasto, costo, ingreso, préstamo…',
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey(
              'bank-reconciliation-journal-description-${row.movement.sourceRowId}'),
          initialValue: resolution.description,
          enabled: enabled,
          decoration: const InputDecoration(labelText: 'Glosa contable'),
          onChanged: (value) =>
              onChanged(resolution.copyWith(description: value)),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: resolution.reference,
          enabled: enabled,
          decoration: const InputDecoration(labelText: 'Referencia opcional'),
          onChanged: (value) =>
              onChanged(resolution.copyWith(reference: value)),
        ),
        const SizedBox(height: 16),
        VbNotice(
          title: 'Efecto contable',
          body: isCredit
              ? 'Genera un asiento contabilizado: Debe banco / Haber ${selectedAccount?.label ?? 'cuenta elegida'}. Úsalo para ingresos, aportes, devoluciones o préstamos.'
              : 'Genera un asiento contabilizado: Debe ${selectedAccount?.label ?? 'cuenta elegida'} / Haber banco. Úsalo cuando no corresponde crear un documento de gasto.',
          tone: VbNoticeTone.info,
        ),
      ],
    );
  }
}

/// One movement booked across several accounts: the parts the operator
/// knows (the accountant's fee, the licence) and a last one that takes what
/// is left (the F29).
class _SplitEditor extends StatelessWidget {
  const _SplitEditor({
    required this.row,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  static const _maxParts = 10;

  final BankReconciliationRowDraft row;
  final BankReconciliationWorkspaceOptions? options;
  final bool enabled;
  final ValueChanged<BankReconciliationResolutionDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resolution = row.effectiveResolution;
    final parts = resolution.splitParts;
    final amount = row.movement.amountClp ?? 0;
    final debit = row.movement.direction == BankMovementDirection.debit;
    // Money coming in is never split into an expense account: the kernel
    // books every part on one as an expense, and only a charge pays one.
    final accounts =
        (options?.accounts ?? const <BankReconciliationLedgerAccountOption>[])
            .where((account) => debit || !account.canReceiveExpense)
            .toList(growable: false);
    final suppliers = options?.suppliers ?? const [];
    final methods = options?.paymentMethods ?? const [];
    final id = row.movement.sourceRowId;

    void update(List<BankSplitPartDraft> next) => onChanged(
          resolution.copyWith(
            splitParts: BankSplitPartDraft.withRemainder(next, amount),
          ),
        );
    void replace(int index, BankSplitPartDraft part) => update(
          <BankSplitPartDraft>[
            for (var i = 0; i < parts.length; i++) i == index ? part : parts[i],
          ],
        );

    final expenseParts = parts.where((part) => part.isExpense).length;
    final journalParts = parts.length - expenseParts;
    final effects = <String>[
      if (expenseParts > 0)
        '$expenseParts gasto(s) pagado(s) con su proveedor y cuenta, en la '
            'fecha de la cartola',
      if (journalParts > 0)
        'un asiento contra el banco para '
            '${journalParts == 1 ? 'la otra parte' : 'las otras $journalParts partes'}',
    ].join(' y ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Dividir en varias cuentas', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'Escribe el monto de cada parte que conoces; la última toma lo '
          'que queda del movimiento.',
          style: theme.textTheme.bodySmall,
        ),
        for (var index = 0; index < parts.length; index++) ...[
          const Divider(height: 24),
          Row(
            children: [
              Text('Parte ${index + 1}', style: theme.textTheme.labelLarge),
              const Spacer(),
              if (parts.length > 2)
                IconButton(
                  key: ValueKey('bank-reconciliation-split-remove-$id-$index'),
                  tooltip: 'Quitar parte',
                  onPressed: enabled
                      ? () => update(<BankSplitPartDraft>[
                            for (var i = 0; i < parts.length; i++)
                              if (i != index) parts[i],
                          ])
                      : null,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          const SizedBox(height: 8),
          VbSearchableSelect<String>(
            key: ValueKey('bank-reconciliation-split-account-$id-$index'),
            value: parts[index].accountId,
            options: [
              for (final account in accounts)
                VbSearchableSelectOption<String>(
                  value: account.accountId,
                  label: account.label,
                  context: account.canReceiveExpense && debit
                      ? 'Se registra como gasto pagado'
                      : 'Línea de asiento',
                  searchText: account.category,
                ),
            ],
            onChanged: enabled
                ? (value) {
                    final expense = debit &&
                        (options?.account(value)?.canReceiveExpense ?? false);
                    replace(
                      index,
                      parts[index].copyWith(
                        accountId: value,
                        isExpense: expense,
                        clearSupplier: !expense,
                      ),
                    );
                  }
                : null,
            sheetTitle: 'Elegir cuenta de esta parte',
            label: 'Cuenta',
            placeholder: 'Honorarios, patente, IVA…',
          ),
          if (parts[index].isExpense) ...[
            const SizedBox(height: 12),
            VbSearchableSelect<String>(
              key: ValueKey('bank-reconciliation-split-supplier-$id-$index'),
              value: parts[index].supplierId,
              options: [
                for (final supplier in suppliers)
                  VbSearchableSelectOption<String>(
                    value: supplier.supplierId,
                    label: supplier.name,
                  ),
              ],
              onChanged: enabled
                  ? (value) => replace(
                        index,
                        parts[index].copyWith(
                          supplierId: value,
                          clearSupplier: value == null,
                        ),
                      )
                  : null,
              sheetTitle: 'Elegir proveedor',
              label: 'Proveedor (opcional)',
              placeholder: 'A quién se le pagó…',
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            key: ValueKey(
              'bank-reconciliation-split-description-$id-$index-${parts.length}',
            ),
            initialValue: parts[index].description,
            enabled: enabled,
            decoration: const InputDecoration(labelText: 'Qué fue'),
            onChanged: (value) =>
                replace(index, parts[index].copyWith(description: value)),
          ),
          const SizedBox(height: 12),
          if (index < parts.length - 1)
            TextFormField(
              key: ValueKey(
                'bank-reconciliation-split-amount-$id-$index-${parts.length}',
              ),
              initialValue: parts[index].amountClp?.toString() ?? '',
              enabled: enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Monto',
                prefixText: '\$ ',
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value);
                replace(
                  index,
                  parts[index].copyWith(
                    amountClp: parsed,
                    clearAmount: parsed == null,
                  ),
                );
              },
            )
          else
            Text(
              parts[index].amountClp == null
                  ? 'Las otras partes ya suman el movimiento o más: no queda '
                      'nada para ésta.'
                  : 'Lo que queda: ${_money(parts[index].amountClp)}',
              key: ValueKey('bank-reconciliation-split-rest-$id'),
              style: theme.textTheme.bodyMedium,
            ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: ValueKey('bank-reconciliation-split-add-$id'),
            onPressed: enabled && parts.length < _maxParts
                ? () => update(<BankSplitPartDraft>[
                      ...parts.take(parts.length - 1),
                      const BankSplitPartDraft(),
                      parts.last,
                    ])
                : null,
            icon: const Icon(Icons.add),
            label: const Text('Agregar parte'),
          ),
        ),
        if (expenseParts > 0) ...[
          const SizedBox(height: 12),
          VbSearchableSelect<String>(
            key: ValueKey('bank-reconciliation-split-method-$id'),
            value: resolution.paymentMethodId,
            options: [
              for (final method in methods)
                VbSearchableSelectOption<String>(
                  value: method.paymentMethodId,
                  label: method.name,
                  context: 'Sale de la cuenta bancaria seleccionada',
                  searchText: method.code,
                ),
            ],
            onChanged: enabled
                ? (value) => onChanged(
                      resolution.copyWith(
                        paymentMethodId: value,
                        clearPaymentMethod: value == null,
                      ),
                    )
                : null,
            sheetTitle: 'Elegir medio de pago',
            label: 'Medio de pago bancario de los gastos',
            placeholder: 'Elegir medio…',
          ),
        ],
        const SizedBox(height: 16),
        VbNotice(
          title: 'Efecto contable',
          body: 'Crea ${effects.isEmpty ? 'un asiento' : effects}. El '
              'movimiento queda explicado por todas las partes.',
          tone: VbNoticeTone.info,
        ),
      ],
    );
  }
}

/// What applying a [BankReconciliationActionKind.payPayroll] row does.
class _PayrollPaymentSummary extends StatelessWidget {
  const _PayrollPaymentSummary({
    required this.payroll,
    required this.movement,
  });

  final BankPayrollPaymentDraft? payroll;
  final BankStatementMovement movement;

  @override
  Widget build(BuildContext context) {
    final payroll = this.payroll;
    if (payroll == null) {
      return const VbNotice(
        title: 'Ningún sueldo de Nómina calza con esta transferencia',
        body: 'Elige otra acción o registra el pago en Nómina.',
        tone: VbNoticeTone.warning,
      );
    }
    final date = movement.bookingDate;
    final day = date == null
        ? ''
        : ' el ${date.day.toString().padLeft(2, '0')}/'
            '${date.month.toString().padLeft(2, '0')}';
    final owedAfter = payroll.owedAfterClp;
    return VbNotice(
      key: const ValueKey('bank-reconciliation-payroll-summary'),
      title: 'Se paga en Nómina al aplicar',
      body: <String>[
        '${payroll.employeeName} · ${payroll.voucherNumber} '
            '${payroll.periodLabel}: ${_money(payroll.amountClp)} desde esta '
            'cuenta$day.',
        for (final use in payroll.advances)
          'Descuenta el anticipo del '
              '${use.advance.paidOn.day.toString().padLeft(2, '0')}/'
              '${use.advance.paidOn.month.toString().padLeft(2, '0')}: '
              '${_money(use.amountClp)}.',
        if (payroll.confirmDraft)
          'La semana está en borrador: se confirma antes de pagar.',
        if (owedAfter > 0) 'Nómina le seguirá debiendo ${_money(owedAfter)}.',
        'La transferencia queda asociada a ese pago.',
      ].join(' '),
      tone: VbNoticeTone.info,
    );
  }
}

class _DismissEditor extends StatelessWidget {
  const _DismissEditor({
    required this.resolution,
    required this.enabled,
    required this.onChanged,
  });

  final BankReconciliationResolutionDraft resolution;
  final bool enabled;
  final ValueChanged<BankReconciliationResolutionDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const ValueKey('bank-reconciliation-dismiss-reason'),
          initialValue: resolution.reason,
          enabled: enabled,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Motivo obligatorio',
            helperText: 'Ej.: movimiento duplicado en la cartola.',
          ),
          onChanged: (value) => onChanged(resolution.copyWith(reason: value)),
        ),
        const SizedBox(height: 16),
        const VbNotice(
          title: 'No se contabiliza ni se concilia',
          body:
              'El movimiento queda excluido con esta justificación. No se crea gasto, pago ni asiento.',
          tone: VbNoticeTone.warning,
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.draft,
    required this.busy,
    required this.applied,
    required this.onSave,
    required this.onReplace,
    this.replaces = true,
    this.draftSave = _DraftSave.none,
  });

  final BankReconciliationPreparedDraft draft;
  final bool busy;
  final bool applied;
  final VoidCallback onSave;
  final VoidCallback? onReplace;
  final bool replaces;
  final _DraftSave draftSave;

  /// What the operator needs to know about his undecided work.
  String? get _draftLabel => switch (draftSave) {
        _DraftSave.none => null,
        _DraftSave.pending || _DraftSave.saving => 'Guardando borrador…',
        _DraftSave.saved => 'Borrador guardado',
        _DraftSave.failed => 'Borrador sin guardar',
        _DraftSave.conflict => 'Borrador guardado en otra pantalla',
      };

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 600;
            final draftLabel = _draftLabel;
            final summary = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${draft.resolvedCount} de ${draft.openCount} movimientos resueltos · '
                  '${draft.pendingCount} '
                  '${draft.pendingCount == 1 ? 'queda pendiente' : 'quedan pendientes'}'
                  '${switch (draft.settledCount) {
                    0 => '',
                    1 => ' · 1 ya conciliado',
                    final count => ' · $count ya conciliados',
                  }}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (draftLabel != null)
                  Text(
                    draftLabel,
                    key: const ValueKey('bank-reconciliation-draft-state'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: draftSave == _DraftSave.failed ||
                                  draftSave == _DraftSave.conflict
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
              ],
            );
            final replaceButton = OutlinedButton(
              onPressed: onReplace,
              child: Text(
                draft.sources.length > 1
                    ? 'Cambiar cartolas'
                    : 'Cambiar cartola',
              ),
            );
            final saveButton = FilledButton.icon(
              key: const ValueKey('bank-reconciliation-save'),
              onPressed:
                  busy || applied || draft.resolvedCount == 0 ? null : onSave,
              icon: Icon(applied ? Icons.check : Icons.account_balance),
              label: Text(applied
                  ? 'Decisiones aplicadas'
                  : busy
                      ? 'Aplicando…'
                      : 'Aplicar ${draft.resolvedCount} decisiones'),
            );
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summary,
                        const SizedBox(height: 8),
                        saveButton,
                        if (replaces) ...[
                          const SizedBox(height: 8),
                          replaceButton,
                        ],
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: summary),
                        const SizedBox(width: 8),
                        if (replaces) ...[
                          replaceButton,
                          const SizedBox(width: 8),
                        ],
                        saveButton,
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

String _money(int? value) {
  if (value == null) return '—';
  final digits = value.abs().toString().replaceAllMapped(
        RegExp(r'(?<=\d)(?=(\d{3})+$)'),
        (_) => '.',
      );
  return '${value < 0 ? '-' : ''}\$$digits';
}
