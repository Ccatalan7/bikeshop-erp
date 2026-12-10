import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/mail/providers/mail_account_manager.dart';
import 'package:vinabike_erp/modules/mail/work/mail_today_badge.dart';
import 'package:vinabike_erp/modules/mail/work/mail_watch.dart';
import 'package:vinabike_erp/modules/mail/work/mail_work_models.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';

/// The signals of the three mail tables, driven by hand.
class FakeMailSignals {
  final Map<String, VoidCallback> changes = {};
  final Map<String, void Function(TenantBroadcastStatus)> statuses = {};
  final List<String> closed = [];

  Future<Future<void> Function()> listen({
    required String table,
    required VoidCallback onChange,
    required void Function(TenantBroadcastStatus status) onStatus,
  }) async {
    changes[table] = onChange;
    statuses[table] = onStatus;
    return () async => closed.add(table);
  }

  void allLive() {
    for (final status in statuses.values) {
      status(TenantBroadcastStatus.subscribed);
    }
  }
}

MailCounts countsAt({required int today, Duration? clockIn}) {
  final asOf = DateTime.utc(2026, 12, 10, 3);
  return MailCounts.fromJson({
    'today': today,
    'as_of': asOf.toIso8601String(),
    if (clockIn != null) 'changes_at': asOf.add(clockIn).toIso8601String(),
  });
}

void main() {
  group('MailCounts', () {
    test('reads when the clock alone changes it, by the clock of the database',
        () {
      final counts = MailCounts.fromJson(const {
        'today': 4,
        'changes_at': '2026-12-12T03:00:00+00:00',
        'as_of': '2026-12-10T03:00:00+00:00',
      });
      expect(counts.today, 4);
      expect(counts.clockChangeIn, const Duration(days: 2));
    });

    test('without a change to come, or an old server, there is no clock', () {
      expect(MailCounts.fromJson(const {'today': 1}).clockChangeIn, isNull);
      expect(
        MailCounts.fromJson(const {'today': 1, 'as_of': '2026-12-10T03:00:00Z'})
            .clockChangeIn,
        isNull,
      );
    });

    test('a change already due is read at once, never with a negative wait',
        () {
      final counts = MailCounts.fromJson(const {
        'changes_at': '2026-12-10T02:59:00Z',
        'as_of': '2026-12-10T03:00:00Z',
      });
      expect(counts.clockChangeIn, Duration.zero);
    });
  });

  group('MailWatch', () {
    test('listens to the mail, the kept states and the mailboxes', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        final watch = MailWatch(onDue: () {}, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        expect(signals.changes.keys,
            ['mail_messages', 'mail_message_states', 'mail_mailboxes']);
        watch.stop();
        async.flushMicrotasks();
        expect(signals.closed,
            ['mail_messages', 'mail_message_states', 'mail_mailboxes']);
      });
    });

    test('a burst of signals is one read', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        signals.allLive();
        for (var i = 0; i < 5; i++) {
          signals.changes['mail_messages']!();
          async.elapse(const Duration(milliseconds: 200));
        }
        signals.changes['mail_message_states']!();
        expect(reads, 0);
        async.elapse(const Duration(seconds: 2));
        expect(reads, 1);
        watch.stop();
      });
    });

    test(
        'with nothing written, it reads when the count said the clock changes it',
        () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        signals.allLive();
        watch.counted(countsAt(today: 3, clockIn: const Duration(minutes: 20)));
        expect(watch.clockArmed, isTrue);
        async.elapse(const Duration(minutes: 19, seconds: 59));
        expect(reads, 0, reason: 'nothing changes before the hour');
        async.elapse(const Duration(seconds: 2));
        expect(reads, 1, reason: 'one second after it');
        watch.stop();
      });
    });

    test('with the signals live it asks nobody for 30 minutes', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        signals.allLive();
        watch.counted(countsAt(today: 3));
        async.elapse(const Duration(minutes: 29));
        expect(reads, 0, reason: 'it used to ask ten times in this half hour');
        async.elapse(const Duration(minutes: 1));
        expect(reads, 1, reason: 'the defense, once');
        watch.stop();
      });
    });

    test('with a signal down it reads every 3 minutes, as before', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        signals.allLive();
        signals
            .statuses['mail_message_states']!(TenantBroadcastStatus.degraded);
        expect(watch.live, isFalse);
        async.elapse(const Duration(minutes: 9));
        expect(reads, 3);
        watch.stop();
      });
    });

    test('without the shop it opens no signal and reads every 3 minutes', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: null);
        async.flushMicrotasks();
        expect(signals.changes, isEmpty);
        expect(watch.live, isFalse);
        async.elapse(const Duration(minutes: 6));
        expect(reads, 2);
        watch.stop();
      });
    });

    test('stopped, it reads nothing more', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final watch = MailWatch(onDue: () => reads++, listen: signals.listen);
        watch.start(tenantId: 'shop');
        async.flushMicrotasks();
        watch.counted(countsAt(today: 3, clockIn: const Duration(minutes: 5)));
        signals.changes['mail_messages']!();
        watch.stop();
        async.elapse(const Duration(hours: 1));
        expect(reads, 0);
      });
    });
  });

  group('MailTodayBadge', () {
    test(
        'reads at start, on a signal and at the hour of the clock; not every 3 minutes',
        () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        final answers = [
          countsAt(today: 5, clockIn: const Duration(hours: 6)),
          countsAt(today: 4, clockIn: const Duration(minutes: 25)),
          countsAt(today: 6),
        ];
        var reads = 0;
        final badge = MailTodayBadge.forTest(
          count: () async => answers[reads++],
          tenantId: () async => 'shop',
          watch: (onDue) => MailWatch(onDue: onDue, listen: signals.listen),
        );
        badge.ensureStarted(signedIn: true);
        async.flushMicrotasks();
        signals.allLive();
        expect(reads, 1);
        expect(badge.value, 5);

        async.elapse(const Duration(minutes: 20));
        expect(reads, 1, reason: 'twenty minutes, no question');

        signals.changes['mail_message_states']!();
        async.elapse(const Duration(seconds: 2));
        expect(reads, 2, reason: 'a payment registered elsewhere');
        expect(badge.value, 4);

        async.elapse(const Duration(minutes: 25, seconds: 1));
        expect(reads, 3, reason: 'a reminder fell due');
        expect(badge.value, 6);
        badge.reset();
        expect(badge.value, 0);
      });
    });

    test('without its shop it still reads every 3 minutes, as before', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final badge = MailTodayBadge.forTest(
          count: () async => countsAt(today: ++reads),
          tenantId: () async => throw Exception('sin red'),
          watch: (onDue) => MailWatch(onDue: onDue, listen: signals.listen),
        );
        badge.ensureStarted(signedIn: true);
        async.flushMicrotasks();
        expect(reads, 1);
        expect(signals.changes, isEmpty, reason: 'no shop, no signal to open');
        async.elapse(const Duration(minutes: 9));
        expect(reads, 4, reason: 'the defense, at its old pace');
        expect(badge.value, 4);
        badge.reset();
      });
    });

    test('a shop without access to the mail stops asking', () {
      fakeAsync((async) {
        final signals = FakeMailSignals();
        var reads = 0;
        final badge = MailTodayBadge.forTest(
          count: () async {
            reads++;
            throw Exception('mail_forbidden');
          },
          tenantId: () async => 'shop',
          watch: (onDue) => MailWatch(onDue: onDue, listen: signals.listen),
        );
        badge.ensureStarted(signedIn: true);
        async.flushMicrotasks();
        async.elapse(const Duration(hours: 2));
        expect(reads, 1);
        expect(badge.value, 0);
        badge.ensureStarted(signedIn: true);
        async.flushMicrotasks();
        expect(reads, 1, reason: 'denied, it does not start again');
      });
    });
  });

  group('the providers of a device (R-08)', () {
    test('an account the server syncs as a company mailbox is covered', () {
      final server = {
        mailboxKey('gmail', 'Taller@Example.com'),
        mailboxKey('zoho', 'contacto@example.com')
      };
      expect(
        serverCoversEveryAccount(
          connected: [
            (provider: 'gmail', address: 'taller@example.com'),
            (provider: 'zoho', address: 'CONTACTO@example.com '),
          ],
          serverMailboxes: server,
        ),
        isTrue,
      );
      expect(
        serverCoversEveryAccount(
          connected: [
            (provider: 'gmail', address: 'taller@example.com'),
            (provider: 'gmail', address: 'personal@example.com'),
          ],
          serverMailboxes: server,
        ),
        isFalse,
        reason: 'a personal account the server does not bring',
      );
      expect(
        serverCoversEveryAccount(connected: const [], serverMailboxes: server),
        isFalse,
      );
    });

    test(
        'it asks Gmail and Zoho every 30 minutes only when the server brings it all',
        () {
      expect(
        mailProviderPollEvery(
            serverSignalLive: true,
            serverCoversEveryAccount: true,
            pushVerified: false),
        const Duration(minutes: 30),
      );
      expect(
        mailProviderPollEvery(
            serverSignalLive: false,
            serverCoversEveryAccount: true,
            pushVerified: false),
        const Duration(minutes: 3),
        reason: 'with the signal down, as before',
      );
      expect(
        mailProviderPollEvery(
            serverSignalLive: true,
            serverCoversEveryAccount: false,
            pushVerified: true),
        const Duration(minutes: 5),
        reason: 'an account the server does not bring, as before',
      );
    });
  });

  test('no clock of minutes is left in the mail screen or its badge', () {
    // The badge read every 3 minutes and the screen every minute (R-08): the
    // only tick left is MailWatch's, which looks at the clock and asks
    // nobody unless it is due.
    final badge =
        File('lib/modules/mail/work/mail_today_badge.dart').readAsStringSync();
    final screen = File('lib/modules/mail/work/mail_work_controller.dart')
        .readAsStringSync();
    expect(badge, isNot(contains('Timer.periodic')));
    expect(screen, isNot(contains('Timer.periodic')));
  });
}
