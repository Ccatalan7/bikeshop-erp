import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/quick_review_controller.dart';

/// Por qué no se guardó lo que se contestó de un diagnóstico, y qué se puede
/// hacer. Va donde se contesta: la pantalla rápida y la página del trabajo.
class QuickReviewRetry extends StatelessWidget {
  const QuickReviewRetry({super.key, required this.review});

  /// Con su `error` puesto.
  final QuickReviewController review;

  @override
  Widget build(BuildContext context) {
    final warning = VinabikeThemeRoles.of(context).warning;
    return Material(
        color: warning.container,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(review.error!,
                    style: TextStyle(
                        color: warning.onContainer,
                        fontWeight: FontWeight.w700)),
                if (review.conflict)
                  VbButton(
                      label: 'Conservar mis marcas',
                      onPressed: review.keepLocalAnswers,
                      density: VbDensity.touch)
                else
                  VbButton(
                      label: 'Reintentar',
                      onPressed: review.flush,
                      density: VbDensity.touch),
                if (review.unconfirmed)
                  VbButton(
                      label: 'Usar hoja del taller',
                      onPressed: review.load,
                      density: VbDensity.touch,
                      variant: VbButtonVariant.secondary),
              ]),
        ));
  }
}

/// Se pregunta sólo si irse pierde una marca. Verdadero si se va igual.
Future<bool> askToLeaveQuickReview(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hay marcas sin guardar'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Seguir revisando')),
          TextButton(
              key: const ValueKey('quick-leave'),
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error),
              child: const Text('Salir sin guardar')),
        ],
      ),
    ) ==
    true;
