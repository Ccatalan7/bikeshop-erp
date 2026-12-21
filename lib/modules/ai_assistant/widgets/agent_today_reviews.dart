part of 'agent_today_view.dart';

/// Una tarea por bici, también si son dos de un mismo trabajo. En el resumen
/// dentro del chat ya hay una superficie y sólo se muestran [peek] filas.
List<Widget> _reviewGroup(
  BuildContext context,
  AgentTodayController controller,
  AgentTodayHandlers handlers, {
  int? peek,
}) {
  final tasks = controller.reviews;
  if (tasks.isEmpty && !controller.reviewsFailed) return const [];
  final reviewer = tasks.firstOrNull?.reviewerName?.trim() ?? '';
  final touch = handlers.touch ||
      Theme.of(context).platform == TargetPlatform.android ||
      Theme.of(context).platform == TargetPlatform.iOS;
  final rows = <Widget>[
    if (controller.reviewsFailed)
      agentTodayRow(
        context,
        icon: Icons.cloud_off_outlined,
        title: 'Revisiones sin actualizar',
        facts: const [],
        touch: touch,
        button: AIRowButton(
          label: 'Reintentar',
          touch: touch,
          width: AIRowButton.columnWidth,
          busy: false,
          semanticLabel: 'Reintentar la lectura de revisiones',
          onPressed: controller.refreshReviews,
        ),
      ),
    for (final (index, task) in tasks.take(peek ?? tasks.length).indexed) ...[
      if (index > 0 || controller.reviewsFailed) const AISurfaceRule(),
      _reviewRow(context, controller, task, handlers.now, touch),
    ],
  ];
  final heading = AISurfaceTitle(
    title: reviewer.isEmpty ? 'Por revisar' : 'Revisa $reviewer',
    trailing: tasks.isEmpty
        ? null
        : tasks.length == 1
            ? '1 bici'
            : '${tasks.length} bicis',
  );
  return peek == null
      ? [heading, AISurface.rows(children: rows)]
      : [
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: AISurface.inset - 4),
            child: heading,
          ),
          ...rows,
        ];
}

Widget _reviewRow(
  BuildContext context,
  AgentTodayController controller,
  QuickReviewTask task,
  DateTime now,
  bool touch,
) {
  final id = task.jobBikeId;
  final missing = task.missing;
  final progress =
      '${missing == 1 ? 'Falta' : 'Faltan'} $missing de ${task.total}';
  final age = now.difference(task.arrivedAt);
  final since = switch (age.inMinutes) {
    <= 0 => 'Recién llegada',
    < 60 => 'Hace ${age.inMinutes} min',
    < 1440 => 'Hace ${age.inHours} h',
    _ => age.inDays == 1 ? 'Hace 1 día' : 'Hace ${age.inDays} días',
  };
  return agentTodayRow(
    context,
    icon: Icons.assignment_outlined,
    title: task.bikeName,
    touch: touch,
    facts: [
      AgentTodayFact(progress, urgent: true),
      AgentTodayFact(since),
    ],
    button: AIRowButton(
      key: ValueKey('agent-today-review-$id'),
      label: 'Revisar',
      busy: controller.isBusy(id),
      touch: touch,
      width: AIRowButton.columnWidth,
      semanticLabel: 'Revisar · ${task.bikeName}',
      onPressed: () => controller.openReview(
        id,
        () => openQuickReview(context, id),
      ),
    ),
  );
}
