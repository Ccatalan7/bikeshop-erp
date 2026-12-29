import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/part_grade.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import 'stock_controls.dart';

/// `★ 4,5`. Sin nota, la estrella vacía: ahí se pone.
class PartGradeMark extends StatelessWidget {
  const PartGradeMark({
    super.key,
    required this.value,
    this.size = 14.5,
    this.color,
  });

  final double? value;
  final double size;

  /// La cifra, cuando no va en la tinta de siempre.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = this.value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          value == null ? Icons.star_outline_rounded : Icons.star_rounded,
          size: size + 2.5,
          color: value == null
              ? theme.colorScheme.onSurfaceVariant
              : color ?? VinabikeThemeRoles.of(context).rating,
        ),
        if (value != null) ...[
          const SizedBox(width: 3),
          Text(
            partGradeText(value),
            style: stockCell(
              context,
              color: color ?? theme.colorScheme.onSurface,
              weight: FontWeight.w700,
            ).copyWith(fontSize: size),
          ),
        ],
      ],
    );
  }
}

/// Guarda una nota. Con [value] nulo vuelve a la que propuso Claude. Dice si
/// quedó.
typedef PartGradeSave = Future<bool> Function({
  required bool own,
  double? value,
  String? reason,
});

typedef PartGradeRead = Future<PartGradeRecord?> Function({required bool own});

/// Corregir la nota donde se lee: a qué vale, cuánto y por qué. Debajo, de
/// quién es y cómo le ha ido en el taller.
class PartGradeEditor extends StatefulWidget {
  const PartGradeEditor({
    super.key,
    required this.need,
    required this.product,
    required this.now,
    required this.touch,
    required this.onSave,
    required this.onRecord,
  });

  final StockNeed need;
  final StockNeedProduct product;
  final DateTime now;
  final bool touch;
  final PartGradeSave onSave;
  final PartGradeRead onRecord;

  @override
  State<PartGradeEditor> createState() => _PartGradeEditorState();
}

class _PartGradeEditorState extends State<PartGradeEditor> {
  /// La nota se guarda sola cuando la mano se queda quieta.
  static const _pause = Duration(milliseconds: 600);

  late bool _own = widget.product.brandId == null || (_grade?.own ?? false);
  late double _value = _grade?.value ?? 3;
  late bool _set = _grade != null;
  late final _reason = TextEditingController(text: _grade?.reason ?? '');
  late final _focus = FocusNode()..addListener(_left);
  Timer? _timer;
  bool _saving = false;
  bool _again = false;
  PartGradeRecord? _record;

  PartGrade? get _grade => widget.product.grade;

  @override
  void initState() {
    super.initState();
    unawaited(_readRecord());
  }

  Future<void> _readRecord() async {
    final own = _own;
    final record = await widget.onRecord(own: own);
    if (mounted && own == _own) setState(() => _record = record);
  }

  @override
  void didUpdateWidget(PartGradeEditor old) {
    super.didUpdateWidget(old);
    final grade = _grade;
    if (_timer != null || _saving || _focus.hasFocus) return;
    if (grade != null && grade.value != old.product.grade?.value) {
      _value = grade.value;
      _set = true;
    }
    if (grade?.reason != old.product.grade?.reason) {
      _reason.text = grade?.reason ?? '';
    }
  }

  @override
  void dispose() {
    // Cerrar la fila no pierde lo que se alcanzó a elegir.
    if (_timer?.isActive ?? false) unawaited(_write());
    _timer?.cancel();
    _focus
      ..removeListener(_left)
      ..dispose();
    _reason.dispose();
    super.dispose();
  }

  void _choose(double value) {
    setState(() {
      _value = value;
      _set = true;
    });
    _timer?.cancel();
    _timer = Timer(_pause, () => unawaited(_save()));
  }

  /// Sólo va el motivo que alguien escribió: el de Claude no se firma como del
  /// equipo.
  String? get _written {
    final text = _reason.text.trim();
    return text == (_grade?.reason ?? '') ? null : text;
  }

  Future<bool> _write() =>
      widget.onSave(own: _own, value: _value, reason: _written);

  Future<void> _save() async {
    _timer?.cancel();
    _timer = null;
    if (_saving) {
      _again = true;
      return;
    }
    _saving = true;
    final sent = _value;
    final saved = await _write();
    _saving = false;
    if (!mounted) return;
    if (_again || (saved && sent != _value)) {
      _again = false;
      return _save();
    }
    setState(() {
      if (!saved) {
        // Lo escrito no se pierde; la cifra vuelve a la que quedó guardada.
        _value = _grade?.value ?? _value;
      } else if (!_focus.hasFocus) {
        // Al corregir la cifra, el motivo de Claude deja de valer.
        _reason.text = _grade?.reason ?? '';
      }
    });
  }

  void _left() {
    if (!_focus.hasFocus && _set && _written != null) unawaited(_save());
  }

  Future<void> _reset() async {
    _timer?.cancel();
    _timer = null;
    _reason.clear();
    await widget.onSave(own: _own);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final StockNeed(:kind, :family) = widget.need;
    final StockNeedProduct(:brand, :brandId) = widget.product;
    final touch = widget.touch;
    final grade = _grade;
    final quiet = TextStyle(fontSize: 12.6, color: scheme.onSurfaceVariant);
    final whole = brandId == null
        ? null
        : SizedBox(
            width: touch ? double.infinity : 330,
            child: VbSegmented<bool>(
              groupLabel: 'A qué vale la nota',
              value: _own,
              options: [
                VbSegmentedOption(
                  value: false,
                  label: '$brand en ${partKindLabel(kind, family: family)}',
                ),
                const VbSegmentedOption(value: true, label: 'Sólo éste'),
              ],
              onChanged: (own) {
                if (own == _own) return;
                setState(() {
                  _own = own;
                  _record = null;
                });
                unawaited(_readRecord());
              },
            ),
          );
    final stepper = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StockStepper(
          value: (_value * 2).round(),
          least: (PartGrade.lowest * 2).round(),
          limit: (PartGrade.highest * 2).round(),
          label: 'Calidad de ${_own ? widget.product.name : brand}',
          spoken: '${partGradeText(_value)} de 5, ${partGradeWord(_value)}',
          touch: touch,
          face: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PartGradeMark(value: _value),
          ),
          onChanged: (halves) => _choose(halves / 2),
        ),
        const SizedBox(width: 12),
        ExcludeSemantics(
          child: SizedBox(
            width: 92,
            child: Text(
              partGradeWord(_value),
              style: TextStyle(
                fontSize: 13.4,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
    final reason = TextField(
      controller: _reason,
      focusNode: _focus,
      maxLength: 200,
      minLines: 1,
      maxLines: 3,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      style: TextStyle(fontSize: 13.4, color: scheme.onSurface),
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        hintText: 'Por qué',
        semanticCounterText: '',
        contentPadding:
            EdgeInsets.symmetric(horizontal: 12, vertical: touch ? 15 : 10),
      ),
      onSubmitted: (_) => _focus.unfocus(),
      onTapOutside: (_) => _focus.unfocus(),
    );
    final by = grade == null
        ? null
        : grade.team
            ? [
                'Del equipo',
                if (grade.decidedAt case final day?)
                  stockDay(day, now: widget.now),
              ].join(' · ')
            : 'Propuesta de Claude';
    final done = _record?.text;
    final foot = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (by != null) Text(by, style: quiet),
        if (grade != null && grade.team && grade.proposed != null)
          StockLink(
            label: 'Volver a ${partGradeText(grade.proposed!)}',
            semanticLabel:
                'Volver a la nota que propuso Claude, ${partGradeText(grade.proposed!)}',
            touch: touch,
            onPressed: () => unawaited(_reset()),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(top: 4, bottom: touch ? 14 : 12),
      child: touch
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (whole != null) ...[whole, const SizedBox(height: 12)],
                stepper,
                const SizedBox(height: 12),
                reason,
                if (by != null) ...[const SizedBox(height: 6), foot],
                if (done != null) ...[
                  const SizedBox(height: 4),
                  Text(done, style: quiet),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 18,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [if (whole != null) whole, stepper],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: reason,
                      ),
                    ),
                    const SizedBox(width: 14),
                    foot,
                  ],
                ),
                if (done != null) ...[
                  const SizedBox(height: 8),
                  Text(done, style: quiet),
                ],
              ],
            ),
    );
  }
}
