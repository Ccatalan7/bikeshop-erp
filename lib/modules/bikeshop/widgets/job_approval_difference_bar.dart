import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../services/chat_review_service.dart' show chatReviewMoney;
import '../services/job_approval_service.dart';
import 'job_approval_block.dart' show JobApprovalRegisterMenu;

/// Una línea por aprobar, para recordar de qué se está hablando al escribir.
typedef JobChangePendingLine = ({String name, double total});

/// «Aprobado · Actual · diferencia», arriba de las líneas (B3.2 del plan del
/// ciclo del trabajo): aparece cuando lo de hoy supera lo aprobado. Si baja
/// o queda igual, no pregunta nada: va en el aviso de «listo». Sin monto fijo:
/// decide quien atiende.
///
/// Tres salidas (B3.3, tablero «Pedir aprobación o notificar, desde la
/// barra»): «Pedir aprobación» y «Notificar» abren un campo bajo la barra con
/// el mensaje que lee el cliente, y «Registrar aprobación ▾» anota un sí que
/// llegó por otro lado. Va lleno el camino que el taller usó la última vez
/// con ese cliente.
class JobApprovalDifferenceBar extends StatefulWidget {
  const JobApprovalDifferenceBar({
    super.key,
    required this.approvedTotal,
    required this.currentTotal,
    this.onRegister,
    this.busy = false,
    this.changeContext,
    this.onSendChange,
    this.pendingLines = const [],
  });

  final double approvedTotal;
  final double currentTotal;
  final ValueChanged<JobApprovalChannel>? onRegister;
  final bool busy;

  /// Lo que la base dice del cliente y del cambio; sin él, sólo se registra.
  final JobChangeContext? changeContext;

  /// Manda el pedido o el aviso con su clave de operación. Devuelve lo que
  /// contestó la base.
  final Future<JobChangeResult> Function(
    JobChangeKind kind,
    String description,
    String operationKey,
  )? onSendChange;
  final List<JobChangePendingLine> pendingLines;

  static const int descriptionMax = 160;
  static const int descriptionMin = 3;

  /// Sólo cuando sube: un peso de redondeo no es un cambio.
  static bool shows({
    required double? approvedTotal,
    required double currentTotal,
  }) =>
      approvedTotal != null && currentTotal - approvedTotal >= 1;

  @override
  State<JobApprovalDifferenceBar> createState() =>
      _JobApprovalDifferenceBarState();
}

class _JobApprovalDifferenceBarState extends State<JobApprovalDifferenceBar> {
  final TextEditingController _description = TextEditingController();
  final FocusNode _descriptionFocus = FocusNode();
  JobChangeKind? _open;
  bool _sending = false;
  String? _error;

  /// Un reintento del mismo texto lleva la misma clave: si el primero llegó
  /// y se perdió la respuesta, la base no manda un segundo mensaje.
  String? _operationKey;
  String? _operationKeyFor;

  @override
  void initState() {
    super.initState();
    _description.addListener(_onDescriptionChanged);
  }

  @override
  void dispose() {
    _description.removeListener(_onDescriptionChanged);
    _description.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  void _onDescriptionChanged() {
    if (!mounted) return;
    setState(() => _error = null);
  }

  bool get _canWrite =>
      widget.changeContext != null && widget.onSendChange != null;

  /// El botón lleno: el último camino con el cliente, salvo que no pueda
  /// mandar; sin historia, pedir el sí.
  JobChangeChoice get _preferred {
    final context = widget.changeContext;
    if (!_canWrite || context == null) return JobChangeChoice.register;
    final last = context.lastChoice ?? JobChangeChoice.request;
    return switch (last) {
      JobChangeChoice.request =>
        context.blockedFor(JobChangeKind.request) == null
            ? JobChangeChoice.request
            : JobChangeChoice.register,
      JobChangeChoice.notify => context.blockedFor(JobChangeKind.notify) == null
          ? JobChangeChoice.notify
          : JobChangeChoice.register,
      JobChangeChoice.register => JobChangeChoice.register,
    };
  }

  void _toggle(JobChangeKind kind) {
    if (_sending) return;
    setState(() {
      _open = _open == kind ? null : kind;
      _error = null;
    });
    if (_open != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _descriptionFocus.requestFocus();
      });
    }
  }

  Future<void> _send() async {
    final kind = _open;
    final send = widget.onSendChange;
    if (kind == null || send == null || _sending) return;
    final text = normalizeJobChangeDescription(_description.text);
    if (text.length < JobApprovalDifferenceBar.descriptionMin) {
      setState(() => _error = 'Falta el detalle del cambio.');
      return;
    }
    final attempt = '${kind.code}|$text';
    if (_operationKey == null || _operationKeyFor != attempt) {
      _operationKey = const Uuid().v4();
      _operationKeyFor = attempt;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await send(kind, text, _operationKey!);
      if (!mounted) return;
      if (result.ok) {
        // Salió: el campo se cierra y la barra muestra el pedido.
        _operationKey = null;
        _operationKeyFor = null;
        _description.clear();
        setState(() => _open = null);
      } else {
        // No salió: el texto se queda escrito, con el motivo.
        setState(
            () => _error = result.message ?? 'No salió el aviso del cambio.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error =
          'No salió el aviso del cambio. Revisa la conexión y vuelve a intentar.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final tone = roles.warning;
    final difference = widget.currentTotal - widget.approvedTotal;
    final approved = chatReviewMoney(widget.approvedTotal);
    final current = chatReviewMoney(widget.currentTotal);
    final increase = '+${chatReviewMoney(difference)}';
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: tone.onContainer.withValues(alpha: 0.78),
    );
    final figureStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w800,
      color: tone.onContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final changeContext = widget.changeContext;
    final preferred = _preferred;
    final pendingAt = changeContext?.pendingRequestAt;

    VbButtonVariant variantFor(JobChangeChoice choice) =>
        preferred == choice || (_open != null && _open!.name == choice.name)
            ? VbButtonVariant.primary
            : VbButtonVariant.secondary;

    Widget writeButton(JobChangeKind kind, JobChangeChoice choice) {
      final blocked = changeContext?.blockedFor(kind);
      return Tooltip(
        message: blocked ?? '',
        child: VbButton(
          key: ValueKey('job-change-${kind.code}'),
          label: kind.label,
          variant: _open == kind
              ? VbButtonVariant.primary
              : (_open == null
                  ? variantFor(choice)
                  : VbButtonVariant.secondary),
          onPressed: blocked != null || widget.busy || _sending
              ? null
              : () => _toggle(kind),
        ),
      );
    }

    final header = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Aprobado ', style: labelStyle),
                    TextSpan(text: approved, style: figureStyle),
                    TextSpan(text: '  ·  ', style: labelStyle),
                    TextSpan(text: 'Actual ', style: labelStyle),
                    TextSpan(text: current, style: figureStyle),
                    TextSpan(text: '  ·  ', style: labelStyle),
                    TextSpan(
                      text: increase,
                      style: figureStyle?.copyWith(color: tone.accent),
                    ),
                  ],
                ),
              ),
            ),
            if (pendingAt != null) ...[
              const SizedBox(height: 6),
              _PendingRequestTag(at: pendingAt),
            ],
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_canWrite) ...[
              writeButton(JobChangeKind.request, JobChangeChoice.request),
              writeButton(JobChangeKind.notify, JobChangeChoice.notify),
            ],
            if (widget.onRegister != null)
              JobApprovalRegisterMenu(
                busy: widget.busy,
                variant: _open == null && preferred == JobChangeChoice.register
                    ? VbButtonVariant.primary
                    : VbButtonVariant.secondary,
                onRegister: widget.onRegister!,
              ),
          ],
        ),
      ],
    );

    final open = _open;
    return Semantics(
      container: true,
      label: 'Aprobado $approved · Actual $current · $increase',
      child: Container(
        key: const ValueKey('job-approval-difference-bar'),
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tone.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: header,
            ),
            if (open != null && changeContext != null)
              _ChangeComposer(
                key: ValueKey('job-change-composer-${open.code}'),
                kind: open,
                changeContext: changeContext,
                controller: _description,
                focusNode: _descriptionFocus,
                pendingLines: widget.pendingLines,
                sending: _sending,
                error: _error,
                onCancel: () {
                  if (_sending) return;
                  setState(() {
                    _open = null;
                    _error = null;
                  });
                },
                onSend: _send,
              ),
          ],
        ),
      ),
    );
  }
}

/// «Pedido por WhatsApp · 10:42 · sin respuesta»: el pedido que salió
/// después del último sí y que el cliente no contesta todavía.
class _PendingRequestTag extends StatelessWidget {
  const _PendingRequestTag({required this.at});

  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final now = DateTime.now();
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    final time =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final when = sameDay ? time : '${at.day}/${at.month} $time';
    return Container(
      key: const ValueKey('job-change-pending-request'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: tone.border),
      ),
      child: Text(
        'Pedido por WhatsApp · $when · sin respuesta',
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: tone.onContainer,
        ),
      ),
    );
  }
}

/// El campo bajo la barra: lo que se escribe y lo que lee el cliente, juntos.
class _ChangeComposer extends StatelessWidget {
  const _ChangeComposer({
    super.key,
    required this.kind,
    required this.changeContext,
    required this.controller,
    required this.focusNode,
    required this.pendingLines,
    required this.sending,
    required this.error,
    required this.onCancel,
    required this.onSend,
  });

  final JobChangeKind kind;
  final JobChangeContext changeContext;
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<JobChangePendingLine> pendingLines;
  final bool sending;
  final String? error;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w800,
      color: scheme.onSurface,
    );
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Container(
      color: scheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final text = normalizeJobChangeDescription(value.text);
          final canSend =
              text.length >= JobApprovalDifferenceBar.descriptionMin &&
                  !sending;
          final replies = switch (kind) {
            JobChangeKind.request => const [
                'Sí, háganlo',
                'No, gracias',
                'Tengo una consulta',
              ],
            JobChangeKind.notify => const ['Tengo una consulta'],
          };
          final consequence = switch (kind) {
            JobChangeKind.request =>
              'Sí, háganlo: ${chatReviewMoney(changeContext.total)} aprobado'
                  ' · No, gracias: ${pendingLines.length == 1 ? 'la línea queda' : 'las líneas quedan'} no aceptada${pendingLines.length == 1 ? '' : 's'}',
            JobChangeKind.notify =>
              'Autorización del taller · ${chatReviewMoney(changeContext.total)} · con este aviso',
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('job-change-description'),
                controller: controller,
                focusNode: focusNode,
                enabled: !sending,
                maxLength: JobApprovalDifferenceBar.descriptionMax,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (canSend) onSend();
                },
                decoration: InputDecoration(
                  labelText: kind.fieldLabel,
                  hintText: switch (kind) {
                    JobChangeKind.request => 'el eje trasero quebrado',
                    JobChangeKind.notify =>
                      'cambiamos el eje trasero, estaba quebrado',
                  },
                  errorText: error,
                  errorMaxLines: 3,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (pendingLines.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Por aprobar', style: quiet),
                    for (final line in pendingLines)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(
                          '${line.name} · ${chatReviewMoney(line.total)}',
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Text('WhatsApp a ${changeContext.greeting}', style: labelStyle),
              const SizedBox(height: 8),
              _WhatsAppPreview(
                text: changeContext.preview(kind, value.text),
                replies: replies,
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(consequence, style: quiet),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      VbButton(
                        label: 'Cancelar',
                        variant: VbButtonVariant.text,
                        onPressed: sending ? null : onCancel,
                      ),
                      VbButton(
                        key: const ValueKey('job-change-send'),
                        label: 'Mandar por WhatsApp',
                        icon: Icons.send_outlined,
                        busy: sending,
                        onPressed: canSend ? onSend : null,
                      ),
                    ],
                  ),
                ],
              ),
              if (sending)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Mandando…',
                    style: quiet?.copyWith(color: roles.info.accent),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// El mensaje como lo ve el cliente: la burbuja y sus respuestas rápidas.
class _WhatsAppPreview extends StatelessWidget {
  const _WhatsAppPreview({required this.text, required this.replies});

  final String text;
  final List<String> replies;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bubbleText = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      height: 1.4,
    );
    return Semantics(
      container: true,
      label: 'Vista previa del mensaje',
      child: Container(
        key: const ValueKey('job-change-preview'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Actualización de tu servicio',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(text, style: bubbleText),
                ],
              ),
            ),
            for (final reply in replies) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  reply,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
