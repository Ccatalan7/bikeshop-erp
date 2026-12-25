import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../services/business_hours_service.dart';
import 'business_hours_week_card.dart' show BusinessHoursCard;

/// Lo que se puede hacer con un lugar.
enum BusinessHoursPlaceAction {
  connect('Conectar'),
  useErp('Volver al del ERP'),
  usePlace('Usar este en todos'),
  openPages('Abrir páginas'),
  copyText('Copiar texto'),
  confirm('Confirmar');

  const BusinessHoursPlaceAction(this.label);

  final String label;
}

/// «Dónde se muestra»: cada lugar que dice el horario, si dice el del ERP y,
/// cuando no, cómo se arregla. La página web lee el del ERP; sólo un texto
/// escrito a mano puede decir otro.
class BusinessHoursPlacesCard extends StatelessWidget {
  const BusinessHoursPlacesCard({
    super.key,
    required this.board,
    required this.busy,
    required this.onAction,
    required this.onCheck,
    this.now,
  });

  final BusinessHoursBoard board;

  /// Un comando va en camino: nada se manda dos veces.
  final bool busy;
  final void Function(BusinessHoursPlace place, BusinessHoursPlaceAction action)
      onAction;
  final VoidCallback onCheck;
  final DateTime? now;

  List<BusinessHoursPlaceAction> _actionsOf(BusinessHoursPlace place) {
    if (!board.canEdit) return const [];
    final different = place.state == BusinessHoursPlaceState.different;
    return switch (place.kind) {
      BusinessHoursPlaceKind.website => [
          if (different) BusinessHoursPlaceAction.openPages,
        ],
      BusinessHoursPlaceKind.google => [
          if (different && place.wholeWeek) BusinessHoursPlaceAction.usePlace,
          if (!board.googleConnected || place.needsReconnect)
            BusinessHoursPlaceAction.connect
          else if (different)
            BusinessHoursPlaceAction.useErp,
        ],
      BusinessHoursPlaceKind.facebook => [
          if (different && place.wholeWeek) BusinessHoursPlaceAction.usePlace,
          if (different) BusinessHoursPlaceAction.useErp,
        ],
      BusinessHoursPlaceKind.whatsapp => [
          if (different) BusinessHoursPlaceAction.useErp,
        ],
      BusinessHoursPlaceKind.instagram => [
          if (different && place.suggestedText != null)
            BusinessHoursPlaceAction.copyText,
        ],
      BusinessHoursPlaceKind.whatsappShop => [
          if (place.state == BusinessHoursPlaceState.toConfirm)
            BusinessHoursPlaceAction.confirm,
        ],
    };
  }

  /// Cómo llega el horario a ese lugar.
  String _wayOf(BusinessHoursPlace place) => switch (place.kind) {
        BusinessHoursPlaceKind.google =>
          board.googleConnected && !place.needsReconnect
              ? 'Automático'
              : 'Sólo lectura',
        BusinessHoursPlaceKind.website ||
        BusinessHoursPlaceKind.facebook ||
        BusinessHoursPlaceKind.whatsapp =>
          'Automático',
        BusinessHoursPlaceKind.instagram ||
        BusinessHoursPlaceKind.whatsappShop =>
          'A mano',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final read = [
      for (final place in board.places)
        if (place.kind != BusinessHoursPlaceKind.whatsappShop &&
            place.checkedAt != null)
          place.checkedAt!,
    ]..sort();
    final canCheck = board.canEdit && !busy && !board.working;
    final places = [
      if (!board.places
          .any((place) => place.kind == BusinessHoursPlaceKind.website))
        const BusinessHoursPlace(
          kind: BusinessHoursPlaceKind.website,
          state: BusinessHoursPlaceState.same,
        ),
      ...board.places,
    ];

    return BusinessHoursCard(
      title: 'Dónde se muestra',
      trailing: board.working
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text('Actualizando', style: theme.textTheme.bodySmall),
            ])
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (read.isNotEmpty)
                Text(
                  _ago((now ?? DateTime.now()).difference(read.first)),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              if (board.canEdit)
                VbButton(
                  label: 'Leer ahora',
                  variant: VbButtonVariant.text,
                  onPressed: canCheck ? onCheck : null,
                ),
            ]),
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 460;
        return Column(
          children: [
            for (final (index, place) in places.indexed)
              _PlaceRow(
                first: index == 0,
                icon: _iconOf(place.kind),
                name: businessHoursPlaceName(place.kind),
                detail: place.state == BusinessHoursPlaceState.different
                    ? (place.kind == BusinessHoursPlaceKind.website
                            ? place.text
                            : place.shown) ??
                        _wayOf(place)
                    : _wayOf(place),
                differs: place.state == BusinessHoursPlaceState.different,
                badge: _badgeOf(place),
                wide: wide,
                busy: busy || board.working,
                actions: _actionsOf(place),
                onAction: (action) => onAction(place, action),
              ),
          ],
        );
      }),
    );
  }

  static String _ago(Duration elapsed) {
    if (elapsed.inMinutes < 1) return 'Leído recién';
    if (elapsed.inHours < 1) return 'Leído hace ${elapsed.inMinutes} min';
    if (elapsed.inHours < 24) return 'Leído hace ${elapsed.inHours} h';
    final days = elapsed.inDays;
    return 'Leído hace $days ${days == 1 ? 'día' : 'días'}';
  }

  static IconData _iconOf(BusinessHoursPlaceKind kind) => switch (kind) {
        BusinessHoursPlaceKind.website => Icons.language,
        BusinessHoursPlaceKind.google => Icons.place_outlined,
        BusinessHoursPlaceKind.facebook => Icons.facebook,
        BusinessHoursPlaceKind.instagram => Icons.camera_alt_outlined,
        BusinessHoursPlaceKind.whatsapp => Icons.chat_bubble_outline,
        BusinessHoursPlaceKind.whatsappShop => Icons.smartphone,
      };

  static VbStatusBadge _badgeOf(BusinessHoursPlace place) =>
      switch (place.state) {
        BusinessHoursPlaceState.same =>
          const VbStatusBadge(label: 'Igual', tone: VbStatusTone.success),
        BusinessHoursPlaceState.different =>
          const VbStatusBadge(label: 'Distinto', tone: VbStatusTone.warning),
        BusinessHoursPlaceState.toConfirm => const VbStatusBadge(
            label: 'Por confirmar', tone: VbStatusTone.warning),
        BusinessHoursPlaceState.silent =>
          const VbStatusBadge(label: 'Sin horario'),
        BusinessHoursPlaceState.unconnected =>
          const VbStatusBadge(label: 'Sin conexión'),
        BusinessHoursPlaceState.failed => const VbStatusBadge(
            label: 'Sin respuesta', tone: VbStatusTone.danger),
        BusinessHoursPlaceState.unread =>
          const VbStatusBadge(label: 'Sin leer'),
      };
}

String businessHoursPlaceName(BusinessHoursPlaceKind kind) => switch (kind) {
      BusinessHoursPlaceKind.website => 'Página web',
      BusinessHoursPlaceKind.google => 'Google Maps',
      BusinessHoursPlaceKind.facebook => 'Facebook',
      BusinessHoursPlaceKind.instagram => 'Instagram',
      BusinessHoursPlaceKind.whatsapp => 'WhatsApp (avisos)',
      BusinessHoursPlaceKind.whatsappShop => 'WhatsApp (local)',
    };

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.icon,
    required this.name,
    required this.detail,
    required this.badge,
    required this.wide,
    this.first = false,
    this.differs = false,
    this.busy = false,
    this.actions = const [],
    this.onAction,
  });

  final IconData icon;
  final String name;
  final String detail;
  final VbStatusBadge badge;
  final bool wide;
  final bool first;
  final bool differs;
  final bool busy;
  final List<BusinessHoursPlaceAction> actions;
  final ValueChanged<BusinessHoursPlaceAction>? onAction;

  /// Todos los botones de la lista, del mismo ancho y en la misma línea.
  static const double actionWidth = 148;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final buttons = [
      for (final action in actions)
        VbButton(
          label: action.label,
          semanticLabel: '${action.label}: $name',
          variant: action == BusinessHoursPlaceAction.useErp
              ? VbButtonVariant.primary
              : VbButtonVariant.secondary,
          expand: true,
          onPressed: busy ? null : () => onAction?.call(action),
        ),
    ];
    // Dos botones no caben al lado del estado: bajan juntos.
    final beside = wide && buttons.length < 2;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: scheme.onSurface),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: differs
                            ? roles.warning.onContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              badge,
              if (wide) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: actionWidth,
                  child: beside ? buttons.firstOrNull : null,
                ),
              ],
            ],
          ),
          if (!beside && buttons.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (var index = 0; index < buttons.length; index++) ...[
                  if (index > 0) const SizedBox(width: 10),
                  if (wide)
                    SizedBox(width: actionWidth, child: buttons[index])
                  else
                    Expanded(child: buttons[index]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
