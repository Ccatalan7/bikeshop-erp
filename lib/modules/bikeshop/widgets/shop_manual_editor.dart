import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_searchable_select.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../messaging/services/spoken_draft.dart';
import '../../messaging/widgets/spoken_bar.dart';
import '../models/shop_manual.dart';
import '../services/shop_manual_controller.dart';
import '../services/shop_manual_service.dart';

/// Qué pasó con lo que se abrió.
enum ShopManualEditorResult { saved, removed }

/// Corregir una regla, agregar una o contestar una pregunta. En el escritorio
/// es una ventana; en el teléfono, la pantalla entera.
Future<ShopManualEditorResult?> showShopManualEditor(
  BuildContext context, {
  required ShopManualController controller,
  ShopManualEntry? entry,
  ShopManualQuestion? question,
  ShopManualArea? area,
}) {
  final touch = ResponsiveViewport.usesCompactShell(context);
  Widget editor(BuildContext host) => ShopManualEditor(
        controller: controller,
        entry: entry,
        question: question,
        area: area,
        touch: touch,
        onClose: (result) => Navigator.of(host).pop(result),
      );
  if (touch) {
    return showModalBottomSheet<ShopManualEditorResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Arrastrar la cerraría sin preguntar por lo escrito.
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      builder: (host) => SizedBox(
        height: MediaQuery.sizeOf(host).height,
        child: SafeArea(top: false, child: editor(host)),
      ),
    );
  }
  return showDialog<ShopManualEditorResult>(
    context: context,
    builder: (host) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Theme.of(host).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: math.min(760, MediaQuery.sizeOf(host).height - 48),
        ),
        child: editor(host),
      ),
    ),
  );
}

class ShopManualEditor extends StatefulWidget {
  const ShopManualEditor({
    super.key,
    required this.controller,
    required this.onClose,
    this.entry,
    this.question,
    this.area,
    this.touch = false,
  });

  final ShopManualController controller;
  final ValueChanged<ShopManualEditorResult?> onClose;
  final ShopManualEntry? entry;
  final ShopManualQuestion? question;

  /// El tema que se estaba mirando: ahí parte una regla nueva.
  final ShopManualArea? area;
  final bool touch;

  @override
  State<ShopManualEditor> createState() => _ShopManualEditorState();
}

class _ShopManualEditorState extends State<ShopManualEditor>
    with HoldsUnsavedWork<ShopManualEditor> {
  late final _title = TextEditingController(text: widget.entry?.title);

  /// La respuesta de una pregunta es la misma que en «Hoy», también a medias.
  late final SpokenDraft? _draft = switch (widget.question) {
    final question? => SpokenDraft.of(
        shopManualDraftKey(question.id),
        place: 'manual',
        about: ShopManualAsk(
          id: question.id,
          title: question.question,
          body: question.context,
          isQuestion: true,
          canSpeak: _canSpeak,
        ),
        name: 'Manual del taller',
      ),
    null => null,
  };
  late final _body =
      _draft?.text ?? TextEditingController(text: widget.entry?.body);
  late final _why = TextEditingController(text: widget.entry?.why);
  late ShopManualArea? _area = widget.entry?.area ?? widget.area;
  bool _saving = false;
  String? _error;

  /// La llave del último intento y lo que llevaba: repetirlo no deja dos
  /// reglas; con otro texto es otro guardado.
  String? _key;
  Object? _sent;

  bool get _asks => widget.question != null;
  bool get _canSpeak => widget.controller.whole?.canSpeak ?? false;
  bool get _speaking => _draft != null && _draft.stage != SpokenStage.quiet;

  Object get _written => (
        _area,
        _title.text.trim(),
        _body.text.trim(),
        _why.text.trim(),
      );

  late final Object _before = _written;

  bool get _dirty => _draft == null ? _written != _before : !_draft.isEmpty;

  /// Una respuesta la cuida su borrador: cerrar no la bota.
  bool get _wouldLose => _draft == null && _dirty;

  @override
  bool get holdsUnsavedWork => _saving || _wouldLose;

  bool get _complete => _asks
      ? _body.text.trim().length >= 4 && ShopManual.tooLong(_body.text) == null
      : _area != null &&
          _title.text.trim().length >= 4 &&
          _body.text.trim().length >= 4;

  @override
  void initState() {
    super.initState();
    // Se fija antes de que alguien escriba.
    _before;
    for (final field in [_title, _body, _why, if (_draft != null) _draft]) {
      field.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    if (_draft case final draft?) {
      draft
        ..removeListener(_changed)
        ..text.removeListener(_changed)
        ..leave(shopManualDraftKey(widget.question!.id));
    } else {
      _body.dispose();
    }
    _why.dispose();
    super.dispose();
  }

  void _changed() => setState(() => _error = null);

  Future<void> _run(
    Future<Object?> Function() action,
    ShopManualEditorResult result,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    if (error == null) {
      _draft?.text.clear();
      return widget.onClose(result);
    }
    setState(() {
      _saving = false;
      _error = ShopManualService.isGone(error)
          ? 'Cambió recién en otro equipo'
          : 'No se guardó';
    });
  }

  Future<void> _save() => _run(() {
        if (widget.question case final question?) {
          return widget.controller.answer(question, _body.text);
        }
        final sent = _written;
        if (_key == null || sent != _sent) {
          _key = ShopManualService.newOperationKey();
          _sent = sent;
        }
        return widget.controller.save(
          operationKey: _key!,
          replaces: widget.entry,
          area: _area!,
          title: _title.text,
          body: _body.text,
          why: _why.text,
        );
      }, ShopManualEditorResult.saved);

  Future<void> _confirm() => _run(
        () => widget.controller.confirm(widget.entry!),
        ShopManualEditorResult.saved,
      );

  Future<void> _remove() => _run(
        () => switch (widget.question) {
          final question? => widget.controller.drop(question),
          null => widget.controller.retire(widget.entry!),
        },
        ShopManualEditorResult.removed,
      );

  Future<void> _leave() async {
    if (!_wouldLose) return widget.onClose(null);
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('¿Descartar lo escrito?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Seguir'),
          ),
          TextButton(
            key: const ValueKey('shop-manual-discard'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) widget.onClose(null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entry = widget.entry;
    final question = widget.question;
    final side = widget.touch ? 18.0 : 26.0;
    final small = TextStyle(
      fontSize: 13,
      height: 1.4,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    return PopScope(
      canPop: !_wouldLose && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) unawaited(_leave());
      },
      child: Column(
        mainAxisSize: widget.touch ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, widget.touch ? 10 : 18, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      question != null
                          ? 'Contestar'
                          : entry != null
                              ? 'Corregir'
                              : 'Agregar al manual',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: _saving ? null : () => unawaited(_leave()),
                  icon: const Icon(Icons.close, size: 21),
                ),
              ],
            ),
          ),
          Flexible(
            fit: widget.touch ? FlexFit.tight : FlexFit.loose,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(side, 0, side, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (entry != null)
                    Text(
                      [
                        shopManualSource(entry),
                        if (entry.live) 'al corregirla queda fija',
                      ].join(' · '),
                      style: small,
                    ),
                  if (question != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      question.question,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (question.context case final context?) ...[
                      const SizedBox(height: 4),
                      Text(context, style: small.copyWith(fontSize: 14)),
                    ],
                    const SizedBox(height: 14),
                    _field(_body, 'Respuesta',
                        lines: 6, limit: ShopManual.longest),
                    if (_canSpeak || _speaking) ...[
                      const SizedBox(height: 10),
                      ..._voice(),
                    ],
                  ] else ...[
                    const SizedBox(height: 16),
                    _field(_title, 'Título', limit: 160),
                    const SizedBox(height: 14),
                    _label('Tema'),
                    VbSearchableSelect<ShopManualArea>(
                      key: const ValueKey('shop-manual-area'),
                      value: _area,
                      showLabel: false,
                      label: 'Tema',
                      sheetTitle: 'Tema',
                      placeholder: 'Elegir',
                      showSearch: false,
                      density: VbDensity.comfortable,
                      onChanged: _saving
                          ? null
                          : (area) => setState(() {
                                _area = area;
                                _error = null;
                              }),
                      options: [
                        for (final area in ShopManualArea.values)
                          VbSearchableSelectOption(
                            value: area,
                            label: area.label,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _field(_body, 'Cómo se hace',
                        lines: 6, limit: ShopManual.longest),
                    const SizedBox(height: 14),
                    _field(_why, 'Por qué (opcional)', lines: 2, limit: 800),
                  ],
                ],
              ),
            ),
          ),
          Container(
            height: 1,
            color: VinabikeThemeRoles.of(context).hairline,
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                child: Text(
                  error,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.error,
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(side - 14, 12, side, 14),
            child: Row(
              children: [
                if (entry != null || question != null)
                  VbButton(
                    key: const ValueKey('shop-manual-remove'),
                    label: question != null
                        ? 'No corresponde'
                        : 'Quitar del manual',
                    variant: VbButtonVariant.text,
                    onPressed: _saving ? null : () => unawaited(_remove()),
                  ),
                const Spacer(),
                // Sin tocar el texto, guardar es decir que así es.
                if (entry != null && entry.pending && !_dirty)
                  VbButton(
                    key: const ValueKey('shop-manual-as-is'),
                    label: 'Así es',
                    busy: _saving,
                    onPressed: () => unawaited(_confirm()),
                  )
                else
                  VbButton(
                    key: const ValueKey('shop-manual-save'),
                    label: 'Guardar',
                    busy: _saving,
                    onPressed: _dirty && _complete && !_speaking
                        ? () => unawaited(_save())
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Contestar hablando: lo dicho queda en el campo, para revisarlo.
  List<Widget> _voice() {
    final draft = _draft!;
    final problem = draft.problem ?? ShopManual.tooLong(_body.text);
    return [
      if (_speaking) ...[
        SpokenBar(draft: draft, minHeight: 52),
        const SizedBox(height: 10),
      ] else if (problem != null) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            problem,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
      Wrap(spacing: 8, runSpacing: 8, children: [
        VbButton(
          key: const ValueKey('shop-manual-voice'),
          label: switch (draft.stage) {
            SpokenStage.quiet =>
              _body.text.trim().isEmpty ? 'Hablar' : 'Seguir hablando',
            SpokenStage.failed => 'Reintentar',
            _ => 'Listo',
          },
          icon: _speaking ? null : Icons.mic_none_rounded,
          variant: VbButtonVariant.secondary,
          busy: draft.isStarting || draft.stage == SpokenStage.writing,
          onPressed: _saving
              ? null
              : () => unawaited(switch (draft.stage) {
                    SpokenStage.quiet => draft.speak(),
                    SpokenStage.failed => draft.retry(),
                    _ => draft.done(),
                  }),
        ),
        if (_speaking)
          VbButton(
            key: const ValueKey('shop-manual-voice-discard'),
            label: 'Descartar',
            variant: VbButtonVariant.text,
            onPressed: draft.discard,
          ),
      ]),
    ];
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    required int limit,
    int lines = 1,
  }) {
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          // Como el selector del tema, que va entre medio.
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: color, width: width),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: _label(label)),
        Semantics(
          label: label,
          child: TextField(
            key: ValueKey('shop-manual-field-$label'),
            controller: controller,
            enabled: !_saving,
            autofocus: _asks && !widget.touch,
            minLines: lines,
            maxLines: lines == 1 ? 1 : lines * 3,
            maxLength: limit,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              letterSpacing: 0,
              color: scheme.onSurface,
            ),
            decoration: InputDecoration(
              isDense: true,
              // El tope no se cuenta: ninguna regla llega.
              counterText: '',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 12,
              ),
              border: border(scheme.outline),
              enabledBorder: border(scheme.outline),
              focusedBorder: border(scheme.primary, 1.6),
            ),
          ),
        ),
      ],
    );
  }
}
