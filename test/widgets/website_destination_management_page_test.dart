import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_destination.dart';
import 'package:vinabike_erp/modules/website/pages/website_destination_management_page.dart';
import 'package:vinabike_erp/modules/website/services/website_destination_audit_service.dart';

import '../support/site_admin_host.dart';

const _empty = WebsiteDestinationAuditItem(
  href: '/productos?category=cat-1',
  kind: WebsiteDestinationKind.category,
  title: 'Componentes > Transmisión',
  health: WebsiteDestinationHealth.warning,
  message: 'Sin productos en la tienda',
  owner: WebsiteDestinationOwner.catalogCategories,
  usageCount: 2,
  pageNames: ['Inicio'],
  sourceLabels: ['carousel · slides[0].ctaLink'],
  navigationLocations: [],
);

const _right = WebsiteDestinationAuditItem(
  href: '/contacto',
  kind: WebsiteDestinationKind.system,
  title: 'Contacto',
  health: WebsiteDestinationHealth.ready,
  message: '',
  owner: WebsiteDestinationOwner.none,
  usageCount: 1,
  pageNames: [],
  sourceLabels: [],
  navigationLocations: ['Encabezado'],
);

void main() {
  var opened = <String>[];

  Future<void> show(
    WidgetTester tester, {
    required Size size,
    List<WebsiteDestinationAuditItem> items = const [_right, _empty],
  }) async {
    opened = <String>[];
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      siteAdminHost(
        WebsiteDestinationManagementPage(
          embedded: true,
          loadAudit: () async => WebsiteDestinationAudit(items: items),
          onOpenCatalogCategories: () => opened.add('categorías'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('what is wrong comes first, with where it is put in order',
      (tester) async {
    await show(tester, size: const Size(1280, 800));

    expect(find.text('Enlaces'), findsOneWidget);
    expect(find.text('1 por revisar'), findsOneWidget);
    expect(find.text('Componentes > Transmisión'), findsOneWidget);
    expect(find.text('Sin productos en la tienda'), findsOneWidget);
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Contacto'), findsNothing);
    await tester.tap(find.text('Catálogo'));
    expect(opened, ['categorías']);

    await tester.tap(find.text('Todos 2'));
    await tester.pumpAndSettle();
    expect(find.text('Contacto'), findsOneWidget);
    expect(find.text('Encabezado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with nothing wrong the whole list is there, and says so',
      (tester) async {
    await show(tester, size: const Size(1280, 800), items: const [_right]);

    expect(find.text('1 en orden'), findsOneWidget);
    expect(find.text('Contacto'), findsOneWidget);
    expect(find.textContaining('por revisar'), findsNothing);
  });

  testWidgets('it fits a phone', (tester) async {
    await show(tester, size: const Size(390, 844));

    expect(find.text('1 por revisar'), findsOneWidget);
    expect(find.text('Componentes > Transmisión'), findsOneWidget);
    expect(find.text('Sin productos en la tienda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
