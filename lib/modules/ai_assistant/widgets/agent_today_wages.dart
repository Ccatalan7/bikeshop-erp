import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../accounting/models/cash_ahead.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../hr/models/wages_sheet.dart';
import '../../hr/services/wages_sheet_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart' show agentTodaySentence;
import '../models/agent_today_pay_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_pay_parts.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';

/// Los sueldos de una semana guardada: a quién, cuánto y cómo, y dejarlos
/// anotados con el día en que salió cada pago.
///
/// Hasta el 2026-12-29 «Pagar» llevaba a Nóminas: confirmar la semana, abrir a
/// cada persona, su medio y su fecha. La plata la mueve una persona en su banco
/// o en la caja; aquí sólo queda anotada, por los mismos comandos
/// (`wages_paid_v1`, 20261231126000).
class AgentTodayWages extends StatefulWidget {
  const AgentTodayWages({super.key, required this.item, required this.now});

  final AgentTodayItem item;
  final DateTime now;

  @override
  State<AgentTodayWages> createState() => _AgentTodayWagesState();
}

/// Lo que se va llenando. Vive con la ficha: ir al banco y volver no pierde nada.
class _Draft {
  /// La misma en cada reintento.
  String operationKey = _newKey();

  WagesSheet? sheet;

  /// Ya se preguntó: sin [sheet], esta base no lo sabe y se paga en Nóminas.
  bool isRead = false;

  /// A quién todavía no se le paga, por su línea.
  final Set<String> waiting = {};

  /// Cuándo salieron las transferencias y cuándo se entregó el efectivo. Nulo:
  /// lo de siempre, hoy y el último día de trabajo.
  DateTime? sentOn;
  DateTime? handedOn;

  /// Lo que quedó anotado, y si algo de eso salió del banco.
  WagesReceipt? noted;
  bool isInBank = false;

  static String _newKey() => 'today-wages:${const Uuid().v4()}';

  /// Se deshizo: lo elegido queda, y es otra anotación.
  void again() {
    operationKey = _newKey();
    noted = null;
  }
}

class _AgentTodayWagesState extends State<AgentTodayWages> {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final _Draft _draft;

  /// El día abierto, de a uno.
  String? _open;
  bool _noting = false;

  /// De quién es el monto recién copiado.
  String? _copied;
  Timer? _copiedTimer;

  static const _sentRow = 'transferencias';
  static const _handedRow = 'efectivo';

  AgentTodaySheet get _sheet => _today.sheet;
  CashBill get _bill => widget.item.bill!;
  DateTime get _day => agentTodayPayDay(widget.now);
  WagesSheet? get _week => _draft.sheet;

  DateTime get _sentOn => _draft.sentOn ?? _day;

  /// El efectivo se entrega al cerrar el último día de la semana: así fueron 12
  /// de los últimos 15 (2026-12-29).
  DateTime get _handedOn => _draft.handedOn ?? _week!.closes;
  DateTime _dayOf(WagesPerson person) => person.isCash ? _handedOn : _sentOn;

  Iterable<WagesPerson> get _chosen =>
      _week?.unpaid.where((person) => !_draft.waiting.contains(person.line)) ??
      const [];

  int get _amount => _chosen.fold(0, (sum, person) => sum + person.toPay);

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
    super.dispose();
  }

  Future<void> _load() async {
    final sheet = await WagesSheetService.shared.load(_bill.refId!);
    _draft
      ..sheet = sheet ?? _draft.sheet
      ..isRead = true;
    if (mounted) setState(() {});
  }

  // ── Lo que se decide ────────────────────────────────────────────────────

  Future<void> _copy(WagesPerson person) async {
    await Clipboard.setData(ClipboardData(text: '${person.toPay}'));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = person.line);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  void _toggle(String row) => setState(() => _open = _open == row ? null : row);

  void _pick(VoidCallback change) => setState(() {
        change();
        _open = null;
      });

  // ── Anotarlo ────────────────────────────────────────────────────────────

  Future<void> _note() async {
    final week = _week;
    final people = _chosen.toList();
    if (_noting || week == null || people.isEmpty) return;
    _say(null);
    setState(() => _noting = true);
    try {
      final receipt = await WagesSheetService.shared.note(
        operationKey: _draft.operationKey,
        sheet: week,
        // Lo que ya recibió como adelanto no salió otra vez: su día no importa.
        people: {
          for (final person in people)
            person: person.toPay == 0 ? week.closes : _dayOf(person),
        },
      );
      _draft
        ..noted = receipt
        ..isInBank = people.any((person) => !person.isCash && person.toPay > 0);
      _finish(receipt, people);
    } on WagesException catch (error) {
      await _failed(error.problem);
    } finally {
      if (mounted) setState(() => _noting = false);
    }
  }

  void _finish(WagesReceipt receipt, List<WagesPerson> people) {
    // La semana que iba con ésta es la que sigue.
    for (final other in widget.item.same.reversed) {
      _sheet.putNext(other.key);
    }
    _today.settle(widget.item);
    _sheet.finish(AgentTodayOutcome(
      // No «Pagado»: la plata la movió una persona.
      'Pago anotado · ${cashMoney(receipt.amount)}',
      detail:
          people.length == 1 ? people.single.name : '${people.length} personas',
      undo: _undo,
    ));
  }

  Future<void> _failed(WagesProblem problem) async {
    switch (problem) {
      case WagesProblem.alreadyPaid:
        _today.settle(widget.item);
        _sheet.finish(const AgentTodayOutcome('Ya estaba pagada'));
      case WagesProblem.changed || WagesProblem.off:
        // Se vuelve a leer y a mirar: el monto que se vio ya no es.
        await _load();
        if (_sheet.item?.key != widget.item.key) return;
        _sheet
          ..showStep(null)
          ..showNotice(problem.label);
      default:
        _say(problem.label);
    }
  }

  Future<String?> _undo() async {
    try {
      await WagesSheetService.shared.undo(_draft.operationKey);
    } on WagesException catch (error) {
      return error.problem.label;
    }
    _draft.again();
    // La semana cambió de versión, y su fila ya está de vuelta cuando la ficha se
    // reabre.
    await Future.wait([_load(), _today.refresh(quiet: true)]);
    return null;
  }

  void _say(String? problem) {
    if (_sheet.item?.key == widget.item.key) _sheet.showProblem(problem);
  }

  void _openPayroll() => unawaited(context
          .read<WorkspaceManager>()
          .pushActiveWorkspace<void>(_bill.route!)
          .whenComplete(() {
        // Allá se puede haber pagado, o corregido la semana.
        unawaited(_load());
        _today.refreshSoon();
      }));

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final step = context.watch<AgentTodayController>().sheet.step;
    final week = _week;
    final noting = step == AgentTodaySheetStep.note && week != null;
    return AgentTodaySheetFrame(
      item: widget.item,
      now: widget.now,
      action: noting ? _noteAction() : _firstAction(),
      options: [
        AgentTodaySheetOption(
          Icons.account_balance_wallet_outlined,
          'Abrir en Nóminas',
          _openPayroll,
          key: const ValueKey('agent-today-wages-payroll'),
        ),
      ],
      after: [
        if (_draft.noted case final noted?
            when noted.left > 0 || _draft.isInBank)
          AgentTodaySheetCard(children: [
            if (noted.left > 0)
              AgentTodaySheetRow(
                key: const ValueKey('agent-today-wages-left'),
                title: 'Falta pagar',
                value: cashMoney(noted.left),
              ),
            // Lo que salió del banco lo trae la cartola.
            if (_draft.isInBank)
              const AgentTodaySheetRow(
                  title: 'Cartola', quiet: true, value: 'Por llegar'),
          ]),
      ],
      children: noting ? _payment(week) : _about(week),
    );
  }

  AgentTodaySheetAction? _firstAction() {
    final week = _week;
    const label = 'Ya se pagó';
    if (week == null) {
      // Con la base de antes, o si no contesta, se paga donde siempre.
      return _draft.isRead
          ? AgentTodaySheetAction('Abrir en Nóminas', (_) => _openPayroll())
          : const AgentTodaySheetAction(label, null);
    }
    if (!week.isOn || week.lacksHow) {
      return AgentTodaySheetAction('Abrir en Nóminas', (_) => _openPayroll());
    }
    // La semana sigue corriendo: lo que se entregue antes es un adelanto.
    if (_day.isBefore(week.closes) || week.unpaid.isEmpty) return null;
    return AgentTodaySheetAction(
        label, (_) => _sheet.showStep(AgentTodaySheetStep.note));
  }

  AgentTodaySheetAction _noteAction() {
    final amount = _amount;
    return AgentTodaySheetAction(
      // Si todo ya se lo habían adelantado, no sale plata.
      amount == 0 ? 'Anotar' : 'Anotar ${cashMoney(amount)}',
      _chosen.isEmpty ? null : (_) => unawaited(_note()),
      busy: _noting,
    );
  }

  List<Widget> _about(WagesSheet? week) => [
        AgentTodaySheetCard(
          key: const ValueKey('agent-today-wages-people'),
          marks: true,
          children: [
            PayHero(
              caption: agentTodayBillWhen(_bill, today: _day),
              // Dos semanas juntas traen la suma: aquí va la que se paga.
              amount: week?.toPay ?? _bill.amount,
            ),
            if (week == null && !_draft.isRead) const AgentTodaySheetLoading(),
            for (final person in week?.people ?? const <WagesPerson>[])
              _person(person),
          ],
        ),
        if (widget.item.same.isNotEmpty)
          AgentTodaySheetCard(
            key: const ValueKey('agent-today-wages-also'),
            title: 'También',
            marks: true,
            children: [
              for (final other in widget.item.same)
                AgentTodaySheetRow(
                  title: agentTodaySentence(
                      agentTodayWagesWeek(other.key) ?? 'otra semana'),
                  value: other.amount == null
                      ? null
                      : cashMoney(other.amount!.round()),
                ),
            ],
          ),
      ];

  Widget _person(WagesPerson person) {
    if (person.isPaid) {
      return AgentTodaySheetRow(
          title: person.name, quiet: true, value: 'Pagado');
    }
    // El monto de una transferencia se lleva al banco; el del efectivo se cuenta.
    final copies = !person.isCash && person.how != null && person.toPay > 0;
    return AgentTodaySheetRow(
      key: ValueKey('agent-today-wages-${person.line}'),
      title: person.name,
      detail: agentTodayWagesHow(person),
      urgent: person.how == null,
      value: cashMoney(person.toPay),
      trailing: copies
          ? AgentTodaySheetMark.copies(isDone: _copied == person.line)
          : null,
      onTap: copies ? () => unawaited(_copy(person)) : null,
    );
  }

  /// A quién y cuándo, ya puesto en lo de siempre: se toca lo que fue distinto.
  List<Widget> _payment(WagesSheet week) {
    final unpaid = week.unpaid.toList();
    final paid = _chosen.where((person) => person.toPay > 0).toList();
    final sent = paid.any((person) => !person.isCash);
    final handed = paid.any((person) => person.isCash);
    return [
      // Con una sola persona no hay nada que elegir.
      if (unpaid.length > 1)
        AgentTodaySheetCard(marks: true, children: [
          for (final person in unpaid)
            AgentTodaySheetCheck(
              key: ValueKey('agent-today-wages-pick-${person.line}'),
              title: person.name,
              detail: person.howName,
              value: cashMoney(person.toPay),
              isOn: !_draft.waiting.contains(person.line),
              onTap: () => setState(() =>
                  _draft.waiting.remove(person.line) ||
                  _draft.waiting.add(person.line)),
            ),
        ]),
      if (sent || handed)
        AgentTodaySheetCard(marks: true, children: [
          if (sent)
            PayDayFold(
              key: const ValueKey('agent-today-wages-sent'),
              title: handed ? 'Transferencias' : 'Fecha',
              day: _sentOn,
              today: _day,
              usual: _bill.on,
              first: week.closes,
              isOpen: _open == _sentRow,
              onToggle: () => _toggle(_sentRow),
              onPicked: (day) => _pick(() => _draft.sentOn = day),
            ),
          if (handed)
            PayDayFold(
              key: const ValueKey('agent-today-wages-handed'),
              title: sent ? 'Efectivo' : 'Fecha',
              day: _handedOn,
              today: _day,
              usual: week.closes,
              first: week.closes,
              isOpen: _open == _handedRow,
              onToggle: () => _toggle(_handedRow),
              onPicked: (day) => _pick(() => _draft.handedOn = day),
            ),
        ]),
    ];
  }
}
