import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../shared/themes/vinabike_theme_roles.dart';
import '../../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../../ai_assistant/widgets/ai_row_button.dart';
import '../services/bank_review_client.dart';

export '../services/bank_review_client.dart';

num _number(Object? value) => num.tryParse(value?.toString() ?? '') ?? 0;

/// The confirmation describes the accounting effect of this particular row.
/// An uncertain reply keeps the dialog open with the same operation key.
Future<bool> confirmBankUndo(
  BuildContext context, {
  required BankReviewClient client,
  required BankRowStatus status,
  required num amount,
  String? actionKind,
}) async {
  if (!status.canUndo) return false;
  final money = bankMoney(amount.abs());
  final effect = switch (actionKind ?? status.actionKind ?? status.closeKind) {
    'create_expense' =>
      'Se anula el gasto por $money y se revierten sus asientos',
    'split' => 'Se anula cada parte de los $money y se revierten sus asientos',
    'post_journal' || 'cardDeposit' => 'Se revierte el asiento por $money',
    'operation' ||
    'associate_existing' =>
      'Se suelta la asociación por $money. El pago sigue registrado',
    _ => 'Se deshace la conciliación por $money',
  };
  var busy = false;
  var failed = false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(builder: (context, update) {
      final colors = Theme.of(context).colorScheme;
      Future<void> submit() async {
        if (busy) return;
        update(() {
          busy = true;
          failed = false;
        });
        try {
          await client.undo(status.rowId);
          if (context.mounted) Navigator.of(context).pop(true);
        } catch (_) {
          if (context.mounted) {
            update(() {
              busy = false;
              failed = true;
            });
          }
        }
      }

      return PopScope(
          canPop: !busy,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Deshacer conciliación'),
            content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(effect),
                  if (failed)
                    Semantics(
                        liveRegion: true,
                        child: Text('No se pudo deshacer',
                            style: TextStyle(color: colors.error))),
                ]),
            actions: [
              TextButton(
                  onPressed:
                      busy ? null : () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar')),
              FilledButton(
                  key: const ValueKey('bank-reconciliation-confirm-undo'),
                  onPressed: busy ? null : submit,
                  child: AIButtonBody(
                      label: 'Deshacer', busy: busy, color: colors.onPrimary)),
            ],
          ));
    }),
  );
  if (result == true && context.mounted) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Movimiento por aclarar')));
  }
  return result == true;
}

/// What the column of buttons shows of an option, on one line. Null when it
/// only reads in full, like a sale with its name and date: then the button
/// opens the options instead of taking one that cannot be read.
String? bankOptionButton(String label) {
  final short = label == 'Venta sin registrar'
      ? 'Anotar venta'
      : label.replaceFirst(RegExp(r'\s*\([^)]*\)$'), '');
  return short.length <= 14 ? short : null;
}

/// A question is answered by index, never by reconstructing its accounting
/// action in the UI. Both screens keep the old row until the RPC returns.
class BankQuestionPanel extends StatefulWidget {
  const BankQuestionPanel({
    super.key,
    required this.data,
    required this.client,
    required this.onAnswered,
    required this.onUndone,
    this.onOpen,
    this.onStale,
    this.onBusyChanged,
    this.refreshToken,
    this.commission = false,
    this.pinned = false,
    this.buttonWidth = AIRowButton.columnWidth,
  });

  final BankReviewJson data;
  final BankReviewClient client;
  final Future<void> Function(BankReviewJson receipt) onAnswered;
  final Future<void> Function() onUndone;
  final VoidCallback? onOpen;
  final ValueChanged<bool>? onBusyChanged;
  final ValueChanged<BankReviewJson?>? onStale;
  final Object? refreshToken;
  final bool commission;

  /// The options stay in view, with no button to fold them: the question has
  /// the panel to itself.
  final bool pinned;

  /// The column of the list it sits in: every button there is as wide.
  final double buttonWidth;

  @override
  State<BankQuestionPanel> createState() => _BankQuestionPanelState();
}

class _BankQuestionPanelState extends State<BankQuestionPanel> {
  bool _busy = false;
  bool _done = false;
  bool _waiting = false;
  late bool _open = widget.pinned;
  BankReviewJson? _replacement;
  String? _error;
  BankReviewJson get _data => _replacement ?? widget.data;
  final _first = FocusNode(debugLabel: 'Primera opción del banco');

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BankQuestionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_busy &&
        (oldWidget.refreshToken != widget.refreshToken ||
            oldWidget.data['row_id'] != widget.data['row_id'] ||
            oldWidget.data['version'] != widget.data['version'])) {
      _waiting = false;
      _replacement = null;
      _error = null;
      _done = false;
    }
  }

  List<BankReviewJson> get _options {
    final raw = _data['options'];
    if (widget.commission) {
      return [
        {'option': 0, 'label': 'Anotar'}
      ];
    }
    if (raw is! List) return [];
    return [
      for (final item in raw.whereType<Map>())
        if (item['label'] is String &&
            (item['label'] as String).trim().isNotEmpty &&
            item['option'] is int &&
            (item['option'] as int) >= 0)
          BankReviewJson.from(item)
    ];
  }

  void _toggle() {
    if (_busy || _waiting || _done) return;
    setState(() => _open = !_open);
    if (_open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open && _first.context != null) _first.requestFocus();
      });
    }
  }

  Future<void> _answer(BankReviewJson choice) async {
    if (_busy || _waiting || _done) return;
    final data = _data;
    final navigator = Navigator.of(context);
    final row = data['row_id'];
    final version = data['version'];
    if (row is! String || version is! String) {
      setState(() => _error = 'Pregunta sin versión');
      return;
    }
    final client = widget.client;
    final onAnswered = widget.onAnswered;
    final onUndone = widget.onUndone;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final onBusyChanged = widget.onBusyChanged;
    onBusyChanged?.call(true);
    late final BankReviewJson receipt;
    try {
      receipt = await client.answer(row, choice['option'] as int, version);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'No se pudo aplicar';
        });
      }
      return;
    } finally {
      onBusyChanged?.call(false);
    }
    if (!mounted) {
      if (receipt['stale'] != true) await onAnswered(receipt);
      return;
    }
    if (receipt['stale'] == true) {
      final fresh = receipt['question'];
      final changed = fresh is Map ? BankReviewJson.from(fresh) : null;
      setState(() {
        _busy = false;
        _waiting = changed == null;
        _replacement = changed == null ? null : {...widget.data, ...changed};
        _open = true;
      });
      widget.onStale?.call(changed);
      return;
    }
    setState(() {
      _done = true;
      _busy = false;
    });
    final waited = receipt['until'] != null;
    final payroll = _number(receipt['payroll_payment_count']) > 0;
    final expense = _number(receipt['created_expense_count']) > 0;
    final journal = _number(receipt['created_journal_count']) > 0;
    final result = widget.commission
        ? 'Comisión anotada'
        : waited
            ? 'En espera por 7 días'
            : payroll
                ? 'Sueldo registrado'
                : choice['label'] == 'Siempre'
                    ? 'Movimiento conciliado y regla guardada'
                    : expense
                        ? 'Gasto registrado'
                        : journal
                            ? 'Asiento registrado'
                            : 'Movimiento conciliado';
    final mayUndo = !widget.commission && !waited && !payroll;
    final money = _number(data['amount']);
    // Removing this row may dispose its context. Keep a stable messenger
    // and callbacks from the screen that owns the list.
    final refresh = onAnswered(receipt);
    BankRowStatus? status;
    if (mayUndo) {
      final id = data['import_id'] ?? receipt['import_id'];
      if (receipt['can_undo'] == true) {
        status = BankRowStatus(
            rowId: row, importId: id?.toString() ?? '', canUndo: true);
      } else if (id is String && receipt['can_undo'] != false) {
        try {
          status = (await client.status([id]))[row];
        } catch (_) {/* The posting succeeded. */}
      }
    }
    if (messenger != null && messenger.mounted) {
      final canUndo = status?.canUndo == true;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          persist: false,
          content: Text(result),
          action: !canUndo
              ? null
              : SnackBarAction(
                  label: 'Deshacer',
                  onPressed: () async {
                    if (!messenger.mounted) return;
                    final current = BankRowStatus(
                      rowId: row,
                      importId: status!.importId,
                      canUndo: true,
                      actionKind: status.actionKind ??
                          (expense
                              ? 'create_expense'
                              : journal
                                  ? 'post_journal'
                                  : 'associate_existing'),
                    );
                    if (navigator.mounted &&
                        navigator.overlay != null &&
                        await confirmBankUndo(navigator.overlay!.context,
                            client: client, status: current, amount: money)) {
                      await onUndone();
                    }
                  }),
        ));
    }
    await refresh;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final data = _data;
    final options = _options;
    final title = bankDisplayTitle(data['title']?.toString() ?? 'Movimiento');
    final detail = data['detail']?.toString() ?? '';
    final amount = bankMoney(_number(data['amount']),
        direction: widget.commission ? null : data['direction']?.toString());
    final waiting = _waiting || _done;
    final disabled = _busy || waiting;
    final full = options.isEmpty ? null : options.first['label'] as String;
    final short = full == null ? null : bankOptionButton(full);
    final several = options.length > 1 || full != null && short == null;
    final label = several ? 'Elegir' : short ?? 'Abrir';
    final pinned = widget.pinned;
    final expandable = !pinned &&
        !waiting &&
        (several || widget.onOpen != null && options.isNotEmpty);
    final icon = switch (title) {
      _ when title.startsWith('Sueldo de ') => Icons.person_outline_rounded,
      _ when title.contains('sin factura') => Icons.inventory_2_outlined,
      _ when widget.commission || title == 'Abono de tarjetas' =>
        Icons.credit_card_outlined,
      _ when options.any((o) => o['label'] == 'Siempre') =>
        Icons.autorenew_rounded,
      _ => Icons.help_outline_rounded,
    };
    final info =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title,
          style: TextStyle(
              fontSize: touch ? 15 : 14.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -.1,
              height: 1.25,
              color: colors.onSurface)),
      if (detail.isNotEmpty && !waiting) ...[
        const SizedBox(height: 3),
        Text(detail,
            style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: touch ? 13.5 : 12.8,
                height: 1.3)),
      ],
      if (_waiting || _error != null || _replacement != null || _done)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Semantics(
              liveRegion: true,
              child: Text(
                  _waiting
                      ? 'Se está mirando de nuevo'
                      : _done
                          ? 'Respuesta registrada'
                          : _error ?? 'La pregunta cambió',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: _error != null ? colors.error : colors.primary)),
            )),
    ]);
    return FocusTraversalGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          expanded: expandable ? _open : null,
          child: InkWell(
            onTap: disabled || !expandable ? null : _toggle,
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: AISurface.inset, vertical: touch ? 8 : 11),
              child: LayoutBuilder(builder: (context, box) {
                final scaler = MediaQuery.textScalerOf(context);
                final width = scaler
                    .scale(widget.buttonWidth)
                    .clamp(widget.buttonWidth, 168.0);
                final narrow = box.maxWidth < width + scaler.scale(86) + 36;
                final actions = SizedBox(
                    width: width,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!waiting &&
                              !(pinned && several) &&
                              (options.isNotEmpty || widget.onOpen != null))
                            AIRowButton(
                              label: label,
                              busy: _busy,
                              touch: touch,
                              width: widget.buttonWidth,
                              semanticLabel:
                                  '${several ? label : full ?? label}'
                                  ' · $title · $amount',
                              onPressed: () {
                                if (disabled) return;
                                if (several) {
                                  _toggle();
                                } else if (options.isEmpty) {
                                  widget.onOpen?.call();
                                } else {
                                  unawaited(_answer(options.single));
                                }
                              },
                            ),
                          if (data['amount'] != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(amount,
                                      style: TextStyle(
                                          fontSize: 14,
                                          height: 1.2,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurface)),
                                )),
                        ]));
                final line = Row(children: [
                  Icon(icon, size: 19, color: colors.onSurfaceVariant),
                  const SizedBox(width: 13),
                  Expanded(child: info),
                  if (!narrow) ...[const SizedBox(width: 8), actions],
                ]);
                if (!narrow) return line;
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [line, const SizedBox(height: 6), actions]);
              }),
            ),
          ),
        ),
        if (!waiting && (pinned ? several : _open && expandable))
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset + 32, 0, AISurface.inset, 10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (several)
                    for (final (i, option) in options.indexed)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _option(
                              option, title, detail, touch, colors, i == 0)),
                  if (widget.onOpen != null)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: disabled ? null : widget.onOpen,
                          style: TextButton.styleFrom(
                              minimumSize: Size(0, touch ? 48 : 44),
                              visualDensity: VisualDensity.standard),
                          child: const Text('Abrir en Conciliación'),
                        )),
                ]),
          ),
      ]),
    );
  }

  Widget _option(BankReviewJson option, String title, String detail, bool touch,
      ColorScheme colors, bool first) {
    final label = option['label'] as String;
    final always = label == 'Siempre';
    final account =
        option['account_name']?.toString() ?? detail.split(' · ').first;
    final pattern = option['pattern']?.toString() ?? title;
    final preview = option['rule_label']?.toString() ?? '$pattern → $account';
    final focus =
        VinabikeThemeRoles.maybeOf(context)?.focusRing ?? colors.primary;
    return OutlinedButton(
      focusNode: first ? _first : null,
      onPressed: _busy ? null : () => _answer(option),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.standard,
        minimumSize: Size(0, touch ? 48 : 44),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: colors.onSurface,
        backgroundColor: always
            ? colors.primaryContainer.withValues(alpha: .4)
            : colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: aiButtonText(context, 13.5, FontWeight.w600),
      ).copyWith(
          side: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.focused)
                  ? BorderSide(color: focus, width: 2)
                  : BorderSide(
                      color: always ? colors.primary : colors.outlineVariant))),
      child: always && account.isNotEmpty
          ? Wrap(
              spacing: 8,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                  Text(label),
                  Semantics(
                    label: preview,
                    excludeSemantics: true,
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                          fontWeight: FontWeight.w400),
                      child: option['rule_label'] != null
                          ? Text(preview)
                          : Wrap(
                              spacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                  Text(pattern),
                                  Icon(Icons.arrow_forward_rounded,
                                      size: 14, color: colors.onSurfaceVariant),
                                  Text(account),
                                ]),
                    ),
                  ),
                ])
          : Text(label),
    );
  }
}
