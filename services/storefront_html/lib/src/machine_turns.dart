import 'dart:async';
import 'dart:collection';
import 'dart:io';

/// Whether [userAgent] is a program asking on its own (a crawler, a link
/// preview, a script) and not a person's browser.
///
/// Only how its pages are built depends on it ([MachineTurns]): a program
/// waits its turn, a person never does. A wrong guess costs a person a
/// short wait, so the rule may be simple:
///
/// - no name at all, or one that is not a browser's (`curl/8`, `crwl/0.1`,
///   `python-requests`, `WhatsApp/2.23`);
/// - a browser's name that points at its own page (`+https://…`) or says
///   `compatible;` the way crawlers do (Googlebot, bingbot, AhrefsBot);
/// - a browser's name with a crawler's word in it (`HeadlessChrome`,
///   `meta-externalagent`, `Bytespider`).
///
/// This server's own check after a publication and Chrome's prefetch for a
/// person about to open the page are neither.
bool isMachineAgent(String? userAgent) {
  final agent = (userAgent ?? '').trim().toLowerCase();
  if (agent.isEmpty) return true;
  if (_ownAgents.any(agent.contains)) return false;
  if (!agent.startsWith('mozilla/')) return true;
  if (agent.contains('http://') || agent.contains('https://')) return true;
  if (agent.contains('compatible;') && !agent.contains('msie')) return true;
  return _machineWord.hasMatch(agent);
}

const _ownAgents = [
  // scripts/releases/check_storefront_html_routes.mjs
  'vinabike-publication-check',
  // A person's Chrome, through Google's proxy, about to open the page.
  'chrome privacy preserving prefetch proxy',
];

/// A crawler's word as a word of its own or the end of one (`Googlebot`,
/// `bingbot/2.0`), not inside a phone's model (`CUBOT_X30`, `Cubot Note`).
final _machineWord = RegExp(
  r'(?<!cu)bot(?![a-z0-9_])|crawl|spider|scrap|slurp|headless|lighthouse|'
  r'pagespeed|externalhit|externalagent|inspectiontool|googleother|'
  r'mediapartners|feedfetcher|preview|monitor|python|curl|wget|okhttp|'
  r'go-http|axios|node-fetch|libwww|phantomjs|selenium|puppeteer|playwright',
);

/// Whether the database is keeping up with this server.
///
/// A read it did not answer in time is its way of saying no. Three of them
/// within twenty seconds and it is strained: until it has rested, programs
/// are told to come back later ([MachineTurns]) and people's reads go two
/// at a time instead of four ([DatabaseGate]).
///
/// Without this the server kept sending work to a database that could not
/// do it. On 2026-12-03 a crawler asked for every product page at two a
/// second while the shop was working; the database slowed down, each read
/// was cancelled at its 3 s limit — a failed page costs the database
/// fifteen times a good one — and the crawler asked again: 4,133 requests
/// in 96 minutes where a week before the same crawl took twelve, two
/// thirds of the store's answers a 503 and the workshop's own jobs waiting
/// behind it.
class DatabaseStrain {
  DatabaseStrain({
    this.failures = 3,
    this.within = const Duration(seconds: 20),
    this.restFor = const Duration(seconds: 30),
    this.longestRest = const Duration(minutes: 5),
    this.forgottenAfter = const Duration(minutes: 10),
    DateTime Function()? now,
    void Function(Duration rest, int times)? onStrained,
  }) : assert(failures > 0),
       _now = now ?? DateTime.now,
       _onStrained = onStrained ?? _log;

  /// Failed reads [within] the window that mean strain.
  final int failures;
  final Duration within;

  /// How long the database rests after the last failed read the first time.
  /// Strained again soon after, it rests twice as long each time, up to
  /// [longestRest]: what strained it is probably still asking.
  final Duration restFor;
  final Duration longestRest;

  /// With no strain for this long, the next one counts as the first.
  final Duration forgottenAfter;

  final DateTime Function() _now;
  final void Function(Duration rest, int times) _onStrained;

  final _recent = Queue<DateTime>();
  DateTime? _restUntil;
  var _times = 0;

  static void _log(Duration rest, int times) => stderr.writeln(
    'database strained (time $times): programs wait ${rest.inSeconds} s',
  );

  /// A read the database did not answer in time, or refused for lack of
  /// room: a statement cancelled at its limit, a gateway timeout, no turn
  /// at the [DatabaseGate]. Not a refusal that says something about the
  /// request.
  void failed() {
    final now = _now();
    _recent.add(now);
    while (now.difference(_recent.first) > within) {
      _recent.removeFirst();
    }
    if (_recent.length < failures) return;
    final until = _restUntil;
    final resting = until != null && now.isBefore(until);
    if (!resting) {
      if (until != null && now.difference(until) > forgottenAfter) _times = 0;
      _times++;
    }
    // Doubled each time, without overflowing on a long bad day.
    var rest = restFor;
    for (var i = 1; i < _times && rest < longestRest; i++) {
      rest *= 2;
    }
    if (rest > longestRest) rest = longestRest;
    // Every failed read while it rests starts the rest again.
    _restUntil = now.add(rest);
    if (!resting) _onStrained(rest, _times);
  }

  /// Whether the database is resting right now.
  bool get strained {
    final until = _restUntil;
    return until != null && _now().isBefore(until);
  }

  /// How long until it has rested; zero when it is not strained.
  Duration get restLeft {
    final until = _restUntil;
    if (until == null) return Duration.zero;
    final left = until.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }
}

/// «Come back later», for a program: the status and the wait its answer
/// names (`retry-after`).
class SlowDown implements Exception {
  const SlowDown({required this.status, required this.retryAfter});

  /// 429 when the programs' own lane is full, 503 while the database rests.
  final int status;
  final Duration retryAfter;

  @override
  String toString() => 'SlowDown($status, ${retryAfter.inSeconds} s)';
}

/// The pages built for programs: one at a time, the database left alone
/// for as long as each one took, and none while it is strained.
///
/// A person's page is never built here. A page this server already keeps
/// ([PageCopies]) is not either: handing it out costs nothing.
///
/// A crawler asking faster than that is told so (429 with `retry-after`)
/// instead of being served late, and a well-behaved one comes back: at two
/// pages a second the store's database serves it at night and not on top
/// of the shop's day ([DatabaseStrain]).
class MachineTurns {
  MachineTurns({
    DatabaseStrain? strain,
    this.maxWait = const Duration(seconds: 3),
    this.restShare = 1.0,
    this.longestRest = const Duration(seconds: 5),
    this.comeBackAfter = const Duration(seconds: 10),
    this.shortestStrainedWait = const Duration(seconds: 30),
  }) : assert(restShare >= 0),
       _strain = strain;

  final DatabaseStrain? _strain;

  /// A program that has waited this long for its turn is told to come back.
  final Duration maxWait;

  /// After a page, the lane stays closed for this share of the time the
  /// page took (up to [longestRest]): one means programs have the database
  /// half the time at most, and a database that answers slowly is asked
  /// less often.
  final double restShare;
  final Duration longestRest;

  /// The wait a full lane's answer names.
  final Duration comeBackAfter;

  /// The least wait a strained database's answer names.
  final Duration shortestStrainedWait;

  var _taken = false;
  final _waiting = Queue<Completer<void>>();

  /// Whether a program's page is being built, or the lane is resting after
  /// one; for tests.
  bool get taken => _taken;

  /// [build] when it is this program's turn. Throws [SlowDown] instead of
  /// building while the database is strained, or when the turn did not
  /// come within [maxWait].
  Future<T> run<T>(Future<T> Function() build) async {
    final strain = _strain;
    if (strain != null && strain.strained) throw _strained(strain);
    if (!_taken) {
      _taken = true;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      try {
        await turn.future.timeout(maxWait);
      } on TimeoutException {
        // Handed the lane in the same instant it gave up: pass it on.
        if (!_waiting.remove(turn)) _release();
        throw SlowDown(status: 429, retryAfter: comeBackAfter);
      }
      // What happened while it waited may have strained the database.
      if (strain != null && strain.strained) {
        _release();
        throw _strained(strain);
      }
    }
    final watch = Stopwatch()..start();
    try {
      return await build();
    } finally {
      var rest = watch.elapsed * restShare;
      if (rest > longestRest) rest = longestRest;
      if (rest > Duration.zero) {
        // The answer goes out now; only the lane waits.
        Timer(rest, _release);
      } else {
        _release();
      }
    }
  }

  SlowDown _strained(DatabaseStrain strain) {
    final left = strain.restLeft;
    return SlowDown(
      status: 503,
      retryAfter: left > shortestStrainedWait ? left : shortestStrainedWait,
    );
  }

  /// The next in line takes the lane over; with nobody waiting it is free.
  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _taken = false;
    }
  }
}
