import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/pages/service_prices_page.dart';
import 'package:vinabike_erp/modules/inventory/services/service_prices_controller.dart';
import 'package:vinabike_erp/modules/inventory/widgets/service_price_controls.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_service_prices_service.dart';
import '../support/real_fonts.dart';

/// Inventario › Servicios › Precios.
void main() {
  setUpAll(loadRealFonts);

  late FakeServicePricesService service;
  late ServicePricesController controller;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    void Function(FakeServicePricesService service)? arrange,
    Widget? home,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = FakeServicePricesService();
    arrange?.call(service);
    controller = ServicePricesController(service: service);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: home ??
              ServicePricesPage(
                controller: controller,
                includeWorkspaceShell: false,
                clock: () => DateTime.utc(2026, 12, 16, 13, 32),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('service-price-$id'));
  Finder field(String id) => find.byKey(ValueKey('service-price-field-$id'));
  Finder goes(String id) => find.byKey(ValueKey('service-price-goes-$id'));
  final apply = find.byKey(const ValueKey('service-prices-apply'));

  Future<void> open(WidgetTester tester, String id) async {
    await tester.ensureVisible(row(id));
    await tester.tapAt(tester.getTopLeft(row(id)) + const Offset(60, 16));
    await tester.pumpAndSettle();
  }

  testWidgets('lo propuesto va arriba y se aprueba en un toque',
      (tester) async {
    await pump(tester);
    expect(find.text('Por aprobar'), findsOneWidget);
    expect(row('maza'), findsOneWidget);
    // Lo que no tiene propuesta queda cerrado, con su cuenta.
    expect(find.text('Sin propuesta'), findsOneWidget);
    expect(row('centrado'), findsNothing);
    expect(find.text('Cambiar 3 precios · +\$18.000 al mes'), findsOneWidget);

    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(service.commands.single,
        'apply maza:7000>11000 direccion:5000>9000 camara:2000>4000');
    expect(find.text('3 precios cambiados · +\$18.000 al mes'), findsOneWidget);
    // Sin nada por aprobar, la lista entera y ningún botón.
    expect(apply, findsNothing);
    expect(row('centrado'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands.last,
        'undo maza:11000>7000 direccion:9000>5000 camara:4000>2000');
    expect(find.text('Cambiar 3 precios · +\$18.000 al mes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se saca uno y se escribe otro precio', (tester) async {
    await pump(tester);
    await tester.tap(goes('direccion'));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar 2 precios · +\$14.000 al mes'), findsOneWidget);
    await tester.enterText(field('maza'), '10000');
    await tester.pumpAndSettle();
    expect(find.text('\$10.000'), findsOneWidget);
    expect(find.text('Cambiar 2 precios · +\$9.000 al mes'), findsOneWidget);
    // Borrar el precio lo saca: no hay nada que cambiar.
    await tester.enterText(field('maza'), '');
    await tester.pumpAndSettle();
    expect(find.text('Cambiar 1 precio'), findsOneWidget);
    expect(goes('maza'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un precio sin propuesta también se cambia', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Sin propuesta'));
    await tester.pumpAndSettle();
    await tester.enterText(field('centrado'), '12000');
    await tester.pumpAndSettle();
    expect(goes('centrado'), findsOneWidget);
    expect(find.text('Cambiar 4 precios · +\$24.000 al mes'), findsOneWidget);
  });

  testWidgets('abrir una fila dice por qué y dónde queda frente a otros',
      (tester) async {
    await pump(tester);
    await open(tester, 'maza');
    expect(find.text('La lista quedó atrás: se cobra más casi siempre'),
        findsOneWidget);
    expect(find.text('22 de 30 ventas sobre la lista'), findsOneWidget);
    expect(find.text('También en la tienda web'), findsOneWidget);
    // Del más barato al más caro, con los dos nuestros en su lugar.
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('Lista de hoy'), lessThan(y('Taller Uno')));
    expect(y('Taller Uno'), lessThan(y('Precio nuevo')));
    expect(y('Precio nuevo'), lessThan(y('Taller Dos')));

    await tester.tap(find.byTooltip('Quitar Taller Dos'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'remove maza-1');
    expect(find.text('Taller Dos'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'market Taller Dos|| maza:12000');
    expect(find.text('Taller Dos'), findsOneWidget);
  });

  testWidgets('«Queda igual» la saca, y se deshace', (tester) async {
    await pump(tester);
    await open(tester, 'maza');
    await tester.tap(find.byKey(const ValueKey('service-price-keep-maza')));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'keep maza');
    expect(find.text('Cambiar 2 precios · +\$4.000 al mes'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'keep maza undo');
    expect(find.text('Cambiar 3 precios · +\$18.000 al mes'), findsOneWidget);
  });

  testWidgets('si no se guardó lo dice y no pierde lo escrito', (tester) async {
    await pump(tester);
    await tester.enterText(field('maza'), '10000');
    service.writeError = StateError('sin red');
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('\$10.000'), findsOneWidget);

    service
      ..writeError = null
      ..services.first['price'] = 7500.0;
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('Un precio cambió recién'), findsOneWidget);
    // En su columna y, detrás de lo escrito, como guía del campo.
    expect(find.text('\$7.500'), findsWidgets);
  });

  testWidgets('los precios de otro taller se anotan de una vez',
      (tester) async {
    await pump(tester);
    await open(tester, 'direccion');
    await tester.tap(find.byKey(const ValueKey('service-price-ask-direccion')));
    await tester.pumpAndSettle();
    expect(find.text('Precios de otro taller'), findsOneWidget);
    final save = find.byKey(const ValueKey('service-market-save'));
    Finder price(String id) => find.byKey(ValueKey('service-market-price-$id'));
    // El servicio desde donde se abrió va primero.
    expect(tester.getTopLeft(price('direccion')).dy,
        lessThan(tester.getTopLeft(price('maza')).dy));

    await tester.enterText(price('direccion'), '13000');
    await tester.enterText(price('maza'), '12500');
    await tester.enterText(
        find.byKey(const ValueKey('service-market-url')), 'ejemplo');
    await tester.enterText(
        find.byKey(const ValueKey('service-market-source')), 'Taller Tres');
    await tester.pumpAndSettle();
    expect(find.text('Parte con https://'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.commands, isEmpty, reason: 'ese enlace no sirve');
    await tester.enterText(
        find.byKey(const ValueKey('service-market-url')), '');
    await tester.pumpAndSettle();
    expect(find.text('Guardar 2 precios'), findsOneWidget);

    // Volver no borra lo escrito.
    await tester.tap(find.byTooltip('Volver a los precios'));
    await tester.pumpAndSettle();
    expect(row('maza'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('service-prices-ask')));
    await tester.pumpAndSettle();
    expect(find.text('Taller Tres'), findsOneWidget);
    expect(find.text('\$13.000'), findsOneWidget);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.commands.single,
        'market Taller Tres|| direccion:13000 maza:12500');
    expect(row('maza'), findsOneWidget);
  });

  testWidgets('un taller ya anotado se elige y muestra lo que cobraba',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('service-prices-ask')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Taller Uno'));
    await tester.pumpAndSettle();
    final maza = tester.widget<ServicePriceField>(
        find.byKey(const ValueKey('service-market-price-maza')));
    expect(maza.hint, 10000);
  });

  testWidgets('quien no decide mira los precios, sin cambiarlos',
      (tester) async {
    await pump(tester, arrange: (service) => service.canDecide = false);
    expect(apply, findsNothing);
    expect(find.byType(ServicePriceField), findsNothing);
    expect(find.byType(ServicePriceSwitch), findsNothing);
    expect(find.text('Nuevo'), findsNothing);
    expect(find.text('\$11.000'), findsNothing,
        reason: 'un precio propuesto no es un precio');
    expect(row('centrado'), findsOneWidget, reason: 'la lista entera');
    await open(tester, 'maza');
    expect(find.text('Lista de hoy'), findsOneWidget);
    expect(find.text('Queda igual'), findsNothing);
    // Preguntar afuera sí puede.
    expect(find.text('Anotar otro'), findsOneWidget);
  });

  testWidgets('sin red lo dice, y lo que ya se leyó queda', (tester) async {
    await pump(tester,
        arrange: (service) => service.loadError = StateError('sin red'));
    expect(find.text('No cargó'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(row('maza'), findsOneWidget);
    service.loadError = StateError('sin red');
    await controller.load();
    await tester.pumpAndSettle();
    expect(find.text('No se actualizó'), findsOneWidget);
    expect(row('maza'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    for (final size in const [Size(1280, 900), Size(390, 844)]) {
      testWidgets('cabe sin decidir, $size, ${brightness.name}',
          (tester) async {
        await pump(tester,
            size: size,
            brightness: brightness,
            arrange: (service) => service.canDecide = false);
        await open(tester, 'maza');
        expect(tester.takeException(), isNull);
      });
    }
    for (final (name, size, scale) in [
      ('escritorio', const Size(1280, 900), 1.0),
      ('ventana angosta', const Size(700, 866), 1.0),
      ('teléfono', const Size(390, 844), 1.0),
      ('teléfono con letra grande', const Size(360, 780), 1.6),
    ]) {
      testWidgets('cabe en $name, ${brightness.name}', (tester) async {
        await pump(tester,
            size: size, brightness: brightness, textScale: scale);
        expect(tester.takeException(), isNull);
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(service.commands, hasLength(1));
        await tester.tap(find.text('Deshacer'));
        await tester.pumpAndSettle();
        await open(tester, 'maza');
        expect(tester.takeException(), isNull);
        controller.startAsking();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  group('Instalación de repuestos', () {
    Finder amount(String key) =>
        find.byKey(ValueKey('install-price-field-$key'));
    void only(FakeServicePricesService service) => service
      ..services = [
        for (final row in FakeServicePricesService.defaultServices())
          {...row, 'proposal': null},
      ]
      ..installs = FakeServicePricesService.defaultInstalls();

    testWidgets('se ve lo que se cobra y se cambia como los demás',
        (tester) async {
      await pump(tester, arrange: only);
      expect(find.text('Instalación de repuestos'), findsOneWidget);
      expect(find.text('13 de 17 veces'), findsOneWidget);
      expect(find.text('Incluida al regular el freno'), findsOneWidget);
      // Lo de hoy y lo que se ha cobrado; el neumático todavía no suma nada.
      expect(find.text('+\$4.000'), findsNWidgets(2));
      expect(find.text('+\$2.000'), findsOneWidget);
      expect(apply, findsNothing);

      await tester.enterText(amount('tire:tires'), '2000');
      await tester.enterText(amount('pads:brakes'), '5000');
      await tester.pumpAndSettle();
      expect(find.text('Cambiar 2 precios'), findsOneWidget);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(service.commands.single,
          'apply pads:brakes:4000>5000 tire:tires:0>2000');
      expect(find.text('2 precios cambiados'), findsOneWidget);
      expect(find.text('+\$5.000'), findsOneWidget);
      expect(apply, findsNothing);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();
      expect(service.commands.last,
          'undo pads:brakes:5000>4000 tire:tires:2000>0');
      expect(find.text('+\$5.000'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('borrarlo deja de sumarlo', (tester) async {
      await pump(tester, arrange: only);
      await tester.enterText(amount('pads:brakes'), '');
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(service.commands.single, 'apply pads:brakes:4000>0');
      expect(find.text('+\$4.000'), findsOneWidget);
    });

    testWidgets('quien no aprueba los precios sólo los ve', (tester) async {
      await pump(tester, arrange: (service) {
        only(service);
        service.canDecide = false;
      });
      expect(find.text('Pastillas o patines'), findsOneWidget);
      expect(amount('pads:brakes'), findsNothing);
    });

    testWidgets('va antes de lo que no tiene propuesta y cabe en todas partes',
        (tester) async {
      for (final brightness in Brightness.values) {
        for (final (width, scale) in [
          (1280.0, 1.0),
          (384.0, 1.0),
          (384.0, 1.6)
        ]) {
          await pump(tester,
              size: Size(width, 1600),
              brightness: brightness,
              textScale: scale,
              arrange: (service) => service.installs =
                  FakeServicePricesService.defaultInstalls());
          expect(tester.takeException(), isNull);
          expect(tester.getTopLeft(find.text('Instalación de repuestos')).dy,
              lessThan(tester.getTopLeft(find.text('Sin propuesta')).dy));
          if (width < 600) {
            expect(tester.getSize(amount('pads:brakes')).height,
                greaterThanOrEqualTo(48));
          }
        }
      }
    });
  });

  testWidgets('en el teléfono todo se toca con el dedo', (tester) async {
    await pump(tester, size: const Size(390, 844));
    expect(tester.getSize(field('maza')).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(goes('maza')).height, greaterThanOrEqualTo(48));
    await open(tester, 'maza');
    expect(
        tester
            .getSize(find.byKey(const ValueKey('service-price-keep-maza')))
            .height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('en el Mac el campo queda al medio de su fila', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await pump(tester);
      final border = find.descendant(
        of: field('maza'),
        matching: find.byType(InputDecorator),
      );
      expect(tester.getSize(border).height, closeTo(34, 0.6));
      expect(
        tester.getCenter(border).dy,
        closeTo(tester.getCenter(goes('maza')).dy, 0.6),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('en Servicios, cuántos esperan y cuánto suman', (tester) async {
    final strip = FakeServicePricesService();
    await pump(
      tester,
      home: Scaffold(body: ServicePricesStrip(service: strip)),
    );
    expect(find.text('3 por aprobar · +\$18.000 al mes'), findsOneWidget);
    strip.canDecide = false;
    await pump(
      tester,
      home: Scaffold(
        body: ServicePricesStrip(key: UniqueKey(), service: strip),
      ),
    );
    expect(find.textContaining('por aprobar'), findsNothing);
    expect(find.text('Ver'), findsOneWidget);
  });
}
