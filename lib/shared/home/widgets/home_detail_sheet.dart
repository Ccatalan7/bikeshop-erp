import 'package:flutter/material.dart';

import '../../../modules/accounting/widgets/period_detail_panel.dart';
import '../../themes/vinabike_theme_roles.dart';

/// Abre el detalle de una barra, una cifra o una categoría: el mismo detalle
/// del Inicio de antes (movimientos por día, el desglose que filtra y la
/// factura en línea), en una hoja al costado en escritorio y a pantalla
/// completa en el teléfono. Cerrarla vuelve al gráfico como estaba.
Future<void> showHomePeriodDetail(
  BuildContext context, {
  required bool phone,
  required DateTimeRange range,
  required bool income,
  required bool cash,
  String? bucketKey,
  int maxBuckets = 5,
}) {
  Widget panel(BuildContext sheetContext) => PeriodDetailPanel(
        range: range,
        income: income,
        isCashFlow: cash,
        bucketKey: bucketKey,
        maxBuckets: maxBuckets,
        onClose: () => Navigator.of(sheetContext).maybePop(),
      );

  if (phone) {
    final scheme = Theme.of(context).colorScheme;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: scheme.surface,
      barrierColor: scheme.scrim.withValues(alpha: 0.28),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: panel(sheetContext),
        ),
      ),
    );
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar detalle',
    barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.16),
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (sheetContext, _, __) {
      final theme = Theme.of(sheetContext);
      final roles = VinabikeThemeRoles.of(sheetContext);
      final width = MediaQuery.sizeOf(sheetContext).width;
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: theme.colorScheme.surface,
          elevation: 0,
          child: Container(
            width: width < 760 ? width : 720,
            height: double.infinity,
            // Con fondo propio: sin él, la sombra se ve por dentro y tiñe
            // el detalle entero de gris (2026-12-18).
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(
                left: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              boxShadow: [
                BoxShadow(
                  color: roles.shadow.withValues(alpha: 0.2),
                  blurRadius: 60,
                  offset: const Offset(-12, 0),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
            child: SafeArea(child: panel(sheetContext)),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.22, 0.7, 0.25, 1),
      );
      return FadeTransition(
        opacity: Tween<double>(begin: 0.4, end: 1).animate(curved),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
