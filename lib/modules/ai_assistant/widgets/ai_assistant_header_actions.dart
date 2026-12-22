import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/ai_assistant_session_state.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../models/ai_assistant_usage.dart';
import '../services/ai_assistant_session_service.dart';
import 'ai_assistant_model_picker.dart';
import 'ai_row_button.dart';

/// Lo del asistente en el encabezado de la barra, igual en todas sus pestañas:
/// con qué modelo contesta y cuánto crédito queda, que abre los ajustes, y la
/// bandera para reportar un problema desde donde se esté.
class AIAssistantHeaderActions extends StatelessWidget {
  const AIAssistantHeaderActions({super.key, required this.room});

  /// El ancho del encabezado: si no cabe el modelo, queda el crédito.
  final double room;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    if (session.status != AIAssistantSessionStatus.ready) {
      return const SizedBox.shrink();
    }
    // Se pide lo que se muestra cuando se dibuja con la sesión lista.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      session
        ..ensureModelOptions()
        ..ensureFreshCredit();
    });
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _SettingsChip(session: session, room: room, touch: touch),
        if (session.canReportProblems) ...<Widget>[
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey<String>('ai-report-mode-start'),
            icon: Icon(
              session.isReporting ? Icons.flag : Icons.flag_outlined,
              size: touch ? 22 : 19,
            ),
            tooltip: 'Reportar un problema',
            isSelected: session.isReporting,
            onPressed: session.canSend || session.isReporting
                ? () => unawaited(startAIAssistantReport(context))
                : null,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tight(Size.square(touch ? 48 : 34)),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SettingsChip extends StatelessWidget {
  const _SettingsChip({
    required this.session,
    required this.room,
    required this.touch,
  });

  final AIAssistantSessionService session;
  final double room;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final credit = session.creditStatus;
    final available = credit?.availableMicrousd;
    final stopped = credit?.stopped ?? false;
    // Todavía queda, pero no alcanza hasta que se renueve: se avisa aquí, donde
    // se mira, antes de que Claude se detenga.
    final endsAt =
        credit != null && credit.fallsShort ? credit.runsOutAt : null;
    final amount = stopped
        ? 'Sin crédito'
        : available == null
            ? null
            : formatUsd(available);
    final model = session.currentModelOption?.label ??
        aiAssistantModelWords(session.modelChoice);
    final showsModel = amount == null || (!touch && room >= 390);
    final showsAny = touch || room >= 310;
    final style = aiButtonText(context, 13, FontWeight.w600)?.copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Semantics(
      container: true,
      button: true,
      label: <String>[
        'Ajustes del asistente',
        model,
        if (amount != null) stopped ? amount : 'quedan $amount',
        if (endsAt != null) 'alcanza hasta el ${formatShortDate(endsAt)}',
      ].join(', '),
      onTap: () => _open(context),
      excludeSemantics: true,
      child: FilledButton(
        key: const ValueKey<String>('ai-assistant-settings-chip'),
        onPressed: () => _open(context),
        style: FilledButton.styleFrom(
          // En el oscuro el encabezado ya es un tono más claro.
          backgroundColor: scheme.brightness == Brightness.dark
              ? scheme.surfaceContainerHighest
              : AIRowButton.fillOf(scheme),
          foregroundColor: scheme.onSurface,
          elevation: 0,
          shadowColor: Colors.transparent,
          visualDensity: VisualDensity.standard,
          minimumSize: Size(0, touch ? 38 : 28),
          tapTargetSize: touch
              ? MaterialTapTargetSize.padded
              : MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.fromLTRB(showsAny ? 11 : 7, 0, 7, 0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(touch ? 11 : 10),
          ),
          textStyle: style,
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(
                    color: VinabikeThemeRoles.of(context).focusRing,
                    width: 2,
                  )
                : null,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (showsAny) ...<Widget>[
              Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    if (showsModel) TextSpan(text: model),
                    if (showsModel && amount != null)
                      TextSpan(
                        text: ' · ',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    if (amount != null)
                      TextSpan(
                        text: amount,
                        style: TextStyle(
                          color: stopped
                              ? VinabikeThemeRoles.of(context).danger.accent
                              : endsAt != null
                                  ? VinabikeThemeRoles.of(context)
                                      .warning
                                      .accent
                                  : showsModel
                                      ? scheme.onSurfaceVariant
                                      : null,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
              ),
              const SizedBox(width: 6),
            ],
            Icon(Icons.tune, size: 17, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    if (session.modelOptions.isEmpty) unawaited(session.loadModelOptions());
    context
        .read<RightToolbarService>()
        .selectAssistantTab(AssistantTab.settings);
  }
}

/// «Reportar un problema»: una conversación nueva que lleva dónde estaba quien
/// reporta. La pantalla es la que se ve en su pestaña. Lo que estaba escrito
/// en la caja se queda.
Future<void> startAIAssistantReport(BuildContext context) async {
  final session = context.read<AIAssistantSessionService>();
  final toolbar = context.read<RightToolbarService>();
  if (!session.isReporting) {
    final workspace = context.read<WorkspaceManager>().activeWorkspace;
    final info = await PackageInfo.fromPlatform();
    final build = info.buildNumber.trim();
    final route = (workspace?.currentRoute ?? '').trim();
    final title = (workspace?.title ?? '').trim();
    session.startReport(
      AIAssistantReportContext(
        screen: title.isEmpty ? 'ERP' : title,
        route: route.startsWith('/') ? route : '/',
        appVersion: build.isEmpty || !RegExp(r'^[0-9]{1,6}$').hasMatch(build)
            ? info.version
            : '${info.version}+$build',
        platform: _platform(),
      ),
    );
  }
  toolbar.selectAssistantTab(AssistantTab.conversation);
}

String _platform() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS => 'macos',
    TargetPlatform.windows => 'windows',
    TargetPlatform.linux => 'linux',
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.fuchsia => 'linux',
  };
}
