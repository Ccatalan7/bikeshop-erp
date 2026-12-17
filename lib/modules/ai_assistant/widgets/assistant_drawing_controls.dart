import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../models/assistant_drawing.dart';
import '../models/assistant_figures.dart';
import '../services/assistant_drawing_controller.dart';
import 'assistant_drawing_look.dart';

/// Lo que concluyó el asistente y, si alguien lo miró de otra forma, cómo
/// volver ahí.
class AssistantDrawingTitle extends StatelessWidget {
  const AssistantDrawingTitle({
    super.key,
    required this.look,
    required this.title,
    this.onBack,
  });

  final AssistantDrawingLook look;
  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final back = onBack;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: look.title),
          ),
        ),
        if (back != null)
          TextButton(
            onPressed: back,
            style: TextButton.styleFrom(
              foregroundColor: look.strong,
              minimumSize: Size(0, look.touch ? 48 : 28),
              padding: const EdgeInsets.only(left: 14),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: look.body.copyWith(
                fontSize: 13.4,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Volver'),
          ),
      ],
    );
  }
}

/// Qué se dibuja, dicho en una línea: «Vendido · por mes · jul – dic». Cada
/// palabra que se puede cambiar lleva su flecha.
class AssistantDrawingControls extends StatelessWidget {
  const AssistantDrawingControls({
    super.key,
    required this.look,
    required this.controller,
  });

  final AssistantDrawingLook look;
  final AssistantDrawingController controller;

  @override
  Widget build(BuildContext context) {
    final cut = controller.cut;
    final isMap = controller.kind == AssistantDrawingKind.map;
    final plain = look.quiet.copyWith(fontWeight: FontWeight.w600);
    final by = '${cut.byLabel}${controller.cumulative ? ', acumulado' : ''}';
    if (cut.measures.length < 2 &&
        cut.periods.isEmpty &&
        (cut.views.length < 2 || isMap)) {
      // Nada que cambiar: es sólo una línea.
      return Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          <String>[
            for (final filter in cut.filters) filter.label,
            '${cut.measureLabel} $by',
            cut.period,
          ].join(' · '),
          style: look.quiet,
        ),
      );
    }
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final filter in cut.filters)
          _Plain(look: look, text: filter.label, style: plain),
        if (cut.measures.length > 1)
          _Word(
            look: look,
            text: cut.measureLabel,
            title: 'Medida',
            choices: <_Choice>[
              for (final one in cut.measures)
                _Choice(
                  one.label,
                  selected: one.key == cut.measure,
                  run: () => controller.measure(one.key),
                ),
            ],
          )
        else
          _Plain(look: look, text: cut.measureLabel, style: plain),
        // Un mapa cruza dos cosas: cambiar una lo deja sin sentido.
        if (cut.views.length > 1 && !isMap)
          _Word(
            look: look,
            text: by,
            title: 'Cómo se mira',
            choices: <_Choice>[
              for (final one in cut.views)
                _Choice(
                  capitalized(one.label),
                  selected: one.key == cut.by,
                  run: () => controller.cutBy(one.key),
                ),
              if (cut.isByTime)
                _Choice(
                  'Acumulado',
                  selected: controller.cumulative,
                  apart: true,
                  run: () async =>
                      controller.accumulate(!controller.cumulative),
                ),
            ],
          )
        else
          _Plain(look: look, text: by, style: plain),
        if (cut.periods.isNotEmpty)
          _Word(
            look: look,
            text: cut.period,
            title: 'Fechas',
            choices: <_Choice>[
              for (final one in cut.periods)
                _Choice(
                  one.label,
                  selected: one.start == cut.start && one.end == cut.end,
                  run: () => controller.during(one),
                ),
              if (!isMap)
                _Choice(
                  'Comparar con lo anterior',
                  selected: cut.compare != 'none',
                  apart: true,
                  run: () => controller.compare(cut.compare == 'none'),
                ),
            ],
          )
        else
          _Plain(look: look, text: cut.period, style: plain),
      ],
    );
  }
}

class _Choice {
  const _Choice(
    this.label, {
    required this.selected,
    required this.run,
    this.apart = false,
  });

  final String label;
  final bool selected;
  final Future<void> Function() run;

  /// Se prende y se apaga aparte de las demás.
  final bool apart;
}

class _Plain extends StatelessWidget {
  const _Plain({required this.look, required this.text, required this.style});

  final AssistantDrawingLook look;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: look.touch ? 48 : 32),
        child: Center(
          widthFactor: 1,
          child: Text(text, style: style),
        ),
      );
}

class _Word extends StatelessWidget {
  const _Word({
    required this.look,
    required this.text,
    required this.title,
    required this.choices,
  });

  final AssistantDrawingLook look;
  final String text;
  final String title;
  final List<_Choice> choices;

  static const double _width = 244;

  Future<void> _pick(BuildContext context) async {
    final picked = await showVbSurface<_Choice>(
      anchorContext: context,
      title: title,
      // Del ancho de lo que dice: más ancho, el de las fechas no cabía bajo su
      // palabra y se abría hacia afuera del panel.
      minWidth: _width,
      maxWidth: _width,
      builder: (context) => _Choices(choices: choices),
    );
    if (picked != null) unawaited(picked.run());
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '$title: $text',
        onTap: () => unawaited(_pick(context)),
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => unawaited(_pick(context)),
            borderRadius: BorderRadius.circular(6),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: look.touch ? 48 : 32),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      text,
                      style: look.quiet.copyWith(
                        fontWeight: FontWeight.w600,
                        color: look.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 1),
                  Icon(Icons.expand_more, size: 17, color: look.quietInk),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Choices extends StatelessWidget {
  const _Choices({required this.choices});

  final List<_Choice> choices;

  @override
  Widget build(BuildContext context) {
    final look = AssistantDrawingLook.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (index, choice) in choices.indexed) ...<Widget>[
            if (choice.apart && index > 0)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                color: look.line,
              ),
            Semantics(
              button: true,
              selected: choice.selected,
              inMutuallyExclusiveGroup: !choice.apart,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(choice),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: look.rowHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            choice.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                choice.selected ? look.strongBody : look.body,
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 18,
                          child: choice.selected
                              ? Icon(Icons.check, size: 18, color: look.strong)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
