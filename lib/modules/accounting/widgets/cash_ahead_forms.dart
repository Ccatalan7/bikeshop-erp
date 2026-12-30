import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_ahead.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';
import 'cash_count_parts.dart';

/// Lo que se manda al anotar un pago que ya se hizo.
typedef BillSettled = ({int amount, DateTime paidOn, BillSource source});

/// «Ya se pagó»: cuánto, cuándo y de dónde salió.
class BillSettleForm extends StatefulWidget {
  const BillSettleForm({
    super.key,
    required this.bill,
    required this.today,
    required this.outside,
    required this.busy,
    required this.touch,
    required this.onSave,
    required this.onClose,
    this.unseenUntil,
    this.onEdit,
  });

  final CashBill bill;
  final DateTime today;

  /// Hasta qué día llega la cartola que no lo trae: salió después.
  final DateTime? unseenUntil;

  /// El efectivo que salió de la caja para el banco, si hay.
  final int outside;
  final bool busy;
  final bool touch;
  final ValueChanged<BillSettled> onSave;
  final VoidCallback onClose;

  /// Uno agregado a mano también se cambia.
  final VoidCallback? onEdit;

  @override
  State<BillSettleForm> createState() => _BillSettleFormState();
}

class _BillSettleFormState extends State<BillSettleForm> {
  late int? _amount = widget.bill.amount;
  late DateTime _on = _proposed();
  BillSource? _source;

  /// El día en que vencía o, si la cartola llega hasta ahí y no lo trae, el
  /// primero que esa cartola no cubre. Nunca uno que no ha llegado.
  DateTime _proposed() {
    var day = widget.bill.on;
    if (widget.unseenUntil case final last? when !day.isAfter(last)) {
      day = last.add(const Duration(days: 1));
    }
    return day.isAfter(widget.today) ? widget.today : day;
  }

  bool get _ready =>
      _source == BillSource.none || (_source != null && (_amount ?? 0) > 0);

  void _save() {
    final source = _source;
    if (!_ready || source == null || widget.busy) return;
    widget.onSave((
      amount: source == BillSource.none ? widget.bill.amount : _amount!,
      paidOn: source == BillSource.none ? widget.today : _on,
      source: source,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final nothing = _source == BillSource.none;
    return _Panel(
      title: 'De dónde salió',
      touch: widget.touch,
      onEdit: widget.onEdit,
      onClose: widget.onClose,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final source in BillSource.values)
              if (source != BillSource.handed || widget.outside > 0)
                CashPick(
                  key: ValueKey('bill-source-${source.code}'),
                  label: source == BillSource.handed
                      ? '${source.label} · ${cashMoney(widget.outside)}'
                      : source.label,
                  selected: _source == source,
                  touch: widget.touch,
                  onPressed: () => setState(() => _source = source),
                ),
          ],
        ),
        if (!nothing) ...[
          const SizedBox(height: 18),
          _Pair(
            first: CashAmountField(
              key: const ValueKey('bill-amount'),
              label: 'Cuánto',
              value: _amount,
              onChanged: (value) => setState(() => _amount = value),
              onSubmitted: _save,
            ),
            second: AheadDateField(
              key: const ValueKey('bill-paid-on'),
              label: 'Cuándo',
              value: _on,
              first: widget.today.subtract(const Duration(days: 200)),
              last: widget.today,
              today: widget.today,
              onChanged: (day) => setState(() => _on = day),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: VbButton(
            key: const ValueKey('bill-save'),
            label: 'Guardar',
            busy: widget.busy,
            expand: widget.touch,
            onPressed: _ready ? _save : null,
          ),
        ),
      ],
    );
  }
}

/// Un pago que viene: uno nuevo, o uno agregado que se cambia.
class PlannedBillForm extends StatefulWidget {
  const PlannedBillForm({
    super.key,
    this.bill,
    this.on,
    required this.today,
    required this.busy,
    required this.touch,
    required this.onSave,
    required this.onClose,
    this.onRemove,
  });

  /// Nulo si es uno nuevo.
  final PlannedBill? bill;

  /// La vez que se está mirando: cambiar la fecha vale desde ahí.
  final DateTime? on;
  final DateTime today;
  final bool busy;
  final bool touch;
  final ValueChanged<PlannedBill> onSave;
  final VoidCallback onClose;
  final VoidCallback? onRemove;

  @override
  State<PlannedBillForm> createState() => _PlannedBillFormState();
}

class _PlannedBillFormState extends State<PlannedBillForm> {
  late final TextEditingController _label =
      TextEditingController(text: widget.bill?.label);
  final FocusNode _focus = FocusNode();
  late final String _id = widget.bill?.id ?? const Uuid().v4();
  late int? _amount = widget.bill?.amount;
  late DateTime? _on = widget.on ?? widget.bill?.firstOn;
  late BillRepeat _repeat = widget.bill == null
      ? BillRepeat.monthly
      : BillRepeat.of(widget.bill!.everyMonths);

  @override
  void dispose() {
    _label.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _ready =>
      _label.text.trim().length > 1 && (_amount ?? 0) > 0 && _on != null;

  void _save() {
    if (!_ready || widget.busy) return;
    widget.onSave(PlannedBill(
      id: _id,
      label: _label.text.trim(),
      amount: _amount!,
      firstOn: _on!,
      everyMonths: _repeat.months,
    ));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 18);
    return _Panel(
      title: widget.bill == null ? 'Un pago que viene' : 'Cambiar',
      touch: widget.touch,
      // Con el cursor puesto antes, la página baja sólo hasta ese campo.
      onShown: widget.bill == null ? _focus.requestFocus : null,
      onClose: widget.onClose,
      children: [
        TextField(
          key: const ValueKey('planned-label'),
          controller: _label,
          focusNode: _focus,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Qué se paga',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            counterText: '',
          ),
        ),
        gap,
        _Pair(
          first: CashAmountField(
            key: const ValueKey('planned-amount'),
            label: 'Cuánto',
            value: _amount,
            onChanged: (value) => setState(() => _amount = value),
            onSubmitted: _save,
          ),
          second: AheadDateField(
            key: const ValueKey('planned-on'),
            label: 'Cuándo',
            value: _on,
            first: widget.today.subtract(const Duration(days: 60)),
            last: widget.today.add(const Duration(days: 760)),
            today: widget.today,
            onChanged: (day) => setState(() => _on = day),
          ),
        ),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final repeat in BillRepeat.values)
              CashPick(
                key: ValueKey('planned-${repeat.name}'),
                label: repeat.label,
                selected: _repeat == repeat,
                touch: widget.touch,
                onPressed: () => setState(() => _repeat = repeat),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            VbButton(
              key: const ValueKey('planned-save'),
              label: 'Guardar',
              busy: widget.busy,
              onPressed: _ready ? _save : null,
            ),
            if (widget.onRemove case final remove?)
              VbButton(
                key: const ValueKey('planned-remove'),
                label: 'Quitar',
                variant: VbButtonVariant.secondary,
                onPressed: widget.busy ? null : remove,
              ),
          ],
        ),
      ],
    );
  }
}

/// Un día, en palabras. Se toca y abre el calendario.
class AheadDateField extends StatelessWidget {
  const AheadDateField({
    super.key,
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    required this.today,
    required this.onChanged,
    this.short = false,
  });

  final String label;
  final DateTime? value;
  final DateTime first;
  final DateTime last;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;

  /// `16 dic` en vez de `16 de diciembre`: al lado de otro campo no cabe más.
  final bool short;

  Future<void> _pick(BuildContext context) async {
    var start = value ?? today;
    if (start.isBefore(first)) start = first;
    if (start.isAfter(last)) start = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: first,
      lastDate: last,
      currentDate: today,
    );
    if (picked == null) return;
    onChanged(DateTime.utc(picked.year, picked.month, picked.day));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final day = value;
    return Semantics(
      button: true,
      label:
          '$label: ${day == null ? 'sin fecha' : aheadDay(day, today: today)}',
      onTap: () => _pick(context),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _pick(context),
        borderRadius: BorderRadius.circular(10),
        child: InputDecorator(
          isEmpty: day == null,
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Elegir',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            suffixIcon: const Icon(Icons.calendar_today_outlined, size: 17),
          ),
          child: day == null
              ? null
              : Text(
                  short ? aheadShortDay(day) : aheadDay(day, today: today),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Monto y fecha, lado a lado si caben.
class _Pair extends StatelessWidget {
  const _Pair({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      if (box.maxWidth / scale < 330) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 18), second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );
    });
  }
}

/// Lo que se abre debajo de un renglón. Si queda más abajo de lo que se ve, la
/// página baja hasta mostrarlo entero.
class _Panel extends StatefulWidget {
  const _Panel({
    required this.title,
    required this.touch,
    required this.onClose,
    required this.children,
    this.onEdit,
    this.onShown,
  });

  final String title;
  final bool touch;
  final VoidCallback? onEdit;

  /// Cuando ya se ve entero.
  final VoidCallback? onShown;
  final VoidCallback onClose;
  final List<Widget> children;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  Future<void> _show() async {
    if (!mounted) return;
    await Scrollable.ensureVisible(
      context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    if (mounted) widget.onShown?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AISurface.inset, 4, 4, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (widget.onEdit case final edit?)
                  AILink(
                    key: const ValueKey('bill-edit'),
                    label: 'Cambiar',
                    touch: widget.touch,
                    onPressed: edit,
                  ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: AISurface.inset - 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
