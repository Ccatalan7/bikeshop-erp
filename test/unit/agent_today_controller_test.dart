import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/fake_agent_today_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAgentTodayService service;
  setUp(() => service = FakeAgentTodayService());

  test('se lee cada minuto a la vista, cada cinco con sólo el ícono', () {
    fakeAsync((time) {
      final today = AgentTodayController(service: service)..watch();
      time.flushMicrotasks();
      expect(service.loads, 1);
      expect(today.urgentCount, 2);
      time.elapse(const Duration(minutes: 4));
      expect(service.loads, 1, reason: 'sólo el ícono');
      time.elapse(const Duration(minutes: 1));
      expect(service.loads, 2);

      today.attach();
      time.flushMicrotasks();
      final opened = service.loads;
      time.elapse(const Duration(minutes: 3));
      expect(service.loads, opened + 3, reason: 'la lista a la vista');

      today
        ..detach()
        ..unwatch();
      final closed = service.loads;
      time.elapse(const Duration(hours: 1));
      expect(service.loads, closed, reason: 'nadie la mira');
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

  test('saluda a quien marcó la entrada, por su nombre', () {
    final today = AgentTodayController(service: service)
      ..welcome('Elena Vidal');
    expect(today.welcomeName, 'Elena');
    today.dispose();
  });
}
