import 'dart:async';
import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:super_clipboard/super_clipboard.dart' as clip;

import '../../../shared/services/whatsapp_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../crm/services/customer_service.dart';
import '../../inventory/services/inventory_service.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../purchases/services/purchase_service.dart';
import '../../sales/services/sales_service.dart';
import '../../tasks/services/task_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../models/ai_assistant_answer_blocks.dart';
import '../models/ai_assistant_destination.dart';
import '../models/ai_assistant_image_attachment.dart';
import '../models/ai_assistant_reference.dart';
import '../models/ai_assistant_session_state.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../services/ai_assistant_context_service.dart';
import '../services/ai_assistant_document_index.dart';
import '../services/ai_assistant_reference_picker.dart';
import '../services/ai_assistant_session_service.dart';
import '../services/ai_service.dart';
import 'ai_assistant_action_cards.dart';
import 'ai_assistant_answer_body.dart';
import 'ai_assistant_answer_pieces.dart';
import 'ai_assistant_attachments.dart';
import 'ai_assistant_references.dart';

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
  final bool jobsAreCurrentView;
  final String? jobsScopeLabel;
  final bool allowJobCacheFallback;
  final AIAssistantTurnServices? turnServicesOverride;
  final AIAssistantReferenceSearch referenceSearch;
  final AIAssistantDocumentLookup documentLookup;

  const AIChatPanel({
    super.key,
    required this.jobs,
    this.jobsAreCurrentView = false,
    this.jobsScopeLabel,
    this.allowJobCacheFallback = true,
    @visibleForTesting this.turnServicesOverride,
    @visibleForTesting this.referenceSearch = searchAIAssistantReferences,
    @visibleForTesting this.documentLookup = lookUpAIAssistantDocuments,
  });

  @override
  State<AIChatPanel> createState() => _AIChatPanelState();
}

class _AIChatPanelState extends State<AIChatPanel> {
  final AIAssistantReferenceTextController _controller =
      AIAssistantReferenceTextController();

  /// La lista que se abre con «#» o con su botón.
  late final AIAssistantReferencePicker _picker =
      AIAssistantReferencePicker(search: widget.referenceSearch);

  /// Los documentos que nombran las respuestas de esta conversación.
  late final AIAssistantDocumentIndex _documents =
      AIAssistantDocumentIndex(lookUp: widget.documentLookup);

  /// Dónde está el «#» cuya lista se cerró con Esc: no se vuelve a abrir sola
  /// mientras se siga escribiendo ahí.
  int? _dismissedCitation;
  final FocusNode _inputFocus = FocusNode(debugLabel: 'ai-assistant-input');
  final ScrollController _scrollController = ScrollController();

  /// La última pregunta, y si la lista todavía la acompaña: deja de hacerlo
  /// apenas la persona se mueve por su cuenta.
  final GlobalKey _questionKey = GlobalKey();
  bool _followsQuestion = true;

  /// Se está buscando la última pregunta hacia arriba. Mientras tanto la lista
  /// no se acomoda sola: sin la pregunta dibujada volvía al final, y los dos
  /// movimientos se deshacían hasta rendirse (2026-12-22, según el alto).
  bool _seekingQuestion = false;

  final SpeechToText _speechToText = SpeechToText();

  bool _isListening = false;
  bool _speechAvailable = false;
  bool _voiceSubmitPending = false;

  /// Lo que ya había en la caja al empezar a dictar: lo dictado va después, y
  /// una cita puesta antes no se pierde.
  String _dictationStart = '';

  /// Lo escuchado hasta ahora. Mientras se dicta la caja es [_dictationStart] más
  /// esto, y nada más.
  String _heard = '';
  bool _dictating = false;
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
    // Quien toca la caja mientras dicta manda: lo que cambió se queda, y no se
    // envía solo.
    if (_dictating && _controller.text != '$_dictationStart$_heard') {
      _dropDictation();
    }
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _draftHasText && mounted) {
      setState(() => _draftHasText = hasText);
    }
    _syncPicker();
  }

  /// Abre, actualiza o cierra la lista según dónde está el cursor.
  void _syncPicker() {
    if (!mounted) return;
    final open = _inputFocus.hasFocus ? _controller.openCitation : null;
    if (open == null) {
      if (_inputFocus.hasFocus) _dismissedCitation = null;
      _picker.close();
      return;
    }
    if (open.start == _dismissedCitation) return;
    _dismissedCitation = null;
    final session = context.read<AIAssistantSessionService>();
    if (!session.canSend || !session.canCiteRecords) return _picker.close();
    _picker.show(open.query, open: _openRecords(), before: open.before);
  }

  /// Los registros abiertos: el que se está mirando (la ficha dentro de la
  /// página primero) y después los de las otras pestañas.
  List<AIAssistantReference> _openRecords() {
    final manager = context.read<WorkspaceManager>();
    final found = <AIAssistantReference>[];
    for (final workspace in [
      if (manager.activeWorkspace case final active?) active,
      ...manager.workspaces,
    ]) {
      for (final route in workspace.shownRoutes) {
        final record = AIAssistantReference.fromRoute(route);
        if (record != null && !found.any(record.sameRecord)) found.add(record);
        if (found.length == 6) return found;
      }
    }
    return found;
  }

  /// Las flechas mueven la marca, y el lector de pantalla dice en cuál quedó.
  void _moveInList(int step) {
    _picker.move(step);
    final index = _picker.highlight;
    if (index < 0 || !MediaQuery.supportsAnnounceOf(context)) return;
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      _picker.options[index].reference.label,
      Directionality.of(context),
    ));
  }

  void _dismissPicker() {
    _dismissedCitation = _controller.openCitation?.start;
    _picker.close();
  }

  /// El botón: escribe el «#» que abre la lista, o la cierra.
  void _toggleCitation() {
    if (_picker.isVisible) return _dismissPicker();
    _inputFocus.requestFocus();
    _dismissedCitation = null;
    if (_controller.openCitation == null) {
      final value = _controller.value;
      // Con texto seleccionado, el «#» va después: tocar un botón no borra lo
      // escrito.
      final end =
          value.selection.isValid ? value.selection.end : value.text.length;
      _controller.selection = TextSelection.collapsed(offset: end);
      final before = value.text.substring(0, end);
      final mark =
          before.isEmpty || before.endsWith(' ') || before.endsWith('\n')
              ? '#'
              : ' #';
      _insertText(mark);
    }
    // El foco se concede después de este cuadro.
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPicker());
  }

  void _cite(AIAssistantReferenceOption option) {
    if (!_controller.cite(option.reference)) {
      _dismissPicker();
      _showComposerNotice(
          'Caben ${AIAssistantReference.maxPerMessage} registros por mensaje.');
      return;
    }
    _inputFocus.requestFocus();
  }

  /// Enter o el «enviar» del teclado: con la lista abierta elige la fila
  /// marcada; si no, manda el mensaje.
  void _submitComposer() {
    if (_picker.submit()) {
      _inputFocus.requestFocus();
      return;
    }
    unawaited(_sendMessage());
  }

  /// Abre lo citado encima de lo que se está viendo. Si ya es lo que está en
  /// pantalla —lo que más se cita es lo que está abierto— no se abre otra vez:
  /// dos fichas del mismo registro, una sobre otra, se pisan al guardar. En el
  /// teléfono, donde el asistente la tapa, se destapa.
  void _openReference(AIAssistantReference reference) {
    final workspaces = context.read<WorkspaceManager>();
    final shown = workspaces.activeWorkspace?.shownRoutes ?? const <String>[];
    // Un pedido web se abre dentro de su lista, y la ruta guarda el primero que
    // se abrió: ése puede no ser el que se ve.
    if (reference.kind != AIAssistantReferenceKind.onlineOrder &&
        shown.any((route) =>
            AIAssistantReference.fromRoute(route)?.sameRecord(reference) ??
            false)) {
      workspaces.uncoverWorkspace?.call();
      return;
    }
    unawaited(workspaces.pushActiveWorkspace(reference.route));
  }

  /// Lo citado es de una cuenta y un taller: si dejan de ser los mismos, se va.
  AIAssistantSessionService? _watchedSession;

  void _onSessionChanged() {
    if (_watchedSession?.status == AIAssistantSessionStatus.ready) return;
    _picker.close();
    _documents.clear();
    _dropDictation();
    _controller.dropReferences();
  }

  /// Lo que otra pantalla dejó para preguntar (`RightToolbarService`).
  ValueNotifier<String?>? _handedDraft;

  void _takeHandedDraft() {
    final source = _handedDraft;
    final text = source?.value;
    if (source == null || text == null || !mounted) return;
    source.value = null;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _inputFocus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onDraftChanged);
    _inputFocus.addListener(_syncPicker);
    _picker.onPick = _cite;
    _watchedSession = context.read<AIAssistantSessionService>()
      ..addListener(_onSessionChanged);
    _showLastQuestion();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Un panel montado sin el rail (una prueba, otra pantalla) no recibe
      // borradores: no es un error.
      final RightToolbarService toolbar;
      try {
        toolbar = context.read<RightToolbarService>();
      } on ProviderNotFoundException {
        return;
      }
      _handedDraft = toolbar.assistantDraft..addListener(_takeHandedDraft);
      _takeHandedDraft();
    });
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

  /// El chat del cliente en la barra derecha, por el mismo camino que el
  /// botón de la tabla de trabajos. La tarjeta apunta al cliente y no a una
  /// conversación: todavía puede no existir ninguna.
  Future<void> _openCustomerChat(String customerId) async {
    final chat = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text) =>
        messenger?.showSnackBar(SnackBar(content: Text(text)));
    try {
      final contact =
          await WhatsAppService().customerContactForAssistant(customerId);
      if (contact == null) {
        return say('Ese cliente no tiene teléfono registrado.');
      }
      final conversationId = await chat.openWhatsAppConversationForHandoff(
        phoneNumber: contact.phone,
        contactName: contact.name,
        customerId: customerId,
      );
      toolbar.openChat(conversationId);
    } catch (error) {
      debugPrint('⚠️ [Asistente] no se abrió el chat del cliente: $error');
      say(
        error is StateError
            ? error.message.toString()
            : 'No se abrió el chat de WhatsApp. Revisa la conexión.',
      );
    }
  }

  void _handleCard(AIAssistantActionCard card) {
    if (card.opensCustomerChat) {
      unawaited(_openCustomerChat(card.entityRef!.id));
      return;
    }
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
    _openDestination(card.destination, card.entityRef);
  }

  void _openDestination(
    AIAssistantDestination destination,
    AIAssistantEntityRef? entityRef,
  ) {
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

    final dispatched = resolver.dispatch(destination, entityRef: entityRef);
    if (!dispatched && !kReleaseMode) {
      debugPrint(
        '🧭 [AIChatPanel] Destination $destination has no compatible '
        'registered effect; ignored.',
      );
    }
  }

  /// Lo último que se trajo desde un dibujo al comienzo de la pregunta.
  String? _askedAbout;

  /// Lo que se tocó en un dibujo queda escrito como comienzo de la pregunta:
  /// «Noviembre ($180.000): ». Lo que la persona ya tenía escrito sigue ahí, y
  /// tocar otra cosa cambia el tema, no lo suma.
  void _askAbout(String reference) {
    final written = _controller.text;
    final before = _askedAbout;
    final rest = before != null && written.startsWith(before)
        ? written.substring(before.length)
        : written;
    _askedAbout = reference;
    final text = '$reference${rest.trimLeft()}';
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _inputFocus.requestFocus();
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

    final composed = fromComposer
        ? _controller.compose()
        : (
            text: overrideText?.trim() ?? '',
            mentions: const <AIAssistantReferenceMention>[],
          );
    final text = composed.text;
    final images = fromComposer
        ? List<AIAssistantImageAttachment>.of(_pendingImages)
        : const <AIAssistantImageAttachment>[];
    if (text.isEmpty && images.isEmpty) return;
    // Antes de vaciar la caja: el servidor no recibe más, y lo escrito se
    // perdería.
    if (fromComposer &&
        _controller.references.length > AIAssistantReference.maxPerMessage) {
      _showComposerNotice(
          'Caben ${AIAssistantReference.maxPerMessage} registros por mensaje.');
      return;
    }

    _dropDictation();
    _controller.clear();
    if (fromComposer) {
      setState(() {
        _pendingImages.clear();
        _attachOptionsOpen = false;
      });
    }
    _followNextQuestion();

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
      mentions: composed.mentions,
    );

    if (mounted) {
      _showLastQuestion();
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
    // El reconocedor es uno para toda la app y le avisa al primero que lo pidió:
    // un panel abierto de nuevo se quedaba sin saber que terminó de escuchar.
    _speechToText
      ..statusListener = _handleSpeechStatus
      ..errorListener = _handleSpeechError;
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

    // Preparar el micrófono toma un momento, y la cuenta pudo cambiar.
    if (!mounted || !context.read<AIAssistantSessionService>().canSend) return;

    final written = _controller.text.trimRight();
    _dictationStart = written.isEmpty ? '' : '$written ';
    _heard = '';
    if (_dictationStart != _controller.text) {
      _controller.value = TextEditingValue(
        text: _dictationStart,
        selection: TextSelection.collapsed(offset: _dictationStart.length),
      );
    }
    _dictating = true;
    try {
      // No devuelve si partió: lo dice el estado (`_handleSpeechStatus`).
      await _speechToText.listen(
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
    } on ListenFailedException {
      _dictating = false;
      if (mounted) _showVoiceMessage('No pude iniciar la grabación por voz.');
      return;
    }
    // La caja o la cuenta cambiaron antes de que partiera.
    if (!_dictating) unawaited(_speechToText.cancel());
  }

  /// Corta el dictado sin mandar nada: lo que llegue tarde ya no cuenta.
  void _dropDictation() {
    if (!_dictating && !_isListening) return;
    _dictating = false;
    _voiceSubmitPending = false;
    unawaited(_speechToText.cancel());
    if (mounted && _isListening) setState(() => _isListening = false);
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
    final recognized = result.recognizedWords.trim();
    if (!_dictating || recognized.isEmpty) return;
    _heard = recognized;
    final spokenText = '$_dictationStart$recognized';

    _controller.value = TextEditingValue(
      text: spokenText,
      selection: TextSelection.collapsed(offset: spokenText.length),
    );

    if (result.finalResult) {
      _finishVoiceSubmissionIfNeeded();
      _dictating = false;
    }
  }

  void _finishVoiceSubmissionIfNeeded() {
    if (!_voiceSubmitPending) {
      return;
    }

    _voiceSubmitPending = false;
    // Sin haber oído nada no se manda lo que ya estaba escrito.
    if (_heard.isEmpty) return;
    unawaited(_sendMessage());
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
    _handedDraft?.removeListener(_takeHandedDraft);
    _webPasteEvents?.unregisterPasteEventListener(_onWebPaste);
    _controller.removeListener(_onDraftChanged);
    _inputFocus.removeListener(_syncPicker);
    _watchedSession?.removeListener(_onSessionChanged);
    _picker.dispose();
    _documents.dispose();
    if (_dictating || _isListening) unawaited(_speechToText.cancel());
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

  /// La lista baja con la respuesta hasta dejar la pregunta arriba, y ahí se
  /// queda: una respuesta larga se lee desde el principio. Antes bajaba hasta
  /// el final y la primera línea quedaba cortada.
  void _followQuestion({bool animate = false}) {
    if (!mounted || !_followsQuestion || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    var target = position.maxScrollExtent;
    final question = _questionKey.currentContext?.findRenderObject();
    if (question != null && question.attached) {
      final top = RenderAbstractViewport.of(question)
          .getOffsetToReveal(question, 0)
          .offset;
      target = math.min(target, math.max(position.minScrollExtent, top));
    }
    if ((position.pixels - target).abs() < 1) return;
    if (!animate) return position.jumpTo(target);
    position.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// Lo que se escribe, un gráfico o una lista que termina de leerse cambian el
  /// largo: la lista se vuelve a acomodar. Si quien se mueve es la persona, no.
  /// Una tabla ancha se desplaza adentro de su respuesta y no cuenta.
  bool _onListNotification(Notification notification) {
    switch (notification) {
      case ScrollMetricsNotification(depth: 0) when !_seekingQuestion:
        _followQuestion();
      case UserScrollNotification(depth: 0, :final direction)
          when direction != ScrollDirection.idle:
        _followsQuestion = false;
      default:
    }
    return false;
  }

  void _followNextQuestion() {
    _followsQuestion = true;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _followQuestion(animate: true));
  }

  /// Deja arriba la última pregunta aunque no esté dibujada: la lista sólo arma
  /// lo que se ve, así que se busca hacia arriba desde el final. Pasa al volver
  /// a abrir una conversación larga.
  void _showLastQuestion() {
    void next(void Function() step) {
      WidgetsBinding.instance.addPostFrameCallback((_) => step());
      WidgetsBinding.instance.ensureVisualUpdate();
    }

    void seek(int steps) {
      _seekingQuestion = false;
      if (!mounted || !_followsQuestion || !_scrollController.hasClients) {
        return;
      }
      if (_questionKey.currentContext != null) return _followQuestion();
      final position = _scrollController.position;
      if (steps == 0 || position.pixels <= position.minScrollExtent) return;
      _seekingQuestion = true;
      position.jumpTo(
        math.max(
          position.minScrollExtent,
          position.pixels - position.viewportDimension,
        ),
      );
      next(() => seek(steps - 1));
    }

    next(() {
      if (!mounted || !_followsQuestion || !_scrollController.hasClients) {
        return;
      }
      final asked = context
          .read<AIAssistantSessionService>()
          .transcript
          .any((one) => one.role == AIAssistantTranscriptRole.user);
      if (!asked) return;
      if (_questionKey.currentContext == null) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
      next(() => seek(40));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = context.watch<AIAssistantSessionService>();
    final transcript = session.transcript;
    final lastQuestion = transcript
        .lastIndexWhere((one) => one.role == AIAssistantTranscriptRole.user);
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

    final panel = ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          if (session.reportContext case final report?) ...[
            _ReportStrip(
              report: report,
              onExit: session.isSending ? null : session.stopReport,
            ),
            if (transcript.isEmpty) _ReportIntro(onPick: _prefillReport),
          ],
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: NotificationListener<Notification>(
                    onNotification: _onListNotification,
                    child: Listener(
                      onPointerDown: (_) => _followsQuestion = false,
                      child: ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                        // La pregunta en curso es una burbuja más al final: dice
                        // qué se está revisando y, después, la respuesta mientras
                        // se escribe.
                        itemCount:
                            transcript.length + (session.isSending ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == transcript.length) {
                            return _LiveAssistantTurn(
                              status: session.turnStatus,
                              draft: session.turnDraft,
                            );
                          }
                          final msg = transcript[index];
                          if (msg.role == AIAssistantTranscriptRole.user) {
                            final turn = _UserTurn(
                              key: ValueKey<String>('ai-chat-user-turn-$index'),
                              index: index,
                              message: msg,
                              firstScreenshotNumber:
                                  _firstScreenshotNumber(transcript, index),
                              onOpenImage: _openImage,
                              onOpenReference: _openReference,
                            );
                            return index == lastQuestion
                                ? KeyedSubtree(key: _questionKey, child: turn)
                                : turn;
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
                                KeyedSubtree(
                                  key: ValueKey(
                                      'ai-chat-${msg.role.name}-bubble-$index'),
                                  child: _AssistantMessageBody(
                                    message: msg,
                                    bodyText: reply.body,
                                    checkedRows: reply.rows,
                                    screenshotAt: (number) =>
                                        _screenshotAt(transcript, number),
                                    onOpenImage: _openImage,
                                    onCard: _handleCard,
                                    canResolveApproval:
                                        session.canResolveApproval,
                                    approvalInFlightId:
                                        session.approvalInFlightId,
                                    approvalDecisionInFlight:
                                        session.approvalDecisionInFlight,
                                    approvalErrorFor: session.approvalErrorFor,
                                    onApproval: session.resolveApproval,
                                    onOption: _handleCardOption,
                                    onOptionPreview: _previewCardOption,
                                    latest: index == transcript.length - 1 &&
                                        !session.isSending,
                                    onAnswer: (label) => unawaited(_sendMessage(
                                      overrideText: label,
                                      fromComposer: false,
                                    )),
                                    onAsk: _askAbout,
                                    onOpenRecord: (record) => _openDestination(
                                        record.destination, record),
                                    documents: _documents,
                                    onOpenDocument: _openReference,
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
                                                overrideText:
                                                    'Repórtalo igual.',
                                                fromComposer: false,
                                              ))
                                          : null,
                                      style: TextButton.styleFrom(
                                        minimumSize: Size(0, touch ? 48 : 44),
                                        foregroundColor:
                                            scheme.onSurfaceVariant,
                                        textStyle: theme.textTheme.labelLarge
                                            ?.copyWith(
                                                fontWeight: FontWeight.w700),
                                      ),
                                      child: const Text('Reportar igual'),
                                    ),
                                  ),
                                if (byline != null)
                                  Padding(
                                    padding:
                                        const EdgeInsets.only(left: 4, top: 6),
                                    child: Text(
                                      byline,
                                      key: ValueKey<String>(
                                          'ai-chat-byline-$index'),
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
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
                  ),
                ),
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: _picker,
                    builder: (context, _) => !_picker.isVisible
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 392),
                                child: TextFieldTapRegion(
                                  child: AIAssistantReferenceList(
                                    picker: _picker,
                                    touch: touch,
                                    onPick: _cite,
                                  ),
                                ),
                              ),
                            ),
                          ),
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
          // La caja de escribir va en su franja: la lista se corta ahí.
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  if (_isListening)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.mic_rounded,
                                size: 18, color: scheme.primary),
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
                  ListenableBuilder(
                    listenable: Listenable.merge([_picker, _controller]),
                    builder: (context, _) => AIAssistantComposer(
                      onCite: session.canCiteRecords ? _toggleCitation : null,
                      citing: _picker.isVisible,
                      citedLabels: [
                        for (final reference in _controller.references)
                          reference.label,
                      ],
                      listKeys: !_picker.isVisible
                          ? const <ShortcutActivator, VoidCallback>{}
                          : <ShortcutActivator, VoidCallback>{
                              const SingleActivator(
                                      LogicalKeyboardKey.arrowDown):
                                  () => _moveInList(1),
                              const SingleActivator(LogicalKeyboardKey.arrowUp):
                                  () => _moveInList(-1),
                              // Sin una fila marcada, Tab sigue de largo.
                              if (_picker.highlight >= 0)
                                const SingleActivator(LogicalKeyboardKey.tab):
                                    _picker.submit,
                              const SingleActivator(LogicalKeyboardKey.escape):
                                  _dismissPicker,
                            },
                      controller: _controller,
                      focusNode: _inputFocus,
                      enabled: session.canSend,
                      canSend: canSendDraft,
                      hintText: !session.canSend
                          ? _composerBlockedHint(session.status)
                          : pasteShortcut != null && canAttach
                              ? 'Mensaje o $pasteShortcut para pegar'
                              : 'Mensaje',
                      images: List<AIAssistantImageAttachment>.unmodifiable(
                          _pendingImages),
                      canAttach: canAttach,
                      attachOptionsOpen: _attachOptionsOpen,
                      preparingImages: _preparingImages > 0,
                      isListening: _isListening,
                      voiceLabel: _isListening
                          ? 'Detener el dictado y enviar el audio'
                          : 'Dictar un mensaje al asistente',
                      voiceTooltip: _isListening
                          ? 'Detener y enviar audio'
                          : (_voiceInputBlockedReason ??
                              'Hablar con el asistente'),
                      voiceBlocked: _voiceInputBlockedReason != null,
                      onSend: () => unawaited(_sendMessage()),
                      onSubmit: _submitComposer,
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
                  ),
                  if (!touch && canAttach && _pendingImages.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${pasteShortcut ?? '⌘V'} pega · arrastrar al panel · PNG o JPG',
                          key: const ValueKey<String>(
                              'ai-assistant-attach-hint'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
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
    required this.onOpenReference,
  });

  final int index;
  final ValueChanged<AIAssistantReference> onOpenReference;
  final AIAssistantTranscriptEntry message;
  final int firstScreenshotNumber;
  final void Function(AIAssistantImageAttachment image, String title)
      onOpenImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // El color del marco de la app, como lo primero de «Hoy».
    final shell = VinabikeThemeRoles.of(context).shell;
    final dark = theme.brightness == Brightness.dark;
    final images = message.images;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          key: ValueKey<String>('ai-chat-user-bubble-$index'),
          constraints: const BoxConstraints(maxWidth: 392),
          margin: const EdgeInsets.only(left: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: dark ? shell.raised : shell.canvas,
            border: dark ? Border.all(color: shell.edge) : null,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(5),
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
                Text.rich(
                  aiAssistantCitedText(
                    message.text,
                    message.mentions,
                    onOpen: onOpenReference,
                    foreground: shell.foreground,
                    background: shell.foreground.withValues(alpha: 0.14),
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: shell.foreground,
                    height: 1.4,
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
        padding: EdgeInsets.symmetric(horizontal: writing ? 0 : 4, vertical: 2),
        child: writing
            ? AIAssistantAnswerBody(
                text: AIAssistantCheckedReply.parse(draft).body,
                live: true,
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

/// Hasta dónde llega una línea de la respuesta antes de costar leerla.
const double _readingWidth = 460;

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
    required this.latest,
    required this.onAnswer,
    required this.onAsk,
    required this.onOpenRecord,
    required this.documents,
    required this.onOpenDocument,
  });

  final AIAssistantTranscriptEntry message;

  /// La última de la conversación, y nadie ha escrito nada después.
  final bool latest;

  /// Se tocó una de las opciones de la respuesta: es lo que dice la persona.
  final ValueChanged<String> onAnswer;

  /// Lo que se abrió en un dibujo: preguntar por eso, o abrir su documento.
  final ValueChanged<String> onAsk;
  final ValueChanged<AIAssistantEntityRef> onOpenRecord;

  /// Los números que nombra la respuesta y son un documento: se tocan.
  final AIAssistantDocumentIndex documents;
  final ValueChanged<AIAssistantReference> onOpenDocument;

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

  /// Las tarjetas de lo que no se abre ya desde una tabla de la respuesta:
  /// repetir ahí cada fila era una segunda lista de lo mismo.
  List<AIAssistantActionCard> _cardsBesideTables() {
    final opened = <String>{
      for (final link in aiAssistantTableDocuments(bodyText))
        if (documents[link] case final reference?) reference.id,
    };
    if (opened.isEmpty) return message.cards;
    return <AIAssistantActionCard>[
      for (final card in message.cards)
        if (card.approvalRef != null ||
            card.options.isNotEmpty ||
            !opened.contains(card.entityRef?.id))
          card,
    ];
  }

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
    final options = latest && !isNotice
        ? aiAssistantAnswerOptions(bodyText)
        : const <String>[];

    // Se lee en una columna angosta; sólo una tabla usa todo el ancho.
    Widget narrow(Widget child) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _readingWidth),
          child: child,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bodyText.trim().isNotEmpty)
          if (isNotice)
            narrow(Row(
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
            ))
          else
            AIAssistantAnswerBody(
              text: bodyText,
              textWidth: _readingWidth,
              latest: latest,
              onOpenLink: (href) => _openSourceInEmbeddedBrowser(context, href),
              onAsk: onAsk,
              onOpenRecord: onOpenRecord,
              documents: documents,
              onOpenDocument: onOpenDocument,
            ),
        if (checkedRows.isNotEmpty)
          narrow(Padding(
            padding: EdgeInsets.only(top: bodyText.trim().isEmpty ? 0 : 12),
            child: AIAssistantCheckedBlock(
              rows: checkedRows,
              screenshotAt: screenshotAt,
              onOpenImage: onOpenImage,
            ),
          )),
        if (message.cards.isNotEmpty)
          ListenableBuilder(
            listenable: documents,
            builder: (context, _) {
              final cards = _cardsBesideTables();
              if (cards.isEmpty) return const SizedBox.shrink();
              return narrow(Padding(
                padding: EdgeInsets.only(
                    top: bodyText.trim().isEmpty && checkedRows.isEmpty
                        ? 0
                        : 12),
                child: AIAssistantActionCards(
                  cards: cards,
                  latest: latest,
                  onCard: onCard,
                  canResolveApproval: canResolveApproval,
                  approvalInFlightId: approvalInFlightId,
                  approvalDecisionInFlight: approvalDecisionInFlight,
                  approvalErrorFor: approvalErrorFor,
                  onApproval: onApproval,
                  onOption: onOption,
                  onOptionPreview: onOptionPreview,
                ),
              ));
            },
          ),
        if (options.isNotEmpty)
          narrow(Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AIAssistantOptionChips(labels: options, onPick: onAnswer),
          )),
      ],
    );
  }
}

/// Mientras se reporta un problema: desde dónde, y la salida. Se empieza con la
/// bandera del encabezado.
class _ReportStrip extends StatelessWidget {
  const _ReportStrip({required this.report, required this.onExit});

  final AIAssistantReportContext report;

  /// Null mientras se espera una respuesta.
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey<String>('ai-report-mode-strip'),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
        child: Row(
          children: [
            Icon(Icons.flag, size: 18, color: scheme.onSurface),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reporte de problema',
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    'Desde ${report.screen} · App ${report.appVersion}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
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
              onPressed: onExit,
              icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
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
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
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
                    backgroundColor: scheme.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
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
