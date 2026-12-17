import 'package:flutter/material.dart';

import '../models/assistant_drawing.dart';
import '../models/assistant_figures.dart';
import 'assistant_drawing_look.dart';

/// Cuánto va y cuánto falta para llegar.
class AssistantGoalView extends StatelessWidget {
  const AssistantGoalView({super.key, required this.goal});

  final AssistantGoal goal;

  @override
  Widget build(BuildContext context) {
    final look = AssistantDrawingLook.of(context);
    final missing = goal.target - goal.value;
    final reached = missing <= 0;
    final value = cutAmount(goal.value, goal.unit);
    final target = cutAmount(goal.target, goal.unit);
    final left = cutAmount(missing.abs(), goal.unit);
    return Semantics(
      container: true,
      label: '${goal.title}. ${goal.valueName}: $value. '
          '${reached ? 'De más' : 'Falta'}: $left. ${goal.targetName}: $target',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(goal.title, style: look.title),
          if (goal.note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(note, style: look.quiet),
            ),
          const SizedBox(height: 14),
          Container(
            height: 12,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: look.track,
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (goal.value / goal.target).clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: reached ? look.good : look.strong,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 8,
            children: <Widget>[
              _Figure(look: look, name: goal.valueName, amount: value),
              _Figure(
                look: look,
                name: reached ? 'De más' : 'Falta',
                amount: left,
              ),
              _Figure(look: look, name: goal.targetName, amount: target),
            ],
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.look, required this.name, required this.amount});

  final AssistantDrawingLook look;
  final String name;
  final String amount;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(name, style: look.quiet.copyWith(fontSize: 12.6)),
          Text(
            amount,
            style: look.strongBody.copyWith(
              fontSize: 15.4,
              letterSpacing: -0.2,
            ),
          ),
        ],
      );
}
