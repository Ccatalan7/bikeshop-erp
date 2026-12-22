import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/ai_assistant_usage.dart';
import '../services/ai_assistant_session_service.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

/// El crédito de Claude del taller, en los ajustes del asistente. Sólo lo ve
/// quien administra. La cifra grande es lo que de verdad le queda al ERP: el
/// menor entre lo que queda del crédito del plan y lo que queda del tope del
/// mes del espacio en la Consola, porque Claude se detiene en el primero de los
/// dos. Se abre en el mismo lugar: lo gastado por fuente y las tres cifras que
/// se anotan (el tope, el saldo de la Consola y el plan).
class AIAssistantCreditMeter extends StatefulWidget {
  const AIAssistantCreditMeter({super.key});

  @override
  State<AIAssistantCreditMeter> createState() => _AIAssistantCreditMeterState();
}

/// Lo que se anota a mano, uno a la vez.
enum _Edit { cap, balance, plan }

class _AIAssistantCreditMeterState extends State<AIAssistantCreditMeter> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _day = TextEditingController();
  bool _expanded = false;
  _Edit? _editing;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  void _edit(_Edit? field, {int? microusd, int? day}) => setState(() {
        _editing = field;
        _error = null;
        _amount.text = microusd == null
            ? ''
            : formatUsd(microusd).replaceFirst('US\$', '');
        _day.text = day == null ? '' : '$day';
      });

  Future<void> _save(Future<String?> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
      if (error == null) _editing = null;
    });
  }

  void _submit(AIAssistantSessionService session) {
    final value = parseUsdInput(_amount.text);
    final day = int.tryParse(_day.text.trim());
    final error = switch (_editing) {
      _Edit.balance when value == null => 'Un monto en dólares, como 98,60',
      _Edit.cap when value == null || value <= 0 =>
        'Un monto en dólares, como 60',
      _Edit.plan when value == null || day == null || day < 1 || day > 31 =>
        'Un monto en dólares y un día del mes',
      _ => null,
    };
    if (error != null || value == null) {
      setState(() => _error = error);
      return;
    }
    unawaited(_save(() => switch (_editing) {
          _Edit.cap => session.setWorkspaceCap(value),
          _Edit.plan => session.setCreditPlan(value, day!),
          _ => session.setCreditAnchor(value),
        }));
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    // El medidor pide su cifra cuando se dibuja y falta o está vieja.
    if (session.canSeeCredit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) session.ensureFreshCredit();
      });
    }
    final status = session.creditStatus;
    if (status == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final summary = _CreditSummary.of(status);
    final used = status.availableUsedFraction;
    final stopped = status.stopped;
    final tone = stopped
        ? roles.danger.accent
        : status.fallsShort || (used ?? 0) >= 0.8
            ? roles.warning.accent
            : scheme.primary;
    final quiet = TextStyle(
      fontSize: 12.8,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          key: const ValueKey<String>('ai-credit-meter'),
          padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset,
            vertical: 13,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // La cifra y su medida se acomodan solas: con letra grande no
              // caben en la misma línea.
              Wrap(
                spacing: 7,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: <Widget>[
                  Text(
                    summary.headline,
                    style: TextStyle(
                      fontSize: 18,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: stopped ? tone : scheme.onSurface,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  if (summary.of case final of?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(of, style: quiet),
                    ),
                ],
              ),
              if (used != null) ...<Widget>[
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: stopped ? 1 : used,
                    minHeight: 6,
                    color: tone,
                    backgroundColor: scheme.surfaceContainerHighest,
                    semanticsLabel: 'Crédito usado',
                    semanticsValue: '${(used * 100).round()} %',
                  ),
                ),
              ],
              if (summary.ends != null || summary.caption != null) ...<Widget>[
                const SizedBox(height: 7),
                Text.rich(
                  key: const ValueKey<String>('ai-credit-caption'),
                  TextSpan(
                    children: <InlineSpan>[
                      if (summary.ends case final ends?)
                        TextSpan(
                          text: ends,
                          style: TextStyle(
                            color: roles.warning.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (summary.caption case final caption?)
                        TextSpan(
                          text: summary.ends == null
                              ? caption
                              : ' · ${_midSentence(caption)}',
                        ),
                    ],
                  ),
                  style: quiet,
                ),
              ],
            ],
          ),
        ),
        const AISurfaceRule(),
        Semantics(
          button: true,
          expanded: _expanded,
          child: InkWell(
            key: const ValueKey<String>('ai-credit-toggle'),
            onTap: () => setState(() {
              _expanded = !_expanded;
              _editing = null;
              _error = null;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AISurface.inset, vertical: 13),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Gasto y topes',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_expanded) _details(context, session, status, quiet),
      ],
    );
  }

  Widget _details(
    BuildContext context,
    AIAssistantSessionService session,
    ClaudeCreditStatus status,
    TextStyle quiet,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final cap = status.workspaceCap;
    final balance = status.anchorBalanceMicrousd;
    final balanceAt = status.anchorAt;
    final since = status.countedSince;
    final day = status.creditDay ?? status.nextCreditAt?.day;
    Widget spent(String title, int microusd, {bool total = false}) {
      final style = TextStyle(
        fontSize: 13.5,
        height: 1.4,
        fontWeight: total ? FontWeight.w700 : FontWeight.w400,
        color: scheme.onSurface,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      );
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(title, style: style)),
            const SizedBox(width: 12),
            Text(
              formatUsd(microusd),
              style: style.copyWith(
                fontWeight: total ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      key: const ValueKey<String>('ai-credit-details'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (status.configured) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 0, AISurface.inset, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  since == null
                      ? 'Gastado en el ERP'
                      : 'Gastado en el ERP desde el '
                          '${formatShortDateTime(since)}',
                  style: quiet,
                ),
                spent('Asistente', status.spentAssistantMicrousd),
                spent('Claude en los chats', status.spentChatsMicrousd),
                spent(
                  'Correos, documentos y fichas',
                  status.spentErpTasksMicrousd,
                ),
                spent('Total', status.spentTotalMicrousd, total: true),
              ],
            ),
          ),
          const AISurfaceRule(),
          _Figure(
            key: const ValueKey<String>('ai-credit-cap'),
            title: 'Tope del mes',
            value: cap == null ? 'Sin anotar' : formatUsd(cap.capMicrousd),
            where: 'platform.claude.com › Spend limits › Workspace limits',
            editing: _editing == _Edit.cap,
            editKey: const ValueKey<String>('ai-credit-cap-edit'),
            onEdit: _saving
                ? null
                : () => _edit(_Edit.cap, microusd: cap?.capMicrousd),
            form: _form(
              session,
              'ai-credit-cap',
              onClear: cap == null ? null : () => session.setWorkspaceCap(null),
            ),
          ),
          const AISurfaceRule.inner(),
          _Figure(
            key: const ValueKey<String>('ai-credit-anchor'),
            title: 'Saldo de la Consola',
            value: balance == null
                ? 'Sin anotar'
                : <String>[
                    formatUsd(balance),
                    if (balanceAt != null) 'el ${formatShortDate(balanceAt)}',
                  ].join(' '),
            where: 'platform.claude.com › Billing › Promotional credits',
            editing: _editing == _Edit.balance,
            editKey: const ValueKey<String>('ai-credit-anchor-edit'),
            onEdit: _saving ? null : () => _edit(_Edit.balance),
            form: _form(
              session,
              'ai-credit-anchor',
              onClear:
                  balance == null ? null : () => session.setCreditAnchor(null),
            ),
          ),
          const AISurfaceRule.inner(),
        ],
        _Figure(
          key: const ValueKey<String>('ai-credit-plan'),
          title: 'Crédito del plan',
          value: !status.configured
              ? 'Sin anotar'
              : <String>[
                  formatUsd(status.monthlyCreditMicrousd),
                  if (day != null) 'cada $day',
                ].join(' '),
          where: 'Al mes, y el día en que llega',
          editing: _editing == _Edit.plan,
          editKey: const ValueKey<String>('ai-credit-plan-edit'),
          onEdit: _saving
              ? null
              : () => _edit(
                    _Edit.plan,
                    microusd:
                        status.configured ? status.monthlyCreditMicrousd : null,
                    day: status.configured ? day : null,
                  ),
          form: _form(session, 'ai-credit-plan', day: true),
        ),
      ],
    );
  }

  Widget _form(
    AIAssistantSessionService session,
    String name, {
    bool day = false,
    Future<String?> Function()? onClear,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: ValueKey<String>('$name-input'),
                controller: _amount,
                enabled: !_saving,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _submit(session),
                decoration: const InputDecoration(
                  prefixText: 'US\$ ',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (day) ...<Widget>[
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: TextField(
                  key: ValueKey<String>('$name-day'),
                  controller: _day,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  onSubmitted: (_) => _submit(session),
                  decoration: const InputDecoration(
                    labelText: 'Día',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              error,
              style: TextStyle(fontSize: 12.8, color: scheme.error),
            ),
          ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            if (onClear != null)
              AILink(
                label: 'Borrar',
                touch: touch,
                onPressed: _saving ? null : () => unawaited(_save(onClear)),
              ),
            const Spacer(),
            AILink(
              label: 'Cancelar',
              touch: touch,
              onPressed: _saving ? null : () => _edit(null),
            ),
            AILink(
              key: ValueKey<String>('$name-save'),
              label: _saving ? 'Guardando…' : 'Guardar',
              touch: touch,
              onPressed: _saving ? null : () => _submit(session),
            ),
          ],
        ),
      ],
    );
  }
}

/// Una cifra que se anota: qué es, cuánto dice y, al cambiarla, dónde está.
class _Figure extends StatelessWidget {
  const _Figure({
    super.key,
    required this.title,
    required this.value,
    required this.where,
    required this.editing,
    required this.editKey,
    required this.onEdit,
    required this.form,
  });

  final String title;
  final String value;
  final String where;
  final bool editing;
  final Key editKey;
  final VoidCallback? onEdit;
  final Widget form;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final quiet = TextStyle(
      fontSize: 12.8,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AISurface.inset,
        touch ? 4 : 8,
        AISurface.inset - AILink.padding,
        touch ? 4 : 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(editing ? where : value, style: quiet),
                  ],
                ),
              ),
              if (!editing)
                AILink(
                  key: editKey,
                  label: value == 'Sin anotar' ? 'Anotar' : 'Cambiar',
                  touch: touch,
                  onPressed: onEdit,
                ),
            ],
          ),
          if (editing)
            Padding(
              padding: const EdgeInsets.only(top: 9, right: AILink.padding),
              child: form,
            ),
        ],
      ),
    );
  }
}

/// «Se reinicia…» después de un «·» va en minúscula; «US$200,00…», igual.
String _midSentence(String caption) =>
    RegExp(r'^\p{Lu}\p{Ll}', unicode: true).hasMatch(caption)
        ? '${caption[0].toLowerCase()}${caption.substring(1)}'
        : caption;

/// Lo que dice el medidor según de dónde sale la cifra.
class _CreditSummary {
  const _CreditSummary(this.headline, this.of, this.caption, {this.ends});

  factory _CreditSummary.of(ClaudeCreditStatus status) {
    final summary = _CreditSummary._standing(status);
    final endsAt = status.fallsShort ? status.runsOutAt : null;
    return endsAt == null
        ? summary
        : _CreditSummary(
            summary.headline,
            summary.of,
            summary.caption,
            ends: 'Alcanza hasta el ${formatShortDate(endsAt)}',
          );
  }

  factory _CreditSummary._standing(ClaudeCreditStatus status) {
    if (!status.configured) {
      return const _CreditSummary('Sin anotar', null, null);
    }
    final cap = status.workspaceCap;
    final next = status.nextCreditAt;
    if (cap != null && cap.reached) {
      final resets = cap.resetsAt;
      return _CreditSummary(
        'Tope del mes alcanzado',
        null,
        resets == null ? null : 'Vuelve el ${formatComeback(resets)}',
      );
    }
    if (status.exhausted) {
      return _CreditSummary(
        'Sin crédito',
        null,
        next == null ? null : 'Vuelve el ${formatShortDate(next)}',
      );
    }
    // El tope del espacio se acaba primero, o el saldo del crédito todavía no
    // se sabe: manda el tope, que sí se sabe exacto.
    if (cap != null && status.capBinds) {
      final resets = cap.resetsAt;
      return _CreditSummary(
        'Quedan ${formatUsd(cap.remainingMicrousd)}',
        'de ${formatUsd(cap.capMicrousd)} este mes',
        resets == null ? null : 'Se reinicia el ${formatComeback(resets)}',
      );
    }
    final remaining = formatUsd(status.remainingMicrousd ?? 0);
    final refill = next == null
        ? null
        : '${formatUsd(status.monthlyCreditMicrousd)} más el '
            '${formatShortDate(next)}';
    switch (status.basis) {
      case ClaudeCreditBasis.monthly:
        final reference = status.referenceMicrousd;
        return _CreditSummary(
          'Quedan $remaining',
          reference == null ? null : 'de ${formatUsd(reference)}',
          refill,
        );
      case ClaudeCreditBasis.anchor:
        final anchorAt = status.anchorAt;
        return _CreditSummary(
          'Quedan $remaining',
          null,
          <String>[
            if (anchorAt != null)
              'Con el saldo del ${formatShortDateTime(anchorAt)}',
            if (refill != null) refill,
          ].join(' · '),
        );
      case ClaudeCreditBasis.unknown:
        final since = status.countedSince;
        return _CreditSummary(
          '${formatUsd(status.spentTotalMicrousd)} gastados',
          null,
          <String>[
            if (since != null) 'Desde el ${formatShortDateTime(since)}',
            'saldo sin anotar',
          ].join(' · '),
        );
    }
  }

  final String headline;
  final String? of;
  final String? caption;

  /// Hasta cuándo alcanza, si no llega a la renovación.
  final String? ends;
}

/// Un monto en dólares como lo escribe una persona: «98,60», «98.60»,
/// «US$ 1.234,56». Null si no es un monto.
double? parseUsdInput(String raw) {
  var text = raw
      .trim()
      .replaceAll(RegExp(r'(US\$|\$|USD|\s)', caseSensitive: false), '');
  if (text.isEmpty || !RegExp(r'^[0-9.,]+$').hasMatch(text)) return null;
  final lastComma = text.lastIndexOf(',');
  final lastDot = text.lastIndexOf('.');
  if (lastComma >= 0 && lastDot >= 0) {
    final decimal = lastComma > lastDot ? ',' : '.';
    final thousands = decimal == ',' ? '.' : ',';
    text = text.replaceAll(thousands, '').replaceAll(decimal, '.');
  } else if (lastComma >= 0) {
    final decimals = text.length - lastComma - 1;
    text = decimals == 3 && text.indexOf(',') == lastComma && text.length > 4
        ? text.replaceAll(',', '')
        : text.replaceAll(',', '.');
  } else if (lastDot >= 0) {
    final decimals = text.length - lastDot - 1;
    if (decimals == 3 && text.indexOf('.') == lastDot && text.length > 4) {
      text = text.replaceAll('.', '');
    }
  }
  if ('.'.allMatches(text).length > 1) return null;
  final value = double.tryParse(text);
  if (value == null || value < 0 || value > 100000) return null;
  return value;
}
