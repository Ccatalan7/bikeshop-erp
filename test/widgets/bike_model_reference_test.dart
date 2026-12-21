import 'dart:io';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_portrait.dart';

import 'package:vinabike_erp/modules/bikeshop/services/bike_directory_entries.dart';
import 'package:vinabike_erp/modules/crm/pages/customer_bike_directory_page.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_silhouette.dart';

void main() {
  testWidgets('fixie sin modelo muestra la silueta de fixie y no una MTB',
      (tester) async {
    for (final code in ['fixie', 'child']) {
      final bike = Bike.fromJson(
          {'bike_type': code, 'tenant_id': 't', 'customer_id': 'c'});
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: BikePortrait(bike: bike))));
      expect(find.image(AssetImage('assets/images/bike_profile_$code.webp')),
          findsOneWidget);
    }
  });

  testWidgets('una hardtail sin modelo no lleva amortiguador trasero',
      (tester) async {
    for (final (type, asset) in [
      (BikeType.mountainHardtail, 'hardtail'),
      (BikeType.mountain, 'mtb'),
      (BikeType.other, 'neutral'),
      (null, 'neutral'),
      (BikeType.bmx, 'bmx'),
      (BikeType.folding, 'folding'),
      (BikeType.electric, 'electric'),
      (BikeType.hybrid, 'hybrid'),
      (BikeType.cruiser, 'cruiser'),
      (BikeType.gravel, 'gravel'),
      (BikeType.road, 'road'),
      (BikeType.paseo, 'city')
    ]) {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(
              preset: AppearancePresets.all.first,
              brightness: Brightness.light),
          home: Scaffold(
              body: SizedBox(
                  width: 180,
                  height: 120,
                  child: BikeSilhouette(bikeType: type)))));
      expect(find.image(AssetImage('assets/images/bike_profile_$asset.webp')),
          findsOneWidget);
    }
  });

  for (final width in [336.0, 760.0, 1000.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'directorio $width $brightness abre la bici y conserva la última fila',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 690));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final rows = List.generate(
            105,
            (i) => BikeDirectoryEntry(
                bike: Bike(
                    id: 'b$i',
                    tenantId: 'tenant',
                    customerId: 'dueño',
                    brand: 'Marca de bicicleta',
                    model: 'Modelo de bicicleta $i',
                    bikeType: BikeType.mountainHardtail,
                    color: 'Negro con letras celestes'),
                owner: null,
                latestJob: null,
                workshopJob: null,
                visits: 0,
                lastVisitAt: null));
        Bike? selected;
        await tester.pumpWidget(MaterialApp(
            theme: AppTheme.resolve(
                preset: AppearancePresets.all.first, brightness: brightness),
            home: Scaffold(
                body: BikeDirectoryResults(
                    rows: rows,
                    today: DateTime(2026, 12, 21),
                    workshop: false,
                    table: width >= 960,
                    board: false,
                    showGroups: false,
                    filtering: false,
                    loading: false,
                    onOpen: (bike) => selected = bike,
                    onOwner: (_) {},
                    onClear: () {},
                    onRefresh: () async {},
                    selection: 'all'))));
        await tester.pump();
        expect(tester.takeException(), isNull);
        final first = find.byKey(const ValueKey('bike-row-b0'));
        final last = find.byKey(const ValueKey('bike-row-b104'));
        expect(tester.getSize(first).height, greaterThanOrEqualTo(48));
        expect(last, findsNothing);
        await tester.tap(first);
        expect(selected, same(rows.first.bike));
        await tester.scrollUntilVisible(last, 590, maxScrolls: 55);
        await tester.pump();
        await tester.tap(last);
        expect(selected, same(rows.last.bike));
        expect(tester.takeException(), isNull);
      });
    }
  }
  test('todas las vistas comparten la referencia y conservan el retorno', () {
    final directory =
        File('lib/modules/crm/pages/customer_bike_directory_page.dart')
            .readAsStringSync();
    final panel = File('lib/modules/bikeshop/widgets/bike_record_panel.dart')
        .readAsStringSync();
    final page = File('lib/modules/bikeshop/pages/bike_record_page.dart')
        .readAsStringSync();
    final brands = File('lib/modules/bikeshop/pages/bike_brands_page.dart')
        .readAsStringSync();
    for (final source in [directory, panel]) {
      expect(source.contains('BikePortrait('), isTrue);
      expect(source.contains('BikeSilhouette('), isFalse);
    }
    expect(directory, isNot(contains('found.take(')));
    expect(directory, contains("context.push('/taller/bicicletas/"));
    expect(page, contains('ReturnNavigation.close('));
    expect(brands, contains('BikeModelImageEditor('));
  });
}
