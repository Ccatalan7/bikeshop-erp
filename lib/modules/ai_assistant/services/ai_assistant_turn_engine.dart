import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../crm/services/customer_service.dart';
import '../../inventory/services/inventory_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../../sales/services/sales_service.dart';
import '../../tasks/services/task_service.dart';
import '../models/ai_assistant_image_attachment.dart';
import '../models/ai_assistant_reference.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../models/ai_assistant_usage.dart';

/// Provider-independent boundary owned by the assistant session.
///
/// Implementations may coordinate deterministic read models, a model provider
/// and authorized tools. The session does not depend on any of those details.
abstract interface class AIAssistantTurnEngine {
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

    /// En modo «Reportar un problema», dónde estaba quien reporta. Un motor
    /// que no sabe preparar reportes no recibe uno (ver
    /// [AIAssistantTurnEngine.supportsProblemReports]).
    AIAssistantReportContext? reportContext,

    /// El modelo que eligió la persona en el selector del panel. Un motor sin
    /// servidor lo ignora.
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  });

  /// Si este motor puede conversar un reporte de problema hasta acordarlo.
  bool get supportsProblemReports;

  void resetChat();
}

/// Optional capability of the gateway runtime (20261213010000): a turn that
/// carries screenshots. The session offers to attach only when its engine
/// implements this; the legacy engine never receives an image.
abstract interface class AIAssistantImageTurnEngine {
  Future<AIAssistantResponse> sendMessageWithImages(
    String message, {
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  });
}

/// Un motor que lleva registros citados al servidor (20261223010000). El panel
/// sólo ofrece citar cuando el motor de la sesión lo es.
abstract interface class AIAssistantReferenceTurnEngine {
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
  });
}

/// Optional direct-command capability implemented only by the governed
/// gateway runtime. The legacy model engine remains source-compatible and can
/// never receive an approval by accident.
abstract interface class AIAssistantApprovalTurnEngine {
  Future<AIAssistantApprovalResolution> resolveApproval(
    AIAssistantApprovalRef approval,
    AIAssistantApprovalDecision decision, {
    required AIAssistantTurnAuthority authority,
  });
}

/// Optional capability of the gateway runtime: which model answers each
/// option of the panel's model picker, and at what price.
abstract interface class AIAssistantModelCatalog {
  Future<List<AIAssistantModelOption>> modelOptions();
}

/// Optional capability of the gateway runtime: what the turn in flight is
/// doing and the answer while it is written. A turn engine without it simply
/// answers once, at the end.
abstract interface class AIAssistantTurnProgressSource {
  /// Events of the turn in flight only; nothing is replayed to a late
  /// listener and nothing here is ever the answer.
  Stream<AIAssistantTurnProgress> get turnProgress;
}
