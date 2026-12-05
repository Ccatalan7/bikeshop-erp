import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/ai_assistant_session_state.dart';
import '../models/ai_assistant_usage.dart';
import '../services/ai_assistant_session_service.dart';

/// El chip del encabezado del asistente: qué modelo contesta y, al tocarlo,
/// el menú para cambiarlo. El modelo concreto de cada opción y su precio los
/// dice el servidor; mientras no contesta, el chip dice la opción en palabras.
class AIAssistantModelPicker extends StatefulWidget {
  const AIAssistantModelPicker({super.key});

  @override
  State<AIAssistantModelPicker> createState() => _AIAssistantModelPickerState();
}

class _AIAssistantModelPickerState extends State<AIAssistantModelPicker> {
  final MenuController _menu = MenuController();

  static String _choiceWords(AIAssistantModelChoice choice) => switch (choice) {
        AIAssistantModelChoice.frontier => 'El más capaz',
        AIAssistantModelChoice.deep => 'El recomendado',
        AIAssistantModelChoice.fast => 'El rápido',
        AIAssistantModelChoice.light => 'El más barato',
      };

  static String _choiceDescription(AIAssistantModelChoice choice) =>
      switch (choice) {
        AIAssistantModelChoice.frontier =>
          'Para lo más difícil: piensa más a fondo y cuesta el doble que '
              'Opus.',
        AIAssistantModelChoice.deep =>
          'Cruza ventas, taller e inventario con varias consultas.',
        AIAssistantModelChoice.fast =>
          'Más rápido y a la mitad del precio de Opus. Bueno para preguntas '
              'directas.',
        AIAssistantModelChoice.light =>
          'Para consultas simples y rápidas: cuesta mucho menos que los '
              'demás.',
      };

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    if (session.status != AIAssistantSessionStatus.ready) {
      return const SizedBox.shrink();
    }
    // El chip pide lo que muestra cuando se dibuja con la sesión lista; el
    // panel en sí no hace trabajo al abrirse.
    if (session.modelOptions.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) session.ensureModelOptions();
      });
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = session.currentModelOption;
    final label = current?.label ?? _choiceWords(session.modelChoice);
    final byChoice = <AIAssistantModelChoice, AIAssistantModelOption>{
      for (final option in session.modelOptions) option.choice: option,
    };
    // Se ofrece lo que el servidor ofrece, en su orden; mientras no contesta,
    // lo que esta app conoce.
    final choices = session.modelOptions.isEmpty
        ? AIAssistantModelChoice.values
        : <AIAssistantModelChoice>[
            for (final option in session.modelOptions) option.choice,
          ];

    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(scheme.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(6),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: scheme.outlineVariant),
          ),
        ),
      ),
      menuChildren: <Widget>[
        for (final choice in choices)
          _ModelMenuItem(
            key: ValueKey<String>('ai-model-option-${choice.name}'),
            title: byChoice[choice]?.label ?? _choiceWords(choice),
            description: _choiceDescription(choice),
            option: byChoice[choice],
            selected: choice == session.modelChoice,
            onPressed: () => unawaited(session.setModelChoice(choice)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: SizedBox(
            width: 276,
            child: Text(
              'Queda guardado para ti, en todos tus equipos. Puedes cambiarlo '
              'en medio de una conversación: sigue con el nuevo.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
      builder: (context, controller, _) {
        return Semantics(
          button: true,
          label: 'Modelo del asistente: $label. Cambiar modelo',
          excludeSemantics: true,
          child: Tooltip(
            message: 'Elegir el modelo del asistente',
            child: InkWell(
              key: const ValueKey<String>('ai-model-picker'),
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (session.modelOptions.isEmpty) {
                  unawaited(session.loadModelOptions());
                }
                controller.isOpen ? controller.close() : controller.open();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: Ink(
                  padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ModelMenuItem extends StatelessWidget {
  const _ModelMenuItem({
    super.key,
    required this.title,
    required this.description,
    required this.option,
    required this.selected,
    required this.onPressed,
  });

  final String title;
  final String description;
  final AIAssistantModelOption? option;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final input = option?.inputMicrousdPerMTok;
    final output = option?.outputMicrousdPerMTok;
    final price = input == null || output == null
        ? null
        : '${formatPricePerMTok(input)} entrada · '
            '${formatPricePerMTok(output)} salida por millón';
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: MenuItemButton(
        onPressed: onPressed,
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(288, 48)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          backgroundColor: WidgetStatePropertyAll(
            selected ? scheme.secondaryContainer : Colors.transparent,
          ),
        ),
        leadingIcon: SizedBox(
          width: 18,
          child: selected
              ? Icon(Icons.check_rounded, size: 18, color: scheme.primary)
              : null,
        ),
        child: SizedBox(
          width: 240,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color:
                      selected ? scheme.onSecondaryContainer : scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              if (price != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  price,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
