import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../crm/services/customer_service.dart';
import '../../inventory/services/inventory_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../../sales/services/sales_service.dart';
import '../../tasks/services/task_service.dart';
import '../models/ai_agent_gateway_contracts.dart';
import '../models/ai_assistant_client_tool.dart';
import '../models/ai_assistant_image_attachment.dart';
import '../models/ai_assistant_reference.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../models/ai_assistant_usage.dart';
import 'ai_agent_gateway_client.dart';
import 'ai_assistant_turn_engine.dart';

class GatewayAIAssistantTurnEngine
    implements
        AIAssistantTurnEngine,
        AIAssistantImageTurnEngine,
        AIAssistantReferenceTurnEngine,
        AIAssistantApprovalTurnEngine,
        AIAssistantModelCatalog,
        AIAssistantTurnProgressSource {
  GatewayAIAssistantTurnEngine({
    AIAgentGatewayClient? client,
    String Function()? idFactory,
    AIAssistantClientToolRunner? clientToolRunner,
  })  : _client = client ?? AIAgentGatewayClient(),
        _idFactory = idFactory ?? const Uuid().v4,
        _clientToolRunner = clientToolRunner;

  final AIAgentGatewayClient _client;
  final String Function() _idFactory;

  /// Lo que esta app sabe hacer cuando el servidor se lo pide en medio de una
  /// respuesta (leer el portal de un proveedor en el navegador del ERP). Sin
  /// esto no se declara nada y el turno es el de siempre.
  final AIAssistantClientToolRunner? _clientToolRunner;

  String? _threadId;
  ErpAuthorityScopeKey? _authorityScope;
  Completer<void>? _inFlightAbort;
  String? _replayRequestId;
  String? _replaySignature;

  /// Una confirmación con resultado incierto se reintenta con su mismo
  /// `clientActionId`, para leer lo que ya pasó. Va por aprobación: con un
  /// solo lugar, confirmar la segunda tarjeta borraba el de la primera, y su
  /// reintento iba con otro id y el servidor contestaba 409 (2026-12-12,
  /// reportes 6 y 7).
  final Map<String, ({String signature, String actionId})> _approvalReplays =
      <String, ({String signature, String actionId})>{};
  int _generation = 0;

  /// Lo que cuenta el turno en curso (2026-12-05). Un evento de un turno ya
  /// reemplazado ([resetChat]) no se publica.
  final StreamController<AIAssistantTurnProgress> _progress =
      StreamController<AIAssistantTurnProgress>.broadcast();

  @override
  Stream<AIAssistantTurnProgress> get turnProgress => _progress.stream;

  @override
  Future<AIAssistantResponse> sendMessage(
    String message, {
    List<MechanicJob>? jobs,
    CustomerService? customerService,
    InventoryService? inventoryService,
    BikeshopService? bikeshopService,
    bool jobsAreCurrentView = false,
    String? jobSummaryScopeLabel,
    PurchaseService? purchaseService,
    SalesService? salesService,
    bool allowJobCacheFallback = true,
    bool visibleJobsSourceUnavailable = false,
    TaskService? taskService,
    required AIAssistantTurnAuthority authority,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) =>
      _send(
        message,
        images: const <AIAssistantImageAttachment>[],
        authority: authority,
        jobs: jobs,
        jobsAreCurrentView: jobsAreCurrentView,
        visibleJobsSourceUnavailable: visibleJobsSourceUnavailable,
        reportContext: reportContext,
        modelChoice: modelChoice,
      );

  @override
  Future<AIAssistantResponse> sendMessageWithImages(
    String message, {
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) =>
      _send(
        message,
        images: images,
        authority: authority,
        jobs: jobs,
        jobsAreCurrentView: jobsAreCurrentView,
        visibleJobsSourceUnavailable: visibleJobsSourceUnavailable,
        reportContext: reportContext,
        modelChoice: modelChoice,
      );

  @override
  Future<AIAssistantResponse> sendMessageWithReferences(
    String message, {
    required List<AIAssistantReference> references,
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) =>
      _send(
        message,
        images: images,
        references: references,
        authority: authority,
        jobs: jobs,
        jobsAreCurrentView: jobsAreCurrentView,
        visibleJobsSourceUnavailable: visibleJobsSourceUnavailable,
        reportContext: reportContext,
        modelChoice: modelChoice,
      );

  Future<AIAssistantResponse> _send(
    String message, {
    required List<AIAssistantImageAttachment> images,
    List<AIAssistantReference> references = const <AIAssistantReference>[],
    required AIAssistantTurnAuthority authority,
    required List<MechanicJob>? jobs,
    required bool jobsAreCurrentView,
    required bool visibleJobsSourceUnavailable,
    required AIAssistantReportContext? reportContext,
    required AIAssistantModelChoice modelChoice,
  }) async {
    if (_inFlightAbort != null) {
      throw const AIAgentGatewayException(code: 'turn_in_progress');
    }
    final boundScope = _authorityScope;
    if (boundScope != null && boundScope != authority.scope) {
      throw const AIAgentGatewayException(code: 'authority_changed');
    }
    _authorityScope ??= authority.scope;

    // El contexto se arma antes de marcar el turno en curso: si fuera
    // inválido, la excepción no deja al motor creyendo que hay una pregunta
    // en vuelo (antes, cada mensaje siguiente fallaba con turn_in_progress).
    final viewContext = reportContext != null
        ? AIAgentGatewayViewContext.problemReport(
            AIAgentGatewayProblemReportContext(
              screen: reportContext.screen,
              route: reportContext.route,
              appVersion: reportContext.appVersion,
              platform: reportContext.platform,
            ),
          )
        : _projectViewContext(
            jobs: jobs ?? const <MechanicJob>[],
            jobsAreCurrentView: jobsAreCurrentView,
            visibleJobsSourceUnavailable: visibleJobsSourceUnavailable,
          );
    final requestThreadId = _threadId;
    // El modelo es parte de la pregunta: reintentar con otro modelo es otra
    // pregunta y lleva otro id, no la repetición de la anterior.
    final replaySignature = jsonEncode(<String, Object?>{
      'threadId': requestThreadId,
      'message': message.trim(),
      'viewContext': viewContext.toJson(),
      'modelRole': modelChoice.name,
      // Otras imágenes con el mismo texto son otra pregunta.
      if (images.isNotEmpty)
        'images': images.map((image) => image.sha256).toList(),
      // Dos clientes con el mismo nombre dan el mismo texto y no la misma
      // pregunta.
      if (references.isNotEmpty)
        'references': [
          for (final reference in references) reference.toWireJson(),
        ],
    });
    final String clientRequestId;
    if (_replaySignature == replaySignature && _replayRequestId != null) {
      clientRequestId = _replayRequestId!;
    } else {
      _replayRequestId = null;
      _replaySignature = null;
      clientRequestId = _idFactory();
    }
    final request = AIAgentGatewayRequest(
      clientRequestId: clientRequestId,
      threadId: requestThreadId,
      message: message,
      viewContext: viewContext,
      modelChoice: modelChoice,
      images: images,
      references: references,
    );
    // El turno se marca en curso recién con el pedido armado: un pedido
    // inválido (más imágenes de las que caben) no deja al motor creyendo que
    // hay una pregunta en vuelo.
    final generation = _generation;
    final abort = Completer<void>();
    _inFlightAbort = abort;
    try {
      final response = await _client.complete(
        request,
        abortTrigger: abort.future,
        // Por partes sólo si alguien mira: sin panel escuchando, la
        // respuesta llega entera como siempre.
        onProgress: _progress.hasListener
            ? (progress) {
                if (generation == _generation && !_progress.isClosed) {
                  _progress.add(progress);
                }
              }
            : null,
        clientToolRunner: _clientToolRunner,
      );
      if (generation != _generation) {
        throw const AIAgentGatewayException(code: 'request_aborted');
      }
      if (requestThreadId != null && response.threadId != requestThreadId) {
        throw const AIAgentGatewayContractException();
      }
      _threadId = response.threadId;
      _clearReplayCandidate(clientRequestId);
      return response.toAssistantResponse();
    } on AIAgentGatewayException catch (error) {
      if (generation == _generation &&
          (error.outcomeUnknown || error.code == 'run_in_progress')) {
        _replayRequestId = clientRequestId;
        _replaySignature = replaySignature;
      } else {
        _clearReplayCandidate(clientRequestId);
      }
      rethrow;
    } on AIAgentGatewayContractException {
      if (generation == _generation) {
        // A malformed 2xx response may have followed a committed run. Preserve
        // the exact id so the next identical turn can recover its replay.
        _replayRequestId = clientRequestId;
        _replaySignature = replaySignature;
      }
      rethrow;
    } finally {
      if (identical(_inFlightAbort, abort)) _inFlightAbort = null;
    }
  }

  /// Qué modelo atiende cada opción del selector y su precio. No toca el
  /// hilo ni el turno en curso: es una lectura aparte.
  @override
  Future<List<AIAssistantModelOption>> modelOptions() =>
      _client.fetchModels(abortTrigger: Completer<void>().future);

  @override
  Future<AIAssistantApprovalResolution> resolveApproval(
    AIAssistantApprovalRef approval,
    AIAssistantApprovalDecision decision, {
    required AIAssistantTurnAuthority authority,
  }) async {
    if (_inFlightAbort != null) {
      throw const AIAgentGatewayException(code: 'turn_in_progress');
    }
    if (approval.state != AIAssistantApprovalState.pending) {
      throw const AIAgentGatewayException(code: 'approval_invalid');
    }
    final boundScope = _authorityScope;
    if (boundScope != null && boundScope != authority.scope) {
      throw const AIAgentGatewayException(code: 'authority_changed');
    }
    _authorityScope ??= authority.scope;

    final generation = _generation;
    final abort = Completer<void>();
    _inFlightAbort = abort;
    final replaySignature = jsonEncode(<String, Object?>{
      'approvalId': approval.id,
      'approvalAction': approval.action.name,
      'decision': decision.name,
    });
    final replay = _approvalReplays[approval.id];
    final String clientActionId;
    if (replay != null && replay.signature == replaySignature) {
      clientActionId = replay.actionId;
    } else {
      _approvalReplays.remove(approval.id);
      clientActionId = _idFactory();
    }
    final request = AIAgentGatewayApprovalRequest(
      approvalId: approval.id,
      decision: decision,
      clientActionId: clientActionId,
    );
    try {
      final response = await _client.resolveApproval(
        request,
        abortTrigger: abort.future,
      );
      if (generation != _generation) {
        throw const AIAgentGatewayException(code: 'request_aborted');
      }
      if (response.approvalId != approval.id ||
          response.clientActionId != clientActionId) {
        throw const AIAgentGatewayContractException();
      }
      _clearApprovalReplayCandidate(approval.id, clientActionId);
      return response.toResolution();
    } on AIAgentGatewayException catch (error) {
      if (generation == _generation && error.outcomeUnknown) {
        _approvalReplays[approval.id] =
            (signature: replaySignature, actionId: clientActionId);
      } else {
        _clearApprovalReplayCandidate(approval.id, clientActionId);
      }
      rethrow;
    } on AIAgentGatewayContractException {
      if (generation == _generation) {
        // A malformed success may follow a committed task creation. Preserve
        // the action id so the exact retry can only read back that outcome.
        _approvalReplays[approval.id] =
            (signature: replaySignature, actionId: clientActionId);
      }
      rethrow;
    } finally {
      if (identical(_inFlightAbort, abort)) _inFlightAbort = null;
    }
  }

  void _clearReplayCandidate(String requestId) {
    if (_replayRequestId != requestId) return;
    _replayRequestId = null;
    _replaySignature = null;
  }

  void _clearApprovalReplayCandidate(String approvalId, String actionId) {
    if (_approvalReplays[approvalId]?.actionId != actionId) return;
    _approvalReplays.remove(approvalId);
  }

  AIAgentGatewayViewContext _projectViewContext({
    required List<MechanicJob> jobs,
    required bool jobsAreCurrentView,
    required bool visibleJobsSourceUnavailable,
  }) {
    if (visibleJobsSourceUnavailable) {
      return AIAgentGatewayViewContext.rejected();
    }
    if (!jobsAreCurrentView) return AIAgentGatewayViewContext.none();
    // An empty client list is not proof that the server-side workshop view is
    // empty, so do not manufacture a verified workshop context from it.
    if (jobs.isEmpty) return AIAgentGatewayViewContext.none();

    final ids = <String>[];
    final seen = <String>{};
    var omitted = false;
    for (final job in jobs) {
      final id = job.id?.trim();
      if (id == null || !isAIAgentGatewayOpaqueId(id) || !seen.add(id)) {
        omitted = true;
        continue;
      }
      if (ids.length >= aiAgentGatewayMaxVisibleJobIds) {
        omitted = true;
        continue;
      }
      ids.add(id);
    }
    if (ids.isEmpty) return AIAgentGatewayViewContext.rejected();
    return AIAgentGatewayViewContext(
      kind: AIAgentGatewayViewContextKind.workshopJobs,
      jobIds: ids,
      truncated: omitted,
    );
  }

  @override
  bool get supportsProblemReports => true;

  @override
  void resetChat() {
    _generation++;
    final abort = _inFlightAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _inFlightAbort = null;
    _threadId = null;
    _authorityScope = null;
    _replayRequestId = null;
    _replaySignature = null;
    _approvalReplays.clear();
  }
}
