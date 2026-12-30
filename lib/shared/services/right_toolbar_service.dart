import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/internal_chat_link.dart';
import '../utils/notification_deep_link.dart';
import 'screen_opens.dart';

/// Lo que alguien dejó abierto en la barra ([RightToolbarService.takePlace]).
class RightToolbarPlace {
  const RightToolbarPlace._({
    required this.tool,
    required this.tab,
    required this.sessions,
  });

  final ToolbarTool? tool;
  final AssistantTab tab;
  final Map<ToolbarTool, Object> sessions;
}

/// The tools available in the right toolbar.
enum ToolbarTool {
  notifications,
  newJob,
  bikeFinder,
  aiAssistant,
  team,
  messages,
  supplierMessages,
  storage,
  fileRunner,
  kiosk,
  quickSale,
  expenses,
  purchases,
  tasks,
  calculator,
  performance;

  /// Las bandejas de chat: el equipo (con `team_chat_mode` encendido; apagado,
  /// sus chats van con los de clientes), clientes y proveedores.
  bool get isInbox =>
      this == ToolbarTool.team ||
      this == ToolbarTool.messages ||
      this == ToolbarTool.supplierMessages;
}

/// Lo que muestra el Asistente IA de la barra: sus dos pestañas, y las páginas
/// que se abren encima y vuelven a donde se estaba.
enum AssistantTab {
  /// Lo que toca hacer hoy, en orden y con su botón.
  today,

  /// La conversación con el asistente.
  conversation,

  /// El crédito, el modelo y cómo trabaja Claude en los chats.
  settings,

  /// Claude en los chats: lo que registró o propone, con sus acciones.
  chats,

  /// Una cosa de «Hoy» en su ficha: cuál es lo sabe `AgentTodaySheet`.
  item,

  /// Pasarle a otra persona lo de «Hoy».
  handoff,

  /// El comprobante de una transferencia, para dejar su pago anotado: cuál es lo
  /// sabe `AgentTodayController`.
  proof;

  bool get isPage => this != today && this != conversation;
}

class RightToolbarService extends ChangeNotifier {
  static const String _gaugePinnedPrefKey = 'right_toolbar_gauge_pinned';
  static const bool _defaultGaugePinned = true;

  ToolbarTool? _activeTool;
  bool _isGaugePinned = _defaultGaugePinned;

  ToolbarTool? get activeTool => _activeTool;
  bool get isGaugePinned => _isGaugePinned;

  RightToolbarService() {
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _isGaugePinned = prefs.getBool(_gaugePinnedPrefKey) ?? _defaultGaugePinned;
    if (!_isGaugePinned && _activeTool == ToolbarTool.performance) {
      _activeTool = null;
    }
    notifyListeners();
  }

  void toggleTool(ToolbarTool tool) {
    _leaveSettings();
    if (_activeTool == tool) {
      _activeTool = null;
    } else {
      _activeTool = tool;
      ScreenOpens.shared.panel(tool.name);
    }
    notifyListeners();
  }

  /// Lo que alguien pidió abrir dentro de un panel, y en cuál: un hilo en una
  /// bandeja de chats o una tarea en Tareas. El panel lo recoge al montarse.
  ({
    ToolbarTool tool,
    String conversationId,
    String? threadRootMessageId,
    ToolbarTool? returnTo,
  })? _pendingConversation;

  /// De qué bandeja es un hilo según la lista de chats cargada: `true` de
  /// proveedores, `false` de clientes o del equipo, nulo si la lista todavía
  /// no lo trae. Lo pone el armazón de la app.
  bool? Function(String conversationId)? isSupplierChat;

  /// Si es un chat del equipo y el equipo tiene su bandeja. [said] es lo que
  /// dice el enlace, para uno que la lista todavía no trae.
  bool Function(String conversationId, {required bool said})? isTeamChat;

  /// La bandeja que se abre cuando el enlace no nombra un hilo: la que tiene
  /// mensajes por responder. La pone el armazón de la app.
  ToolbarTool Function()? inboxToOpen;

  /// Abre un chat interno en los chats de la barra derecha: el panel en
  /// escritorio y su pantalla en el teléfono.
  ///
  /// **Es el único camino a un chat interno** (dueño, 2026-12-10; ver
  /// [InternalChatLink]). Quien lo pide da el hilo; la bandeja la decide la
  /// lista de chats y, si todavía no lo trae (la app partió por el aviso),
  /// [supplier]. Cada pantalla decidía la suya y varias navegaban al módulo
  /// `/chat`, que saca a la persona de lo que estaba haciendo.
  void openChat(
    String conversationId, {
    bool? supplier,
    bool team = false,
    String? threadRootMessageId,
  }) {
    final isSupplier =
        isSupplierChat?.call(conversationId) ?? supplier ?? false;
    openConversation(
      tool: isSupplier
          ? ToolbarTool.supplierMessages
          : isTeamChat?.call(conversationId, said: team) ?? false
              ? ToolbarTool.team
              : ToolbarTool.messages,
      conversationId: conversationId,
      threadRootMessageId: threadRootMessageId,
    );
  }

  /// Abre los chats a los que apunta [route]: su hilo o, si no lo nombra, la
  /// bandeja. `false` si la ruta no es un enlace a un chat: quien navega sigue
  /// su camino.
  bool openChatLink(String route) {
    final link = InternalChatLink.tryParse(route);
    if (link == null) return false;
    final conversationId = link.conversationId;
    if (conversationId == null) {
      openTool(inboxToOpen?.call() ?? ToolbarTool.messages);
    } else {
      openChat(
        conversationId,
        supplier: link.supplier,
        team: link.team,
        threadRootMessageId: link.threadRootMessageId,
      );
    }
    return true;
  }

  /// Abre [route] si vive en esta barra y no en una página: un chat o «Hoy».
  /// `true` si se hizo cargo.
  bool openLink(String route) {
    if (openChatLink(route)) return true;
    if (!isTodayRoute(route)) return false;
    openAssistant(tab: AssistantTab.today);
    return true;
  }

  /// Abre algo dentro del panel de [tool]. Para un chat se usa [openChat].
  void openConversation({
    required ToolbarTool tool,
    required String conversationId,
    String? threadRootMessageId,
  }) {
    final from = _activeTool;
    _pendingConversation = (
      tool: tool,
      conversationId: conversationId,
      threadRootMessageId: threadRootMessageId,
      // Un chat abierto desde otro panel (el Asistente, el Resumen diario, una
      // tarea) vuelve a ese panel, no a la bandeja.
      returnTo: tool.isInbox && from != null && !from.isInbox ? from : null,
    );
    _activeTool = tool;
    notifyListeners();
  }

  /// Lo entrega UNA vez: una petición ya atendida no debe reabrir el hilo cada
  /// vez que el panel se reconstruya.
  ({
    String conversationId,
    String? threadRootMessageId,
    ToolbarTool? returnTo,
  })? takePendingConversation(ToolbarTool tool) {
    final pending = _pendingConversation;
    if (pending == null || pending.tool != tool) return null;
    _pendingConversation = null;
    return (
      conversationId: pending.conversationId,
      threadRootMessageId: pending.threadRootMessageId,
      returnTo: pending.returnTo,
    );
  }

  void openTool(ToolbarTool tool) {
    if (_activeTool == tool) return;
    _leaveSettings();
    _activeTool = tool;
    ScreenOpens.shared.panel(tool.name);
    notifyListeners();
  }

  AssistantTab _assistantTab = AssistantTab.today;

  /// Las páginas abiertas encima de la pestaña, en el orden en que se abrieron.
  final List<AssistantTab> _assistantPages = <AssistantTab>[];

  /// Lo que muestra el Asistente IA: parte en «Hoy» y se queda donde lo
  /// dejaron. Quien revisa los chats cierra la barra, la abre y sigue ahí.
  AssistantTab get assistantTab => _assistantPages.lastOrNull ?? _assistantTab;

  void selectAssistantTab(AssistantTab tab) {
    if (assistantTab == tab) return;
    _showAssistantTab(tab);
    notifyListeners();
  }

  void _showAssistantTab(AssistantTab tab) {
    if (tab.isPage) {
      _assistantPages
        ..remove(tab)
        ..add(tab);
    } else {
      _assistantPages.clear();
      _assistantTab = tab;
    }
  }

  /// Cierra la página de encima. `false` si lo que se ve es una pestaña.
  bool closeAssistantPage() {
    if (_assistantPages.isEmpty) return false;
    _assistantPages.removeLast();
    notifyListeners();
    return true;
  }

  /// A los ajustes se entra a cambiar algo y se sale: al volver a abrir la
  /// barra se parte donde se estaba antes. A repartir, igual.
  void _leaveSettings() {
    if (assistantTab == AssistantTab.settings ||
        assistantTab == AssistantTab.handoff) {
      _assistantPages.removeLast();
    }
  }

  /// Lo escrito en otra parte para preguntárselo al asistente. El panel lo
  /// deja en su caja, sin mandarlo: lo manda la persona (2026-12-18, el
  /// buscador que no encontró algo se lo pasa al asistente).
  final ValueNotifier<String?> assistantDraft = ValueNotifier<String?>(null);

  /// Abre el Asistente IA en [tab], con [draft] escrito en su caja.
  void openAssistant({
    AssistantTab tab = AssistantTab.conversation,
    String? draft,
  }) {
    final text = draft?.trim();
    if (text != null && text.isNotEmpty) assistantDraft.value = text;
    if (_activeTool == ToolbarTool.aiAssistant && assistantTab == tab) return;
    if (assistantTab != tab) _showAssistantTab(tab);
    _activeTool = ToolbarTool.aiAssistant;
    notifyListeners();
  }

  void close() {
    _leaveSettings();
    _activeTool = null;
    notifyListeners();
  }

  Future<void> pinGaugeToToolbar() async {
    _isGaugePinned = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_gaugePinnedPrefKey, true);
  }

  Future<void> unpinGaugeFromToolbar() async {
    _isGaugePinned = false;
    if (_activeTool == ToolbarTool.performance) {
      _activeTool = null;
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_gaugePinnedPrefKey, false);
  }

  // --- Sesión de vista de los paneles -------------------------------------
  //
  // Cerrar el toolbar desmonta el panel activo, y eso es deliberado: el
  // `dispose()` de los paneles de chat cancela la suscripción realtime y suelta
  // el historial de la conversación. Mantenerlos montados (Offstage/IndexedStack)
  // dejaría la conversación marcada como activa con el panel cerrado, marcando
  // como leídos mensajes que el usuario nunca vio, y retendría historial sin
  // techo. El widget sigue siendo desechable; lo que sobrevive es el estado de
  // vista del que se reconstruye, para que reabrir no se sienta un arranque en
  // frío.
  //
  // Sólo estado de vista: búsqueda, filtro, selección, scroll. Nunca datos de
  // negocio — esos viven en la caché con alcance de tenant de su servicio, y
  // cada valor restaurado se valida contra los datos del tenant actual antes de
  // usarse, de modo que un cambio de tenant no puede arrastrar nada.
  final Map<ToolbarTool, Object> _panelSessions = {};

  T? panelSession<T extends Object>(ToolbarTool tool) {
    final session = _panelSessions[tool];
    return session is T ? session : null;
  }

  /// Guarda el estado de vista del panel. No notifica: se llama desde el
  /// `dispose()` del panel, y notificar durante el desmontaje reconstruiría el
  /// árbol que se está desarmando.
  void savePanelSession(ToolbarTool tool, Object session) {
    _panelSessions[tool] = session;
  }

  void clearPanelSession(ToolbarTool tool) {
    _panelSessions.remove(tool);
  }

  /// Se llama al cerrar sesión o cambiar de tenant: el estado de vista nombra
  /// conversaciones y proveedores de un tenant y no debe cruzar el límite.
  void clearAllPanelSessions() {
    _panelSessions.clear();
  }

  /// El cambio de cuenta en el computador del taller: recoge lo que esta persona tenía
  /// abierto aquí y deja la barra vacía para la que sigue.
  RightToolbarPlace takePlace() {
    final place = RightToolbarPlace._(
      tool: _activeTool,
      tab: _assistantTab,
      sessions: Map.of(_panelSessions),
    );
    _activeTool = null;
    _assistantPages.clear();
    _assistantTab = AssistantTab.today;
    _panelSessions.clear();
    _pendingConversation = null;
    assistantDraft.value = null;
    notifyListeners();
    return place;
  }

  /// Vuelve la misma persona: la barra queda donde la dejó.
  void restorePlace(RightToolbarPlace place) {
    _activeTool = place.tool;
    _assistantPages.clear();
    _assistantTab = place.tab;
    _panelSessions
      ..clear()
      ..addAll(place.sessions);
    notifyListeners();
  }
}
