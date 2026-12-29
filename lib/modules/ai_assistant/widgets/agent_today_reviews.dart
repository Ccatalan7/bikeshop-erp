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
    if (controller.reviewsFailed) _reviewsDown(context, controller, touch),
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

Widget _reviewsDown(
  BuildContext context,
  AgentTodayController controller,
  bool touch,
) =>
    agentTodayRow(
      context,
      icon: Icons.cloud_off_outlined,
      title: 'Revisiones sin actualizar',
      facts: const [],
      touch: touch,
      button: AIRowButton(
        label: 'Reintentar',
        touch: touch,
        width: agentTodayButtonWidth(touch: touch),
        busy: false,
        semanticLabel: 'Reintentar la lectura de revisiones',
        onPressed: controller.refreshReviews,
      ),
    );

/// [isNamed]: suelta entre las demás, dice qué es.
Widget _reviewRow(
  BuildContext context,
  AgentTodayController controller,
  QuickReviewTask task,
  DateTime now,
  bool touch, {
  bool isNamed = false,
}) {
  final id = task.jobBikeId;
  final missing = task.missing;
  final progress =
      '${missing == 1 ? 'Falta' : 'Faltan'} $missing de ${task.total}';
  final since = switch (quickReviewDays(task.arrivedAt, now)) {
    0 => 'Llegó hoy',
    1 => 'Llegó ayer',
    final days => 'Hace $days días',
  };
  return agentTodayRow(
    context,
    icon: Icons.assignment_outlined,
    title: task.bikeName,
    touch: touch,
    facts: [
      if (isNamed) const AgentTodayFact('diagnóstico rápido', step: true),
      AgentTodayFact(isNamed ? _lowered(progress) : progress, urgent: true),
      AgentTodayFact(isNamed ? _lowered(since) : since),
    ],
    button: AIRowButton(
      key: ValueKey('agent-today-review-$id'),
      label: 'Revisar',
      busy: controller.isBusy(id),
      touch: touch,
      width: agentTodayButtonWidth(touch: touch),
      semanticLabel: 'Revisar · ${task.bikeName}',
      onPressed: () => controller.openReview(
        id,
        () => openQuickReview(context, id),
      ),
    ),
  );
}

String _lowered(String text) => text[0].toLowerCase() + text.substring(1);
