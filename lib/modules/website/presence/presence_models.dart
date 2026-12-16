/// What `web-presence-collect` stores (20261014150000) as the ERP reads it.
library;

/// The period the page compares with the one before it, of the same length.
enum PresencePeriod {
  week(7, '7 días'),
  month(28, '28 días'),
  quarter(91, '3 meses'),
  half(182, '6 meses'),
  year(365, '12 meses');

  const PresencePeriod(this.days, this.label);

  final int days;
  final String label;
}

/// Visits from Analytics: the whole store domain, or only from Chile (GA4
/// places the owner's Mac in Seattle, so «sitio» counts our own visits).
enum PresenceScope {
  chile('chile', 'Sólo Chile'),
  site('sitio', 'Todo el sitio');

  const PresenceScope(this.key, this.label);

  final String key;
  final String label;
}

DateTime _day(Object? value) =>
    DateTime.parse(value.toString().substring(0, 10));
DateTime? _time(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();
int _int(Object? value) =>
    (value is num) ? value.round() : int.tryParse('${value ?? ''}') ?? 0;
double? _double(Object? value) => value == null
    ? null
    : (value is num ? value.toDouble() : double.tryParse('$value'));

class SearchDay {
  const SearchDay({
    required this.day,
    required this.clicks,
    required this.impressions,
    required this.position,
  });

  factory SearchDay.fromRow(Map<String, dynamic> row) => SearchDay(
        day: _day(row['day']),
        clicks: _int(row['clicks']),
        impressions: _int(row['impressions']),
        position: _double(row['position']),
      );

  final DateTime day;
  final int clicks;
  final int impressions;
  final double? position;
}

/// Clicks, impressions, CTR and the impression-weighted position of a set
/// of days.
class SearchTotals {
  const SearchTotals({
    required this.clicks,
    required this.impressions,
    required this.position,
    required this.days,
  });

  factory SearchTotals.of(Iterable<SearchDay> days) {
    var clicks = 0;
    var impressions = 0;
    var weighted = 0.0;
    var weight = 0;
    var count = 0;
    for (final day in days) {
      count++;
      clicks += day.clicks;
      impressions += day.impressions;
      if (day.position != null && day.impressions > 0) {
        weighted += day.position! * day.impressions;
        weight += day.impressions;
      }
    }
    return SearchTotals(
      clicks: clicks,
      impressions: impressions,
      position: weight == 0 ? null : weighted / weight,
      days: count,
    );
  }

  final int clicks;
  final int impressions;
  final double? position;
  final int days;

  double? get ctr => impressions == 0 ? null : clicks / impressions;
}

class IndexDay {
  const IndexDay({
    required this.day,
    required this.sitemapUrls,
    required this.inspected,
    required this.indexed,
    required this.byState,
    required this.sitemapSubmitted,
    required this.sitemapLastRead,
  });

  factory IndexDay.fromRow(Map<String, dynamic> row) => IndexDay(
        day: _day(row['day']),
        sitemapUrls: _int(row['sitemap_urls']),
        inspected: _int(row['inspected']),
        indexed: _int(row['indexed']),
        byState: {
          for (final entry in Map<String, dynamic>.from(
                  (row['by_state'] as Map?) ?? const {})
              .entries)
            entry.key: _int(entry.value),
        },
        sitemapSubmitted: row['sitemap_submitted'] == null
            ? null
            : _int(row['sitemap_submitted']),
        sitemapLastRead: _time(row['sitemap_last_read']),
      );

  final DateTime day;
  final int sitemapUrls;
  final int inspected;
  final int indexed;
  final Map<String, int> byState;
  final int? sitemapSubmitted;
  final DateTime? sitemapLastRead;

  /// Indexed share of what Google has been asked about so far.
  double? get indexedShare => inspected == 0 ? null : indexed / inspected;
}

class TrafficRow {
  const TrafficRow({
    required this.day,
    required this.channel,
    required this.sessions,
    required this.engagedSessions,
    required this.users,
    required this.keyEvents,
  });

  factory TrafficRow.fromRow(Map<String, dynamic> row) => TrafficRow(
        day: _day(row['day']),
        channel: '${row['channel'] ?? ''}',
        sessions: _int(row['sessions']),
        engagedSessions: _int(row['engaged_sessions']),
        users: _int(row['users']),
        keyEvents: _double(row['key_events']) ?? 0,
      );

  final DateTime day;
  final String channel;
  final int sessions;
  final int engagedSessions;
  final int users;
  final double keyEvents;
}

/// A query or a page of the period next to the period before it.
class PresenceTerm {
  const PresenceTerm({
    required this.term,
    required this.clicks,
    required this.impressions,
    required this.position,
    required this.previousClicks,
    required this.previousImpressions,
    required this.previousPosition,
  });

  factory PresenceTerm.fromRow(Map<String, dynamic> row) => PresenceTerm(
        term: '${row['term'] ?? ''}',
        clicks: _int(row['clicks']),
        impressions: _int(row['impressions']),
        position: _double(row['avg_position']),
        previousClicks: _int(row['previous_clicks']),
        previousImpressions: _int(row['previous_impressions']),
        previousPosition: _double(row['previous_avg_position']),
      );

  final String term;
  final int clicks;
  final int impressions;
  final double? position;
  final int previousClicks;
  final int previousImpressions;
  final double? previousPosition;

  bool get isNew => previousImpressions == 0;

  /// Places gained: positive when it climbed (a lower number is better).
  double? get positionGain => position == null || previousPosition == null
      ? null
      : previousPosition! - position!;
}

enum PresenceNoteKind { change, analysis }

class PresenceNote {
  const PresenceNote({
    required this.id,
    required this.kind,
    required this.day,
    required this.title,
    required this.body,
    required this.source,
  });

  factory PresenceNote.fromRow(Map<String, dynamic> row) => PresenceNote(
        id: '${row['id']}',
        kind: row['kind'] == 'analisis'
            ? PresenceNoteKind.analysis
            : PresenceNoteKind.change,
        day: _day(row['day']),
        title: '${row['title'] ?? ''}',
        body: '${row['body'] ?? ''}',
        source: '${row['source'] ?? ''}',
      );

  final String id;
  final PresenceNoteKind kind;
  final DateTime day;
  final String title;
  final String body;
  final String source;
}

enum PresenceRunStatus { running, ok, partial, error }

class PresenceRun {
  const PresenceRun({
    required this.task,
    required this.status,
    required this.startedAt,
    required this.finishedAt,
    required this.detail,
  });

  factory PresenceRun.fromRow(Map<String, dynamic> row) => PresenceRun(
        task: '${row['task'] ?? ''}',
        status: PresenceRunStatus.values.firstWhere(
          (value) => value.name == row['status'],
          orElse: () => PresenceRunStatus.error,
        ),
        startedAt: _time(row['started_at']) ?? DateTime.now(),
        finishedAt: _time(row['finished_at']),
        detail: Map<String, dynamic>.from((row['detail'] as Map?) ?? const {}),
      );

  final String task;
  final PresenceRunStatus status;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final Map<String, dynamic> detail;

  /// A run that never closed: the function was cut before writing its end.
  bool get stalled =>
      status == PresenceRunStatus.running &&
      DateTime.now().difference(startedAt) > const Duration(minutes: 10);

  List<String> get errors => [
        for (final error in (detail['errors'] as List?) ?? const []) '$error',
        if (detail['error'] != null) '${detail['error']}',
      ];

  /// What the collector said about Analytics on this run.
  Map<String, dynamic>? get traffic => detail['traffic'] is Map
      ? Map<String, dynamic>.from(detail['traffic'] as Map)
      : null;
}

class PresenceSettings {
  const PresenceSettings(
      {this.enabled = true, this.ga4PropertyId, this.gscSite});

  factory PresenceSettings.fromRow(Map<String, dynamic>? row) => row == null
      ? const PresenceSettings()
      : PresenceSettings(
          enabled: row['enabled'] != false,
          ga4PropertyId: row['ga4_property_id'] as String?,
          gscSite: row['gsc_site'] as String?,
        );

  final bool enabled;
  final String? ga4PropertyId;
  final String? gscSite;
}

/// One address of the sitemap and what Google's inspection said of it.
class PresenceUrl {
  const PresenceUrl({
    required this.url,
    required this.coverageState,
    required this.verdict,
    required this.lastCrawlAt,
    required this.inspectedAt,
    required this.googleCanonical,
  });

  factory PresenceUrl.fromRow(Map<String, dynamic> row) => PresenceUrl(
        url: '${row['url'] ?? ''}',
        coverageState: row['coverage_state'] as String?,
        verdict: row['verdict'] as String?,
        lastCrawlAt: _time(row['last_crawl_at']),
        inspectedAt: _time(row['inspected_at']),
        googleCanonical: row['google_canonical'] as String?,
      );

  final String url;
  final String? coverageState;
  final String? verdict;
  final DateTime? lastCrawlAt;
  final DateTime? inspectedAt;
  final String? googleCanonical;
}

/// Search Console's coverage states in the words of the shop.
String coverageLabel(String state) => switch (state) {
      'Submitted and indexed' => 'Indexada',
      'Indexed, not submitted in sitemap' => 'Indexada, fuera del sitemap',
      'Crawled - currently not indexed' => 'Rastreada, Google no la indexó',
      'Discovered - currently not indexed' => 'Descubierta, aún sin rastrear',
      'URL is unknown to Google' => 'Google aún no la conoce',
      'Page with redirect' => 'Redirige a otra',
      "Excluded by 'noindex' tag" ||
      'Excluded by ‘noindex’ tag' =>
        'Excluida por noindex',
      'Not found (404)' => 'No existe (404)',
      'Soft 404' => 'Parece vacía (404 suave)',
      'Duplicate, Google chose different canonical than user' =>
        'Duplicada: Google eligió otra',
      'Duplicate without user-selected canonical' => 'Duplicada sin canónica',
      'Alternate page with proper canonical tag' =>
        'Alternativa de otra página',
      'Blocked by robots.txt' => 'Bloqueada por robots.txt',
      'Server error (5xx)' => 'Error del servidor',
      'Redirect error' => 'Redirección rota',
      'Sin dato' => 'Sin respuesta de Google',
      _ => state,
    };

/// Whether a coverage state means the page is in Google.
bool coverageIsIndexed(String state) =>
    state.startsWith('Submitted and indexed') || state.startsWith('Indexed');

/// GA4's default channel groups in Spanish.
String channelLabel(String channel) => switch (channel) {
      'Organic Search' => 'Búsqueda orgánica',
      'Direct' => 'Directo',
      'Referral' => 'Otros sitios',
      'Organic Social' => 'Redes sociales',
      'Paid Search' => 'Búsqueda pagada',
      'Paid Social' => 'Redes pagadas',
      'Organic Shopping' => 'Google Shopping',
      'Paid Shopping' => 'Shopping pagado',
      'Email' => 'Correo',
      'Unassigned' => 'Sin asignar',
      'Cross-network' => 'Varias redes',
      'Display' => 'Display',
      'Organic Video' => 'Video',
      'AI Assistant' => 'Asistentes de IA',
      _ => channel,
    };

/// The channels in the words of the shop, for «De dónde llegan».
String channelSourceLabel(String channel) => switch (channel) {
      'Organic Search' => 'Google y otros buscadores',
      'Direct' => 'Directo',
      'AI Assistant' => 'ChatGPT y otras IA',
      'Organic Social' => 'Instagram y otras redes',
      'Referral' => 'Otros sitios',
      'Unassigned' => 'Sin origen',
      _ => channelLabel(channel),
    };

/// The way to a purchase, in the order a buyer walks it, in people
/// (`web_presence_funnel`). The cart view is collected but not a step: the
/// checkout opens from the cart drawer without it, so in Chile it counted
/// fewer people than the step after it (5 against 6, 2026-12-05).
const presenceFunnel = <(String, String)>[
  ('session_start', 'Entraron al sitio'),
  ('view_item_list', 'Vieron un listado de productos'),
  ('view_item', 'Abrieron un producto'),
  ('add_to_cart', 'Agregaron algo al carro'),
  ('begin_checkout', 'Empezaron a pagar'),
  ('add_shipping_info', 'Eligieron el despacho'),
  ('add_payment_info', 'Eligieron cómo pagar'),
  ('purchase', 'Pagaron'),
];

/// People and times of one funnel event in one fixed window.
class FunnelCount {
  const FunnelCount({
    required this.periodDays,
    required this.current,
    required this.event,
    required this.users,
    required this.events,
    required this.from,
    required this.to,
  });

  factory FunnelCount.fromRow(Map<String, dynamic> row) => FunnelCount(
        periodDays: _int(row['period_days']),
        current: row['window_kind'] == 'actual',
        event: '${row['event_name'] ?? ''}',
        users: _int(row['users']),
        events: _int(row['events']),
        from: _day(row['from_day']),
        to: _day(row['to_day']),
      );

  final int periodDays;
  final bool current;
  final String event;
  final int users;
  final int events;
  final DateTime from;
  final DateTime to;
}

/// One step of the way to a purchase in the chosen period.
class FunnelStep {
  const FunnelStep({
    required this.event,
    required this.label,
    required this.users,
    required this.previousUsers,
    required this.events,
  });

  final String event;
  final String label;
  final int users;
  final int previousUsers;
  final int events;
}

/// Visits of one day that started on one page, by channel.
class LandingRow {
  const LandingRow({
    required this.day,
    required this.channel,
    required this.page,
    required this.sessions,
  });

  factory LandingRow.fromRow(Map<String, dynamic> row) => LandingRow(
        day: _day(row['day']),
        channel: '${row['channel'] ?? ''}',
        page: '${row['landing_page'] ?? ''}',
        sessions: _int(row['sessions']),
      );

  final DateTime day;
  final String channel;
  final String page;
  final int sessions;
}

enum ReadingTone { ok, warning, danger, neutral }

/// What the review every two days read in a console that has no API
/// (`web_presence_readings`): Search Console's reports and Merchant Center.
class PresenceReading {
  const PresenceReading({
    required this.day,
    required this.source,
    required this.key,
    required this.label,
    required this.figure,
    required this.detail,
    required this.changePct,
    required this.tone,
    required this.sort,
  });

  factory PresenceReading.fromRow(Map<String, dynamic> row) => PresenceReading(
        day: _day(row['day']),
        source: '${row['source'] ?? ''}',
        key: '${row['key'] ?? ''}',
        label: '${row['label'] ?? ''}',
        figure: row['figure'] as String?,
        detail: row['detail'] as String?,
        changePct: _double(row['change_pct']),
        tone: switch (row['tone']) {
          'ok' => ReadingTone.ok,
          'warning' => ReadingTone.warning,
          'danger' => ReadingTone.danger,
          _ => ReadingTone.neutral,
        },
        sort: _int(row['sort']),
      );

  final DateTime day;
  final String source;
  final String key;
  final String label;
  final String? figure;
  final String? detail;
  final double? changePct;
  final ReadingTone tone;
  final int sort;
}

/// The analysis the review every two days leaves (`web_presence_notes`,
/// kind `analisis`): lines that start with «•» are what it saw and lines
/// that start with «→» are what it would do; any other line is part of what
/// it saw.
class AnalysisParts {
  const AnalysisParts({required this.seen, required this.todo});

  factory AnalysisParts.of(String body) {
    final seen = <String>[];
    final todo = <String>[];
    for (final raw in body.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('→') || line.startsWith('->')) {
        todo.add(line.replaceFirst(RegExp(r'^(→|->)\s*'), ''));
      } else {
        seen.add(line.replaceFirst(RegExp(r'^[•\-*]\s*'), ''));
      }
    }
    return AnalysisParts(seen: seen, todo: todo);
  }

  final List<String> seen;
  final List<String> todo;
}

/// How many people followed the Instagram account at the end of a day
/// (`web_presence_instagram_daily`, 20261217003000).
class InstagramDay {
  const InstagramDay({required this.day, required this.followers});

  factory InstagramDay.fromRow(Map<String, dynamic> row) => InstagramDay(
        day: _day(row['day']),
        followers: _int(row['followers']),
      );

  final DateTime day;
  final int followers;
}

/// One story or post of the account (`web_presence_instagram_media`).
class InstagramPublication {
  const InstagramPublication({
    required this.isStory,
    required this.publishedAt,
    this.image,
    this.permalink,
    this.likes,
    this.comments,
  });

  factory InstagramPublication.fromRow(Map<String, dynamic> row,
          {Map<String, String> images = const {}}) =>
      InstagramPublication(
        isStory: row['kind'] == 'story',
        image: images[row['media_id']],
        publishedAt: DateTime.parse('${row['published_at']}').toUtc(),
        permalink: row['permalink'] as String?,
        likes: (row['likes'] as num?)?.toInt(),
        comments: (row['comments'] as num?)?.toInt(),
      );

  final bool isStory;
  final DateTime publishedAt;

  /// The copy the site collage keeps (the 60 newest): Instagram's own link
  /// expires.
  final String? image;
  final String? permalink;

  /// Null on a story, and on an account that hides them: not zero.
  final int? likes;
  final int? comments;
}

class InstagramRecord {
  const InstagramRecord({this.days = const [], this.publications = const []});

  /// Oldest first.
  final List<InstagramDay> days;

  /// Newest first.
  final List<InstagramPublication> publications;

  bool get isEmpty => days.isEmpty && publications.isEmpty;

  int? get followers => days.isEmpty ? null : days.last.followers;

  /// Against the last day known before [from]; null while the record is
  /// younger than that.
  int? followersSince(DateTime from) {
    if (days.length < 2) return null;
    final before = days.lastWhere((day) => !day.day.isAfter(from),
        orElse: () => days.first);
    return identical(before, days.last)
        ? null
        : days.last.followers - before.followers;
  }
}
