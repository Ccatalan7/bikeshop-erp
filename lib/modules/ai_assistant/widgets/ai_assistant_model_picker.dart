import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/ai_assistant_usage.dart';
import '../services/ai_assistant_session_service.dart';
import 'ai_assistant_surfaces.dart';

/// Cómo se nombra una opción mientras el servidor no dice qué modelo la
/// atiende.
String aiAssistantModelWords(AIAssistantModelChoice choice) => switch (choice) {
      AIAssistantModelChoice.frontier => 'El más capaz',
      AIAssistantModelChoice.deep => 'Recomendado',
      AIAssistantModelChoice.fast => 'Rápido',
      AIAssistantModelChoice.light => 'El más barato',
    };

/// Los modelos con que puede contestar el asistente, uno por fila, en los
/// ajustes. El modelo concreto de cada opción y su precio los dice el servidor;
/// la elección queda en la cuenta de la persona.
class AIAssistantModelPicker extends StatelessWidget {
  const AIAssistantModelPicker({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    final options = <AIAssistantModelChoice, AIAssistantModelOption>{
      for (final option in session.modelOptions) option.choice: option,
    };
    // Se ofrece lo que el servidor ofrece, en su orden; mientras no contesta,
    // lo que esta app conoce.
    final choices =
        options.isEmpty ? AIAssistantModelChoice.values : options.keys.toList();
    // El servidor cambia de modelo solo cuando el nuevo pasa su prueba: el que
    // entró lo dice en su fila; lo demás, abajo y en una línea.
    final offered = <String>{
      for (final option in options.values) option.model,
    };
    final since = <String, DateTime>{};
    final others = <ClaudeModelNotice>[];
    for (final notice in session.modelNotices) {
      if (notice.isChange && offered.contains(notice.model)) {
        since.putIfAbsent(notice.model, () => notice.at);
      } else if (others.length < 3) {
        others.add(notice);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (index, choice) in choices.indexed) ...<Widget>[
          if (index > 0) const AISurfaceRule.inner(),
          _ModelRow(
            key: ValueKey<String>('ai-model-option-${choice.name}'),
            choice: choice,
            option: options[choice],
            since: since[options[choice]?.model],
            selected: choice == session.modelChoice,
            onTap: () => unawaited(session.setModelChoice(choice)),
          ),
        ],
        if (others.isNotEmpty) ...<Widget>[
          const AISurfaceRule(),
          Padding(
            key: const ValueKey<String>('ai-model-notices'),
            padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final notice in others)
                  Text(
                    notice.text,
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    super.key,
    required this.choice,
    required this.option,
    required this.since,
    required this.selected,
    required this.onTap,
  });

  final AIAssistantModelChoice choice;
  final AIAssistantModelOption? option;

  /// Desde cuándo contesta este modelo, si cambió hace poco.
  final DateTime? since;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final words = aiAssistantModelWords(choice);
    final input = option?.inputMicrousdPerMTok;
    final output = option?.outputMicrousdPerMTok;
    final quiet = TextStyle(
      fontSize: 12.8,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AISurface.inset, vertical: 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text.rich(
                      TextSpan(
                        text: option?.label ?? words,
                        children: <InlineSpan>[
                          if (option != null)
                            TextSpan(
                              text: '  $words',
                              style: quiet.copyWith(
                                fontWeight: FontWeight.w400,
                                letterSpacing: 0,
                              ),
                              children: <InlineSpan>[
                                if (since case final since?) ...<InlineSpan>[
                                  const TextSpan(text: ' · '),
                                  TextSpan(
                                    text: 'desde el ${formatShortDate(since)}',
                                    style: TextStyle(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (input != null && output != null)
                      Text(
                        '${formatPricePerMTok(input)} entrada · '
                        '${formatPricePerMTok(output)} salida por millón',
                        style: quiet,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 22,
                height: 28,
                child: selected
                    ? Icon(Icons.check, size: 22, color: scheme.primary)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
