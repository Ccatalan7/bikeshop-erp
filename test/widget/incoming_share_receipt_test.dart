import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/widgets/incoming_share_page.dart';
import 'package:vinabike_erp/shared/services/incoming_share_service.dart';
import 'package:vinabike_erp/shared/services/ocr_file_handoff_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_transfer_receipt_service.dart';
import '../support/frame_capture.dart';
import '../support/receipt_picture.dart';

/// El comprobante desde el menú Compartir del teléfono: «Viñabike ERP».
class _Chats extends ChatProvider {
  /// Con quién se abrió un chat del equipo.
  final opened = <String>[];
  Object? openError;
  String? _active;

  @override
  List<Conversation> get conversations => const [];

  @override
  String? get activeConversationId => _active;

  @override
  Future<void> loadConversations({
    String? type,
    bool refreshContextHints = true,
  }) async {}

  @override
  Future<void> createInternalChat(String otherUserId) async {
    if (openError case final error?) throw error;
    opened.add(otherUserId);
    _active = 'chat-$otherUserId';
  }
}

void main() {
  const channel = MethodChannel('test/incoming_share_receipt');
  final picture = receiptPicture();
  late FakeTransferReceiptService service;
  late _Chats chats;
  late RightToolbarService toolbar;
  late OcrFileHandoffService ocr;
  late WorkspaceManager workspaces;

  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
    await prepareFrameCapture();
  });

  setUp(() {
    service = FakeTransferReceiptService(
        reading: readingOf('Tomas Vera Diaz', 118300));
    TransferReceiptService.shared = service;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
  });

  tearDown(() {
    TransferReceiptService.shared = const TransferReceiptService();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  /// Los archivos se leen de verdad, fuera del reloj de la prueba: abrir, medir,
  /// leer y cerrar es un turno cada uno.
  Future<void> settle(WidgetTester tester) async {
    for (var turn = 0; turn < 14; turn++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> share(
    WidgetTester tester, {
    int files = 1,
    IncomingShareTarget target = IncomingShareTarget.hub,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    late Directory temp;
    final shared = <IncomingSharedFile>[];
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('incoming_receipt_test');
      for (var index = 0; index < files; index++) {
        final file = File('${temp.path}/comprobante$index.png');
        await file.writeAsBytes(picture);
        shared.add(IncomingSharedFile(
          path: file.path,
          name: 'comprobante$index.png',
          mimeType: 'image/png',
          sizeBytes: picture.length,
        ));
      }
    });
    addTearDown(() => temp.deleteSync(recursive: true));
    chats = _Chats();
    addTearDown(chats.dispose);
    toolbar = RightToolbarService();
    ocr = OcrFileHandoffService();
    workspaces = WorkspaceManager();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ChatProvider>.value(value: chats),
        ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
        ChangeNotifierProvider<OcrFileHandoffService>.value(value: ocr),
        ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => IncomingSharePage(
                      batch: IncomingShareBatch(
                        id: 'compartido',
                        files: shared,
                        skipped: const [],
                        target: target,
                      ),
                      service:
                          IncomingShareService(channel: channel, enabled: true),
                      directoryLoader: (_) async => const [],
                    ),
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await settle(tester);
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  final hub = key('incoming-share-hub-whatsapp');
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await settle(tester);
  }

  testWidgets('un comprobante se muestra leído, y un botón anota el pago',
      (tester) async {
    await share(tester);
    expect(find.text('Comprobante'), findsOneWidget);
    expect(find.text('A Tomás Vera'), findsOneWidget);
    expect(hub, findsNothing);
    await tap(tester, find.text(r'Anotar $118.300'));
    expect(service.notes.single.option.key, 'wages:tomas-21');
    expect(service.attached, ['anotado']);
    expect(find.text('Pago anotado'), findsOneWidget);
    await tap(tester, find.text('Listo'));
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('apagado, o si no es un comprobante, el menú de siempre',
      (tester) async {
    service.on = false;
    await share(tester);
    expect(hub, findsOneWidget);
    expect(key('transfer-receipt-reading'), findsNothing);
    expect(service.looks, 0);

    service
      ..on = true
      ..reading = null;
    await tester.pumpWidget(const SizedBox());
    await share(tester);
    expect(hub, findsOneWidget);
    expect(key('transfer-receipt-reading'), findsNothing);
    expect(find.text('No se pudo leer'), findsNothing);
  });

  testWidgets('mientras lee, las cuatro opciones siguen a mano',
      (tester) async {
    service.reads = Completer<void>();
    await share(tester);
    expect(key('transfer-receipt-reading'), findsOneWidget);
    for (final name in ['whatsapp', 'files', 'expense', 'purchase']) {
      expect(key('incoming-share-hub-$name'), findsOneWidget);
    }
    service.reads!.complete();
    await settle(tester);
    expect(find.text('A Tomás Vera'), findsOneWidget);
  });

  testWidgets('quien ya tocó WhatsApp sigue ahí aunque termine de leer',
      (tester) async {
    service.reads = Completer<void>();
    await share(tester);
    await tap(tester, hub);
    expect(find.text('Enviar por WhatsApp'), findsOneWidget);
    service.reads!.complete();
    await settle(tester);
    expect(find.text('Enviar por WhatsApp'), findsOneWidget);
    expect(find.text('A Tomás Vera'), findsNothing);

    // Al volver, lo leído está esperando.
    await tap(tester, key('incoming-share-back'));
    expect(find.text('A Tomás Vera'), findsOneWidget);
  });

  testWidgets('si no se pudo leer, el menú sirve igual y se reintenta',
      (tester) async {
    service.readError = StateError('sin red');
    await share(tester);
    expect(find.text('No se pudo leer'), findsOneWidget);
    expect(hub, findsOneWidget);
    service.readError = null;
    await tap(tester, key('transfer-receipt-read-again'));
    expect(find.text('A Tomás Vera'), findsOneWidget);
  });

  testWidgets('las cuatro opciones de siempre quedan en «⋯»', (tester) async {
    await share(tester);
    await tap(tester, key('transfer-receipt-more'));
    for (final label in [
      'Enviar por WhatsApp',
      'Guardar en Archivos',
      'Registrar un gasto',
      'Factura de compra',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tap(tester, find.text('Registrar un gasto'));
    final handed = ocr.take(OcrFileHandoffTarget.quickExpense);
    expect(handed?.bytes, picture);
    expect(toolbar.activeTool, ToolbarTool.expenses);
    expect(service.notes, isEmpty);
  });

  testWidgets('lo de otra cuenta sigue al gasto de siempre con su imagen',
      (tester) async {
    service.reading = readingOf('Tomas Vera Diaz', 118300, own: false);
    await share(tester);
    await tap(tester, find.text('Completar el gasto'));
    expect(ocr.take(OcrFileHandoffTarget.quickExpense)?.bytes, picture);
    expect(service.notes, isEmpty);
  });

  testWidgets('al mandárselo queda puesto en su chat del equipo, sin salir',
      (tester) async {
    service.sendToUser = 'tomas-cuenta';
    await share(tester);
    await tap(tester, find.text(r'Anotar $118.300'));
    await tap(tester, find.text('Mandárselo a Tomás'));
    expect(chats.opened, ['tomas-cuenta']);
    final offered =
        chats.takeOfferedComposerAttachments('chat-tomas-cuenta').single;
    expect(offered.bytes, picture);
    expect(offered.isImage, isTrue);
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('a un proveedor, en su chat de WhatsApp', (tester) async {
    service
      ..reading = readingOf('IMPORTADORA AUSTRAL SPA', 164900)
      ..sendToChat = 'chat-rodados';
    await share(tester);
    expect(find.text('Pedido 48213'), findsOneWidget);
    await tap(tester, find.text(r'Anotar $164.900'));
    await tap(tester, find.text('Mandárselo a Rodados del Sur'));
    expect(chats.opened, isEmpty);
    expect(chats.takeOfferedComposerAttachments('chat-rodados'), hasLength(1));
    expect(toolbar.activeTool, ToolbarTool.supplierMessages);
  });

  testWidgets('si ese chat no abre, lo dice y el pago sigue anotado',
      (tester) async {
    service.sendToUser = 'tomas-cuenta';
    await share(tester);
    chats.openError = StateError('sin red');
    await tap(tester, find.text(r'Anotar $118.300'));
    await tap(tester, find.text('Mandárselo a Tomás'));
    expect(find.text('No se pudo abrir ese chat'), findsOneWidget);
    expect(find.text('Pago anotado'), findsOneWidget);
    expect(find.text('Mandárselo a Tomás'), findsOneWidget);
  });

  testWidgets('varias imágenes, o quien eligió WhatsApp: no se lee nada',
      (tester) async {
    await share(tester, files: 2);
    expect(hub, findsOneWidget);
    expect(service.looks, 0);
    await tester.pumpWidget(const SizedBox());
    await share(tester, target: IncomingShareTarget.whatsApp);
    expect(service.looks, 0);
  });

  for (final brightness in Brightness.values) {
    final tone = brightness == Brightness.dark ? '-oscuro' : '';
    testWidgets('capturas$tone', (tester) async {
      service.reads = Completer<void>();
      await share(tester, brightness: brightness);
      await captureFrame('compartir-leyendo$tone');
      service.reads!.complete();
      await settle(tester);
      await captureFrame('compartir-leido$tone');
      await tap(tester, key('transfer-receipt-more'));
      await captureFrame('compartir-mas$tone');
      await tester.pumpWidget(const SizedBox());

      service
        ..reads = null
        ..readError = StateError('sin red');
      await share(tester, brightness: brightness);
      await captureFrame('compartir-sin-leer$tone');
    });
  }
}
