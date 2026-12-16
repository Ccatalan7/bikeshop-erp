import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/agent_today.dart';
import '../services/agent_today_controller.dart';

/// Las preguntas del manual de hoy, de a una: lo que sólo sabe quien atiende
/// y no quedó escrito en ninguna parte (`shop_manual_questions`,
/// 20261216130000). Contestar no detiene nada y «No sé» también vale.
class AgentTodayQuestions extends StatefulWidget {
  const AgentTodayQuestions({super.key});

  @override
  State<AgentTodayQuestions> createState() => _AgentTodayQuestionsState();
}

class _AgentTodayQuestionsState extends State<AgentTodayQuestions> {
  final _answer = TextEditingController();
  List<AgentTodayQuestion>? _questions;
  int _index = 0;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final read = await context.read<AgentTodayController>().loadQuestions();
      if (mounted) setState(() => _questions = read);
    } catch (error) {
      debugPrint('[AgentToday] questions failed: $error');
      if (mounted) setState(() => _error = 'No cargaron');
    }
  }

  Future<void> _save(AgentTodayQuestion question, String? answer) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context
          .read<AgentTodayController>()
          .answerQuestion(question.id, answer);
      if (!mounted) return;
      _answer.clear();
      setState(() {
        _questions = [
          for (final other in _questions!)
            if (other.id != question.id) other,
        ];
        _index = 0;
      });
    } catch (error) {
      debugPrint('[AgentToday] answer failed: $error');
      // Lo escrito se queda.
      if (mounted) setState(() => _error = 'No se guardó');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final questions = _questions;
    if (questions == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: _error == null
            ? const LinearProgressIndicator(minHeight: 2)
            : Row(
                children: [
                  Expanded(child: Text(_error!)),
                  TextButton(
                    onPressed: () => unawaited(_load()),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
      );
    }
    if (questions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Contestadas',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      );
    }
    final question = questions[_index % questions.length];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          question.question,
          style: TextStyle(
            fontSize: 14,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        if (question.context != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              question.context!,
              style: TextStyle(
                fontSize: 12.6,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 9),
        TextField(
          key: const ValueKey('agent-today-answer'),
          controller: _answer,
          enabled: !_saving,
          minLines: 2,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: 'Respuesta',
            errorText: _error,
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
          ),
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder(
          valueListenable: _answer,
          builder: (context, value, _) => Wrap(
            spacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                key: const ValueKey('agent-today-answer-save'),
                onPressed: _saving || value.text.trim().isEmpty
                    ? null
                    : () => unawaited(_save(question, value.text.trim())),
                child: const Text('Guardar'),
              ),
              TextButton(
                onPressed:
                    _saving ? null : () => unawaited(_save(question, null)),
                child: const Text('No sé'),
              ),
              if (questions.length > 1)
                TextButton(
                  onPressed: _saving ? null : () => setState(() => _index++),
                  child: const Text('Otra'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
