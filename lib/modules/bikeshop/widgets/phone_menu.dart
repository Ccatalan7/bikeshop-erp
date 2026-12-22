import 'package:flutter/material.dart';

import '../../../shared/widgets/phone_link_dialog.dart';
import '../services/phone_handoff.dart';

/// A qué celular va: los que se pueden usar, y vincular otro.
List<Widget> phoneMenu(BuildContext context, PhoneHandoffSession phone,
        ValueChanged<PhoneTarget> send) =>
    [
      for (final to in phone.targets)
        MenuItemButton(
          leadingIcon: Icon(to.id == phone.target?.id
              ? Icons.check_rounded
              : Icons.smartphone_rounded),
          onPressed: () => send(to),
          child: Text(to.label),
        ),
      if (phone.targets.isNotEmpty) const Divider(height: 9),
      MenuItemButton(
        key: const ValueKey('phone-menu-link'),
        leadingIcon: const Icon(Icons.add_link_rounded),
        onPressed: () => linkPhone(context, phone, send),
        child: const Text('Vincular celular'),
      ),
    ];

/// Vincula un celular con este computador y sigue en él: es lo que se iba a hacer.
Future<void> linkPhone(BuildContext context, PhoneHandoffSession phone,
    ValueChanged<PhoneTarget> send) async {
  final link = await showPhoneLinkCode(context);
  if (link == null) return;
  await phone.loadTargets(link: link);
  if (phone.target case final to? when to.linkId == link.id) send(to);
}
