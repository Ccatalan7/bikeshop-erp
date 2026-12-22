import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/models/bike_catalog_models.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../services/bike_model_link.dart';

/// Cómo salió de fábrica un modelo, con el enlace a la página de donde se leyó.
/// Diálogo en el computador, hoja en el teléfono.
Future<void> showBikeFactorySheet(
    BuildContext context, BikeCatalogEntry model) async {
  if (MediaQuery.sizeOf(context).width >= 700) {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: _FactorySheet(model)),
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _FactorySheet(model),
  );
}

class _FactorySheet extends StatelessWidget {
  const _FactorySheet(this.model);
  final BikeCatalogEntry model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hairline = VinabikeThemeRoles.of(context).hairline;
    final page = Uri.tryParse(model.manufacturerUrl ?? '');
    final rows = modelSheetRows(model);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 12, 10),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${model.brand} ${model.modelName}',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  Text('Versión de fábrica · ${model.modelYear}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            IconButton(
                tooltip: 'Cerrar',
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded)),
          ]),
        ),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            itemCount: rows.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: hairline),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(
                    width: 116,
                    child: Text(rows[i].label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ),
                  Expanded(
                    child: Text(rows[i].value,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (page != null && page.host.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: TextButton.icon(
                key: const ValueKey('bike-factory-page'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => unawaited(
                    launchUrl(page, mode: LaunchMode.externalApplication)),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(page.host.replaceFirst('www.', '')),
              ),
            ),
          )
        else
          const SizedBox(height: 20),
      ],
    );
  }
}
