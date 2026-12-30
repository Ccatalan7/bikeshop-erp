import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_usage_repository.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';

/// A coherent ERP profile for one user and one taller.
CurrentUserProfile aiTestProfile({
  String userId = 'user-test',
  String tenantId = 'tenant-test',
  String role = 'owner',
  Map<String, bool> permissions = const {'manage_users': true},
}) {
  return CurrentUserProfile(
    userId: userId,
    email: '$userId@vinabike.cl',
    emailVerified: true,
    displayName: 'Persona de prueba',
    tenantId: tenantId,
    tenantName: 'Taller de prueba',
    tenantSubdomain: null,
    role: role,
    permissions: permissions,
    employeeLinkState: EmployeeLinkState.unlinked,
    employee: null,
  );
}

/// Builds a session and drives it to `ready` through the **real**
/// [AIAssistantSessionService.synchronize].
///
/// There is deliberately no shortcut constructor on the service: a test that
/// installs a ready session by fiat proves nothing about the path production
/// actually takes to get there, and that path — auth, tenant, profile, all
/// three agreeing — is the whole point of the boundary.
Future<AIAssistantSessionService> boundAiSession({
  String userId = 'user-test',
  String tenantId = 'tenant-test',
  String role = 'owner',
  Map<String, bool> permissions = const {'manage_users': true},
  AIAssistantService Function()? engineFactory,
  AIAssistantUsageRepository Function()? usageRepositoryFactory,
}) async {
  final session = AIAssistantSessionService(
    engineFactory: engineFactory,
    usageRepositoryFactory: usageRepositoryFactory ??
        () => const SilentAIAssistantUsageRepository(),
  );
  await session.synchronize(
    authUserId: userId,
    profile: aiTestProfile(
      userId: userId,
      tenantId: tenantId,
      role: role,
      permissions: permissions,
    ),
    profileIsLoading: false,
    profileLoadIssue: null,
    cachedTenantId: tenantId,
    resolveTenantId: () async => tenantId,
  );
  return session;
}

/// Un repositorio que no toca la red: la base «dice» que la persona no
/// administra (el medidor no aparece), no hay detalles de respuestas y el
/// modelo elegido no se guarda. Las pruebas del medidor y del selector pasan
/// el suyo.
class SilentAIAssistantUsageRepository implements AIAssistantUsageRepository {
  const SilentAIAssistantUsageRepository();

  @override
  Future<AIAssistantModelChoice?> loadModelChoice() async => null;

  @override
  Future<void> storeModelChoice(AIAssistantModelChoice choice) async {}

  @override
  Future<ClaudeCreditStatus> creditStatus() =>
      Future<ClaudeCreditStatus>.error(const AIAssistantUsageDenied());

  @override
  Future<ClaudeCreditStatus> setCreditAnchor(double? balanceUsd) =>
      Future<ClaudeCreditStatus>.error(const AIAssistantUsageDenied());

  @override
  Future<ClaudeCreditStatus> setCreditPlan(double monthlyUsd, int creditDay) =>
      Future<ClaudeCreditStatus>.error(const AIAssistantUsageDenied());

  @override
  Future<ClaudeCreditStatus> setWorkspaceCap(double? capUsd) =>
      Future<ClaudeCreditStatus>.error(const AIAssistantUsageDenied());

  @override
  Future<List<ClaudeModelNotice>> modelNotices() async =>
      const <ClaudeModelNotice>[];

  @override
  Future<List<AIAssistantRunMeta>> runMeta(List<String> runIds) async =>
      const <AIAssistantRunMeta>[];
}

/// Un motor que lleva imágenes y anota lo que le llega.
class RecordingAiEngine extends AIAssistantService
    implements AIAssistantImageTurnEngine {
  final said = <String>[];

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
  }) async {
    said.add(message);
    return const AIAssistantResponse(text: 'Respuesta.');
  }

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
  }) async {
    said.add(message);
    return const AIAssistantResponse(text: 'Respuesta.');
  }
}
