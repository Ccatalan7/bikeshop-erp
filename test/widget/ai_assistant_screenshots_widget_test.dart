// Pantallazos en el asistente (lienzo aprobado el 2026-12-12): lo que se ve.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_attachments.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';

const _doubtFirstReply =
    'Ya quedó: la ficha «0» se unió al juego 23325 hoy a las 19:19.\n\n'
    'Revisado\n'
    '- Pantallazo 1 · ficha «0» · 4 en bodega · Juego/Set apagado\n'
    '- Base, ahora · 23325-L 4 · 23325-R 4 · 4 juegos';

class _ScreenshotEngine extends AIAssistantService
    implements AIAssistantImageTurnEngine {
  final List<String> textTurns = <String>[];

  @override
  bool get supportsProblemReports => true;

  @override
  Future<AIAssistantResponse> sendMessageWithImages(
    String message, {
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async =>
      const AIAssistantResponse(text: _doubtFirstReply);

  @override
  Future<AIAssistantResponse> sendMessage(
    String message, {
    List<MechanicJob>? jobs,
    CustomerService? customerService,
    InventoryService? inventoryService,
    BikeshopService? bikeshopService,
    bool jobsAreCurrentView = false,
    String? jobSummaryScopeLabel,
    PurchaseService? purchaseService,
    SalesService? salesService,
    bool allowJobCacheFallback = true,
    bool visibleJobsSourceUnavailable = false,
    TaskService? taskService,
    required AIAssistantTurnAuthority authority,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async {
    textTurns.add(message);
    return const AIAssistantResponse(text: 'Preparo el reporte.');
  }
}

AIAssistantImageAttachment _shot() {
  final image = img.Image(width: 64, height: 36);
  img.fill(image, color: img.ColorRgb8(30, 60, 90));
  return AIAssistantImageAttachment.forTest(
    Uint8List.fromList(img.encodePng(image)),
    width: 64,
    height: 36,
    mediaType: 'image/png',
  );
}

Widget _host(AIAssistantSessionService session, Brightness brightness) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AIAssistantSessionService>.value(value: session),
      ChangeNotifierProvider<AIAssistantContextService>(
          create: (_) => AIAssistantContextService()),
      ChangeNotifierProvider<WorkspaceManager>(
          create: (_) => WorkspaceManager()),
      ChangeNotifierProvider<RightToolbarService>(
          create: (_) => RightToolbarService()),
    ],
    child: MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      ),
      home: const Scaffold(
        body: SizedBox(
          width: 520,
          height: 960,
          child: AIChatPanel(
            jobs: [],
            turnServicesOverride: AIAssistantTurnServices(),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
        'la conversación muestra los pantallazos y el bloque «Revisado» '
        '(${brightness.name})', (tester) async {
      // La caja del teléfono tiene el texto en su propia línea desde el
      // 2026-12-22 y es más alta.
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 960);
      addTearDown(tester.view.reset);
      final engine = _ScreenshotEngine();
      final session = await boundAiSession(engineFactory: () => engine);
      addTearDown(session.dispose);
      await tester.pumpWidget(_host(session, brightness));
      await tester.pump();

      session.startReport(AIAssistantReportContext(
        screen: 'Productos',
        route: '/inventory/products',
        appVersion: '1.0.101+62',
        platform: 'macos',
      ));
      await tester.pump();
      // Qué contar, en etiquetas: la pantalla ya no narra.
      expect(find.text('Qué viste · Dónde · Qué esperabas · Pantallazo'),
          findsOneWidget);
      expect(find.textContaining('Cuéntame'), findsNothing);

      await session.send(
        'estaba tratando de crear el juego para unos shifter',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
        images: <AIAssistantImageAttachment>[_shot(), _shot()],
      );
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('ai-chat-user-image-0-0')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('ai-chat-user-image-0-1')), findsOneWidget);
      expect(find.bySemanticsLabel('Ver Pantallazo 2'), findsOneWidget);

      final checked = find.byKey(const ValueKey('ai-assistant-checked'));
      expect(checked, findsOneWidget);
      expect(find.descendant(of: checked, matching: find.text('Revisado')),
          findsOneWidget);
      // El pantallazo citado se ve con su miniatura; la base, con su ícono.
      expect(
        find.descendant(
            of: checked, matching: find.byType(AIAssistantImageThumb)),
        findsOneWidget,
      );
      expect(
        find.descendant(
            of: checked, matching: find.byIcon(Icons.storage_rounded)),
        findsOneWidget,
      );
      // El cierre no se repite como texto.
      expect(find.textContaining('- Base, ahora'), findsNothing);

      final reportAnyway = find.byKey(const ValueKey('ai-report-anyway'));
      expect(reportAnyway, findsOneWidget);
      expect(tester.getSize(reportAnyway).height, greaterThanOrEqualTo(44));
      await tester.tap(reportAnyway);
      await tester.pumpAndSettle();
      expect(engine.textTurns, <String>['Repórtalo igual.']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('el pantallazo se abre entero y se cierra', (tester) async {
    final engine = _ScreenshotEngine();
    final session = await boundAiSession(engineFactory: () => engine);
    addTearDown(session.dispose);
    await tester.pumpWidget(_host(session, Brightness.dark));
    await tester.pump();
    await session.send(
      '',
      services: const AIAssistantTurnServices(),
      visibleJobs: const [],
      hasVisibleJobsContext: false,
      images: <AIAssistantImageAttachment>[_shot()],
    );
    await tester.pumpAndSettle();

    // Fuera del modo reporte la conversación parte con el saludo: la
    // miniatura se busca por su nombre, no por su posición. Hay dos: la de la
    // burbuja y la de «Revisado», que cita el mismo pantallazo.
    expect(find.bySemanticsLabel('Ver Pantallazo 1'), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('Ver Pantallazo 1').first);
    await tester.pumpAndSettle();
    expect(find.text('Pantallazo 1'), findsOneWidget);
    expect(find.text('64 × 36'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('64 × 36'), findsNothing);
  });

  group('la caja del mensaje', () {
    Widget composer({
      required List<AIAssistantImageAttachment> images,
      bool attachOptionsOpen = false,
      void Function(int index)? onRemove,
    }) {
      return MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: Brightness.dark,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AIAssistantComposer(
              controller: TextEditingController(),
              focusNode: FocusNode(),
              enabled: true,
              canSend: images.isNotEmpty,
              hintText: 'Mensaje',
              images: images,
              canAttach: true,
              attachOptionsOpen: attachOptionsOpen,
              preparingImages: false,
              isListening: false,
              voiceLabel: 'Dictar un mensaje al asistente',
              voiceTooltip: 'Hablar con el asistente',
              voiceBlocked: false,
              onSend: () {},
              onToggleVoice: () {},
              onAttach: () {},
              onPickGallery: () {},
              onPickCamera: () {},
              onRemoveImage: onRemove ?? (_) {},
              onOpenImage: (_) {},
              onPasteImages: () async => false,
              onInsertedContent: (_) {},
            ),
          ),
        ),
      );
    }

    testWidgets('las miniaturas, cuántas van y quitar una', (tester) async {
      final removed = <int>[];
      await tester.pumpWidget(composer(
        images: <AIAssistantImageAttachment>[_shot(), _shot()],
        onRemove: removed.add,
      ));
      expect(find.text('2 de 4'), findsOneWidget);
      expect(find.byType(AIAssistantImageThumb), findsNWidgets(2));
      await tester.tap(find.bySemanticsLabel('Quitar pantallazo 2'));
      expect(removed, <int>[1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('en el teléfono, «Galería» y «Cámara» dentro de la caja, de 48',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tester.pumpWidget(composer(
        images: <AIAssistantImageAttachment>[_shot()],
        attachOptionsOpen: true,
      ));
      final gallery = find.byKey(const ValueKey('ai-assistant-attach-gallery'));
      final camera = find.byKey(const ValueKey('ai-assistant-attach-camera'));
      expect(gallery, findsOneWidget);
      expect(camera, findsOneWidget);
      expect(tester.getSize(gallery).height, greaterThanOrEqualTo(48));
      expect(
        tester
            .getSize(find.byKey(const ValueKey('ai-assistant-attach')))
            .height,
        48,
      );
      // El botón de quitar mide 48 aunque se vea chico.
      final remove = find.bySemanticsLabel('Quitar pantallazo 1');
      expect(tester.getSize(remove).height, greaterThanOrEqualTo(48));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('⌘V con imagen la toma y sin imagen pega el texto',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = TextEditingController();
      var hasImage = true;
      var pastedImages = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AIAssistantComposer(
            controller: controller,
            focusNode: FocusNode(),
            enabled: true,
            canSend: false,
            hintText: 'Mensaje o ⌘V para pegar',
            images: const <AIAssistantImageAttachment>[],
            canAttach: true,
            attachOptionsOpen: false,
            preparingImages: false,
            isListening: false,
            voiceLabel: 'Dictar',
            voiceTooltip: 'Hablar',
            voiceBlocked: false,
            onSend: () {},
            onToggleVoice: () {},
            onAttach: () {},
            onPickGallery: () {},
            onPickCamera: () {},
            onRemoveImage: (_) {},
            onOpenImage: (_) {},
            onPasteImages: () async {
              if (!hasImage) return false;
              pastedImages++;
              return true;
            },
            onInsertedContent: (_) {},
          ),
        ),
      ));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? <String, Object?>{'text': 'texto pegado'}
            : null,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester
          .tap(find.byKey(const ValueKey('ai-assistant-message-input')));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(pastedImages, 1);
      expect(controller.text, isEmpty);

      hasImage = false;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(controller.text, 'texto pegado');
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('sin permiso de cámara: un aviso, no un botón mudo',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'camera_access_denied'),
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final engine = _ScreenshotEngine();
    final session = await boundAiSession(engineFactory: () => engine);
    addTearDown(session.dispose);
    await tester.pumpWidget(_host(session, Brightness.light));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('ai-assistant-attach')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-assistant-attach-camera')));
    await tester.pumpAndSettle();
    expect(find.text('Sin acceso a la cámara.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('la zona para soltar dice qué acepta', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.light,
      ),
      home: const Scaffold(
        body:
            SizedBox(width: 480, height: 600, child: AIAssistantDropOverlay()),
      ),
    ));
    expect(find.text('Soltar para adjuntar'), findsOneWidget);
    expect(find.text('PNG · JPG · hasta 4'), findsOneWidget);
  });
}
