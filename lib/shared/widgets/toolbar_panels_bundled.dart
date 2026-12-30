import 'package:flutter/material.dart';

import '../../modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import '../../modules/ai_assistant/widgets/ai_assistant_header_actions.dart';
import '../../modules/ai_assistant/widgets/ai_assistant_panel.dart';
import '../../modules/ai_assistant/widgets/ai_chat_bubble.dart';
import '../../modules/bikeshop/models/bikeshop_models.dart';
import '../../modules/hr/pages/kiosk_mode_page.dart';
import '../../modules/purchases/widgets/stock_needs_panel.dart';
import '../../modules/storage/widgets/app_files_panel.dart';
import '../services/program_part.dart';
import '../services/right_toolbar_service.dart';
import 'calculator_panel.dart';
import 'global_search/global_search_panel.dart';
import 'notifications_panel.dart';
import 'query_performance_gauge.dart';
import 'quick_access_expense_rail.dart';
import 'quick_bike_finder_panel.dart';
import 'quick_messages_panel.dart';
import 'quick_sale_panel.dart';
import 'quick_supplier_messages_panel.dart';
import 'quick_task_panel.dart';
import 'quick_team_messages_panel.dart';

/// Aquí no hay nada que bajar: viene con la app.
const List<ProgramPart> toolbarPanelParts = [];

/// El panel de [tool]. El del asistente necesita lo que hay en pantalla: es
/// [assistantToolbarPanel].
Widget toolbarPanel(ToolbarTool tool) => switch (tool) {
      ToolbarTool.notifications => const NotificationsToolbarPanel(),
      ToolbarTool.newJob => const SizedBox.shrink(),
      ToolbarTool.bikeFinder => const QuickBikeFinderPanel(),
      ToolbarTool.aiAssistant => assistantToolbarPanel(jobs: const []),
      ToolbarTool.team => const QuickTeamMessagesPanel(),
      ToolbarTool.messages => const QuickMessagesPanel(),
      ToolbarTool.supplierMessages => const QuickSupplierMessagesPanel(),
      ToolbarTool.storage => const AppFilesPanel(
          compact: true,
          showHeader: false,
        ),
      ToolbarTool.fileRunner => const AppFilesPanel(
          compact: true,
          showHeader: false,
          runnerMode: true,
        ),
      ToolbarTool.kiosk => const KioskModePage(embedded: true, compact: true),
      ToolbarTool.quickSale => const QuickSalePanel(),
      ToolbarTool.expenses => const QuickAccessExpenseRail(embedded: true),
      ToolbarTool.purchases => const StockNeedsPanel(),
      ToolbarTool.tasks => const QuickTaskPanel(),
      ToolbarTool.calculator => const CalculatorPanel(),
      ToolbarTool.performance => const QueryPerformanceToolbarPanel(),
    };

/// El asistente, con los trabajos que se están viendo.
Widget assistantToolbarPanel({
  required List<MechanicJob> jobs,
  bool jobsAreCurrentView = false,
  String? jobsScopeLabel,
}) =>
    AIAssistantPanel(
      conversation: AIChatPanel(
        jobs: jobs,
        jobsAreCurrentView: jobsAreCurrentView,
        jobsScopeLabel: jobsScopeLabel,
      ),
    );

/// Lo que el asistente pone en el encabezado de la barra: qué cosa de «Hoy» es
/// la abierta, las flechas a la de al lado, y el modelo con su crédito.
Widget todaySheetTitle({TextStyle? style}) =>
    AgentTodaySheetTitle(style: style);

Widget todaySheetArrows() => const AgentTodaySheetArrows();

Widget assistantHeaderActions({required double room}) =>
    AIAssistantHeaderActions(room: room);

/// La bandeja de [tool] en la pantalla de Mensajes del teléfono, que pone su
/// propio título.
Widget compactInboxPanel(
  ToolbarTool tool, {
  required ValueChanged<bool> onConversationVisibilityChanged,
}) =>
    switch (tool) {
      ToolbarTool.team => QuickTeamMessagesPanel(
          key: const ValueKey('compact-messages-team'),
          onConversationVisibilityChanged: onConversationVisibilityChanged,
        ),
      ToolbarTool.supplierMessages => QuickSupplierMessagesPanel(
          key: const ValueKey('compact-messages-suppliers'),
          showTitle: false,
          onConversationVisibilityChanged: onConversationVisibilityChanged,
        ),
      _ => QuickMessagesPanel(
          key: const ValueKey('compact-messages-customers'),
          showTitle: false,
          onConversationVisibilityChanged: onConversationVisibilityChanged,
        ),
    };

/// El contenido del buscador, con lo que ya se tecleó en [sharedText].
Widget globalSearchPanel({TextEditingController? sharedText}) =>
    GlobalSearchPanel(sharedText: sharedText);
