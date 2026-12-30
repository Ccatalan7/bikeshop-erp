import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/shared/home/answer_order.dart';
import 'package:vinabike_erp/shared/home/home_deliveries.dart';
import 'package:vinabike_erp/shared/home/home_operations_controller.dart';
import 'package:vinabike_erp/shared/models/strategic_dashboard_metrics.dart';

void main() {
  test('se muestra la primera que llega y nunca una más vieja', () {
    final order = AnswerOrder();
    final first = order.ask(), second = order.ask(), third = order.ask();
    expect(order.show(second), isTrue, reason: 'aunque falte la tercera');
    expect(order.show(first), isFalse);
    expect(order.isLast(second), isFalse);
    expect(order.show(third), isTrue);
    expect(order.isLast(third), isTrue);
  });

  test('de otro taller no se muestra ninguna de las que venían', () {
    final order = AnswerOrder();
    final before = order.ask();
    order.drop();
    final after = order.ask();
    expect(order.show(before), isFalse);
    expect(order.show(after), isTrue);
  });

  group('Taller y Productos', () {
    late FinancialProjectionRefreshCoordinator coordinator;
    late List<Completer<StrategicDashboardMetrics>> asked;
    late HomeOperationsController controller;

    setUp(() {
      coordinator =
          FinancialProjectionRefreshCoordinator(coalesceWindow: Duration.zero);
      asked = [];
      controller = HomeOperationsController(
        loadMetrics: (_) {
          asked.add(Completer());
          return asked.last.future;
        },
        loadDeliveries: (today) async =>
            HomeDeliveries(today: today, byDay: const {}),
        today: () => DateTime(2026, 12, 30),
        coordinator: coordinator,
      );
    });
    tearDown(() {
      controller.dispose();
      coordinator.dispose();
    });

    StrategicDashboardMetrics days(int count) =>
        StrategicDashboardMetrics.fromJson({
          'period': {'days': count},
        });

    test('una relectura no bota la respuesta que viene en camino', () async {
      controller.ensureLoaded();
      coordinator.recordCommitted(const FinancialProjectionChange(
        kind: FinancialProjectionChangeKind.revalidation,
        origin: FinancialProjectionChangeOrigin.remoteRealtime,
      ));
      await pumpEventQueue();
      expect(asked, hasLength(2));

      asked.first.complete(days(30));
      await pumpEventQueue();
      expect(controller.metrics?.period.days, 30);
      expect(controller.loading, isTrue, reason: 'viene otra');

      asked.last.complete(days(31));
      await pumpEventQueue();
      expect(controller.metrics?.period.days, 31);
      expect(controller.loading, isFalse);
    });

    test('lo que venía del taller anterior no aparece en el nuevo', () async {
      controller.ensureLoaded();
      await coordinator.synchronizeTenant('taller-b');
      await pumpEventQueue();
      asked.first.complete(days(30));
      await pumpEventQueue();
      expect(controller.metrics, isNull);
      asked.last.complete(days(31));
      await pumpEventQueue();
      expect(controller.metrics?.period.days, 31);
    });
  });
}
