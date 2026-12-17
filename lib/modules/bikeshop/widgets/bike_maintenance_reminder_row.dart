import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/bike_maintenance_reminder.dart';
import '../services/bike_pending_work.dart' show bikePendingDay;

/// En la ficha de la bicicleta: si se le avisa al cliente cuando le toque la
/// próxima mantención. Apagado, o sin nada que ofrecer, no ocupa lugar.
class BikeMaintenanceReminderRow extends StatefulWidget {
  const BikeMaintenanceReminderRow({
    super.key,
    required this.bikeId,
    required this.compact,
    this.service,
    this.now,
  });

  final String bikeId;

  /// Teléfono: objetivos de 48.
  final bool compact;
  final BikeMaintenanceReminderService? service;
  final DateTime? now;

  @override
  State<BikeMaintenanceReminderRow> createState() =>
      _BikeMaintenanceReminderRowState();
}

class _BikeMaintenanceReminderRowState
    extends State<BikeMaintenanceReminderRow> {
  BikeMaintenanceReminder? _reminder;
  bool _busy = false;

  BikeMaintenanceReminderService get _service =>
      widget.service ?? BikeMaintenanceReminderService.shared;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(BikeMaintenanceReminderRow old) {
    super.didUpdateWidget(old);
    if (old.bikeId == widget.bikeId) return;
    _reminder = null;
    unawaited(_load());
  }

  Future<void> _load() async {
    final bikeId = widget.bikeId;
    try {
      final reminder = await _service.load(bikeId);
      if (!mounted || widget.bikeId != bikeId) return;
      setState(() => _reminder = reminder);
    } catch (error) {
      // Es un dato de más en la ficha: si no llega, no estorba.
      debugPrint('[Maintenance] load failed: $error');
    }
  }

  Future<void> _set(bool on, {bool undoing = false}) async {
    if (_busy) return;
    final bikeId = widget.bikeId;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final reminder = await _service.set(bikeId, on: on);
      if (!mounted || widget.bikeId != bikeId) return;
      setState(() => _reminder = reminder);
      if (on || undoing) return;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          persist: false,
          content: const Text('No se le avisa'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () {
              if (mounted) unawaited(_set(true, undoing: true));
            },
          ),
        ));
    } catch (error) {
      debugPrint('[Maintenance] set failed: $error');
      if (mounted) showSaveFailure(context, error, failed: 'No se guardó');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reminder = _reminder;
    final text =
        reminder == null ? null : maintenanceText(reminder, now: widget.now);
    if (reminder == null || text == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final action = text.action;
    return Container(
      key: const ValueKey('bike-maintenance-reminder'),
      margin: const EdgeInsets.only(bottom: 18),
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(14, 8, 8, 8)
          : const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            reminder.waiting
                ? Icons.notifications_active_outlined
                : Icons.notifications_none_outlined,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (text.facts.isNotEmpty)
                    Text(
                      text.facts,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 10),
            VbButton(
              key: const ValueKey('bike-maintenance-action'),
              label: action,
              semanticLabel: reminder.waiting
                  ? 'Quitar el aviso de mantención'
                  : 'Avisarle de la próxima mantención',
              variant: VbButtonVariant.secondary,
              density: widget.compact ? VbDensity.touch : VbDensity.compact,
              busy: _busy,
              onPressed: () => unawaited(_set(!reminder.waiting)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que dice la fila. Nulo: no hay nada que mostrar.
({String title, String facts, String? action})? maintenanceText(
  BikeMaintenanceReminder reminder, {
  DateTime? now,
}) {
  final due = reminder.dueOn;
  final asked = reminder.askedAt;
  final sent = reminder.sentAt;
  if (reminder.waiting && due != null) {
    return (
      title: 'Se le avisa en ${_months[due.month - 1]}',
      facts: [
        reminder.askedAtShop
            ? 'Lo pidió en el taller'
            : 'Lo pidió por WhatsApp',
        if (asked != null) bikePendingDay(asked, now: now),
      ].join(' · '),
      action: 'Quitar',
    );
  }
  final on = reminder.suggestedOn;
  if (reminder.state == MaintenanceReminderState.sent && sent != null) {
    return (
      title: 'Se le avisó el ${bikePendingDay(sent, now: now)}',
      facts: 'Próxima mantención',
      action: null,
    );
  }
  if (!reminder.canAsk || on == null) return null;
  final month = _months[on.month - 1];
  final today = shopTime(now ?? DateTime.now());
  return (
    title: 'Próxima mantención',
    facts: [
      '${month[0].toUpperCase()}${month.substring(1)}'
          '${on.year == today.year ? '' : ' de ${on.year}'}',
      if (reminder.stoppedByCustomer) 'pidió que no le avisen',
    ].join(' · '),
    action: 'Avisarle',
  );
}

const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', //
  'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];
