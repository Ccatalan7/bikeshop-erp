import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/models/website_page_models.dart';
import 'package:vinabike_erp/modules/website/pages/navigation_management_page.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/site_admin_host.dart';
import '../support/website_admin_fakes.dart';

WebsiteNavigation _link(
  String id, {
  int order = 0,
  String? parent,
  List<WebsiteNavigation> children = const [],
  MenuLocation location = MenuLocation.header,
}) =>
    WebsiteNavigation(
      id: id,
      tenantId: websiteAdminTenantId,
      menuLocation: location,
      label: id.toUpperCase(),
      linkType: NavLinkType.external,
      linkValue: 'https://$id.test',
      orderIndex: order,
      parentId: parent,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      children: children,
    );

class _Menus extends OfflineWebsiteService {
  _Menus(super.tenants);

  final moves = <(List<String>, String?, int)>[];

  @override
  Future<void> loadNavigation() async {}

  @override
  List<WebsiteNavigation> get headerNavigation => [
        _link('a'),
        _link(
          'b',
          order: 1,
          children: [
            _link('b1', parent: 'b'),
            _link('b2', order: 1, parent: 'b'),
          ],
        ),
        _link('c', order: 2),
      ];

  @override
  List<WebsiteNavigation> get footerNavigation => [
        _link(
          'x',
          location: MenuLocation.footer,
          children: [_link('x1', parent: 'x', location: MenuLocation.footer)],
        ),
        _link('y', order: 1, location: MenuLocation.footer),
      ];

  @override
  Future<void> moveNavigation(
    List<String> ids, {
    required String? parentId,
    required int index,
  }) async =>
      moves.add((ids, parentId, index));
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  late _Menus service;

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1400, 900),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tenants = FakeWebsiteTenants();
    service = _Menus(tenants);
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WebsiteService>.value(value: service),
          ChangeNotifierProvider<TenantService>.value(value: tenants),
        ],
        child: siteAdminHost(const NavigationManagementPage(embedded: true)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect row(WidgetTester tester, String id) =>
      tester.getRect(find.byKey(ValueKey<String>('navigation-entry-$id')));

  /// Drags [id] by its handle to [at] (0 the top of [over], 1 its foot).
  Future<void> drag(
    WidgetTester tester,
    String id,
    String over,
    double at,
  ) async {
    final handle = find.descendant(
      of: find.byKey(ValueKey<String>('navigation-entry-$id')),
      matching: find.byIcon(Icons.drag_indicator_rounded),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(8, 8));
    await tester.pump();
    final target = row(tester, over);
    await gesture.moveTo(
      Offset(target.left + 200, target.top + target.height * at),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('it goes after the one it is left under', (tester) async {
    await show(tester);
    await drag(tester, 'a', 'c', .9);
    // Without itself, «B» and «C» come before it.
    expect(service.moves.single.$1, ['a']);
    expect(service.moves.single.$2, isNull);
    expect(service.moves.single.$3, 2);
  });

  testWidgets('it goes before the one it is left over', (tester) async {
    await show(tester);
    await drag(tester, 'c', 'a', .1);
    expect(service.moves.single.$2, isNull);
    expect(service.moves.single.$3, 0);
  });

  testWidgets('it goes inside the one it is left on, after what it holds',
      (tester) async {
    await show(tester);
    await drag(tester, 'a', 'b', .5);
    expect(service.moves.single.$1, ['a']);
    expect(service.moves.single.$2, 'b');
    expect(service.moves.single.$3, 2);
  });

  testWidgets('nothing goes inside itself', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Expandir B'));
    await tester.pumpAndSettle();
    await drag(tester, 'b', 'b1', .5);
    expect(service.moves, isEmpty);
    // What it holds comes out of it.
    await drag(tester, 'b2', 'a', .1);
    expect(service.moves.single.$1, ['b2']);
    expect(service.moves.single.$2, isNull);
    expect(service.moves.single.$3, 0);
  });

  testWidgets('the footer is two levels, and one with entries stays above',
      (tester) async {
    await show(tester);
    await tester.tap(find.text('Pie de página'));
    await tester.pumpAndSettle();
    await drag(tester, 'x', 'y', .5);
    // Beside it, not inside: what it holds would be a third level.
    expect(service.moves.single.$2, isNull);
  });

  testWidgets('on a phone it is held to be moved, and it all fits',
      (tester) async {
    await show(tester, size: const Size(390, 844));
    expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
    final gesture = await tester.startGesture(row(tester, 'a').center);
    await tester.pump(const Duration(milliseconds: 700));
    final target = row(tester, 'c');
    await gesture.moveTo(Offset(target.center.dx, target.bottom - 4));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(service.moves.single.$1, ['a']);
    expect(service.moves.single.$3, 2);
    expect(tester.takeException(), isNull);
  });
}
