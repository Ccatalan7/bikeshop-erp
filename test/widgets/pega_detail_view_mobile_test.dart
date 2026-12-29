import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/pega_detail_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';

void main() {
  testWidgets(
    'mobile detail exposes canonical workshop actions without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(384, 824);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var canonicalStatusPresses = 0;
      var legacyStatusChanges = 0;
      var itemsPresses = 0;
      var invoicePresses = 0;
      var paymentPresses = 0;
      var bikePresses = 0;
      var customerPresses = 0;

      final job = MechanicJob(
        id: 'job-mobile',
        tenantId: 'tenant-1',
        customerId: 'customer-1',
        bikeId: 'bike-1',
        jobNumber: 'PG-MOBILE',
        arrivalDate: DateTime(2026, 7, 25),
        clientRequest: 'Revisión general',
        totalCost: 90000,
      );

      await tester.pumpWidget(
        MaterialApp(
          // El detalle usa los roles del tema (los tiempos del trabajo).
          theme: AppTheme.resolve(
            preset: AppearancePresets.pacific,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: PegaDetailView(
              job: job,
              onClose: () {},
              onEdit: () {},
              onStatusChange: (_) => legacyStatusChanges++,
              onStatusPressed: () => canonicalStatusPresses++,
              onProductsAndServicesPressed: () => itemsPresses++,
              onInvoicePressed: () => invoicePresses++,
              onPaymentPressed: () => paymentPresses++,
              onBikePressed: () => bikePresses++,
              onCustomerPressed: () => customerPresses++,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('workshop-detail-quick-actions-scroll')),
        findsOneWidget,
      );

      final actionExpectations = <String, void Function()>{
        'workshop-detail-action-status': () {
          expect(canonicalStatusPresses, 1);
          expect(legacyStatusChanges, 0);
        },
        'workshop-detail-action-items': () => expect(itemsPresses, 1),
        'workshop-detail-action-invoice': () => expect(invoicePresses, 1),
        'workshop-detail-action-payment': () => expect(paymentPresses, 1),
        'workshop-detail-action-bike': () => expect(bikePresses, 1),
        'workshop-detail-action-customer': () => expect(customerPresses, 1),
      };

      for (final entry in actionExpectations.entries) {
        final finder = find.byKey(ValueKey(entry.key));
        expect(finder, findsOneWidget);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
        entry.value();
      }

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cada dato dice quién lo cambió, y se vuelve a leer si cambia',
      (tester) async {
    tester.view.physicalSize = const Size(384, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final service = FakeChangeHistoryService(changes: {
      'job-mobile': changesFrom([
        changeMap('deadline', now.subtract(const Duration(minutes: 5)),
            before: '2026-07-28T21:00:00Z',
            after: '2026-07-30T21:00:00Z',
            quote: '¿para el jueves?',
            actor: claudeReadTheChat),
        changeMap('diagnosis', now.subtract(const Duration(hours: 30)),
            after: 'Cadena estirada', actor: personActor('Beto Ejemplo')),
      ]),
    });
    FakeChangeHistoryService.use(service, addTearDown);
    MechanicJob job(DateTime updatedAt) => MechanicJob(
          id: 'job-mobile',
          tenantId: 'tenant-1',
          customerId: 'customer-1',
          jobNumber: 'PG-MOBILE',
          arrivalDate: DateTime(2026, 7, 25),
          deliveryDeadline: DateTime(2027, 7, 30, 17),
          diagnosis: 'Cadena estirada',
          createdAt: updatedAt,
          updatedAt: updatedAt,
        );
    Widget screen(DateTime updatedAt) => MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.pacific,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: PegaDetailView(
              job: job(updatedAt),
              onClose: () {},
              onEdit: () {},
              onStatusChange: (_) {},
            ),
          ),
        );
    await tester.pumpWidget(screen(DateTime(2026, 7, 26)));
    await tester.pump();

    Finder mark(String slot) => find.byWidgetPredicate(
        (widget) => widget is ChangeMark && widget.slot == slot);
    expect(
      find.descendant(of: mark('deadline'), matching: find.text('IA')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mark('diagnosis'), matching: find.text('B')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mark('priority'), matching: find.byType(ChangeSign)),
      findsNothing,
      reason: 'lo que nunca cambió no lleva marca',
    );

    await tester.tap(mark('deadline'));
    await tester.pumpAndSettle();
    expect(find.text('Leyó el chat'), findsOneWidget);
    expect(find.text('«¿para el jueves?»'), findsOneWidget);
    await tester.tapAt(const Offset(190, 20));
    await tester.pumpAndSettle();

    expect(service.asked, hasLength(1));
    await tester.pumpWidget(screen(DateTime(2026, 7, 27)));
    await tester.pump();
    expect(service.asked, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
