import 'dart:convert';
import 'dart:ui' show CheckedState, ImageByteFormat, Tristate;
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer, RendererBinding;
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';

import '../modules/bikeshop/services/workshop_command_outbox.dart';
import '../modules/settings/services/appearance_service.dart';
import '../shared/services/network/resilient_http_client.dart';
import '../shared/services/notification_service.dart';
import 'agent_frame.dart';
import 'agent_web_views.dart';

/// Debug-only input channel so an agent can drive the app **without touching
/// the owner's cursor**.
///
/// The previous path posted real `CGEvent`s to the window server, which moves
/// the actual pointer and steals focus — so the owner and the agent fought over
/// one mouse, and either could invalidate the other's action mid-gesture.
///
/// These extensions instead hand synthetic [PointerEvent]s straight to
/// [GestureBinding], which is the same thing `WidgetController` does in widget
/// tests. Consequences:
///
/// - the system cursor never moves, so the owner keeps using the Mac normally;
/// - the window does not need focus, or even to be visible;
/// - coordinates are deterministic instead of racing window position;
/// - an installed build can no longer steal the click, because the event is
///   delivered inside this process rather than aimed at a screen coordinate.
///
/// The trade-off is honest: this bypasses the OS event path, so it cannot catch
/// a defect that lives *in* that path (a window that never receives events at
/// all). For that case the CGEvent driver stays available in `app_control.sh`.
///
/// Never registered outside debug: [kDebugMode] gates the whole thing, so no
/// release build exposes an input channel.
void registerAgentInputExtensions() {
  if (!kDebugMode) return;
  if (_registered) return;
  _registered = true;
  WorkshopCommandOutbox.registerDebugExtension();
  ResilientHttpClient.registerDebugExtension();
  NotificationService.registerDebugExtension();

  developer.registerExtension('ext.vinabike.input.info', (_, __) async {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    return _ok({
      'devicePixelRatio': view?.devicePixelRatio,
      'logicalWidth':
          view == null ? null : view.physicalSize.width / view.devicePixelRatio,
      'logicalHeight': view == null
          ? null
          : view.physicalSize.height / view.devicePixelRatio,
      'physicalWidth': view?.physicalSize.width,
      'physicalHeight': view?.physicalSize.height,
    });
  });

  developer.registerExtension('ext.vinabike.input.tap', (_, params) async {
    final at = _offset(params);
    if (at == null) return _err('x and y are required');
    // Con la ventana tapada nadie dibuja: sin esto, el clic que sigue a uno que
    // abrió un calendario cae todavía sobre la página de abajo (2026-12-23).
    await _pumpFrames(frames: _settleFrames);
    await _tap(
      at,
      holdMs: int.tryParse(params['ms'] ?? '') ?? 40,
      mouse: params['mouse'] == '1',
    );
    await _pumpFrames(frames: _settleFrames);
    return _ok({
      'tapped': [at.dx, at.dy]
    });
  });

  // ── Tocar por identidad, no por píxel ─────────────────────────────────────
  //
  // Clicar por coordenada es frágil por una razón concreta: la captura y el
  // clic viven en espacios distintos. El frame puede venir a 1360x757 o a
  // 3024x1632 según el devicePixelRatio y el tamaño de ventana del momento, así
  // que toda coordenada leída de una captura anterior queda corrida en cuanto
  // algo cambia de escala. Reiniciar la app basta para invalidarlas todas.
  //
  // `find` resuelve el objetivo por su ValueKey o por su etiqueta de semántica
  // y devuelve su rectángulo REAL en coordenadas lógicas. `tapOn` hace las dos
  // cosas de una: ubica y toca, y responde qué tocó — así el agente no pierde
  // conciencia de dónde cayó el evento.
  // ── Leer la pantalla como la lee un lector de pantalla ────────────────────
  //
  // Una captura dice cómo se ve; no dice qué ESTÁ. Si un botón está
  // deshabilitado, si una fila está seleccionada o si un campo tiene foco son
  // hechos que mirando píxeles hay que deducir del color — y deducir es
  // exactamente lo que hace que un agente afirme cosas falsas.
  //
  // El árbol de semántica es la fuente estructurada: es lo que Flutter le
  // entrega a VoiceOver, así que refleja la app como la recibe una persona que
  // no la está mirando. Sale en texto, así que cuesta una fracción de lo que
  // cuesta una imagen.
  // Lo que `shot` corre antes de fotografiar: con la ventana tapada o la
  // pantalla dormida, la imagen era la de antes del último cambio.
  developer.registerExtension('ext.vinabike.input.settle', (_, __) async {
    return _ok({'forcedFrame': await _pumpFrames(frames: _settleFrames)});
  });

  // La app en otro tamaño, clara u oscura, sin mover la ventana del dueño ni
  // cambiar su preferencia. Lo que no se nombra vuelve a lo de siempre.
  developer.registerExtension('ext.vinabike.input.view', (_, params) async {
    final width = double.tryParse(params['width'] ?? '');
    final height = double.tryParse(params['height'] ?? '');
    if ((width == null) != (height == null)) {
      return _err('ancho y alto van juntos');
    }
    AgentFrame.size.value =
        width == null || height == null ? null : Size(width, height);
    AppearanceService.debugThemeMode.value = switch (params['theme']) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => null,
    };
    await _pumpFrames(frames: _settleFrames);
    return _ok({
      'width': AgentFrame.size.value?.width,
      'height': AgentFrame.size.value?.height,
      'theme': AppearanceService.debugThemeMode.value?.name,
    });
  });

  // La misma pantalla a [scale] píxeles por punto, para mirarla en un teléfono:
  // `_flutter.screenshot` sale a la densidad del monitor, y en uno externo es 1.
  // Sin vistas nativas: la del editor del sitio se pide con `webShot`.
  developer.registerExtension('ext.vinabike.input.picture', (_, params) async {
    final scale = double.tryParse(params['scale'] ?? '') ?? 2;
    if (scale < 1 || scale > 3) return _err('la escala va de 1 a 3');
    await _pumpFrames(frames: _settleFrames);
    final view = RendererBinding.instance.renderViews.firstOrNull;
    final layer = view?.debugLayer;
    if (view == null || layer is! OffsetLayer) return _err('nada dibujado');
    // En otro tamaño, sólo la app: el resto de la ventana queda vacío.
    final ratio = view.flutterView.devicePixelRatio;
    final fit = AgentFrame.scaleIn(view.paintBounds.size / ratio);
    final drawn = AgentFrame.size.value;
    final image = await layer.toImage(
      drawn == null ? view.paintBounds : Offset.zero & (drawn * fit * ratio),
      pixelRatio: scale / ratio / fit,
    );
    try {
      final png = await image.toByteData(format: ImageByteFormat.png);
      if (png == null) return _err('la pantalla no dio imagen');
      return _ok({'png': base64Encode(png.buffer.asUint8List())});
    } finally {
      image.dispose();
    }
  });

  developer.registerExtension('ext.vinabike.input.tree', (_, params) async {
    final binding = WidgetsBinding.instance;
    // La semántica no se compila si nadie la pidió: hay que encenderla y que
    // corra un frame para que el árbol exista.
    final handle = binding.ensureSemantics();
    try {
      // Dos frames, no uno. El primero tras encender la semántica publica el
      // marco —rail, pestañas, toolbar— y deja el contenido del workspace a
      // medias: con un solo frame, Nóminas devolvía el shell y ni una fila.
      // Un árbol incompleto es peor que ninguno, porque se lee igual que una
      // pantalla donde el control no existe.
      final forced = await _pumpFrames(frames: 2);
      final root = binding.rootElement?.renderObject?.debugSemantics;
      if (root == null) return _err('sin árbol de semántica');
      final filter = params['filter']?.trim().toLowerCase();
      final lines = <String>[];
      _describeSemantics(root, 0, lines, filter);
      return _ok({'lines': lines, 'forcedFrame': forced});
    } finally {
      handle.dispose();
    }
  });

  developer.registerExtension('ext.vinabike.input.find', (_, params) async {
    // Sobre layout vigente: un objetivo se busca en el árbol de AHORA, no en el
    // del último frame que el engine tuvo ganas de entregar.
    await _pumpFrames(frames: _settleFrames);
    final matches = locateAgentInputTargetsForTesting(
      params['key'],
      params['label'],
    );
    if (matches.isEmpty) return _err('sin coincidencias');
    return _ok({'matches': matches});
  });

  developer.registerExtension('ext.vinabike.input.tapOn', (_, params) async {
    await _pumpFrames(frames: _settleFrames);
    final result = await tapAgentInputTargetForTesting(
      params,
    );
    if (result['ok'] != true) {
      return _err(result['error']?.toString() ?? 'objetivo no tocable');
    }
    // Y después del toque, para que su consecuencia exista cuando el agente
    // pregunte por ella en la llamada siguiente.
    await _pumpFrames(frames: _settleFrames);
    return _ok({'tapped': result['tapped']});
  });

  developer.registerExtension('ext.vinabike.input.enterText',
      (_, params) async {
    await _pumpFrames(frames: _settleFrames);
    final result = await enterTextAgentInputTargetForTesting(params);
    if (result['ok'] != true) {
      return _err(result['error']?.toString() ?? 'objetivo no editable');
    }
    await _pumpFrames(frames: _settleFrames);
    return _ok({
      'target': result['target'],
      'text': result['text'],
      'length': result['length'],
    });
  });

  developer.registerExtension('ext.vinabike.input.scroll', (_, params) async {
    final at = _offset(params);
    if (at == null) return _err('x and y are required');
    final dy = double.tryParse(params['dy'] ?? '') ?? 0;
    final dx = double.tryParse(params['dx'] ?? '') ?? 0;
    _dispatch(PointerScrollEvent(
      position: at,
      scrollDelta: Offset(dx, dy),
      viewId: _viewId,
    ));
    return _ok({
      'scrolled': [dx, dy]
    });
  });

  // Un mouse sintético que pasa por encima sin apretar: hover de filas,
  // menús que se arman al entrar. Va de (x, y) a (x2, y2) en `steps` pasos
  // de `ms` milisegundos y se queda ahí; `leave=1` lo retira al final. El
  // cursor real del dueño no se mueve.
  developer.registerExtension('ext.vinabike.input.hover', (_, params) async {
    final from = _offset(params);
    if (from == null) return _err('x and y are required');
    final toX = double.tryParse(params['x2'] ?? '');
    final toY = double.tryParse(params['y2'] ?? '');
    final to = toX == null || toY == null ? from : Offset(toX, toY);
    await _hover(
      from,
      to,
      steps: int.tryParse(params['steps'] ?? '') ?? 1,
      stepMs: int.tryParse(params['ms'] ?? '') ?? 16,
      leave: params['leave'] == '1',
    );
    return _ok({
      'hovered': [from.dx, from.dy, to.dx, to.dy]
    });
  });

  developer.registerExtension('ext.vinabike.input.drag', (_, params) async {
    final from = _offset(params);
    final toX = double.tryParse(params['x2'] ?? '');
    final toY = double.tryParse(params['y2'] ?? '');
    if (from == null || toX == null || toY == null) {
      return _err('x, y, x2 and y2 are required');
    }
    await _drag(from, Offset(toX, toY),
        steps: int.tryParse(params['steps'] ?? '') ?? 12,
        mouse: params['mouse'] == '1');
    return _ok({
      'dragged': [from.dx, from.dy, toX, toY]
    });
  });

  // Inside a native web view (the site editor's «Vista HTML»): what `read`,
  // `shot` and the synthetic pointers above cannot reach.
  developer.registerExtension('ext.vinabike.input.webEval', (_, params) async {
    final view = agentWebView(params['name']);
    if (view == null) {
      return _err('sin vista web a la vista: $agentWebViewNames');
    }
    final source = params['source'];
    if (source == null || source.isEmpty) return _err('source is required');
    try {
      final value = await view.evaluate(source);
      return _ok({'value': _jsonSafe(value)});
    } on Object catch (error) {
      return _err('la página no contestó: $error');
    }
  });

  developer.registerExtension('ext.vinabike.input.webShot', (_, params) async {
    final view = agentWebView(params['name']);
    if (view == null) {
      return _err('sin vista web a la vista: $agentWebViewNames');
    }
    try {
      final png = await view.snapshot();
      if (png == null || png.isEmpty) return _err('la vista no dio imagen');
      return _ok({'png': base64Encode(png)});
    } on Object catch (error) {
      return _err('la vista no dio imagen: $error');
    }
  });
}

/// What a page answered, as JSON can carry it.
Object? _jsonSafe(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is List) return [for (final item in value) _jsonSafe(item)];
  if (value is Map) {
    return {
      for (final entry in value.entries) '${entry.key}': _jsonSafe(entry.value),
    };
  }
  return '$value';
}

bool _registered = false;

/// Frames que se corren para dar por asentada una interacción: ~320 ms, que
/// cubre las transiciones del shell (`PayrollTokens.base` es 200 ms y la de
/// panel 380 ms se ve empezada, que es lo que hace falta para ubicar).
const int _settleFrames = 20;
int _pointer = 7000;

int get _viewId =>
    WidgetsBinding.instance.platformDispatcher.implicitView?.viewId ?? 0;

Offset? _offset(Map<String, String> params) {
  final x = double.tryParse(params['x'] ?? '');
  final y = double.tryParse(params['y'] ?? '');
  if (x == null || y == null) return null;
  return Offset(x, y);
}

/// Aplana el árbol de semántica a líneas indentadas.
///
/// Sólo se emite un nodo que aporte algo —etiqueta, valor o un flag de
/// interacción— porque el árbol crudo está lleno de nodos de agrupación que no
/// dicen nada y sólo gastarían contexto. `filter` deja pasar únicamente las
/// ramas cuyo texto contiene lo buscado, para poder mirar una sola zona.
/// Corre [frames] frames y devuelve `true` si hubo que dibujarlos a mano.
///
/// **Por qué existe.** El engine sólo entrega frames mientras la app está
/// visible: si el ciclo de vida cae a `hidden` —la ventana tapada por otra, que
/// es el estado normal cuando el dueño trabaja mientras el agente verifica—
/// `scheduleFrame()` pasa a ser un no-op y la app queda **congelada, pero
/// viva**. Dos consecuencias que costaron una ronda cada una el 31/07:
///
/// - `read` esperaba `endOfFrame` sin límite y no volvía nunca, mientras `shot`
///   seguía respondiendo. `_flutter.screenshot` rasteriza el árbol de capas que
///   ya existe, así que no necesita frame nuevo: la app parecía muerta y no lo
///   estaba, y parecía viva y no respondía.
/// - un `tap` marcaba el estado nuevo pero sin frame no había layout nuevo, así
///   que el control que ese toque acababa de abrir todavía no existía para el
///   `find` siguiente. Se leyó como «el menú no se expande».
///
/// Pedido a la fuerza, el engine sí lo entrega con la ventana tapada y con la
/// pantalla dormida (2026-12-22): el que no hacía nada era `scheduleFrame()`,
/// del lado de Dart. Dibujado a mano, una página recién abierta no llegaba a
/// montarse, así que eso queda para cuando ni a la fuerza llega.
///
/// Dibujar el frame a mano es lo mismo que hace el binding de tests, y
/// `drawFrame` incluye el `flushSemantics`. El timestamp **avanza** en cada
/// vuelta: sin eso las animaciones no corren y un panel plegado se queda a
/// medio abrir para siempre.
Future<bool> _pumpFrames({int frames = 2}) async {
  final binding = WidgetsBinding.instance;
  var arrived = true;
  for (var i = 0; i < frames && arrived; i++) {
    binding.scheduleForcedFrame();
    await binding.endOfFrame.timeout(
      const Duration(seconds: 3),
      onTimeout: () {
        arrived = false;
      },
    );
  }
  if (arrived) return false;
  // Sólo desde reposo: entrar a la mitad de un frame ajeno sí rompería.
  if (binding.schedulerPhase != SchedulerPhase.idle) return true;
  var stamp = binding.currentSystemFrameTimeStamp;
  for (var i = 0; i < frames; i++) {
    stamp += const Duration(milliseconds: 16);
    binding.handleBeginFrame(stamp);
    binding.handleDrawFrame();
  }
  return true;
}

void _describeSemantics(
  SemanticsNode node,
  int depth,
  List<String> out,
  String? filter,
) {
  final data = node.getSemanticsData();
  final value = data.value.trim();
  // An icon button names itself with its tooltip, which reaches VoiceOver as
  // `tooltip`, not `label`. Printing only the label showed every such button
  // as a nameless `[botón] · 48x48`: on 2026-11-02 that read as «the product
  // editor's back arrow has no label» when it says «Volver».
  final tooltip = data.tooltip.trim();
  final ownLabel = data.label.trim();
  final label = ownLabel.isEmpty
      ? tooltip
      : (tooltip.isEmpty || tooltip == ownLabel
          ? ownLabel
          : '$ownLabel · tooltip «$tooltip»');

  // En 3.38 los flags con estado son `Tristate`: `null` significa que el nodo
  // no declara ese estado, y es distinto de declararlo en falso. Un botón sin
  // estado de habilitación no es un botón deshabilitado.
  final f = data.flagsCollection;
  final flags = <String>[
    if (f.isButton) 'botón',
    if (f.isLink) 'enlace',
    if (f.isTextField) 'campo',
    if (f.isHeader) 'encabezado',
    if (f.isEnabled == Tristate.isFalse) 'DESHABILITADO',
    if (f.isSelected == Tristate.isTrue) 'seleccionado',
    // Un segmento o una opción de radio dice su estado con «checked» (en un
    // grupo excluyente), una casilla también, y un interruptor con
    // «toggled». Hasta el 2026-12-10 no se leían: el tema elegido se veía
    // igual que los otros y un día de la semana sin su interruptor.
    if (f.isChecked == CheckedState.isTrue)
      f.isInMutuallyExclusiveGroup ? 'elegido' : 'marcado',
    if (f.isChecked == CheckedState.isFalse && !f.isInMutuallyExclusiveGroup)
      'sin marcar',
    if (f.isChecked == CheckedState.mixed) 'en parte',
    if (f.isToggled == Tristate.isTrue) 'encendido',
    if (f.isToggled == Tristate.isFalse) 'apagado',
    if (f.isFocused == Tristate.isTrue) 'con foco',
    if (f.isExpanded != Tristate.none)
      (f.isExpanded == Tristate.isTrue ? 'abierto' : 'cerrado'),
  ];

  final interesting = label.isNotEmpty || value.isNotEmpty || flags.isNotEmpty;
  if (interesting) {
    final rect = node.rect;
    final where = '${rect.width.toStringAsFixed(0)}x'
        '${rect.height.toStringAsFixed(0)}';
    final parts = <String>[
      if (label.isNotEmpty) label,
      if (value.isNotEmpty) '= $value',
      if (flags.isNotEmpty) '[${flags.join(' ')}]',
      where,
    ];
    final line = '${'  ' * depth}${parts.join(' · ')}';
    if (filter == null ||
        filter.isEmpty ||
        line.toLowerCase().contains(filter)) {
      out.add(line);
    }
  }

  node.visitChildren((child) {
    _describeSemantics(child, interesting ? depth + 1 : depth, out, filter);
    return true;
  });
}

class _LocatedAgentInputTarget {
  const _LocatedAgentInputTarget({
    required this.element,
    required this.rect,
    required this.tapPoint,
    required this.key,
    required this.label,
    required this.widgetName,
  });

  final Element element;
  final Rect rect;
  final Offset tapPoint;
  final String? key;
  final String? label;
  final String widgetName;

  Map<String, Object?> toJson() => {
        'key': key,
        'label': label,
        'widget': widgetName,
        'left': rect.left,
        'top': rect.top,
        'width': rect.width,
        'height': rect.height,
        'centerX': tapPoint.dx,
        'centerY': tapPoint.dy,
      };
}

/// The lines `read` prints for [root], as the extension builds them.
@visibleForTesting
List<String> describeAgentSemanticsForTesting(
  SemanticsNode root, {
  String? filter,
}) {
  final lines = <String>[];
  _describeSemantics(root, 0, lines, filter?.trim().toLowerCase());
  return lines;
}

/// Returns only live targets whose chosen point is inside the Flutter viewport
/// and whose render branch wins hit testing at that point.
@visibleForTesting
List<Map<String, Object?>> locateAgentInputTargetsForTesting(
  String? key,
  String? label,
) =>
    _locateAgentInputTargets(key, label)
        .map((target) => target.toJson())
        .toList(growable: false);

/// Resolves and taps one live target. The injected dispatcher lets tests prove
/// that every invalid or ambiguous request produces zero pointer events.
@visibleForTesting
Future<Map<String, Object?>> tapAgentInputTargetForTesting(
  Map<String, String> params, {
  Future<void> Function(Offset)? tap,
}) async {
  final resolution = _resolveAgentInputTarget(params);
  final target = resolution.target;
  if (target == null) {
    return {'ok': false, 'error': resolution.error};
  }
  await (tap ?? _tap)(target.tapPoint);
  return {'ok': true, 'tapped': target.toJson()};
}

/// Enters text through Flutter's real [EditableTextState] instead of mutating
/// the macOS accessibility proxy.
///
/// Flutter's macOS accessibility bridge can accept an AX value without
/// forwarding that value to the Dart [TextEditingController]. That produces a
/// dangerous false positive for automation: VoiceOver/AX reports the text,
/// while the rendered field and the submit callback still see an empty value.
/// This debug-only path uses the same user-edit pipeline as platform input, so
/// formatters, `onChanged`, selection and the controller stay coherent.
@visibleForTesting
Future<Map<String, Object?>> enterTextAgentInputTargetForTesting(
  Map<String, String> params,
) async {
  if (!params.containsKey('text')) {
    return const {'ok': false, 'error': 'text es requerido'};
  }

  // Un campo sin clave ni nombre se toca primero, y se escribe en el que tiene
  // el foco: el teclado del sistema trae la app encima de lo que el dueño use.
  final isFocused = params['focused'] == '1';
  final _LocatedAgentInputTarget? target;
  final EditableTextState? editable;
  if (isFocused) {
    target = null;
    editable = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
  } else {
    final resolution = _resolveAgentInputTarget(params);
    target = resolution.target;
    if (target == null) {
      return {'ok': false, 'error': resolution.error};
    }
    editable = _findEditableTextState(target.element);
  }
  if (editable == null) {
    return {
      'ok': false,
      'error': isFocused
          ? 'ningún campo de texto tiene el foco'
          : 'el objetivo no contiene un campo de texto editable',
    };
  }
  if (editable.widget.readOnly) {
    return const {'ok': false, 'error': 'el campo es de solo lectura'};
  }

  final requestedText = params['text']!;
  editable.userUpdateTextEditingValue(
    TextEditingValue(
      text: requestedText,
      selection: TextSelection.collapsed(offset: requestedText.length),
    ),
    SelectionChangedCause.keyboard,
  );

  final actual = editable.textEditingValue;
  return {
    'ok': true,
    'target': target?.toJson() ?? const {'label': 'el campo con foco'},
    'text': actual.text,
    'length': actual.text.length,
  };
}

class _AgentInputTargetResolution {
  const _AgentInputTargetResolution._({this.target, this.error});

  const _AgentInputTargetResolution.found(_LocatedAgentInputTarget target)
      : this._(target: target);

  const _AgentInputTargetResolution.rejected(String error)
      : this._(error: error);

  final _LocatedAgentInputTarget? target;
  final String? error;
}

_AgentInputTargetResolution _resolveAgentInputTarget(
  Map<String, String> params,
) {
  var matches = _locateAgentInputTargets(params['key'], params['label']);
  if (matches.isEmpty) {
    return const _AgentInputTargetResolution.rejected(
      'sin coincidencias: nada que controlar',
    );
  }

  // A label is matched by substring to FIND things, never to TOUCH them
  // unasked: on 2026-10-13 `tap --label Cerrar`, meant for an order dialog
  // that was no longer open, hit «Cerrar Sesión» and signed the owner out.
  // Touching takes the whole text unless the caller asks for `partial`.
  final wantedLabel = params['label']?.trim().toLowerCase() ?? '';
  final byKey = (params['key']?.trim() ?? '').isNotEmpty;
  if (!byKey && wantedLabel.isNotEmpty && params['partial'] != 'true') {
    final exact = matches
        .where((match) => match.label?.trim().toLowerCase() == wantedLabel)
        .toList(growable: false);
    if (exact.isEmpty) {
      return _AgentInputTargetResolution.rejected(
        'sólo coincidencias parciales, no se toca ninguna: '
        '${matches.map((match) => match.label).toList()}. '
        'Pasa el texto completo, o partial=true si de verdad es esa.',
      );
    }
    matches = exact;
  }

  final rawIndex = params['index'];
  final int index;
  if (rawIndex == null || rawIndex.trim().isEmpty) {
    if (matches.length > 1) {
      return _AgentInputTargetResolution.rejected(
        '${matches.length} coincidencias; pasa index=N. '
        '${matches.map((match) => match.label ?? match.key).toList()}',
      );
    }
    index = 0;
  } else {
    final parsed = int.tryParse(rawIndex);
    if (parsed == null) {
      return const _AgentInputTargetResolution.rejected(
        'index debe ser un entero',
      );
    }
    index = parsed;
  }

  if (index < 0 || index >= matches.length) {
    return _AgentInputTargetResolution.rejected(
      'index $index fuera de rango (${matches.length})',
    );
  }
  return _AgentInputTargetResolution.found(matches[index]);
}

EditableTextState? _findEditableTextState(Element target) {
  EditableTextState? found;

  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement && element.state is EditableTextState) {
      found = element.state as EditableTextState;
      return;
    }
    element.visitChildren(visit);
  }

  visit(target);
  return found;
}

/// Recorre el árbol vivo buscando por `ValueKey<String>` o por etiqueta de
/// semántica. Un objetivo se devuelve sólo si el punto que se tocará es
/// visible, habilitado y pertenece a su rama en el hit test vivo.
List<_LocatedAgentInputTarget> _locateAgentInputTargets(
  String? key,
  String? label,
) {
  final wanted = key?.trim();
  final wantedLabel = label?.trim().toLowerCase();
  if ((wanted == null || wanted.isEmpty) &&
      (wantedLabel == null || wantedLabel.isEmpty)) {
    return const [];
  }
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null || view.devicePixelRatio <= 0) return const [];
  final viewport = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  final found = <_LocatedAgentInputTarget>[];
  void visit(Element element) {
    final widget = element.widget;
    var hit = false;
    String? matchedLabel;

    if (wanted != null && wanted.isNotEmpty) {
      final widgetKey = widget.key;
      if (widgetKey is ValueKey<String> && widgetKey.value == wanted) {
        hit = true;
      }
    }
    if (!hit && wantedLabel != null && wantedLabel.isNotEmpty) {
      if (widget is Semantics) {
        final semanticLabel = widget.properties.label;
        if (semanticLabel != null &&
            semanticLabel.toLowerCase().contains(wantedLabel)) {
          hit = true;
          matchedLabel = semanticLabel;
        }
      } else if (widget is Text) {
        final text = widget.data ?? widget.textSpan?.toPlainText();
        if (text != null && text.toLowerCase().contains(wantedLabel)) {
          hit = true;
          matchedLabel = text;
        }
      } else if (widget is Tooltip) {
        // The name of an icon button (`IconButton(tooltip: 'Volver')`).
        final message = widget.message ?? widget.richMessage?.toPlainText();
        if (message != null && message.toLowerCase().contains(wantedLabel)) {
          hit = true;
          matchedLabel = message;
        }
      }
    }

    if (hit) {
      final object = element.renderObject;
      if (object is RenderBox && object.hasSize && object.attached) {
        final size = object.size;
        if (size.width > 0 && size.height > 0) {
          final origin = object.localToGlobal(Offset.zero);
          final bottomRight =
              object.localToGlobal(size.bottomRight(Offset.zero));
          final rect = Rect.fromPoints(origin, bottomRight);
          final visibleRect = rect.intersect(viewport);
          if (!visibleRect.isEmpty &&
              visibleRect.center.dx.isFinite &&
              visibleRect.center.dy.isFinite &&
              !_isAgentInputBlocked(element) &&
              _hitTestBelongsTo(object, visibleRect.center, view.viewId)) {
            final candidate = _LocatedAgentInputTarget(
              element: element,
              rect: rect,
              tapPoint: visibleRect.center,
              key: widget.key is ValueKey<String>
                  ? (widget.key! as ValueKey<String>).value
                  : null,
              label: matchedLabel,
              widgetName: widget.runtimeType.toString(),
            );
            _addDeduplicatedAgentTarget(found, candidate);
          }
        }
      }
    }
    element.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

bool _isAgentInputBlocked(Element element) {
  var blocked = _widgetBlocksAgentInput(element.widget);
  element.visitAncestorElements((ancestor) {
    blocked = blocked || _widgetBlocksAgentInput(ancestor.widget);
    return !blocked;
  });
  return blocked;
}

bool _widgetBlocksAgentInput(Widget widget) {
  if (widget is Offstage && widget.offstage) return true;
  if (widget is IgnorePointer && widget.ignoring) return true;
  if (widget is AbsorbPointer && widget.absorbing) return true;
  if (widget is Semantics && widget.properties.enabled == false) return true;
  if (widget is ButtonStyleButton && !widget.enabled) return true;
  if (widget is IconButton && widget.onPressed == null) return true;
  if (widget is TextField && widget.enabled == false) return true;
  return false;
}

bool _hitTestBelongsTo(RenderObject candidate, Offset point, int viewId) {
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(result, point, viewId);
  for (final entry in result.path) {
    final target = entry.target;
    if (target is! RenderObject) continue;
    RenderObject? current = target;
    while (current != null) {
      if (identical(current, candidate)) return true;
      final parent = current.parent;
      current = parent is RenderObject ? parent : null;
    }
  }
  return false;
}

void _addDeduplicatedAgentTarget(
  List<_LocatedAgentInputTarget> found,
  _LocatedAgentInputTarget candidate,
) {
  for (var index = 0; index < found.length; index += 1) {
    final existing = found[index];
    if (!_elementsShareBranch(existing.element, candidate.element)) continue;
    if (existing.element.widget is Semantics) return;
    if (candidate.element.widget is Semantics) {
      found[index] = candidate;
      return;
    }
  }
  found.add(candidate);
}

bool _elementsShareBranch(Element left, Element right) =>
    _isElementAncestor(left, right) || _isElementAncestor(right, left);

bool _isElementAncestor(Element possibleAncestor, Element element) {
  var found = false;
  element.visitAncestorElements((ancestor) {
    found = identical(ancestor, possibleAncestor);
    return !found;
  });
  return found;
}

void _dispatch(PointerEvent event) =>
    GestureBinding.instance.handlePointerEvent(event);

/// Un clic. Por defecto es un dedo que suelta a los 40 ms.
///
/// Con [mouse] es el mouse sintético, y [holdMs] es lo que dura apretado. El
/// clic de una persona pasa de 100 ms, y ahí Flutter hace cosas que con uno
/// corto no hace (anota dónde se empezó a marcar texto): las listas que subían
/// solas estuvieron 39 días sin verse en ninguna prueba con esta herramienta
/// (2026-12-23).
Future<void> _tap(Offset at, {int holdMs = 40, bool mouse = false}) async {
  final id = _pointer++;
  // A hover first, so widgets that only arm on enter (menus, hover rows) see
  // the pointer arrive instead of a down event materialising out of nowhere.
  if (mouse) {
    await _hover(at, at, steps: 1, stepMs: 16, leave: false);
  } else {
    _dispatch(PointerHoverEvent(position: at, viewId: _viewId));
  }
  final kind = mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch;
  final device = mouse ? _hoverDevice : 0;
  _dispatch(PointerDownEvent(
    pointer: id,
    device: device,
    kind: kind,
    position: at,
    viewId: _viewId,
  ));
  await Future<void>.delayed(Duration(milliseconds: holdMs));
  _dispatch(PointerUpEvent(
    pointer: id,
    device: device,
    kind: kind,
    position: at,
    viewId: _viewId,
  ));
  // Let the tap settle before the caller screenshots it.
  await Future<void>.delayed(const Duration(milliseconds: 60));
}

/// El mouse sintético del hover: un dispositivo propio, para no pisar el
/// estado del mouse real.
const int _hoverDevice = 9301;
bool _hoverDeviceAdded = false;

Future<void> _hover(
  Offset from,
  Offset to, {
  required int steps,
  required int stepMs,
  required bool leave,
}) async {
  if (!_hoverDeviceAdded) {
    _dispatch(PointerAddedEvent(
      kind: PointerDeviceKind.mouse,
      device: _hoverDevice,
      position: from,
      viewId: _viewId,
    ));
    _hoverDeviceAdded = true;
  }
  final count = steps < 1 ? 1 : steps;
  for (var i = 0; i <= count; i++) {
    _dispatch(PointerHoverEvent(
      kind: PointerDeviceKind.mouse,
      device: _hoverDevice,
      position: Offset.lerp(from, to, i / count)!,
      viewId: _viewId,
    ));
    await Future<void>.delayed(Duration(milliseconds: stepMs));
  }
  if (leave) {
    _dispatch(PointerRemovedEvent(
      kind: PointerDeviceKind.mouse,
      device: _hoverDevice,
      position: to,
      viewId: _viewId,
    ));
    _hoverDeviceAdded = false;
  }
}

Future<void> _drag(
  Offset from,
  Offset to, {
  int steps = 12,
  bool mouse = false,
}) async {
  final id = _pointer++;
  if (mouse) await _hover(from, from, steps: 1, stepMs: 16, leave: false);
  final kind = mouse ? PointerDeviceKind.mouse : PointerDeviceKind.touch;
  final device = mouse ? _hoverDevice : 0;
  _dispatch(PointerDownEvent(
    pointer: id,
    device: device,
    kind: kind,
    position: from,
    viewId: _viewId,
  ));
  var previous = from;
  for (var i = 1; i <= steps; i++) {
    final at = Offset.lerp(from, to, i / steps)!;
    _dispatch(PointerMoveEvent(
      pointer: id,
      device: device,
      kind: kind,
      position: at,
      delta: at - previous,
      viewId: _viewId,
    ));
    previous = at;
    await Future<void>.delayed(const Duration(milliseconds: 12));
  }
  _dispatch(PointerUpEvent(
    pointer: id,
    device: device,
    kind: kind,
    position: to,
    viewId: _viewId,
  ));
  await Future<void>.delayed(const Duration(milliseconds: 60));
}

developer.ServiceExtensionResponse _ok(Map<String, Object?> body) =>
    developer.ServiceExtensionResponse.result(
        jsonEncode({'ok': true, ...body}));

developer.ServiceExtensionResponse _err(String message) =>
    developer.ServiceExtensionResponse.error(
      developer.ServiceExtensionResponse.invalidParams,
      jsonEncode({'ok': false, 'error': message}),
    );
