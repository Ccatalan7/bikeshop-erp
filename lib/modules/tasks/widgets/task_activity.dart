import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/services/change_history_service.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../models/smart_task_event.dart';
import '../models/task_model.dart';
import '../services/task_service.dart';

/// «Actividad» de una tarea: qué pasó, cuándo y quién, lo último primero.
///
/// Los eventos son los de `smart_task_events`; quién lo hizo sale de la misma
/// lectura que en el resto del ERP ([ChangeHistoryService]), que distingue a
/// Claude de una persona. Si ésa no llega, queda el nombre de la cuenta.
class TaskActivity extends StatefulWidget {
  const TaskActivity({
    super.key,
    required this.task,
    required this.service,
    required this.nameOf,
    this.history,
  });

  final TaskModel task;
  final TaskService service;
  final String? Function(String? userId) nameOf;
  final ChangeHistoryService? history;

  @override
  State<TaskActivity> createState() => _TaskActivityState();
}

class _TaskActivityState extends State<TaskActivity> {
  late Future<List<SmartTaskEvent>> _events;
  Map<String, RecordChange> _signed = const {};
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(TaskActivity old) {
    super.didUpdateWidget(old);
    if (old.task.id != widget.task.id ||
        old.task.version != widget.task.version) {
      _read();
    }
  }

  void _read() {
    _events = widget.service.fetchEvents(widget.task.id!);
    unawaited(_readSigns());
  }

  Future<void> _readSigns() async {
    final ask = ++_ask;
    try {
      final read = await (widget.history ?? ChangeHistoryService.shared)
          .history(ChangeKind.task, widget.task.id!);
      if (!mounted || ask != _ask) return;
      setState(() => _signed = {
            for (final change in read.changes)
              if (change.actor != null) change.id.split(':').last: change,
          });
    } catch (error) {
      // Quién fue es un dato al lado: la actividad se lee igual sin él.
      debugPrint('change_history_v1: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.labelSmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return FutureBuilder<List<SmartTaskEvent>>(
      future: _events,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final events = snapshot.data!;
        if (events.isEmpty) {
          return Text(
            'Sin actividad registrada',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          );
        }
        return ChangeMarkReach(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final event in events.take(12))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: _row(event, quiet),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(SmartTaskEvent event, TextStyle? style) {
    final change = _signed[event.id];
    final label = taskEventLabel(event);
    final who = change == null
        ? widget.nameOf(event.actorUserId)
        : changeActorName(change.actor);
    final time = DateFormat('dd/MM HH:mm').format(shopTime(event.createdAt));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // El margen es para todas, lleven signo o no: las horas quedan en línea.
        if (_signed.values.any((change) => change.byAnother))
          SizedBox(
            width: 24,
            child: change == null || !change.byAnother
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: ChangeMarkButton(
                      change: change,
                      kind: ChangeKind.task,
                      showTime: false,
                      size: 13,
                      fieldLabel: label,
                    ),
                  ),
          ),
        Expanded(
          child: Text(
            [
              '$time · $label',
              if (who != null && who.isNotEmpty) who,
            ].join(' — '),
            style: style,
          ),
        ),
      ],
    );
  }
}

/// Qué pasó con la tarea, y el motivo o el nombre si los trae.
String taskEventLabel(SmartTaskEvent event) {
  final base = switch (event.eventType) {
    'created' => 'Creada',
    'assigned' => 'Asignada',
    'unassigned' => 'Sin responsable',
    'acknowledged' => 'Aceptada',
    'returned' => 'Devuelta',
    'started' => 'Iniciada',
    'blocked' => 'Bloqueada',
    'unblocked' => 'Desbloqueada',
    'completed' => 'Completada',
    'reopened' => 'Reabierta',
    'cancelled' => 'Cancelada',
    'details_updated' => 'Editada',
    'visibility_changed' => 'Visibilidad cambiada',
    'job_items_linked' => 'Servicios vinculados',
    'job_items_unlinked' => 'Servicios desvinculados',
    'conversation_linked' => 'Hilo abierto',
    'job_item_done' => 'Servicio hecho',
    'job_item_reopened' => 'Servicio pendiente otra vez',
    'handoff_note_set' => 'Nota para el siguiente turno',
    'handoff_note_cleared' => 'Nota del turno borrada',
    'job_item_note_added' => 'Nota en un servicio',
    'job_item_note_edited' => 'Nota de servicio corregida',
    'job_item_note_withdrawn' => 'Nota de servicio retirada',
    'job_item_context_changed' => 'El taller había cambiado un servicio',
    'job_item_invalidated' => 'El taller había sacado un servicio',
    _ => event.eventType,
  };
  final detail = event.payload['reason']?.toString() ??
      event.payload['item_name']?.toString() ??
      event.payload['note']?.toString();
  return detail == null ? base : '$base · $detail';
}
