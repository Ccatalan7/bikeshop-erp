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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (index, choice) in choices.indexed) ...<Widget>[
          if (index > 0) const AISurfaceRule.inner(),
          _ModelRow(
            key: ValueKey<String>('ai-model-option-${choice.name}'),
            choice: choice,
            option: options[choice],
            selected: choice == session.modelChoice,
            onTap: () => unawaited(session.setModelChoice(choice)),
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
    required this.selected,
    required this.onTap,
  });

  final AIAssistantModelChoice choice;
  final AIAssistantModelOption? option;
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
