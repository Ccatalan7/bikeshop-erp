import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../accounting/models/bill_sheet.dart';
import '../../accounting/models/cash_ahead.dart';
import '../../accounting/models/cash_ahead_copy.dart' show aheadShortDay;
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../accounting/services/bill_sheet_service.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/services/expense_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_pay_copy.dart';
import '../models/agent_today_sheet_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_pay_parts.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';
import 'agent_today_transfer_parts.dart';

/// Quién anota el pago. Una prueba pone el suyo.
@visibleForTesting
CashAheadService Function() openBillLedger = CashAheadService.new;

/// Un pago que vence o que no aparece pagado —el IVA, el contador, el
/// arriendo—: cuánto, de dónde sale la cifra, y dejarlo anotado con de dónde
/// salió la plata y cuándo.
///
/// Hasta el 2026-12-29 «Ya se pagó» llevaba a «Disponible», a buscarlo entre lo
/// demás. La plata la mueve una persona en su banco o en la caja: aquí sólo se
/// anota, con el mismo comando de esa página (`settle_bill_v1`).
class AgentTodayBill extends StatefulWidget {
  const AgentTodayBill({super.key, required this.item, required this.now});

  final AgentTodayItem item;
  final DateTime now;

  @override
  State<AgentTodayBill> createState() => _AgentTodayBillState();
}

/// Lo que se va llenando. Vive con la ficha: ir a mirar otra cosa y volver no
/// pierde nada.
class _Draft {
  BillSheet? sheet;

  /// Escrito a mano. Nulo: el de la cuenta.
  int? amount;
  BillSource source = BillSource.bank;

  /// Nulo: el día de siempre ([agentTodayUsualPaidDay]).
  DateTime? on;

  /// Quedó anotado, y de dónde salió.
  BillSource? noted;
}

class _AgentTodayBillState extends State<AgentTodayBill> with HoldsUnsavedWork {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final CashAheadService _ledger = openBillLedger();
  late final _Draft _draft;
  final _amountField = TextEditingController();

  /// El renglón abierto, de a uno.
  String? _open;
  bool _noting = false;
  bool _copied = false;
  Timer? _copiedTimer;

  static const _amountRow = 'monto';
  static const _sourceRow = 'salio';
  static const _dayRow = 'fecha';

  @override
  bool get holdsUnsavedWork => _open == _amountRow;

  AgentTodaySheet get _sheet => _today.sheet;
  CashBill get _bill => widget.item.bill!;
  DateTime get _day => agentTodayPayDay(widget.now);
  int get _amount => _draft.amount ?? _bill.amount;
  DateTime get _usualDay => agentTodayUsualPaidDay(_bill, today: _day);
  DateTime get _on => _draft.on ?? _usualDay;

  @override
  void initState() {
    super.initState();
    _draft = _sheet.draft<_Draft>() ?? _Draft();
    _sheet.keepDraft(_draft);
    if (_draft.sheet == null) unawaited(_load());
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _amountField.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final sheet = await BillSheetService.shared.load(_bill.key);
    if (mounted && sheet != null) setState(() => _draft.sheet = sheet);
  }

  // ── Lo que se decide ────────────────────────────────────────────────────

  void _toggle(String row) {
    final opens = _open != row;
    if (_open == _amountRow) _keepAmount();
    setState(() => _open = opens ? row : null);
    if (opens && row == _amountRow) {
      _amountField.value = const ClpAmountInputFormatter().formatEditUpdate(
          TextEditingValue.empty, TextEditingValue(text: '$_amount'));
    }
  }

  void _pick(VoidCallback change) => setState(() {
        change();
        _open = null;
      });

  void _keepAmount() {
    final typed = int.tryParse(_amountField.text.replaceAll(RegExp(r'\D'), ''));
    setState(() {
      _open = null;
      if (typed != null && typed > 0) {
        _draft.amount = typed == _bill.amount ? null : typed;
      }
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: '$_amount'));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  // ── Anotarlo ────────────────────────────────────────────────────────────

  Future<void> _note() async {
    if (_noting) return;
    if (_open == _amountRow) _keepAmount();
    _say(null);
    setState(() => _noting = true);
    final amount = _amount;
    final source = _draft.source;
    final on = _on;
    // Se guardan antes de esperar: la ficha puede cerrarse mientras llega.
    final expenses = context.read<ExpenseService?>();
    try {
      final saved = await _ledger.settle(_bill.key,
          amount: amount, paidOn: on, source: source);
      _draft.noted = source;
      _today.settle(widget.item);
      _sheet.finish(saved.already
          ? const AgentTodayOutcome('Ya estaba anotado')
          : AgentTodayOutcome(
              // No «Pagado»: la plata la movió una persona.
              'Pago anotado · ${cashMoney(amount)}',
              detail: agentTodayPaidDetail(on, source, today: _day),
              undo: saved.expenseId != null && expenses == null
                  ? null
                  : () => _undo(saved, expenses),
            ));
    } catch (error) {
      debugPrint('[AgentToday] bill not noted: $error');
      _say('No se pudo anotar');
    } finally {
      if (mounted) setState(() => _noting = false);
    }
  }

  /// El gasto que dejó la caja se borra por su camino de siempre, y después la
  /// cuenta vuelve a estar por pagar.
  Future<String?> _undo(BillSettlement saved, ExpenseService? expenses) async {
    try {
      if (saved.expenseId case final id?) await expenses!.deleteExpense(id);
      await _ledger.undo(saved.key);
    } catch (error) {
      debugPrint('[AgentToday] bill undo failed: $error');
      return 'No se pudo deshacer';
    }
    _draft.noted = null;
    // La fila ya está de vuelta cuando la ficha se reabre.
    await _today.refresh(quiet: true);
    return null;
  }

  /// «No se debe» también la saca de «Disponible»: ya no se cuenta por pagar.
  Future<Future<void> Function()?> _dismissed(String reason) async {
    if (reason != agentTodayNotOwed) return null;
    try {
      await _ledger.settle(_bill.key,
          amount: _bill.amount, paidOn: _day, source: BillSource.none);
    } catch (error) {
      debugPrint('[AgentToday] bill not dropped: $error');
      return null;
    }
    return () => _ledger.undo(_bill.key);
  }

  void _say(String? problem) {
    if (mounted && _sheet.item?.key == widget.item.key) {
      _sheet.showProblem(problem);
    }
  }

  void _openAvailable() => unawaited(context
      .read<WorkspaceManager>()
      .pushActiveWorkspace<void>(Uri(
        path: '/accounting/available',
        queryParameters: {'bill': _bill.key},
      ).toString())
      .whenComplete(_today.refreshSoon));

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final step = context.watch<AgentTodayController>().sheet.step;
    final noting = step == AgentTodaySheetStep.note;
    return AgentTodaySheetFrame(
      item: widget.item,
      now: widget.now,
      action: noting
          ? AgentTodaySheetAction(
              'Anotar ${cashMoney(_amount)}',
              (_) => unawaited(_note()),
              busy: _noting,
            )
          : AgentTodaySheetAction(
              'Ya se pagó',
              (_) => _sheet.showStep(AgentTodaySheetStep.note),
            ),
      options: [
        AgentTodaySheetOption(
          Icons.account_balance_wallet_outlined,
          'Abrir en Disponible',
          _openAvailable,
          key: const ValueKey('agent-today-bill-available'),
        ),
      ],
      onDismissed: _dismissed,
      after: [
        // Lo que salió del banco lo trae la cartola.
        if (_draft.noted == BillSource.bank)
          const AgentTodaySheetCard(children: [
            AgentTodaySheetRow(
                title: 'Cartola', quiet: true, value: 'Por llegar'),
          ]),
      ],
      children: noting ? [_payment()] : _about(),
    );
  }

  List<Widget> _about() {
    final sheet = _draft.sheet;
    final vat = sheet?.vat;
    final last = sheet?.last;
    final missing = _bill.missing;
    return [
      AgentTodaySheetCard(children: [
        PayHero(
          caption: agentTodayBillWhen(_bill, today: _day),
          amount: _amount,
          note: _bill.estimated ? 'estimado' : null,
          // El IVA se paga por lo que dice el formulario del SII, no por esto.
          onCopy: _bill.estimated ? null : () => unawaited(_copy()),
          isCopied: _copied,
        ),
        if (missing != null)
          AgentTodaySheetRow(
            title: 'No está en la cartola',
            warns: true,
            value: 'al ${aheadShortDay(missing)}',
          ),
        // Junto al monto: con eso se ve si la cifra es la de siempre.
        if (last != null)
          AgentTodaySheetRow(
            key: const ValueKey('agent-today-bill-last'),
            title: 'Último pago',
            value: '${cashMoney(last.amount)} · ${aheadShortDay(last.on)}',
          ),
      ]),
      if (vat != null)
        AgentTodaySheetCard(
          key: const ValueKey('agent-today-bill-vat'),
          title: 'De dónde sale',
          children: [
            AgentTodaySheetRow(title: 'Ventas', value: cashMoney(vat.sales)),
            AgentTodaySheetRow(title: 'Compras', value: _less(vat.purchases)),
            if (vat.carried > 0)
              AgentTodaySheetRow(
                  title: 'A favor del mes anterior', value: _less(vat.carried)),
          ],
        ),
    ];
  }

  static String _less(int amount) =>
      amount == 0 ? cashMoney(0) : '−${cashMoney(amount)}';

  /// Los datos del pago, ya puestos en lo de siempre: se tocan para cambiarlos.
  Widget _payment() {
    final outside = _draft.sheet?.outside ?? 0;
    return AgentTodaySheetCard(marks: true, children: [
      AgentTodaySheetFold(
        key: const ValueKey('agent-today-bill-amount'),
        title: 'Monto',
        detail: _bill.estimated && _draft.amount == null ? 'Estimado' : null,
        value: cashMoney(_amount),
        isDatum: true,
        isOpen: _open == _amountRow,
        onTap: () => _toggle(_amountRow),
        child:
            TransferAmountField(controller: _amountField, onDone: _keepAmount),
      ),
      AgentTodaySheetFold(
        key: const ValueKey('agent-today-bill-source'),
        title: 'Salió',
        value: _draft.source.label,
        isOpen: _open == _sourceRow,
        onTap: () => _toggle(_sourceRow),
        child: TransferChoices(children: [
          for (final source in [
            BillSource.bank,
            BillSource.cash,
            // Sólo si hay efectivo esperando ir al banco.
            if (outside > 0) BillSource.handed,
            BillSource.owner,
          ])
            AgentTodaySheetChip(
              label: source.label,
              selected: _draft.source == source,
              onTap: () => _pick(() => _draft.source = source),
            ),
        ]),
      ),
      PayDayFold(
        key: const ValueKey('agent-today-bill-day'),
        day: _on,
        today: _day,
        usual: _usualDay,
        isOpen: _open == _dayRow,
        onToggle: () => _toggle(_dayRow),
        onPicked: (day) => _pick(() => _draft.on = day),
      ),
    ]);
  }
}
