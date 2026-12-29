import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_transfer.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_media_cache.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_attachment_viewer.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_media_thumbnail.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer_copy.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_transfer_service.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/fake_supplier_transfer_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Después de que un proveedor pidió la plata salió una imagen por su chat. No
/// se da por pagado: se muestra y se pregunta (20261231042000).
void main() {
  const path = 'prueba/chat-norte/comprobante.png';

  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
    ChatMediaCache.instance.keepInMemory('path:$path', await _receipt());
  });

  const quote = 'quote:11111111-1111-4111-8111-111111111111';
  const key = '$quote:note';
  final now = DateTime.now().toUtc();
  final sentAt = now.subtract(const Duration(days: 1));

  late FakeAgentTodayService service;
  late FakeSupplierTransferGateway gateway;
  late AgentTodayBar bar;

  Map<String, Object?> row(String kind) => {
        'key': '$quote:${kind == 'order_note' ? 'note' : 'pay'}',
        'kind': kind,
        'group': 'first',
        'audience': 'owner',
        'conversation_id': 'chat-norte',
        if (kind == 'order_note') 'proof': {'at': sentAt.toIso8601String()},
        'chat': {
          'text': 'Cotización 400123',
          'at': now.subtract(const Duration(days: 2)).toIso8601String(),
          'from_customer': true,
          'channel': 'whatsapp',
        },
        'order': {
          'id': '11111111-1111-4111-8111-111111111111',
          'supplier': 'Distribuidora Norte',
          'supplier_id': 'norte',
          'ref': '400123',
          'total': 84760,
        },
      };

  Map<String, Object?> sheetWith({String type = 'image'}) => {
        ...supplierTransferSheet(now: now),
        'proof': {
          'id': 'mensaje-1',
          'at': sentAt.toIso8601String(),
          'type': type,
          'media': {
            'storage_path': path,
            'storage_bucket': 'chat-attachments',
            'filename': type == 'image' ? 'captura.png' : 'comprobante.pdf',
            'extension': type == 'image' ? 'png' : 'pdf',
            'content_type': type == 'image' ? 'image/png' : 'application/pdf',
          },
        },
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [row('order_note'), ...FakeAgentTodayService.defaultItems()])
      ..isOwner = true;
    gateway = FakeSupplierTransferGateway(sheetWith())
      ..onNoted = (() => service.items.removeWhere((row) => row['key'] == key))
      ..onUndone = (() => service.items.insert(0, row('order_note')));
    SupplierTransferService.shared =
        SupplierTransferService(gateway: gateway, onChanged: () {});
    SupplierDuesService.shared =
        SupplierDuesService(gateway: FakeSupplierDuesGateway([]));
    bar = AgentTodayBar(service);
  });

  tearDown(() {
    SupplierTransferService.shared = SupplierTransferService();
    SupplierDuesService.shared = SupplierDuesService();
  });

  final action = AgentTodayBar.action;
  final notProof = find.byKey(const ValueKey('agent-today-transfer-not-proof'));

  /// La imagen se decodifica fuera del reloj de la prueba.
  Future<void> open(WidgetTester tester) async {
    await bar.tap(tester, AgentTodayBar.run(key));
    final picture = find.descendant(
        of: find.byType(ChatMediaThumbnail), matching: find.byType(Image));
    if (picture.evaluate().isEmpty) return;
    await tester.runAsync(() => precacheImage(
        tester.widget<Image>(picture).image, tester.element(picture)));
    await tester.pumpAndSettle();
  }

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('se mira y queda anotada: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await bar.pump(tester, size: size, brightness: brightness);
        expect(find.text('Anotar transferencia a Distribuidora Norte'),
            findsOneWidget);
        await captureFrame('comprobante-1-lista-$name');
        await open(tester);
        expect(find.byType(ChatMediaThumbnail), findsOneWidget);
        expect(find.textContaining('Enviada ayer'), findsOneWidget);
        expect(find.text('Lo que pidió en la 400123'), findsOneWidget);
        // El día es el de la imagen, y el comprobante ya está.
        expect(find.text('Ayer'), findsOneWidget);
        expect(find.text('Comprobante'), findsNothing);
        await captureFrame('comprobante-2-ficha-$name');
        expect(tester.takeException(), isNull);

        await bar.tap(tester, action);
        final sent = gateway.noted.single;
        expect(sent['key'], key);
        expect(sent['amount'], 84760);
        expect(sent['on'], supplierTransferDay(now, daysAgo: 1));
        expect(find.text(r'Pago anotado · $84.760'), findsOneWidget);
        expect(find.textContaining('Enviado ayer'), findsOneWidget);
        await captureFrame('comprobante-3-anotada-$name');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
      '«No es el comprobante» la deja por transferir, y es la que sigue',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    // La base la vuelve a pedir con la otra llave.
    service.items = [
      row('order_pay'),
      ...FakeAgentTodayService.defaultItems(),
    ];
    await bar.tap(tester, notProof);
    expect(service.marks, ['dismissed $key']);
    expect(service.notes[key], 'No es el comprobante');
    expect(gateway.noted, isEmpty);
    expect(find.text('Sigue por transferir'), findsOneWidget);
    expect(find.text('Siguiente: Transferir a Distribuidora Norte'),
        findsOneWidget);
    await bar.tap(tester, AgentTodayBar.next);
    expect(find.text('Ya transferí'), findsOneWidget);
  });

  testWidgets('si no se guardó que no era, sigue preguntando', (tester) async {
    await bar.pump(tester);
    await open(tester);
    service.markError = StateError('sin red');
    await bar.tap(tester, notProof);
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(notProof, findsOneWidget);
  });

  testWidgets('la imagen se abre entera, y el chat queda a un toque',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    await tester.tap(find.byType(ChatMediaThumbnail));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ChatAttachmentViewer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ChatAttachmentViewer))).pop();
    await tester.pumpAndSettle();
    await bar.tap(tester, find.text('Ver chat'));
    expect(bar.toolbar.chats, ['chat-norte proveedor']);
  });

  testWidgets('un PDF se nombra, sin dibujar una imagen que no es',
      (tester) async {
    gateway.sheetRow = sheetWith(type: 'file');
    await bar.pump(tester);
    await open(tester);
    expect(find.byType(ChatMediaThumbnail), findsNothing);
    expect(find.text('comprobante.pdf'), findsOneWidget);
    expect(find.text(r'Anotar $84.760'), findsOneWidget);
  });

  testWidgets('sin el detalle no se anota a ciegas', (tester) async {
    gateway.failure = 'sin red';
    await bar.pump(tester);
    await open(tester);
    expect(find.text('No cargó el detalle'), findsOneWidget);
    await bar.tap(tester, action);
    expect(gateway.noted, isEmpty);
    expect(find.byType(AgentTodayTransfer), findsOneWidget);
    gateway.failure = null;
    await bar.tap(tester, find.text('Reintentar'));
    expect(find.byType(ChatMediaThumbnail), findsOneWidget);
  });
}

/// La captura de una transferencia, inventada: el banco pone arriba el monto y a
/// quién.
Future<Uint8List> _receipt() async {
  const width = 540.0, height = 1080.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xFFFFFFFF));
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, 96),
      Paint()..color = const Color(0xFF14304A));
  canvas.drawCircle(const Offset(width / 2, 178), 34,
      Paint()..color = const Color(0xFF1E8E5A));
  void write(String text, double top, double size,
      {Color color = const Color(0xFF1C2733),
      FontWeight weight = FontWeight.w500}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: size,
          fontWeight: weight,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset((width - painter.width) / 2, top));
  }

  write('Banco de prueba', 30, 27, color: const Color(0xFFFFFFFF));
  write('Transferencia realizada', 236, 30, weight: FontWeight.w700);
  write(r'$84.760', 286, 58, weight: FontWeight.w800);
  write('Distribuidora Norte', 378, 28);
  write('Cuenta terminada en 0000', 424, 24, color: const Color(0xFF66727F));
  final image =
      await recorder.endRecording().toImage(width.toInt(), height.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
