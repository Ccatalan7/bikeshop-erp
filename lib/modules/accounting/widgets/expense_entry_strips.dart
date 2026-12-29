import 'package:flutter/material.dart';

import '../../../shared/services/network/transport_failure.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/expense_page.dart' show expenseSaid;

/// El gasto que se acaba de anotar, mientras el formulario espera el siguiente:
/// qué quedó y cómo volver a él.
class ExpenseSavedStrip extends StatelessWidget {
  const ExpenseSavedStrip({
    super.key,
    required this.what,
    required this.total,
    required this.onOpen,
  });

  final String what;
  final double total;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final said = expenseSaid(what);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(children: [
          Icon(Icons.check_circle,
              size: 20, color: VinabikeThemeRoles.of(context).success.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                'Registrado',
                jobStepMoney(total),
                if (said.isNotEmpty) said,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          TextButton(
            onPressed: onOpen,
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            child: const Text('Ver ›'),
          ),
        ]),
      ),
    );
  }
}

/// Lo que pasó al leer una boleta o al guardar.
typedef ExpenseEntryNote = ({String text, bool isProblem, bool isSafe});

/// Un guardado que no terminó: a salvo en el equipo no es un error.
ExpenseEntryNote expenseSaveFailure(Object error, {required String failed}) => (
      text: describeSaveFailure(error, failed: failed),
      isProblem: true,
      isSafe: error is ErpConnectionException && error.kept,
    );

/// Va sobre el botón y no flotando: el aviso flotante lo tapaba.
class ExpenseNoteStrip extends StatelessWidget {
  const ExpenseNoteStrip(this.note, {super.key});

  final ExpenseEntryNote note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final tone = !note.isProblem
        ? roles.neutral
        : note.isSafe
            ? roles.warning
            : roles.danger;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        color: tone.container,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Text(
          note.text,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(color: tone.onContainer),
        ),
      ),
    );
  }
}
