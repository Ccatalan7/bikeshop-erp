import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/widgets/toolbar_tool_presentation.dart';

void main() {
  late String mainSource;
  late String mainLayoutSource;
  late String rightToolbarSource;
  late String breakpointsSource;
  late String responsiveViewportSource;
  late String zoomScopeSource;
  late String zoomServiceSource;

  setUpAll(() {
    mainSource = File('lib/main.dart').readAsStringSync();
    mainLayoutSource =
        File('lib/shared/widgets/main_layout.dart').readAsStringSync();
    rightToolbarSource =
        File('lib/shared/widgets/right_toolbar.dart').readAsStringSync();
    breakpointsSource = File(
      'packages/vinabike_public_core/lib/shared/utils/responsive_breakpoints.dart',
    ).readAsStringSync();
    responsiveViewportSource = File(
      'lib/shared/utils/responsive_viewport.dart',
    ).readAsStringSync();
    zoomScopeSource = File(
      'lib/shared/widgets/window_zoom_scope.dart',
    ).readAsStringSync();
    zoomServiceSource = File(
      'lib/shared/services/window_zoom_service.dart',
    ).readAsStringSync();
  });

  test('workspace and toolbar chrome share the canonical 900px boundary', () {
    expect(
      RegExp(r'ResponsiveViewport\.usesCompactShell\(').allMatches(mainSource),
      hasLength(1),
    );
    expect(
      mainLayoutSource,
      contains(
        'final showSidebar = '
        'screenWidth >= ResponsiveViewport.desktopMin;',
      ),
    );
    expect(
      mainLayoutSource,
      contains(
        'final screenWidth = '
        'ResponsiveViewport.widthOf(context);',
      ),
    );
    expect(
      RegExp(r'ResponsiveViewport\.usesCompactShell\(context\)')
          .allMatches(mainLayoutSource),
      hasLength(2),
    );

    const matrix = <(double, bool)>[
      (384, true),
      (599, true),
      (600, true),
      (899, true),
      (900, false),
      (1440, false),
    ];
    for (final entry in matrix) {
      expect(
        entry.$1 < 900,
        entry.$2,
        reason: '${entry.$1}px must keep the registered product class.',
      );
    }

    expect(
      breakpointsSource,
      contains('static const double desktopMin = 900;'),
    );
    expect(
      responsiveViewportSource,
      contains(
          'static const double desktopMin = ResponsiveBreakpoints.desktopMin;'),
    );
    expect(
      zoomScopeSource,
      contains('constraints.maxWidth < ResponsiveBreakpoints.desktopMin'),
    );
    expect(zoomServiceSource, isNot(contains('desktopZoomMinWidth')));
  });

  test('stable shell owns desktop tabs without remounting route state', () {
    final rootChrome = _between(
      mainSource,
      'return WorkspacePromptScaffold(',
      'const QueryPerformanceGauge()',
    );
    final shell = _between(
      mainSource,
      'class _WorkspaceShellState',
      'class _WorkspaceRouterView',
    );

    expect(rootChrome, isNot(contains('WorkspaceTabBar')));
    expect(
      rootChrome,
      contains('_WorkspaceShell('),
    );
    expect(
      RegExp(r'_WorkspaceShell\(').allMatches(rootChrome),
      hasLength(1),
      reason: 'Both product classes must retain one stable shell slot.',
    );
    expect(
      rootChrome,
      contains("'authenticated-workspace-shell'"),
    );
    expect(shell, contains('if (compact) {'));
    expect(shell, contains("ValueKey('workspace-tab-bar-placement')"));
    expect(shell, contains('left: navigationWidth'));
    expect(shell, contains('height: topInset'));
    expect(shell, contains('const WorkspaceTabBar(),'));
    expect(
      shell,
      // La franja de la cuenta de quien ya se fue también baja el contenido.
      contains(
          'topInset = WorkspaceShellScope.workspaceBarHeight + accountBand'),
    );
  });

  test('desktop rail actions expose hover, focus, semantics and keyboard tap',
      () {
    final destination = _between(
      mainLayoutSource,
      'class _RailDestination extends StatelessWidget',
      'class _RailBadge extends StatelessWidget',
    );

    expect(
      destination,
      contains('WorkspaceChromeStyle.maybeOf(context)'),
    );
    expect(destination, contains('button: true'));
    expect(destination, contains('child: InkWell('));
    expect(destination, contains('canRequestFocus: enabled && onTap != null'));
    expect(destination, contains('hoverColor:'));
    expect(destination, contains('focusColor:'));
    expect(destination, isNot(contains('GestureDetector(')));
  });

  test('compact tool workspace overlays but does not replace the route stack',
      () {
    final shell = _between(
      mainSource,
      'class _WorkspaceShellState',
      'class _WorkspaceRouterView',
    );
    final compactShell = _between(
      shell,
      'if (compact) {',
      'if (!appearanceService.rightToolbarOverContent)',
    );

    expect(shell, contains('RightToolbar.compactWorkspace(key: _toolbarKey)'));
    expect(shell, contains(': RightToolbar(key: _toolbarKey)'));
    expect(
      shell,
      contains("debugLabel: 'authenticated-workspace-stack'"),
    );
    expect(shell, contains('key: _workspaceStackKey'));
    expect(
      compactShell,
      matches(
        RegExp(
          r'children:\s*\[\s*_buildWorkspaceStack\(topInset:\s*0\),\s*'
          r'Positioned\.fill\(\s*child:\s*Offstage\(',
          multiLine: true,
        ),
      ),
    );
    expect(compactShell, contains('offstage: !hasCompactTool'));
    expect(compactShell, contains('child: toolbar'));
    expect(
      rightToolbarSource,
      contains('const RightToolbar.compactWorkspace({super.key})'),
    );
    expect(
      rightToolbarSource,
      contains('RightToolbarPresentation.compactWorkspace'),
    );
    expect(
      rightToolbarSource,
      contains('return _buildCompactWorkspace(activeTool);'),
    );
    expect(rightToolbarSource, contains('PopScope('));
    expect(rightToolbarSource, contains("tooltip: 'Volver'"));
  });

  // 2026-08-20 · decisión del dueño: «saca del drawer tanto herramientas como
  // el manejo de workspaces». El drawer queda sólo navegación y las
  // herramientas viven en la hoja del tercer ícono del encabezado, que abre
  // directamente en Herramientas y tiene una pestaña para las tareas. Lo que se
  // exige no cambió —el catálogo completo, agrupado, con su tinta y su
  // apertura—, cambió dónde vive.
  test('the tools sheet owns every tool with complete command wiring', () {
    expect(
      mainLayoutSource,
      isNot(contains('enum _AppDrawerMode { navigation, tools }')),
    );
    expect(
      mainLayoutSource,
      isNot(contains("ValueKey('mobile-drawer-mode-\${mode.name}')")),
    );
    expect(
      mainLayoutSource,
      contains("ValueKey('compact-tools-\${tool.name}')"),
    );
    expect(
      mainLayoutSource,
      contains('final visibleTools = resolveVisibleToolbarTools('),
    );
    expect(
      mainLayoutSource,
      contains('for (final group in ToolbarToolGroup.values)'),
    );
    expect(
      mainLayoutSource,
      contains('for (final tool in grouped)'),
    );

    expect(
      toolbarToolPresentationCatalog.keys.toSet(),
      ToolbarTool.values.toSet(),
    );
    expect(
      ToolbarTool.newJob.toolbarPresentation.route,
      '/taller/pegas/nueva',
    );
    expect(ToolbarTool.newJob.toolbarPresentation.opensPanel, isFalse);
    for (final tool in ToolbarTool.values.where(
      (tool) => tool != ToolbarTool.newJob,
    )) {
      expect(
        tool.toolbarPresentation.route,
        isNull,
        reason: '${tool.name} must continue through RightToolbarService.',
      );
      expect(tool.toolbarPresentation.opensPanel, isTrue);
    }

    // Abrir una herramienta sigue teniendo los dos caminos: ruta propia, o
    // panel del toolbar. El router y el servicio se toman ANTES de cerrar la
    // hoja: con el contexto ya muerto el lookup falla en silencio y no abría
    // nada.
    final toolTap = _between(
      mainLayoutSource,
      'void _openTool(ToolbarTool tool) {',
      'Widget _buildTools(BuildContext context)',
    );
    expect(toolTap, contains('final router = GoRouter.of(context);'));
    expect(
      toolTap,
      contains('context.read<RightToolbarService>()'),
    );
    expect(toolTap, contains('if (route != null)'));
    expect(toolTap, contains('router.push(route)'));
    expect(toolTap, contains('toolbarService.openTool(tool)'));
  });

  test('workspace selector is on demand and compact targets stay at least 48',
      () {
    // El selector se mudó del drawer a la pestaña «Tareas» de la hoja del
    // encabezado. Ya no se esconde con una sola tarea —si no se ve, no se puede
    // gestionar—, pero conserva favicon, fijar y la agrupación de pestañas web.
    final selector = _between(
      mainLayoutSource,
      'Widget _buildWorkspaces(BuildContext context) {',
      '@override\n  Widget build(BuildContext context) {\n    final workspaceCount',
    );

    expect(selector, contains("ValueKey('mobile-workspace-selector')"));
    expect(selector, contains('minTileHeight: 48'));
    expect(selector, contains('manager.switchToWorkspaceById(workspace.id)'));
    expect(selector, contains('manager.unpinnedBrowserWorkspaces'));
    expect(selector, contains('BrowserWorkspaceFavicon('));
    expect(
      selector,
      contains("ValueKey('mobile-browser-workspace-group')"),
      reason: 'dos browsers no fijados comparten una sección táctil',
    );
    expect(
      selector,
      contains("ValueKey('mobile-workspace-pin-\${workspace.id}')"),
      reason: 'compacto conserva la salida explícita de la agrupación',
    );

    // Abrir un espacio nuevo es una acción propia y siempre visible: vive
    // fuera del selector, porque hasta el 2026-08-06 el shell compacto sólo
    // podía moverse entre los espacios ya abiertos y no crear el segundo.
    // 2026-08-20 · esto se mudó del drawer a la pestaña «Tareas» de la hoja del
    // encabezado, pero sigue existiendo: hasta el 2026-08-06 el shell compacto
    // no podía crear el segundo espacio, y perderlo lo dejaría otra vez así.
    final newWorkspaceAction = _between(
      mainLayoutSource,
      'Widget _buildNewWorkspaceAction(',
      'Future<void> _openWorkspaceLauncher(',
    );
    expect(newWorkspaceAction, contains("ValueKey('mobile-workspace-new')"));
    expect(newWorkspaceAction, contains('minTileHeight: 48'));
    expect(
      newWorkspaceAction,
      contains('WorkspaceManager.maxWorkspaces'),
      reason: 'el tope de espacios se dice, no se descubre al fallar',
    );

    final launcher = _between(
      mainLayoutSource,
      'Future<void> _openWorkspaceLauncher(',
      '@override\n  Widget build(BuildContext context) {\n    final workspaceCount',
    );
    expect(launcher, contains('workspaceLaunchOptions'));
    expect(launcher, contains('showModalBottomSheet<WorkspaceLaunchOption>'));

    final drawerHeader = _between(
      mainLayoutSource,
      'Widget _buildCompactDrawerHeader(',
      'Widget _buildCompactNavigationSearch(',
    );
    expect(drawerHeader, contains('minimumSize: const Size(48, 48)'));

    // Las pestañas de la hoja del encabezado toman el relevo del conmutador
    // retirado, y su blanco táctil se declara entero, no calculado a mano.
    // 2026-10-08: la pestaña se mudó a su dueño compartido, porque la usan la
    // hoja del encabezado y la pantalla de Mensajes del teléfono.
    final compactTab = _between(
      File('lib/shared/widgets/compact_sheet_parts.dart').readAsStringSync(),
      'class _CompactTab extends StatelessWidget {',
      'class CompactCountBadge extends StatelessWidget {',
    );
    expect(compactTab, contains('height: 48'));
    expect(compactTab, contains('Semantics('));

    expect(
      rightToolbarSource,
      contains("ValueKey('right-toolbar-compact-back')"),
    );
  });
}

String _between(String source, String start, String end) {
  final startIndex = source.indexOf(start);
  expect(startIndex, greaterThanOrEqualTo(0), reason: 'Missing "$start".');
  final endIndex = source.indexOf(end, startIndex + start.length);
  expect(endIndex, greaterThan(startIndex), reason: 'Missing "$end".');
  return source.substring(startIndex, endIndex);
}
