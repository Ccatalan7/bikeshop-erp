import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_review_client.dart';
import 'package:vinabike_erp/shared/services/app_activity.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/fake_agent_today_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAgentTodayService service;
  setUp(() => service = FakeAgentTodayService());

  const shop = ErpAuthorityScopeKey(userId: 'persona', tenantId: 'taller');

  for (final list in [true, false]) {
    test('avisos cada 5 s durante una hora con uso, lista $list', () {
      fakeAsync((time) {
        final now = time.getClock(FakeAgentTodayService.now).now;
        final activity = AppActivity(now: now);
        final remote = StreamController<AgentTodaySignal>.broadcast();
        final today = AgentTodayController(
          service: service,
          activity: activity,
          now: now,
          scope: () => shop,
          changes: (_) => remote.stream,
        );
        list ? today.attach() : today.watch();
        time.flushMicrotasks();
        expect(service.loads, 1);
        for (var i = 0; i < 720; i++) {
          activity.noteInput(pressed: false);
          remote.add(AgentTodaySignal.regular);
          time.elapse(const Duration(seconds: 5));
        }
        expect(service.loads,
            list ? inInclusiveRange(55, 61) : inInclusiveRange(11, 13));
        today.dispose();
      });
    });
  }

  group('lo que hizo otra persona', () {
    // Un equipo mirando la lista (o sólo el número) y otro que hace cosas.
    void watching(
      void Function(FakeAsync time, StreamController<AgentTodaySignal> remote,
              AppActivity activity)
          body, {
      bool list = true,
      Duration jitter = const Duration(seconds: 10),
    }) =>
        fakeAsync((time) {
          final now = time.getClock(FakeAgentTodayService.now).now;
          final activity = AppActivity(now: now);
          final remote = StreamController<AgentTodaySignal>.broadcast();
          final today = AgentTodayController(
            service: service,
            activity: activity,
            now: now,
            scope: () => shop,
            changes: (_) => remote.stream,
            remoteJitter: () => jitter,
          );
          list ? today.attach() : today.watch();
          time.flushMicrotasks();
          expect(service.loads, 1);
          body(time, remote, activity);
          today.dispose();
        });

    test('sale de la lista en menos de tres segundos, con el peor desfase', () {
      watching((time, remote, _) {
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(milliseconds: 2800));
        expect(service.loads, 1);
        time.elapse(const Duration(milliseconds: 200));
        expect(service.loads, 2);
      });
    });

    test('lo segundo espera cinco segundos desde la lectura, no un minuto', () {
      watching((time, remote, _) {
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 3));
        expect(service.loads, 2);
        // La primera se leyó a los 0,9 s: la que sigue, a los 5,9.
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(milliseconds: 2800));
        expect(service.loads, 2);
        time.elapse(const Duration(milliseconds: 200));
        expect(service.loads, 3);
      }, jitter: Duration.zero);
    });

    test('un cambio del catálogo sigue esperando su minuto', () {
      watching((time, remote, _) {
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 3));
        remote.add(AgentTodaySignal.regular);
        time.elapse(const Duration(seconds: 50));
        expect(service.loads, 2);
        time.elapse(const Duration(seconds: 10));
        expect(service.loads, 3);
      }, jitter: Duration.zero);
    });

    test('un aviso lento a la espera no frena al rápido, y se leen juntos', () {
      watching((time, remote, _) {
        remote.add(AgentTodaySignal.regular);
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 3));
        expect(service.loads, 2);
        time.elapse(const Duration(minutes: 2));
        expect(service.loads, 2, reason: 'esa lectura ya traía los dos');
      });
    });

    test('con sólo el número a la vista, cada medio minuto', () {
      watching((time, remote, _) {
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 1));
        expect(service.loads, 2);
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 28));
        expect(service.loads, 2);
        time.elapse(const Duration(seconds: 2));
        expect(service.loads, 3);
      }, list: false, jitter: Duration.zero);
    });

    test('una carga masiva no la hace releer sin parar', () {
      watching((time, remote, activity) {
        for (var i = 0; i < 1800; i++) {
          activity.noteInput(pressed: false);
          remote.add(AgentTodaySignal.soon);
          time.elapse(const Duration(seconds: 1));
        }
        // Media hora de avisos sin pausa: a lo más veinte cada cinco minutos.
        // Al paso normal habrían sido trescientas sesenta.
        expect(service.loads, inInclusiveRange(60, 130));
      }, jitter: Duration.zero);
    });
  });

  // Con la ficha que pasa de una cosa a la siguiente son diez aperturas en dos
  // minutos, y cada una hacía leer la lista entera en todos los equipos.
  group('otra persona abre una fila', () {
    const shop = ErpAuthorityScopeKey(userId: 'u1', tenantId: 't1');
    final opened = AgentTodayDoing(
      since: FakeAgentTodayService.now,
      userId: 'u2',
      name: 'Beto',
    );

    void watching(
      void Function(FakeAsync time, StreamController<AgentTodaySignal> remote,
              AgentTodayController today)
          body, {
      bool list = true,
    }) =>
        fakeAsync((time) {
          final now = time.getClock(FakeAgentTodayService.now).now;
          final remote = StreamController<AgentTodaySignal>.broadcast();
          final today = AgentTodayController(
            service: service,
            activity: AppActivity(now: now),
            now: now,
            scope: () => shop,
            changes: (_) => remote.stream,
            remoteJitter: () => const Duration(seconds: 10),
          );
          list ? today.attach() : today.watch();
          time.flushMicrotasks();
          expect(service.loads, 1);
          body(time, remote, today);
          today.dispose();
        });

    test('se sabe quién la tiene en tres segundos, sin leer la lista', () {
      watching((time, remote, today) {
        final item = today.today!.items.first;
        service.marksNow = AgentTodayMarks(doing: {item.key: opened});
        var redraws = 0;
        today.addListener(() => redraws++);
        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(seconds: 3));
        expect(today.doingOf(item)?.name, 'Beto');
        expect(today.doingOf(today.today!.items.last), isNull);
        expect(redraws, 1);
        expect(service.marksAsked, [today.today!.readAt]);

        for (var i = 0; i < 10; i++) {
          remote
            ..add(AgentTodaySignal.mark)
            ..add(AgentTodaySignal.mark);
          time.elapse(const Duration(seconds: 6));
        }
        expect(service.marksAsked, hasLength(11));
        expect(service.loads, 1);
        expect(redraws, lessThanOrEqualTo(3),
            reason: 'lo mismo no se dibuja otra vez; el resto son los minutos');
      });
    });

    test('si decidió algo, ahí sí se lee la lista', () {
      watching((time, remote, today) {
        service.marksNow = const AgentTodayMarks(decided: true);
        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(seconds: 3));
        expect(service.loads, 1);
        time.elapse(const Duration(seconds: 3));
        expect(service.loads, 2);
        time.elapse(const Duration(minutes: 1));
        expect(service.loads, 2);
      });
    });

    test('una base que no lo contesta hace leer la lista, una vez', () {
      watching((time, remote, today) {
        service.marksError = StateError('PGRST202');
        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(seconds: 6));
        expect(service.loads, 2);
        time.elapse(const Duration(minutes: 1));
        expect(service.loads, 2);
      });
    });

    test('la lista nueva manda sobre lo que se sabía, y se va a los 15 min',
        () {
      watching((time, remote, today) {
        final item = today.today!.items.first;
        service.marksNow = AgentTodayMarks(doing: {item.key: opened});
        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(seconds: 3));
        expect(today.doingOf(item), isNotNull);
        remote.add(AgentTodaySignal.soon);
        time.elapse(const Duration(seconds: 6));
        expect(service.loads, 2);
        expect(today.doingOf(today.today!.items.first), isNull);

        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(seconds: 3));
        expect(today.doingOf(item), isNotNull);
        time.elapse(const Duration(minutes: 15));
        expect(today.doingOf(item), isNull);
      });
    });

    test('con sólo el número a la vista tampoco lee por una apertura', () {
      watching((time, remote, today) {
        remote.add(AgentTodaySignal.mark);
        time.elapse(const Duration(minutes: 1));
        expect(service.marksAsked, hasLength(1));
        expect(service.loads, 1);
      }, list: false);
    });
  });

  test('abrir una fila se anota una vez cada diez minutos', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final today = AgentTodayController(service: service, now: now);
      unawaited(today.refresh());
      time.flushMicrotasks();
      final item = today.today!.items.first;
      today
        ..opened(item)
        ..opened(item);
      time.elapse(const Duration(minutes: 9));
      today.opened(item);
      time.flushMicrotasks();
      expect(service.marks, ['opened ${item.key}']);
      expect(today.today!.items.first.key, item.key,
          reason: 'mirar no es decidir: sigue en la lista');
      time.elapse(const Duration(minutes: 2));
      service.markError = StateError('una base anterior no la conoce');
      today.opened(item);
      time.flushMicrotasks();
      expect(today.today!.items.first.key, item.key);
      today.dispose();
    });
  });

  for (final active in [false, true]) {
    test('pedido web en el número de Hoy, transferencias activas $active', () {
      fakeAsync((time) {
        final start = FakeAgentTodayService.now;
        final now = time.getClock(start).now;
        final remote = StreamController<AgentTodaySignal>.broadcast();
        service.transferActive = active;
        service.nextTransferAt = start.add(const Duration(seconds: 7));
        final today = AgentTodayController(
          service: service,
          activity: AppActivity(now: now),
          now: now,
          scope: () => shop,
          changes: (_) => remote.stream,
          remoteJitter: () => Duration.zero,
        )..watch();
        time.flushMicrotasks();
        remote.add(AgentTodaySignal.regular);
        time.elapse(const Duration(seconds: 1));
        expect(service.loads, 2);
        remote.add(AgentTodaySignal.webOrder);
        remote.add(AgentTodaySignal.webOrder);
        time.elapse(const Duration(seconds: 1));
        expect(service.loads, active ? 3 : 2);
        // El plazo a 24 h llega aunque no haya otra escritura.
        time.elapse(const Duration(seconds: 5));
        expect(service.loads, active ? 4 : 2);
        today.dispose();
      });
    });
  }

  test('el primer aviso fija el desfase y los que siguen no corren la ventana',
      () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final remote = StreamController<AgentTodaySignal>.broadcast();
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
        scope: () => shop,
        changes: (_) => remote.stream,
        remoteJitter: () => const Duration(seconds: 10),
      )..attach();
      time.flushMicrotasks();
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(seconds: 5));
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(milliseconds: 5899));
      expect(service.loads, 1);
      time.elapse(const Duration(milliseconds: 1));
      expect(service.loads, 2);
      // Incluso más rápido que el debounce local.
      for (var i = 0; i < 119; i++) {
        remote.add(AgentTodaySignal.regular);
        time.elapse(const Duration(milliseconds: 500));
      }
      expect(service.loads, 2);
      time.elapse(const Duration(milliseconds: 500));
      expect(service.loads, 3);
      today.dispose();
    });
  });

  test('la caja local se ve en 900 ms justo después del aviso remoto', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final remote = StreamController<AgentTodaySignal>.broadcast();
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
        scope: () => shop,
        changes: (_) => remote.stream,
        remoteJitter: () => Duration.zero,
      )..watch();
      time.flushMicrotasks();
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(milliseconds: 900));
      expect(service.loads, 2);
      CashCountService.changes.value++;
      time.elapse(const Duration(milliseconds: 500));
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(milliseconds: 400));
      expect(service.loads, 3);
      time.elapse(const Duration(minutes: 4));
      expect(service.loads, 3);
      today.dispose();
    });
  });

  test(
      'al cerrar la lista el aviso pendiente respeta los cinco minutos del número',
      () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final activity = AppActivity(now: now);
      final remote = StreamController<AgentTodaySignal>.broadcast();
      final today = AgentTodayController(
        service: service,
        activity: activity,
        now: now,
        scope: () => shop,
        changes: (_) => remote.stream,
        remoteJitter: () => Duration.zero,
      )
        ..watch()
        ..attach();
      time.flushMicrotasks();
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(milliseconds: 900));
      expect(service.loads, 2);
      remote.add(AgentTodaySignal.regular);
      time.elapse(const Duration(seconds: 2));
      today.detach();
      activity.noteInput(pressed: false);
      time.elapse(const Duration(seconds: 297));
      expect(service.loads, 2);
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 3);
      today.dispose();
    });
  });

  test('avisos en reposo no leen y el primer toque recupera una vez', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final activity = AppActivity(now: now);
      final remote = StreamController<AgentTodaySignal>.broadcast();
      final today = AgentTodayController(
        service: service,
        activity: activity,
        now: now,
        scope: () => shop,
        changes: (_) => remote.stream,
      )..attach();
      time.elapse(AppActivity.idleAfter);
      for (var i = 0; i < 720; i++) {
        remote.add(AgentTodaySignal.regular);
        time.elapse(const Duration(seconds: 5));
      }
      expect(service.loads, 1);
      expect(time.nonPeriodicTimerCount, 0);
      activity.noteInput(pressed: true);
      time.flushMicrotasks();
      expect(service.loads, 2);
      time.elapse(const Duration(minutes: 2));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  for (final list in [true, false]) {
    test('sin actividad no lee en toda la noche, lista $list', () {
      fakeAsync((time) {
        final now = time.getClock(FakeAgentTodayService.now).now;
        final activity = AppActivity(now: now);
        final today = AgentTodayController(
          service: service,
          activity: activity,
          now: now,
        );
        list ? today.attach() : today.watch();
        time.flushMicrotasks();
        expect(service.loads, 1);
        time.elapse(const Duration(hours: 8));
        expect(service.loads, 1);
        expect(time.nonPeriodicTimerCount, 0);
        expect(time.periodicTimerCount, 0);
        activity.noteInput(pressed: false);
        time.flushMicrotasks();
        expect(service.loads, 2, reason: 'basta mover el mouse');
        today.dispose();
      });
    });
  }

  test('un aviso en reposo espera el primer toque y sólo se lee una vez', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final activity = AppActivity(now: now);
      final today = AgentTodayController(
        service: service,
        activity: activity,
        now: now,
      )..attach();
      time.elapse(const Duration(minutes: 5));
      today.refreshSoon();
      time.elapse(const Duration(minutes: 1));
      expect(service.loads, 1);
      activity.noteInput(pressed: true);
      time.flushMicrotasks();
      expect(service.loads, 2);
      activity.noteInput(pressed: true);
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  for (final (at, label) in [
    (DateTime.utc(2026, 12, 16, 21, 15), 'caja'),
    (DateTime.utc(2026, 12, 16, 21, 30), 'antes de cerrar'),
    (DateTime.utc(2026, 12, 16, 22), 'cierre'),
    (DateTime.utc(2026, 12, 16, 23), 'límite del cierre'),
    (DateTime.utc(2026, 12, 17, 3), 'medianoche de Chile'),
    (DateTime.utc(2026, 7, 17, 4), 'medianoche de invierno'),
    (DateTime.utc(2026, 12, 16, 13, 30), 'apertura'),
    (DateTime.utc(2026, 12, 16, 21), 'visita + una hora'),
  ]) {
    test('el número se relee justo al umbral de $label', () {
      fakeAsync((time) {
        final now = time.getClock(at.subtract(const Duration(seconds: 23))).now;
        final today = AgentTodayController(
          service: service,
          activity: AppActivity(now: now),
          now: now,
        )..watch();
        time.elapse(const Duration(seconds: 22));
        expect(service.loads, 1);
        time.elapse(const Duration(seconds: 1));
        expect(service.loads, 2);
        time.elapse(const Duration(minutes: 1));
        expect(service.loads, 2);
        today.dispose();
      });
    });
  }

  test('un aviso que falla no posterga el umbral del cierre', () {
    fakeAsync((time) {
      final now = time.getClock(DateTime.utc(2026, 12, 16, 21, 29)).now;
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
      )..watch();
      time.flushMicrotasks();
      service.loadError = StateError('sin conexión');
      today.refreshSoon();
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      expect(today.today, isNotNull);
      service.loadError = null;
      time.elapse(const Duration(seconds: 59));
      expect(service.loads, 3);
      expect(today.reads, 2);
      today.dispose();
    });
  });

  test('el acuerdo del chat vence a los 21 días y el pedido sin señal a los 30',
      () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      service.items = [
        {
          'kind': 'ask',
          'key': 'ask:1',
          'group': 'first',
          'ask': {'id': '1', 'at': '2026-11-25T13:33:00Z'},
        },
        {
          'kind': 'order_coming',
          'key': 'order:1',
          'group': 'coming',
          'order': {
            'id': '1',
            'state': 'ordered',
            'ordered_at': '2026-11-16T13:34:00Z'
          },
        }
      ];
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
      )..watch();
      time.elapse(const Duration(seconds: 59));
      expect(service.loads, 1);
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      time.elapse(const Duration(minutes: 1));
      expect(service.loads, 3);
      today.dispose();
    });
  });

  test('la tarea sube doce horas antes, sin otro aviso', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      service.items = [
        {
          'kind': 'task',
          'key': 'task:1',
          'group': 'calm',
          'task': {'id': '1', 'title': 'Llamar', 'due': '2026-12-17T01:34:15Z'},
        }
      ];
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
      )..watch();
      time.elapse(const Duration(minutes: 2, seconds: 14));
      expect(service.loads, 1);
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('los minutos del cierre se dibujan sin RPC y la red es larga', () {
    fakeAsync((time) {
      final now = time.getClock(DateTime.utc(2026, 12, 16, 21, 31)).now;
      final activity = AppActivity(now: now);
      var paints = 0;
      final today = AgentTodayController(
        service: service,
        activity: activity,
        now: now,
      )
        ..addListener(() => paints++)
        ..attach();
      for (var i = 0; i < 14; i++) {
        time.elapse(const Duration(minutes: 1));
        activity.noteInput(pressed: true);
      }
      expect(paints, 15);
      expect(service.loads, 1);
      time.elapse(const Duration(minutes: 1));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('un aviso durante la lectura deja una sola sucesora', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      service.holdLoad = gate;
      final today = AgentTodayController(service: service)..watch();
      time.flushMicrotasks();
      today.refreshSoon();
      time.elapse(const Duration(seconds: 2));
      expect(service.loads, 1);
      service.holdLoad = null;
      gate.complete();
      time.flushMicrotasks();
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('oculta no lee y al volver recupera el aviso incluso sin lista', () {
    fakeAsync((time) {
      final binding = WidgetsBinding.instance;
      final now = time.getClock(FakeAgentTodayService.now).now;
      final today = AgentTodayController(
        service: service,
        activity: AppActivity(now: now),
        now: now,
      )..watch();
      time.flushMicrotasks();
      today.refreshSoon();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      time.elapse(const Duration(seconds: 2));
      expect(service.loads, 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      time.flushMicrotasks();
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('un cambio de cuenta cancela los avisos y descarta la lectura vieja',
      () {
    fakeAsync((time) {
      const a = ErpAuthorityScopeKey(userId: 'a', tenantId: 't1');
      const b = ErpAuthorityScopeKey(userId: 'b', tenantId: 't2');
      final session = ValueNotifier<ErpAuthorityScopeKey?>(a);
      final streams = {
        a: StreamController<AgentTodaySignal>.broadcast(),
        b: StreamController<AgentTodaySignal>.broadcast()
      };
      final gate = Completer<void>();
      service.holdLoad = gate;
      final today = AgentTodayController(
        service: service,
        scope: () => session.value,
        now: time.getClock(FakeAgentTodayService.now).now,
        remoteJitter: () => Duration.zero,
        scopeChanges: session,
        changes: (key) => streams[key]!.stream,
      )
        ..watch()
        ..attach();
      time.flushMicrotasks();
      expect(streams[a]!.hasListener, isTrue);
      session.value = b;
      time.flushMicrotasks();
      expect(streams[a]!.hasListener, isFalse);
      expect(streams[b]!.hasListener, isTrue);
      service.holdLoad = null;
      gate.complete();
      time.flushMicrotasks();
      expect(service.loads, 2);
      expect(today.reads, 1);
      today.detach();
      streams[b]!.add(AgentTodaySignal.regular);
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 3);
      session.value = null;
      time.flushMicrotasks();
      expect(today.today, isNull);
      expect(streams[b]!.hasListener, isFalse);
      session.value = a;
      time.flushMicrotasks();
      expect(service.loads, 4);
      streams[a]!.add(AgentTodaySignal.regular);
      time.flushMicrotasks();
      today.unwatch();
      expect(streams[a]!.hasListener, isFalse);
      time.elapse(const Duration(hours: 1));
      expect(service.loads, 4);
      today.dispose();
      session.dispose();
    });
  });

  test('una decisión de Conciliación relee el número de Hoy', () {
    fakeAsync((time) {
      final today = AgentTodayController(service: service)..watch();
      time.flushMicrotasks();
      final bank = BankReviewClient(rpc: (_, __) async => {'ok': true});
      unawaited(bank.undo('fila'));
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('los avisos de caja se juntan aunque sólo se vea el número', () {
    fakeAsync((time) {
      final today = AgentTodayController(service: service)..watch();
      time.flushMicrotasks();
      CashCountService.changes.value++;
      time.elapse(const Duration(milliseconds: 500));
      CashCountService.changes.value++;
      time.elapse(const Duration(milliseconds: 800));
      expect(service.loads, 1);
      time.elapse(const Duration(milliseconds: 100));
      expect(service.loads, 2);
      today.dispose();
    });
  });

  test('nunca muestra lo de otra cuenta', () async {
    var user = 'u1';
    final today = AgentTodayController(
      service: service,
      scope: () => ErpAuthorityScopeKey.from(userId: user, tenantId: 't1'),
    );
    await today.refresh();
    expect(today.today, isNotNull);
    user = 'u2';
    expect(today.today, isNull);
    expect(today.urgentCount, 0);
    today.dispose();
  });

  test('una lectura que partió antes no devuelve lo que se acaba de sacar',
      () async {
    final today = AgentTodayController(service: service);
    await today.refresh();
    final item = today.today!.items.first;
    service.holdLoad = Completer<void>();
    final reading = today.refresh(quiet: true);
    await today.mark(item, AgentTodayDecision.later);
    expect(today.today!.items.map((i) => i.key), isNot(contains(item.key)));
    service.holdLoad!.complete();
    service.holdLoad = null;
    await reading;
    expect(today.today!.items.map((i) => i.key), isNot(contains(item.key)));
    expect(service.marks, ['later ask:a1']);
    today.dispose();
  });

  test('si no se guardó, la fila vuelve', () async {
    final today = AgentTodayController(service: service);
    await today.refresh();
    service.markError = StateError('sin red');
    final error = await today.mark(
        today.today!.items.first, AgentTodayDecision.dismissed);
    expect(error, isNotNull);
    expect(today.today!.items.first.key, 'ask:a1');
    today.dispose();
  });

  test('dejar para después una tarjeta se lleva todo lo de ese trabajo',
      () async {
    final today = AgentTodayController(service: service);
    await today.refresh();
    final keys = [for (final item in today.today!.items.take(2)) item.key];
    expect(keys.length, 2);
    final error = await today.markAll(
        today.today!.items.take(2).toList(), AgentTodayDecision.later);
    expect(error, isNull);
    expect(service.marks, [for (final key in keys) 'later $key']);
    expect(today.today!.items.map((item) => item.key),
        isNot(anyOf(contains(keys.first), contains(keys.last))));
    today.dispose();
  });

  test('una lectura que falla no borra la lista', () async {
    final today = AgentTodayController(service: service);
    service.loadError = StateError('sin red');
    await today.refresh();
    expect(today.today, isNull);
    expect(today.loadError, isNotNull);
    service.loadError = null;
    await today.refresh();
    expect(today.loadError, isNull);
    service.loadError = StateError('sin red');
    await today.refresh(quiet: true);
    expect(today.today, isNotNull);
    expect(today.loadError, isNull);
    today.dispose();
  });

  test('una fila corre una acción a la vez', () async {
    final today = AgentTodayController(service: service);
    await today.refresh();
    final item = today.today!.items.first;
    final gate = Completer<void>();
    var runs = 0;
    final first = today.run(item, () async {
      runs++;
      await gate.future;
    });
    expect(today.isBusy(item.key), isTrue);
    await today.run(item, () async => runs++);
    expect(runs, 1);
    gate.complete();
    await first;
    expect(today.isBusy(item.key), isFalse);
    today.dispose();
  });

  QuickReviewTask review(String id) => QuickReviewTask(
        jobId: 'job',
        jobBikeId: id,
        bikeName: 'Bici $id',
        missing: 3,
        total: 3,
        arrivedAt: FakeAgentTodayService.now,
      );

  test('las revisiones se leen con la lista y no demoran lo urgente', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final today = AgentTodayController(
        service: service,
        now: now,
        activity: AppActivity(now: now),
      )..watch();
      time.flushMicrotasks();
      expect(service.reviewLoads, 0);
      final count = today.urgentCount;
      service.reviews = [review('a')];
      service.holdReviews = Completer<void>();
      today.attach();
      time.flushMicrotasks();
      expect(service.loads, 1);
      expect(service.reviewLoads, 1);
      expect(today.today, isNotNull);
      expect(today.urgentCount, count);
      service.reviews = [review('b')];
      QuickReviewService.changes.value++;
      QuickReviewService.changes.value++;
      time.elapse(const Duration(seconds: 1));
      expect(service.loads, 2);
      expect(service.reviewLoads, 1);
      service.holdReviews!.complete();
      service.holdReviews = null;
      time.flushMicrotasks();
      expect(service.reviewLoads, 2);
      expect(today.reviews.single.jobBikeId, 'b');
      today.detach();
      time.elapse(const Duration(minutes: 1));
      expect(service.reviewLoads, 2);
      expect(today.reviews, isEmpty);
      today.dispose();
    });
  });

  test('una sesión nueva no muestra revisiones de otra que sigue leyendo', () {
    fakeAsync((time) {
      final now = time.getClock(FakeAgentTodayService.now).now;
      final session = ValueNotifier(shop);
      service.reviews = [review('anterior')];
      service.holdReviews = Completer<void>();
      final today = AgentTodayController(
        service: service,
        now: now,
        activity: AppActivity(now: now),
        scope: () => session.value,
        scopeChanges: session,
      )..attach();
      time.flushMicrotasks();
      session.value =
          const ErpAuthorityScopeKey(userId: 'nueva', tenantId: 'otro');
      service.reviews = [review('nueva')];
      time.flushMicrotasks();
      expect(today.reviews, isEmpty);
      service.holdReviews!.complete();
      service.holdReviews = null;
      time.flushMicrotasks();
      expect(today.reviews.single.jobBikeId, 'nueva');
      session.value = shop;
      expect(today.reviews, isEmpty);
      today.dispose();
      session.dispose();
    });
  });

  test('dos toques en Revisar abren sólo una vez la misma bici', () async {
    final today = AgentTodayController(service: service);
    final page = Completer<void>();
    var calls = 0;
    Future<void> open() {
      calls++;
      return page.future;
    }

    final first = today.openReview('a', open);
    await today.openReview('a', open);
    expect(calls, 1);
    expect(today.isBusy('a'), isTrue);
    page.complete();
    await first;
    expect(today.isBusy('a'), isFalse);
    today.dispose();
  });

  test('saluda a quien marcó la entrada, por su nombre', () {
    final today = AgentTodayController(service: service)
      ..welcome('Elena Vidal');
    expect(today.welcomeName, 'Elena');
    today.dispose();
  });
}
