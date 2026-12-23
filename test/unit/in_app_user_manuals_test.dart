import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const websiteAsset = 'assets/manuals/manual_sitio_web_ventas_online.pdf';

  test('the website manual is a bundled PDF generated from its source', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/manuals/'));

    final file = File(websiteAsset);
    expect(file.existsSync(), isTrue, reason: 'it must ship with the ERP');
    expect(file.lengthSync(), greaterThan(10 * 1024));
    expect(ascii.decode(file.readAsBytesSync().take(4).toList()), '%PDF');

    final generator =
        File('scripts/generate_user_manual_pdfs.py').readAsStringSync();
    expect(generator, contains('WEBSITE_ONLINE_SALES_USER_GUIDE.md'));
  });

  test('the site opens its manual inside, and the jobs table its guide', () {
    final viewer = File(
      'lib/shared/widgets/asset_pdf_preview_dialog.dart',
    ).readAsStringSync();
    final jobs = File(
      'lib/modules/bikeshop/pages/pegas_table_page.dart',
    ).readAsStringSync();
    final website = File(
      'lib/modules/website/pages/website_management_page.dart',
    ).readAsStringSync();

    expect(viewer, contains('rootBundle.load(widget.assetPath)'));
    expect(viewer, contains('PdfPreview('));
    expect(viewer, contains('allowPrinting: false'));
    expect(viewer, contains('allowSharing: false'));

    // Al lado de «Nuevo trabajo», y en el teléfono al final de Filtros.
    expect(jobs, contains('const AppGuideButton('));
    expect(jobs, contains('AppGuideTile('));
    expect('AppGuide.bikeIntake'.allMatches(jobs), hasLength(2));
    expect(jobs, isNot(contains('Manual de uso')));
    expect(website, contains(websiteAsset));
    expect(website, contains("tooltip: 'Manual de sitio web y ventas'"));
  });

  test('the website manual covers the user-facing flows', () {
    final website = File(
      'docs/user-guides/WEBSITE_ONLINE_SALES_USER_GUIDE.md',
    ).readAsStringSync();

    expect(website, contains('```flow'));
    expect(website, contains('Mercado Pago'));
    expect(website, contains('Correcciones y excepciones'));
    expect(website, contains('Emails y documentos'));
    expect(website, contains('Google Merchant'));
    expect(website, contains('sin descontar stock'));
    expect(website, contains('seguimiento no generan una reserva física'));
    expect(website, contains('no es boleta ni factura'));
    expect(website, contains('el ERP actual no la emite'));
    expect(website, contains('no ofrece una acción de sustitución'));
    expect(website, contains('**Listo para retiro**, seguido de'));
    expect(website, contains('**Enviado**, seguido de'));
  });

  test('canonical registries keep the in-product documentation contract', () {
    final surfaces = File(
      'docs/architecture/canonical-ui-surfaces.md',
    ).readAsStringSync();
    final workshop = File(
      'docs/architecture/trabajos-del-taller.md',
    ).readAsStringSync();

    expect(surfaces, contains('company_settings.guide_bike_intake'));
    expect(surfaces, contains('site-and-online-sales manual'));
    expect(workshop, contains('### La guía de ingreso'));
  });
}
