import 'dart:async';

import 'package:test/test.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// On 2026-12-03 a crawler asked for every product page at two a second
/// while the shop was working. The database slowed down, every read was
/// cancelled at its limit, the crawler asked again, and the server kept
/// sending: 4,133 requests in 96 minutes, two thirds of the store's answers
/// a 503. A program now waits its turn and is sent away while the database
/// is strained.
void main() {
  group('who is a program', () {
    test('crawlers, previews and scripts, by the names they gave that day', () {
      for (final agent in [
        null,
        '',
        '   ',
        'crwl/0.1 (+https://example.org/crwl)',
        'curl/8.7.1',
        'python-requests/2.32.3',
        'Go-http-client/2.0',
        'Scrapy/2.11.2 (+https://scrapy.org)',
        'WhatsApp/2.23.20.0',
        'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, '
            'like Gecko) Chrome/145.0.0.0 Safari/537.36 (compatible; '
            'meta-externalagent/1.1 '
            '(+https://developers.facebook.com/docs/sharing/webmasters/crawler))',
        'Mozilla/5.0 (Linux; Android 6.0.1; Nexus 5X Build/MMB29P) '
            'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.8127.88 '
            'Mobile Safari/537.36 (compatible; Googlebot/2.1; '
            '+http://www.google.com/bot.html)',
        'Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)',
        'Mozilla/5.0 (compatible; AhrefsBot/7.0; +http://ahrefs.com/robot/)',
        'Mozilla/5.0 (compatible; Google-InspectionTool/1.0;)',
        'Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko; compatible; '
            'KeenableBot/1.0; +https://keenable.ai/bot)',
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like '
            'Gecko) HeadlessChrome/131.0.0.0 Safari/537.36',
        'Mozilla/5.0 (Linux; Android 5.0) AppleWebKit/537.36 (KHTML, like '
            'Gecko) Mobile Safari/537.36 (compatible; Bytespider; '
            'spider-feedback@bytedance.com)',
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
            '(KHTML, like Gecko) Version/17.4 Safari/605.1.15 '
            '(Applebot/0.1; +http://www.apple.com/go/applebot)',
      ]) {
        expect(isMachineAgent(agent), isTrue, reason: '$agent');
      }
    });

    test('never a person\'s browser, an app\'s own, or this store\'s check', () {
      for (final agent in [
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like '
            'Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0_1 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0.1 '
            'Mobile/15E148 Safari/604.1',
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 '
            'Firefox/133.0',
        'Mozilla/5.0 (Linux; Android 14; SAMSUNG SM-S918B) AppleWebKit/537.36 '
            '(KHTML, like Gecko) SamsungBrowser/27.0 Chrome/125.0.0.0 Mobile '
            'Safari/537.36',
        // Instagram's and Facebook's own browsers, where the shop's ads open.
        'Mozilla/5.0 (Linux; Android 13; SM-A546E Build/TP1A.220624.014; wv) '
            'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
            'Chrome/120.0.6099.230 Mobile Safari/537.36 Instagram '
            '311.0.0.32.118 Android (33/13; 450dpi; 1080x2125; samsung; '
            'SM-A546E; a54x; s5e8835; es_CL; 547351023)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/21F79 '
            '[FBAN/FBIOS;FBAV/470.0.0.31.107;FBBV/611123456;FBDV/iPhone14,5;'
            'FBMD/iPhone;FBSN/iOS;FBSV/17.5;FBSS/3;FBID/phone;FBLC/es_LA;FBOP/5]',
        // A phone whose model has a crawler's word in it.
        'Mozilla/5.0 (Linux; Android 11; CUBOT_X30) AppleWebKit/537.36 (KHTML, '
            'like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        'Mozilla/5.0 (Linux; Android 12; CUBOT NOTE 30) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        'Mozilla/4.0 (compatible; MSIE 8.0; Windows NT 6.1; Trident/4.0)',
        'vinabike-publication-check',
        'Chrome Privacy Preserving Prefetch Proxy',
      ]) {
        expect(isMachineAgent(agent), isFalse, reason: agent);
      }
    });
  });

  group('a strained database', () {
    late DateTime clock;
    late List<(Duration, int)> told;
    DatabaseStrain strain() => DatabaseStrain(
      now: () => clock,
      onStrained: (rest, times) => told.add((rest, times)),
    );
    void pass(Duration time) => clock = clock.add(time);

    setUp(() {
      clock = DateTime.utc(2026, 12, 3, 20, 57);
      told = [];
    });

    test('three reads it could not answer within twenty seconds', () {
      final it = strain();
      it.failed();
      pass(const Duration(seconds: 5));
      it.failed();
      expect(it.strained, isFalse);
      expect(it.restLeft, Duration.zero);

      pass(const Duration(seconds: 5));
      it.failed();
      expect(it.strained, isTrue);
      expect(it.restLeft, const Duration(seconds: 30));
      expect(told, [(const Duration(seconds: 30), 1)]);
    });

    test('failures far apart are not strain', () {
      final it = strain();
      for (var i = 0; i < 6; i++) {
        it.failed();
        pass(const Duration(seconds: 15));
      }
      expect(it.strained, isFalse);
      expect(told, isEmpty);
    });

    test('it rests from its last failed read, then is asked again', () {
      final it = strain();
      for (var i = 0; i < 3; i++) {
        it.failed();
      }
      pass(const Duration(seconds: 25));
      expect(it.strained, isTrue);
      // A person's read still failing: the rest starts again.
      it.failed();
      it.failed();
      it.failed();
      pass(const Duration(seconds: 25));
      expect(it.strained, isTrue);
      pass(const Duration(seconds: 6));
      expect(it.strained, isFalse);
      // One rest, told once.
      expect(told, hasLength(1));
    });

    test('strained again soon after, it rests twice as long each time, up to '
        'five minutes; left alone ten minutes, it starts over', () {
      final it = strain();
      final rests = <Duration>[];
      for (var time = 0; time < 6; time++) {
        for (var i = 0; i < 3; i++) {
          it.failed();
        }
        rests.add(it.restLeft);
        pass(it.restLeft + const Duration(seconds: 1));
        expect(it.strained, isFalse);
      }
      expect(rests, const [
        Duration(seconds: 30),
        Duration(seconds: 60),
        Duration(seconds: 120),
        Duration(seconds: 240),
        Duration(minutes: 5),
        Duration(minutes: 5),
      ]);

      pass(const Duration(minutes: 11));
      for (var i = 0; i < 3; i++) {
        it.failed();
      }
      expect(it.restLeft, const Duration(seconds: 30));
      expect(told.last, (const Duration(seconds: 30), 1));
    });
  });

  group('a program\'s turn', () {
    test('one page at a time, in the order they asked', () async {
      final turns = MachineTurns(restShare: 0);
      final started = <int>[];
      final finish = [for (var i = 0; i < 3; i++) Completer<void>()];
      final pages = [
        for (var i = 0; i < 3; i++)
          turns.run(() async {
            started.add(i);
            await finish[i].future;
            return i;
          }),
      ];
      await pumpEventQueue();
      expect(started, [0]);
      expect(turns.taken, isTrue);

      finish[0].complete();
      await pumpEventQueue();
      expect(started, [0, 1]);

      finish[1].complete();
      finish[2].complete();
      expect(await Future.wait(pages), [0, 1, 2]);
      expect(turns.taken, isFalse);
    });

    test('one that waited too long is told to come back, and keeps no '
        'place', () async {
      final turns = MachineTurns(
        restShare: 0,
        maxWait: const Duration(milliseconds: 30),
        comeBackAfter: const Duration(seconds: 10),
      );
      final hold = Completer<void>();
      final first = turns.run(() => hold.future);
      await expectLater(
        turns.run(() async => 1),
        throwsA(
          isA<SlowDown>()
              .having((wait) => wait.status, 'status', 429)
              .having(
                (wait) => wait.retryAfter,
                'retryAfter',
                const Duration(seconds: 10),
              ),
        ),
      );
      hold.complete();
      await first;
      expect(turns.taken, isFalse);
      expect(await turns.run(() async => 2), 2);
    });

    test('a page that fails gives its turn to the next', () async {
      final turns = MachineTurns(restShare: 0);
      final failing = turns.run<int>(() async => throw StateError('503'));
      final next = turns.run(() async => 7);
      await expectLater(failing, throwsStateError);
      expect(await next, 7);
      expect(turns.taken, isFalse);
    });

    test('after a page the database is left alone for as long as it took, '
        'and the answer does not wait for that', () async {
      final turns = MachineTurns(maxWait: const Duration(seconds: 2));
      final watch = Stopwatch()..start();
      await turns.run(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      final answered = watch.elapsedMilliseconds;
      expect(answered, lessThan(220));
      // Its answer is out, the lane is not.
      expect(turns.taken, isTrue);

      await turns.run(() async {});
      // The second page started only after the rest.
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(answered + 100));
    });

    test('a slow page does not close the lane for longer than the '
        'longest rest', () async {
      final turns = MachineTurns(
        restShare: 10,
        longestRest: const Duration(milliseconds: 60),
        maxWait: const Duration(seconds: 2),
      );
      await turns.run(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      final watch = Stopwatch()..start();
      await turns.run(() async {});
      expect(watch.elapsedMilliseconds, lessThan(400));
    });

    test('with the database strained no page is built: come back when it '
        'has rested', () async {
      var clock = DateTime.utc(2026, 12, 3, 21);
      final strain = DatabaseStrain(now: () => clock, onStrained: (_, _) {});
      final turns = MachineTurns(strain: strain, restShare: 0);
      var built = 0;
      Future<int> page() async => ++built;

      expect(await turns.run(page), 1);
      for (var i = 0; i < 3; i++) {
        strain.failed();
      }
      for (var i = 0; i < 5; i++) {
        await expectLater(
          turns.run(page),
          throwsA(
            isA<SlowDown>()
                .having((wait) => wait.status, 'status', 503)
                .having(
                  (wait) => wait.retryAfter,
                  'retryAfter',
                  const Duration(seconds: 30),
                ),
          ),
        );
      }
      expect(built, 1);
      expect(turns.taken, isFalse);

      // Nearly rested: the answer still names a wait worth coming back for.
      clock = clock.add(const Duration(seconds: 28));
      await expectLater(
        turns.run(page),
        throwsA(
          isA<SlowDown>().having(
            (wait) => wait.retryAfter,
            'retryAfter',
            const Duration(seconds: 30),
          ),
        ),
      );

      clock = clock.add(const Duration(seconds: 3));
      expect(await turns.run(page), 2);
    });

    test('one waiting when the database becomes strained is sent away '
        'too', () async {
      final strain = DatabaseStrain(onStrained: (_, _) {});
      final turns = MachineTurns(strain: strain, restShare: 0);
      final hold = Completer<void>();
      final first = turns.run(() => hold.future);
      var built = false;
      final second = turns.run(() async => built = true);
      final third = turns.run(() async => built = true);
      await pumpEventQueue();

      for (var i = 0; i < 3; i++) {
        strain.failed();
      }
      hold.complete();
      await first;
      await expectLater(second, throwsA(isA<SlowDown>()));
      await expectLater(third, throwsA(isA<SlowDown>()));
      expect(built, isFalse);
      expect(turns.taken, isFalse);
    });
  });
}
