import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../shared/models/current_user_profile.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../crm/services/customer_service.dart';
import '../../inventory/services/inventory_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../../sales/services/sales_service.dart';
import '../../tasks/services/task_service.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../config/ai_assistant_runtime_config.dart';
import '../models/ai_agent_gateway_contracts.dart';
import '../models/ai_assistant_destination.dart';
import '../models/ai_assistant_session_state.dart';
import '../models/ai_agent_tool.dart';
import 'ai_agent_gateway_client.dart';
import 'gateway_ai_assistant_turn_engine.dart';
import 'ai_assistant_turn_engine.dart';
import 'ai_service.dart';

/// Domain services one assistant turn needs. The panel collects them from the
/// widget tree; the session service stays the only sequencer.
@immutable
class AIAssistantTurnServices {
  const AIAssistantTurnServices({
    this.customerService,
    this.inventoryService,
    this.bikeshopService,
    this.purchaseService,
    this.salesService,
    this.taskService,
  });

  final CustomerService? customerService;
  final InventoryService? inventoryService;
  final BikeshopService? bikeshopService;
  final PurchaseService? purchaseService;
  final SalesService? salesService;
  final TaskService? taskService;
}

const String _greetingText =
    'Hola! Soy tu asistente de taller. Puedo decirte qué necesita atención hoy '
    'o ayudarte a organizar el trabajo para mañana —entregas del taller y '
    'tareas pendientes—, buscar productos en el inventario y resumir los '
    'trabajos. ¿Qué necesitas?';

const String _untrustedJobsNotice =
    'No pude usar los trabajos que tienes en pantalla: no puedo confirmar que '
    'pertenezcan a este taller, así que los dejé fuera de esta respuesta. Esto '
    'no significa que no haya trabajos.';

const int _maxUserMessageBytes = 8 * 1024;
const int _maxTranscriptEntries = 120;
const int _maxTranscriptBytes = 256 * 1024;
const String _oversizedMessageNotice =
    'Ese mensaje es demasiado largo para procesarlo de forma segura. Divídelo '
    'en partes más pequeñas (máximo 8 KB por mensaje).';
const String _approvalFailureNotice =
    'No pude confirmar este cambio. Puedes intentarlo nuevamente; el asistente '
    'reutilizará la misma operación si el resultado anterior quedó incierto.';

/// Owns the assistant session: the visible transcript, the authority it is
/// bound to, the generation that invalidates in-flight turns, and the engine.
///
/// It exists because the transcript used to live in the panel's widget state
/// while the model history lived in the engine. The two diverged: closing the
/// panel emptied what the operator saw while the model kept answering from the
/// previous search. One owner removes that class of defect by construction.
class AIAssistantSessionService extends ChangeNotifier {
  AIAssistantSessionService({
    AIAssistantTurnEngine Function()? engineFactory,
  }) : _engineFactory = engineFactory ?? _defaultEngineFactory;

  static AIAssistantTurnEngine _defaultEngineFactory() {
    return buildEngineForRuntime(
      gatewayEnabled: AIAssistantRuntimeConfig.serverGatewayEnabled,
    );
  }

  /// One runtime is selected when an authority first sends a turn. There is no
  /// per-turn fallback: replaying a request in another runtime can duplicate a
  /// future write and would split the canonical conversation.
  @visibleForTesting
  static AIAssistantTurnEngine buildEngineForRuntime({
    required bool gatewayEnabled,
    AIAssistantTurnEngine Function()? gatewayFactory,
    AIAssistantTurnEngine Function()? legacyFactory,
  }) {
    if (gatewayEnabled) {
      return (gatewayFactory ?? () => GatewayAIAssistantTurnEngine())();
    }
    if (legacyFactory != null) return legacyFactory();
    final engine = AIAssistantService();
    engine.initialize();
    return engine;
  }

  final AIAssistantTurnEngine Function() _engineFactory;
  final AuthorityCacheScope _scope = AuthorityCacheScope();

  AIAssistantTurnEngine? _engine;
  String? _requestedUserId;
  int _resolutionToken = 0;
  AIAssistantCapabilityFingerprint _capabilities =
      AIAssistantCapabilityFingerprint.none;
  String _authorityRole = 'unknown';
  Set<String> _authorityPermissions = const <String>{};
  AIAssistantSessionStatus _status = AIAssistantSessionStatus.signedOut;
  bool _isSending = false;
  String? _approvalInFlightId;
  AIAssistantApprovalDecision? _approvalDecisionInFlight;
  final Map<String, String> _approvalErrors = <String, String>{};
  final List<AIAssistantTranscriptEntry> _transcript =
      <AIAssistantTranscriptEntry>[];

  AIAssistantSessionStatus get status => _status;

  /// The transcript the operator sees. Empty for every state but [ready], so
  /// nothing a previous authority produced survives a scope change or an
  /// unresolved window.
  List<AIAssistantTranscriptEntry> get transcript =>
      List<AIAssistantTranscriptEntry>.unmodifiable(_transcript);

  bool get isSending => _isSending;

  /// Dónde estaba quien reporta, mientras la conversación es un reporte de
  /// problema («Reportar un problema», 20261205003000). Null al preguntar.
  AIAssistantReportContext? get reportContext => _reportContext;
  AIAssistantReportContext? _reportContext;

  bool get isReporting => _reportContext != null;

  /// Si el motor de esta sesión sabe conversar un reporte hasta acordarlo.
  /// El motor se crea al primer envío, así que se mira la fábrica.
  bool get canReportProblems =>
      (_engine ??= _engineFactory()).supportsProblemReports;

  /// Empieza una conversación nueva en modo reporte. La anterior se cierra:
  /// el reporte se conversa solo, desde cero.
  void startReport(AIAssistantReportContext context) {
    if (!canSend || !canReportProblems) return;
    _freshConversation();
    _reportContext = context;
    notifyListeners();
  }

  /// Vuelve a preguntar, en una conversación nueva.
  void stopReport() {
    if (_reportContext == null || _isSending) return;
    _freshConversation();
    _reportContext = null;
    notifyListeners();
  }

  void _freshConversation() {
    _engine?.resetChat();
    _transcript.clear();
    _approvalErrors.clear();
  }

  String? get approvalInFlightId => _approvalInFlightId;

  AIAssistantApprovalDecision? get approvalDecisionInFlight =>
      _approvalDecisionInFlight;

  String? approvalErrorFor(String approvalId) => _approvalErrors[approvalId];

  /// Fail-closed: only a fully resolved authority with no turn in flight may
  /// send. Callers must gate the composer on this.
  bool get canSend =>
      _status == AIAssistantSessionStatus.ready &&
      !_isSending &&
      _scope.key != null;

  bool canResolveApproval(AIAssistantActionCard card) {
    final approval = card.approvalRef;
    return canSend &&
        approval != null &&
        approval.state == AIAssistantApprovalState.pending &&
        _approvalCardMatchesAction(card, approval.action) &&
        _containsExactApprovalCard(card);
  }

  bool _approvalCardMatchesAction(
    AIAssistantActionCard card,
    AIAssistantApprovalAction action,
  ) =>
      switch (action) {
        AIAssistantApprovalAction.createTask => card.kind == 'task_preview' &&
            card.destination == AIAssistantDestination.tasks,
        AIAssistantApprovalAction.updateDiagnosis =>
          card.kind == 'diagnosis_preview' &&
              card.destination == AIAssistantDestination.workshopJobs,
        AIAssistantApprovalAction.addWorkshopItem =>
          card.kind == 'workshop_item_preview' &&
              card.destination == AIAssistantDestination.workshopJobs,
        AIAssistantApprovalAction.createProblemReport =>
          card.kind == 'problem_report_preview' &&
              card.destination == AIAssistantDestination.problemReports,
      };

  /// Tenant of the current authority, or null when there is none.
  String? get authorityTenantId => _scope.key?.tenantId;

  @visibleForTesting
  int get generation => _scope.generation;

  @visibleForTesting
  AIAssistantTurnEngine? get engine => _engine;

  /// Binds the session to one coherent Auth user + tenant + ERP profile.
  ///
  /// An authority is valid only when all of these agree: an authenticated user
  /// exists, the profile is loaded without issue, the profile belongs to that
  /// same user, a tenant resolves to a non-empty value, and the profile agrees
  /// with that tenant. Anything else is fail-closed.
  Future<void> synchronize({
    required String? authUserId,
    required CurrentUserProfile? profile,
    required bool profileIsLoading,
    required CurrentUserProfileLoadIssue? profileLoadIssue,
    required String? cachedTenantId,
    required Future<String?> Function() resolveTenantId,
  }) async {
    final normalizedUser = _normalize(authUserId);
    final identityChanged = normalizedUser != _requestedUserId;
    _requestedUserId = normalizedUser;
    final token = ++_resolutionToken;

    // An Auth change invalidates synchronously, before any await, so a tenant
    // resolution already in flight for the previous user cannot publish.
    if (identityChanged) {
      _suspend(
        normalizedUser == null
            ? AIAssistantSessionStatus.signedOut
            : AIAssistantSessionStatus.resolving,
      );
    }

    if (normalizedUser == null) {
      _suspend(AIAssistantSessionStatus.signedOut);
      return;
    }

    // A healthy session must survive a notify storm, so an authority that
    // already agrees with the profile is kept without re-suspending. The
    // cached tenant is consulted synchronously: if it disagrees, the authority
    // is stale and has to be resolved again.
    final currentKey = _scope.key;
    final cached = _normalize(cachedTenantId);
    bool agreesWith(CurrentUserProfile candidate) {
      final candidateTenantId = _normalize(candidate.tenantId);
      // An absent tenant cache is not agreement. Treating null as "no
      // disagreement" let a session stay live on an authority nothing could
      // confirm any more, which is the state a tenant switch passes through.
      return candidateTenantId != null &&
          _normalize(candidate.userId) == normalizedUser &&
          currentKey != null &&
          currentKey.userId == normalizedUser &&
          currentKey.tenantId == candidateTenantId &&
          cached != null &&
          cached == currentKey.tenantId &&
          _capabilities ==
              AIAssistantCapabilityFingerprint.of(
                role: candidate.role,
                permissions: candidate.permissions,
              );
    }

    if (profileIsLoading) {
      // Reloading the very profile the session is bound to (same user, same
      // tenant, same capabilities, nothing reported wrong) is not a new
      // authority: the conversation — a problem report half agreed included —
      // stays. The profile service flags every synchronize as loading, even
      // the ones that end without a change, and suspending here wiped the
      // chat on each of them (2026-12-04). Without a profile, or with any
      // disagreement, the session stays fail-closed until the load settles;
      // when it does, the next synchronize rebinds if anything changed.
      if (profileLoadIssue == null &&
          profile != null &&
          _status == AIAssistantSessionStatus.ready &&
          agreesWith(profile)) {
        return;
      }
      _suspend(AIAssistantSessionStatus.resolving);
      return;
    }

    if (profileLoadIssue != null ||
        profile == null ||
        _normalize(profile.userId) != normalizedUser) {
      _suspend(AIAssistantSessionStatus.unavailable);
      return;
    }

    final profileTenantId = _normalize(profile.tenantId);
    if (profileTenantId == null) {
      _suspend(AIAssistantSessionStatus.unavailable);
      return;
    }

    final fingerprint = AIAssistantCapabilityFingerprint.of(
      role: profile.role,
      permissions: profile.permissions,
    );

    final stillCoherent = agreesWith(profile);

    if (stillCoherent) {
      if (_status != AIAssistantSessionStatus.ready) {
        _status = AIAssistantSessionStatus.ready;
        notifyListeners();
      }
      return;
    }

    _suspend(AIAssistantSessionStatus.resolving);

    String? resolvedTenantId;
    try {
      resolvedTenantId = _normalize(await resolveTenantId());
    } catch (_) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Tenant resolution failed.');
      }
      resolvedTenantId = null;
    }

    // A newer synchronize won the race, or the identity moved while awaiting.
    if (token != _resolutionToken || _requestedUserId != normalizedUser) {
      return;
    }

    if (resolvedTenantId == null || resolvedTenantId != profileTenantId) {
      _suspend(AIAssistantSessionStatus.unavailable);
      return;
    }

    _scope.bind(userId: normalizedUser, tenantId: resolvedTenantId);
    _capabilities = fingerprint;
    _authorityRole = profile.role.trim().toLowerCase();
    _authorityPermissions = _toolPermissionsFor(profile);
    _engine = null;
    _isSending = false;
    _approvalInFlightId = null;
    _approvalDecisionInFlight = null;
    _approvalErrors.clear();
    _transcript
      ..clear()
      ..add(
        const AIAssistantTranscriptEntry(
          role: AIAssistantTranscriptRole.assistant,
          text: _greetingText,
        ),
      );
    _status = AIAssistantSessionStatus.ready;
    notifyListeners();
  }

  Set<String> _toolPermissionsFor(CurrentUserProfile profile) {
    final role = profile.role.trim().toLowerCase();
    final granted = <String>{
      ...profile.permissions.entries
          .where((entry) => entry.value)
          .map((entry) => entry.key.trim())
          .where((permission) => permission.isNotEmpty),
    };

    const staffRoles = <String>{
      'owner',
      'admin',
      'manager',
      'cashier',
      'mechanic',
      'accountant',
    };
    if (staffRoles.contains(role)) {
      granted.add(AIToolPermission.operationalRead);
    }

    const salesRoles = <String>{
      'owner',
      'admin',
      'manager',
      'cashier',
      'accountant',
    };
    if (salesRoles.contains(role) ||
        profile.permissions['create_invoices'] == true ||
        profile.permissions['access_accounting'] == true) {
      granted.add(AIToolPermission.salesRead);
    }

    const purchaseRoles = <String>{
      'owner',
      'admin',
      'manager',
      'accountant',
    };
    if (purchaseRoles.contains(role) ||
        profile.permissions['access_accounting'] == true) {
      granted.add(AIToolPermission.purchasesRead);
    }

    return Set<String>.unmodifiable(granted);
  }

  /// Sends one turn. The transcript entry and the model input come from this
  /// single sequence, so they cannot diverge.
  Future<void> send(
    String rawText, {
    required AIAssistantTurnServices services,
    required List<MechanicJob> visibleJobs,
    required bool hasVisibleJobsContext,
    String? visibleJobsScopeLabel,
    bool jobsAreCurrentView = false,
    bool allowJobCacheFallback = true,
  }) async {
    if (!canSend) return;
    final text = rawText.trim();
    if (text.isEmpty) return;
    if (utf8.encode(text).length > _maxUserMessageBytes) {
      // Never retain or forward the oversized value. The fixed notice keeps
      // prompts, pasted exports and accidental files out of both transcript
      // memory and the model/provider boundary.
      _appendTranscript(
        const AIAssistantTranscriptEntry.notice(_oversizedMessageNotice),
      );
      notifyListeners();
      return;
    }

    final lease = _scope.capture();
    if (lease == null) return;

    // Rows published by another surface are untrusted input. One row without a
    // tenant, or with a different tenant, invalidates the whole source: a
    // silent filter would let that surface decide what the assistant answers
    // from.
    final jobsContext = hasVisibleJobsContext
        ? AIAssistantVisibleJobsContext.validate(
            jobs: visibleJobs,
            scopeLabel: visibleJobsScopeLabel,
            authorityTenantId: lease.scope.tenantId,
          )
        : const AIAssistantVisibleJobsContext.trusted(
            jobs: <MechanicJob>[],
            scopeLabel: null,
          );

    _isSending = true;
    _appendTranscript(
      AIAssistantTranscriptEntry(
        role: AIAssistantTranscriptRole.user,
        text: text,
      ),
    );
    if (hasVisibleJobsContext && !jobsContext.isTrusted) {
      _appendTranscript(
        const AIAssistantTranscriptEntry.notice(_untrustedJobsNotice),
      );
      if (!kReleaseMode) {
        debugPrint(
          '[AIAssistantSession] Visible jobs rejected: ${jobsContext.issue}',
        );
      }
    }
    notifyListeners();

    AIAssistantResponse response;
    try {
      final engine = _engine ??= _engineFactory();
      response = await engine.sendMessage(
        text,
        jobs: jobsContext.jobs,
        customerService: services.customerService,
        inventoryService: services.inventoryService,
        bikeshopService: services.bikeshopService,
        purchaseService: services.purchaseService,
        salesService: services.salesService,
        taskService: services.taskService,
        jobsAreCurrentView: jobsContext.isTrusted && jobsAreCurrentView,
        jobSummaryScopeLabel: jobsContext.scopeLabel,
        allowJobCacheFallback:
            jobsContext.isTrusted ? allowJobCacheFallback : false,
        visibleJobsSourceUnavailable:
            hasVisibleJobsContext && !jobsContext.isTrusted,
        // The turn's authority travels with the turn, so every shared cache
        // the engine reads is checked against this exact key rather than
        // against whatever the service happens to be bound to.
        authority: AIAssistantTurnAuthority(
          lease.scope,
          role: _authorityRole,
          permissions: _authorityPermissions,
        ),
        reportContext: _reportContext,
      );
    } catch (error) {
      if (!kReleaseMode) {
        final failure = switch (error) {
          AIAgentGatewayException() =>
            'gateway:${error.code}:${error.statusCode ?? '-'}',
          AIAgentGatewayContractException() => 'gateway_contract',
          _ => error.runtimeType.toString(),
        };
        // Keep prompts, provider bodies and identifiers out of the debug log.
        // The closed failure class is enough to distinguish transport,
        // admission and client/server contract regressions during a real run.
        debugPrint('[AIAssistantSession] Turn failed ($failure).');
      }
      response = const AIAssistantResponse(
        text: 'No pude procesar esa solicitud ahora. Intenta de nuevo en unos '
            'segundos.',
      );
    }

    // A late response from a superseded authority or generation never
    // publishes, and never clears the replacement session's sending flag.
    if (!_scope.owns(lease)) return;

    _appendTranscript(
      AIAssistantTranscriptEntry(
        role: AIAssistantTranscriptRole.assistant,
        text: response.text,
        cards: response.cards,
      ),
    );
    _isSending = false;
    notifyListeners();
  }

  /// Resolves one exact server-frozen action preview without sending another
  /// prompt or navigating. The gateway runtime is the only engine allowed to
  /// implement this optional command boundary.
  Future<void> resolveApproval(
    AIAssistantActionCard card,
    AIAssistantApprovalDecision decision,
  ) async {
    if (!canResolveApproval(card)) return;
    final approval = card.approvalRef!;
    final lease = _scope.capture();
    final activeEngine = _engine;
    final AIAssistantApprovalTurnEngine? approvalEngine =
        activeEngine is AIAssistantApprovalTurnEngine
            ? activeEngine as AIAssistantApprovalTurnEngine
            : null;
    if (lease == null) {
      _approvalErrors[approval.id] = _approvalFailureNotice;
      notifyListeners();
      return;
    }
    if (approvalEngine == null) {
      _approvalErrors[approval.id] = _approvalFailureNotice;
      notifyListeners();
      return;
    }

    _isSending = true;
    _approvalInFlightId = approval.id;
    _approvalDecisionInFlight = decision;
    _approvalErrors.remove(approval.id);
    notifyListeners();

    try {
      final resolution = await approvalEngine.resolveApproval(
        approval,
        decision,
        authority: AIAssistantTurnAuthority(
          lease.scope,
          role: _authorityRole,
          permissions: _authorityPermissions,
        ),
      );
      if (!_scope.owns(lease)) return;
      if (!_isValidApprovalResolution(approval, resolution)) {
        throw StateError('Invalid approval resolution');
      }
      final replacement = resolution.state == AIAssistantApprovalState.approved
          ? resolution.cards.single
          : card.withApprovalState(resolution.state);
      if (!_replaceApprovalCard(approval.id, replacement)) {
        return;
      }
      _approvalErrors.remove(approval.id);
      _appendTranscript(
        AIAssistantTranscriptEntry.notice(resolution.text),
      );
    } catch (_) {
      if (!_scope.owns(lease)) return;
      _approvalErrors[approval.id] = _approvalFailureNotice;
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Approval action failed.');
      }
    } finally {
      if (_scope.owns(lease) && _approvalInFlightId == approval.id) {
        _approvalInFlightId = null;
        _approvalDecisionInFlight = null;
        _isSending = false;
        notifyListeners();
      }
    }
  }

  bool _isValidApprovalResolution(
    AIAssistantApprovalRef approval,
    AIAssistantApprovalResolution resolution,
  ) {
    if (resolution.approvalId != approval.id || !resolution.state.isTerminal) {
      return false;
    }
    if (resolution.state == AIAssistantApprovalState.approved) {
      if (resolution.cards.length != 1 ||
          resolution.cards.single.approvalRef != null) {
        return false;
      }
      final result = resolution.cards.single;
      return switch (approval.action) {
        AIAssistantApprovalAction.createTask => result.kind == 'task' &&
            result.destination == AIAssistantDestination.tasks &&
            result.entityRef == null,
        AIAssistantApprovalAction.updateDiagnosis ||
        AIAssistantApprovalAction.addWorkshopItem =>
          result.kind == 'job' &&
              result.destination == AIAssistantDestination.workshopJobs &&
              result.entityRef?.kind == AIAssistantEntityKind.workshopJob,
        AIAssistantApprovalAction.createProblemReport =>
          result.kind == 'problem_report' &&
              result.destination == AIAssistantDestination.problemReports &&
              result.entityRef?.kind == AIAssistantEntityKind.problemReport,
      };
    }
    return resolution.cards.isEmpty;
  }

  bool _containsExactApprovalCard(AIAssistantActionCard target) {
    var matches = 0;
    for (final entry in _transcript) {
      for (final candidate in entry.cards) {
        if (identical(candidate, target)) matches++;
      }
    }
    return matches == 1;
  }

  bool _replaceApprovalCard(
    String approvalId,
    AIAssistantActionCard replacement,
  ) {
    var matchEntry = -1;
    var matchCard = -1;
    for (var entryIndex = 0; entryIndex < _transcript.length; entryIndex++) {
      final cards = _transcript[entryIndex].cards;
      for (var cardIndex = 0; cardIndex < cards.length; cardIndex++) {
        if (cards[cardIndex].approvalRef?.id != approvalId) continue;
        if (matchEntry != -1) return false;
        matchEntry = entryIndex;
        matchCard = cardIndex;
      }
    }
    if (matchEntry == -1) return false;
    final entry = _transcript[matchEntry];
    final cards = List<AIAssistantActionCard>.of(entry.cards);
    cards[matchCard] = replacement;
    _transcript[matchEntry] = AIAssistantTranscriptEntry(
      role: entry.role,
      text: entry.text,
      cards: List<AIAssistantActionCard>.unmodifiable(cards),
    );
    return true;
  }

  void _appendTranscript(AIAssistantTranscriptEntry entry) {
    _transcript.add(entry);
    while (_transcript.length > _maxTranscriptEntries ||
        _transcriptByteLength() > _maxTranscriptBytes) {
      _transcript.removeAt(0);
    }
  }

  int _transcriptByteLength() {
    var total = 0;
    for (final entry in _transcript) {
      total += utf8.encode(entry.text).length;
      for (final card in entry.cards) {
        for (final value in <String?>[
          card.kind,
          card.title,
          card.eyebrow,
          card.subtitle,
          card.description,
          ...card.chips,
          card.approvalRef?.id,
          card.approvalRef?.action.name,
          card.approvalRef?.state.name,
          card.approvalRef?.expiresAt.toIso8601String(),
        ]) {
          if (value != null) total += utf8.encode(value).length;
        }
      }
    }
    return total;
  }

  /// Drops every trace of the current session: visible transcript, model
  /// history, inventory refinement state, matched SKUs and last results. The
  /// engine is discarded, so the next turn builds a fresh one.
  void _suspend(AIAssistantSessionStatus status) {
    _scope.bind(userId: null, tenantId: null);
    _scope.invalidate();
    _engine?.resetChat();
    _engine = null;
    _capabilities = AIAssistantCapabilityFingerprint.none;
    _authorityRole = 'unknown';
    _authorityPermissions = const <String>{};
    _transcript.clear();
    _reportContext = null;
    _isSending = false;
    _approvalInFlightId = null;
    _approvalDecisionInFlight = null;
    _approvalErrors.clear();
    _status = status;
    notifyListeners();
  }

  static String? _normalize(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  @override
  void dispose() {
    _resolutionToken++;
    _scope.bind(userId: null, tenantId: null);
    _scope.invalidate();
    _engine?.resetChat();
    _engine = null;
    _transcript.clear();
    _isSending = false;
    _approvalInFlightId = null;
    _approvalDecisionInFlight = null;
    _approvalErrors.clear();
    super.dispose();
  }
}
