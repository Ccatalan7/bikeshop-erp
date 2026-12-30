import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../shared/models/current_user_profile.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../accounting/transfer_receipts/models/transfer_receipt_copy.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_controller.dart';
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
import '../models/ai_assistant_image_attachment.dart';
import '../models/ai_assistant_reference.dart';
import '../models/ai_assistant_session_state.dart';
import '../models/ai_agent_tool.dart';
import '../models/ai_assistant_client_tool.dart';
import '../models/ai_assistant_usage.dart';
import 'ai_agent_gateway_client.dart';
import 'gateway_ai_assistant_turn_engine.dart';
import 'ai_assistant_turn_engine.dart';
import 'ai_service.dart';
import 'ai_assistant_usage_repository.dart';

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

/// Por dónde partir, para tocar y no para leer (2026-12-16): antes era un
/// párrafo que contaba lo que el asistente sabe hacer.
String _greetingFor(Set<String> permissions) => <String>[
      '```opciones',
      'Qué hago hoy',
      if (permissions.contains(AIToolPermission.salesRead)) 'Cómo va el mes',
      'Qué hay que pedir',
      'Qué sigue en el taller',
      '```',
    ].join('\n');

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
  /// [clientTools] arma lo que esta app sabe hacer cuando el servidor se lo
  /// pide en medio de una respuesta (leer el portal de un proveedor en el
  /// navegador del ERP). Lo entrega quien conoce la plataforma y la sesión;
  /// sin él, o donde devuelve null, el asistente es el de siempre.
  AIAssistantSessionService({
    AIAssistantTurnEngine Function()? engineFactory,
    AIAssistantUsageRepository Function()? usageRepositoryFactory,
    AIAssistantClientToolRunner? Function()? clientTools,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _engineFactory = engineFactory ??
            (() => buildEngineForRuntime(
                  gatewayEnabled: AIAssistantRuntimeConfig.serverGatewayEnabled,
                  gatewayFactory: () => GatewayAIAssistantTurnEngine(
                    clientToolRunner: clientTools?.call(),
                  ),
                )),
        _usageRepositoryFactory =
            usageRepositoryFactory ?? SupabaseAIAssistantUsageRepository.new;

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

  /// La hora con que se decide si algo leído ya está viejo.
  final DateTime Function() _now;
  final AIAssistantTurnEngine Function() _engineFactory;
  final AIAssistantUsageRepository Function() _usageRepositoryFactory;
  AIAssistantUsageRepository? _usageRepository;
  final AuthorityCacheScope _scope = AuthorityCacheScope();

  AIAssistantUsageRepository get _usage =>
      _usageRepository ??= _usageRepositoryFactory();

  AIAssistantModelChoice _modelChoice = AIAssistantModelChoice.deep;
  bool _modelChoiceTouched = false;
  List<AIAssistantModelOption> _modelOptions = const <AIAssistantModelOption>[];
  bool _modelOptionsInFlight = false;
  DateTime? _modelOptionsLoadedAt;
  DateTime? _modelOptionsFailedAt;
  List<ClaudeModelNotice> _modelNotices = const <ClaudeModelNotice>[];
  final Map<String, AIAssistantRunMeta> _runMeta =
      <String, AIAssistantRunMeta>{};
  bool _canSeeCredit = false;
  ClaudeCreditStatus? _creditStatus;
  bool _creditRequestInFlight = false;
  DateTime? _creditLoadedAt;
  DateTime? _creditFailedAt;

  /// Tras una lectura fallida no se vuelve a pedir antes de esto.
  static const Duration _usageRetryPause = Duration(seconds: 60);

  /// El medidor se vuelve a leer al mirarlo si su cifra tiene más que esto.
  static const Duration _creditFreshFor = Duration(minutes: 2);

  /// Y la lista de modelos, si tiene más que esto: el servidor pasa solo a uno
  /// nuevo, y una app que queda abierta por días seguía nombrando el anterior.
  static const Duration _modelsFreshFor = Duration(minutes: 15);

  AIAssistantTurnEngine? _engine;
  String? _requestedUserId;
  int _resolutionToken = 0;
  AIAssistantCapabilityFingerprint _capabilities =
      AIAssistantCapabilityFingerprint.none;
  String _authorityRole = 'unknown';
  Set<String> _authorityPermissions = const <String>{};
  AIAssistantSessionStatus _status = AIAssistantSessionStatus.signedOut;
  bool _isSending = false;

  /// Lo que cuenta la pregunta en curso (2026-12-05): qué está haciendo y el
  /// texto mientras se escribe. Se borra al llegar la respuesta.
  String? _turnStatus;
  String _turnDraft = '';
  StreamSubscription<AIAssistantTurnProgress>? _progressSubscription;
  Timer? _progressRepaint;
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

  /// Qué está haciendo la pregunta en curso, en palabras del taller. Null sin
  /// pregunta en curso.
  String? get turnStatus => _isSending ? _turnStatus : null;

  /// El texto de la respuesta mientras se escribe. Vacío sin pregunta en
  /// curso o mientras se revisa algo; la respuesta final lo reemplaza.
  String get turnDraft => _isSending ? _turnDraft : '';

  /// El modelo que eligió la persona para sus preguntas. Si el servidor ya
  /// dijo qué ofrece y esa opción no está, contesta el recomendado: nunca se
  /// manda una opción que el servidor dejó de ofrecer.
  AIAssistantModelChoice get modelChoice {
    if (_modelOptions.isEmpty ||
        _modelOptions.any((option) => option.choice == _modelChoice)) {
      return _modelChoice;
    }
    return AIAssistantModelChoice.deep;
  }

  /// Qué modelo atiende cada opción, según el servidor. Vacío hasta que el
  /// panel lo pide ([loadModelOptions]) o si el motor no tiene selector.
  List<AIAssistantModelOption> get modelOptions =>
      List<AIAssistantModelOption>.unmodifiable(_modelOptions);

  /// La opción elegida con su modelo concreto, si el servidor ya contestó.
  AIAssistantModelOption? get currentModelOption {
    final choice = modelChoice;
    for (final option in _modelOptions) {
      if (option.choice == choice) return option;
    }
    return null;
  }

  /// Qué modelo contestó una respuesta y, para quien administra, su costo.
  AIAssistantRunMeta? runMetaFor(String? runId) =>
      runId == null ? null : _runMeta[runId];

  /// Quien administra el taller ve el crédito de Claude; la base lo vuelve a
  /// comprobar y, si dice que no, el medidor se esconde.
  bool get canSeeCredit =>
      _canSeeCredit && _status == AIAssistantSessionStatus.ready;

  ClaudeCreditStatus? get creditStatus => canSeeCredit ? _creditStatus : null;

  /// Lo último que pasó con los modelos de Claude, lo más nuevo primero. Llega
  /// con el crédito y lo ve la misma gente.
  List<ClaudeModelNotice> get modelNotices => canSeeCredit
      ? List<ClaudeModelNotice>.unmodifiable(_modelNotices)
      : const <ClaudeModelNotice>[];

  /// Lo llaman el selector y el medidor cada vez que se dibujan: piden lo que
  /// muestran cuando la sesión está lista y falta o está viejo. Pedirlo una
  /// sola vez al crearse no servía: la barra derecha los arma antes de que la
  /// sesión esté lista y nunca volvían a pedir (2026-12-05).
  void ensureModelOptions() {
    if (_status != AIAssistantSessionStatus.ready ||
        _modelOptionsInFlight ||
        (_modelOptions.isNotEmpty &&
            _recently(_modelOptionsLoadedAt, _modelsFreshFor)) ||
        _recently(_modelOptionsFailedAt, _usageRetryPause)) {
      return;
    }
    unawaited(loadModelOptions());
  }

  void ensureFreshCredit() {
    if (!canSeeCredit ||
        _creditRequestInFlight ||
        _recently(_creditFailedAt, _usageRetryPause) ||
        (_creditStatus != null &&
            _recently(_creditLoadedAt, _creditFreshFor))) {
      return;
    }
    unawaited(refreshCredit());
  }

  bool _recently(DateTime? at, Duration window) =>
      at != null && _now().difference(at) < window;

  /// El servidor cambió de modelo después de que se leyó la lista: lo dice un
  /// aviso más nuevo o una respuesta de un modelo que la lista no trae. Se
  /// vuelve a pedir al dibujarse, sin esperar los 15 minutos: el chip decía
  /// uno y la respuesta de abajo, otro.
  void _forgetModelsIfChanged({
    Iterable<ClaudeModelNotice> notices = const <ClaudeModelNotice>[],
    String? answeredBy,
  }) {
    final loadedAt = _modelOptionsLoadedAt;
    if (loadedAt == null) return;
    if (notices.any((item) => item.isChange && item.at.isAfter(loadedAt)) ||
        (answeredBy != null &&
            !_modelOptions.any((option) => option.model == answeredBy))) {
      _modelOptionsLoadedAt = null;
    }
  }

  /// Dónde estaba quien reporta, mientras la conversación es un reporte de
  /// problema («Reportar un problema», 20261205003000). Null al preguntar.
  AIAssistantReportContext? get reportContext => _reportContext;
  AIAssistantReportContext? _reportContext;

  bool get isReporting => _reportContext != null;

  /// Si el motor de esta sesión sabe conversar un reporte hasta acordarlo.
  /// El motor se crea al primer envío, así que se mira la fábrica.
  bool get canReportProblems =>
      (_engine ??= _engineFactory()).supportsProblemReports;

  /// La conversación que se dejó para reportar, con su motor: al salir del
  /// reporte sigue donde iba. La bandera está al lado de la «x» del panel y un
  /// toque de más no puede borrar lo conversado.
  ({
    AIAssistantTurnEngine? engine,
    List<AIAssistantTranscriptEntry> entries
  })? _beforeReport;

  /// Empieza una conversación nueva en modo reporte. La de antes queda
  /// guardada: el reporte se conversa solo, desde cero.
  void startReport(AIAssistantReportContext context) {
    if (!canSend || !canReportProblems || isReporting) return;
    _beforeReport = (
      engine: _engine,
      entries: List<AIAssistantTranscriptEntry>.of(_transcript),
    );
    _engine = null;
    _transcript.clear();
    _approvalErrors.clear();
    _reportContext = context;
    notifyListeners();
  }

  /// Sale del reporte y vuelve a lo que se estaba conversando.
  void stopReport() {
    if (_reportContext == null || _isSending) return;
    _engine?.resetChat();
    _transcript.clear();
    _approvalErrors.clear();
    final before = _beforeReport;
    _beforeReport = null;
    _engine = before?.engine;
    _transcript.addAll(before?.entries ?? const []);
    _reportContext = null;
    notifyListeners();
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

  /// Si el motor de esta sesión lleva pantallazos (20261213010000). El panel
  /// sólo ofrece adjuntar cuando es así.
  bool get canAttachImages =>
      (_engine ??= _engineFactory()) is AIAssistantImageTurnEngine;

  /// Si el motor de esta sesión lleva registros citados (20261223010000).
  bool get canCiteRecords =>
      (_engine ??= _engineFactory()) is AIAssistantReferenceTurnEngine;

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
        AIAssistantApprovalAction.createStockEvent =>
          card.kind == 'stock_event_preview' &&
              card.destination == AIAssistantDestination.stockNeeds,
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
    _resetUsage();
    _canSeeCredit =
        const <String>{'admin', 'manager'}.contains(_authorityRole) ||
            profile.permissions['manage_users'] == true;
    // La elección guardada llega en una lectura corta; mientras tanto vale
    // la del más capaz. El envío no la espera: la pregunta sale al motor en
    // el mismo instante, que es lo que cuidan las pruebas de turnos.
    unawaited(_loadModelChoice(_scope.key));
    _isSending = false;
    _approvalInFlightId = null;
    _approvalDecisionInFlight = null;
    _approvalErrors.clear();
    _transcript
      ..clear()
      ..add(
        AIAssistantTranscriptEntry(
          role: AIAssistantTranscriptRole.assistant,
          text: _greetingFor(_authorityPermissions),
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
        profile.permissions['access_accounting'] == true ||
        profile.permissions['access_purchases'] == true) {
      granted.add(AIToolPermission.purchasesRead);
    }

    return Set<String>.unmodifiable(granted);
  }

  /// El comprobante que se mostró en la conversación y el motor todavía no sabe:
  /// no pasó por él.
  TransferReceiptController? _shownProof;

  /// Cuánto se espera a que se lea una imagen antes de seguir con la pregunta.
  static const _proofPatience = Duration(seconds: 8);

  /// Lo que se le manda al motor: si antes se mostró un comprobante, se le cuenta.
  String _withShownProof(String text) {
    final proof = _shownProof;
    _shownProof = null;
    final reading = proof?.reading;
    if (proof == null || reading == null) return text;
    final told = '${receiptForTheAssistant(
      reading,
      option: proof.option,
      noted: proof.noted,
    )}\n\n$text';
    return utf8.encode(told).length > _maxUserMessageBytes ? text : told;
  }

  /// Sends one turn. The transcript entry and the model input come from this
  /// single sequence, so they cannot diverge.
  ///
  /// [proof] is the only attached image, already being read: a transfer receipt
  /// is answered with its own card, and the engine answers too only when the
  /// message asks something.
  Future<void> send(
    String rawText, {
    required AIAssistantTurnServices services,
    required List<MechanicJob> visibleJobs,
    required bool hasVisibleJobsContext,
    String? visibleJobsScopeLabel,
    bool jobsAreCurrentView = false,
    bool allowJobCacheFallback = true,
    List<AIAssistantImageAttachment> images =
        const <AIAssistantImageAttachment>[],
    List<AIAssistantReferenceMention> mentions =
        const <AIAssistantReferenceMention>[],
    TransferReceiptController? proof,
  }) async {
    if (!canSend) return;
    final text = rawText.trim();
    if (text.isEmpty && images.isEmpty) return;
    if (images.length > AIAssistantImageAttachment.maxPerMessage ||
        (images.isNotEmpty && !canAttachImages)) {
      return;
    }
    final references = <AIAssistantReference>[];
    for (final mention in mentions) {
      if (!references.any(mention.reference.sameRecord)) {
        references.add(mention.reference);
      }
    }
    if (references.length > AIAssistantReference.maxPerMessage ||
        (references.isNotEmpty && !canCiteRecords)) {
      return;
    }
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
    _turnStatus = _thinkingStatus;
    _turnDraft = '';
    _appendTranscript(
      AIAssistantTranscriptEntry(
        role: AIAssistantTranscriptRole.user,
        text: text,
        images: List<AIAssistantImageAttachment>.unmodifiable(images),
        mentions: List<AIAssistantReferenceMention>.unmodifiable(mentions),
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

    if (proof != null) {
      if (proof.stage == TransferReceiptStage.reading) {
        _turnStatus = 'Leyendo la imagen…';
        notifyListeners();
      }
      final isReceipt =
          await proof.isReceipt.timeout(_proofPatience, onTimeout: () => false);
      if (!_scope.owns(lease)) return;
      if (isReceipt) {
        _appendTranscript(AIAssistantTranscriptEntry.proof(proof));
        _shownProof = proof;
      }
      if (isReceipt && !text.contains('?')) {
        _turnStatus = null;
        _isSending = false;
        notifyListeners();
        return;
      }
      _turnStatus = _thinkingStatus;
      notifyListeners();
    }

    // Sólo imágenes: el turno igual lleva un texto, y dice cuántas.
    final said = _withShownProof(text.isNotEmpty
        ? text
        : images.length == 1
            ? 'Pantallazo adjunto.'
            : '${images.length} pantallazos adjuntos.');
    AIAssistantResponse response;
    try {
      final engine = _engine ??= _engineFactory();
      _listenToTurnProgress(engine, lease);
      final turnAuthority = AIAssistantTurnAuthority(
        lease.scope,
        role: _authorityRole,
        permissions: _authorityPermissions,
      );
      response = references.isNotEmpty
          ? await (engine as AIAssistantReferenceTurnEngine)
              .sendMessageWithReferences(
              said,
              references: references,
              images: images,
              authority: turnAuthority,
              jobs: jobsContext.jobs,
              jobsAreCurrentView: jobsContext.isTrusted && jobsAreCurrentView,
              visibleJobsSourceUnavailable:
                  hasVisibleJobsContext && !jobsContext.isTrusted,
              reportContext: _reportContext,
              modelChoice: modelChoice,
            )
          : images.isNotEmpty
              ? await (engine as AIAssistantImageTurnEngine)
                  .sendMessageWithImages(
                  said,
                  images: images,
                  authority: turnAuthority,
                  jobs: jobsContext.jobs,
                  jobsAreCurrentView:
                      jobsContext.isTrusted && jobsAreCurrentView,
                  visibleJobsSourceUnavailable:
                      hasVisibleJobsContext && !jobsContext.isTrusted,
                  reportContext: _reportContext,
                  modelChoice: modelChoice,
                )
              : await engine.sendMessage(
                  said,
                  jobs: jobsContext.jobs,
                  customerService: services.customerService,
                  inventoryService: services.inventoryService,
                  bikeshopService: services.bikeshopService,
                  purchaseService: services.purchaseService,
                  salesService: services.salesService,
                  taskService: services.taskService,
                  jobsAreCurrentView:
                      jobsContext.isTrusted && jobsAreCurrentView,
                  jobSummaryScopeLabel: jobsContext.scopeLabel,
                  allowJobCacheFallback:
                      jobsContext.isTrusted ? allowJobCacheFallback : false,
                  visibleJobsSourceUnavailable:
                      hasVisibleJobsContext && !jobsContext.isTrusted,
                  // The turn's authority travels with the turn, so every shared cache
                  // the engine reads is checked against this exact key rather than
                  // against whatever the service happens to be bound to.
                  authority: turnAuthority,
                  reportContext: _reportContext,
                  modelChoice: modelChoice,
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
      response = AIAssistantResponse(text: _turnFailureText(error));
      if (_isClaudeStop(error)) unawaited(refreshCredit());
    } finally {
      _stopTurnProgress();
    }

    // A late response from a superseded authority or generation never
    // publishes, and never clears the replacement session's sending flag.
    if (!_scope.owns(lease)) return;
    _turnStatus = null;
    _turnDraft = '';

    _appendTranscript(
      AIAssistantTranscriptEntry(
        role: AIAssistantTranscriptRole.assistant,
        text: response.text,
        cards: response.cards,
        runId: response.runId,
      ),
    );
    _isSending = false;
    notifyListeners();
    final runId = response.runId;
    if (runId != null) {
      unawaited(_loadRunMeta(runId, lease));
      unawaited(refreshCredit());
    }
  }

  static const String _thinkingStatus = 'Pensando…';

  /// La respuesta por partes cabe holgada en esto (el servidor acota la
  /// final a 16 KB); lo que pase de aquí no se muestra.
  static const int _maxTurnDraftLength = 32 * 1024;

  void _listenToTurnProgress(
    AIAssistantTurnEngine engine,
    AuthorityCacheLease lease,
  ) {
    _stopTurnProgress();
    if (engine is! AIAssistantTurnProgressSource) return;
    _progressSubscription =
        (engine as AIAssistantTurnProgressSource).turnProgress.listen(
      (progress) {
        if (!_isSending || !_scope.owns(lease)) return;
        switch (progress) {
          case AIAssistantTurnStatus(:final label):
            _turnStatus = label;
          case AIAssistantTurnTextDelta(:final delta):
            if (_turnDraft.length + delta.length <= _maxTurnDraftLength) {
              _turnDraft += delta;
            }
          case AIAssistantTurnTextReset():
            _turnDraft = '';
        }
        _scheduleProgressRepaint();
      },
    );
  }

  /// El texto llega en muchos trozos chicos: el panel se vuelve a dibujar a
  /// lo más cada 40 ms, no una vez por trozo.
  void _scheduleProgressRepaint() {
    if (_progressRepaint != null) return;
    _progressRepaint = Timer(const Duration(milliseconds: 40), () {
      _progressRepaint = null;
      if (_isSending) notifyListeners();
    });
  }

  void _stopTurnProgress() {
    unawaited(_progressSubscription?.cancel());
    _progressSubscription = null;
    _progressRepaint?.cancel();
    _progressRepaint = null;
  }

  /// Lo pide el panel al abrirse: qué modelo atiende cada opción del selector.
  Future<void> loadModelOptions() async {
    if (_status != AIAssistantSessionStatus.ready || _modelOptionsInFlight) {
      return;
    }
    final lease = _scope.capture();
    if (lease == null) return;
    final engine = _engine ??= _engineFactory();
    if (engine is! AIAssistantModelCatalog) return;
    _modelOptionsInFlight = true;
    try {
      final options = await (engine as AIAssistantModelCatalog).modelOptions();
      if (!_scope.owns(lease)) return;
      _modelOptions = options;
      _modelOptionsInFlight = false;
      _modelOptionsLoadedAt = _now();
      _modelOptionsFailedAt = null;
      notifyListeners();
    } catch (error) {
      if (!_scope.owns(lease)) return;
      // Sin la lista, el chip dice la opción en palabras (o la última que
      // llegó) y se vuelve a pedir pasada la pausa, o al tocarlo.
      _modelOptionsInFlight = false;
      _modelOptionsFailedAt = _now();
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Model options unavailable '
            '(${error.runtimeType}).');
      }
    }
  }

  /// Cambia el modelo de las preguntas que siguen, también en medio de una
  /// conversación, y lo guarda en la cuenta de la persona.
  Future<void> setModelChoice(AIAssistantModelChoice choice) async {
    // Una elección explícita se guarda siempre, aunque coincida con lo que se
    // ve: la guardada puede no haber llegado todavía y ser otra.
    _modelChoiceTouched = true;
    if (choice != _modelChoice) {
      _modelChoice = choice;
      notifyListeners();
    }
    try {
      await _usage.storeModelChoice(choice);
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Model choice not saved '
            '(${error.runtimeType}).');
      }
    }
  }

  /// Vuelve a leer el crédito de Claude del taller (sólo quien administra).
  Future<void> refreshCredit() async {
    if (!canSeeCredit || _creditRequestInFlight) return;
    final lease = _scope.capture();
    if (lease == null) return;
    _creditRequestInFlight = true;
    unawaited(_loadModelNotices(lease));
    try {
      final status = await _usage.creditStatus();
      if (!_scope.owns(lease)) return;
      _creditStatus = status;
      _creditLoadedAt = _now();
      _creditFailedAt = null;
    } catch (error) {
      if (!_scope.owns(lease)) return;
      _creditFailedAt = _now();
      if (_isPermissionDenied(error)) _canSeeCredit = false;
    } finally {
      if (_scope.owns(lease)) {
        _creditRequestInFlight = false;
        notifyListeners();
      }
    }
  }

  /// Va aparte del crédito: si falla, el medidor se ve igual y los avisos de
  /// antes se quedan. Nunca lanza.
  Future<void> _loadModelNotices(AuthorityCacheLease lease) async {
    try {
      final notices = await _usage.modelNotices();
      if (!_scope.owns(lease)) return;
      if (notices.isEmpty && _modelNotices.isEmpty) return;
      _modelNotices = notices;
      _forgetModelsIfChanged(notices: notices);
      notifyListeners();
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Model notices unavailable '
            '(${error.runtimeType}).');
      }
    }
  }

  /// Anota el saldo que muestra la Consola de Claude (null lo borra).
  /// Devuelve el motivo si no se pudo.
  Future<String?> setCreditAnchor(double? balanceUsd) =>
      _updateCredit(() => _usage.setCreditAnchor(balanceUsd));

  /// Cambia el crédito mensual del plan y el día en que llega.
  Future<String?> setCreditPlan(double monthlyUsd, int creditDay) =>
      _updateCredit(() => _usage.setCreditPlan(monthlyUsd, creditDay));

  /// Anota el tope del mes del espacio de la Consola; null lo borra.
  Future<String?> setWorkspaceCap(double? capUsd) =>
      _updateCredit(() => _usage.setWorkspaceCap(capUsd));

  Future<String?> _updateCredit(
    Future<ClaudeCreditStatus> Function() update,
  ) async {
    if (!canSeeCredit) return 'Sólo quien administra el taller ve el crédito.';
    final lease = _scope.capture();
    if (lease == null) return 'La sesión cambió. Vuelve a intentarlo.';
    try {
      final status = await update();
      if (!_scope.owns(lease)) return null;
      _creditStatus = status;
      _creditLoadedAt = _now();
      notifyListeners();
      return null;
    } catch (error) {
      if (!_scope.owns(lease)) return null;
      if (_isPermissionDenied(error)) {
        _canSeeCredit = false;
        notifyListeners();
        return 'Sólo quien administra el taller ve el crédito.';
      }
      return 'No se pudo guardar. Revisa la cifra y vuelve a intentarlo.';
    }
  }

  Future<void> _loadRunMeta(String runId, AuthorityCacheLease lease) async {
    try {
      final metas = await _usage.runMeta(<String>[runId]);
      if (!_scope.owns(lease)) return;
      for (final meta in metas) {
        _runMeta[meta.runId] = meta;
        _forgetModelsIfChanged(answeredBy: meta.model);
      }
      notifyListeners();
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Answer details unavailable '
            '(${error.runtimeType}).');
      }
    }
  }

  /// Trae la elección guardada de esta persona en este taller. Si mientras
  /// tanto eligió otra, manda la nueva. Nunca lanza.
  Future<void> _loadModelChoice(ErpAuthorityScopeKey? scope) async {
    if (scope == null) return;
    try {
      final stored = await _usage.loadModelChoice();
      if (_scope.key != scope || _modelChoiceTouched || stored == null) return;
      if (stored != _modelChoice) {
        _modelChoice = stored;
        notifyListeners();
      }
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantSession] Model choice unavailable '
            '(${error.runtimeType}).');
      }
    }
  }

  void _resetUsage() {
    _modelChoice = AIAssistantModelChoice.deep;
    _modelChoiceTouched = false;
    _modelOptionsInFlight = false;
    _modelOptionsLoadedAt = null;
    _modelOptionsFailedAt = null;
    _modelNotices = const <ClaudeModelNotice>[];
    _runMeta.clear();
    _canSeeCredit = false;
    _creditStatus = null;
    _creditRequestInFlight = false;
    _creditLoadedAt = null;
    _creditFailedAt = null;
  }

  static bool _isPermissionDenied(Object error) =>
      error is AIAssistantUsageDenied;

  static bool _isCreditExhausted(Object error) =>
      error is AIAgentGatewayException &&
      error.code == 'provider_credit_exhausted';

  static bool _isSpendLimitReached(Object error) =>
      error is AIAgentGatewayException &&
      error.code == 'provider_spend_limit_reached';

  static bool _isClaudeStop(Object error) =>
      _isCreditExhausted(error) || _isSpendLimitReached(error);

  /// Lo que dice el chat cuando el turno no se pudo contestar. Sin crédito de
  /// Claude, o con el tope del mes alcanzado, no es una falla pasajera:
  /// reintentar no sirve hasta que vuelva, así que se dice eso y cuándo
  /// (2026-12-05).
  String _turnFailureText(Object error) {
    if (error is AIAgentGatewayException) {
      final quota = error.quotaNotice;
      if (quota != null) return quota;
    }
    if (_isCreditExhausted(error)) {
      final next = _creditStatus?.nextCreditAt;
      final back = next == null
          ? 'cuando llegue el crédito nuevo'
          : 'el ${formatShortDate(next)}, cuando llega el crédito nuevo';
      return 'Se acabó el crédito de Claude de este mes, así que no puedo '
          'contestar. Vuelvo $back, o antes si quien administra el taller '
          'compra créditos en la Consola de Claude.';
    }
    if (_isSpendLimitReached(error)) {
      final resets = _creditStatus?.workspaceCap?.resetsAt ??
          nextConsoleMonthStart(DateTime.now());
      return 'El ERP llegó a su tope de gasto en Claude de este mes, así que '
          'no puedo contestar. Vuelvo el ${formatComeback(resets)}, cuando se '
          'reinicia el tope, o antes si quien administra el taller lo sube en '
          'la Consola de Claude.';
    }
    return 'No pude procesar esa solicitud ahora. Intenta de nuevo en unos '
        'segundos.';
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
        AIAssistantApprovalAction.createStockEvent =>
          result.kind == 'stock_event' &&
              result.destination == AIAssistantDestination.stockNeeds &&
              result.entityRef == null,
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
    _resetUsage();
    _transcript.clear();
    _shownProof = null;
    _forgetBeforeReport();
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
    _stopTurnProgress();
    _resolutionToken++;
    _scope.bind(userId: null, tenantId: null);
    _scope.invalidate();
    _engine?.resetChat();
    _engine = null;
    _transcript.clear();
    _forgetBeforeReport();
    _isSending = false;
    _approvalInFlightId = null;
    _approvalDecisionInFlight = null;
    _approvalErrors.clear();
    super.dispose();
  }

  void _forgetBeforeReport() {
    _beforeReport?.engine?.resetChat();
    _beforeReport = null;
  }
}
