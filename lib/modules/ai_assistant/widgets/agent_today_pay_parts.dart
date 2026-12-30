import 'dart:async';

import 'package:flutter/material.dart';

import '../../accounting/models/cash_ahead_copy.dart' show aheadDay;
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../models/agent_today_pay_copy.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_transfer_parts.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart' show AILink;

// Lo que comparten las fichas de pago de «Hoy»: una cuenta y los sueldos de la
// semana.

/// Cuánto es, en grande, con qué decir encima y «Copiar» al lado si es lo que se
/// lleva al banco.
class PayHero extends StatelessWidget {
  const PayHero({
    super.key,
    required this.caption,
    required this.amount,
    this.note,
    this.onCopy,
    this.isCopied = false,
  });

  final String caption;
  final int amount;

  /// Lo que acompaña a la cifra: «estimado».
  final String? note;
  final VoidCallback? onCopy;
  final bool isCopied;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(AISurface.inset, 14,
          AISurface.inset - (onCopy == null ? 0 : AILink.padding), 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(caption, style: muted),
          Row(children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: cashMoney(amount),
                    style: TextStyle(
                      fontSize: 33,
                      height: 1.25,
                      letterSpacing: -0.9,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (note case final note?)
                    TextSpan(text: '  $note', style: muted),
                ]),
                key: const ValueKey('agent-today-pay-amount'),
              ),
            ),
            if (onCopy case final onCopy?) ...[
              const SizedBox(width: 8),
              TransferCopyLink(
                key: const ValueKey('agent-today-pay-copy'),
                what: 'el monto',
                isDone: isCopied,
                onPressed: onCopy,
              ),
            ],
          ]),
        ],
      ),
    );
  }
}

/// Un día ya puesto en lo de siempre: se toca y se elige entre pocos. Los días
/// van sin hora y en UTC, como los de una cuenta.
class PayDayFold extends StatelessWidget {
  const PayDayFold({
    super.key,
    required this.day,
    required this.today,
    required this.isOpen,
    required this.onToggle,
    required this.onPicked,
    this.title = 'Fecha',
    this.usual,
    this.first,
  });

  final String title;
  final DateTime day;
  final DateTime today;

  /// El que se propone, si no es hoy ni ayer: el día que vencía, o el último de
  /// la semana.
  final DateTime? usual;

  /// Desde cuándo se puede elegir. Nulo: medio año.
  final DateTime? first;
  final bool isOpen;
  final VoidCallback onToggle;
  final ValueChanged<DateTime> onPicked;

  Future<void> _pickOther(BuildContext context) async {
    final from = first ?? today.subtract(const Duration(days: 180));
    final picked = await showDatePicker(
      context: context,
      initialDate: day.isBefore(from) ? from : day,
      firstDate: from,
      lastDate: today,
      currentDate: today,
    );
    if (picked != null && context.mounted) {
      onPicked(DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final yesterday = today.subtract(const Duration(days: 1));
    final from = first;
    final near = [
      if (usual case final usual? when usual.isBefore(yesterday)) usual,
      today,
      if (from == null || !yesterday.isBefore(from)) yesterday,
    ];
    final isOther = !near.contains(day);
    return AgentTodaySheetFold(
      title: title,
      value: agentTodayPaidDay(day, today: today),
      isOpen: isOpen,
      onTap: onToggle,
      child: TransferChoices(children: [
        for (final option in near)
          AgentTodaySheetChip(
            label: agentTodayPaidDay(option, today: today),
            selected: option == day,
            onTap: () => onPicked(option),
          ),
        AgentTodaySheetChip(
          label: isOther ? aheadDay(day, today: today) : 'Otro día',
          selected: isOther,
          onTap: () => unawaited(_pickOther(context)),
        ),
      ]),
    );
  }
}
