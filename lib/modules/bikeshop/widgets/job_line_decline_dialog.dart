import 'package:flutter/material.dart';

import '../services/chat_review_service.dart' show chatReviewMoney;
import 'job_approval_block.dart' show showJobReasonDialog;

/// «No aceptó» de una línea: el motivo es opcional. Devuelve nulo si se
/// canceló y el texto (quizás vacío) si se confirmó.
Future<String?> showJobLineDeclineDialog(
  BuildContext context, {
  required String lineName,
  required double quantity,
  required double unitPrice,
}) {
  final quantityText = quantity == quantity.roundToDouble()
      ? quantity.toInt().toString()
      : quantity.toString().replaceAll('.', ',');
  return showJobReasonDialog(
    context,
    title: 'No aceptó · $lineName',
    detail: '$quantityText × ${chatReviewMoney(unitPrice)} · '
        '${chatReviewMoney(quantity * unitPrice)}',
    confirmLabel: 'No aceptó',
    fieldKey: const ValueKey('job-line-decline-note'),
    confirmKey: const ValueKey('job-line-decline-confirm'),
  );
}
