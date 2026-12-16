import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/utils/shop_time.dart';
import 'presence_controller.dart';
import 'presence_models.dart';
import 'presence_sections.dart';

// Instagram in «Reportes» (2026-12-16: «un registro constante también del
// desarrollo de redes sociales»): what was published in the period and how it
// did, with who follows the account and who came to the store from there.

final _int = NumberFormat.decimalPattern('es_CL');
final _dayShort = DateFormat('d MMM', 'es');
final _dayYear = DateFormat('d MMM y', 'es');

class ReportsInstagramBlock extends StatefulWidget {
  const ReportsInstagramBlock({
    super.key,
    required this.controller,
    this.clock = DateTime.now,
  });

  final PresenceController controller;
  final DateTime Function() clock;

  @override
  State<ReportsInstagramBlock> createState() => _ReportsInstagramBlockState();
}

class _ReportsInstagramBlockState extends State<ReportsInstagramBlock> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = widget.controller;
    final record = c.instagram;
    const title = 'Publicado';
    Widget message(String text) => Text(
          text,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
        );
    if (record == null || record.isEmpty) {
      final failed = c.instagramError != null;
      return PresenceBlock(
        title: title,
        trailing: failed
            ? TextButton(
                onPressed: c.retryInstagram, child: const Text('Reintentar'))
            : null,
        child: message(switch (record) {
          _ when failed => 'No cargó',
          null => 'Cargando…',
          _ => 'Sin una cuenta de Instagram conectada',
        }),
      );
    }

    // The period ends today on the shop's clock: this record has no delay.
    final today = shopTime(widget.clock());
    final from =
        DateTime(today.year, today.month, today.day - (c.period.days - 1));
    final fromInstant = shopClockToUtc(from.year, from.month, from.day);
    final inPeriod = [
      for (final item in record.publications)
        if (!item.publishedAt.isBefore(fromInstant)) item
    ];
    final since = record.followersSince(from);
    final social = [
      for (final channel in c.channels)
        if (channel.channel == 'Organic Social') channel.sessions,
    ].firstOrNull;

    return PresenceBlock(
      title: title,
      subtitle: [
        if (record.followers case final followers?)
          '${_int.format(followers)} seguidores',
        if (since != null && since != 0)
          '${since > 0 ? '+' : '−'}${_int.format(since.abs())} '
              'en ${c.period.label}',
        if (c.hasTraffic)
          '${_int.format(social ?? 0)} '
              '${social == 1 ? 'visita' : 'visitas'} a la tienda desde redes',
      ].join(' · '),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 12.0;
          final columns = math.max(
              3, ((constraints.maxWidth + gap) / (_tileWidth + gap)).floor());
          final width = math.min(_tileWidth,
              (constraints.maxWidth - gap * (columns - 1)) / columns);
          // With nothing in the period, the last ones say how long it has
          // been.
          final pool = inPeriod.isEmpty
              ? record.publications.take(columns).toList()
              : inPeriod;
          final shown = _all ? pool : pool.take(columns).toList();
          final rest = pool.length - shown.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (inPeriod.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: message(record.publications.isEmpty
                      ? 'Nada publicado'
                      : 'Nada en ${c.period.label}. Lo último:'),
                ),
              Wrap(
                spacing: gap,
                runSpacing: 14,
                children: [
                  for (final item in shown)
                    _Publication(item: item, today: today, width: width),
                ],
              ),
              if (rest > 0 || _all && pool.length > columns)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: TextButton(
                    onPressed: () => setState(() => _all = !_all),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerLeft,
                    ),
                    child: Text(_all ? 'Ver menos' : 'Ver $rest más'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

const _tileWidth = 128.0;

class _Publication extends StatelessWidget {
  const _Publication({
    required this.item,
    required this.today,
    required this.width,
  });

  final InstagramPublication item;
  final DateTime today;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final at = shopTime(item.publishedAt);
    final day = (at.year == today.year ? _dayShort : _dayYear).format(at);
    final kind = item.isStory ? 'Historia' : 'Publicación';
    final likes = item.likes;
    final comments = item.comments ?? 0;
    final counts = [
      if (likes != null) '${_int.format(likes)} me gusta',
      if (comments > 0)
        comments == 1 ? '1 comentario' : '${_int.format(comments)} comentarios',
    ];
    final link = switch (item.permalink) {
      // A story leaves Instagram after 24 hours; its link, with it.
      final permalink?
          when !item.isStory || today.difference(at).inHours < 24 =>
        Uri.tryParse(permalink),
      _ => null,
    };
    final empty = Center(
      child: Icon(
        item.isStory ? Icons.motion_photos_on_outlined : Icons.photo_outlined,
        color: scheme.onSurfaceVariant,
      ),
    );
    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: width * 4 / 3,
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: switch (item.image) {
            final image? => Image.network(
                image,
                fit: BoxFit.cover,
                cacheWidth:
                    (width * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, __, ___) => empty,
              ),
            null => empty,
          },
        ),
      ),
    );
    return Semantics(
      container: true,
      link: link != null,
      excludeSemantics: true,
      label: [kind, day, ...counts, if (link != null) 'abrir en Instagram']
          .join(', '),
      onTap: link == null ? null : () => _open(link),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (link == null)
              photo
            else
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _open(link),
                child: photo,
              ),
            const SizedBox(height: 7),
            Text(
              day,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final line in counts.isEmpty ? [kind] : counts)
              Text(
                line,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }

  static void _open(Uri link) =>
      launchUrl(link, mode: LaunchMode.externalApplication);
}
