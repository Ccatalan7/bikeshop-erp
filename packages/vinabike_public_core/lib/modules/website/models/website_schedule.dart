import 'package:timezone/timezone.dart' as tz;

import '../../../shared/utils/shop_zone.dart';

/// When a block or a carousel slide is on the public site (R-42,
/// 2026-12-09).
///
/// «En bici a Lo Vásquez» opened the home until the morning after the
/// ride: nothing in the editor said until when, so it stayed until a person
/// remembered to take it out. A block's `block_data` and a slide each carry
/// [websiteScheduleKey]: `{"from": "<instant>", "until": "<instant>"}`,
/// either one optional, both ISO-8601 instants in UTC. Before `from` the
/// site does not show it, and from `until` on neither; in between, and with
/// no dates at all, it follows its other rules («Visible», the device's
/// visibility). The editor keeps it, marked, so it can be used again by
/// changing its dates.
///
/// The dates are read and written on the shop's clock
/// ([kShopTimeZone]), whatever zone the device is set to: the owner's Mac
/// runs on Pacific time.
const String websiteScheduleKey = 'schedule';

/// Where a [WebsiteSchedule] stands at a moment.
enum WebsiteScheduleState {
  /// No dates: it follows its other rules.
  always,

  /// Before its `from`.
  upcoming,

  /// Between its dates.
  live,

  /// At or after its `until`.
  ended;

  /// Whether the public site shows it (as far as its dates go).
  bool get shows => this == always || this == live;
}

class WebsiteSchedule {
  const WebsiteSchedule({this.from, this.until});

  /// The first moment it is shown, in UTC; `null` is «already».
  final DateTime? from;

  /// The moment it stops being shown, in UTC; `null` is «never».
  final DateTime? until;

  static const none = WebsiteSchedule();

  bool get isEmpty => from == null && until == null;

  /// `until` at or before `from`: the dates never meet, so it is never
  /// shown. The editor says so; nothing refuses it.
  bool get neverShows {
    final start = from;
    final end = until;
    return start != null && end != null && !end.isAfter(start);
  }

  /// [raw] as stored: a map with `from` and `until`. Anything else, or a
  /// date that cannot be read, counts as no date.
  factory WebsiteSchedule.parse(Object? raw) {
    if (raw is! Map) return none;
    final from = websiteScheduleInstant(raw['from']);
    final until = websiteScheduleInstant(raw['until']);
    if (from == null && until == null) return none;
    return WebsiteSchedule(from: from, until: until);
  }

  /// The schedule [owner] (a block's `block_data` or a slide) carries.
  factory WebsiteSchedule.of(Map<Object?, Object?>? owner) =>
      WebsiteSchedule.parse(owner?[websiteScheduleKey]);

  WebsiteScheduleState stateAt(DateTime now) {
    if (isEmpty) return WebsiteScheduleState.always;
    final start = from;
    if (start != null && now.isBefore(start)) {
      return WebsiteScheduleState.upcoming;
    }
    final end = until;
    if (end != null && !now.isBefore(end)) return WebsiteScheduleState.ended;
    return WebsiteScheduleState.live;
  }

  bool showsAt(DateTime now) => stateAt(now).shows;

  /// The first moment after [now] at which [stateAt] changes, or `null`
  /// when it never will: when a page built at [now] stops being right.
  DateTime? nextChangeAfter(DateTime now) {
    DateTime? next;
    for (final moment in [from, until]) {
      if (moment == null || !moment.isAfter(now)) continue;
      if (next == null || moment.isBefore(next)) next = moment;
    }
    return next;
  }

  /// The stored form; `null` when there are no dates (the key goes away).
  Map<String, String>? toJson() {
    if (isEmpty) return null;
    return {
      if (from case final start?) 'from': start.toUtc().toIso8601String(),
      if (until case final end?) 'until': end.toUtc().toIso8601String(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is WebsiteSchedule && other.from == from && other.until == until;

  @override
  int get hashCode => Object.hash(from, until);
}

final _zoned = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$');

/// An instant written in a schedule. One with its zone («Z», «-03:00») is
/// that instant; one without is a time on the shop's clock, as a person
/// writing «2026-12-24T23:59» by hand means it. `null` when unreadable.
DateTime? websiteScheduleInstant(Object? raw) {
  if (raw is DateTime) return _plainUtc(raw);
  if (raw is! String) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  if (_zoned.hasMatch(text)) return parsed.toUtc();
  return _plainUtc(
    tz.TZDateTime(
      shopLocation(),
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
    ),
  );
}

/// [instant] as a plain UTC `DateTime`. A `TZDateTime` is never equal to a
/// `DateTime` of the same instant, so one written by the editor would not
/// equal the same date read back.
DateTime _plainUtc(DateTime instant) =>
    DateTime.fromMicrosecondsSinceEpoch(
      instant.microsecondsSinceEpoch,
      isUtc: true,
    );

/// The instant of a date and time read on the shop's clock.
DateTime websiteScheduleShopInstant(
  int year,
  int month,
  int day,
  int hour,
  int minute,
) => _plainUtc(tz.TZDateTime(shopLocation(), year, month, day, hour, minute));

/// [instant] on the shop's clock.
DateTime websiteScheduleShopTime(DateTime instant) =>
    tz.TZDateTime.from(instant.toUtc(), shopLocation());

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sept',
  'oct',
  'nov',
  'dic',
];

/// «mar 8 dic» on the shop's clock, with the year when it is not [now]'s.
String websiteScheduleDay(DateTime instant, {DateTime? now}) {
  final shop = websiteScheduleShopTime(instant);
  final year = now == null ? null : websiteScheduleShopTime(now).year;
  final day =
      '${_weekdays[shop.weekday - 1]} ${shop.day} ${_months[shop.month - 1]}';
  return year == null || year == shop.year ? day : '$day ${shop.year}';
}

/// «8 dic» on the shop's clock, with the year when it is not [now]'s: the
/// short form a list of sections has room for.
String websiteScheduleShortDay(DateTime instant, {DateTime? now}) {
  final shop = websiteScheduleShopTime(instant);
  final year = now == null ? null : websiteScheduleShopTime(now).year;
  final day = '${shop.day} ${_months[shop.month - 1]}';
  return year == null || year == shop.year ? day : '$day ${shop.year}';
}

/// «23:59» on the shop's clock.
String websiteScheduleClock(DateTime instant) {
  final shop = websiteScheduleShopTime(instant);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(shop.hour)}:${two(shop.minute)}';
}

/// «mar 8 dic, 23:59» on the shop's clock.
String websiteScheduleMoment(DateTime instant, {DateTime? now}) =>
    '${websiteScheduleDay(instant, now: now)}, ${websiteScheduleClock(instant)}';

/// What the editor says of [schedule] at [now]: «Terminó · mar 8 dic,
/// 23:59», «Desde lun 14 dic, 00:00» or «Hasta jue 24 dic, 23:59»; `null`
/// when it has no dates. A schedule whose dates never meet says so.
String? websiteScheduleLabel(WebsiteSchedule schedule, DateTime now) {
  if (schedule.neverShows) return 'Las fechas no se cruzan';
  return switch (schedule.stateAt(now)) {
    WebsiteScheduleState.always => null,
    WebsiteScheduleState.upcoming =>
      'Desde ${websiteScheduleMoment(schedule.from!, now: now)}',
    WebsiteScheduleState.ended =>
      'Terminó · ${websiteScheduleMoment(schedule.until!, now: now)}',
    WebsiteScheduleState.live =>
      schedule.until == null
          ? 'Desde ${websiteScheduleMoment(schedule.from!, now: now)}'
          : 'Hasta ${websiteScheduleMoment(schedule.until!, now: now)}',
  };
}

/// What the editor marks on something the site leaves out by its dates at
/// [now]: «No se ve · terminó mar 8 dic, 23:59» or «No se ve · desde lun 14
/// dic, 00:00»; `null` when the site shows it.
String? websiteScheduleHiddenLabel(WebsiteSchedule schedule, DateTime now) {
  if (schedule.neverShows) return 'No se ve · las fechas no se cruzan';
  return switch (schedule.stateAt(now)) {
    WebsiteScheduleState.upcoming =>
      'No se ve · desde ${websiteScheduleMoment(schedule.from!, now: now)}',
    WebsiteScheduleState.ended =>
      'No se ve · terminó ${websiteScheduleMoment(schedule.until!, now: now)}',
    WebsiteScheduleState.always || WebsiteScheduleState.live => null,
  };
}

/// The slides of a carousel's `block_data`, as stored.
List<Map<String, dynamic>> websiteCarouselStoredSlides(
  Map<Object?, Object?> blockData,
) => [
  if (blockData['slides'] case final List<Object?> slides)
    for (final slide in slides)
      if (slide is Map) Map<String, dynamic>.from(slide),
];

/// Whether a carousel's `block_data` has a slide the site shows at [now].
/// A carousel whose every slide is out of its dates is not on the site.
bool websiteCarouselShowsAnySlide(
  Map<Object?, Object?> blockData,
  DateTime now,
) {
  final slides = websiteCarouselStoredSlides(blockData);
  if (slides.isEmpty) return true;
  return slides.any((slide) => WebsiteSchedule.of(slide).showsAt(now));
}

/// Whether the site shows the block [blockType] with [blockData] at [now],
/// as far as dates go: its own, and for a carousel, those of its slides.
bool websiteBlockScheduleShows(
  String? blockType,
  Map<Object?, Object?> blockData,
  DateTime now,
) {
  if (!WebsiteSchedule.of(blockData).showsAt(now)) return false;
  if (blockType == 'carousel' &&
      !websiteCarouselShowsAnySlide(blockData, now)) {
    return false;
  }
  return true;
}

/// What the editor marks on the block [blockType] with [blockData] when the
/// site leaves it out by dates at [now]: its own, or, for a carousel with
/// none of its slides in their dates, that; `null` when the site shows it.
String? websiteBlockScheduleHiddenLabel(
  String? blockType,
  Map<Object?, Object?> blockData,
  DateTime now,
) {
  final own = WebsiteSchedule.of(blockData);
  if (!own.showsAt(now)) return websiteScheduleHiddenLabel(own, now);
  if (blockType == 'carousel' &&
      !websiteCarouselShowsAnySlide(blockData, now)) {
    return 'No se ve · ninguna diapositiva en sus fechas';
  }
  return null;
}

/// [blockData] as the site shows it at [now]: a carousel without the
/// slides out of their dates. Any other block is returned as it is.
Map<String, dynamic> websitePublicBlockData(
  String? blockType,
  Map<String, dynamic> blockData,
  DateTime now,
) {
  if (blockType != 'carousel') return blockData;
  final slides = blockData['slides'];
  if (slides is! List) return blockData;
  final shown = [
    for (final slide in slides)
      if (slide is! Map || WebsiteSchedule.of(slide).showsAt(now)) slide,
  ];
  if (shown.length == slides.length) return blockData;
  return {...blockData, 'slides': shown};
}

/// The first moment after [now] at which what [rows] (a page's
/// `website_blocks` rows) show changes by their dates, or `null`: how long
/// a page built from them at [now] stays right.
DateTime? websiteBlocksNextScheduleChange(
  Iterable<Map<String, dynamic>> rows,
  DateTime now,
) {
  DateTime? next;
  void consider(Map<Object?, Object?>? owner) {
    final change = WebsiteSchedule.of(owner).nextChangeAfter(now);
    if (change != null && (next == null || change.isBefore(next!))) {
      next = change;
    }
  }

  for (final row in rows) {
    final data = row['block_data'];
    if (data is! Map) continue;
    consider(data);
    for (final slide in websiteCarouselStoredSlides(data)) {
      consider(slide);
    }
  }
  return next;
}
