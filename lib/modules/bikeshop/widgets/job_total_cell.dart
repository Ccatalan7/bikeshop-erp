import 'package:flutter/material.dart';

import '../models/job_total_summary.dart';

/// El monto de un trabajo y qué es en la fase en que va: «$47.000 ·
/// Aprobado». Sin monto, la celda queda vacía.
class JobTotalCell extends StatelessWidget {
  const JobTotalCell({super.key, required this.summary});

  final JobTotalSummary? summary;

  @override
  Widget build(BuildContext context) {
    final shown = summary;
    if (shown == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final caption = shown.caption;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          shown.amountLabel,
          maxLines: 1,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (caption != null)
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
    final detail = shown.detail;
    if (detail == null) return content;
    return Tooltip(
      message: detail,
      waitDuration: const Duration(milliseconds: 350),
      child: content,
    );
  }
}
