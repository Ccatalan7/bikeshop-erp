import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/shop_manual_service.dart';
import '../../messaging/services/spoken_draft.dart';
import '../../messaging/widgets/spoken_bar.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_card.dart' show agentTodayIndentOf;
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

/// Lo que falta en el manual, de a una y hasta tres por día (lienzo
/// 5P3nShCQ9x4yBUCJeQ5afb, página 8). Lo que los registros sugieren llega
/// escrito: se confirma de un toque o se corrige ahí mismo. Lo que sólo sabe
/// alguien se contesta, hablando o escribiendo, y la respuesta queda en el
/// manual. Va dentro de su línea, al final de «Hoy».
class AgentTodayManual extends StatefulWidget {
  const AgentTodayManual({
    super.key,
    required this.ask,
    required this.touch,
    required this.onHold,
  });

  final ShopManualAsk ask;
  final bool touch;

  /// Se está escribiendo: la lista se puede poner al día, pero ésta no cambia
  /// por otra hasta que se guarde o se cancele.
  final ValueChanged<bool> onHold;

  /// La que alguien dejó a medias al cambiar de panel.
  static ShopManualAsk? get unfinished =>
      SpokenDraft.unfinished<ShopManualAsk>(_place);

  static const _place = 'manual';

  @override
  State<AgentTodayManual> createState() => _AgentTodayManualState();
}

class _AgentTodayManualState extends State<AgentTodayManual>
    with AutomaticKeepAliveClientMixin, HoldsUnsavedWork<AgentTodayManual> {
  /// La respuesta de una pregunta vive fuera de la pantalla: lo dicho no se
  /// pierde por pasar a otro panel.
  late final SpokenDraft? _draft = _ask.isQuestion
      ? SpokenDraft.of(
          shopManualDraftKey(_ask.id),
          place: AgentTodayManual._place,
          about: _ask,
          name: _ask.short ?? 'Manual del taller',
        )
      : null;
  late final _text = _draft?.text ?? TextEditingController(text: _ask.body);
  final _focus = FocusNode();
  bool _correcting = false;
  bool _holding = false;
  String? _error;

  /// La llave del último intento y lo que llevaba.
  String? _key;
  String? _sent;

  ShopManualAsk get _ask => widget.ask;
  SpokenStage get _stage => _draft?.stage ?? SpokenStage.quiet;

  // Lo escrito sigue aunque la lista se baje hasta el final, y la app no se
  // actualiza sola encima.
  @override
  bool get wantKeepAlive => _holding;

  /// Una respuesta la cuida su borrador, que sigue vivo sin esta pantalla.
  @override
  bool get holdsUnsavedWork => _holding && _draft == null;

  @override
  void initState() {
    super.initState();
    _draft?.addListener(_said);
    if (!(_draft?.isEmpty ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _hold(true);
      });
    }
  }

  @override
  void dispose() {
    if (_draft case final draft?) {
      draft
        ..removeListener(_said)
        ..leave(shopManualDraftKey(_ask.id));
    } else {
      _text.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  /// Se empezó a hablar, terminó, o llegó lo dicho.
  void _said() {
    if (!mounted) return;
    setState(() {});
    _hold(!_draft!.isEmpty);
  }

  void _hold(bool holding) {
    if (_holding == holding) return;
    _holding = holding;
    updateKeepAlive();
    widget.onHold(holding);
  }

  Future<void> _run(
    Future<Object?> Function(AgentTodayController today) action,
  ) async {
    setState(() => _error = null);
    final error = await action(context.read<AgentTodayController>());
    if (!mounted) return;
    if (error != null) {
      return setState(() => _error = ShopManualService.isGone(error)
          ? 'Cambió recién en otro equipo'
          : 'No se guardó');
    }
    setState(() => _correcting = false);
    // Guardada: al soltarla la lista trae la que sigue.
    _draft?.text.clear();
    _hold(false);
  }

  Future<void> _save() {
    final text = _text.text.trim();
    // Abrirla para corregir y dejarla igual es decir que así es.
    if (!_ask.isQuestion && text == _ask.body?.trim()) {
      return _run((today) => today.confirmManual(_ask));
    }
    if (_key == null || _sent != text) {
      _key = ShopManualService.newOperationKey();
      _sent = text;
    }
    return _run(
      (today) => today.writeManual(_ask, text, operationKey: _key!),
    );
  }

  void _correct() {
    setState(() => _correcting = true);
    _hold(true);
    // Corregir es ponerse a escribir; una pregunta no abre el teclado sola.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _cancel() {
    _text.text = _ask.body ?? '';
    setState(() {
      _correcting = false;
      _error = null;
    });
    _hold(false);
  }

  void _speak() {
    _focus.unfocus();
    setState(() => _error = null);
    unawaited(_draft!.speak());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final busy = context.select<AgentTodayController, bool>(
      (today) => today.isDecidingManual,
    );
    final writing = _ask.isQuestion || _correcting;
    final speaking = _stage != SpokenStage.quiet;
    final hasText = _text.text.trim().isNotEmpty;
    final tooLong = ShopManual.tooLong(_text.text);
    final error = _error ?? (speaking ? null : _draft?.problem ?? tooLong);
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.45,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    final body = _ask.body;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        // En el teléfono el texto usa todo el ancho.
        AISurface.inset + (widget.touch ? 0 : agentTodayIndentOf(context)),
        2,
        // «Otra» trae su propio aire: así su texto queda en el margen.
        AISurface.inset - AILink.padding,
        14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AILink.padding),
            child: Text(
              _ask.title,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (writing) ...[
            if (_ask.isQuestion && body != null)
              Padding(
                padding: const EdgeInsets.only(
                  top: 5,
                  right: AILink.padding,
                ),
                child: Text(body, style: quiet),
              ),
            // Al seguir hablando, lo que ya se dijo queda a la vista.
            if (!speaking || hasText)
              Padding(
                padding: const EdgeInsets.only(
                  top: 10,
                  right: AILink.padding,
                ),
                child: _field(context, enabled: !busy && !speaking),
              ),
            if (speaking)
              Padding(
                padding: const EdgeInsets.only(
                  top: 10,
                  right: AILink.padding,
                ),
                child: SpokenBar(
                  key: const ValueKey('agent-today-manual-bar'),
                  draft: _draft!,
                  minHeight: hasText ? 48 : 68,
                ),
              ),
          ] else ...[
            if (body != null)
              Padding(
                padding: const EdgeInsets.only(
                  top: 6,
                  right: AILink.padding,
                ),
                child: Text(
                  body,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    letterSpacing: 0,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            for (final line in [_ask.why, _ask.note].nonNulls)
              Padding(
                padding: const EdgeInsets.only(
                  top: 7,
                  right: AILink.padding,
                ),
                child: Text(line, style: quiet),
              ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.error,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          _buttons(context, writing: writing, busy: busy),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, {required bool enabled}) {
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: color, width: width),
        );
    return TextField(
      key: const ValueKey('agent-today-manual-text'),
      controller: _text,
      focusNode: _focus,
      enabled: enabled,
      minLines: _ask.isQuestion ? 2 : 3,
      maxLines: 14,
      maxLength: ShopManual.longest,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(
        fontSize: 14,
        height: 1.5,
        letterSpacing: 0,
        color: scheme.onSurface,
      ),
      onChanged: (text) {
        if (_ask.isQuestion) _hold(text.trim().isNotEmpty);
        if (_error != null) _error = null;
        setState(() {});
      },
      decoration: InputDecoration(
        hintText: _ask.isQuestion ? 'Respuesta' : null,
        counterText: '',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 11,
        ),
        border: border(scheme.outlineVariant),
        enabledBorder: border(scheme.outlineVariant),
        disabledBorder: border(scheme.outlineVariant),
        focusedBorder: border(scheme.primary, 1.6),
      ),
    );
  }

  Widget _buttons(
    BuildContext context, {
    required bool writing,
    required bool busy,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final hasText = _text.text.trim().isNotEmpty;
    final canSpeak = _ask.canSpeak && _draft != null;
    Widget main(
      String key,
      String label,
      VoidCallback? onPressed, {
      IconData? icon,
      bool busy = false,
    }) =>
        _button(
          context,
          key: key,
          label: label,
          icon: icon,
          background: scheme.inverseSurface,
          foreground: scheme.onInverseSurface,
          busy: busy,
          onPressed: onPressed,
        );
    Widget discard() => AILink(
          key: const ValueKey('agent-today-manual-discard'),
          label: 'Descartar',
          touch: widget.touch,
          onPressed: _draft!.discard,
        );
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 9,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            // Un botón principal, siempre en el mismo lugar.
            children: switch (_stage) {
              SpokenStage.recording => [
                  main('spoken', 'Listo', () => unawaited(_draft!.done())),
                ],
              SpokenStage.writing => [
                  main('spoken', 'Listo', null, busy: true)
                ],
              SpokenStage.failed => [
                  main('retry', 'Reintentar', () => unawaited(_draft!.retry())),
                ],
              SpokenStage.quiet when !writing => [
                  main('confirm', 'Así es',
                      () => _run((today) => today.confirmManual(_ask)),
                      busy: busy),
                  _button(
                    context,
                    key: 'correct',
                    label: 'Corregir',
                    background: AIRowButton.fillOf(scheme),
                    foreground: scheme.onSurface,
                    busy: false,
                    onPressed: busy ? null : _correct,
                  ),
                ],
              SpokenStage.quiet => [
                  if (canSpeak && !hasText)
                    main('speak', 'Hablar', _speak,
                        icon: Icons.mic_none_rounded, busy: _draft.isStarting)
                  else
                    main(
                        'save',
                        'Guardar',
                        _text.text.trim().length < 4 ||
                                ShopManual.tooLong(_text.text) != null
                            ? null
                            : _save,
                        busy: busy),
                  // Con algo escrito, seguir hablando es lo segundo.
                  if (canSpeak && hasText)
                    IconButton(
                      key: const ValueKey('agent-today-manual-speak'),
                      tooltip: 'Seguir hablando',
                      onPressed: busy || _draft.isStarting ? null : _speak,
                      constraints: BoxConstraints.tightFor(
                        width: widget.touch ? 48 : 36,
                        height: widget.touch ? 48 : 36,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.mic_none_rounded,
                        size: 21,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (_correcting)
                    AILink(
                      label: 'Cancelar',
                      touch: widget.touch,
                      onPressed: busy ? null : _cancel,
                    ),
                ],
            },
          ),
        ),
        if (_stage != SpokenStage.quiet)
          discard()
        // Con una sola no hay otra.
        else if (_ask.total > 1 && !_correcting)
          AILink(
            label: 'Otra',
            touch: widget.touch,
            onPressed: busy
                ? null
                : () => unawaited(_run((today) => today.skipManual(_ask))),
          ),
      ],
    );
  }

  Widget _button(
    BuildContext context, {
    required String key,
    required String label,
    required Color background,
    required Color foreground,
    required bool busy,
    required VoidCallback? onPressed,
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final ink =
        !busy && onPressed == null ? scheme.onSurfaceVariant : foreground;
    final body = AIButtonBody(label: label, busy: busy, color: ink);
    return FilledButton(
      key: ValueKey('agent-today-manual-$key'),
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: busy ? background : AIRowButton.fillOf(scheme),
        disabledForegroundColor: ink,
        elevation: 0,
        visualDensity: VisualDensity.standard,
        minimumSize: Size(AIRowButton.columnWidth, widget.touch ? 48 : 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        textStyle: aiButtonText(
          context,
          widget.touch ? 15 : 14,
          FontWeight.w700,
        ),
      ),
      child: icon == null
          ? body
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 6),
              body,
            ]),
    );
  }
}
