import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/services/chat_after_hours_controller.dart';
import '../../bikeshop/services/chat_after_hours_service.dart';
import '../../bikeshop/services/chat_review_controller.dart';
import '../../bikeshop/services/chat_review_service.dart';
import '../../bikeshop/widgets/chat_review_view.dart' show ChatReviewSection;
import '../../bikeshop/widgets/claude_acts_section.dart';
import '../services/ai_assistant_session_service.dart';
import 'ai_assistant_credit_meter.dart';
import 'ai_assistant_model_picker.dart';
import 'ai_assistant_surfaces.dart';

/// Los ajustes del Asistente IA (2026-12-16), dentro del mismo panel: el
/// crédito, con qué modelo contesta, y cómo trabaja Claude en los chats, con
/// el camino a lo que registró.
class AIAssistantSettingsView extends StatefulWidget {
  const AIAssistantSettingsView({super.key, required this.onOpenChats});

  /// Abre lo que Claude hizo en los chats, en esa parte.
  final ValueChanged<ChatReviewSection> onOpenChats;

  @override
  State<AIAssistantSettingsView> createState() =>
      _AIAssistantSettingsViewState();
}

class _AIAssistantSettingsViewState extends State<AIAssistantSettingsView> {
  late final ChatReviewController _reviews =
      context.read<ChatReviewController>();
  late final ChatAfterHoursController? _afterHours =
      context.read<ChatAfterHoursController?>();

  @override
  void initState() {
    super.initState();
    _reviews.attach();
    _afterHours?.attach();
  }

  @override
  void dispose() {
    _afterHours?.detach();
    _reviews.detach();
    super.dispose();
  }

  /// Lo que Claude hace solo, abierto o cerrado. Nulo hasta que alguien lo
  /// toca.
  bool? _acts;

  Future<void> _set(Future<String?> Function() change) async {
    final error = await change();
    if (error == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  void _openReports() {
    final workspaces = context.read<WorkspaceManager>();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => workspaces.openRouteInWorkspace('/reportes'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    final reviews = context.watch<ChatReviewController>();
    final afterHours = context.watch<ChatAfterHoursController?>();
    final pending = reviews.pendingCount;
    final reviewMode = reviews.mode;
    final afterMode = afterHours?.mode;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListView(
        key: const PageStorageKey<String>('ai-assistant-settings'),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: <Widget>[
          if (session.creditStatus != null) ...<Widget>[
            const AISurfaceTitle(title: 'Crédito de Claude'),
            const AISurface(child: AIAssistantCreditMeter()),
          ],
          const AISurfaceTitle(title: 'Modelo del asistente'),
          const AISurface(child: AIAssistantModelPicker()),
          const AISurfaceTitle(title: 'Claude en los chats'),
          AISurface.rows(
            children: <Widget>[
              _Lane<ChatReviewMode>(
                key: const ValueKey<String>('ai-settings-agreements'),
                title: ChatReviewSection.agreements.label,
                detail: pending == 0 ? null : '$pending por revisar',
                mode: reviewMode,
                // De menos a más, como la de abajo.
                modes: <ChatReviewMode, String>{
                  for (final mode in ChatReviewMode.values.reversed)
                    mode: mode.label,
                },
                onOpen: () => widget.onOpenChats(ChatReviewSection.agreements),
                onMode: reviews.overview?.canEdit ?? false
                    ? (mode) => unawaited(_set(() => reviews.setMode(mode)))
                    : null,
              ),
              if (reviews.overview case final overview?
                  when overview.acts.isNotEmpty &&
                      reviewMode == ChatReviewMode.act)
                ClaudeActsSection(
                  acts: overview.acts,
                  isOn: reviews.actOn,
                  open: _acts,
                  onToggle: (open) => setState(() => _acts = open),
                  onChanged: overview.canEdit
                      ? (act, on) => unawaited(
                            _set(() => reviews.setAct(act.type, on: on)),
                          )
                      : null,
                  gutter: AISurface.inset,
                ),
              if (afterHours != null) ...<Widget>[
                const AISurfaceRule(),
                _Lane<ChatAfterHoursMode>(
                  key: const ValueKey<String>('ai-settings-after-hours'),
                  title: 'Respuestas · taller cerrado',
                  mode: afterMode,
                  modes: <ChatAfterHoursMode, String>{
                    for (final mode in ChatAfterHoursMode.values)
                      mode: mode.label,
                  },
                  onOpen: () =>
                      widget.onOpenChats(ChatReviewSection.afterHours),
                  onMode: afterHours.overview?.canEdit ?? false
                      ? (mode) =>
                          unawaited(_set(() => afterHours.setMode(mode)))
                      : null,
                ),
                const AISurfaceRule(),
                _Lane<ChatAfterHoursMode>(
                  key: const ValueKey<String>('ai-settings-cover'),
                  title: 'Respuestas · taller abierto',
                  mode: afterHours.coverMode,
                  modes: <ChatAfterHoursMode, String>{
                    for (final mode in ChatAfterHoursMode.values)
                      mode: mode.label,
                  },
                  onOpen: () =>
                      widget.onOpenChats(ChatReviewSection.afterHours),
                  onMode: afterHours.overview?.canEdit ?? false
                      ? (mode) =>
                          unawaited(_set(() => afterHours.setCoverMode(mode)))
                      : null,
                ),
              ],
            ],
          ),
          if (session.canReportProblems) ...<Widget>[
            const AISurfaceTitle(title: 'Problemas'),
            AISurface(
              child: _Open(
                key: const ValueKey<String>('ai-report-open-list'),
                title: 'Reportes',
                onTap: _openReports,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una fila que abre algo: su nombre, lo que dice y la flecha.
class _Open extends StatelessWidget {
  const _Open({
    super.key,
    required this.title,
    required this.onTap,
    this.detail,
  });

  final String title;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? 50 : 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 8, AISurface.inset - 4, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (detail case final text?) ...<Widget>[
                  const SizedBox(width: 12),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.8,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una forma de trabajar en los chats: cómo está puesta y lo que hizo. Quien no
/// la puede cambiar sólo lee cómo está.
class _Lane<T> extends StatelessWidget {
  const _Lane({
    super.key,
    required this.title,
    required this.mode,
    required this.modes,
    required this.onOpen,
    required this.onMode,
    this.detail,
  });

  final String title;
  final String? detail;

  /// Null hasta que se lee.
  final T? mode;
  final Map<T, String> modes;
  final VoidCallback onOpen;
  final ValueChanged<T>? onMode;

  @override
  Widget build(BuildContext context) {
    final mode = this.mode;
    final change = onMode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Open(
          title: title,
          detail: change == null && mode != null ? modes[mode] : detail,
          onTap: onOpen,
        ),
        if (mode != null && change != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 0, AISurface.inset, 14),
            child: VbSegmented<T>(
              groupLabel: title,
              value: mode,
              onChanged: change,
              options: <VbSegmentedOption<T>>[
                for (final MapEntry(:key, :value) in modes.entries)
                  VbSegmentedOption<T>(value: key, label: value),
              ],
            ),
          ),
      ],
    );
  }
}
