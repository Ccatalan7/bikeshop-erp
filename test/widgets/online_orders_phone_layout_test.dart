import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/website/models/website_models.dart';
import 'package:vinabike_erp/modules/website/models/online_order_transfer.dart';
import 'package:vinabike_erp/modules/website/pages/online_orders_page.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/widgets/online_order_sheet.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';
import 'package:vinabike_erp/shared/services/current_user_profile_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/utils/chilean_utils.dart';
import 'package:vinabike_erp/shared/utils/file_share.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// The online orders page on a phone (dueño, 2026-10-13: «la UI móvil está
/// tratada como la mierda»): one row per order instead of the desktop table
/// in horizontal scroll, and the order full screen instead of a floating
/// window that cut the total and pushed the buttons off.
///
/// Set ORDERS_PHONE_SHOTS=<dir> and run with --update-goldens to write the
/// frames as PNG for a visual check; they are never compared in CI.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    // The icons too: without the font they are drawn as boxes.
    final icons =
        File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
            '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          headers: const {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    // Real glyphs, so widths and wrapping are the ones a person sees.
    final loader = FontLoader('Roboto');
    for (final asset in const <String>[
      'assets/fonts/Barlow-Regular.ttf',
      'assets/fonts/Barlow-Medium.ttf',
      'assets/fonts/Barlow-SemiBold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  });

  final shotsDir = Platform.environment['ORDERS_PHONE_SHOTS'];

  for (final viewport in <({double width, double height, double textScale})>[
    (width: 360, height: 780, textScale: 1),
    (width: 390, height: 844, textScale: 1),
    (width: 390, height: 844, textScale: 1.3),
  ]) {
    for (final brightness in Brightness.values) {
      final label = '${viewport.width.toInt()}x${viewport.height.toInt()} '
          '${brightness.name} ${viewport.textScale}x';

      testWidgets('phone list and full-screen order at $label', (tester) async {
        tester.view.physicalSize = Size(viewport.width, viewport.height);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _host(brightness: brightness, textScale: viewport.textScale),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(tester.takeException(), isNull);
        expect(find.textContaining('WEB-26-00021'), findsOneWidget);
        // The desktop table's header row is not drawn on a phone.
        expect(find.text('Avance'), findsNothing);
        // Paid in Mercado Pago with the sale missing: the shop acts first.
        expect(find.textContaining('Falta la venta ERP'), findsOneWidget);
        expect(find.text('Por atender'), findsOneWidget);

        if (shotsDir != null) {
          await expectLater(
            find.byType(OnlineOrdersPage),
            matchesGoldenFile(
              Uri.file('$shotsDir/lista-${label.replaceAll(' ', '-')}.png'),
            ),
          );
        }

        await tester.tap(find.text('Cliente de Prueba'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull);
        final dialog = find.byType(Dialog);
        expect(dialog, findsOneWidget);
        expect(_dialogSurfaceWidth(tester), viewport.width);
        // The band: total, payment with its method, delivery and the steps.
        expect(
          find.text(ChileanUtils.formatCurrency(17990)),
          findsWidgets,
        );
        expect(find.text('Pagado · Mercado Pago'), findsOneWidget);
        expect(find.text('Despacho a domicilio'), findsWidgets);
        expect(
          find.bySemanticsLabel(RegExp('Pagado, hecho; Preparar, ahora')),
          findsOneWidget,
        );
        // The sheet: what to pick, who gets it, then payment and sale.
        for (final caption in ['PRODUCTOS', 'ENTREGAR A', 'PAGO Y VENTA']) {
          expect(find.text(caption), findsOneWidget, reason: caption);
        }
        expect(find.textContaining('AE0174 · 1 u.'), findsOneWidget);
        expect(find.text('Calle Sintética 123, Depto 4'), findsOneWidget);
        expect(find.text('Falta crearla'), findsOneWidget);
        // The bar: both ways to reach the customer and the next step.
        expect(find.byTooltip('Escribir por WhatsApp'), findsOneWidget);
        expect(find.byTooltip('Llamar al cliente'), findsOneWidget);
        expect(find.text('Revisar pago'), findsOneWidget);

        if (shotsDir != null) {
          await expectLater(
            dialog,
            matchesGoldenFile(
              Uri.file('$shotsDir/pedido-${label.replaceAll(' ', '-')}.png'),
            ),
          );
        }
      });
    }
  }

  // «Entregado, sin pagar» no le deja lugar al número en la misma línea: salía
  // «WEB-26-000…», y por él se busca el pedido.
  for (final (width, textScale) in const [(360.0, 1.0), (390.0, 1.3)]) {
    testWidgets(
        'el número del pedido sale entero en la lista (${width.toInt()})',
        (tester) async {
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host(
        brightness: Brightness.light,
        textScale: textScale,
        service: _OrdersFake([
          _transferOrder().copyWith(status: 'delivered'),
          _paidOrderWaitingForItsSale(),
        ]),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      for (final number in ['WEB-26-00033', 'WEB-26-00021']) {
        final line = find.textContaining(number, findRichText: true);
        expect(line, findsOneWidget);
        expect(tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
            isFalse,
            reason: number);
      }
      expect(tester.takeException(), isNull);
      if (shotsDir != null) {
        await expectLater(
            find.byType(OnlineOrdersPage),
            matchesGoldenFile(
                Uri.file('$shotsDir/lista-sin-pagar-${width.toInt()}.png')));
      }
    });
  }

  Future<void> openTransfer(
    WidgetTester tester,
    _OrdersFake service, {
    double width = 390,
    bool embedded = false,
    CurrentUserProfile? profile,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(
      brightness: width <= 390 ? Brightness.dark : Brightness.light,
      textScale: width <= 390 ? 1.3 : 1,
      service: service,
      inStorefrontEditor: embedded,
      profile: profile,
    ));
    await tester.pump();
    await tester.tap(find.text('Cliente de Prueba').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets('sombra conserva el pago manual y no ofrece el envío',
      (tester) async {
    final service = _OrdersFake([_transferOrder()]);
    await openTransfer(tester, service);
    expect(find.text('Confirmar pedido'), findsNothing);
    expect(find.text('Confirmar pago'), findsOneWidget);
    expect(service.stockCommands, isEmpty);
  });

  // El mesón prepara el pedido; que la plata llegó lo dice quien ve el banco.
  // La base pide lo mismo (`confirm_online_order_payment`).
  for (final width in [390.0, 1440.0]) {
    testWidgets('sin contabilidad se prepara y no se toca el pago a ${width}px',
        (tester) async {
      final service = _OrdersFake([_transferOrder()])
        ..transfer = OnlineOrderTransfer.fromJson({
          'active': true,
          'review': true,
          'review_mail_id': 'correo-1',
        });
      await openTransfer(tester, service, width: width, profile: _counter);
      expect(find.text('Stock por confirmar'), findsOneWidget);
      expect(find.text('Confirmar pedido'), findsOneWidget);
      expect(find.text('Confirmar transferencia'), findsNothing);
      // El comprobante se nombra; el correo lo abre quien lo lee.
      expect(find.text('Comprobante por revisar'), findsOneWidget);
      expect(find.text('Ver comprobante en Correo'), findsNothing);
      service.transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'confirmed_at': '2026-12-16T13:32:00Z',
      });
      await tester.tap(find.text('Confirmar pedido'));
      await tester.pump();
      expect(service.stockCommands, [false]);
      expect(find.textContaining('Stock confirmado'), findsOneWidget);
      // En el teléfono la barra tiene un solo lugar y lo ocupa la venta: el
      // pago pendiente ya va arriba, en la franja.
      expect(
        find.text(width < 600 ? 'Abrir venta ERP' : 'Pago por confirmar'),
        findsOneWidget,
      );
      expect(find.textContaining('Pago pendiente'), findsWidgets);
      expect(find.text('Confirmar transferencia'), findsNothing);

      await tester.tap(find
          .descendant(
            of: find.byType(OnlineOrderSheet),
            matching: find.byWidgetPredicate(
              (widget) => widget is PopupMenuButton<String>,
            ),
          )
          .first);
      await tester.pumpAndSettle();
      for (final money in [
        'Confirmar pago',
        'Gestionar devolución',
        'Marcar como prueba',
      ]) {
        expect(find.text(money), findsNothing, reason: money);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('un pedido pagado lo prepara el mesón', (tester) async {
    final service = _OrdersFake([
      _confirmedPaidOrder().copyWith(deliveryType: 'pickup'),
    ]);
    await openTransfer(tester, service, profile: _counter);
    expect(find.text('Pago por confirmar'), findsNothing);
    await tester.tap(find.text('Comenzar preparación'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.transitions, ['processing']);
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('el stock se confirma antes del pago a ${width}px',
        (tester) async {
      final service = _OrdersFake([_transferOrder()])
        ..transfer = const OnlineOrderTransfer(active: true);
      await openTransfer(tester, service, width: width, embedded: width == 768);
      expect(find.text('Stock por confirmar'), findsOneWidget);
      expect(find.text('Confirmar transferencia'), findsOneWidget);
      expect(find.text('Avisar al cliente'), findsNothing);
      service.transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'confirmed_at': '2026-12-16T13:32:00Z',
        'review': true,
        'review_mail_id': 'correo-1',
      });
      await tester.tap(find.text('Confirmar pedido'));
      await tester.pump();
      expect(service.stockCommands, [false]);
      expect(find.text('Confirmar pedido'), findsNothing);
      expect(find.textContaining('Stock confirmado'), findsOneWidget);
      expect(find.textContaining('10:32'), findsOneWidget);
      expect(find.textContaining('Comprobante por revisar'), findsOneWidget);
      expect(find.text('Ver comprobante en Correo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (shotsDir != null) {
        await expectLater(find.byType(Dialog),
            matchesGoldenFile(Uri.file('$shotsDir/transferencia-$width.png')));
      }
      await tester.tap(find.text('Confirmar transferencia'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Referencia bancaria obligatoria'), findsOneWidget);
      expect(find.text('Registrar pago'), findsOneWidget);
      expect(service.stockCommands, [false]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('el ERP cree tener y en el estante no hay: se cuenta ahí mismo',
      (tester) async {
    final service = _OrdersFake([_transferOrder()])
      ..transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'shelf': [
          {'product_id': 'adaptador', 'name': 'Adaptador F180', 'stock': 5},
        ],
      });
    await openTransfer(tester, service);
    expect(find.text('Stock por confirmar'), findsOneWidget);
    expect(find.text('ERP: 5 u. · Adaptador F180'), findsOneWidget);
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/estante.png')));
    }
    service.transfer = OnlineOrderTransfer.fromJson({
      'active': true,
      'missing': [
        {
          'name': 'Adaptador F180',
          'quantity': 1,
          'product_id': 'adaptador',
          'stock': 0,
        },
      ],
      'shelf': [
        {'product_id': 'adaptador', 'name': 'Adaptador F180', 'stock': 0},
      ],
    });
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.counts, [('adaptador', 5, 0)]);
    expect(find.text('Falta 1 u. · Adaptador F180'), findsOneWidget);
    expect(find.textContaining('ERP: '), findsNothing);
    expect(find.text('Avisar al cliente'), findsOneWidget);
    expect(service.stockCommands, isEmpty);

    service.transfer = const OnlineOrderTransfer(
      active: true,
      error: 'held_elsewhere',
    );
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pump();
    expect(find.textContaining('apartadas para otro pedido'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo confirmó el reloj y no estaba: se cuenta y se le avisa',
      (tester) async {
    final service = _OrdersFake([_transferOrder()])
      ..transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'confirmed_at': '2026-12-23T14:32:00Z',
        'automatic': true,
        'reserved_until': '2026-12-24T14:32:00Z',
        'reminded_at': '2026-12-24T10:32:00Z',
        'shelf': [
          {'product_id': 'adaptador', 'name': 'Adaptador F180', 'stock': 5},
        ],
      });
    await openTransfer(tester, service);
    expect(find.textContaining('· automático'), findsOneWidget);
    expect(find.text('Apartado hasta el 24 dic, 11:32'), findsOneWidget);
    expect(find.text('Recordatorio · 24 dic, 07:32'), findsOneWidget);
    expect(find.text('ERP: 5 u. · Adaptador F180'), findsOneWidget);
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/confirmado-se-cuenta.png')));
    }
    // El servidor la deja sin confirmar: vuelve a ofrecer lo de un faltante.
    service.transfer = OnlineOrderTransfer.fromJson({
      'active': true,
      'missing': [
        {
          'name': 'Adaptador F180',
          'quantity': 1,
          'product_id': 'adaptador',
          'stock': 0,
        },
      ],
    });
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '0');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.counts, [('adaptador', 5, 0)]);
    expect(find.textContaining('Stock confirmado'), findsNothing);
    expect(find.text('Falta 1 u. · Adaptador F180'), findsOneWidget);
    await tester.tap(find.text('Avisar al cliente'));
    await tester.pump();
    expect(service.stockCommands, [true]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la plata llegó y no está el producto: se anota y se espera',
      (tester) async {
    final service = _OrdersFake([_transferOrder()])
      ..transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'missing': [
          {
            'name': 'Cámara 29',
            'quantity': 2,
            'product_id': 'camara',
            'stock': 0,
          },
        ],
      });
    await openTransfer(tester, service);
    expect(find.text('Faltan 2 u. · Cámara 29'), findsOneWidget);
    await tester.tap(find.text('Confirmar transferencia'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '812345');
    await tester.pump();
    service.transfer = const OnlineOrderTransfer(active: false);
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();
    expect(service.payments, ['812345']);
    // La ficha es otra hoja sobre la lista: las dos muestran el aviso.
    expect(
      find.text(
          'Pago registrado. La venta se emite cuando llegue lo que falta.'),
      findsWidgets,
    );
    expect(find.text('Ver venta ERP'), findsNothing);
    expect(find.textContaining('Pagado. Falta un producto'), findsOneWidget);
    expect(find.text('Confirmar transferencia'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // El menú «⋯» de la ficha, abierto.
  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find
        .descendant(
          of: find.byType(OnlineOrderSheet),
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuButton<String>,
          ),
        )
        .first);
    await tester.pumpAndSettle();
  }

  // R-314: una transferencia confirmada por error sólo ofrecía devolverla.
  for (final width in [390.0, 1440.0]) {
    testWidgets('se confirmó y no llegó: vuelve a esperar su pago a ${width}px',
        (tester) async {
      final service = _OrdersFake([
        _transferOrder()
            .copyWith(status: 'ready_for_pickup', paymentStatus: 'paid'),
      ])
        ..inBank = true;
      await openTransfer(tester, service, width: width);
      expect(find.text('Confirmar pago'), findsNothing);
      await openMenu(tester);
      expect(find.text('Gestionar devolución'), findsOneWidget);
      if (shotsDir != null) {
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile(Uri.file('$shotsDir/menu-no-llego-$width.png')));
      }
      await tester.tap(find.text('La transferencia no llegó'));
      await tester.pumpAndSettle();
      expect(find.text('¿No llegó la transferencia?'), findsOneWidget);
      expect(find.text('Por aclarar'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(service.notArrived, 0);
      await openMenu(tester);
      await tester.tap(find.text('La transferencia no llegó'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No llegó'));
      await tester.pumpAndSettle();
      expect(service.notArrived, 1);
      // La ficha sigue abierta, ya en su nuevo paso.
      expect(
          find.textContaining(
              'WEB-26-00033 espera su pago · correo ya enviado'),
          findsWidgets);
      expect(find.text('Confirmar pago'), findsOneWidget);
      await openMenu(tester);
      expect(find.text('La transferencia no llegó'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('si la base no deja, dice por qué', (tester) async {
    final service = _OrdersFake(
        [_transferOrder().copyWith(status: 'shipped', paymentStatus: 'paid')])
      ..refuses = const PostgrestException(
          code: '40001',
          hint: 'order_changed',
          message: 'El pedido WEB-26-00033 cambió mientras lo mirabas.');
    await openTransfer(tester, service);
    await openMenu(tester);
    await tester.tap(find.text('La transferencia no llegó'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No llegó'));
    await tester.pumpAndSettle();
    expect(
        find.text('No se pudo marcar que no llegó: El pedido WEB-26-00033 '
            'cambió mientras lo mirabas.'),
        findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no se ofrece a quien no lleva la plata ni en Mercado Pago',
      (tester) async {
    final paid = _transferOrder()
        .copyWith(status: 'ready_for_pickup', paymentStatus: 'paid');
    await openTransfer(tester, _OrdersFake([paid]), profile: _counter);
    await openMenu(tester);
    expect(find.text('La transferencia no llegó'), findsNothing);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await openTransfer(
        tester, _OrdersFake([paid.copyWith(paymentMethod: 'mercadopago')]));
    await openMenu(tester);
    expect(find.text('La transferencia no llegó'), findsNothing);
    expect(find.text('Gestionar devolución'), findsOneWidget);
  });

  // Faltó stock al confirmar: el pedido quedó sin venta. Sin este botón no había
  // cómo recibir su pago cuando de verdad llegara.
  testWidgets(
      'sin venta, a la espera de un producto, su pago se confirma igual',
      (tester) async {
    final service = _OrdersFake(
        [_transferOrder(paidShort: true).copyWith(paymentStatus: 'pending')]);
    await openTransfer(tester, service);
    // Su panel del proveedor queda cargando: no hay reposo que esperar.
    Future<void> wait() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await tester.tap(find.text('Confirmar pago'));
    await wait();
    await tester.enterText(find.byType(TextField).last, '998877');
    await tester.pump();
    await tester.tap(find.text('Registrar pago'));
    await wait();
    expect(service.payments, ['998877']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la ficha dice qué mirar antes de confirmar y de entregar',
      (tester) async {
    final service = _OrdersFake([_transferOrder()])
      ..transfer = OnlineOrderTransfer.fromJson({
        'active': true,
        'phone_to_confirm': true,
        'bank': {'through': '2026-12-16', 'credit': null},
      });
    await openTransfer(tester, service);
    expect(find.text('Celular por confirmar'), findsOneWidget);
    expect(find.textContaining('Sin abono de '), findsOneWidget);
    expect(find.textContaining('en la cartola · al 16 dic'), findsOneWidget);
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/que-mirar.png')));
    }
    // Informa, no frena: la persona confirma igual.
    service.transfer = OnlineOrderTransfer.fromJson({
      'active': true,
      'confirmed_at': '2026-12-23T14:32:00Z',
      'automatic': true,
      'bank': {'through': '2026-12-24', 'credit': '2026-12-23'},
    });
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pump();
    expect(find.text('Celular por confirmar'), findsNothing);
    expect(find.textContaining('· automático'), findsOneWidget);
    expect(find.textContaining('Sin abono de '), findsNothing);
    expect(find.textContaining('en la cartola · 23 dic'), findsOneWidget);
    await tester.tap(find.text('Confirmar transferencia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('abono ya visto en la cuenta del banco'),
        findsOneWidget);
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/registrar-pago.png')));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('si falta stock sólo avisa al pedirlo y puede volver a confirmar',
      (tester) async {
    final service = _OrdersFake([_transferOrder()])
      ..transfer = const OnlineOrderTransfer(active: true);
    await openTransfer(tester, service);
    final missing = {
      'active': true,
      'missing': [
        {
          'name': 'Cámara 29',
          'quantity': 2,
          'product_id': 'camara-29',
          'stock': 0,
        },
      ]
    };
    service.transfer = OnlineOrderTransfer.fromJson(missing);
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pump();
    expect(service.stockCommands, [false]);
    expect(find.textContaining('Faltan 2 u. · Cámara 29'), findsOneWidget);
    expect(find.textContaining('Stock confirmado'), findsNothing);
    // El ERP dice que falta y están en el estante: se cuentan ahí mismo.
    await tester.ensureVisible(find.text('Contar'));
    await tester.pumpAndSettle();
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/falta-stock.png')));
    }
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    expect(find.text('ERP: 0 u.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.pump();
    if (shotsDir != null) {
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$shotsDir/contar.png')));
    }
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(service.counts, [('camara-29', 0, 3)]);
    expect(service.stockCommands, [false]);
    service.transfer = OnlineOrderTransfer.fromJson({
      ...missing,
      'notified_at': '2026-12-16T13:32:00Z',
    });
    await tester.ensureVisible(find.text('Avisar al cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avisar al cliente'));
    await tester.pump();
    expect(service.stockCommands, [false, true]);
    expect(find.text('Avisar al cliente'), findsNothing);
    expect(find.textContaining('Aviso de faltante'), findsOneWidget);

    service.transfer = const OnlineOrderTransfer(
      active: true,
      error: 'email_unavailable',
    );
    await tester.tap(find.text('Confirmar pedido'));
    await tester.pump();
    expect(service.stockCommands, [false, true, false]);
    expect(find.textContaining('El correo no salió'), findsOneWidget);
    expect(find.textContaining('Stock confirmado'), findsNothing);
    expect(find.text('Confirmar transferencia'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // La ventana de siempre del taller, con el menú abierto: «Todos» salía
  // cortado mientras al lado sobraba lugar.
  testWidgets('las listas caben enteras al lado del buscador', (tester) async {
    tester.view.physicalSize = const Size(1070, 736);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(
      brightness: Brightness.light,
      service: _OrdersFake([
        _confirmedPaidOrder(),
        for (var i = 0; i < 78; i++)
          _confirmedPaidOrder().copyWith(id: 'prueba-$i', isTest: true),
      ]),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Pruebas (78)'), findsOneWidget);
    final strip = tester.getRect(
      find
          .ancestor(
            of: find.text('Todos'),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    // La etiqueta, su número y el borde de la derecha.
    expect(
      tester.getRect(find.text('Todos')).right + 28,
      lessThanOrEqualTo(strip.right),
    );
    expect(
      tester.getSize(find.byType(TextField)).width,
      greaterThanOrEqualTo(180),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop keeps the table and a floating order', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(brightness: Brightness.light));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.text('Avance'), findsOneWidget);
    expect(find.text('Productos'), findsOneWidget);

    await tester.tap(find.text('WEB-26-00021'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(_dialogSurfaceWidth(tester), lessThanOrEqualTo(1040));
    expect(find.byTooltip('Cerrar'), findsOneWidget);
    expect(find.text('Revisar pago'), findsOneWidget);

    if (shotsDir != null) {
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile(Uri.file('$shotsDir/pedido-escritorio.png')),
      );
    }
  });

  testWidgets('a short order keeps its sheet down to the action bar',
      (tester) async {
    // Taller than the order: no navy may show under the sheet.
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(brightness: Brightness.light));
    await tester.pump();
    await tester.tap(find.text('Cliente de Prueba'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final viewport = tester.renderObject<RenderViewport>(
      find.descendant(
        of: find.byType(OnlineOrderSheet),
        matching: find.byType(Viewport),
      ),
    );
    final sheet = tester.renderObject<RenderSliver>(
      find.byType(DecoratedSliver),
    );
    expect(
      sheet.constraints.precedingScrollExtent + sheet.geometry!.scrollExtent,
      moreOrLessEquals(viewport.size.height),
    );
  });

  // Opens the order and its shipping label, as the operator does.
  Future<void> openLabel(WidgetTester tester) async {
    await tester.tap(find.text('Cliente de Prueba'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final button = find.text('Etiqueta de despacho');
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find
          .descendant(
            of: find.byType(OnlineOrderSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // With large text the link is built below the fold: bring it into view
    // through its own scrollable before tapping.
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder buttonOf<T extends ButtonStyleButton>(String label) => find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((widget) => widget is T),
      );

  testWidgets('the shipping label opens from the order', (tester) async {
    // The share menu depends on the host: fixed here, or the test would see
    // one dialog on the Mac and another in CI.
    debugCanShareFilesOverride = true;
    addTearDown(() => debugCanShareFilesOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(brightness: Brightness.light));
    await tester.pump();
    await openLabel(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('WEB-26-00021 · Cliente de Prueba'), findsOneWidget);
    expect(find.text('10 × 15 cm'), findsOneWidget);
    expect(find.text('Carta, para recortar'), findsOneWidget);
    expect(find.text('Descargar'), findsOneWidget);
    expect(find.text('Imprimir'), findsOneWidget);
    // On a phone the label is sent to whoever prints it (dueño, 2026-11-13):
    // «Compartir» is the one filled action, the other two stay a tap away.
    expect(buttonOf<FilledButton>('Compartir'), findsOneWidget);
    expect(buttonOf<OutlinedButton>('Descargar'), findsOneWidget);
    expect(buttonOf<OutlinedButton>('Imprimir'), findsOneWidget);
  });

  for (final canShare in const [true, false]) {
    testWidgets(
        'the label keeps every action at 360 px and 1.3× text '
        '(share menu: $canShare)', (tester) async {
      debugCanShareFilesOverride = canShare;
      addTearDown(() => debugCanShareFilesOverride = null);
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _host(brightness: Brightness.dark, textScale: 1.3),
      );
      await tester.pump();
      await openLabel(tester);

      expect(tester.takeException(), isNull);
      expect(
        find.text('Compartir'),
        canShare ? findsOneWidget : findsNothing,
      );
      // Without a share menu the dialog is the one it always was.
      expect(
        buttonOf<FilledButton>('Imprimir'),
        canShare ? findsNothing : findsOneWidget,
      );
      for (final label in [
        if (canShare) 'Compartir',
        'Descargar',
        'Imprimir',
      ]) {
        final size = tester.getSize(buttonOf<ButtonStyleButton>(label));
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
        // The whole word, on one line.
        final text = tester.getSize(find.text(label));
        expect(text.height, lessThan(30), reason: label);
      }
    });
  }

  testWidgets('a desktop offers the share menu beside print', (tester) async {
    debugCanShareFilesOverride = true;
    addTearDown(() => debugCanShareFilesOverride = null);
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(brightness: Brightness.light));
    await tester.pump();
    await openLabel(tester);

    expect(tester.takeException(), isNull);
    // At the desk the printer is right there: «Imprimir» stays the filled one.
    expect(buttonOf<OutlinedButton>('Compartir'), findsOneWidget);
    expect(buttonOf<OutlinedButton>('Descargar'), findsOneWidget);
    expect(buttonOf<FilledButton>('Imprimir'), findsOneWidget);
    final share = tester.getRect(find.text('Compartir'));
    final print = tester.getRect(find.text('Imprimir'));
    expect(share.center.dy, moreOrLessEquals(print.center.dy, epsilon: 1));
    expect(share.right, lessThan(print.left));
  });

  testWidgets('the list opens on the active orders and hides the tests',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final paid = _confirmedPaidOrder();
    // Mercado Pago never confirmed it: the customer still has to pay.
    final unpaid = _paidOrderWaitingForItsSale().copyWith(
      id: '9e400000-0000-4000-8000-000000000023',
      orderNumber: 'WEB-26-00023',
      customerName: 'Cliente Sin Pagar',
      paymentProviderStatus: 'pending',
      paymentValidationOutcome: 'pending',
    );
    final test = paid.copyWith(
      id: '9e400000-0000-4000-8000-000000000005',
      orderNumber: 'WEB-26-00005',
      customerName: 'Prueba Interna',
      isTest: true,
    );
    await tester.pumpWidget(
      _host(
        brightness: Brightness.light,
        service: _OrdersFake([paid, unpaid, test]),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    // 2026-10-13: «Activos» opens the page — everything not delivered.
    expect(find.text('Cliente de Prueba'), findsOneWidget);
    expect(find.text('Cliente Sin Pagar'), findsOneWidget);
    expect(find.text('Prueba Interna'), findsNothing);
    expect(find.text('1 pedido de prueba, oculto'), findsOneWidget);

    await tester.tap(find.text('Por atender'));
    await tester.pump();
    expect(find.text('Cliente de Prueba'), findsOneWidget);
    expect(find.text('Cliente Sin Pagar'), findsNothing);

    await tester.tap(find.text('Esperando pago'));
    await tester.pump();
    expect(find.text('Cliente Sin Pagar'), findsOneWidget);
    expect(find.text('Cliente de Prueba'), findsNothing);

    await tester.tap(find.text('Por atender'));
    await tester.pump();
    await tester.tap(find.text('Ver'));
    await tester.pump();
    expect(find.text('Prueba Interna'), findsOneWidget);
    expect(find.text('PRUEBA'), findsOneWidget);
  });

  testWidgets('the next step runs from the bar and the band follows it',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // A pickup order: the shop prepares it, then marks it ready.
    final service = _OrdersFake([
      _confirmedPaidOrder().copyWith(deliveryType: 'pickup'),
    ]);
    await tester.pumpWidget(
      _host(brightness: Brightness.light, service: service),
    );
    await tester.pump();
    await tester.tap(find.text('Cliente de Prueba'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Comenzar preparación'), findsOneWidget);
    expect(find.text('Abrir venta'), findsOneWidget);

    await tester.tap(find.text('Comenzar preparación'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(service.transitions, ['processing']);
    expect(tester.takeException(), isNull);
    // Still open, now on the next step.
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Marcar listo para retiro'), findsOneWidget);

    if (shotsDir != null) {
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile(Uri.file('$shotsDir/pedido-en-proceso.png')),
      );
    }
  });

  // 2026-10-13: a shipping order is dispatched with the carrier's receipt;
  // the bar opens the receipt dialog instead of changing the status blind.
  testWidgets('a paid shipping order is dispatched from its receipt',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _OrdersFake([_confirmedPaidOrder()]);
    await tester.pumpWidget(
      _host(brightness: Brightness.light, service: service),
    );
    await tester.pump();
    await tester.tap(find.text('Cliente de Prueba'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Registrar despacho'), findsOneWidget);
    await tester.tap(find.text('Registrar despacho'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Sube la foto de la boleta del envío'), findsOneWidget);
    expect(find.text('No tengo la boleta: escribir los datos'), findsOneWidget);
    expect(service.transitions, isEmpty);
    expect(tester.takeException(), isNull);
  });

  // 20261103010000: an order accepted from a quote, paid in Mercado Pago, with
  // a tyre that comes from the supplier. The payment waits on purpose
  // (`awaiting_on_order_stock`): no «Revisar pago», no «Crear venta ERP»; the
  // sheet says why and opens the quote, where the supplier order and «Revisar
  // si llegó» live.
  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 1.3]) {
      testWidgets(
          'a quote order waiting for its on-order line is a wait '
          '(${brightness.name} ${textScale}x)', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(_host(
          brightness: brightness,
          textScale: textScale,
          service: _OrdersFake([_quoteOrderWaitingOnOrder()]),
        ));
        await tester.pump();
        await tester.tap(find.text('Cliente de Prueba'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull);
        expect(
          find.text('Pagado. Falta un producto que viene a pedido: la venta '
              'se emite sola cuando llegue.'),
          findsOneWidget,
        );
        expect(find.textContaining('A pedido · llega en 3 a 5 días hábiles'),
            findsOneWidget);
        expect(find.text('Ver la cotización'), findsOneWidget);
        expect(find.text('Revisar pago'), findsNothing);
        expect(find.text('Crear venta ERP'), findsNothing);
        expect(find.text('Se crea cuando llegue lo que viene a pedido'),
            findsOneWidget);
        expect(find.text('COT-26-00012'), findsOneWidget);

        if (shotsDir != null) {
          await expectLater(
            find.byType(Dialog),
            matchesGoldenFile(Uri.file(
                '$shotsDir/pedido-a-pedido-${brightness.name}-${textScale}x.png')),
          );
        }
      });
    }
  }

  testWidgets(
      'inside the storefront editor, without the ERP rail, the order offers '
      'the call and not a chat that cannot open', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(brightness: Brightness.light, inStorefrontEditor: true),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Cliente de Prueba'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Llamar al cliente'), findsOneWidget);
    expect(find.byTooltip('Escribir por WhatsApp'), findsNothing);
  });
}

/// The dialog's own surface, not the overlay the [Dialog] widget fills.
double _dialogSurfaceWidth(WidgetTester tester) => tester
    .getSize(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Material),
          )
          .first,
    )
    .width;

Widget _host({
  required Brightness brightness,
  double textScale = 1,
  _OrdersFake? service,
  bool inStorefrontEditor = false,
  CurrentUserProfile? profile,
}) {
  final orders = service ?? _OrdersFake([_paidOrderWaitingForItsSale()]);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<WebsiteService>.value(value: orders),
      if (profile != null)
        ChangeNotifierProvider<CurrentUserProfileService>(
          create: (_) => _Profiles(profile),
        ),
      // The rail with the chats is the ERP's; the storefront has none.
      if (!inStorefrontEditor)
        ChangeNotifierProvider(create: (_) => RightToolbarService()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const Scaffold(body: OnlineOrdersPage(embedded: true)),
    ),
  );
}

class _Profiles extends CurrentUserProfileService {
  _Profiles(this._value);

  final CurrentUserProfile _value;

  @override
  CurrentUserProfile? get profile => _value;

  @override
  bool get isLoading => false;
}

/// Quien atiende el mesón: cobra y compra, sin contabilidad ni correo.
const _counter = CurrentUserProfile(
  userId: 'counter-user',
  email: 'meson@example.invalid',
  emailVerified: true,
  displayName: 'Mesón',
  tenantId: '9e400000-0000-4000-8000-000000000001',
  tenantName: 'Tienda',
  tenantSubdomain: 'tienda',
  role: 'cashier',
  permissions: {
    'access_pos': true,
    'create_invoices': true,
    'access_purchases': true,
  },
  employeeLinkState: EmployeeLinkState.unlinked,
  employee: null,
);

/// A paid order still waiting for its ERP sale (synthetic data).
OnlineOrder _paidOrderWaitingForItsSale() {
  final createdAt = DateTime(2026, 10, 12, 15, 52);
  return OnlineOrder(
    id: '9e400000-0000-4000-8000-000000000021',
    tenantId: '9e400000-0000-4000-8000-000000000001',
    orderNumber: 'WEB-26-00021',
    customerEmail: 'cliente@example.invalid',
    customerName: 'Cliente de Prueba',
    customerPhone: '+56900000000',
    deliveryType: 'shipping',
    shippingAddressLine1: 'Calle Sintética 123',
    shippingAddressLine2: 'Depto 4',
    shippingCity: 'Viña del Mar',
    shippingState: 'Región de Valparaíso',
    shippingCountry: 'Chile',
    subtotal: 9244,
    taxAmount: 1756,
    shippingCost: 6990,
    discountAmount: 0,
    total: 17990,
    status: 'pending',
    paymentStatus: 'pending',
    paymentMethod: 'mercadopago',
    customerNotes: 'Nota de prueba para el despacho.',
    paymentProviderStatus: 'approved',
    paymentValidationOutcome: 'payment_validated',
    paymentProcessingState: 'pending',
    paymentProcessingEventId: 2,
    createdAt: createdAt,
    updatedAt: createdAt,
    items: [
      OnlineOrderItem(
        id: 'item-1',
        orderId: '9e400000-0000-4000-8000-000000000021',
        productName: 'Adaptador Tee 25.4/28.6 Manillar 28.6 160mm AE',
        productSku: 'AE0174',
        quantity: 1,
        unitPrice: 11000,
        subtotal: 11000,
        createdAt: createdAt,
      ),
    ],
  );
}

/// The same customer's next order, paid and sold, waiting to be prepared.
OnlineOrder _confirmedPaidOrder() {
  final paid = _paidOrderWaitingForItsSale();
  return paid.copyWith(
    id: '9e400000-0000-4000-8000-000000000022',
    orderNumber: 'WEB-26-00022',
    status: 'confirmed',
    paymentStatus: 'paid',
    paymentValidationOutcome: 'applied',
    paymentProcessingState: 'processed',
    salesInvoiceId: '9e400000-0000-4000-8000-0000000000aa',
  );
}

/// A quote order (synthetic): paid in Mercado Pago, the tube reserved from
/// stock and the tyre on its way from the supplier.
OnlineOrder _quoteOrderWaitingOnOrder() {
  final paid = _paidOrderWaitingForItsSale();
  return paid.copyWith(
    id: '9e400000-0000-4000-8000-000000000031',
    orderNumber: 'WEB-26-00031',
    status: 'confirmed',
    paymentStatus: 'paid',
    paidAt: DateTime(2026, 11, 3, 13),
    paymentProcessingState: 'action_required',
    paymentProcessingErrorCode: 'awaiting_on_order_stock',
    paymentProcessingErrorMessage:
        'Pago validado. La venta se emite cuando llegue lo que viene a pedido.',
    quoteId: '9e400000-0000-4000-8000-0000000000c1',
    quoteNumber: 'COT-26-00012',
    items: [
      OnlineOrderItem(
        id: 'item-31',
        orderId: '9e400000-0000-4000-8000-000000000031',
        productName: 'Neumático 29 x 2.40 tubeless',
        productSku: 'NEU-2940',
        quantity: 2,
        unitPrice: 42990,
        subtotal: 85980,
        createdAt: DateTime(2026, 11, 3, 12),
        fulfillment: 'on_order',
        leadDaysMin: 3,
        leadDaysMax: 5,
      ),
      OnlineOrderItem(
        id: 'item-32',
        orderId: '9e400000-0000-4000-8000-000000000031',
        productName: 'Cámara 29 x 2.10 válvula presta',
        productSku: 'CAM-2910',
        quantity: 2,
        unitPrice: 6000,
        subtotal: 12000,
        createdAt: DateTime(2026, 11, 3, 12),
      ),
    ],
  );
}

OnlineOrder _transferOrder({bool paidShort = false}) => OnlineOrder.fromJson({
      'id': '9e400000-0000-4000-8000-000000000033',
      'tenant_id': '9e400000-0000-4000-8000-000000000001',
      'order_number': 'WEB-26-00033',
      'customer_name': 'Cliente de Prueba',
      'customer_email': 'cliente@example.invalid',
      'customer_phone': '+56900000000',
      'delivery_type': 'pickup',
      'payment_method': 'bank_transfer',
      'status': 'confirmed',
      'payment_status': paidShort ? 'paid' : 'pending',
      'paid_at': paidShort ? '2026-12-23T15:00:00Z' : null,
      'sales_invoice_id':
          paidShort ? null : '9e400000-0000-4000-8000-0000000000aa',
      'subtotal': 10000,
      'tax_amount': 1900,
      'total': 11900,
      'created_at': '2026-12-15T13:00:00Z',
      'updated_at': '2026-12-15T13:00:00Z',
      'online_order_items': [
        {
          'id': 'i1',
          'order_id': '9e400000-0000-4000-8000-000000000033',
          'product_name': 'Cámara 29',
          'quantity': 2,
          'unit_price': 5950,
          'subtotal': 11900,
          if (paidShort) 'fulfillment': 'on_order',
          'created_at': '2026-12-15T13:00:00Z'
        }
      ],
    });

class _OrdersFake extends WebsiteService {
  _OrdersFake(this._fixtures);

  List<OnlineOrder> _fixtures;
  final List<String> transitions = [];
  OnlineOrderTransfer transfer = const OnlineOrderTransfer(active: false);
  final stockCommands = <bool>[];
  final counts = <(String, int, int)>[];
  final payments = <String?>[];
  bool inBank = false;
  int notArrived = 0;
  PostgrestException? refuses;

  @override
  Future<bool> orderPaymentIsInBank(OnlineOrder order) async => inBank;

  @override
  Future<OnlineTransferNotArrived> markTransferNotArrived(
    OnlineOrder order,
  ) async {
    if (refuses case final refusal?) throw refusal;
    notArrived++;
    _fixtures = [_transferOrder()];
    notifyListeners();
    return const OnlineTransferNotArrived(
        changed: true, told: ['ready_for_pickup']);
  }

  @override
  Future<OnlineOrderTransfer?> getOrderTransfer(OnlineOrder order) async =>
      transfer;

  @override
  Future<OnlineOrderTransfer?> confirmOrderStock(
    OnlineOrder order, {
    required bool notifyShortage,
  }) async {
    stockCommands.add(notifyShortage);
    return transfer;
  }

  @override
  Future<OnlineOrderTransfer?> countOrderProduct(
    OnlineOrder order, {
    required String productId,
    required int seen,
    required int count,
  }) async {
    counts.add((productId, seen, count));
    return transfer;
  }

  /// The money came in and the unit was not on the shelf.
  @override
  Future<String?> confirmOrderPayment(
    String orderId, {
    String? paymentReference,
    required DateTime paymentDate,
  }) async {
    payments.add(paymentReference);
    _fixtures = [_transferOrder(paidShort: true)];
    notifyListeners();
    return null;
  }

  @override
  List<OnlineOrder> get orders => _fixtures;

  @override
  Future<String?> updateOrderStatus(
    String orderId,
    String status, {
    required int expectedVersion,
    String? operationKey,
    String? trackingNumber,
    String? trackingUrl,
    String? carrier,
    String? notes,
  }) async {
    transitions.add(status);
    _fixtures = [
      for (final order in _fixtures)
        order.id == orderId
            ? order.copyWith(status: status, version: order.version + 1)
            : order,
    ];
    notifyListeners();
    return null;
  }

  @override
  Future<String?> customerRutForOrder(OnlineOrder order) async => null;

  @override
  bool get isLoading => false;

  @override
  Future<void> initializeOrders() async {}

  @override
  Future<void> loadOrders() async {}
}
