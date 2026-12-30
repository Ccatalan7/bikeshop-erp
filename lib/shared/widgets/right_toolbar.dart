import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../modules/hr/pages/kiosk_mode_page.dart';
import '../../modules/ai_assistant/services/agent_today_controller.dart';
import '../../modules/ai_assistant/services/ai_assistant_context_service.dart';
import '../../modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import '../../modules/ai_assistant/widgets/ai_assistant_header_actions.dart';
import '../../modules/ai_assistant/widgets/ai_assistant_panel.dart';
import '../../modules/ai_assistant/widgets/ai_chat_bubble.dart';
import '../../modules/messaging/providers/chat_provider.dart';
import '../../modules/messaging/services/team_people.dart';
import '../../modules/messaging/utils/chat_inbox.dart';
import '../../modules/purchases/widgets/stock_needs_panel.dart';
import '../../modules/storage/widgets/app_files_panel.dart';
import '../../modules/tasks/services/task_service.dart';
import '../../modules/settings/services/appearance_service.dart';
import '../guides/app_guide.dart';
import '../services/notification_service.dart';
import '../services/query_performance_service.dart';
import '../services/desktop_update_service.dart';
import '../services/current_user_profile_service.dart';
import '../services/right_toolbar_service.dart';
import '../services/unsaved_work.dart';
import '../services/workspace_manager.dart';
import '../themes/vinabike_theme_roles.dart';
import '../utils/responsive_viewport.dart';
import 'calculator_panel.dart';
import 'compact_messages_host.dart';
import 'copyable_text_scope.dart';
import 'notifications_panel.dart';
import 'query_performance_gauge.dart';
import 'quick_bike_finder_panel.dart';
import 'quick_access_expense_rail.dart';
import 'quick_messages_panel.dart';
import 'quick_sale_panel.dart';
import 'quick_supplier_messages_panel.dart';
import 'quick_team_messages_panel.dart';
import 'quick_task_panel.dart';
import 'right_toolbar_glass_surface.dart';
import 'toolbar_tool_presentation.dart';
import 'workspace_shell_scope.dart';

/// One tool button of the right toolbar rail.
///
/// Both rails render it: the collapsed rail and the mini-rail that stays
/// visible while a panel is open. They used to be two copies of the same
/// tree, and the accessibility fix only reached one of them — the collapsed
/// one, which is not the rail an operator is looking at while using the
/// assistant.
///
/// The name lives here because a `Tooltip` contributes a semantics *hint*, not
/// a *name*: with only the tooltip, every tool in the rail was an unnamed
/// button, and the assistant had no reachable label at all.
class RightToolbarToolButton extends StatelessWidget {
  const RightToolbarToolButton({
    super.key,
    required this.tool,
    required this.selected,
    required this.waitDuration,
    required this.onTap,
    required this.decoration,
    required this.icon,
  });

  final ToolbarTool tool;
  final bool selected;
  final Duration waitDuration;
  final VoidCallback onTap;
  final BoxDecoration decoration;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tool.toolbarPresentation.title,
      preferBelow: false,
      waitDuration: waitDuration,
      // The Semantics below already names the control; leaving the tooltip in
      // the tree too announces the same words twice, as name and as hint.
      excludeFromSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          selected: selected,
          label: '${tool.toolbarPresentation.title}, herramienta',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            hoverColor: theme.colorScheme.onSurface.withValues(alpha: 0.06),
            focusColor: theme.colorScheme.primary.withValues(alpha: 0.12),
            child: Container(
              width: 40,
              height: 40,
              margin: const EdgeInsets.symmetric(
                vertical: 4,
                horizontal: 4,
              ),
              decoration: decoration,
              child: icon,
            ),
          ),
        ),
      ),
    );
  }
}

enum RightToolbarPresentation {
  desktopRail,
  compactWorkspace,
}

/// A Zoho Books-style right sidebar toolbar.
///
/// In its **collapsed** state it shows a narrow vertical icon bar (~48px).
/// Tapping an icon **expands** the toolbar to a resizable width, revealing the
/// selected tool's panel. A close button collapses it back.
class RightToolbar extends StatefulWidget {
  const RightToolbar({
    super.key,
    this.presentation = RightToolbarPresentation.desktopRail,
  });

  const RightToolbar.compactWorkspace({super.key})
      : presentation = RightToolbarPresentation.compactWorkspace;

  static const double collapsedWidth = 48.0;

  /// Deja a la vista la página del espacio de trabajo en el teléfono, donde la
  /// herramienta abierta o la pantalla de Mensajes la tapan entera, y devuelve
  /// cómo reabrirla al volver. Nulo si nada la tapaba: en escritorio, siempre.
  static VoidCallback? uncoverWorkspace(BuildContext context) {
    if (!ResponsiveViewport.usesCompactShell(context)) return null;
    final toolbar = context.read<RightToolbarService>();
    final tool = toolbar.activeTool;
    CompactMessagesHost.yieldTo(Navigator.of(context, rootNavigator: true));
    if (tool == null) return null;
    toolbar.close();
    final workspaces = context.read<WorkspaceManager>();
    final workspace = workspaces.activeWorkspace;
    return () {
      // Si mientras tanto abrieron otra cosa, o cambiaron de espacio, manda
      // eso.
      if (toolbar.activeTool == null &&
          identical(workspaces.activeWorkspace, workspace)) {
        toolbar.openTool(tool);
      }
    };
  }

  final RightToolbarPresentation presentation;

  @override
  State<RightToolbar> createState() => _RightToolbarState();
}

class _RightToolbarState extends State<RightToolbar>
    with HoldsUnsavedWork<RightToolbar> {
  /// Junta un chat, una tarea, un gasto rápido: lo que alguien dejó escrito en
  /// cualquiera de ellos.
  @override
  bool get holdsUnsavedWork => hasTypedTextWithin(context);

  /// Los chats, la venta, el gasto rápido y las tareas guardan lo suyo a nombre de quien
  /// lo escribe; lo demás que se escribe aquí son búsquedas.
  @override
  String? get lostToAnother =>
      switch (context.read<RightToolbarService>().activeTool) {
        ToolbarTool.aiAssistant => _placeName(ToolbarTool.aiAssistant),
        _ => '',
      };

  /// El nombre de lo abierto en [tool], para decir qué quedaría sin guardar.
  String _placeName(ToolbarTool tool) => tool == ToolbarTool.aiAssistant &&
          context.read<RightToolbarService>().assistantTab !=
              AssistantTab.conversation
      ? 'Hoy'
      : tool.toolbarPresentation.title;

  double _expandedWidth = 380.0;
  bool _isResizing = false;
  late final Map<ToolbarTool, GlobalKey> _panelKeys = {
    for (final tool in ToolbarTool.values)
      tool: GlobalKey(debugLabel: 'right-toolbar-panel-${tool.name}'),
  };

  static const double _minWidth = 320.0;
  static const double _absoluteMaxWidth = 1600.0;
  static const double _maxWindowFraction = 0.82;
  static const double _fileRunnerPreferredWidth = 640.0;
  static const double _collapsedWidth = RightToolbar.collapsedWidth;
  static const String _prefKey = 'right_toolbar_width';

  @override
  void initState() {
    super.initState();
    _loadWidth();
    NotificationService()
        .unreadNotificationsCount
        .addListener(_onUnreadNotificationsChanged);
    TeamPeople.shared.addListener(_onTeamChanged);
    _watchToday();
  }

  /// La bandeja del equipo aparece cuando la base dice que está puesta, y su
  /// número cambia con lo que espera en ella.
  void _onTeamChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant RightToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Una ventana que se agranda pasa del teléfono al escritorio con la misma
    // barra.
    if (oldWidget.presentation != widget.presentation) _watchToday();
  }

  /// En el teléfono el número va en la barra de arriba, que lo mantiene ella.
  void _watchToday() {
    final rail = widget.presentation == RightToolbarPresentation.desktopRail;
    if (rail == (_agentToday != null)) return;
    if (rail) {
      _agentToday = context.read<AgentTodayController?>()?..watch();
    } else {
      _agentToday!.unwatch();
      _agentToday = null;
    }
  }

  @override
  void dispose() {
    NotificationService()
        .unreadNotificationsCount
        .removeListener(_onUnreadNotificationsChanged);
    TeamPeople.shared.removeListener(_onTeamChanged);
    _agentToday?.unwatch();
    super.dispose();
  }

  void _onUnreadNotificationsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadWidth() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble(_prefKey);
    if (saved != null && mounted) {
      setState(
        () => _expandedWidth =
            saved.clamp(_minWidth, _absoluteMaxWidth).toDouble(),
      );
    }
  }

  double _effectiveMaxWidth(BuildContext context) {
    final windowLimit = MediaQuery.sizeOf(context).width * _maxWindowFraction;
    return windowLimit.clamp(_minWidth, _absoluteMaxWidth).toDouble();
  }

  Future<void> _saveWidth() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefKey, _expandedWidth);
  }

  void _selectTool(ToolbarTool tool) {
    final presentation = tool.toolbarPresentation;
    final route = presentation.route;
    if (route != null) {
      context.read<WorkspaceManager>().navigateActiveWorkspace(route);
      return;
    }
    final toolbarService = context.read<RightToolbarService>();
    if (tool == ToolbarTool.fileRunner &&
        toolbarService.activeTool != tool &&
        _expandedWidth < _fileRunnerPreferredWidth) {
      setState(
        () => _expandedWidth = _fileRunnerPreferredWidth
            .clamp(_minWidth, _effectiveMaxWidth(context))
            .toDouble(),
      );
    }
    toolbarService.toggleTool(tool);
  }

  void _close() {
    context.read<RightToolbarService>().close();
  }

  Widget _toolPanel(ToolbarTool tool) {
    switch (tool) {
      case ToolbarTool.notifications:
        return const NotificationsToolbarPanel();
      case ToolbarTool.newJob:
        return const SizedBox.shrink();
      case ToolbarTool.bikeFinder:
        return const QuickBikeFinderPanel();
      case ToolbarTool.aiAssistant:
        final aiContext = context.watch<AIAssistantContextService>();
        final useJobsContext = aiContext.hasVisibleJobsContext;
        if (kDebugMode) {
          debugPrint('[AI_CTX] Assistant panel context resolved.');
        }
        return AIAssistantPanel(
          conversation: AIChatPanel(
            jobs: useJobsContext ? aiContext.visibleJobs : const [],
            jobsAreCurrentView: useJobsContext,
            jobsScopeLabel:
                useJobsContext ? aiContext.visibleJobsScopeLabel : null,
          ),
        );
      case ToolbarTool.team:
        return const QuickTeamMessagesPanel();
      case ToolbarTool.messages:
        return const QuickMessagesPanel();
      case ToolbarTool.supplierMessages:
        return const QuickSupplierMessagesPanel();
      case ToolbarTool.storage:
        return const AppFilesPanel(compact: true, showHeader: false);
      case ToolbarTool.fileRunner:
        return const AppFilesPanel(
          compact: true,
          showHeader: false,
          runnerMode: true,
        );
      case ToolbarTool.kiosk:
        return const KioskModePage(
          embedded: true,
          compact: true,
        );
      case ToolbarTool.quickSale:
        return const QuickSalePanel();
      case ToolbarTool.expenses:
        return const QuickAccessExpenseRail(embedded: true);
      case ToolbarTool.purchases:
        return const StockNeedsPanel();
      case ToolbarTool.tasks:
        return const QuickTaskPanel();
      case ToolbarTool.calculator:
        return const CalculatorPanel();
      case ToolbarTool.performance:
        return const QueryPerformanceToolbarPanel();
    }
  }

  /// La página abierta encima del panel de [tool], con su nombre: el
  /// encabezado la nombra y su flecha vuelve a lo que había debajo.
  String? _pageTitle(ToolbarTool tool) {
    if (tool != ToolbarTool.aiAssistant) return null;
    return switch (context.read<RightToolbarService>().assistantTab) {
      AssistantTab.settings => 'Ajustes',
      AssistantTab.chats => 'Claude en los chats',
      AssistantTab.item => 'Hoy',
      AssistantTab.handoff => 'Pasar pendientes',
      AssistantTab.proof => 'Comprobante',
      AssistantTab.today || AssistantTab.conversation => null,
    };
  }

  /// En la ficha de una cosa de «Hoy», primero se vuelve del paso abierto.
  void _closePage() {
    final toolbar = context.read<RightToolbarService>();
    if (toolbar.assistantTab == AssistantTab.item &&
        (context.read<AgentTodayController?>()?.sheet.back() ?? false)) {
      return;
    }
    toolbar.closeAssistantPage();
  }

  /// El nombre de lo abierto. La ficha de una cosa de «Hoy» dice además cuál es
  /// de cuántas.
  Widget _headerTitle(ToolbarTool tool, String? pageTitle, TextStyle? style) {
    if (pageTitle != null &&
        context.read<RightToolbarService>().assistantTab == AssistantTab.item) {
      return AgentTodaySheetTitle(style: style);
    }
    return Text(
      pageTitle ?? tool.toolbarPresentation.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  /// Las flechas para mirar la de al lado, en la ficha de una cosa de «Hoy».
  bool _hasSheetArrows(ToolbarTool tool) =>
      tool == ToolbarTool.aiAssistant &&
      context.read<RightToolbarService>().assistantTab == AssistantTab.item;

  Widget _stableToolPanel(ToolbarTool tool) {
    return KeyedSubtree(
      key: _panelKeys[tool],
      // El panel no es una página: lleva su propia zona de texto copiable.
      child: UnsavedPlace(
        name: _placeName(tool),
        child: CopyableTextScope(child: _toolPanel(tool)),
      ),
    );
  }

  TaskService? _taskServiceForBadges;

  /// «Hoy» se mantiene leído mientras la barra está a la vista: su número va
  /// en el ícono del Asistente IA.
  AgentTodayController? _agentToday;

  int _toolBadgeCount(ToolbarTool tool, ChatProvider chatProvider) {
    if (tool == ToolbarTool.notifications) {
      return NotificationService().unreadNotificationsCount.value;
    }
    if (tool == ToolbarTool.aiAssistant) {
      // Lo que no espera.
      return _agentToday?.urgentCount ?? 0;
    }
    if (tool == ToolbarTool.tasks) {
      // Mi bandeja: por aceptar + sin ver, del usuario autenticado.
      return _taskServiceForBadges?.myInboxBadgeCount ?? 0;
    }
    if (tool.isInbox) return chatInboxCount(chatProvider.conversations, tool);
    return 0;
  }

  Widget _buildToolIcon(
    ThemeData theme,
    ToolbarTool tool,
    ChatProvider chatProvider, {
    required double iconSize,
    required Color iconColor,
    required Color badgeBorderColor,
  }) {
    final badgeCount = _toolBadgeCount(tool, chatProvider);
    final badgeLabel = badgeCount > 99 ? '99+' : '$badgeCount';
    final roles = VinabikeThemeRoles.maybeOf(context);
    final badgeColor = tool.isInbox
        ? roles?.success.accent ?? theme.colorScheme.tertiary
        : theme.colorScheme.error;
    final badgeTextColor = tool.isInbox
        ? roles?.success.onAccent ?? theme.colorScheme.onTertiary
        : theme.colorScheme.onError;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Icon(
          tool.toolbarPresentation.icon,
          size: iconSize,
          color: iconColor,
        ),
        if (badgeCount > 0)
          Positioned(
            right: -5,
            top: -5,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: badgeBorderColor,
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: badgeColor.withValues(alpha: 0.24),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                badgeLabel,
                style: TextStyle(
                  color: badgeTextColor,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final toolbarService = context.watch<RightToolbarService>();
    final profileService = context.watch<CurrentUserProfileService?>();
    final canManageHr = profileService != null &&
        !profileService.isLoading &&
        profileService.loadIssue == null &&
        profileService.profile?.canManageUsers == true;
    final requestedTool = toolbarService.activeTool;
    final activeTool = requestedTool == null ||
            requestedTool == ToolbarTool.kiosk &&
                profileService?.profile?.canUseClock != true ||
            !toolbarToolReaches(requestedTool, profileService?.profile)
        ? null
        : requestedTool;

    if (widget.presentation == RightToolbarPresentation.compactWorkspace) {
      if (activeTool == null || !activeTool.toolbarPresentation.opensPanel) {
        return const SizedBox.shrink();
      }
      if (CompactMessagesHost.isMessagingTool(activeTool)) {
        // En el teléfono las bandejas de mensajes viven en UNA ruta propia
        // (CompactMessagesHost), no en esta capa: dos anfitriones dejaban el
        // chat pedido por una notificación debajo de la bandeja del otro.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final current = context.read<RightToolbarService>().activeTool;
          if (CompactMessagesHost.isMessagingTool(current)) {
            CompactMessagesHost.ensureOpen(context);
          }
        });
        return const SizedBox.shrink();
      }
      return _buildCompactWorkspace(activeTool);
    }

    final theme = Theme.of(context);
    final desktopUpdateService = context.watch<DesktopUpdateService>();
    final chatProvider = context.watch<ChatProvider>();
    _taskServiceForBadges = context.watch<TaskService?>();
    context.select<AgentTodayController?, int>(
      (today) => today?.urgentCount ?? 0,
    );
    final appearanceService = context.watch<AppearanceService>();
    final visibleTools = resolveVisibleToolbarTools(
      canManageHr: canManageHr,
      performanceEnabled: QueryPerformanceService.isEnabled,
      performancePinned: toolbarService.isGaugePinned,
      profile: profileService?.profile,
    );
    final blurEnabled = appearanceService.rightToolbarBlurEnabled;
    final isDark = theme.brightness == Brightness.dark;
    final railSurface = isDark
        ? theme.colorScheme.surfaceContainerLow
        : theme.colorScheme.surface;
    final railEdge = theme.colorScheme.outlineVariant;

    final bool isExpanded = activeTool != null;
    final effectiveMaxWidth = _effectiveMaxWidth(context);
    final double currentWidth = isExpanded
        ? _expandedWidth.clamp(_minWidth, effectiveMaxWidth).toDouble()
        : _collapsedWidth;

    return AnimatedContainer(
      duration: _isResizing ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      width: currentWidth,
      child: Stack(
        fit: StackFit.expand,
        children: [
          isExpanded
              ? _buildExpanded(
                  theme,
                  activeTool,
                  visibleTools,
                  chatProvider,
                  desktopUpdateService,
                  appearanceService,
                  railSurface: railSurface,
                  railEdge: railEdge,
                  panelWidth: currentWidth - _collapsedWidth,
                )
              : RightToolbarGlassSurface(
                  key: const ValueKey('right-toolbar-collapsed-surface'),
                  tint: railSurface,
                  blurEnabled: blurEnabled,
                  border: Border(
                    left: BorderSide(
                      color: railEdge,
                      width: 1,
                    ),
                  ),
                  child: _buildCollapsed(
                    theme,
                    railSurface,
                    visibleTools,
                    chatProvider,
                    desktopUpdateService,
                  ),
                ),
          // Resize handle (left edge, only when expanded)
          if (isExpanded)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 8,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) =>
                      setState(() => _isResizing = true),
                  onHorizontalDragUpdate: (details) {
                    setState(() {
                      _expandedWidth = (_expandedWidth - details.delta.dx)
                          .clamp(_minWidth, effectiveMaxWidth)
                          .toDouble();
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    setState(() => _isResizing = false);
                    _saveWidth();
                  },
                  child: Container(color: Colors.transparent),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompactWorkspace(ToolbarTool tool) {
    final theme = Theme.of(context);
    final presentation = tool.toolbarPresentation;
    final pageTitle = _pageTitle(tool);
    final back = pageTitle == null ? _close : _closePage;

    // Esta herramienta ocupa toda la pantalla compacta: tapa el `AppBar` de
    // `MainLayout`, que era el único que declaraba el estilo de la barra de
    // estado. Sin esta declaración el sistema seguía usando el estilo del
    // header navy tapado, así que en claro quedaban iconos claros sobre la
    // franja blanca que pinta este mismo widget — reloj y señal invisibles.
    //
    // `WorkspaceSystemUiCanvas` recibe UN color y con él hace las dos cosas:
    // pinta desde y=0 y publica `vinabikeSystemOverlayStyleFor(color)`. Que
    // sea el mismo argumento es lo que impide que vuelvan a desincronizarse.
    // El inset lo sigue consumiendo el `SafeArea` de abajo, una sola vez.
    final canvas = theme.colorScheme.surface;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Semantics(
        container: true,
        label: '${presentation.title}, herramienta',
        child: WorkspaceSystemUiCanvas(
          color: canvas,
          child: Material(
            // Transparente a propósito: pinta el canvas de arriba, que es el
            // mismo que declara el estilo.
            color: Colors.transparent,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('right-toolbar-compact-header'),
                    height: 56,
                    padding: const EdgeInsets.only(left: 4, right: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          key: const ValueKey('right-toolbar-compact-back'),
                          tooltip: 'Volver',
                          onPressed: back,
                          icon: const Icon(Icons.arrow_back),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: _headerTitle(
                              tool,
                              pageTitle,
                              theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        if (_hasSheetArrows(tool))
                          const AgentTodaySheetArrows(),
                        if (tool == ToolbarTool.aiAssistant &&
                            pageTitle == null)
                          AIAssistantHeaderActions(
                            room: MediaQuery.sizeOf(context).width,
                          ),
                      ],
                    ),
                  ),
                  Expanded(child: _stableToolPanel(tool)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Narrow icon column (collapsed state)
  Widget _buildCollapsed(
    ThemeData theme,
    Color railSurface,
    List<ToolbarTool> visibleTools,
    ChatProvider chatProvider,
    DesktopUpdateService desktopUpdateService,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (desktopUpdateService.hasDismissedReadyUpdate)
            _buildDismissedUpdateIcon(
              theme,
              desktopUpdateService,
            ),
          // Tool icons
          for (final tool in visibleTools)
            RightToolbarToolButton(
              tool: tool,
              selected: false,
              waitDuration: const Duration(milliseconds: 400),
              onTap: () => _selectTool(tool),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
              ),
              icon: _buildToolIcon(
                theme,
                tool,
                chatProvider,
                iconSize: 22,
                iconColor: theme.colorScheme.onSurfaceVariant,
                badgeBorderColor: railSurface,
              ),
            ),
        ],
      ),
    );
  }

  /// Expanded panel with mini icon rail + header + tool content
  Widget _buildExpanded(
    ThemeData theme,
    ToolbarTool tool,
    List<ToolbarTool> visibleTools,
    ChatProvider chatProvider,
    DesktopUpdateService desktopUpdateService,
    AppearanceService appearanceService, {
    required Color railSurface,
    required Color railEdge,
    required double panelWidth,
  }) {
    final pageTitle = _pageTitle(tool);
    final panelBorderColor = theme.colorScheme.outlineVariant;
    final panelSurface = theme.brightness == Brightness.dark
        ? theme.colorScheme.surfaceContainerHigh
        : theme.colorScheme.surface;

    final panelContent = Column(
      children: [
        // Header bar
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: panelBorderColor),
            ),
          ),
          child: Row(
            children: [
              if (pageTitle == null)
                _buildToolIcon(
                  theme,
                  tool,
                  chatProvider,
                  iconSize: 18,
                  iconColor: theme.colorScheme.primary,
                  badgeBorderColor: panelSurface,
                )
              else
                _PanelHeaderIconButton(
                  key: const ValueKey('right-toolbar-page-back'),
                  icon: Icons.arrow_back,
                  tooltip: 'Volver',
                  onPressed: _closePage,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: _headerTitle(
                  tool,
                  pageTitle,
                  theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (_hasSheetArrows(tool)) const AgentTodaySheetArrows(),
              if (tool == ToolbarTool.aiAssistant && pageTitle == null)
                AIAssistantHeaderActions(room: panelWidth),
              if (tool == ToolbarTool.messages)
                const AppGuideButton(AppGuide.chats, compact: true),
              if (tool == ToolbarTool.performance)
                _PanelHeaderIconButton(
                  icon: Icons.push_pin_outlined,
                  tooltip: 'Quitar de la barra',
                  onPressed: () => context
                      .read<RightToolbarService>()
                      .unpinGaugeFromToolbar(),
                ),
              // Con nombre: sin él el lector anunciaba «botón» a secas y un
              // recorrido no podía cerrar el panel (C1/C4 web, 2026-09-30).
              _PanelHeaderIconButton(
                icon: Icons.close,
                tooltip: 'Cerrar ${tool.toolbarPresentation.title}',
                onPressed: _close,
              ),
            ],
          ),
        ),
        // Tool content
        Expanded(child: _stableToolPanel(tool)),
      ],
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Panel area first (left), mini rail on right edge
        Expanded(
          child: RightToolbarGlassSurface(
            key: const ValueKey('right-toolbar-panel-surface'),
            tint: panelSurface,
            blurEnabled: appearanceService.rightToolbarBlurEnabled,
            border: Border(
              left: BorderSide(
                color: panelBorderColor,
                width: 1,
              ),
            ),
            child: panelContent,
          ),
        ),
        // Mini icon rail — right edge, always visible to switch tools
        RightToolbarGlassSurface(
          key: const ValueKey('right-toolbar-expanded-rail-surface'),
          tint: railSurface,
          blurEnabled: appearanceService.rightToolbarBlurEnabled,
          border: Border(
            left: BorderSide(
              color: railEdge,
              width: 1,
            ),
          ),
          child: SizedBox(
            width: _collapsedWidth,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (desktopUpdateService.hasDismissedReadyUpdate)
                    _buildDismissedUpdateIcon(
                      theme,
                      desktopUpdateService,
                    ),
                  for (final t in visibleTools)
                    RightToolbarToolButton(
                      tool: t,
                      selected: t == tool,
                      waitDuration: const Duration(milliseconds: 300),
                      onTap: () => _selectTool(t),
                      decoration: BoxDecoration(
                        color: t == tool
                            ? theme.colorScheme.primaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: t == tool
                            ? Border.all(color: theme.colorScheme.primary)
                            : null,
                      ),
                      icon: _buildToolIcon(
                        theme,
                        t,
                        chatProvider,
                        iconSize: 20,
                        iconColor: t == tool
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        badgeBorderColor: railSurface,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDismissedUpdateIcon(
    ThemeData theme,
    DesktopUpdateService desktopUpdateService,
  ) {
    final accent = theme.colorScheme.primary;
    final boundary = theme.colorScheme.surfaceContainerLow;
    return Tooltip(
      message: 'Versión nueva lista',
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: desktopUpdateService.revealAvailableUpdate,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: accent.withValues(alpha: 0.32),
              ),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.system_update_alt_rounded,
                  size: 21,
                  color: accent,
                ),
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: boundary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un icono de la cabecera del panel: el nombre sale del `tooltip`, como en
/// el resto de los botones de icono (uno solo en el árbol accesible).
class _PanelHeaderIconButton extends StatelessWidget {
  const _PanelHeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
      onPressed: onPressed,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    );
  }
}
