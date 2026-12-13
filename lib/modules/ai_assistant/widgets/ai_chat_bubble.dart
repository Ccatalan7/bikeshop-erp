import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:super_clipboard/super_clipboard.dart' as clip;

import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/widgets/whatsapp_outgoing_preview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../crm/services/customer_service.dart';
import '../../inventory/services/inventory_service.dart';
import '../../purchases/services/purchase_service.dart';
import '../../sales/services/sales_service.dart';
import '../../tasks/services/task_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../models/ai_assistant_destination.dart';
import '../models/ai_assistant_image_attachment.dart';
import '../models/ai_assistant_session_state.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../services/ai_assistant_context_service.dart';
import '../services/ai_assistant_session_service.dart';
import '../services/ai_service.dart';
import 'ai_assistant_attachments.dart';
import 'ai_assistant_compact_action_tile.dart';
import 'ai_assistant_credit_meter.dart';

/// La app Debug se abrió con `open` y pide sus propios permisos de macOS
/// (`--dart-define=VINABIKE_OWN_PERMISSIONS=true`, 2026-12-04).
const bool _ownsItsPermissions = bool.fromEnvironment(
  'VINABIKE_OWN_PERMISSIONS',
);

class AIAssistantButton extends StatelessWidget {
  final List<MechanicJob> jobs;

  const AIAssistantButton({super.key, required this.jobs});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      onPressed: () {
        context.read<RightToolbarService>().openAssistant();
      },
      tooltip: 'Asistente IA',
      child: const Icon(Icons.smart_toy),
    );
  }
}

class AIChatPanel extends StatefulWidget {
  final List<MechanicJob> jobs;
  final bool embedded;
  final bool jobsAreCurrentView;
  final String? jobsScopeLabel;
  final bool allowJobCacheFallback;
  final AIAssistantTurnServices? turnServicesOverride;

  const AIChatPanel({
    super.key,
    required this.jobs,
    this.embedded = false,
    this.jobsAreCurrentView = false,
    this.jobsScopeLabel,
    this.allowJobCacheFallback = true,
    @visibleForTesting this.turnServicesOverride,
  });

  @override
  State<AIChatPanel> createState() => _AIChatPanelState();
}

class _AIChatPanelState extends State<AIChatPanel> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _inputFocus = FocusNode(debugLabel: 'ai-assistant-input');
  final ScrollController _scrollController = ScrollController();

  /// Largo del borrador ya dibujado: si crece y la persona está abajo, la
  /// lista la sigue mientras se escribe.
  int _followedDraftLength = 0;
  final SpeechToText _speechToText = SpeechToText();

  bool _isListening = false;
  bool _speechAvailable = false;
  bool _voiceSubmitPending = false;
  String? _speechLocaleId;

  /// Los pantallazos del mensaje que se está escribiendo (20261213010000),
  /// ya reducidos. Se van con el envío; un envío que no sale no los pierde.
  final List<AIAssistantImageAttachment> _pendingImages =
      <AIAssistantImageAttachment>[];

  /// Cuántas imágenes se están reduciendo: la caja muestra su lugar.
  int _preparingImages = 0;

  /// En el teléfono, el clip abre «Galería» y «Cámara» dentro de la caja.
  bool _attachOptionsOpen = false;

  /// Un archivo arrastrado está encima del panel.
  bool _dragging = false;

  /// En la web, ⌘V no pasa por el campo: llega como evento del navegador.
  clip.ClipboardEvents? _webPasteEvents;

  String? get _voiceInputBlockedReason {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      return 'El dictado por voz no está soportado en Linux con este plugin.';
    }

    // Una app Debug lanzada por `flutter run` (VS Code, un terminal) es hija
    // de quien la lanzó, y macOS le pide los permisos a ese proceso: sin sus
    // textos de permiso, cierra la app al pedir el micrófono. La sesión de
    // prueba canónica la abre con `open` (scripts/dev/native_session.sh), así
    // la app pide sus propios permisos, y la compila con esta marca.
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        kDebugMode &&
        !_ownsItsPermissions) {
      return 'En macOS, una sesión Debug lanzada por VS Code o un terminal '
          'no puede pedir permisos de voz. Ábrela con '
          'scripts/dev/native_session.sh start.';
    }

    return null;
  }

  // Opening the assistant performs no work against the server. It used to
  // kick off an embeddings backfill on mount, against an RPC that does not
  // exist in production, so every open logged a failure loop the operator
  // never asked for. Backfilling is catalog maintenance, not a side effect of
  // looking at a panel. The only thing mounting does is listen for a pasted
  // image on the web.
  /// Si la caja tiene texto: enviar se enciende con texto o con un
  /// pantallazo, y se apaga sin nada.
  bool _draftHasText = false;

  void _onDraftChanged() {
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _draftHasText && mounted) {
      setState(() => _draftHasText = hasText);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onDraftChanged);
    if (kIsWeb) {
      _webPasteEvents = clip.ClipboardEvents.instance;
      _webPasteEvents?.registerPasteEventListener(_onWebPaste);
    }
  }

  int get _remainingImageSlots =>
      AIAssistantImageAttachment.maxPerMessage -
      _pendingImages.length -
      _preparingImages;

  bool _canAttachNow(AIAssistantSessionService session) =>
      session.canSend && session.canAttachImages && _remainingImageSlots > 0;

  /// Reduce y agrega lo que llegó (pegado, soltado, elegido). Lo que no es
  /// imagen o no cabe se descarta con un aviso corto.
  Future<void> _addRawImages(List<Uint8List> raws) async {
    if (!mounted || raws.isEmpty) return;
    final session = context.read<AIAssistantSessionService>();
    if (!session.canAttachImages) return;
    final room = _remainingImageSlots;
    final accepted = raws.take(room < 0 ? 0 : room).toList();
    final skipped = raws.length - accepted.length;
    if (accepted.isEmpty) {
      _showComposerNotice(
          'Caben ${AIAssistantImageAttachment.maxPerMessage} pantallazos por mensaje.');
      return;
    }
    setState(() => _preparingImages += accepted.length);
    var unreadable = 0;
    for (final raw in accepted) {
      AIAssistantImageAttachment? image;
      try {
        image = await AIAssistantImageAttachment.fromRaw(raw);
      } catch (_) {
        image = null;
      }
      if (!mounted) return;
      setState(() {
        _preparingImages--;
        if (image != null) {
          _pendingImages.add(image);
        } else {
          unreadable++;
        }
      });
    }
    if (unreadable > 0) {
      _showComposerNotice(unreadable == 1
          ? 'Ese archivo no es una imagen PNG o JPG.'
          : '$unreadable archivos no son imágenes PNG o JPG.');
    } else if (skipped > 0) {
      _showComposerNotice(
          'Caben ${AIAssistantImageAttachment.maxPerMessage} pantallazos por mensaje.');
    }
    _inputFocus.requestFocus();
  }

  void _showComposerNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static const List<clip.FileFormat> _clipboardImageFormats = <clip.FileFormat>[
    clip.Formats.png,
    clip.Formats.jpeg,
    clip.Formats.webp,
    clip.Formats.tiff,
    clip.Formats.gif,
    clip.Formats.bmp,
  ];

  /// ⌘V con una imagen en el portapapeles (un pantallazo, o un archivo
  /// copiado en el Finder). True si la tomó; si no, el campo pega el texto.
  Future<bool> _pasteImagesFromClipboard() async {
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return false;
    final clipboard = clip.SystemClipboard.instance;
    if (clipboard == null) return false;
    final reader = await clipboard.read();
    final bytes = await _readClipboardImage(reader);
    if (bytes == null) return false;
    await _addRawImages(<Uint8List>[bytes]);
    return true;
  }

  Future<Uint8List?> _readClipboardImage(clip.ClipboardReader reader) async {
    for (final format in _clipboardImageFormats) {
      if (!reader.canProvide(format)) continue;
      final completer = Completer<Uint8List?>();
      final progress = reader.getFile(
        format,
        (file) async {
          try {
            final data = await file.readAll();
            if (!completer.isCompleted) completer.complete(data);
          } catch (_) {
            if (!completer.isCompleted) completer.complete(null);
          }
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );
      if (progress == null) continue;
      final bytes = await completer.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );
      if (bytes != null && bytes.isNotEmpty) return bytes;
    }
    return null;
  }

  /// En la web, leer el portapapeles del evento ya cancela el pegado del
  /// navegador: si no trae imagen, el texto se escribe a mano donde estaba
  /// el cursor.
  Future<void> _onWebPaste(clip.ClipboardReadEvent event) async {
    if (!mounted || !_inputFocus.hasFocus) return;
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return;
    final reader = await event.getClipboardReader();
    final bytes = await _readClipboardImage(reader);
    if (bytes != null) {
      await _addRawImages(<Uint8List>[bytes]);
      return;
    }
    if (reader.canProvide(clip.Formats.plainText)) {
      final text = await reader.readValue(clip.Formats.plainText);
      if (text != null && text.isNotEmpty && mounted) _insertText(text);
    }
  }

  void _insertText(String text) {
    final value = _controller.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final updated =
        value.text.replaceRange(selection.start, selection.end, text);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
  }

  /// El teclado del teléfono pega una imagen como contenido insertado.
  void _onInsertedContent(KeyboardInsertedContent content) {
    final data = content.data;
    if (data == null || data.isEmpty) return;
    unawaited(_addRawImages(<Uint8List>[data]));
  }

  /// El clip: en el teléfono abre «Galería» y «Cámara»; en el computador,
  /// el selector de archivos.
  Future<void> _onAttachPressed() async {
    if (aiAssistantTouchLayout()) {
      setState(() => _attachOptionsOpen = !_attachOptionsOpen);
      return;
    }
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return;
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        withData: true,
      );
    } on PlatformException {
      _showComposerNotice('Sin acceso a los archivos.');
      return;
    }
    if (result == null || !mounted) return;
    final raws = <Uint8List>[];
    for (final file in result.files) {
      final bytes = file.bytes ??
          (file.path == null ? null : await XFile(file.path!).readAsBytes());
      if (bytes != null) raws.add(bytes);
    }
    await _addRawImages(raws);
  }

  Future<void> _pickFromGallery() async {
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return;
    final picker = ImagePicker();
    final room = _remainingImageSlots;
    final List<XFile> files;
    // Un permiso negado llega como excepción: sin esto el botón no hacía
    // nada visible.
    try {
      files = room >= 2
          ? await picker.pickMultiImage(
              limit: room,
              maxWidth: AIAssistantImageAttachment.maxEdge.toDouble(),
              maxHeight: AIAssistantImageAttachment.maxEdge.toDouble(),
              imageQuality: 85,
            )
          : <XFile>[
              if (await picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: AIAssistantImageAttachment.maxEdge.toDouble(),
                maxHeight: AIAssistantImageAttachment.maxEdge.toDouble(),
                imageQuality: 85,
              )
                  case final file?)
                file,
            ];
    } on PlatformException {
      _showComposerNotice('Sin acceso a las fotos.');
      return;
    }
    if (files.isEmpty || !mounted) return;
    final raws = <Uint8List>[
      for (final file in files) await file.readAsBytes(),
    ];
    setState(() => _attachOptionsOpen = false);
    await _addRawImages(raws);
  }

  Future<void> _pickFromCamera() async {
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return;
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: AIAssistantImageAttachment.maxEdge.toDouble(),
        maxHeight: AIAssistantImageAttachment.maxEdge.toDouble(),
        imageQuality: 85,
      );
    } on PlatformException {
      _showComposerNotice('Sin acceso a la cámara.');
      return;
    }
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    setState(() => _attachOptionsOpen = false);
    await _addRawImages(<Uint8List>[bytes]);
  }

  Future<void> _onFilesDropped(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final session = context.read<AIAssistantSessionService>();
    if (!_canAttachNow(session)) return;
    final raws = <Uint8List>[];
    for (final file in details.files) {
      final name = file.name.toLowerCase();
      if (!_imageFileName.hasMatch(name) &&
          !(file.mimeType ?? '').startsWith('image/')) {
        continue;
      }
      raws.add(await file.readAsBytes());
    }
    if (raws.isEmpty) {
      _showComposerNotice('Sólo se adjuntan imágenes PNG o JPG.');
      return;
    }
    await _addRawImages(raws);
  }

  static final RegExp _imageFileName =
      RegExp(r'\.(png|jpe?g|webp|gif|bmp|tiff?|heic)$');

  void _removePendingImage(int index) {
    if (index < 0 || index >= _pendingImages.length) return;
    setState(() => _pendingImages.removeAt(index));
  }

  void _openImage(AIAssistantImageAttachment image, String title) {
    unawaited(showAIAssistantImageViewer(context, image, title: title));
  }

  /// El pantallazo N de la conversación: se cuentan en orden, como los
  /// numera el servidor para el modelo y para el reporte.
  AIAssistantImageAttachment? _screenshotAt(
    List<AIAssistantTranscriptEntry> transcript,
    int number,
  ) {
    if (number < 1) return null;
    var seen = 0;
    for (final entry in transcript) {
      if (entry.role != AIAssistantTranscriptRole.user) continue;
      if (number <= seen + entry.images.length) {
        return entry.images[number - seen - 1];
      }
      seen += entry.images.length;
    }
    return null;
  }

  /// El número del primer pantallazo de una entrada, para ver sus
  /// miniaturas con el mismo número que usa el asistente.
  int _firstScreenshotNumber(
    List<AIAssistantTranscriptEntry> transcript,
    int entryIndex,
  ) {
    var seen = 0;
    for (var index = 0;
        index < entryIndex && index < transcript.length;
        index++) {
      final entry = transcript[index];
      if (entry.role == AIAssistantTranscriptRole.user) {
        seen += entry.images.length;
      }
    }
    return seen + 1;
  }

  /// Performs the effect registered for a verified card.
  ///
  /// The card supplies an identifier from a closed set; the resolver owns the
  /// route table and the toolbar table. An unregistered identifier produces no
  /// effect at all rather than a guessed route.
  /// El texto exacto que recibirá el cliente, armado con los MISMOS valores
  /// que usará el envío: su nombre, el del negocio y el de quien tiene la
  /// sesión abierta. Devuelve null si falta algo y la tarjeta cae a lo que
  /// mandó el servidor.
  /// Continuaciones que una tarjeta puede ofrecer, por su identificador.
  ///
  /// El catálogo vive **en el cliente** a propósito: la tarjeta la arma el
  /// servidor a partir de lo que devolvió una herramienta, así que dejar que
  /// traiga el texto sería dejar que algo de afuera escriba un mensaje en
  /// nombre del operador. El servidor elige cuál continuación ofrecer; qué
  /// dice, lo decide esta lista.
  static const Map<String, String> _followUpPrompts = <String, String>{
    'restock_by_supplier':
        'Agrupa por proveedor lo que tengo que reponer, y dime qué pedirle '
            'a cada uno.',
    'restock_only_moving':
        'Muéstrame sólo lo que necesito reponer y que además se haya vendido '
            'en los últimos 90 días.',
    'collections_priority':
        'De lo que me deben, ¿a quién le cobro primero? Ordénalo por monto y '
            'por cuánto lleva vencido.',
    'collections_contact':
        'Contacta al cliente que más me debe por su factura vencida.',
    'sales_top_customers': '¿Quién me compró más en ese mismo período?',
    'sales_compare_previous':
        'Compara ese período con el anterior: vendido, cobrado y cantidad de '
            'facturas.',
    'workshop_blockers':
        'De esos trabajos, ¿cuáles están frenados y por qué? Separa los que '
            'esperan repuestos, los que esperan aprobación y los en pausa.',
    'workshop_notify_ready':
        'Contacta al cliente del primer trabajo de esa lista para avisarle '
            'cómo va su bicicleta.',
    'tasks_overdue_first':
        'De esas tareas, ¿cuáles están atrasadas? Ordénalas por fecha de '
            'vencimiento, primero las más vencidas.',
  };

  Future<String?> _previewCardOption(
    AIAssistantActionCard card,
    AIAssistantCardOption option,
  ) async {
    if (card.optionKind != 'whatsapp_template') return null;
    final customerId = card.entityRef?.id;
    if (customerId == null) return null;
    final template = WhatsAppService.customerTemplateOptions
        .where((candidate) => candidate.defaultTemplateName == option.id)
        .firstOrNull;
    if (template == null) return null;
    final service = WhatsAppService();
    final contact = await service.customerContactForAssistant(customerId);
    if (contact == null) return null;
    return service.buildTemplatePreviewText(
      option: template,
      // El saludo de su ficha («Cómo saludarle»), el mismo del envío.
      customerName: contact.greeting,
      greetingIsChosen: true,
      businessName: contact.businessName,
      agentName: contact.agentName,
    );
  }

  /// Se llama sólo cuando el operador ya revisó el texto en la tarjeta y
  /// apretó Enviar. La revisión vive en el chat, no en un diálogo del sistema:
  /// lo que hay que poder juzgar es cómo le llegará el mensaje al cliente.
  Future<void> _handleCardOption(
    AIAssistantActionCard card,
    AIAssistantCardOption option,
  ) async {
    if (card.optionKind == 'follow_up') {
      final prompt = _followUpPrompts[option.id];
      // Un id que este cliente no conoce no hace nada. Es la misma disciplina
      // que las plantillas: lista cerrada acá, elección allá.
      if (prompt == null) return;
      await _sendMessage(overrideText: prompt, fromComposer: false);
      return;
    }
    if (card.optionKind != 'whatsapp_template') return;
    final customerId = card.entityRef?.id;
    if (customerId == null) return;
    final template = WhatsAppService.customerTemplateOptions
        .where((candidate) => candidate.defaultTemplateName == option.id)
        .firstOrNull;
    if (template == null) return;

    final service = WhatsAppService();
    final contact = await service.customerContactForAssistant(customerId);
    if (!mounted) return;
    if (contact == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ese cliente no tiene teléfono registrado.'),
        ),
      );
      return;
    }

    final receipt = await service.sendTemplateMessage(
      option: template,
      customerPhone: contact.phone,
      customerName: contact.greeting,
      greetingIsChosen: true,
      // Sin esto, una plantilla que se presenta por persona sale firmada como
      // «parte del equipo» en vez de con el nombre del operador.
      agentName: contact.agentName,
      contextType: 'customer',
      contextId: customerId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          receipt.isSuccess
              ? 'Mensaje enviado a ${contact.name}.'
              : 'No se pudo enviar. Revisa la conversación.',
        ),
      ),
    );
  }

  void _handleCard(AIAssistantActionCard card) {
    final inventoryList = card.inventoryListRef;
    if (inventoryList != null) {
      final inventoryService = widget.turnServicesOverride?.inventoryService ??
          context.read<InventoryService>();
      inventoryService.applyExternalSearch(
        // A complete server projection is an exact ID selection, not a local
        // keyword search. Keep the search box empty so the Product List does
        // not misrepresent structured category/spec filtering as typed text.
        inventoryList.entityIds == null ? inventoryList.query : '',
        matchedProductIds: inventoryList.entityIds,
        stockFilter: switch (inventoryList.availability) {
          AIAssistantInventoryAvailability.any =>
            InventoryExternalStockFilter.any,
          AIAssistantInventoryAvailability.inStock =>
            InventoryExternalStockFilter.inStock,
          AIAssistantInventoryAvailability.lowStock =>
            InventoryExternalStockFilter.lowStock,
          AIAssistantInventoryAvailability.outOfStock =>
            InventoryExternalStockFilter.outOfStock,
        },
      );
    }
    final workspaceManager = context.read<WorkspaceManager>();
    final toolbar = context.read<RightToolbarService>();
    final resolver = AIAssistantDestinationResolver(
      navigateWorkspace: (route) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          workspaceManager.openRouteInWorkspace(route);
        });
      },
      openToolbarTool: toolbar.openTool,
    );

    final dispatched = resolver.dispatch(
      card.destination,
      entityRef: card.entityRef,
    );
    if (!dispatched && !kReleaseMode) {
      debugPrint(
        '🧭 [AIChatPanel] Card destination ${card.destination} has no '
        'compatible registered effect; '
        'ignored.',
      );
    }
  }

  /// «Reportar un problema»: una conversación nueva que lleva dónde estaba
  /// quien reporta. La pantalla es la que se ve en su pestaña.
  Future<void> _startReport() async {
    final session = context.read<AIAssistantSessionService>();
    final workspace = context.read<WorkspaceManager>().activeWorkspace;
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    final build = info.buildNumber.trim();
    final version = build.isEmpty || !RegExp(r'^[0-9]{1,6}$').hasMatch(build)
        ? info.version
        : '${info.version}+$build';
    final route = (workspace?.currentRoute ?? '').trim();
    final title = (workspace?.title ?? '').trim();
    await _stopListening(sendTranscript: false);
    if (!mounted) return;
    _controller.clear();
    session.startReport(
      AIAssistantReportContext(
        screen: title.isEmpty ? 'ERP' : title,
        route: route.startsWith('/') ? route : '/',
        appVersion: version,
        platform: _reportPlatform(),
      ),
    );
  }

  static String _reportPlatform() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.fuchsia => 'linux',
    };
  }

  /// Un atajo del reporte deja el comienzo escrito; lo demás lo dice la
  /// persona. Nunca se envía solo: un «Algo falla» sin más no le sirve a
  /// nadie.
  void _prefillReport(String opener) {
    final text = '$opener: ';
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    // Quien toca un atajo sigue escribiendo: el cursor queda en el campo.
    _inputFocus.requestFocus();
  }

  void _openReports() {
    final workspaceManager = context.read<WorkspaceManager>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      workspaceManager.openRouteInWorkspace('/reportes');
    });
  }

  /// Hands the turn to the session service, which is the only sequencer.
  ///
  /// The panel no longer keeps its own message list. Transcript and model
  /// input come from one place, so the two cannot drift apart the way they did
  /// when closing the panel emptied the visible thread while the engine kept
  /// answering from it.
  /// [fromComposer] es lo que la persona armó en la caja (escrito o
  /// dictado): lleva los pantallazos adjuntos. Una continuación de una
  /// tarjeta, o «Reportar igual», no se los lleva.
  Future<void> _sendMessage({
    String? overrideText,
    bool fromComposer = true,
  }) async {
    final session = context.read<AIAssistantSessionService>();
    if (!session.canSend) return;
    // Una imagen que todavía se está reduciendo no se deja atrás.
    if (fromComposer && _preparingImages > 0) return;

    final text = (overrideText ?? _controller.text).trim();
    final images = fromComposer
        ? List<AIAssistantImageAttachment>.of(_pendingImages)
        : const <AIAssistantImageAttachment>[];
    if (text.isEmpty && images.isEmpty) return;

    await _stopListening(sendTranscript: false);
    if (!mounted) return;

    _controller.clear();
    if (fromComposer) {
      setState(() {
        _pendingImages.clear();
        _attachOptionsOpen = false;
      });
    }
    _scrollToBottom();

    final aiContext = context.read<AIAssistantContextService>();
    final services = widget.turnServicesOverride ??
        AIAssistantTurnServices(
          customerService: context.read<CustomerService>(),
          inventoryService: context.read<InventoryService>(),
          bikeshopService: context.read<BikeshopService>(),
          purchaseService: context.read<PurchaseService>(),
          salesService: context.read<SalesService>(),
          taskService: context.read<TaskService>(),
        );
    final transcriptLengthBefore = session.transcript.length;

    await session.send(
      text,
      services: services,
      visibleJobs: widget.jobs,
      hasVisibleJobsContext: aiContext.hasVisibleJobsContext,
      visibleJobsScopeLabel: widget.jobsScopeLabel,
      jobsAreCurrentView: widget.jobsAreCurrentView,
      allowJobCacheFallback: widget.allowJobCacheFallback,
      images: images,
    );

    if (mounted) {
      _scrollToBottom();
      final transcript = session.transcript;
      if (transcript.length > transcriptLengthBefore) {
        final newAssistantTurns = transcript
            .skip(transcriptLengthBefore)
            .where((entry) => entry.role == AIAssistantTranscriptRole.assistant)
            .toList(growable: false);
        if (newAssistantTurns.length == 1) {
          final autoOpenCards = newAssistantTurns.single.cards
              .where((card) => card.inventoryListRef?.autoOpen == true)
              .toList(growable: false);
          if (autoOpenCards.length == 1) {
            _handleCard(autoOpenCards.single);
          }
        }
      }
    }
  }

  Future<bool> _ensureSpeechReady() async {
    if (_speechAvailable) {
      return true;
    }

    final available = await _speechToText.initialize(
      onStatus: _handleSpeechStatus,
      onError: _handleSpeechError,
      debugLogging: kDebugMode,
    );

    String? localeId;
    if (available) {
      final locales = await _speechToText.locales();
      localeId = _pickPreferredLocale(locales);
    }

    if (mounted) {
      setState(() {
        _speechAvailable = available;
        _speechLocaleId = localeId;
      });
    }

    return available;
  }

  Future<void> _toggleVoiceInput() async {
    final blockedReason = _voiceInputBlockedReason;
    if (blockedReason != null) {
      _showVoiceMessage(blockedReason);
      return;
    }

    if (!context.read<AIAssistantSessionService>().canSend) {
      return;
    }

    if (_isListening) {
      await _stopListening(sendTranscript: true);
      return;
    }

    final available = await _ensureSpeechReady();
    if (!available) {
      _showVoiceMessage(
        'No pude habilitar el dictado por voz en este dispositivo.',
      );
      return;
    }

    final started = await _speechToText.listen(
      onResult: _handleSpeechResult,
      pauseFor: const Duration(seconds: 3),
      listenFor: const Duration(minutes: 1),
      localeId: _speechLocaleId,
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: true,
      ),
    );

    if (!started) {
      _showVoiceMessage('No pude iniciar la grabación por voz.');
      return;
    }

    if (mounted) {
      setState(() {
        _isListening = true;
        _voiceSubmitPending = true;
      });
    }
  }

  Future<void> _stopListening({required bool sendTranscript}) async {
    _voiceSubmitPending = sendTranscript;

    if (!_speechToText.isListening) {
      _finishVoiceSubmissionIfNeeded();
      if (mounted && _isListening) {
        setState(() {
          _isListening = false;
        });
      }
      return;
    }

    await _speechToText.stop();

    if (mounted) {
      setState(() {
        _isListening = false;
      });
    }
  }

  void _handleSpeechStatus(String status) {
    final isListeningNow = status.toLowerCase() == 'listening';

    if (mounted && _isListening != isListeningNow) {
      setState(() {
        _isListening = isListeningNow;
      });
    }

    if (!isListeningNow) {
      _finishVoiceSubmissionIfNeeded();
    }
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    if (mounted) {
      setState(() {
        _isListening = false;
      });
    }

    if (error.permanent) {
      _showVoiceMessage(
        'El reconocimiento de voz fue bloqueado o no está disponible.',
      );
      return;
    }

    _showVoiceMessage(
        'Hubo un problema al escuchar tu audio. Intenta de nuevo.');
  }

  void _handleSpeechResult(SpeechRecognitionResult result) {
    final spokenText = result.recognizedWords.trim();
    if (spokenText.isEmpty) return;

    _controller.value = TextEditingValue(
      text: spokenText,
      selection: TextSelection.collapsed(offset: spokenText.length),
    );

    if (result.finalResult) {
      _finishVoiceSubmissionIfNeeded();
    }
  }

  void _finishVoiceSubmissionIfNeeded() {
    if (!_voiceSubmitPending) {
      return;
    }

    _voiceSubmitPending = false;
    final transcript = _controller.text.trim();
    if (transcript.isEmpty) {
      return;
    }

    unawaited(_sendMessage(overrideText: transcript));
  }

  String? _pickPreferredLocale(List<LocaleName> locales) {
    const preferredLocales = [
      'es_CL',
      'es-CL',
      'es_ES',
      'es-ES',
      'es_MX',
      'es-MX',
      'es_US',
      'es-US',
      'es',
      'en_US',
      'en-US',
    ];

    for (final preferred in preferredLocales) {
      for (final locale in locales) {
        if (locale.localeId == preferred) {
          return locale.localeId;
        }
      }
    }

    return locales.isNotEmpty ? locales.first.localeId : null;
  }

  void _showVoiceMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    _webPasteEvents?.unregisterPasteEventListener(_onWebPaste);
    _controller.removeListener(_onDraftChanged);
    _speechToText.stop();
    _scrollController.dispose();
    _inputFocus.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Why the composer is closed, in the operator's words. Never shows data
  /// from a previous authority.
  static String _composerBlockedHint(AIAssistantSessionStatus status) {
    switch (status) {
      case AIAssistantSessionStatus.signedOut:
        return 'Inicia sesión para usar el asistente.';
      case AIAssistantSessionStatus.resolving:
        return 'Preparando tu sesión...';
      case AIAssistantSessionStatus.unavailable:
        return 'No pude confirmar tu taller. Vuelve a entrar para usar el asistente.';
      case AIAssistantSessionStatus.ready:
        return 'Pregunta o pide algo al asistente...';
    }
  }

  /// Mientras la respuesta se escribe, la lista baja con ella, salvo que la
  /// persona haya subido a leer algo anterior.
  void _followLiveTurn(AIAssistantSessionService session) {
    final length = session.isSending ? session.turnDraft.length : 0;
    if (length == _followedDraftLength) return;
    _followedDraftLength = length;
    if (length == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.maxScrollExtent - position.pixels < 160) {
        _scrollController.jumpTo(position.maxScrollExtent);
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = context.watch<AIAssistantSessionService>();
    final transcript = session.transcript;
    _followLiveTurn(session);
    final touch = aiAssistantTouchLayout();
    final canAttach = session.canAttachImages;
    final pasteShortcut = aiAssistantPasteShortcutLabel();
    final hasDraft = _controller.text.trim().isNotEmpty;
    final canSendDraft = session.canSend &&
        _preparingImages == 0 &&
        (hasDraft || _pendingImages.isNotEmpty);
    // «Reportar igual» va bajo la última respuesta del reporte que cerró con
    // «Revisado» sin preparar el reporte: quien igual quiere reportar no
    // tiene que escribirlo.
    final reportAnywayIndex = _reportAnywayIndex(session, transcript);

    final panel = Container(
      width: widget.embedded ? double.infinity : 400,
      decoration: widget.embedded
          ? null
          : BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              border: Border(
                left: BorderSide(color: theme.dividerColor),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  offset: const Offset(-2, 0),
                  blurRadius: 10,
                )
              ],
            ),
      padding: EdgeInsets.all(widget.embedded ? 12 : 16),
      child: Column(
        children: [
          if (!widget.embedded) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.smart_toy, color: theme.primaryColor),
                    const SizedBox(width: 8),
                    const Text(
                      'Asistente Taller',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    context.read<RightToolbarService>().close();
                  },
                ),
              ],
            ),
            const Divider(),
          ],
          const AIAssistantCreditMeter(),
          _ReportModeBar(
            session: session,
            onStart: _startReport,
            onStop: session.stopReport,
            onOpenReports: _openReports,
          ),
          if (session.isReporting && transcript.isEmpty)
            _ReportIntro(onPick: _prefillReport),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ListView.builder(
                    controller: _scrollController,
                    // La pregunta en curso es una burbuja más al final: dice
                    // qué se está revisando y, después, la respuesta mientras
                    // se escribe.
                    itemCount: transcript.length + (session.isSending ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == transcript.length) {
                        return _LiveAssistantTurn(
                          status: session.turnStatus,
                          draft: session.turnDraft,
                        );
                      }
                      final msg = transcript[index];
                      if (msg.role == AIAssistantTranscriptRole.user) {
                        return _UserTurn(
                          key: ValueKey<String>('ai-chat-user-turn-$index'),
                          index: index,
                          message: msg,
                          firstScreenshotNumber:
                              _firstScreenshotNumber(transcript, index),
                          onOpenImage: _openImage,
                        );
                      }
                      final byline = session.runMetaFor(msg.runId)?.byline;
                      final reply =
                          msg.role == AIAssistantTranscriptRole.assistant
                              ? AIAssistantCheckedReply.parse(msg.text)
                              : AIAssistantCheckedReply(
                                  body: msg.text, rows: const []);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Container(
                              key: ValueKey(
                                  'ai-chat-${msg.role.name}-bubble-$index'),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: _AssistantMessageBody(
                                message: msg,
                                bodyText: reply.body,
                                checkedRows: reply.rows,
                                screenshotAt: (number) =>
                                    _screenshotAt(transcript, number),
                                onOpenImage: _openImage,
                                onCard: _handleCard,
                                canResolveApproval: session.canResolveApproval,
                                approvalInFlightId: session.approvalInFlightId,
                                approvalDecisionInFlight:
                                    session.approvalDecisionInFlight,
                                approvalErrorFor: session.approvalErrorFor,
                                onApproval: session.resolveApproval,
                                onOption: _handleCardOption,
                                onOptionPreview: _previewCardOption,
                              ),
                            ),
                            if (index == reportAnywayIndex)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: TextButton(
                                  key: const ValueKey<String>(
                                      'ai-report-anyway'),
                                  onPressed: session.canSend
                                      ? () => unawaited(_sendMessage(
                                            overrideText: 'Repórtalo igual.',
                                            fromComposer: false,
                                          ))
                                      : null,
                                  style: TextButton.styleFrom(
                                    minimumSize: Size(0, touch ? 48 : 44),
                                    foregroundColor: scheme.onSurfaceVariant,
                                    textStyle: theme.textTheme.labelLarge
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  child: const Text('Reportar igual'),
                                ),
                              ),
                            if (byline != null)
                              Padding(
                                padding: const EdgeInsets.only(left: 2, top: 4),
                                child: Text(
                                  byline,
                                  key:
                                      ValueKey<String>('ai-chat-byline-$index'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_dragging && canAttach)
                  const Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: AIAssistantDropOverlay(),
                    ),
                  ),
              ],
            ),
          ),
          if (_isListening)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.18),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.mic_rounded, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Escuchando...',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          AIAssistantComposer(
            controller: _controller,
            focusNode: _inputFocus,
            enabled: session.canSend,
            canSend: canSendDraft,
            hintText: !session.canSend
                ? _composerBlockedHint(session.status)
                : pasteShortcut != null && canAttach
                    ? 'Mensaje o $pasteShortcut para pegar'
                    : 'Mensaje',
            images:
                List<AIAssistantImageAttachment>.unmodifiable(_pendingImages),
            canAttach: canAttach,
            attachOptionsOpen: _attachOptionsOpen,
            preparingImages: _preparingImages > 0,
            isListening: _isListening,
            voiceLabel: _isListening
                ? 'Detener el dictado y enviar el audio'
                : 'Dictar un mensaje al asistente',
            voiceTooltip: _isListening
                ? 'Detener y enviar audio'
                : (_voiceInputBlockedReason ?? 'Hablar con el asistente'),
            voiceBlocked: _voiceInputBlockedReason != null,
            onSend: () => unawaited(_sendMessage()),
            onToggleVoice: () => unawaited(_toggleVoiceInput()),
            onAttach: () => unawaited(_onAttachPressed()),
            onPickGallery: () => unawaited(_pickFromGallery()),
            onPickCamera: () => unawaited(_pickFromCamera()),
            onRemoveImage: _removePendingImage,
            onOpenImage: (image) => _openImage(
              image,
              'Pantallazo ${_pendingImages.indexOf(image) + 1}',
            ),
            onPasteImages: _pasteImagesFromClipboard,
            onInsertedContent: _onInsertedContent,
          ),
          if (!touch && canAttach && _pendingImages.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${pasteShortcut ?? '⌘V'} pega · arrastrar al panel · PNG o JPG',
                  key: const ValueKey<String>('ai-assistant-attach-hint'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // Soltar archivos sobre el panel: sólo en el computador y con un motor
    // que lleva imágenes.
    if (touch || !canAttach) return panel;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) => unawaited(_onFilesDropped(details)),
      child: panel,
    );
  }

  /// La respuesta bajo la que va «Reportar igual», o -1.
  int _reportAnywayIndex(
    AIAssistantSessionService session,
    List<AIAssistantTranscriptEntry> transcript,
  ) {
    if (!session.isReporting || session.isSending) return -1;
    for (var index = transcript.length - 1; index >= 0; index--) {
      final entry = transcript[index];
      if (entry.role == AIAssistantTranscriptRole.notice) continue;
      if (entry.role != AIAssistantTranscriptRole.assistant) return -1;
      final preparedReport = entry.cards.any((card) =>
          card.approvalRef != null || card.kind.startsWith('problem_report'));
      if (preparedReport) return -1;
      return AIAssistantCheckedReply.parse(entry.text).rows.isEmpty
          ? -1
          : index;
    }
    return -1;
  }
}

/// Lo que escribió la persona: sus pantallazos arriba (con el número que les
/// da el asistente) y el texto abajo.
class _UserTurn extends StatelessWidget {
  const _UserTurn({
    super.key,
    required this.index,
    required this.message,
    required this.firstScreenshotNumber,
    required this.onOpenImage,
  });

  final int index;
  final AIAssistantTranscriptEntry message;
  final int firstScreenshotNumber;
  final void Function(AIAssistantImageAttachment image, String title)
      onOpenImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final images = message.images;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          key: ValueKey<String>('ai-chat-user-bubble-$index'),
          constraints: const BoxConstraints(maxWidth: 392),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(14),
              bottomLeft: Radius.circular(14),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (images.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var position = 0; position < images.length; position++)
                      AIAssistantImageThumb(
                        key: ValueKey<String>(
                            'ai-chat-user-image-$index-$position'),
                        image: images[position],
                        width: 120,
                        height: 68,
                        radius: 8,
                        semanticLabel:
                            'Pantallazo ${firstScreenshotNumber + position}',
                        onOpen: () => onOpenImage(
                          images[position],
                          'Pantallazo ${firstScreenshotNumber + position}',
                        ),
                      ),
                  ],
                ),
              if (images.isNotEmpty && message.text.trim().isNotEmpty)
                const SizedBox(height: 9),
              if (message.text.trim().isNotEmpty)
                Text(
                  message.text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La respuesta mientras se arma (2026-12-05): primero qué está haciendo
/// («Buscando en internet…»), después el texto a medida que se escribe, con
/// el mismo dibujo que tendrá la respuesta final para que el reemplazo no
/// salte.
class _LiveAssistantTurn extends StatelessWidget {
  const _LiveAssistantTurn({required this.status, required this.draft});

  final String? status;
  final String draft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final writing = draft.trim().isNotEmpty;
    final label = status ?? 'Pensando…';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      alignment: Alignment.centerLeft,
      child: Container(
        key: const ValueKey<String>('ai-chat-live-turn'),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        constraints: const BoxConstraints(maxWidth: 460),
        child: writing
            ? MarkdownBody(
                data: AIAssistantCheckedReply.parse(draft).body,
                styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                  p: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    height: 1.5,
                  ),
                ),
              )
            : Semantics(
                liveRegion: true,
                label: label,
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _WorkingDots(color: scheme.primary),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        key: const ValueKey<String>('ai-chat-live-status'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Tres puntos que laten mientras el asistente trabaja. Con movimiento
/// reducido quedan quietos.
class _WorkingDots extends StatefulWidget {
  const _WorkingDots({required this.color});

  final Color color;

  @override
  State<_WorkingDots> createState() => _WorkingDotsState();
}

class _WorkingDotsState extends State<_WorkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(3, (dot) {
            // Cada punto sube y baja un tercio de ciclo después del anterior.
            final phase = (_controller.value - dot / 3) % 1;
            final pulse = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
            return Padding(
              padding: EdgeInsets.only(left: dot == 0 ? 0 : 4),
              child: Opacity(
                opacity: 0.35 + 0.65 * pulse,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: widget.color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class _AssistantMessageBody extends StatelessWidget {
  const _AssistantMessageBody({
    required this.message,
    required this.bodyText,
    required this.checkedRows,
    required this.screenshotAt,
    required this.onOpenImage,
    required this.onCard,
    required this.canResolveApproval,
    required this.approvalInFlightId,
    required this.approvalDecisionInFlight,
    required this.approvalErrorFor,
    required this.onApproval,
    required this.onOption,
    required this.onOptionPreview,
  });

  final AIAssistantTranscriptEntry message;

  /// La respuesta sin su cierre «Revisado», que se dibuja aparte.
  final String bodyText;
  final List<AIAssistantCheckedRow> checkedRows;
  final AIAssistantImageAttachment? Function(int number) screenshotAt;
  final void Function(AIAssistantImageAttachment image, String title)
      onOpenImage;
  final void Function(AIAssistantActionCard card) onCard;
  final bool Function(AIAssistantActionCard card) canResolveApproval;
  final String? approvalInFlightId;
  final AIAssistantApprovalDecision? approvalDecisionInFlight;
  final String? Function(String approvalId) approvalErrorFor;
  final Future<void> Function(
    AIAssistantActionCard card,
    AIAssistantApprovalDecision decision,
  ) onApproval;
  final void Function(
    AIAssistantActionCard card,
    AIAssistantCardOption option,
  ) onOption;
  final Future<String?> Function(
    AIAssistantActionCard card,
    AIAssistantCardOption option,
  ) onOptionPreview;

  void _openSourceInEmbeddedBrowser(BuildContext context, String? href) {
    final uri = Uri.tryParse(href?.trim() ?? '');
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return;
    }

    context.read<WorkspaceManager>().openBrowserWorkspace(uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNotice = message.role == AIAssistantTranscriptRole.notice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bodyText.trim().isNotEmpty)
          if (isNotice)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    message.text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          else
            MarkdownBody(
              data: bodyText,
              styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                p: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  height: 1.5,
                ),
              ),
              onTapLink: (_, href, __) =>
                  _openSourceInEmbeddedBrowser(context, href),
            ),
        if (checkedRows.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: bodyText.trim().isEmpty ? 0 : 12),
            child: AIAssistantCheckedBlock(
              rows: checkedRows,
              screenshotAt: screenshotAt,
              onOpenImage: onOpenImage,
            ),
          ),
        if (message.cards.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
                top: bodyText.trim().isEmpty && checkedRows.isEmpty ? 0 : 10),
            child: Column(
              children: message.cards
                  .map((card) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _AssistantActionCard(
                          card: card,
                          onTap: () => onCard(card),
                          approvalEnabled: canResolveApproval(card),
                          approvalBusy:
                              card.approvalRef?.id == approvalInFlightId,
                          approvalDecisionInFlight:
                              card.approvalRef?.id == approvalInFlightId
                                  ? approvalDecisionInFlight
                                  : null,
                          approvalError: card.approvalRef == null
                              ? null
                              : approvalErrorFor(card.approvalRef!.id),
                          onApproval: (decision) => onApproval(card, decision),
                          onOption: (option) => onOption(card, option),
                          onOptionPreview: (option) =>
                              onOptionPreview(card, option),
                        ),
                      ))
                  .toList(),
            ),
          ),
      ],
    );
  }
}

class _AssistantActionCard extends StatefulWidget {
  const _AssistantActionCard({
    required this.card,
    required this.onTap,
    required this.approvalEnabled,
    required this.approvalBusy,
    required this.approvalDecisionInFlight,
    required this.approvalError,
    required this.onApproval,
    required this.onOption,
    required this.onOptionPreview,
  });

  final AIAssistantActionCard card;
  final VoidCallback onTap;
  final void Function(AIAssistantCardOption option) onOption;

  /// Devuelve el texto EXACTO que se enviará, resuelto con los mismos valores
  /// que usa el envío: cliente, negocio y quien tiene la sesión abierta.
  final Future<String?> Function(AIAssistantCardOption option) onOptionPreview;
  final bool approvalEnabled;
  final bool approvalBusy;
  final AIAssistantApprovalDecision? approvalDecisionInFlight;
  final String? approvalError;
  final Future<void> Function(AIAssistantApprovalDecision decision) onApproval;

  @override
  State<_AssistantActionCard> createState() => _AssistantActionCardState();
}

class _AssistantActionCardState extends State<_AssistantActionCard> {
  /// La opción que el operador está revisando. Elegir no envía: abre esta
  /// revisión, y sólo «Enviar» ejecuta.
  AIAssistantCardOption? _reviewing;
  String? _reviewText;

  /// Elegir abre la revisión; nunca envía. El texto se pide resuelto para que
  /// sea el mismo que recibirá el cliente, no una aproximación.
  /// Sólo se revisa antes de ejecutar lo que sale del taller. Una plantilla
  /// llega a un cliente y no se puede deshacer; una continuación sólo le
  /// vuelve a preguntar al asistente, así que exigirle confirmación agrega un
  /// clic y no protege de nada.
  bool get _optionNeedsReview => widget.card.optionKind == 'whatsapp_template';

  Future<void> _choose(AIAssistantCardOption option) async {
    if (!_optionNeedsReview) {
      widget.onOption(option);
      return;
    }
    await _review(option);
  }

  Future<void> _review(AIAssistantCardOption option) async {
    if (_reviewing?.id == option.id) {
      setState(() {
        _reviewing = null;
        _reviewText = null;
      });
      return;
    }
    setState(() {
      _reviewing = option;
      _reviewText = null;
    });
    final text = await widget.onOptionPreview(option);
    if (!mounted || _reviewing?.id != option.id) return;
    setState(() => _reviewText = text ?? option.description ?? option.label);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final onTap = widget.onTap;
    final onOption = widget.onOption;
    final approvalEnabled = widget.approvalEnabled;
    final approvalBusy = widget.approvalBusy;
    final approvalDecisionInFlight = widget.approvalDecisionInFlight;
    final approvalError = widget.approvalError;
    final onApproval = widget.onApproval;
    if (card.inventoryListRef != null) {
      return AIAssistantCompactActionTile(card: card, onTap: onTap);
    }
    final approval = card.approvalRef;
    if (card.kind == 'problem_report_preview' && approval != null) {
      return _ProblemReportPreviewCard(
        card: card,
        approval: approval,
        enabled: approvalEnabled,
        busy: approvalBusy,
        decisionInFlight: approvalDecisionInFlight,
        error: approvalError,
        onDecision: onApproval,
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = _accentFor(card.kind, theme);
    // The card used to be tinted white regardless of theme, so in dark mode a
    // panel of white islands sat inside the app's dark chrome. The surface now
    // comes from the scheme and the accent only tints it, which keeps the
    // per-kind cue in both brightnesses.
    final surface = scheme.surfaceContainerHigh;
    final background =
        Color.alphaBlend(accent.withValues(alpha: 0.08), surface);
    // The accent is decorative only — tint, border, shadow, icon wash. It used
    // to paint the eyebrow, the icon, the CTA and its arrow, and those hues
    // were chosen against a white card: `job` (#6D4C41) on the dark surface
    // measures roughly 1.8:1, which nobody can read. Every foreground now
    // comes from a role defined against this surface in both brightnesses.
    final onCard = scheme.onSurface;
    final onCardMuted = scheme.onSurfaceVariant;

    // Two cards of the same kind can appear in one answer, so the key carries
    // the destination too.
    final approvalKey = card.approvalRef?.id;
    final cardKey = 'ai-action-card-${card.kind}-${card.destination.name}'
        '${approvalKey == null ? '' : '-$approvalKey'}';
    final isApprovalPreview = card.approvalRef != null;

    return Material(
      key: ValueKey<String>(cardKey),
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        // A preview is a governed command, not a navigation card. Only its
        // explicit approve/discard controls may produce an effect.
        onTap: isApprovalPreview ? null : onTap,
        child: Ink(
          key: ValueKey<String>('$cardKey-ink'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [background, surface],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: accent.withValues(alpha: 0.18)),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_iconFor(card.kind), color: onCard, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((card.eyebrow ?? '').isNotEmpty)
                        Text(
                          card.eyebrow!.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: onCardMuted,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      Text(
                        card.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      if ((card.subtitle ?? '').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          card.subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                      if ((card.description ?? '').isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          card.description!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (card.chips.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: card.chips
                              .map((chip) => Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: scheme.surface,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                          color:
                                              accent.withValues(alpha: 0.14)),
                                    ),
                                    child: Text(
                                      chip,
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: scheme.onSurface,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ))
                              .toList(),
                        ),
                      ],
                      if (card.options.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        // Elegir una opción no envía: abre la revisión aquí
                        // mismo, con la pinta que tendrá el mensaje en el chat
                        // del cliente. El diálogo del sistema que había antes
                        // sacaba al operador de la conversación para mostrarle
                        // un texto plano que no se parecía a nada.
                        for (final option in card.options)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                // La clave incluye a quién pertenece la
                                // tarjeta: dos contactos en el mismo hilo
                                // ofrecen las mismas plantillas, y sin eso
                                // comparten clave y se confunden.
                                key: Key(
                                  'ai-card-option-${card.kind}'
                                  '-${card.entityRef?.id ?? card.title}'
                                  '-${option.id}',
                                ),
                                onPressed: () => _choose(option),
                                style: OutlinedButton.styleFrom(
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  backgroundColor: _reviewing?.id == option.id
                                      ? accent.withValues(alpha: 0.10)
                                      : null,
                                  side: BorderSide(
                                    color: accent.withValues(
                                      alpha: _reviewing?.id == option.id
                                          ? 0.55
                                          : 0.35,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        option.label,
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    // El ícono promete lo que va a pasar. Un
                                    // chevron dice «esto se despliega», y es
                                    // cierto para la plantilla, que abre su
                                    // previsualizado. Una continuación se
                                    // ejecuta al tocar, así que un chevron ahí
                                    // sería una promesa falsa.
                                    Icon(
                                      !_optionNeedsReview
                                          ? Icons.arrow_forward_rounded
                                          : _reviewing?.id == option.id
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                      size: 18,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (_reviewing != null && _reviewText == null)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          ),
                        if (_reviewing != null && _reviewText != null)
                          WhatsAppOutgoingPreview(
                            key: const Key('ai-card-option-preview'),
                            text: _reviewText!,
                            onCancel: () => setState(() {
                              _reviewing = null;
                              _reviewText = null;
                            }),
                            onSend: () {
                              final chosen = _reviewing!;
                              setState(() {
                                _reviewing = null;
                                _reviewText = null;
                              });
                              onOption(chosen);
                            },
                          ),
                      ],
                      const SizedBox(height: 10),
                      if (isApprovalPreview)
                        _ApprovalControls(
                          approval: card.approvalRef!,
                          enabled: approvalEnabled,
                          busy: approvalBusy,
                          decisionInFlight: approvalDecisionInFlight,
                          error: approvalError,
                          onDecision: onApproval,
                        )
                      else
                        Row(
                          children: [
                            Text(
                              card.ctaLabel,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: onCard,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.arrow_outward_rounded,
                                color: onCard, size: 18),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _iconFor(String kind) {
    switch (kind) {
      case 'customer':
        return Icons.person_rounded;
      case 'job':
      case 'diagnosis_preview':
      case 'workshop_item_preview':
        return Icons.build_circle_rounded;
      case 'purchase_invoice':
        return Icons.receipt_long_rounded;
      case 'inventory':
        return Icons.inventory_2_rounded;
      case 'sales_invoice':
        return Icons.point_of_sale_rounded;
      case 'task':
      case 'task_preview':
        return Icons.checklist_rounded;
      case 'supplier':
        return Icons.local_shipping_rounded;
      case 'expense':
        return Icons.receipt_rounded;
      case 'conversation':
        return Icons.forum_rounded;
      case 'problem_report':
      case 'problem_report_preview':
        return Icons.flag_outlined;
      default:
        return Icons.link_rounded;
    }
  }

  Color _accentFor(String kind, ThemeData theme) {
    switch (kind) {
      case 'customer':
        return const Color(0xFF7B1FA2);
      case 'job':
      case 'diagnosis_preview':
      case 'workshop_item_preview':
        return const Color(0xFF6D4C41);
      case 'purchase_invoice':
        return const Color(0xFFBF6A02);
      case 'task':
      case 'task_preview':
        return theme.colorScheme.tertiary;
      case 'inventory':
        return const Color(0xFF1565C0);
      case 'sales_invoice':
        return const Color(0xFF00875A);
      case 'supplier':
        return const Color(0xFF6A1B9A);
      case 'expense':
        return theme.colorScheme.secondary;
      case 'conversation':
      case 'problem_report':
      case 'problem_report_preview':
        return theme.colorScheme.primary;
      default:
        return theme.colorScheme.primary;
    }
  }
}

class _ApprovalControls extends StatelessWidget {
  const _ApprovalControls({
    required this.approval,
    required this.enabled,
    required this.busy,
    required this.decisionInFlight,
    required this.error,
    required this.onDecision,
  });

  final AIAssistantApprovalRef approval;
  final bool enabled;
  final bool busy;
  final AIAssistantApprovalDecision? decisionInFlight;
  final String? error;
  final Future<void> Function(AIAssistantApprovalDecision decision) onDecision;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stateLabel = switch (approval.state) {
      // «Vence» a secas se leía como el vencimiento de la TAREA, que puede ser
      // mañana, cuando en realidad expira la propuesta y le quedan minutos.
      // Y en UTC: al taller le sobran cuatro horas de diferencia mentales para
      // algo que se decide ahora. Se dice cuánto queda.
      AIAssistantApprovalState.pending =>
        _approvalCountdownLabel(approval.expiresAt),
      AIAssistantApprovalState.approved => switch (approval.action) {
          AIAssistantApprovalAction.createTask => 'Tarea creada',
          AIAssistantApprovalAction.updateDiagnosis =>
            'Diagnóstico actualizado',
          AIAssistantApprovalAction.addWorkshopItem => 'Línea agregada',
          AIAssistantApprovalAction.createProblemReport => 'Reporte creado',
        },
      AIAssistantApprovalState.discarded =>
        approval.action == AIAssistantApprovalAction.createProblemReport
            ? 'Seguimos conversando'
            : 'Propuesta descartada',
      AIAssistantApprovalState.expired => 'Propuesta vencida',
    };
    final approveLabel = switch (approval.action) {
      AIAssistantApprovalAction.createTask => 'Crear tarea',
      AIAssistantApprovalAction.updateDiagnosis => 'Actualizar diagnóstico',
      AIAssistantApprovalAction.addWorkshopItem => 'Agregar al trabajo',
      AIAssistantApprovalAction.createProblemReport => 'Sí, ese es el problema',
    };
    final approvingLabel = switch (approval.action) {
      AIAssistantApprovalAction.createTask => 'Creando...',
      AIAssistantApprovalAction.updateDiagnosis => 'Actualizando...',
      AIAssistantApprovalAction.addWorkshopItem => 'Agregando...',
      AIAssistantApprovalAction.createProblemReport => 'Creando el reporte...',
    };
    final approveIcon = switch (approval.action) {
      AIAssistantApprovalAction.createTask => Icons.add_task_rounded,
      AIAssistantApprovalAction.updateDiagnosis => Icons.save_outlined,
      AIAssistantApprovalAction.addWorkshopItem => Icons.playlist_add_rounded,
      AIAssistantApprovalAction.createProblemReport => Icons.check_rounded,
    };
    final isReport =
        approval.action == AIAssistantApprovalAction.createProblemReport;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          key: ValueKey<String>('ai-approval-${approval.id}-status'),
          children: [
            Icon(
              switch (approval.state) {
                AIAssistantApprovalState.pending => Icons.schedule_rounded,
                AIAssistantApprovalState.approved => Icons.task_alt_rounded,
                AIAssistantApprovalState.discarded => Icons.cancel_outlined,
                AIAssistantApprovalState.expired => Icons.timer_off_outlined,
              },
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                stateLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if ((error ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            error!,
            key: ValueKey<String>('ai-approval-${approval.id}-error'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (approval.state == AIAssistantApprovalState.pending) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: ValueKey<String>('ai-approval-${approval.id}-approve'),
                onPressed: enabled
                    ? () => unawaited(
                          onDecision(AIAssistantApprovalDecision.approve),
                        )
                    : null,
                icon: busy &&
                        decisionInFlight == AIAssistantApprovalDecision.approve
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(approveIcon),
                label: Text(
                  busy &&
                          decisionInFlight ==
                              AIAssistantApprovalDecision.approve
                      ? approvingLabel
                      : approveLabel,
                ),
              ),
              OutlinedButton.icon(
                key: ValueKey<String>('ai-approval-${approval.id}-discard'),
                onPressed: enabled
                    ? () => unawaited(
                          onDecision(AIAssistantApprovalDecision.discard),
                        )
                    : null,
                icon: busy &&
                        decisionInFlight == AIAssistantApprovalDecision.discard
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isReport
                            ? Icons.edit_note_rounded
                            : Icons.close_rounded,
                      ),
                label: Text(
                  busy &&
                          decisionInFlight ==
                              AIAssistantApprovalDecision.discard
                      ? (isReport ? 'Un momento...' : 'Descartando...')
                      : (isReport ? 'No, falta algo' : 'Descartar'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// La franja de arriba del asistente. Preguntando: «Reportar un problema» y
/// «Reportes». Reportando: desde dónde se reporta y la salida.
class _ReportModeBar extends StatelessWidget {
  const _ReportModeBar({
    required this.session,
    required this.onStart,
    required this.onStop,
    required this.onOpenReports,
  });

  final AIAssistantSessionService session;
  final Future<void> Function() onStart;
  final VoidCallback onStop;
  final VoidCallback onOpenReports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final report = session.reportContext;
    if (report != null) {
      return Container(
        key: const ValueKey<String>('ai-report-mode-strip'),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.flag_outlined, size: 17, color: scheme.onSurface),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reporte de problema',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Desde ${report.screen} · App ${report.appVersion}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey<String>('ai-report-mode-exit'),
              tooltip: 'Salir del reporte',
              constraints: BoxConstraints.tight(
                Size.square(aiAssistantTouchLayout() ? 48 : 44),
              ),
              onPressed: session.isSending ? null : onStop,
              icon: Icon(Icons.close_rounded,
                  size: 18, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    if (!session.canSend || !session.canReportProblems) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey<String>('ai-report-mode-start'),
              onPressed: () => unawaited(onStart()),
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Reportar un problema'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                alignment: Alignment.centerLeft,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            key: const ValueKey<String>('ai-report-open-list'),
            onPressed: onOpenReports,
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('Reportes'),
          ),
        ],
      ),
    );
  }
}

/// Lo primero que se ve al reportar: qué contar y cuatro atajos que dejan
/// escrito el comienzo.
class _ReportIntro extends StatelessWidget {
  const _ReportIntro({required this.onPick});

  final void Function(String opener) onPick;

  static const List<String> _openers = <String>[
    'Algo falla',
    'Un dato no cuadra',
    'Falta algo',
    'Una idea',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A todo el ancho: la columna del panel centra lo que no lo ocupa, y la
    // línea de etiquetas quedaba al medio en vez de alineada con la barra.
    return Container(
      key: const ValueKey<String>('ai-report-intro'),
      width: double.infinity,
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Qué contar, en etiquetas: la pantalla no narra (dueño,
          // 2026-12-06). Antes era «Cuéntame qué pasa… Claude lo arregla y
          // te responde aquí».
          Text(
            'Qué viste · Dónde · Qué esperabas · Pantallazo',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opener in _openers)
                OutlinedButton(
                  key: ValueKey<String>('ai-report-opener-$opener'),
                  onPressed: () => onPick(opener),
                  style: OutlinedButton.styleFrom(
                    minimumSize: Size(0, aiAssistantTouchLayout() ? 48 : 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    side: BorderSide(color: scheme.outlineVariant),
                    foregroundColor: scheme.onSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(opener),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// «El problema, como lo entendimos» (20261205003000): lo acordado con
/// quien reporta, la evidencia que el asistente vio en los datos y las dos
/// salidas: crear el reporte o seguir conversando.
class _ProblemReportPreviewCard extends StatelessWidget {
  const _ProblemReportPreviewCard({
    required this.card,
    required this.approval,
    required this.enabled,
    required this.busy,
    required this.decisionInFlight,
    required this.error,
    required this.onDecision,
  });

  final AIAssistantActionCard card;
  final AIAssistantApprovalRef approval;
  final bool enabled;
  final bool busy;
  final AIAssistantApprovalDecision? decisionInFlight;
  final String? error;
  final Future<void> Function(AIAssistantApprovalDecision decision) onDecision;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final statement = (card.description ?? '').trim().isNotEmpty
        ? card.description!.trim()
        : card.title;
    final pending = approval.state == AIAssistantApprovalState.pending;
    return Container(
      key: ValueKey<String>('ai-problem-report-preview-${approval.id}'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pending ? scheme.outline : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (card.eyebrow ?? 'El problema, como lo entendimos').toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            statement,
            style: theme.textTheme.titleSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          if (card.chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in card.chips)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: roles.success.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 6),
          _ApprovalControls(
            approval: approval,
            enabled: enabled,
            busy: busy,
            decisionInFlight: decisionInFlight,
            error: error,
            onDecision: onDecision,
          ),
          if (pending) ...[
            const SizedBox(height: 10),
            Text(
              'Al confirmar, Claude lo revisa y te responde aquí.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cuánto le queda a la PROPUESTA, no a lo que propone.
///
/// Una cuenta regresiva no necesita zona horaria ni fecha, y por eso no puede
/// confundirse con la fecha de vencimiento de la tarea que está al lado.
String _approvalCountdownLabel(DateTime value) {
  final restante = value.toUtc().difference(DateTime.now().toUtc());
  if (restante.isNegative) return 'Propuesta vencida';
  final minutos = restante.inMinutes;
  if (minutos < 1) return 'Confirma en menos de 1 min';
  if (minutos < 60) return 'Confirma en $minutos min';
  final horas = restante.inHours;
  return 'Confirma en $horas ${horas == 1 ? 'hora' : 'horas'}';
}
