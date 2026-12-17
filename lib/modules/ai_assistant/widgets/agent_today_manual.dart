import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/shop_manual_service.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_card.dart' show agentTodayTextIndent;
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

/// Cómo se hace aquí, de a una y hasta tres por día (lienzo
/// 5P3nShCQ9x4yBUCJeQ5afb, página 8). Lo que los registros sugieren llega
/// escrito: se confirma de un toque o se corrige ahí mismo. Lo que sólo sabe
/// alguien se contesta, y la respuesta queda en el manual.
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

  @override
  State<AgentTodayManual> createState() => _AgentTodayManualState();
}

class _AgentTodayManualState extends State<AgentTodayManual>
    with AutomaticKeepAliveClientMixin, HoldsUnsavedWork<AgentTodayManual> {
  late final _text = TextEditingController(
    text: widget.ask.isQuestion ? null : widget.ask.body,
  );
  final _focus = FocusNode();
  bool _correcting = false;
  bool _holding = false;
  String? _error;

  /// La llave del último intento y lo que llevaba.
  String? _key;
  String? _sent;

  ShopManualAsk get _ask => widget.ask;

  // Lo escrito sigue aunque la lista se baje hasta el final, y la app no se
  // actualiza sola encima.
  @override
  bool get wantKeepAlive => _holding;

  @override
  bool get holdsUnsavedWork => _holding;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final busy = context.select<AgentTodayController, bool>(
      (today) => today.isDecidingManual,
    );
    final writing = _ask.isQuestion || _correcting;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.45,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    final body = _ask.body;
    return AISurface(
      // «Otra» trae su propio aire: así su texto queda en el margen.
      padding: const EdgeInsets.fromLTRB(
        AISurface.inset,
        14,
        AISurface.inset - AILink.padding,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AILink.padding),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: agentTodayTextIndent,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.menu_book_outlined,
                        size: 19,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    _ask.title,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              // En el teléfono el texto usa todo el ancho.
              left: widget.touch ? 0 : agentTodayTextIndent,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (writing) ...[
                  if (_ask.isQuestion && body != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: 5,
                        right: AILink.padding,
                      ),
                      child: Text(body, style: quiet),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(
                      top: 10,
                      right: AILink.padding,
                    ),
                    child: _field(context, enabled: !busy),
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
                if (_error case final error?)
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
          ),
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
      maxLength: 1600,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(
        fontSize: 14,
        height: 1.5,
        letterSpacing: 0,
        color: scheme.onSurface,
      ),
      onChanged: (text) {
        if (_ask.isQuestion) _hold(text.trim().isNotEmpty);
        if (_error != null) setState(() => _error = null);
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
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 9,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (writing)
                ValueListenableBuilder(
                  valueListenable: _text,
                  builder: (context, value, _) => _button(
                    context,
                    key: 'save',
                    label: 'Guardar',
                    background: scheme.inverseSurface,
                    foreground: scheme.onInverseSurface,
                    busy: busy,
                    onPressed: value.text.trim().length < 4 ? null : _save,
                  ),
                )
              else ...[
                _button(
                  context,
                  key: 'confirm',
                  label: 'Así es',
                  background: scheme.inverseSurface,
                  foreground: scheme.onInverseSurface,
                  busy: busy,
                  onPressed: () => _run((today) => today.confirmManual(_ask)),
                ),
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
              if (_correcting)
                AILink(
                  label: 'Cancelar',
                  touch: widget.touch,
                  onPressed: busy ? null : _cancel,
                ),
            ],
          ),
        ),
        // Con una sola no hay otra.
        if (_ask.total > 1 && !_correcting)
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
  }) {
    final scheme = Theme.of(context).colorScheme;
    final ink =
        !busy && onPressed == null ? scheme.onSurfaceVariant : foreground;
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
      child: AIButtonBody(label: label, busy: busy, color: ink),
    );
  }
}
