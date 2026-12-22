import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_type_review_action.dart';
import 'package:vinabike_erp/modules/crm/pages/customer_bike_directory_page.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  final bike = Bike(
      tenantId: 't',
      customerId: 'c',
      id: 'b1',
      brand: 'Prueba',
      model: 'Calle',
      bikeType: BikeType.mountainHardtail);
  final row = BikeDirectoryEntry(
      bike: bike,
      owner: null,
      latestJob: null,
      workshopJob: null,
      visits: 0,
      lastVisitAt: null,
      typeReviewReason: 'Falta versión');
  Widget app(Widget body, Brightness brightness) => MaterialApp(
      theme: AppTheme.resolve(
              preset: AppearancePresets.all.first, brightness: brightness)
          .copyWith(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
      home: Scaffold(body: body));
  for (final width in [320.0, 768.0, 960.0, 1420.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'Confirmar en lista a $width · $brightness no abre la ficha ni duplica el guardado',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final saved = <BikeType>[];
        final pending = Completer<void>();
        var opened = 0;
        await tester.pumpWidget(app(
            BikeDirectoryResults(
                rows: [row],
                today: DateTime(2026),
                workshop: false,
                table: width >= 960,
                board: false,
                showGroups: false,
                filtering: true,
                loading: false,
                onOpen: (_) => opened++,
                onOwner: (_) {},
                onRefresh: () async {},
                onClear: () {},
                selection: 'review',
                onConfirm: (seen, type) async {
                  expect(seen, same(bike));
                  saved.add(type);
                  await pending.future;
                }),
            brightness));
        await tester.pump();
        expect(find.text('Tipo por revisar'), findsOneWidget);
        final button = find.byKey(const ValueKey('bike-type-confirm-b1'));
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
        await tester.tap(button);
        await tester.pump();
        await tester.tap(button);
        pending.complete();
        await tester.pumpAndSettle();
        expect(saved, [BikeType.mountainHardtail]);
        expect(opened, 0);
        await tester.tap(find.text('Tipo por revisar'));
        await tester.pumpAndSettle();
        expect(opened, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('Ficha muestra la razón y permite confirmar o corregir el tipo',
      (tester) async {
    final saved = <BikeType>[];
    await tester.pumpWidget(app(
        SizedBox(
            width: 252,
            child: BikeTypeReviewAction(
                bike: bike,
                reason: 'Falta versión',
                detail: true,
                onConfirm: (_, type) async {
                  saved.add(type);
                })),
        Brightness.dark));
    expect(find.text('Falta versión'), findsOneWidget);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('bike-type-confirm-b1')))
            .height,
        greaterThanOrEqualTo(48));
    await tester.tap(find.text('Confirmar MTB hardtail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();
    expect(find.text('Fixie'), findsOneWidget);
    await tester.ensureVisible(find.text('Infantil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Infantil'));
    await tester.pumpAndSettle();
    expect(saved, [BikeType.mountainHardtail, BikeType.child]);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Si falla el guardado la marca queda visible', (tester) async {
    await tester.pumpWidget(app(
        BikeTypeReviewAction(
            bike: bike,
            reason: 'Falta versión',
            detail: true,
            onConfirm: (_, type) async {
              throw StateError('Cambió la bici');
            }),
        Brightness.light));
    await tester.tap(find.text('Confirmar MTB hardtail'));
    await tester.pumpAndSettle();
    expect(find.text('Tipo por revisar'), findsOneWidget);
    expect(find.textContaining('Confirmación pendiente'), findsOneWidget);
  });
}
