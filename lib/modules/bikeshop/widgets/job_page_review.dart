import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/quick_review_controller.dart';
import 'job_page_text.dart';
import 'quick_review_parts.dart';
import 'quick_review_retry.dart';

/// El diagnóstico de una bici, por partes, en la página de su trabajo: las mismas
/// preguntas de «Diagnóstico rápido» ([QuickReviewParts]). Cada respuesta se
/// guarda sola.
class JobPageReview extends StatefulWidget {
  const JobPageReview({
    super.key,
    required this.read,
    required this.inset,
    required this.desktop,
    this.onSheet,
  });

  /// Lo lee la primera vez que se abre. Nulo si aquí no se contesta.
  final QuickReviewController? Function() read;
  final double inset;

  /// Con las partes al lado de sus respuestas, si hay ancho.
  final bool desktop;

  /// La hoja completa: es lo que hay cuando no se contesta por partes.
  final VoidCallback? onSheet;

  @override
  State<JobPageReview> createState() => _JobPageReviewState();
}

class _JobPageReviewState extends State<JobPageReview> {
  late final QuickReviewController? _review = widget.read();

  @override
  Widget build(BuildContext context) {
    final review = _review;
    return review == null
        ? _sheet(context)
        : ListenableBuilder(
            listenable: review,
            builder: (context, _) => _parts(context, review),
          );
  }

  Widget _parts(BuildContext context, QuickReviewController review) {
    final data = review.data;
    if (data == null) {
      return review.error == null
          ? const SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(minHeight: 2),
              ),
            )
          : _pad(Row(children: [
              Expanded(
                  child: Text('No cargó el diagnóstico',
                      style: jobPageQuiet(context))),
              VbButton(
                label: 'Reintentar',
                variant: VbButtonVariant.secondary,
                density: VbDensity.touch,
                onPressed: review.load,
              ),
            ]));
    }
    if (!data.available) return _sheet(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (review.error != null) QuickReviewRetry(review: review),
        // Una línea fija: guardar no mueve nada de su lugar.
        SizedBox(
          height: 2,
          child: review.saving && review.error == null
              ? const LinearProgressIndicator(
                  minHeight: 2, semanticsLabel: 'Guardando el diagnóstico')
              : null,
        ),
        QuickReviewParts(review: review, desktop: widget.desktop),
        if (review.canUndo)
          _pad(JobPageAct(
            'Deshacer',
            key: const ValueKey('job-page-review-undo'),
            color: Theme.of(context).colorScheme.primary,
            onPressed: review.undo,
            isLast: true,
          )),
      ],
    );
  }

  Widget _sheet(BuildContext context) => widget.onSheet == null
      ? const SizedBox.shrink()
      : _pad(JobPageAct(
          'Diagnóstico completo ›',
          key: const ValueKey('job-page-review-sheet'),
          color: Theme.of(context).colorScheme.primary,
          onPressed: widget.onSheet,
          isLast: true,
        ));

  Widget _pad(Widget child) => Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.inset),
        child: Align(
          alignment: child is Row ? Alignment.center : Alignment.centerLeft,
          child: child,
        ),
      );
}
