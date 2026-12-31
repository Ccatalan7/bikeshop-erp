import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../utils/shop_time.dart';
import '../../modules/purchases/models/stock_need_copy.dart';
import '../../modules/purchases/widgets/purchase_visual_language.dart';
import '../services/ali_listing_advisor.dart';
import '../services/aliexpress_listing.dart';
import '../themes/vinabike_theme_roles.dart';

/// Por qué un aviso calza o no: lo que hace falta contra lo que publica, cada
/// dato con el texto del que salió, y debajo lo que cuesta y cuándo llega.
class AliListingDetails extends StatelessWidget {
  const AliListingDetails(
      {super.key,
      required this.listing,
      required this.advice,
      this.photos = const []});

  final AliExpressListing listing;
  final AliListingAdvice? advice;
  final List<Uint8List> photos;

  String _money(num? amount) => amount == null || listing.currency == null
      ? '—'
      : PurchaseMoney.format(amount.toDouble(), listing.currency!);

  static String _seen(String? source, String? quote) {
    final tag = source ?? '';
    final where = switch (tag) {
      'variant' => 'Variante',
      'title' => 'Título',
      _ when tag.startsWith('photo:') => 'Foto ${tag.split(':').last}',
      _ when tag.startsWith('property:') => 'Ficha del aviso',
      _ => '',
    };
    return [
      if (where.isNotEmpty) where,
      if (quote != null) '«$quote»',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final line = listing.toLine();
    final advice = this.advice;
    final now = shopNow();
    final raw = line['delivery']?.toString();
    final window = raw == null ? null : aliDelivery(raw, now);
    final arrival = window == null
        ? raw
        : '${stockDay(window.from, now: now)} – ${stockDay(window.to, now: now)}';
    final pack = advice?.packEvidence;
    final need = advice?.needEvidence;
    final valve = advice?.groupEvidence;

    Widget pair(String label, String value, [String? note]) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 92, child: Text(label, style: muted)),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(value, style: theme.textTheme.bodyMedium),
                  if (note != null && note.isNotEmpty) Text(note, style: muted),
                ])),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(listing.title,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
            if (listing.variant.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(listing.variant,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700))),
            if (photos.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final (index, photo) in photos.indexed)
                      ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(photo,
                              width: 84,
                              height: 84,
                              fit: BoxFit.cover,
                              semanticLabel: 'Foto ${index + 1}',
                              cacheWidth: 256,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink())),
                  ])),
            if (advice != null && advice.rows.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(children: [
                const Spacer(flex: 9),
                Expanded(flex: 9, child: Text('Hace falta', style: muted)),
                Expanded(flex: 13, child: Text('En el aviso', style: muted)),
              ]),
              for (final row in advice.rows) _FitRow(row, _seen),
            ],
            if (advice != null &&
                (advice.verdict == 'unknown' || advice.rows.isEmpty))
              pair(advice.verdict == 'unknown' ? 'Falta saber' : advice.label,
                  advice.reason),
            if (valve?['valve_quote'] case final String quote)
              pair('Válvula', _seen(valve!['valve_source'] as String?, quote)),
            const Padding(
                padding: EdgeInsets.only(top: 12, bottom: 4),
                child: Divider(height: 1)),
            pair(
                'Paquete',
                [
                  _money(listing.price),
                  if (advice?.unitsPerPack case final size?) '$size u.',
                ].join(' · '),
                pack == null
                    ? null
                    : _seen(
                        pack['source'] as String?, pack['quote'] as String?)),
            pair('Envío',
                listing.shipping == 0 ? 'Gratis' : _money(listing.shipping)),
            if (arrival != null) pair('Llega', arrival),
            pair(
                'Tienda',
                [
                  line['store'] ?? '—',
                  if (line['rating'] != null) '★ ${line['rating']}',
                  if (line['sold'] != null) line['sold'],
                ].join(' · ')),
            if (need != null)
              pair('Reconocida por',
                  _seen(need['source'] as String?, need['quote'] as String?)),
          ]),
    );
  }
}

class _FitRow extends StatelessWidget {
  const _FitRow(this.row, this.seen);
  final AliFitRow row;
  final String Function(String? source, String? quote) seen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (icon, color, meaning) = switch (row.state) {
      'match' => (Icons.check_circle_outline, roles.success.accent, 'Calza'),
      'conflict' => (Icons.cancel_outlined, roles.danger.accent, 'No calza'),
      'unknown' => (Icons.help_outline, roles.warning.accent, 'Falta saber'),
      _ => (null, null, null),
    };
    final source = seen(row.source, row.quote);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 9, child: Text(row.label, style: muted)),
        Expanded(
            flex: 9,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(row.wanted ?? '—', style: theme.textTheme.bodyMedium),
            )),
        Expanded(
            flex: 13,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (icon != null)
                  Padding(
                      padding: const EdgeInsets.only(right: 6, top: 1),
                      child: Icon(icon,
                          size: 16, color: color, semanticLabel: meaning)),
                Expanded(
                    child: Text(row.found ?? 'No lo dice',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: row.found == null
                                ? FontWeight.w400
                                : FontWeight.w700))),
              ]),
              if (source.isNotEmpty) Text(source, style: muted),
            ])),
      ]),
    );
  }
}
