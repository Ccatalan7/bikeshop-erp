import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../access/erp_access.dart';
import '../../services/current_user_profile_service.dart';
import '../../services/device_identity.dart';
import '../../services/global_search/global_search_commands.dart';
import '../../services/global_search/global_search_controller.dart';
import '../../services/global_search/global_search_engine.dart';
import '../../services/global_search/global_search_entry.dart';
import '../../services/global_search/global_search_previews.dart';
import '../../services/global_search/global_search_index.dart';
import '../../services/global_search/global_search_interpretation.dart';
import '../../services/global_search/global_search_menu_source.dart';
import '../../services/query_performance_service.dart';
import '../../services/right_toolbar_service.dart';
import '../../services/tenant_service.dart';
import '../toolbar_tool_presentation.dart';
import '../../services/workspace_manager.dart';
import '../../themes/vinabike_theme_roles.dart';
import '../../utils/internal_chat_link.dart';
import '../../utils/responsive_breakpoints.dart';
import '../main_layout.dart';
import 'global_search_result_views.dart';
import 'quick_task_flow.dart';
import 'received_attachment_preview.dart';

/// Buscador global del ERP.
///
/// **Qué resuelve.** Llegar a cualquier cosa —una pantalla, un cliente, una
/// pega, una factura, un producto— escribiendo, sin recordar en qué módulo
/// vive. Es una sola caja: no hay que elegir antes qué se está buscando.
///
/// **Por qué es una superficie centrada y con velo, y no un popover anclado.**
/// La guía reserva el popover para «una elección breve que pertenece a un
/// disparador visible» y prohíbe el modal centrado *para ese caso*. Éste no
/// tiene disparador: se abre con `⌘K` desde cualquier pantalla y su tarea es
/// pedir atención exclusiva por dos segundos. Ahí el velo es correcto — es,
/// dice la guía, «la firma del modal centrado» — y anclar no significaría nada.
///
/// **Valores.** Todos leídos: la superficie es la anatomía `O-02`
/// (`radius.panel 10`, borde `divider`, relleno `surface`) con el escalón
/// `overlay` de la escalera de profundidad `F-05`
/// (`0 12px 40px rgba(12,37,55,.22)`, teñida con el navy del shell, nunca con
/// negro). El movimiento es el único del ERP: `cubic-bezier(.22,1,.36,1)`,
/// `base 200` al entrar, `fast 120` al salir y en los cambios de estado, y con
/// `reduce-motion` sólo opacidad. Alto de campo y de fila, 48, es el objetivo
/// táctil que publica `F-06`; el radio de fila, 6, es el de la opción de
/// `S-05`.
///
/// Ningún hex entra a este archivo: cada valor va atado al rol que lo resuelve.
class GlobalSearchOverlay {
  const GlobalSearchOverlay._();

  static bool _isOpen = false;

  /// Abre el buscador. Si ya está abierto no apila un segundo: `⌘K` con el
  /// buscador arriba es «cerrar», no «abrir otro».
  ///
  /// [sharedText] es el buffer de quien lo abrió —`GlobalSearchShortcut`, que
  /// está montado siempre—. Una tecla escrita durante los 200 ms de la
  /// transición cae ahí aunque el campo todavía no exista, y el panel la copia
  /// a su propio texto mientras el campo no tenga el foco. Sin el buffer,
  /// escribir «felipe» de corrido llegaba como «feli» (medido en la app,
  /// 2026-09-17). El campo **nunca** usa el buffer como su controlador: ver
  /// `_GlobalSearchPanelState._text`.
  static Future<void> open(
    BuildContext context, {
    TextEditingController? sharedText,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (_isOpen) {
      navigator.maybePop();
      return;
    }
    _isOpen = true;
    try {
      await navigator.push(
        _GlobalSearchRoute(sharedText: sharedText, host: context),
      );
    } finally {
      _isOpen = false;
      sharedText?.clear();
    }
  }

  static bool get isOpen => _isOpen;
}

class _GlobalSearchRoute extends PopupRoute<void> {
  _GlobalSearchRoute({required this.sharedText, required this.host});

  final TextEditingController? sharedText;
  final BuildContext host;

  @override
  Color? get barrierColor =>
      VinabikeThemeRoles.maybeOf(host)?.scrim ??
      Theme.of(host).colorScheme.scrim.withValues(alpha: 0.45);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => 'Cerrar el buscador';

  /// `F-05` · `base 200` al entrar.
  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  /// `F-05` · `fast 120` al salir.
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _GlobalSearchPanel(sharedText: sharedText);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      // `F-05`: la única curva del ERP.
      curve: const Cubic(0.22, 1, 0.36, 1),
      reverseCurve: Curves.easeOutCubic,
    );
    // `F-05`: con `reduce-motion` nada se traslada.
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: curved, child: child);
    }
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class _GlobalSearchPanel extends StatefulWidget {
  const _GlobalSearchPanel({required this.sharedText});

  /// El buffer de quien abrió. El panel lo lee; no lo usa como su campo.
  final TextEditingController? sharedText;

  @override
  State<_GlobalSearchPanel> createState() => _GlobalSearchPanelState();
}

class _GlobalSearchPanelState extends State<_GlobalSearchPanel> {
  /// `O-02` · `radius.panel`.
  static const double _panelRadius = 10;

  /// `F-06` · bajo 900 px el objetivo es 48 sin importar la preferencia. Se usa
  /// el mismo valor en escritorio: una fila de dos líneas no cabe en los 30 de
  /// la opción de `S-05`, y un segundo alto sin fuente legible sería inventado.
  static const double _rowHeight = 48;

  /// `F-05` · `fast 120` para hover y selección.
  static const Duration _fast = Duration(milliseconds: 120);

  /// Ancho de la columna en escritorio. **Sin fuente en la guía**: el archivo
  /// se corta antes de cualquier medida de una superficie centrada, así que
  /// queda declarado acá como no leído. Es el ancho de lectura cómoda para una
  /// fila de título + contexto, y se reemplaza cuando Design publique `O-01`.
  static const double _desktopWidth = 640;

  /// El texto del campo. Es **del panel**, nunca el buffer del atajo.
  ///
  /// **Causa medida (2026-09-30, reportada por el dueño: «funciona con 2
  /// búsquedas, después ya no»):** el campo usaba directamente el buffer de
  /// `GlobalSearchShortcut`. Al cerrar, el atajo lo vaciaba con el campo
  /// todavía montado durante la salida, y en macOS eso dejaba como primer
  /// respondedor a la **ventana** en vez de la vista de Flutter: desde ahí
  /// ninguna tecla volvía a llegar al framework —ni al atajo, ni a ningún
  /// campo— hasta un clic. Medido con accesibilidad: foco nativo `AXWindow`
  /// tras el primer cierre con el buffer compartido, `AXGroup` (la vista)
  /// en seis ciclos seguidos sin él.
  ///
  /// El buffer sigue existiendo para lo que se inventó —que no se pierdan las
  /// teclas de los 200 ms de entrada—, pero sólo se **copia** al campo mientras
  /// éste todavía no tiene el foco.
  late final TextEditingController _text;

  /// El manejo de teclas cuelga del nodo **del campo**, no de un `Focus`
  /// ancestro.
  ///
  /// **Causa medida (2026-09-17, reportada por el dueño):** había un
  /// `Focus(autofocus: true)` envolviendo todo el panel *y* el `autofocus` del
  /// campo. Gana el ancestro, así que el campo nunca tomaba el foco: las letras
  /// igual aparecían —las ponía el buffer global— pero **borrar no hacía
  /// nada**, porque no había ningún `EditableText` enfocado que procesara el
  /// retroceso. Colgando el manejo acá, el campo conserva el foco y las flechas
  /// y Enter se atienden *antes* que los atajos de edición de texto de Flutter,
  /// que son ancestros y consumirían ↑/↓.
  late final FocusNode _fieldFocus = FocusNode(onKeyEvent: _onKey);

  /// Las miniaturas de los archivos recibidos. Vive con el panel: sus
  /// autorizaciones duran minutos y no tiene sentido guardarlas más allá.
  final GlobalSearchPreviews _previews = GlobalSearchPreviews();
  final ScrollController _scroll = ScrollController();
  late final GlobalSearchController _controller;

  /// La acción rápida abierta (`/tarea`), que ocupa el panel entero.
  GlobalSearchCommand? _activeCommand;

  /// Lo escrito después del nombre de la acción: el comienzo de su flujo.
  String _commandArgument = '';

  /// Qué fila de acciones está elegida mientras se escribe `/…`.
  int _commandHighlight = 0;

  /// Sube cada vez que el teclado mueve la marca: la lista trae a la vista la
  /// fila elegida. El puntero no la sube; la fila ya está bajo él.
  int _revealRequest = 0;

  /// La fila de «Lo que más abres» bajo el puntero, o `null`.
  int? _startHover;

  /// Lo escrito leído como acción rápida, o null si no empieza con «/».
  GlobalSearchCommandInput? get _commandInput =>
      GlobalSearchCommandInput.parse(_text.text);

  List<GlobalSearchCommand> get _commandMatches {
    final input = _commandInput;
    if (input == null) return const [];
    return matchGlobalSearchCommands(input.command);
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.sharedText?.text ?? '';
    _text = TextEditingController.fromValue(
      TextEditingValue(
        text: initial,
        selection: TextSelection.collapsed(offset: initial.length),
      ),
    );
    widget.sharedText?.addListener(_adoptBufferedKeys);
    _controller = GlobalSearchController();
    _controller.addListener(_onControllerChanged);
    if (_text.text.isNotEmpty) _controller.updateText(_searchText);
    _text.addListener(_onTextChanged);
    _paintedCommand = _commandInput?.command;
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  /// Quien contesta los registros. Se suelta al cerrar.
  GlobalSearchRecords? _records;

  /// Se apretó Enter mientras llegaba la respuesta de lo escrito: se abre lo
  /// de arriba apenas llegue, nunca lo de la consulta anterior.
  bool _enterQueued = false;
  Timer? _enterFallback;

  Future<void> _bootstrap() async {
    if (!mounted) return;
    final records = context.read<GlobalSearchRecords>();
    _records = records;
    records.addListener(_onRecordsChanged);
    if (_controller.hasActionableQuery) records.search(_searchText);
    String? userId;
    String? tenantId;
    try {
      userId = Supabase.instance.client.auth.currentUser?.id;
      tenantId = await TenantService().getTenantId();
    } catch (_) {
      // Sin sesión no hay costumbre que cargar; la búsqueda dirá lo suyo.
    }
    if (!mounted) return;
    await _controller.loadUsage(userId: userId, tenantId: tenantId);
  }

  void _onRecordsChanged() {
    final records = _records;
    if (records == null || !mounted) return;
    final answer = records.answer;
    if (answer != null && answer.text == _searchText.trim()) {
      _controller.applyAnswer(answer);
      if (_enterQueued) _openQueued();
    } else if (!records.isLoading && records.lastError != null) {
      _controller.answerFailed();
      if (_enterQueued) _openQueued();
    }
  }

  void _openQueued() {
    _enterQueued = false;
    _enterFallback?.cancel();
    final target = _controller.primaryTarget;
    if (target != null) _openResult(target.entry);
  }

  /// Enter: abre lo de arriba si es de lo escrito; si la respuesta todavía
  /// viene, espera por ella (hasta 2 s) en vez de abrir lo de antes.
  void _submit() {
    final row = _controller.highlightedRow;
    // Una página web escrita se abre al tiro: no depende de lo que conteste
    // el servidor.
    final address = row?.address;
    if (address != null) {
      unawaited(_openResult(address, learn: false));
      return;
    }
    if (row != null && row.isMore) {
      unawaited(_expand(row.moreOf!));
      return;
    }
    final suggestion = row?.suggestion;
    if (suggestion != null) {
      _applySuggestion(suggestion);
      return;
    }
    if (_controller.canOpenNow) {
      final target = _controller.primaryTarget;
      if (target != null) _openResult(target.entry);
      return;
    }
    _enterQueued = true;
    _enterFallback?.cancel();
    _enterFallback = Timer(const Duration(seconds: 2), () {
      if (mounted && _enterQueued) _openQueued();
    });
  }

  /// Abre un grupo entero: trae del servidor las filas que faltan.
  Future<void> _expand(GlobalSearchKind kind) async {
    final records = _records;
    final text = _searchText.trim();
    if (records == null || globalSearchServerKind(kind) == null) {
      _controller.expandGroup(kind);
      return;
    }
    try {
      final answer = await records.fetch(text, limit: 60, onlyKind: kind);
      if (!mounted || _searchText.trim() != text) return;
      _controller.expandGroup(
        kind,
        more: <GlobalSearchEntry>[
          for (final entry in answer.entries)
            if (entry.kind == kind) entry,
        ],
      );
    } catch (_) {
      if (mounted) _controller.expandGroup(kind);
    }
  }

  /// Publica el índice recién compuesto **después** del frame.
  ///
  /// El menú sólo se puede resolver dentro de `build` —mira los proveedores de
  /// orden, permisos y badges— y el controlador notifica al recibirlo. Empujar
  /// desde `build` sería un `setState` durante el propio `build`; el frame de
  /// diferencia no se ve, porque el campo todavía está vacío.
  void _publishEntries(List<GlobalSearchEntry> entries) {
    if (_lastPublishedLength == entries.length &&
        _lastPublishedSignature == _signatureOf(entries)) {
      return;
    }
    _lastPublishedLength = entries.length;
    _lastPublishedSignature = _signatureOf(entries);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.replaceEntries(entries);
    });
  }

  int? _lastPublishedLength;
  String? _lastPublishedSignature;

  String _signatureOf(List<GlobalSearchEntry> entries) =>
      entries.isEmpty ? '' : '${entries.first.id}|${entries.last.id}';

  String _currentLocation() {
    try {
      return GoRouterState.of(context).uri.path;
    } catch (_) {
      return '';
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _maybeInterpret();
  }

  /// Claude lee una frase que el buscador no entendió, cuando se deja de
  /// escribir: una pausa más larga que la del servidor, para no pagar por cada
  /// letra.
  Timer? _interpretTimer;
  String? _interpretTimerText;

  void _maybeInterpret() {
    if (!_controller.wantsInterpretation) return;
    final text = _searchText.trim();
    if (_interpretTimer?.isActive == true && _interpretTimerText == text) {
      return;
    }
    _interpretTimer?.cancel();
    _interpretTimerText = text;
    _interpretTimer = Timer(
      const Duration(milliseconds: 450),
      () => unawaited(_interpret(text)),
    );
  }

  Future<void> _interpret(String text) async {
    final records = _records;
    if (!mounted || records == null) return;
    if (_searchText.trim() != text || !_controller.wantsInterpretation) return;
    _controller.markInterpreting(text);
    final interpretation = await records.interpret(text, _controller.entries);
    if (!mounted) return;
    _controller.applyInterpretation(text, interpretation);
  }

  /// Una propuesta de Claude: la pantalla se abre como cualquier destino, y
  /// la búsqueda queda escrita en el campo para que la conteste el motor de
  /// siempre. Lo que se abra después queda aprendido con la frase original.
  void _applySuggestion(GlobalSearchSuggestion suggestion) {
    final destination = suggestion.destination;
    if (destination != null) {
      _openResult(destination);
      return;
    }
    final text = suggestion.searchText;
    if (text == null) return;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _fieldFocus.requestFocus();
  }

  /// Lo que busca el índice: nada mientras se escribe una acción rápida.
  String get _searchText => _commandInput == null ? _text.text : '';

  /// Lo último que se leyó como nombre de acción (null: modo búsqueda).
  String? _paintedCommand;

  void _onTextChanged() {
    _interpretTimer?.cancel();
    _controller.updateText(_searchText);
    _enterQueued = false;
    _records?.search(_searchText);
    // Las acciones no pasan por el índice: entrar al modo «/», salir de él o
    // cambiar la acción escrita no lo hace avisar —de «» a «/» el índice
    // sigue recibiendo «»—, así que el panel se repinta desde acá. Sin esto,
    // ⌘K y luego «/» seguía mostrando «Lo que más abres» (medido en la app,
    // 2026-09-26).
    final command = _commandInput?.command;
    if (command != _paintedCommand ||
        _commandHighlight != 0 ||
        _startHover != null) {
      _paintedCommand = command;
      setState(() {
        _commandHighlight = 0;
        _startHover = null;
      });
    }
  }

  void _openCommand(GlobalSearchCommand command, {String argument = ''}) {
    setState(() {
      _activeCommand = command;
      _commandArgument = argument;
    });
  }

  /// De vuelta a la lista de acciones, con «/» escrito.
  void _exitCommand() {
    setState(() => _activeCommand = null);
    _text.value = const TextEditingValue(
      text: '/',
      selection: TextSelection.collapsed(offset: 1),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldFocus.requestFocus();
    });
  }

  void _submitCommand() {
    final matches = _commandMatches;
    if (matches.isEmpty) return;
    final command = matches[_commandHighlight.clamp(0, matches.length - 1)];
    _openCommand(command, argument: _commandInput?.argument ?? '');
  }

  /// Lo que el atajo sigue escribiendo en su buffer mientras el campo entra.
  /// Cuando el campo ya tiene el foco las teclas llegan solas y el atajo deja
  /// de capturar, así que no hay nada más que copiar.
  void _adoptBufferedKeys() {
    final buffered = widget.sharedText?.text ?? '';
    if (_fieldFocus.hasFocus || buffered.isEmpty || buffered == _text.text) {
      return;
    }
    _text.value = TextEditingValue(
      text: buffered,
      selection: TextSelection.collapsed(offset: buffered.length),
    );
  }

  @override
  void dispose() {
    _enterFallback?.cancel();
    _interpretTimer?.cancel();
    _records?.removeListener(_onRecordsChanged);
    _records?.cancel();
    widget.sharedText?.removeListener(_adoptBufferedKeys);
    _controller.removeListener(_onControllerChanged);
    _text.removeListener(_onTextChanged);
    _controller.dispose();
    _text.dispose();
    _fieldFocus.dispose();
    _scroll.dispose();
    _previews.clear();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  bool _opening = false;

  /// [learn] en `false` no deja rastro en lo aprendido: una página web
  /// escrita no es un registro del ERP que vuelva a aparecer.
  Future<void> _openResult(GlobalSearchEntry entry, {bool learn = true}) async {
    // Enter puede llegar por el nodo del campo y por `onSubmitted`. Abrir dos
    // veces cerraría también la ruta que hay debajo.
    if (_opening) return;
    _opening = true;
    // El orden importa: primero se cierra, y recién después se navega. Navegar
    // con la superficie todavía montada deja el velo sobre la pantalla nueva
    // durante los 120 ms de salida.
    // El visor se monta en el navegador raíz, que sobrevive al cierre de este
    // panel; se captura antes de cerrar porque después este `context` ya no
    // sirve.
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    final workspaces = context.read<WorkspaceManager>();
    final toolbar = context.read<RightToolbarService>();
    _close();
    _navigateTo(entry, rootContext, workspaces, toolbar);
    // Se aprende después de abrir: un clic que no llegó a ninguna parte no
    // enseña nada.
    if (learn) unawaited(_controller.recordOpened(entry));
  }

  void _navigateTo(
    GlobalSearchEntry entry,
    BuildContext rootContext,
    WorkspaceManager workspaces,
    RightToolbarService toolbar,
  ) {
    final attachment = entry.attachment;
    if (attachment != null) {
      unawaited(_previewAttachment(rootContext, attachment));
      return;
    }

    // El sitio de un proveedor abre al lado, como una pestaña: mirar su
    // catálogo no debería costar la pantalla en la que uno estaba.
    final browserUrl = entry.browserUrl;
    if (browserUrl != null) {
      if (workspaces.openBrowserWorkspace(browserUrl) == null) {
        // El techo de espacios se dice, no se descubre fallando.
        ScaffoldMessenger.maybeOf(rootContext)?.showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo abrir el sitio: ya tienes '
              '${WorkspaceManager.maxWorkspaces} espacios abiertos.',
            ),
          ),
        );
      }
      return;
    }

    final tool = entry.toolbarTool;
    if (tool != null) {
      // Un hilo se abre **dentro** de su bandeja, ya seleccionado. Abrir la
      // bandeja y dejar al operador buscándolo otra vez es devolverle el
      // trabajo que acababa de hacer.
      final conversationId = entry.conversationId;
      if (conversationId != null) {
        toolbar.openChat(
          conversationId,
          supplier: tool == ToolbarTool.supplierMessages,
        );
      } else {
        toolbar.openTool(tool);
      }
      return;
    }
    // El módulo de Mensajería, pedido por su nombre en el menú, es la página;
    // los chats que se encuentran se abren en la barra (arriba).
    workspaces.navigateActiveWorkspace(
      entry.kind == GlobalSearchKind.menu
          ? InternalChatLink.fullPage(entry.route)
          : entry.route,
    );
  }

  /// Muestra el archivo con el **mismo visor del chat**, sin montar el módulo
  /// de mensajería (`showReceivedAttachment`, el mismo de la página de una
  /// marca).
  Future<void> _previewAttachment(
    BuildContext hostContext,
    GlobalSearchAttachment attachment,
  ) =>
      showReceivedAttachment(hostContext, attachment);

  /// Lo que no se encontró, se pregunta. El asistente sí puede razonar sobre
  /// una frase; el buscador contesta por identidad y nunca inventa. Lo escrito
  /// queda en la caja del asistente, sin mandarse.
  void _askAssistant() {
    final text = _controller.text.trim();
    final toolbar = context.read<RightToolbarService>();
    _close();
    toolbar.openAssistant(draft: text);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_commandInput != null) {
      final count = _commandMatches.length;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowDown:
          if (count > 0) {
            setState(() {
              _commandHighlight = (_commandHighlight + 1) % count;
              _revealRequest++;
            });
          }
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowUp:
          if (count > 0) {
            setState(() {
              _commandHighlight = (_commandHighlight - 1) % count;
              _revealRequest++;
            });
          }
          return KeyEventResult.handled;
        case LogicalKeyboardKey.enter:
        case LogicalKeyboardKey.numpadEnter:
          _submitCommand();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.escape:
          _close();
          return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _controller.moveHighlight(1);
        _revealHighlight();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _controller.moveHighlight(-1);
        _revealHighlight();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _submit();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        _close();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// La lista trae a la vista la fila que el teclado eligió, con su medida
  /// real (los encabezados de grupo incluidos).
  void _revealHighlight() => setState(() => _revealRequest++);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isCompact = media.size.width < ResponsiveBreakpoints.desktopMin;

    final profile = context.watch<CurrentUserProfileService?>();
    final toolbar = context.watch<RightToolbarService>();
    final canManageHr = profile != null &&
        !profile.isLoading &&
        profile.loadIssue == null &&
        profile.profile?.canManageUsers == true;
    _publishEntries(
      buildGlobalSearchMenuEntries(
        modules: resolveOrderedAppModules(context),
        fixedModules: resolveFixedAppModules(
          context,
          currentLocation: _currentLocation(),
        ),
        visibleTools: resolveVisibleToolbarTools(
          canManageHr: canManageHr,
          performanceEnabled: QueryPerformanceService.isEnabled,
          performancePinned: toolbar.isGaugePinned,
          profile: profile?.profile,
        ).toSet(),
        canManageUsers: canManageHr,
        reaches: (route) => erpReaches(profile?.profile, route),
        phone: DeviceIdentity.isPhone,
      ),
    );

    final panel = _buildPanel(context, isCompact: isCompact);

    if (isCompact) {
      // Compacto: la superficie es la pantalla. Un panel de 640 centrado en un
      // teléfono es una tarjeta flotando sobre nada.
      return SafeArea(child: panel);
    }

    return Padding(
      padding: EdgeInsets.only(top: media.size.height * 0.12),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: _desktopWidth,
            maxHeight: media.size.height * 0.66,
          ),
          child: panel,
        ),
      ),
    );
  }

  Widget _buildPanel(BuildContext context, {required bool isCompact}) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final radius = isCompact ? 0.0 : _panelRadius;

    final surface = Material(
      color: theme.colorScheme.surface,
      elevation: 0,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: isCompact ? null : Border.all(color: theme.dividerColor),
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: const Cubic(0.22, 1, 0.36, 1),
          alignment: Alignment.topCenter,
          child: _activeCommand != null
              ? QuickTaskFlow(
                  key: ValueKey('global-search-flow-${_activeCommand!.id}'),
                  initialQuery: _commandArgument,
                  onExit: _exitCommand,
                  onClose: _close,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildField(context, isCompact: isCompact),
                    // Mientras el servidor contesta, una línea fina bajo el
                    // campo: lo de abajo puede cambiar todavía.
                    SizedBox(
                      height: 2,
                      child: (_controller.isWaiting ||
                                  _controller.isInterpreting) &&
                              _commandInput == null &&
                              _controller.hasActionableQuery
                          ? LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor:
                                  roles?.hairline ?? theme.dividerColor,
                            )
                          : Divider(
                              height: 2,
                              thickness: 1,
                              color: roles?.hairline ?? theme.dividerColor,
                            ),
                    ),
                    Flexible(child: _buildBody(context)),
                    _buildFooter(context, isCompact: isCompact),
                  ],
                ),
        ),
      ),
    );

    if (isCompact) return surface;

    // La sombra va FUERA del Material que recorta: dentro de un
    // `Clip.antiAlias` se recorta entera y la superficie queda plana.
    final shadowTint = roles?.shell.canvas ?? theme.colorScheme.shadow;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            // `F-05` · escalón `overlay`: 0 12px 40px al 22 %. El valor oscuro
            // no está publicado —esa sección cae después del corte de 256 KiB
            // del archivo— así que se sube la opacidad para que un navy siga
            // leyéndose sobre un lienzo oscuro. Queda marcado como no leído.
            color: shadowTint.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.52 : 0.22,
            ),
            blurRadius: 40,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: surface,
    );
  }

  Widget _buildField(BuildContext context, {required bool isCompact}) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);

    return SizedBox(
      height: _rowHeight + 8,
      child: Row(
        children: [
          // En el teléfono el panel es la pantalla: se vuelve con una flecha,
          // no con Esc.
          if (isCompact)
            IconButton(
              key: const ValueKey('global-search-back'),
              tooltip: 'Volver',
              onPressed: _close,
              icon: const Icon(Icons.arrow_back_rounded),
            )
          else ...[
            const SizedBox(width: 14),
            AnimatedSwitcher(
              duration: _fast,
              child: Icon(
                _commandInput == null
                    ? Icons.search_rounded
                    : Icons.bolt_rounded,
                key: ValueKey(_commandInput == null),
                size: 20,
                color: _commandInput == null
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
              ),
            ),
          ],
          SizedBox(width: isCompact ? 2 : 10),
          Expanded(
            child: TextField(
              key: const ValueKey('global-search-field'),
              controller: _text,
              focusNode: _fieldFocus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: theme.textTheme.titleMedium,
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                hintText: 'Buscar, o «/» para acciones rápidas…',
                hintStyle: theme.textTheme.titleMedium?.copyWith(
                  color: roles?.faintForeground ??
                      theme.colorScheme.onSurfaceVariant,
                ),
              ),
              onSubmitted: (_) {
                if (_commandInput != null) {
                  _submitCommand();
                  return;
                }
                _submit();
              },
            ),
          ),
          if (_controller.hasQuery)
            IconButton(
              key: const ValueKey('global-search-clear'),
              tooltip: 'Limpiar',
              iconSize: 18,
              onPressed: () {
                _text.clear();
                _controller.clear();
                _fieldFocus.requestFocus();
              },
              icon: const Icon(Icons.close_rounded),
            )
          else
            GlobalSearchKeyCap(label: _closeHintLabel()),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  String _closeHintLabel() => 'esc';

  /// Cuántos hay de verdad, sumando la cuenta de cada grupo: «16
  /// resultados» con 15 gastos y la ficha, aunque se vean cuatro filas.
  static String _resultCountLabel(int count) =>
      count == 1 ? '1 resultado' : '$count resultados';

  Widget _buildBody(BuildContext context) {
    if (_commandInput != null) return _buildCommands(context);

    // Una sola letra no es «no existe»: es «sigue escribiendo».
    if (!_controller.hasActionableQuery) {
      return _buildSuggestions(context);
    }

    if (_controller.outcome.isEmpty) {
      // Una página web escrita se ofrece aunque el ERP no tenga nada con ese
      // texto, y mientras el servidor todavía contesta.
      if (_controller.address != null) return _buildResults(context);
      // Mientras el servidor contesta, todavía no se sabe si no hay nada.
      if (_controller.isWaiting) return const SizedBox(height: 8);
      final records = _records;
      if (records != null && records.lastError != null) {
        return const GlobalSearchMessage(
          icon: Icons.cloud_off_rounded,
          title: 'Sin conexión con el servidor',
          detail: 'Los destinos del menú siguen disponibles.',
        );
      }
      // Lo que propuso Claude va arriba; «Nada con…» sigue diciendo que el
      // buscador no encontró lo escrito.
      if (_controller.interpretedSuggestions.isNotEmpty) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: _buildResults(context)),
            _buildNoResults(context),
          ],
        );
      }
      return _buildNoResults(context);
    }

    return AnimatedSize(
      duration: _fast,
      curve: const Cubic(0.22, 1, 0.36, 1),
      alignment: Alignment.topCenter,
      child: _buildResults(context),
    );
  }

  /// Las acciones rápidas que calzan con lo escrito después de «/».
  Widget _buildCommands(BuildContext context) {
    final matches = _commandMatches;
    if (matches.isEmpty) {
      return GlobalSearchMessage(
        icon: Icons.bolt_rounded,
        title: 'No hay una acción «${_text.text.trim()}»',
        detail:
            'Por ahora: ${kGlobalSearchCommands.map((c) => '/${c.name.toLowerCase()}').join(', ')}.',
      );
    }
    final highlight = _commandHighlight.clamp(0, matches.length - 1);
    return GlobalSearchSelectionList(
      // El encabezado es la fila 0.
      selected: 1 + highlight,
      rowsKey: matches.map((command) => command.id).join('|'),
      revealRequest: _revealRequest,
      children: [
        const GlobalSearchGroupHeader(title: 'Acciones rápidas'),
        for (var i = 0; i < matches.length; i++)
          GlobalSearchChoiceRow(
            key: ValueKey('global-search-command-${matches[i].id}'),
            title: matches[i].name,
            subtitle: matches[i].description,
            leading: GlobalSearchChoiceIcon(icon: matches[i].icon),
            badges: [
              GlobalSearchKeyCap(label: '/${matches[i].name.toLowerCase()}'),
            ],
            highlighted: i == highlight,
            onHover: () {
              if (_commandHighlight != i) {
                setState(() => _commandHighlight = i);
              }
            },
            onTap: () => _openCommand(matches[i],
                argument: _commandInput?.argument ?? ''),
          ),
      ],
    );
  }

  Widget _buildSuggestions(BuildContext context) {
    final suggestions = _controller.suggestions();
    if (suggestions.isEmpty) {
      return const GlobalSearchMessage(
        icon: Icons.keyboard_rounded,
        title: 'Escribe para buscar',
        detail: 'Un nombre, un número, un monto. «/» para acciones rápidas.',
      );
    }

    final hover = _startHover;
    // Esta lista no se recorre con el teclado: la marca sólo sigue al
    // puntero, a media presencia y sin ↵, y se apaga cuando sale.
    return MouseRegion(
      onExit: (_) {
        if (_startHover != null) setState(() => _startHover = null);
      },
      child: GlobalSearchSelectionList(
        controller: _scroll,
        style: GlobalSearchSelectionStyle.hover,
        // El encabezado es la fila 0.
        selected:
            hover == null || hover >= suggestions.length ? null : 1 + hover,
        rowsKey: suggestions.map((entry) => entry.id).join('|'),
        children: [
          GlobalSearchGroupHeader(
            title: _controller.usage.stats.isEmpty
                ? 'Para empezar'
                : 'Lo que más abres',
          ),
          for (var i = 0; i < suggestions.length; i++)
            GlobalSearchResultRow(
              entry: suggestions[i],
              height: _rowHeight,
              transition: _fast,
              previews: _previews,
              isHighlighted: false,
              onHover: () {
                if (_startHover != i) setState(() => _startHover = i);
              },
              onTap: () => _openResult(suggestions[i]),
            ),
        ],
      ),
    );
  }

  Widget _buildNoResults(BuildContext context) {
    return GlobalSearchMessage(
      icon: Icons.search_off_rounded,
      title: 'Nada con «${_controller.text.trim()}»',
      action: TextButton.icon(
        onPressed: _askAssistant,
        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
        label: const Text('Preguntarle al asistente'),
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    final rows = _controller.visibleRows;
    final highlight = _controller.highlight;
    final groups = _controller.outcome.groups;
    final children = <Widget>[];
    // Dónde quedó cada fila en [children], que también lleva encabezados.
    final childOfRow = <int>[];

    // La primera fila, sola en su grupo y con una respuesta clara, va sin
    // encabezado: es «lo que buscabas», no una sección.
    final first = groups.isEmpty ? null : groups.first;
    final topHit = first != null &&
        first.totalCount == 1 &&
        first.results.length == 1 &&
        first.results.first.tier.index <= GlobalSearchTier.nameWords.index &&
        groups.length > 1;

    // Lo escrito no encontraba nada y el servidor buscó la palabra más
    // parecida: se dice cuál, antes de las filas.
    final corrected = _controller.corrected;
    if (corrected != null) {
      children.add(GlobalSearchCorrectionLine(searched: corrected));
    }

    GlobalSearchKind? currentKind;
    var isFirstGroup = true;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final isHighlighted = highlight == i;
      void onHover() => _controller.highlightRow(row);

      // Lo que va arriba sin encabezado: la página web escrita y lo que
      // propuso Claude.
      final address = row.address;
      if (address != null) {
        childOfRow.add(children.length);
        children.add(
          GlobalSearchResultRow(
            key: const ValueKey('global-search-address'),
            entry: address,
            height: _rowHeight,
            transition: _fast,
            isHighlighted: isHighlighted,
            onHover: onHover,
            onTap: () => _openResult(address, learn: false),
          ),
        );
        continue;
      }
      final suggestion = row.suggestion;
      if (suggestion != null) {
        childOfRow.add(children.length);
        children.add(
          GlobalSearchResultRow(
            key: ValueKey('global-search-suggestion-${suggestion.key}'),
            entry: suggestion.display,
            height: _rowHeight,
            transition: _fast,
            isHighlighted: isHighlighted,
            onHover: onHover,
            onTap: () => _applySuggestion(suggestion),
          ),
        );
        continue;
      }
      final kind = row.result?.entry.kind ?? row.moreOf!;
      if (kind != currentKind) {
        currentKind = kind;
        final group = groups.firstWhere((g) => g.kind == kind);
        if (!(isFirstGroup && topHit)) {
          children.add(GlobalSearchGroupHeader(
            title: kind.groupTitle,
            count: group.totalCount,
          ));
        }
        isFirstGroup = false;
      }
      childOfRow.add(children.length);
      final result = row.result;
      if (result != null) {
        children.add(
          GlobalSearchResultRow(
            key: ValueKey('global-search-row-${result.entry.id}'),
            entry: result.entry,
            height: _rowHeight,
            transition: _fast,
            previews: _previews,
            isHighlighted: isHighlighted,
            onHover: onHover,
            onTap: () => _openResult(result.entry),
          ),
        );
      } else {
        children.add(
          GlobalSearchMoreRow(
            key: ValueKey('global-search-more-${kind.name}'),
            label: '${row.moreCount} más en ${kind.groupTitle.toLowerCase()}',
            height: _rowHeight,
            isHighlighted: isHighlighted,
            onHover: onHover,
            onTap: () => unawaited(_expand(kind)),
          ),
        );
      }
    }

    return GlobalSearchSelectionList(
      controller: _scroll,
      selected: highlight == null || highlight >= childOfRow.length
          ? null
          : childOfRow[highlight],
      // Otras filas (otra búsqueda, un grupo abierto): la marca salta en vez
      // de deslizarse desde un lugar que ya no existe.
      rowsKey: '$topHit|$corrected|${rows.map((row) => row.key).join('|')}',
      revealRequest: _revealRequest,
      children: children,
    );
  }

  Widget _buildFooter(BuildContext context, {required bool isCompact}) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final ink = roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.labelSmall?.copyWith(color: ink);

    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: roles?.hairline ?? theme.dividerColor),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          // Las teclas sólo se dicen donde hay teclado.
          if (!isCompact) ...[
            Text('↑ ↓ moverse', style: style),
            const SizedBox(width: 14),
            Text(_commandInput == null ? '↵ abrir' : '↵ abrir la acción',
                style: style),
          ],
          const Spacer(),
          if (_commandInput == null && _controller.outcome.query != null)
            Text(
              _resultCountLabel(_controller.outcome.totalCount),
              style: style,
            )
          else if (_commandInput == null)
            Text('/ acciones rápidas', style: style),
        ],
      ),
    );
  }
}
