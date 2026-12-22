import 'package:flutter/material.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/phone_handoff.dart';
import '../services/quick_review_service.dart';

/// Paso posterior al recibo de un alta. La tarea ya existe en Hoy, aunque
/// se cierre el aviso, falle la consulta o sólo se revise una de las bicis.
///
/// En el computador, [phone] agrega «En el celular»: la revisión se abre en el
/// teléfono, que es el que llega hasta la bici.
Future<void> offerIntakeQuickReview(
  BuildContext context, {
  required String jobId,
  required Future<List<QuickReviewTask>> Function(String) pendingForJob,
  required Future<void> Function(BuildContext, String) open,
  PhoneHandoffSession? phone,
}) async {
  try {
    final phones = phone?.loadTargets();
    final tasks = await pendingForJob(jobId);
    await phones;
    final pending = <QuickReviewTask>[
      for (final task in tasks)
        if (task.jobId == jobId && task.missing > 0) task,
    ];
    while (pending.isNotEmpty) {
      if (!context.mounted) return;
      final choice = await _ask(context, pending, phone);
      if (!context.mounted || choice == null) return;
      if (choice.sentTo case final sentTo?) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Enviado · $sentTo')));
      } else {
        await open(context, choice.id);
      }
      pending.removeWhere((task) => task.jobBikeId == choice.id);
    }
  } on AuthorityScopeChangedException {
    return;
  } catch (error) {
    // Esta lectura nunca debe llevar al reintento de la creación.
    debugPrint('Diagnóstico rápido al recibir: $error');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Trabajo recibido · Revisión no disponible')),
      );
    }
  }
}

/// La bici elegida, y a qué celular se fue si no se revisa aquí.
typedef _Choice = ({String id, String? sentTo});

/// En el teléfono sube desde abajo, al alcance del dedo. En el mesón es un
/// cuadro: una franja de toda la ventana dejaba la bici en una punta y su
/// botón en la otra.
Future<_Choice?> _ask(BuildContext context, List<QuickReviewTask> pending,
    PhoneHandoffSession? phone) {
  final surface = Theme.of(context).colorScheme.surface;
  final withPhones = phone != null && phone.targets.isNotEmpty;
  Widget offer(BuildContext host) => _QuickReviewOffer(
        tasks: pending,
        phone: withPhones ? phone : null,
        choose: (choice) {
          // La animación de cierre todavía puede recibir otro toque.
          if (ModalRoute.isCurrentOf(host) == true) {
            Navigator.of(host).pop(choice);
          }
        },
      );
  if (MediaQuery.sizeOf(context).width < 690) {
    return showModalBottomSheet<_Choice>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(minWidth: double.infinity),
      backgroundColor: surface,
      builder: offer,
    );
  }
  return showDialog<_Choice>(
    context: context,
    builder: (host) => Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: withPhones ? 600 : 480),
        child: Padding(padding: const EdgeInsets.all(8), child: offer(host)),
      ),
    ),
  );
}

class _QuickReviewOffer extends StatefulWidget {
  const _QuickReviewOffer(
      {required this.tasks, required this.choose, required this.phone});

  final List<QuickReviewTask> tasks;
  final ValueChanged<_Choice?> choose;
  final PhoneHandoffSession? phone;

  @override
  State<_QuickReviewOffer> createState() => _QuickReviewOfferState();
}

class _QuickReviewOfferState extends State<_QuickReviewOffer> {
  /// La bici que va saliendo hacia el celular.
  String? _sending;
  String? _problem;

  Future<void> _send(String id, PhoneTarget to) async {
    setState(() {
      _sending = id;
      _problem = null;
    });
    await widget.phone!.send(to, jobBikeId: id);
    if (!mounted) return;
    setState(() {
      _sending = null;
      _problem = widget.phone!.problem;
    });
    if (_problem == null) widget.choose((id: id, sentTo: to.label));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final large = MediaQuery.textScalerOf(context).scale(12) > 15;
    final phone = widget.phone;
    final width = large
        ? 142.0
        : phone == null
            ? 116.0
            : 136.0;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // El alta ya tiene su recibo: lo que sigue es opcional.
            Row(children: [
              Icon(Icons.check_circle_outline,
                  size: 16, color: roles.success.accent),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Trabajo recibido',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    )),
              ),
            ]),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Diagnóstico rápido',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        )),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: VbButton(
                    label: 'Saltar',
                    density: VbDensity.touch,
                    variant: VbButtonVariant.text,
                    onPressed: () => widget.choose(null),
                  ),
                ),
              ],
            ),
            for (final task in widget.tasks) ...[
              Divider(height: 24, color: roles.hairline),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(task.bikeName,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                          '${task.missing == 1 ? 'Falta' : 'Faltan'} '
                          '${task.missing} de ${task.total}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (phone != null) ...[
                    SizedBox(width: width, child: _onPhone(task, phone)),
                    const SizedBox(width: 8),
                  ],
                  SizedBox(
                    width: width,
                    child: VbButton(
                      key: ValueKey('intake-review-${task.jobBikeId}'),
                      label: 'Hacer ahora',
                      semanticLabel: 'Hacer ahora · ${task.bikeName}',
                      density: VbDensity.touch,
                      onPressed: _sending != null
                          ? null
                          : () =>
                              widget.choose((id: task.jobBikeId, sentTo: null)),
                    ),
                  ),
                ],
              ),
            ],
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(problem,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w600)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Con un solo celular no hay nada que elegir, salvo que sea el de quien vive
  /// afuera.
  Widget _onPhone(QuickReviewTask task, PhoneHandoffSession phone) {
    final id = task.jobBikeId;
    final several = phone.targets.length > 1 || phone.target == null;
    Widget button(VoidCallback? onPressed) => VbButton(
          key: ValueKey('intake-review-phone-$id'),
          label: 'En el celular',
          semanticLabel: 'En el celular · ${task.bikeName}',
          icon: several ? null : Icons.smartphone_rounded,
          trailingIcon: several ? Icons.expand_more_rounded : null,
          density: VbDensity.touch,
          variant: VbButtonVariant.secondary,
          expand: true,
          busy: _sending == id,
          onPressed: _sending != null ? null : onPressed,
        );
    if (!several) return button(() => _send(id, phone.targets.single));
    return MenuAnchor(
      menuChildren: [
        for (final to in phone.targets)
          MenuItemButton(
            leadingIcon: Icon(to.userId == phone.target?.userId
                ? Icons.check_rounded
                : Icons.smartphone_rounded),
            onPressed: () => _send(id, to),
            child: Text(to.label),
          ),
      ],
      builder: (context, menu, _) =>
          button(() => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}
