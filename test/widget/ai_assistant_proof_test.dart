import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_attachments.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/fake_transfer_receipt_service.dart';
import '../support/frame_capture.dart';
import '../support/receipt_picture.dart';

class _Dropped extends DropItemFile {
  _Dropped(super.path, this.picture);

  final Uint8List picture;

  @override
  Future<Uint8List> readAsBytes() async => picture;
}

/// Pegarle o soltarle al asistente el comprobante de una transferencia.
void main() {
  final picture = receiptPicture();
  late FakeTransferReceiptService receipts;
  late RecordingAiEngine engine;

  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  setUp(() {
    receipts = FakeTransferReceiptService(
        reading: readingOf('Tomas Vera Diaz', 118300));
    TransferReceiptService.shared = receipts;
    engine = RecordingAiEngine();
  });
  tearDown(
      () => TransferReceiptService.shared = const TransferReceiptService());

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    bool visible = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(440, 860);
    addTearDown(tester.view.reset);
    final session = await boundAiSession(engineFactory: () => engine);
    addTearDown(session.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AIAssistantSessionService>.value(value: session),
        ChangeNotifierProvider(create: (_) => AIAssistantContextService()),
        ChangeNotifierProvider(create: (_) => WorkspaceManager()),
        ChangeNotifierProvider(create: (_) => RightToolbarService()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: Scaffold(
          body: TickerMode(
            enabled: visible,
            child: const AIChatPanel(
                jobs: [], turnServicesOverride: AIAssistantTurnServices()),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  /// La imagen se reduce en otro hilo.
  Future<void> drop(WidgetTester tester, int count) async {
    await tester.runAsync(() async {
      tester.widget<DropTarget>(find.byType(DropTarget)).onDragDone!(
        DropDoneDetails(
          files: [
            for (var index = 0; index < count; index++)
              _Dropped('/tmp/comprobante$index.png', picture),
          ],
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(find.byType(AIAssistantImageThumb), findsNWidgets(count));
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-assistant-send-message')));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    final tone = brightness == Brightness.dark ? '-oscuro' : '';
    testWidgets('contesta con su ficha, y ahí mismo se anota$tone',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await open(tester, brightness: brightness);
      await drop(tester, 1);
      await say(tester, 'anota esto');
      expect(find.text('A Tomás Vera'), findsOneWidget);
      expect(find.text('Sueldo del 21 al 27 dic'), findsOneWidget);
      expect(engine.said, isEmpty);
      await captureFrame('asistente-comprobante$tone');

      await tester.tap(find.text(r'Anotar $118.300'));
      await tester.pumpAndSettle();
      expect(receipts.notes, hasLength(1));
      expect(find.text('Pago anotado'), findsOneWidget);
      expect(find.text('Guardado'), findsOneWidget);
      // En una conversación no hay qué cerrar.
      expect(find.text('Listo'), findsNothing);
      await captureFrame('asistente-anotado$tone');
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('con dos imágenes contesta el asistente', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await open(tester);
    await drop(tester, 2);
    await say(tester, 'compara estos');
    expect(engine.said, ['compara estos']);
    expect(find.text('A Tomás Vera'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('escondida bajo «Hoy», no recibe lo que se suelta',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await open(tester);
    expect(tester.widget<DropTarget>(find.byType(DropTarget)).enable, isTrue);
    await open(tester, visible: false);
    expect(tester.widget<DropTarget>(find.byType(DropTarget)).enable, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
